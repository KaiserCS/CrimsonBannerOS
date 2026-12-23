// SPDX-License-Identifier: GPL-3.0-or-later
// A DVD in the player (videoplayer.vala), through GStreamer's rsndvdbin (gst-plugins-bad, on libdvdnav): its menus, its
// chapters, and its languages and subtitles. playbin sees one sound track and one of subtitles, whichever the disc has
// on now; the disc's own list comes past in its stream ("dvd-lang-codes"), and is changed there too.
using Utility;

class DvdControl : Object {
    /// There's a button to press on the picture: the arrows and Enter are the disc's.
    public bool in_menu { get; private set; }
    public int chapter { get; private set; }
    public int chapters { get; private set; }
    public signal void changed ();

    private class Track { public int stream; public string? language; public int kind; }
    private GenericArray<Track> sounds = new GenericArray<Track> ();
    private GenericArray<Track> words = new GenericArray<Track> ();
    private int sound = -1;
    private int word = -1;
    private bool words_on;

    private Gst.Element screen;                 // the video sink: what's sent to it goes up to the disc
    private Gst.Element? source;
    // what the person chose for this film, kept against the disc's own choice; the streaming thread's (lock)
    private Mutex lock = Mutex ();
    private string said = "";
    private int want_word = -1;
    private bool want_forced;
    private bool wanted;

    public DvdControl (Gst.Element screen) { this.screen = screen; }

    /// playbin's made the element that reads the disc.
    public void attach (Gst.Element source, string device) {
        this.source = source;
        source.set ("device", device);
        ((Gst.Bin) source).deep_element_added.connect ((bin, e) => watch (e));
        var all = ((Gst.Bin) source).iterate_recurse ();
        all.foreach ((v) => watch ((Gst.Element) v.get_object ()));
    }

    private weak Gst.Element? demuxer;
    private void watch (Gst.Element e) {
        if (demuxer != null || e.get_type ().name () != "RsnDVDDemux") return;
        demuxer = e;
        e.get_static_pad ("sink").add_probe (Gst.PadProbeType.EVENT_DOWNSTREAM, past);
    }

    /// The disc's words to the demuxer, on their way past (the streaming thread).
    private Gst.PadProbeReturn past (Gst.Pad pad, Gst.PadProbeInfo info) {
        unowned Gst.Structure? s = info.get_event ().get_structure ();
        if (s == null || !s.has_name ("application/x-gst-dvd")) return Gst.PadProbeReturn.OK;
        var what = s.get_string ("event");
        if (what == "dvd-lang-codes") {
            var text = s.to_string ();
            var heard = read_tracks (s, "audio"), seen = read_tracks (s, "subpicture");
            lock.lock ();
            if (text != said) { said = text; wanted = false; }      // another film, or a menu: its own choice again
            lock.unlock ();
            Idle.add (() => { sounds = heard; words = seen; changed (); return Source.REMOVE; });
        } else if (what == "dvd-set-audio-track") {
            int id = -1;
            s.get_int ("physical-id", out id);
            Idle.add (() => { sound = id; changed (); return Source.REMOVE; });
        } else if (what == "dvd-set-subpicture-track") {
            int id = -1;
            bool forced = false;
            s.get_int ("physical-id", out id);
            s.get_boolean ("forced-only", out forced);
            lock.lock ();
            bool other = wanted && (id != want_word || forced != want_forced);
            lock.unlock ();
            if (other) return Gst.PadProbeReturn.DROP;
            Idle.add (() => { word = id; words_on = !forced; changed (); return Source.REMOVE; });
        }
        return Gst.PadProbeReturn.OK;
    }

    private static GenericArray<Track> read_tracks (Gst.Structure s, string kind) {
        var r = new GenericArray<Track> ();
        for (int i = 0; i < 32; i++) {
            int stream = -1;
            if (!s.get_int ("%s-%d-stream".printf (kind, i), out stream)) continue;
            var t = new Track ();
            t.stream = stream;
            t.language = s.get_string ("%s-%d-language".printf (kind, i));
            s.get_int ("%s-%d-format".printf (kind, i), out t.kind);
            if (t.language != "MENU") r.add (t);            // (a menu's highlights, which aren't subtitles)
        }
        return r;
    }

    // ── what's on it ──

    private GenericArray<Track> tracks (string what) { return what == "audio" ? sounds : words; }
    public int count (string what) { return in_menu ? 0 : tracks (what).length; }
    public int current (string what) {
        var t = tracks (what);
        for (int i = 0; i < t.length; i++) if (t[i].stream == (what == "audio" ? sound : word)) return i;
        return t.length > 0 ? 0 : -1;
    }
    /// "English", and "English 2" for the second of them: a disc says no more of a commentary than that.
    public string name (string what, int i) {
        var t = tracks (what);
        if (i < 0 || i >= t.length) return "";
        int before = 0;
        for (int n = 0; n < i; n++) if (t[n].language == t[i].language) before++;
        var l = language_name (t[i].language);
        return before > 0 ? "%s %d".printf (l, before + 1) : l;
    }
    public bool subtitles { get { return words_on; } }

