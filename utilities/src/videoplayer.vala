// SPDX-License-Identifier: GPL-3.0-or-later
// GStreamer's playbin as Video plays through it, apart from its window: opening, seeking, speed, volume, the sound and
// subtitle tracks, and the picture, through GTK 4's own video sink when it's installed (gst-plugin-gtk4), else as frames
// copied from an appsink. Theater Mode (apps/theater) plays films through the same one.
using Utility;

/// GStreamer's playbin and where its picture goes.
class Player : Object {
    public Gst.Element? bin;
    public Gdk.Paintable? paintable;            // GTK 4's sink (gst-plugin-gtk4), when installed
    public string? problem;
    public int64 length_ms;
    public double rate = 1.0;
    private int64 start_ms;
    private bool started;
    private Mutex frame_lock = Mutex ();
    private Bytes? frame_bytes;
    private int frame_w;
    private int frame_h;
    private bool frame_queued;

    public signal void frame (Gdk.Texture t);  // the appsink's frames
    public signal void ended ();
    public signal void failed (string why);
    public signal void changed ();             // playing, paused, length
    public signal void tracks ();               // subtitles and sound tracks known

    public Player () {
        bin = Gst.ElementFactory.make ("playbin", "player");
        if (bin == null) { problem = "GStreamer's playbin isn't installed: install gst-plugins-base."; return; }
        var gtk_sink = Gst.ElementFactory.make ("gtk4paintablesink", "sink");
        if (gtk_sink != null) {
            Gdk.Paintable p;
            gtk_sink.get ("paintable", out p);
            paintable = p;
            bin.set ("video-sink", gtk_sink);
        } else {
            try {
                var b = (Gst.Bin) Gst.parse_bin_from_description ("videoconvert ! videoscale ! video/x-raw,format=BGRA,pixel-aspect-ratio=1/1 ! appsink name=frames max-buffers=2 drop=true", true);
                var sink = (Gst.App.Sink) b.get_by_name ("frames");
                sink.emit_signals = true;
                sink.new_sample.connect (on_sample);
                bin.set ("video-sink", b);
            } catch (Error e) { problem = "GStreamer's video conversion isn't installed: install gst-plugins-base."; }
        }
        bin.set ("subtitle-font-desc", "Noto Sans, Sans 20");
        var bus = bin.get_bus ();
        bus.add_watch (Priority.DEFAULT, on_bus);
    }

    /// From the streaming thread: the newest frame kept, drawn once the main loop is free.
    private Gst.FlowReturn on_sample (Gst.App.Sink sink) {
        var s = sink.pull_sample ();
        if (s == null) return Gst.FlowReturn.OK;
        var buf = s.get_buffer ();
        unowned Gst.Structure st = s.get_caps ().get_structure (0);
        int w = 0, h = 0;
        if (buf == null || !st.get_int ("width", out w) || !st.get_int ("height", out h)) return Gst.FlowReturn.OK;
        Gst.MapInfo map;
        if (!buf.map (out map, Gst.MapFlags.READ)) return Gst.FlowReturn.OK;
        var bytes = new Bytes (map.data);
        buf.unmap (map);
        if (bytes.get_size () < (size_t) w * h * 4) return Gst.FlowReturn.OK;
        frame_lock.lock ();
        frame_bytes = bytes; frame_w = w; frame_h = h;
        bool queue = !frame_queued;
        frame_queued = true;
        frame_lock.unlock ();
        if (queue) Idle.add (() => {
            frame_lock.lock ();
            var fb = frame_bytes; int fw = frame_w, fh = frame_h;
            frame_bytes = null;
            frame_queued = false;
            frame_lock.unlock ();
            if (fb != null) frame (new Gdk.MemoryTexture (fw, fh, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, fb, fw * 4));
            return GLib.Source.REMOVE;
        });
        return Gst.FlowReturn.OK;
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
                if (start_ms > 0 || rate != 1.0) seek_to (start_ms);
                tracks ();
                bin.set_state (Gst.State.PLAYING);
            }
            changed ();
            break;
        case Gst.MessageType.DURATION_CHANGED:
            int64 d = 0;
            if (bin.query_duration (Gst.Format.TIME, out d)) length_ms = d / 1000000;
            changed ();
            break;
        case Gst.MessageType.STATE_CHANGED:
            if (m.src == bin) changed ();
            break;
        default: break;
        }
        return true;
    }

    public void open (string path, int64 start_at, string? subtitles = null) {
        if (bin == null) return;
        bin.set_state (Gst.State.NULL);
        started = false;
        start_ms = start_at;
        length_ms = 0;
        bin.set ("uri", File.new_for_path (path).get_uri ());
        bin.set ("suburi", subtitles != null ? File.new_for_path (subtitles).get_uri () : null);
        bin.set_state (Gst.State.PAUSED);
    }

    public void stop () { if (bin != null) bin.set_state (Gst.State.NULL); }

    public bool playing {
        get {
            if (bin == null) return false;
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            bin.get_state (out s, out p, 0);
            return (p != Gst.State.VOID_PENDING ? p : s) == Gst.State.PLAYING;
        }
    }

    public void play_pause () {
        if (bin == null) return;
        bin.set_state (playing ? Gst.State.PAUSED : Gst.State.PLAYING);
    }

    public int64 position_ms () {
        int64 p = 0;
        if (bin == null || !bin.query_position (Gst.Format.TIME, out p)) return 0;
        return p / 1000000;
    }

    public void seek_to (int64 ms) {
        if (bin == null) return;
        if (length_ms > 0) ms = clamp_int64 (ms, 0, length_ms);
        bin.seek (rate, Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, Gst.SeekType.SET, ms * 1000000, Gst.SeekType.NONE, -1);
    }

    public void set_rate (double r) { rate = r; if (started) seek_to (position_ms ()); }

    public void set_volume (int pct, bool muted) {
        if (bin == null) return;
        double v = pct / 100.0;
        bin.set ("volume", v * v * v);          // cubic: half-way sounds half as loud
        bin.set ("mute", muted);
    }

    /// Off for a song, whose cover would be shown as a film of one picture. Set before it's opened.
    public bool pictures {
        set { if (bin == null) return; uint f = 0; bin.get ("flags", out f); bin.set ("flags", value ? f | 1 : f & ~1); }
    }

    public int count (string what) { int n = 0; if (bin != null) bin.get ("n-" + what, out n); return n; }
    public int current (string what) { int n = -1; if (bin != null) bin.get ("current-" + what, out n); return n; }
    public void choose (string what, int i) { if (bin != null) bin.set ("current-" + what, i); }

    public string track_name (string what, int i) {
        Gst.TagList? tags = null;
        Signal.emit_by_name (bin, "get-" + what + "-tags", i, out tags);
        string? code = null, title = null;
        if (tags != null) { tags.get_string (Gst.Tags.LANGUAGE_CODE, out code); tags.get_string (Gst.Tags.TITLE, out title); }
        var name = language_name (code);
        return title != null && title.strip () != "" && title != name ? "%s (%s)".printf (name, title.strip ()) : name;
    }

    public bool subtitles_on {
        get { uint f = 0; if (bin != null) bin.get ("flags", out f); return (f & 4) != 0; }
        set { if (bin == null) return; uint f = 0; bin.get ("flags", out f); bin.set ("flags", value ? f | 4 : f & ~4); }
    }
}
