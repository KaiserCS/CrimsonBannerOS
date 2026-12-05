// SPDX-License-Identifier: GPL-3.0-or-later
// Music's parts: the disc (it spins in its case while a song plays; the deck look after Kizarov3's CDPlayer, MIT,
// RedStarOS/Views/HiFi/NOTICE's text kept in utilities/NOTICE-music), covers made small on a thread of their own,
// the player (GStreamer's playbin, sound only), and MPRIS, so the shell, media keys and other programs can see and
// steer what's playing.
using Utility;

/// A CD, drawn: silver, its label (the album's cover), the hole. It turns while `spinning` (and animations are on).
class Disc : Gtk.Widget {
    private Gdk.Texture? label_pic;
    private double angle;
    private uint tick;
    private int64 last_frame;
    private double label_hue;
    public bool spinning { get; set; }
    public int size { get; set; default = 240; }

    public Disc (int size) {
        Object (size: size);
        set_size_request (size, size);
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.CENTER;
        notify["spinning"].connect (() => {
            if (spinning && tick == 0) {
                last_frame = 0;
                tick = add_tick_callback ((w, clock) => {
                    var now = clock.get_frame_time ();
                    if (last_frame != 0 && animations ()) angle = (angle + (now - last_frame) / 1000000.0 * 90.0) % 360.0;   // a turn in 4 s
                    last_frame = now;
                    queue_draw ();
                    return GLib.Source.CONTINUE;
                });
            } else if (!spinning && tick != 0) { remove_tick_callback (tick); tick = 0; }
        });
    }

    private bool animations () {
        var s = Gtk.Settings.get_default ();
        return s == null || s.gtk_enable_animations;
    }

    public void set_label (Gdk.Texture? t, string key) {
        label_pic = t;
        label_hue = (str_hash (key) % 360) / 360.0;
        queue_draw ();
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = size; nat = size; min_base = -1; nat_base = -1;
    }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        float d = float.min (w, h), r = d / 2;
        Graphene.Point centre = { w / 2, h / 2 };
        s.save ();
        s.translate (centre);
        s.rotate ((float) angle);
        Graphene.Rect all = { { -r, -r }, { d, d } };
        var cr = s.append_cairo (all);
        // the silver, with light caught in wedges so it can be seen to turn
        var g = new Cairo.Pattern.radial (0, 0, r * 0.2, 0, 0, r);
        g.add_color_stop_rgb (0, 0.86, 0.87, 0.90);
        g.add_color_stop_rgb (0.6, 0.74, 0.75, 0.79);
        g.add_color_stop_rgb (1, 0.62, 0.64, 0.68);
        cr.arc (0, 0, r, 0, 2 * Math.PI);
        cr.set_source (g);
        cr.fill ();
        for (int i = 0; i < 6; i++) {
            double a = i * Math.PI / 3;
            cr.move_to (0, 0);
            cr.arc (0, 0, r * 0.98, a, a + Math.PI / 9);
            cr.close_path ();
            cr.set_source_rgba (1, 1, 1, i % 2 == 0 ? 0.22 : 0.10);
            cr.fill ();
        }
        cr.arc (0, 0, r, 0, 2 * Math.PI);
        cr.set_source_rgba (0, 0, 0, 0.25);
        cr.set_line_width (1);
        cr.stroke ();
        // the label: the cover, or a colour of its own
        float lr = r * 0.44f;
        Graphene.Rect lab = { { -lr, -lr }, { 2 * lr, 2 * lr } };
        if (label_pic != null) {
            var rr = Gsk.RoundedRect ();
            rr.init_from_rect (lab, lr);
            s.push_rounded_clip (rr);
            s.append_texture (label_pic, lab);
            s.pop ();
        } else {
            var c2 = s.append_cairo (lab);
            float rr2, gg, bb;
            Gtk.hsv_to_rgb ((float) label_hue, 0.55f, 0.55f, out rr2, out gg, out bb);
            c2.arc (0, 0, lr, 0, 2 * Math.PI);
            c2.set_source_rgb (rr2, gg, bb);
            c2.fill ();
        }
        // the clear ring and the hole
        float hr = r * 0.13f;
        Graphene.Rect hole = { { -hr * 1.6f, -hr * 1.6f }, { hr * 3.2f, hr * 3.2f } };
        var c3 = s.append_cairo (hole);
        c3.arc (0, 0, hr * 1.5, 0, 2 * Math.PI);
        c3.set_source_rgba (1, 1, 1, 0.35);
        c3.fill ();
        c3.arc (0, 0, hr, 0, 2 * Math.PI);
        c3.set_source_rgb (0.07, 0.07, 0.08);
        c3.fill ();
        s.restore ();
    }
}

