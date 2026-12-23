// SPDX-License-Identifier: GPL-3.0-or-later
// The whole-screen views: a film, with its controls at the foot while they're wanted, and the person's pictures.
namespace Theater {

/// A film on the screen. The window plays it (window.vala); this shows it.
public class FilmScreen : Layers {
    public Gtk.Picture picture = new Gtk.Picture ();
    public signal void pressed (double x, double y);
    public signal void pointed (double x, double y);
    /// A DVD's menu is up: the picture is what's worked, so the controls keep off it.
    public bool menu;
    public signal void seek_to (int64 ms);
    private Gtk.Revealer foot = new Gtk.Revealer ();
    private Gtk.Label title = new Gtk.Label ("");
    private Gtk.Label sub = new Gtk.Label ("");
    private Gtk.Label now = new Gtk.Label ("0:00");
    private Gtk.Label left = new Gtk.Label ("");
    private Gtk.Label ends = new Gtk.Label ("");
    private Gtk.Image state = new Gtk.Image ();
    private Gtk.Scale bar = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1000, 1);
    private Gtk.Label next = new Gtk.Label ("");
    private int64 length;
    private bool setting;
    private uint hiding;

    construct {
        add_css_class ("film-screen");
        picture.content_fit = Gtk.ContentFit.CONTAIN;
        picture.can_shrink = true;
        child = picture;
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.add_css_class ("film-foot");
        b.add_css_class ("pane");
        b.add_css_class ("solid");
        title.add_css_class ("film-title");
        title.xalign = 0;
        title.ellipsize = Pango.EllipsizeMode.END;
        sub.add_css_class ("film-sub");
        sub.xalign = 0;
        sub.ellipsize = Pango.EllipsizeMode.END;
        b.append (title);
        b.append (sub);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (24));
        row.add_css_class ("film-row");
        state.pixel_size = u (44);
        row.append (state);
        now.add_css_class ("film-time");
        row.append (now);
        bar.hexpand = true;
        bar.valign = Gtk.Align.CENTER;
        bar.can_focus = false;
        bar.add_css_class ("film-bar");
        bar.update_property (Gtk.AccessibleProperty.LABEL, "Place in the film", -1);
        bar.value_changed.connect (() => { if (!setting && length > 0) seek_to ((int64) (bar.get_value () / 1000 * length)); });
        row.append (bar);
        left.add_css_class ("film-time");
        row.append (left);
        b.append (row);
        ends.add_css_class ("film-ends");
        ends.xalign = 1;
        b.append (ends);
        foot.child = b;
        foot.valign = Gtk.Align.END;
        foot.transition_type = Gtk.RevealerTransitionType.CROSSFADE;
        foot.transition_duration = 160;
        add_overlay (foot);
        next.add_css_class ("film-next");
        next.add_css_class ("pane");
        next.add_css_class ("solid");
        next.halign = Gtk.Align.END;
        next.valign = Gtk.Align.START;
        next.visible = false;
        add_overlay (next);
        var click = new Gtk.GestureClick ();
        click.released.connect ((n, x, y) => pressed (x, y));
        picture.add_controller (click);
        var pointer = new Utility.VideoPointer ();
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => { if (!pointer.moved (x, y)) return; if (menu) { set_cursor (null); pointed (x, y); } else show_foot (); });
        add_controller (motion);
    }

    public void begin (string title, string sub) {
        this.title.label = title;
        this.sub.label = sub;
        this.sub.visible = sub != "";
        next.visible = false;
        menu = false;
        progress (0, 0, true);
        show_foot ();
    }

    public void progress (int64 at, int64 length, bool playing, DateTime? time = null) {
        this.length = length;
        now.label = Utility.video_time_text (at);
        left.label = length > 0 ? "−" + Utility.video_time_text (length - at) : "";
        ends.label = length > 0 && playing ? "Ends at " + (time ?? new DateTime.now_local ()).add_seconds ((length - at) / 1000.0).format (clock_format ()).strip () : playing ? "" : "Paused";
        state.icon_name = playing ? "media-playback-start-symbolic" : "media-playback-pause-symbolic";
        setting = true;
        bar.set_value (length > 0 ? at * 1000.0 / length : 0);
        setting = false;
        if (!playing && !menu) { foot.reveal_child = true; stop_hiding (); }
        else if (foot.reveal_child && hiding == 0) show_foot ();
    }

    public void up_next (string? words) { next.visible = words != null; next.label = words ?? ""; }

    /// The controls, for as long as they're wanted.
    public void show_foot () {
        if (menu) { hide_foot (); return; }
        foot.reveal_child = true;
        set_cursor (null);
        stop_hiding ();
        hiding = Timeout.add (3500, () => { hiding = 0; foot.reveal_child = false; set_cursor (new Gdk.Cursor.from_name ("none", null)); return Source.REMOVE; });
    }
    public bool foot_shown { get { return foot.reveal_child; } }
    public void hide_foot () { stop_hiding (); foot.reveal_child = false; }
    private void stop_hiding () { if (hiding != 0) { Source.remove (hiding); hiding = 0; } }
}

