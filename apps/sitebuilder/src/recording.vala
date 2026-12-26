// SPDX-License-Identifier: GPL-3.0-or-later
// Sound and video for the site, made again as pictures are: small enough to hand round, in free formats every Crimson Online plays
// (WebM with VP8 and Opus, Ogg with Opus), and without what a phone writes in a file, such as where it was. And a film's captions.
namespace SiteBuilder {

public class Recording : Object {
    /// The most dots a film has along its longer side, and pictures it has in a second.
    private const int MOST = 1280;
    private const int RATE = 30;

    public string path { get; construct; }
    public bool film { get; construct; }
    /// "1280x720" once it's made; "" for sound.
    public string size { get; private set; default = ""; }
    public int seconds { get; private set; default = 0; }
    public Cancellable stop = new Cancellable ();
    /// How far it is, of 1; below 0 when nobody knows.
    public signal void moved (double part);

    private Gst.Pipeline line;
    private Gst.Element pot;
    private Gst.Element? film_end;
    private bool has_film = false;
    private bool has_sound = false;
    private Error? wrong;
    /// The latest moment that's gone into the file.
    private uint64 reached = 0;

    public Recording (string path, bool film) { Object (path: path, film: film); }

    /// 3 min 20 s
    public static string lasts (int s) { return s < 60 ? "%d s".printf (s) : s < 3600 ? "%d min %d s".printf (s / 60, s % 60) : "%d h %d min".printf (s / 3600, s / 60 % 60); }

    /// Makes it, and puts it in the site's folder. Its name there.
    public async string add (Site s, string folder) throws Error {
        unowned string[]? none = null;
        Gst.init (ref none);
        var aside = Path.build_filename (folder, Site.UNUSED);       // (hidden: half a film is never published)
        DirUtils.create_with_parents (aside, 0755);
        var half = Path.build_filename (aside, film ? "coming.webm" : "coming.ogg");
        try {
            yield make (half);
            stop.set_error_if_cancelled ();
            var stem = Path.get_basename (path);
            int dot = stem.last_index_of_char ('.');
            var to = s.free_media ("media", (dot > 0 ? stem.substring (0, dot) : stem) + (film ? ".webm" : ".ogg"), folder);
            DirUtils.create_with_parents (Path.build_filename (folder, "media"), 0755);
            if (FileUtils.rename (half, Path.build_filename (folder, to)) != 0) throw new FileError.FAILED ("%s", strerror (errno));
            s.media.add (to);
            return to;
        } finally { FileUtils.unlink (half); }
    }

    private static Gst.Element part (string name) throws Error {
        var e = Gst.ElementFactory.make (name, null);
        if (e == null) throw new Trouble.NOT_ALLOWED ("This computer has no “%s”, a part of GStreamer that's needed for it".printf (name));
        return e;
    }

    private async void make (string to) throws Error {
        line = new Gst.Pipeline (null);
        var from = part ("filesrc");
        from.set ("location", path);
        var open = part ("decodebin");
        pot = part (film ? "webmmux" : "oggmux");
        var end = part ("filesink");
        end.set ("location", to);
        line.add_many (from, open, pot, end);
        from.link (open);
        pot.link (end);
        // a list of addresses would be fetched from a network: only what's in the file itself is opened
        Signal.connect (open, "autoplug-continue", (Callback) only_here, null);
        open.pad_added.connect (take);
        open.no_more_pads.connect (() => {
            if (film ? !has_film : !has_sound) Idle.add (() => { fail (film ? "There's no video in it" : "There's no sound in it"); return Source.REMOVE; });
        });

        SourceFunc go_on = make.callback;
        bool over = false;
        var bus = line.get_bus ();
        var watch = bus.add_watch (Priority.DEFAULT, (b, m) => {
            if (over) return Source.CONTINUE;
            if (m.type == Gst.MessageType.ERROR) {
                Error e;
                string more;
                m.parse_error (out e, out more);
                // (what was missing says more than what went wrong because of it)
                if (wrong == null) wrong = e.matches (Gst.ResourceError.quark (), Gst.ResourceError.NO_SPACE_LEFT) ? e : new Trouble.UNREADABLE ("It isn't a recording this computer can read");
            } else if (m.type == Gst.MessageType.ELEMENT) missing (m);
            if (wrong == null && m.type != Gst.MessageType.EOS) return Source.CONTINUE;
            over = true;
            go_on ();
            return Source.CONTINUE;
        });
        var tick = Timeout.add (200, () => {
            if (over) return Source.CONTINUE;
            if (stop.is_cancelled ()) wrong = new IOError.CANCELLED ("Cancelled");
            if (wrong != null) { over = true; go_on (); return Source.CONTINUE; }
            int64 all = 0;
            moved (open.query_duration (Gst.Format.TIME, out all) && all > 0 ? ((double) reached / all).clamp (0, 1) : -1);
            return Source.CONTINUE;
        });
        line.set_state (Gst.State.PLAYING);
        yield;
        Source.remove (tick);
        Source.remove (watch);
        if (wrong == null) {
            seconds = (int) ((reached + Gst.SECOND / 2) / Gst.SECOND);
            if (film_end != null) {
                var caps = film_end.get_static_pad ("sink").get_current_caps ();
                int w = 0, h = 0;
                if (caps != null && caps.get_structure (0).get_int ("width", out w) && caps.get_structure (0).get_int ("height", out h)) size = "%dx%d".printf (w, h);
            }
        }
        line.set_state (Gst.State.NULL);
        if (wrong != null) throw wrong;
    }