/// Pictures made small on a thread of their own; each asked for once.
class CoverLoader : Object {
    private AsyncQueue<string> queue = new AsyncQueue<string> ();
    private HashTable<string, Gdk.Texture> made = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private HashTable<string, bool> asked = new HashTable<string, bool> (str_hash, str_equal);
    private bool started;
    public signal void ready (string file, Gdk.Texture t);

    public Gdk.Texture? get (string file) { return made.lookup (file); }

    public void want (string file) {
        if (made.lookup (file) != null || asked.lookup (file)) return;
        asked.insert (file, true);
        if (!started) { started = true; new Thread<void*> ("covers", work); }
        queue.push (file);
    }

    private void* work () {
        while (true) {
            var file = queue.pop ();
            Gdk.Pixbuf? pb = null;
            try { pb = new Gdk.Pixbuf.from_file_at_scale (file, 400, 400, true); } catch (Error e) { pb = null; }
            var done = pb;
            var f = file;
            Idle.add (() => {
                if (done != null) { var t = Gdk.Texture.for_pixbuf (done); made.insert (f, t); ready (f, t); }
                return GLib.Source.REMOVE;
            });
        }
    }
}

/// A cover for an album that has none: two colours of its own, from its name.
Gdk.Texture made_cover (string key) {
    var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, 200, 200);
    var cr = new Cairo.Context (surf);
    uint hsh = str_hash (key);
    float r1, g1, b1, r2, g2, b2;
    Gtk.hsv_to_rgb ((float) ((hsh % 360) / 360.0), 0.55f, 0.42f, out r1, out g1, out b1);
    Gtk.hsv_to_rgb ((float) (((hsh / 360) % 360) / 360.0), 0.45f, 0.78f, out r2, out g2, out b2);
    cr.set_source_rgb (r1, g1, b1);
    cr.paint ();
    cr.set_source_rgb (r2, g2, b2);
    switch (hsh % 3) {
    case 0: cr.move_to (200, 0); cr.line_to (200, 200); cr.line_to (0, 200); cr.close_path (); cr.fill (); break;
    case 1: cr.arc (130, 70, 46, 0, 2 * Math.PI); cr.fill (); break;
    default: for (int i = 0; i < 200; i += 28) { cr.rectangle (i, 0, 14, 200); } cr.fill (); break;
    }
    surf.flush ();
    unowned uint8[] data = surf.get_data ();
    var bytes = new Bytes (data[0:surf.get_stride () * 200]);
    return new Gdk.MemoryTexture (200, 200, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, bytes, surf.get_stride ());
}

/// GStreamer's playbin, for sound: files, the web (podcasts) and audio CDs (cdda://).
class MusicPlayer : Object {
    public Gst.Element? bin;
    public string? problem;
    public int64 length_ms;
    private bool started;
    private int64 start_ms;
    public signal void ended ();
    public signal void failed (string why);
    public signal void changed ();
    public signal void tags (Gst.TagList list);

    public MusicPlayer () {
        bin = Gst.ElementFactory.make ("playbin", "music");
        if (bin == null) { problem = "GStreamer's playbin isn't installed: install gst-plugins-base."; return; }
        var none = Gst.ElementFactory.make ("fakesink", "no-video");
        if (none != null) bin.set ("video-sink", none);
        bin.get_bus ().add_watch (Priority.DEFAULT, on_bus);
    }

    private bool on_bus (Gst.Bus bus, Gst.Message m) {
        switch (m.type) {
        case Gst.MessageType.EOS: ended (); break;
        case Gst.MessageType.ERROR:
            Error err;
            string? dbg;
            m.parse_error (out err, out dbg);
            bin.set_state (Gst.State.NULL);
            failed (err.message);
            break;
        case Gst.MessageType.ASYNC_DONE:
            if (!started) {
                started = true;
                int64 d = 0;
                if (bin.query_duration (Gst.Format.TIME, out d)) length_ms = d / 1000000;
                if (start_ms > 0) seek_to (start_ms);
                bin.set_state (Gst.State.PLAYING);
            }
            changed ();
            break;
        case Gst.MessageType.DURATION_CHANGED:
            int64 d = 0;
            if (bin.query_duration (Gst.Format.TIME, out d)) length_ms = d / 1000000;
            changed ();
            break;
        case Gst.MessageType.TAG:
            Gst.TagList list;
            m.parse_tag (out list);
            tags (list);
            break;
        case Gst.MessageType.STATE_CHANGED:
            if (m.src == bin) changed ();
            break;
        default: break;
        }
        return true;
    }