/// The desktop's 12- or 24-hour clock (Settings → Time).
public string clock_format () {
    try {
        var p = new Json.Parser ();
        p.load_from_file (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json"));
        var o = p.get_root ().get_object ();
        if (o.get_boolean_member_with_default ("Clock24h", false)) return "%H:%M";
    } catch (Error e) { }
    return "%-I:%M %p";
}

/// The person's pictures, one at a time.
public class PictureScreen : Layers {
    private Gtk.Picture picture = new Gtk.Picture ();
    private Gtk.Label words = new Gtk.Label ("");
    private string[] files = {};
    private int at;
    private uint show_timer;
    public signal void changed (bool slideshow);

    construct {
        add_css_class ("film-screen");
        picture.content_fit = Gtk.ContentFit.CONTAIN;
        picture.can_shrink = true;
        child = picture;
        words.add_css_class ("picture-words");
        words.add_css_class ("pane");
        words.add_css_class ("solid");
        words.halign = Gtk.Align.CENTER;
        words.valign = Gtk.Align.END;
        words.ellipsize = Pango.EllipsizeMode.MIDDLE;
        add_overlay (words);
    }

    public void open (string[] files, int at) { this.files = files; show_at (at); }

    private void show_at (int i) {
        if (files.length == 0) return;
        at = (i + files.length) % files.length;
        var file = files[at];
        words.label = "%s   %d of %d%s".printf (Path.get_basename (file), at + 1, files.length, slideshow ? "   Slideshow" : "");
        words.visible = !slideshow;
        picture.update_property (Gtk.AccessibleProperty.LABEL, words.label, -1);
        // read at the screen's size: a camera's picture is many times that
        var native = get_native ();
        double scale = native != null ? native.get_surface ().scale : 1;
        int w = (int) (int.max (get_width (), u (1920)) * scale), h = (int) (int.max (get_height (), u (1080)) * scale);
        read.begin (file, w, h);
    }

    private async void read (string file, int w, int h) {
        try {
            var stream = yield File.new_for_path (file).read_async ();
            var p = yield new Gdk.Pixbuf.from_stream_at_scale_async (stream, w, h, true);
            if (files.length > 0 && files[at] == file) picture.paintable = Gdk.Texture.for_pixbuf (p.apply_embedded_orientation ());
        } catch (Error e) {
            if (files.length == 0 || files[at] != file) return;
            picture.paintable = null;
            words.label = "%s can't be shown: %s".printf (Path.get_basename (file), e.message);
            words.visible = true;
        }
    }

    public bool slideshow { get { return show_timer != 0; } }
    public void set_slideshow (bool on) {
        if (show_timer != 0) { Source.remove (show_timer); show_timer = 0; }
        if (on) show_timer = Timeout.add_seconds (7, () => { show_at (at + 1); return Source.CONTINUE; });
        show_at (at);
        changed (on);
    }
    public void step (int by) {
        bool on = slideshow;
        if (on) { Source.remove (show_timer); show_timer = 0; }
        show_at (at + by);
        if (on) set_slideshow (true);
    }
    public void close () {
        if (slideshow) set_slideshow (false);
        files = {};
        picture.paintable = null;
    }
}

}