    private void fail (string words) { if (wrong == null) wrong = new Trouble.UNREADABLE (words); }

    [CCode (instance_pos = -1)]
    private static bool only_here (Gst.Element open, Gst.Pad pad, Gst.Caps caps, void* nothing) {
        var name = caps.get_size () > 0 ? caps.get_structure (0).get_name () : "";
        return !(name in new string[] { "application/x-hls", "application/dash+xml", "application/vnd.ms-sstr+xml", "application/sdp", "application/x-rtsp" });
    }

    /// Something in the file can't be read here. A film whose sound can't be is refused too: it would go out silent.
    private void missing (Gst.Message m) {
        unowned Gst.Structure? s = m.get_structure ();
        if (s == null || s.get_name () != "missing-plugin" || s.get_string ("type") != "decoder") return;
        var what = s.get_value ("detail") != null && s.get_value ("detail").type () == typeof (Gst.Caps) ? ((Gst.Caps) s.get_value ("detail").get_boxed ()).to_string () : "";
        if (what.has_prefix ("audio/") || (film && what.has_prefix ("video/"))) wrong = new Trouble.UNREADABLE ("This computer can't read that kind of %s. The package gst-libav reads most kinds".printf (film ? "video" : "recording"));
    }

    /// One stream of the file, unpacked: the first picture and the first sound go on, and the rest (subtitles, what a phone noted) stops here.
    private void take (Gst.Element open, Gst.Pad pad) {
        var caps = pad.get_current_caps () ?? pad.query_caps (null);
        var name = caps.get_size () > 0 ? caps.get_structure (0).get_name () : "";
        try {
            if (film && !has_film && name.has_prefix ("video/x-raw")) {
                has_film = true;
                var turn = part ("videoflip");
                Gst.Util.set_object_arg (turn, "video-direction", "auto");      // (a phone held upright says so beside the picture)
                var rate = part ("videorate");
                rate.set ("drop-only", true, "max-rate", RATE);
                var fit = part ("videoscale");
                var small = part ("capsfilter");
                small.set ("caps", Gst.Caps.from_string ("video/x-raw,format=I420,width=[1,%d],height=[1,%d],pixel-aspect-ratio=1/1".printf (MOST, MOST)));
                film_end = part ("vp8enc");
                // as good as it needs to be, within what a site can carry: about 10 MB a minute at the very most
                Gst.Util.set_object_arg (film_end, "end-usage", "cq");
                film_end.set ("cq-level", 24, "min-quantizer", 4, "max-quantizer", 56, "target-bitrate", 1300000, "deadline", (int64) 1, "cpu-used", 4,
                    "threads", (int) get_num_processors ().clamp (1, 8), "keyframe-max-dist", 150);
                run (pad, { part ("queue"), part ("videoconvert"), turn, rate, fit, part ("videoconvert"), small, film_end, part ("queue") }, 6);
            } else if (!has_sound && name.has_prefix ("audio/x-raw")) {
                has_sound = true;
                var two = part ("capsfilter");
                two.set ("caps", Gst.Caps.from_string ("audio/x-raw,rate=48000,channels=[1,2]"));
                var pack = part ("opusenc");
                pack.set ("bitrate", 80000);
                run (pad, { part ("queue"), part ("audioconvert"), part ("audioresample"), two, pack, part ("queue") }, 3);
            } else {
                var drain = part ("fakesink");
                drain.set ("async", false, "sync", false);
                run (pad, { drain }, -1);
            }
        } catch (Error e) { if (wrong == null) wrong = e; }
    }

