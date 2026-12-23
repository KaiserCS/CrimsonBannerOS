// SPDX-License-Identifier: GPL-3.0-or-later
// Video's thumbnails, for the playlist and "Carry on watching": each made by `crimson-video --thumbnail VIDEO`, a
// process of its own, so a video that hangs or crashes its decoder takes nothing else with it, and kept where the
// freedesktop.org thumbnail specification says (~/.cache/thumbnails/large), where Files finds them too. The window
// reads one from there while it's up to date, has the next made otherwise (one at a time, each in 20 seconds at
// most), and shows the video's icon until then, or for good when no picture can be made.
using Utility;

/// crimson-video --thumbnail VIDEO: a frame of the video, made small and written to the thumbnail cache. Its exit
/// code: 0 made, 1 no picture could be had from it, 2 GStreamer's parts are missing.
int make_video_thumbnail (string path) {
    Posix.nice (10);            // the video playing in the window comes first
    Posix.alarm (25);           // and a decoder that hangs ends with the process, even once the window has gone
    unowned string[]? none = null;
    Gst.init (ref none);
    var mtime = video_modified (path);
    if (mtime < 0) return 1;
    var bin = Gst.ElementFactory.make ("playbin", null);
    if (bin == null) return 2;
    Gst.App.Sink sink;
    try {
        var frames = (Gst.Bin) Gst.parse_bin_from_description ("videoconvert ! videoscale ! video/x-raw,format=RGB,pixel-aspect-ratio=1/1 ! appsink name=frames sync=false", true);
        sink = (Gst.App.Sink) frames.get_by_name ("frames");
        bin.set ("video-sink", frames);
    } catch (Error e) { return 2; }
    bin.set ("flags", 1);       // the picture only: no sound, no subtitles
    bin.set ("audio-sink", Gst.ElementFactory.make ("fakesink", null));
    bin.set ("uri", File.new_for_path (path).get_uri ());
    bin.set_state (Gst.State.PAUSED);
    if (!settled (bin, 8)) { bin.set_state (Gst.State.NULL); return 1; }
    int64 length = 0;
    if (!bin.query_duration (Gst.Format.TIME, out length)) length = 0;
    // the first frame that isn't flat; the most varied of them, when they all are
    Gdk.Pixbuf? best = null;
    double best_variety = -1;
    foreach (var at in video_thumb_times (length / 1000000)) {
        // the frame at each place itself (the nearest key frame can be far off, even the very first); the start is
        // where it is already
        if (at > 0 && (!bin.seek_simple (Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, at * 1000000) || !settled (bin, 4))) continue;
        var pb = frame_picture (sink.try_pull_preroll (2 * Gst.SECOND));
        if (pb == null) continue;
        var v = video_frame_variety (pb.get_pixels_with_length (), pb.width, pb.height, pb.rowstride, pb.n_channels);
        if (v > best_variety) { best = pb; best_variety = v; }
        if (v >= VIDEO_FRAME_FLAT) break;
    }
    bin.set_state (Gst.State.NULL);
    if (best == null) return 1;
    // written beside its place and moved there whole, as the specification asks, readable by this person only
    var file = video_thumb_file (path);
    var part = "%s.%d.part".printf (file, (int) Posix.getpid ());
    try {
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        best.savev (part, "png", { "tEXt::Thumb::URI", "tEXt::Thumb::MTime", "tEXt::Software" },
                    { File.new_for_path (path).get_uri (), mtime.to_string (), "Crimson Banner OS Video" });
        FileUtils.chmod (part, 0600);
        if (FileUtils.rename (part, file) != 0) { FileUtils.unlink (part); return 1; }
    } catch (Error e) { FileUtils.unlink (part); return 1; }
    return 0;
}

/// Waits (at most `seconds`) for the pipeline to finish changing state: true once it has a frame to show.
private bool settled (Gst.Element bin, int seconds) {
    Gst.State state, pending;
    return bin.get_state (out state, out pending, seconds * Gst.SECOND) == Gst.StateChangeReturn.SUCCESS;
}