    public void choose_sound (int i) {
        if (i < 0 || i >= sounds.length || sounds[i].stream > 7) return;
        send (Gst.Video.Navigation.event_new_key_press ("%d".printf (sounds[i].stream + 1), 0));
    }

    /// Subtitles: one of them, or -1 for only those the film always shows (a sign, a language it isn't in).
    public void choose_words (int i) {
        if (demuxer == null || words.length == 0) return;
        int stream = i >= 0 && i < words.length ? words[i].stream : words[int.max (0, current ("text"))].stream;
        bool forced = i < 0;
        lock.lock ();
        want_word = stream;
        want_forced = forced;
        wanted = true;
        lock.unlock ();
        // given from the streaming thread, between two pieces of the film, as the disc gives its own
        demuxer.get_static_pad ("sink").add_probe (Gst.PadProbeType.BUFFER, (pad, info) => {
            var s = new Gst.Structure ("application/x-gst-dvd", "event", typeof (string), "dvd-set-subpicture-track", "logical-id", typeof (int), stream,
                                       "physical-id", typeof (int), stream, "forced-only", typeof (bool), forced);
            pad.send_event (new Gst.Event.custom (Gst.EventType.CUSTOM_DOWNSTREAM, (owned) s));
            return Gst.PadProbeReturn.REMOVE;
        });
    }

    // ── getting about ──

    private void send (Gst.Event e) { screen.send_event (e); }
    public void press (Gst.Video.NavigationCommand c) { send (Gst.Video.Navigation.event_new_command (c)); }

    /// The film's menu, or the disc's (MENU3 and MENU2, as GStreamer numbers them) when it has none of its own.
    public void menu () {
        press (Gst.Video.NavigationCommand.MENU3);
        Timeout.add (700, () => { look (); if (!in_menu) press (Gst.Video.NavigationCommand.MENU2); return Source.REMOVE; });
    }

    public void step_chapter (int by) { send (Gst.Video.Navigation.event_new_key_press (by > 0 ? "period" : "comma", 0)); }

    /// The pointer over the picture, each way from 0 to 1, and pressing there.
    public void point (double x, double y, bool press) {
        Gst.Element? e = screen;
        if (screen is Gst.Bin) e = ((Gst.Bin) screen).get_by_name ("frames");
        var caps = e != null ? e.get_static_pad ("sink").get_current_caps () : null;
        int w = 0, h = 0;
        if (caps == null || !caps.get_structure (0).get_int ("width", out w) || !caps.get_structure (0).get_int ("height", out h)) return;
        send (Gst.Video.Navigation.event_new_mouse_move (x * w, y * h, 0));
        if (press) send (Gst.Video.Navigation.event_new_mouse_button_release (1, x * w, y * h, 0));
    }

    /// The same, from a place on the widget showing it: the picture sits in the middle of that, its shape kept.
    public void point_on (Gtk.Picture p, double x, double y, bool press) {
        double w = p.get_width (), h = p.get_height (), shape = p.paintable != null ? p.paintable.get_intrinsic_aspect_ratio () : 0;
        if (w <= 0 || h <= 0 || shape <= 0) return;
        double pw = double.min (w, h * shape), ph = pw / shape;
        double fx = (x - (w - pw) / 2) / pw, fy = (y - (h - ph) / 2) / ph;
        if (fx >= 0 && fx < 1 && fy >= 0 && fy < 1) point (fx, fy, press);
    }

    /// Asks the disc again where it is: after each of its messages, and with the clock.
    public void look () {
        if (source == null) return;
        bool menu = false;
        var q = Gst.Video.Navigation.query_new_commands ();
        if (source.query (q)) {
            uint n;
            Gst.Video.NavigationCommand c;
            Gst.Video.Navigation.query_parse_commands_length (q, out n);
            for (uint i = 0; i < n; i++) if (Gst.Video.Navigation.query_parse_commands_nth (q, i, out c) && c == Gst.Video.NavigationCommand.ACTIVATE) menu = true;
        }
        int64 now = 0, all = 0;
        var f = Gst.Format.get_by_nick ("chapter");
        if (f == Gst.Format.UNDEFINED || !source.query_position (f, out now) || !source.query_duration (f, out all)) now = all = 0;
        if (menu == in_menu && now == chapter && all == chapters) return;
        in_menu = menu;
        chapter = (int) now;
        chapters = (int) all;
        changed ();
    }
}