    /// Joins them one to the next, from a stream to the file that's being made. After the one numbered `plain`, nothing said about it goes on.
    private void run (Gst.Pad from, Gst.Element[] all, int plain) throws Error {
        foreach (var e in all) line.add (e);
        for (int i = 0; i + 1 < all.length; i++) if (!all[i].link (all[i + 1])) throw new Trouble.UNREADABLE ("It isn't a recording this computer can read");
        if (plain >= 0) {
            all[plain].get_static_pad ("src").add_probe (Gst.PadProbeType.EVENT_DOWNSTREAM, (pad, info) => {
                var e = info.get_event ();
                return e.type == Gst.EventType.TAG || e.type == Gst.EventType.TOC ? Gst.PadProbeReturn.DROP : Gst.PadProbeReturn.OK;
            });
            all[plain].get_static_pad ("src").add_probe (Gst.PadProbeType.BUFFER, (pad, info) => {
                var b = info.get_buffer ();
                if (b.pts != Gst.CLOCK_TIME_NONE) reached = uint64.max (reached, b.pts + (b.duration != Gst.CLOCK_TIME_NONE ? b.duration : 0));
                return Gst.PadProbeReturn.OK;
            });
            if (!all[all.length - 1].link (pot)) throw new Trouble.UNREADABLE ("It isn't a recording this computer can read");
        }
        for (int i = all.length - 1; i >= 0; i--) all[i].sync_state_with_parent ();
        if (from.link (all[0].get_static_pad ("sink")) != Gst.PadLinkReturn.OK) throw new Trouble.UNREADABLE ("It isn't a recording this computer can read");
    }
}

/// A film's captions, from a file another program made. Only the times and the words go on.
public class Captions : Object {
    public static string add (Site s, string folder, string path, out string said) throws Error {
        said = "";
        if (File.new_for_path (path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size () > 2 << 20) throw new Trouble.UNREADABLE ("It's too large for captions");
        uint8[] data;
        FileUtils.get_data (path, out data);
        data += 0;
        unowned string raw = (string) data;
        var text = raw.validate () ? raw : convert (raw, -1, "UTF-8", "WINDOWS-1252");
        var clean = read (text, out said);
        if (clean == "") throw new Trouble.UNREADABLE ("There are no captions in it. They come as a .srt or .vtt file");
        var stem = Path.get_basename (path);
        int dot = stem.last_index_of_char ('.');
        var to = s.free_media ("media", (dot > 0 ? stem.substring (0, dot) : stem) + ".vtt", folder);
        DirUtils.create_with_parents (Path.build_filename (folder, "media"), 0755);
        FileUtils.set_contents (Path.build_filename (folder, to), clean);
        s.media.add (to);
        return to;
    }

    /// SubRip or WebVTT as plain WebVTT, "" when there's none in it, and all its words as one text.
    public static string read (string text, out string said) {
        var o = new StringBuilder ("WEBVTT\n");
        var all = new StringBuilder ();
        said = "";
        bool any = false, inside = false;
        try {
            var time = new Regex ("^\\s*(?:(\\d{1,3}):)?(\\d\\d):(\\d\\d)[.,](\\d{3})\\s+-->\\s+(?:(\\d{1,3}):)?(\\d\\d):(\\d\\d)[.,](\\d{3})");
            var marks = new Regex ("<[^<>]*>|\\{\\\\[^{}]*\\}");
            foreach (var line in text.replace ("\r\n", "\n").replace ("\r", "\n").split ("\n")) {
                MatchInfo m;
                if (time.match (line, 0, out m)) {
                    int[] n = {};
                    for (int i = 1; i <= 8; i++) n += int.parse (m.fetch (i) ?? "0");
                    o.append ("\n%02d:%02d:%02d.%03d --> %02d:%02d:%02d.%03d\n".printf (n[0], n[1], n[2], n[3], n[4], n[5], n[6], n[7]));
                    inside = true;
                    continue;
                }
                if (line.strip () == "") { inside = false; continue; }
                if (!inside) continue;              // a number, a note or a style
                var words = marks.replace_literal (line, -1, 0, "").replace ("&nbsp;", " ").replace ("&lt;", "<").replace ("&gt;", ">").replace ("&amp;", "&").strip ();
                if (words == "") continue;
                any = true;
                o.append (words.replace ("&", "&amp;").replace ("<", "&lt;").replace (">", "&gt;") + "\n");
                if (all.len > 0) all.append_c (' ');
                all.append (words);
            }
        } catch (RegexError e) { return ""; }
        said = all.str;
        return any ? o.str : "";
    }
}

}