/// The appsink's frame (RGB, square pixels), made to fit the thumbnail's size.
private Gdk.Pixbuf? frame_picture (Gst.Sample? s) {
    if (s == null || s.get_buffer () == null || s.get_caps () == null) return null;
    unowned Gst.Structure st = s.get_caps ().get_structure (0);
    int w = 0, h = 0;
    if (!st.get_int ("width", out w) || !st.get_int ("height", out h) || w <= 0 || h <= 0) return null;
    int stride = (w * 3 + 3) & ~3;          // GStreamer's rows of RGB start on 4 bytes
    Gst.MapInfo map;
    var buf = s.get_buffer ();
    if (!buf.map (out map, Gst.MapFlags.READ)) return null;
    var bytes = new Bytes (map.data);
    buf.unmap (map);
    if (bytes.get_size () < (size_t) stride * (h - 1) + w * 3) return null;
    var full = new Gdk.Pixbuf.from_bytes (bytes, Gdk.Colorspace.RGB, false, 8, w, h, stride);
    int tw, th;
    video_thumb_fit (w, h, VIDEO_THUMB_SIZE, out tw, out th);
    return tw == w && th == h ? full : full.scale_simple (tw, th, Gdk.InterpType.BILINEAR);
}

/// The window's thumbnails: read from the cache, or made by `crimson-video --thumbnail`, one at a time.
class VideoThumbs : Object {
    private HashTable<string, Gdk.Texture> made = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private GenericSet<string> asked = new GenericSet<string> (str_hash, str_equal);
    private Queue<string> waiting = new Queue<string> ();
    private bool busy;
    /// the samples' thumbnails are drawn and given (put), never made
    public bool sample;
    public signal void ready (string path, Gdk.Texture texture);

    public Gdk.Texture? lookup (string path) { return made.lookup (path); }

    public void put (string path, Gdk.Texture texture) { made.insert (path, texture); ready (path, texture); }

    /// Asks for a video's thumbnail; `ready` says when it's there (once, the first time it's asked for).
    public void want (string path) {
        if (sample || asked.contains (path)) return;
        asked.add (path);
        if (dvd_at (path)) return;              // a DVD starts at its menu, or a warning: it keeps the icon
        waiting.push_tail (path);
        if (!busy) next.begin ();
    }

    private async void next () {
        busy = true;
        string? exe = null;
        try { exe = FileUtils.read_link ("/proc/self/exe"); } catch (FileError e) { }
        string? path;
        do {
            Idle.add (next.callback);       // the list built first, and the window drawn between one and the next
            yield;
            if ((path = waiting.pop_head ()) == null) break;
            var t = cached (path);
            if (t == null && exe != null) {
                string said;
                if ((yield run_to_end ({ exe, "--thumbnail", path }, 20, out said)) == 0) t = cached (path);
            }
            if (t != null) put (path, t);
        } while (true);
        busy = false;
    }

    /// The video's thumbnail from the cache, the biggest there, if it was made since the video last changed.
    private static Gdk.Texture? cached (string path) {
        var mtime = video_modified (path);
        if (mtime < 0) return null;
        foreach (var size in new string[] { "x-large", "large", "normal" }) {
            var file = video_thumb_file (path, size);
            if (!FileUtils.test (file, FileTest.IS_REGULAR)) continue;
            try {
                var pb = new Gdk.Pixbuf.from_file (file);
                if (pb.get_option ("tEXt::Thumb::MTime") == mtime.to_string ()) return Gdk.Texture.for_pixbuf (pb);
            } catch (Error e) { }
        }
        return null;
    }
}

/// A video's picture in a list: its thumbnail, cropped to fill the frame, or the video's icon until it's made (and
/// for good, when it can't be). Decoration only: the row beside it names the video.
class VideoThumb : Gtk.Box {
    private string path;
    private Gtk.Image icon = new Gtk.Image.from_icon_name ("video-x-generic-symbolic");
    private Gtk.Picture picture = new Gtk.Picture ();

    public VideoThumb (VideoThumbs thumbs, string path, int width, int height) {
        this.path = path;
        add_css_class ("video-thumb");
        overflow = Gtk.Overflow.HIDDEN;         // the picture inside the rounded corners
        set_size_request (width, height);
        valign = Gtk.Align.CENTER;
        hexpand = false;                        // the frame fills it, and it stays its own size in the row
        var frame = new Gtk.Overlay ();
        frame.hexpand = true;
        icon.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        frame.child = icon;
        picture.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        picture.content_fit = Gtk.ContentFit.COVER;
        picture.can_shrink = true;
        frame.add_overlay (picture);            // an overlay: the picture's own size isn't the frame's
        append (frame);
        thumbs.ready.connect (on_ready);
        var t = thumbs.lookup (path);
        if (t != null) show_picture (t); else thumbs.want (path);
    }

    private void on_ready (string p, Gdk.Texture t) { if (p == path) show_picture (t); }

    private void show_picture (Gdk.Texture t) {
        picture.paintable = t;
        icon.visible = false;
    }
}