    public void open (string uri, int64 start_at = 0) {
        if (bin == null) return;
        bin.set_state (Gst.State.NULL);
        started = false;
        start_ms = start_at;
        length_ms = 0;
        bin.set ("uri", uri);
        bin.set_state (Gst.State.PAUSED);
    }

    public void stop () { if (bin != null) { bin.set_state (Gst.State.NULL); started = false; } }

    public bool playing {
        get {
            if (bin == null) return false;
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            bin.get_state (out s, out p, 0);
            return (p != Gst.State.VOID_PENDING ? p : s) == Gst.State.PLAYING;
        }
    }

    public bool loaded {
        get {
            if (bin == null) return false;
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            bin.get_state (out s, out p, 0);
            return s >= Gst.State.PAUSED || p >= Gst.State.PAUSED;
        }
    }

    public void play () { if (bin != null) bin.set_state (Gst.State.PLAYING); }
    public void pause () { if (bin != null) bin.set_state (Gst.State.PAUSED); }

    public int64 position_ms () {
        int64 p = 0;
        if (bin == null || !bin.query_position (Gst.Format.TIME, out p)) return 0;
        return p / 1000000;
    }

    public void seek_to (int64 ms) {
        if (bin == null) return;
        if (length_ms > 0) ms = clamp_int64 (ms, 0, length_ms);
        if (ms < 0) ms = 0;
        bin.seek_simple (Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, ms * 1000000);
    }

    public void set_volume (int pct, bool muted) {
        if (bin == null) return;
        double v = pct / 100.0;
        bin.set ("volume", v * v * v);
        bin.set ("mute", muted);
    }
}

/// The tracks on the audio CD in the drive (cdda://), counted on a thread: 0 when there's no disc.
async int cd_track_count (string device) {
    int count = 0;
    SourceFunc back = cd_track_count.callback;
    new Thread<void*> ("cd", () => {
        Gst.Element? src = null;
        try { src = Gst.Element.make_from_uri (Gst.URIType.SRC, "cdda://1", null); } catch (Error e) { src = null; }
        if (src != null) {
            src.set ("device", device);
            var sink = Gst.ElementFactory.make ("fakesink", null);
            var pipe = new Gst.Pipeline (null);
            pipe.add (src);
            pipe.add (sink);
            src.link (sink);
            pipe.set_state (Gst.State.PAUSED);
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            pipe.get_state (out s, out p, 8 * Gst.SECOND);
            int64 n = 0;
            var fmt = Gst.Format.get_by_nick ("track");
            if (fmt != Gst.Format.UNDEFINED && src.query_duration (fmt, out n)) count = (int) n;
            pipe.set_state (Gst.State.NULL);
        }
        Idle.add ((owned) back);
        return null;
    });
    yield;
    return count;
}

// ── MPRIS (org.mpris.MediaPlayer2): what's playing, for the shell, media keys and others ──

/// What the window gives MPRIS.
interface Deck : Object {
    public abstract bool deck_playing ();
    public abstract bool deck_loaded ();
    public abstract Track? deck_track ();
    public abstract string? deck_art ();
    public abstract int64 deck_position ();
    public abstract int64 deck_length ();
    public abstract int deck_volume ();
    public abstract void deck_set_volume (int pct);
    public abstract void deck_play_pause ();
    public abstract void deck_play ();
    public abstract void deck_pause ();
    public abstract void deck_stop ();
    public abstract void deck_next ();
    public abstract void deck_previous ();
    public abstract void deck_seek (int64 ms);
    public abstract void deck_open (string path);
    public abstract void deck_raise ();
    public abstract void deck_quit ();
}

[DBus (name = "org.mpris.MediaPlayer2")]
class MprisRoot : Object {
    private weak Deck deck;
    public MprisRoot (Deck deck) { this.deck = deck; }
    public bool can_quit { get { return true; } }
    public bool can_raise { get { return true; } }
    public bool has_track_list { get { return false; } }
    public string identity { owned get { return "Music"; } }
    public string desktop_entry { owned get { return "crimson-music"; } }
    public string[] supported_uri_schemes { owned get { return { "file", "cdda", "https", "http" }; } }
    public string[] supported_mime_types { owned get { return { "audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/mp4", "audio/opus" }; } }
    public void raise () throws DBusError, IOError { deck.deck_raise (); }
    public void quit () throws DBusError, IOError { deck.deck_quit (); }
}

