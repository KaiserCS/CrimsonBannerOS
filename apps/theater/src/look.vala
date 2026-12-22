// SPDX-License-Identifier: GPL-3.0-or-later
// How Theater Mode is drawn, from across the room: every measure is in units of a 1080-line screen ("24u" in
// data/theater.css, u (24) here), so a television of any size shows the same thing. Pictures are read on a thread of
// their own, films' stills made by Video.
namespace Theater {

public class Look : Object {
    /// Pixels to a unit.
    public static double factor = 1.0;
    private static Gtk.CssProvider? sheet;

    /// Fits the measures to a window this high; true when that changed them.
    public static bool fit (int width, int height) {
        if (width < 320 || height < 200) return false;
        // a window narrower than a television's shape is fitted by its width
        double f = double.min (height / 1080.0, width / 1500.0).clamp (0.4, 4.0);
        if (sheet != null && (f - factor).abs () < 0.01) return false;
        factor = f;
        load ();
        return true;
    }

    private static void load () {
        if (sheet == null) {
            sheet = new Gtk.CssProvider ();
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), sheet, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 11);
        }
        try {
            var text = (string) resources_lookup_data ("/org/redstaros/Theater/theater.css", ResourceLookupFlags.NONE).get_data ();
            sheet.load_from_string (glass () + new Regex ("(-?\\d+(?:\\.\\d+)?)u\\b").replace_eval (text, -1, 0, 0, (m, to) => {
                char[] b = new char[double.DTOSTR_BUF_SIZE];
                to.append ((double.parse (m.fetch (1)) * factor).format (b, "%.2f"));
                to.append ("px");
                return false;
            }));
        } catch (Error e) { error ("theater: %s", e.message); }
    }

    /// The desktop's glass, in the person's tint and opacity, for the panes over the lit wall (.pane) and for those with
    /// more words, or with a film or a page under them (.pane.solid). High contrast has none.
    private static string glass () {
        if (Crimson.Theme.high_contrast_from_settings ()) return "";
        int r, g, b, opacity;
        Crimson.Theme.glass_from_settings (out r, out g, out b, out opacity);
        return Crimson.glass_css (".theater .pane", u (34))
            + ".theater .pane { background-color: %s; }\n".printf (Crimson.glass_colour (r, g, b, opacity))
            + ".theater .pane.solid { background-color: %s; }\n".printf (Crimson.window_glass_colour (r, g, b, opacity));
    }

    public static bool moves () { return Gtk.Settings.get_default ().gtk_enable_animations; }
}

/// Units as whole pixels.
public int u (double units) { return (int) Math.round (units * Look.factor); }

/// An adjustment taken to a new place, quickly, slowing as it arrives; at once with motion reduced.
public class Glide : Object {
    private Gtk.Adjustment adj;
    private Gtk.Widget clock;
    private uint tick;
    private double from;
    private double to;
    private int64 began;
    private const int64 LONG = 190000;

    public Glide (Gtk.Widget clock, Gtk.Adjustment adj) { this.clock = clock; this.adj = adj; to = adj.value; }

    /// Where it's going, or is.
    public double target { get { return tick != 0 ? to : adj.value; } }

    public void go (double where, bool at_once = false) {
        to = where;
        if (at_once || !Look.moves () || (where - adj.value).abs () < 1) { stop (); adj.value = where; return; }
        from = adj.value;
        began = 0;
        if (tick != 0) return;
        tick = clock.add_tick_callback ((w, c) => {
            if (began == 0) began = c.get_frame_time ();
            double t = double.min (1, (c.get_frame_time () - began) / (double) LONG);
            double left = 1 - t;
            adj.value = to - (to - from) * left * left * left;
            if (t < 1) return Source.CONTINUE;
            tick = 0;
            return Source.REMOVE;
        });
    }
    private void stop () { if (tick != 0) { clock.remove_tick_callback (tick); tick = 0; } }
}

// ── pictures ──

public delegate void Drawn (Gdk.Texture? picture);

private class ArtJob : Object {
    public string path;
    public int width;
    public int height;
    public Drawn then;
}