[DBus (name = "org.mpris.MediaPlayer2.Player")]
class MprisPlayer : Object {
    private weak Deck deck;
    public MprisPlayer (Deck deck) { this.deck = deck; }

    public string playback_status {
        owned get { return deck.deck_playing () ? "Playing" : deck.deck_loaded () ? "Paused" : "Stopped"; }
    }
    public string loop_status { owned get { return "None"; } set { } }
    public double rate { get { return 1.0; } set { } }
    public bool shuffle { get { return false; } set { } }
    public HashTable<string, Variant> metadata {
        owned get {
            var m = new HashTable<string, Variant> (str_hash, str_equal);
            var t = deck.deck_track ();
            if (t == null) return m;
            m.insert ("mpris:trackid", new Variant.object_path ("/org/redstaros/Music/Track/%u".printf (str_hash (t.path))));
            m.insert ("xesam:title", t.title);
            m.insert ("xesam:artist", new Variant.strv ({ t.artist }));
            m.insert ("xesam:album", t.album);
            if (t.number > 0) m.insert ("xesam:trackNumber", t.number);
            var len = deck.deck_length ();
            if (len > 0) m.insert ("mpris:length", new Variant.int64 (len * 1000));
            var art = deck.deck_art ();
            if (art != null) m.insert ("mpris:artUrl", File.new_for_path (art).get_uri ());
            if (t.path.has_prefix ("/")) m.insert ("xesam:url", File.new_for_path (t.path).get_uri ());
            return m;
        }
    }
    public double volume { get { return deck.deck_volume () / 100.0; } set { deck.deck_set_volume ((int) (value * 100)); } }
    public int64 position { get { return deck.deck_position () * 1000; } }
    public double minimum_rate { get { return 1.0; } }
    public double maximum_rate { get { return 1.0; } }
    public bool can_go_next { get { return true; } }
    public bool can_go_previous { get { return true; } }
    public bool can_play { get { return true; } }
    public bool can_pause { get { return true; } }
    public bool can_seek { get { return deck.deck_length () > 0; } }
    public bool can_control { get { return true; } }

    public signal void seeked (int64 position);

    public void next () throws DBusError, IOError { deck.deck_next (); }
    public void previous () throws DBusError, IOError { deck.deck_previous (); }
    public void pause () throws DBusError, IOError { deck.deck_pause (); }
    public void play_pause () throws DBusError, IOError { deck.deck_play_pause (); }
    public void stop () throws DBusError, IOError { deck.deck_stop (); }
    public void play () throws DBusError, IOError { deck.deck_play (); }
    public void seek (int64 offset) throws DBusError, IOError { deck.deck_seek (deck.deck_position () + offset / 1000); }
    public void set_position (ObjectPath track, int64 pos) throws DBusError, IOError { deck.deck_seek (pos / 1000); }
    public void open_uri (string uri) throws DBusError, IOError {
        var p = File.new_for_uri (uri).get_path ();
        if (p != null) deck.deck_open (p);
    }
}

/// Puts Music on the session bus as an MPRIS player; `changed` tells listeners what moved.
class Mpris : Object {
    private DBusConnection? conn;
    private MprisPlayer player;
    private MprisRoot root;

    public Mpris (Deck deck) {
        root = new MprisRoot (deck);
        player = new MprisPlayer (deck);
        Bus.own_name (BusType.SESSION, "org.mpris.MediaPlayer2.crimson_music", BusNameOwnerFlags.NONE, (c, name) => {
            try {
                c.register_object ("/org/mpris/MediaPlayer2", root);
                c.register_object ("/org/mpris/MediaPlayer2", player);
                conn = c;
            } catch (IOError e) { warning ("music: MPRIS: %s", e.message); }
        }, (c, name) => { }, (c, name) => { });
    }

    /// Tells listeners (PropertiesChanged) what changed: playing, the track, the volume.
    public void changed () {
        if (conn == null) return;
        var b = new VariantBuilder (new VariantType ("a{sv}"));
        b.add ("{sv}", "PlaybackStatus", new Variant.string (player.playback_status));
        Variant md = player.metadata;
        b.add ("{sv}", "Metadata", md);
        b.add ("{sv}", "Volume", new Variant.double (player.volume));
        b.add ("{sv}", "CanSeek", new Variant.boolean (player.can_seek));
        try {
            conn.emit_signal (null, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant ("(sa{sv}as)", "org.mpris.MediaPlayer2.Player", b, new VariantBuilder (new VariantType ("as"))));
        } catch (Error e) { }
    }

    public void seeked (int64 ms) { player.seeked (ms * 1000); }
}