/// Pictures made to cover a size, a few at a time, kept while they may be wanted again.
public class Art : Object {
    private static ThreadPool<ArtJob>? pool;
    private static HashTable<string, Gdk.Texture>? kept;
    private const int KEEP = 500;

    public static void cover (string path, int width, int height, owned Drawn then) {
        if (kept == null) kept = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
        var had = kept.lookup (key (path, width, height));
        if (had != null) { then (had); return; }
        var job = new ArtJob ();
        job.path = path;
        job.width = width;
        job.height = height;
        job.then = (owned) then;
        try {
            if (pool == null) pool = new ThreadPool<ArtJob>.with_owned_data (read, 2, false);
            pool.add ((owned) job);
        } catch (ThreadError e) { warning ("theater: %s", e.message); }
    }

    private static string key (string path, int w, int h) { return "%dx%d %s".printf (w, h, path); }

    private static void read (owned ArtJob job) {
        Gdk.Pixbuf? p = null;
        try {
            int w = 0, h = 0;
            Gdk.Pixbuf.get_file_info (job.path, out w, out h);
            if (w > 0 && h > 0) {
                double s = double.min (1, double.max ((double) job.width / w, (double) job.height / h));
                p = new Gdk.Pixbuf.from_file_at_scale (job.path, int.max (1, (int) (w * s)), int.max (1, (int) (h * s)), false).apply_embedded_orientation ();
            }
        } catch (Error e) { }       // a broken picture is shown as a missing one
        Idle.add (() => {
            Gdk.Texture? t = p != null ? Gdk.Texture.for_pixbuf (p) : null;
            if (t != null) {
                if (kept.size () > KEEP) kept.remove_all ();
                kept.insert (key (job.path, job.width, job.height), t);
            }
            job.then (t);
            return Source.REMOVE;
        });
    }
}

/// A still from a video: Video's thumbnail of it, made now if there isn't one (crimson-video --thumbnail, a program
/// of its own, so a file that hangs a decoder takes nothing with it), one at a time.
public class Stills : Object {
    private static Queue<string>? waiting;
    private static HashTable<string, GenericArray<ArtJob>>? wanted;
    private static bool busy;

    public static void of (string video, int width, int height, owned Drawn then) {
        var file = Utility.video_thumb_file (video);
        if (FileUtils.test (file, FileTest.EXISTS)) { Art.cover (file, width, height, (owned) then); return; }
        if (wanted == null) {       // (not where they're declared: nothing ever makes a Stills, so that wouldn't run)
            wanted = new HashTable<string, GenericArray<ArtJob>> (str_hash, str_equal);
            waiting = new Queue<string> ();
        }
        var job = new ArtJob ();
        job.path = file;
        job.width = width;
        job.height = height;
        job.then = (owned) then;
        var list = wanted.lookup (video);
        if (list == null) {
            list = new GenericArray<ArtJob> ();
            wanted.insert (video, list);
            waiting.push_tail (video);
        }
        list.add (job);
        if (!busy) make.begin ();
    }

    private static async void make () {
        busy = true;
        while (!waiting.is_empty ()) {
            var video = waiting.pop_head ();
            try {
                var p = new Subprocess (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE, "crimson-video", "--thumbnail", video);
                yield p.wait_async ();
            } catch (Error e) { }   // no Video: the plain card stays
            var jobs = wanted.lookup (video);
            wanted.steal (video);
            if (jobs != null) foreach (var j in jobs)
                if (FileUtils.test (j.path, FileTest.EXISTS)) Art.cover (j.path, j.width, j.height, (owned) j.then);
        }
        busy = false;
    }
}

/// A widget with others over it. (Gtk.Overlay can't be subclassed.)
public class Layers : Gtk.Widget {
    private Gtk.Overlay over = new Gtk.Overlay ();
    public Gtk.Widget? child { get { return over.child; } set { over.child = value; } }

    construct {
        layout_manager = new Gtk.BinLayout ();
        over.set_parent (this);
    }

    public void add_overlay (Gtk.Widget w) { over.add_overlay (w); }

    public override void dispose () {
        if (over.parent != null) over.unparent ();
        base.dispose ();
    }
}

}
