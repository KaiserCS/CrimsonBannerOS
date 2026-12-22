// SPDX-License-Identifier: GPL-3.0-or-later
// Image Viewer: a picture and the rest of its folder (arrow keys, the thumbnail strip); fit (large pictures shrunk to
// the window) or zoom to fit (every picture filling it), actual size, wheel zoom anchored at the pointer, dragging or
// Ctrl+arrows to pan; turning and flipping (the camera's EXIF orientation honoured), saving them into the file;
// slideshow, full screen, rename, Trash, wallpaper and Paint (through the shell).
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.ImageViewer", args, (app, sample) => new ViewerWindow (app, sample));
}

/// The picture: drawn turned, flipped and zoomed; centred when it fits, scrolled when it doesn't.
class Stage : Gtk.Widget {
    public Gdk.Texture? texture;
    public int rot;                 // 0, 90, 180, 270, clockwise
    public bool flip_h;
    public bool flip_v;             // applied before turning
    public double zoom = 1;
    public bool fit = true;
    public bool fill;               // fitting enlarges small pictures too
    public double sx;
    public double sy;               // scrolled, in drawn pixels, when the picture is larger than the stage
    public bool mounted = true;     // a fitted picture is shown as a print on a white mount; not in full screen
    public signal void changed ();

    private double drag_x;
    private double drag_y;
    private double pointer_x;
    private double pointer_y;

    construct {
        focusable = true;
        hexpand = true;
        vexpand = true;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("viewer-stage");
        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect (() => { drag_x = sx; drag_y = sy; grab_focus (); });
        drag.drag_update.connect ((dx, dy) => { sx = drag_x - dx; sy = drag_y - dy; clamp (); queue_draw (); });
        add_controller (drag);
        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => {
            if (n != 2 || texture == null) return;
            if (fit) set_zoom (1, x, y); else { fit = true; refit (); }
        });
        add_controller (click);
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => { pointer_x = x; pointer_y = y; });
        add_controller (motion);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        wheel.scroll.connect ((dx, dy) => {
            if (texture == null) return false;
            set_zoom (dy < 0 ? zoom * 1.15 : zoom / 1.15, pointer_x, pointer_y);
            return true;
        });
        add_controller (wheel);
    }

    public bool sideways { get { return rot % 180 != 0; } }
    /// The white border of a mounted print, and the room left round it for its shadow.
    private const double MOUNT = 10;
    private const double ROOM = 28;
    private double inset { get { return mounted ? MOUNT + ROOM : 2; } }
    private double shown_w { get { return texture == null ? 0 : (sideways ? texture.height : texture.width) * zoom; } }
    private double shown_h { get { return texture == null ? 0 : (sideways ? texture.width : texture.height) * zoom; } }

    /// Where the picture's top-left corner is drawn.
    private void origin (out double x0, out double y0) {
        double w = get_width (), h = get_height ();
        x0 = shown_w <= w ? (w - shown_w) / 2 : -sx;
        y0 = shown_h <= h ? (h - shown_h) / 2 : -sy;
    }

    private void clamp () {
        sx = sx.clamp (0, double.max (0, shown_w - get_width ()));
        sy = sy.clamp (0, double.max (0, shown_h - get_height ()));
    }

    public void refit () {
        if (texture != null && fit) zoom = fit_zoom (texture.width, texture.height, rot, get_width () - 2 * inset, get_height () - 2 * inset, fill);
        clamp ();
        queue_draw ();
        changed ();
    }

    /// Zooms, keeping the point under (ax, ay) where it is.
    public void set_zoom (double z, double ax, double ay) {
        if (texture == null) return;
        z = clamp_zoom (z);
        double x0, y0;
        origin (out x0, out y0);
        double ix = (ax - x0) / zoom, iy = (ay - y0) / zoom;
        fit = false;
        zoom = z;
        sx = ix * z - ax;
        sy = iy * z - ay;
        clamp ();
        queue_draw ();
        changed ();
    }

    public void zoom_centre (double z) { set_zoom (z, get_width () / 2.0, get_height () / 2.0); }

    /// Moves a zoomed picture by a share of the stage.
    public void pan (double dx, double dy) {
        sx += dx * get_width ();
        sy += dy * get_height ();
        clamp ();
        queue_draw ();
    }

    public override void size_allocate (int width, int height, int baseline) {
        if (fit) refit (); else clamp ();
    }

    public override void snapshot (Gtk.Snapshot s) {
        if (texture == null) return;
        double x0, y0;
        origin (out x0, out y0);
        float w = (float) (texture.width * zoom), h = (float) (texture.height * zoom);
        if (mounted && shown_w <= get_width () && shown_h <= get_height ()) mount (s, x0, y0);
        s.save ();
        Graphene.Point centre = { (float) (x0 + shown_w / 2), (float) (y0 + shown_h / 2) };
        s.translate (centre);
        s.rotate (rot);
        s.scale (flip_h ? -1 : 1, flip_v ? -1 : 1);
        var rect = Graphene.Rect ();
        rect.init (-w / 2, -h / 2, w, h);
        s.append_scaled_texture (texture, zoom >= 2 ? Gsk.ScalingFilter.NEAREST : Gsk.ScalingFilter.TRILINEAR, rect);
        s.restore ();
    }

    /// A print's white mount and its shadow on the felt, behind a picture that fits; high contrast draws a white edge only.
    private void mount (Gtk.Snapshot s, double x0, double y0) {
        var box = Graphene.Rect ();
        box.init ((float) (x0 - MOUNT), (float) (y0 - MOUNT), (float) (shown_w + 2 * MOUNT), (float) (shown_h + 2 * MOUNT));
        var outline = Gsk.RoundedRect ();
        outline.init_from_rect (box, 2);
        var root = get_root () as Gtk.Widget;
        if (root != null && root.has_css_class ("high-contrast")) {
            var edge = Gdk.RGBA ();
            edge.parse ("white");
            float[] widths = { 2, 2, 2, 2 };
            Gdk.RGBA[] colours = { edge, edge, edge, edge };
            s.append_border (outline, widths, colours);
            return;
        }
        var shade = Gdk.RGBA ();
        shade.parse ("rgba(0, 0, 0, 0.55)");
        s.append_outset_shadow (outline, shade, 0, 6, 2, 14);
        var paper = Gdk.RGBA ();
        paper.parse ("#FBFAF6");
        s.append_color (paper, box);
    }
}

class ViewerWindow : Gtk.ApplicationWindow, Opener {
    private string[] files = {};
    private int index = -1;
    private string? path;
    private Gdk.Pixbuf? pixbuf;
    private Stage stage = new Stage ();
    private Gtk.Label hint;
    private Gtk.Label zoom_label = new Gtk.Label ("");
    private Gtk.Label status = new Gtk.Label ("No image");
    private Gtk.Box tools;
    private Gtk.Box status_bar;
    private Gtk.Box sheet;
    private Gtk.ScrolledWindow strip_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    private Gtk.Button slide_button;
    private Gtk.MenuButton more;
    private uint slideshow;
    private bool strip_wanted = true;
    private bool full;
    private int generation;
    private KeyFile settings = new KeyFile ();
    private string settings_file = Path.build_filename (config_dir (), "image-viewer.ini");

    public ViewerWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Image Viewer");
        set_default_size (1000, 700);
        try { settings.load_from_file (settings_file, KeyFileFlags.NONE); stage.fill = settings.get_boolean ("view", "zoom-to-fit"); }
        catch (Error e) { }

        Crimson.glass_window (this);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        tools = build_tools ();
        root.append (tools);
        var work = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        sheet = Crimson.deck_sheet (work, "under-bar over-foot");
        root.append (sheet);

        var overlay = new Gtk.Overlay ();
        overlay.vexpand = true;
        overlay.child = stage;
        hint = new Gtk.Label ("Open a picture (Ctrl+O) or drag one here");
        hint.add_css_class ("viewer-hint");
        hint.can_target = false;
        overlay.add_overlay (hint);
        work.append (overlay);
        stage.changed.connect (update_status);

        strip.add_css_class ("viewer-strip");
        strip_scroll.child = strip;
        strip_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        strip_scroll.height_request = 100;
        strip_scroll.visible = false;
        work.append (strip_scroll);

        status_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        status_bar.add_css_class ("viewer-status");
        Crimson.on_glass (status_bar);
        status.add_css_class ("caption");
        status.xalign = 0;
        status.ellipsize = Pango.EllipsizeMode.END;
        status_bar.append (status);
        root.append (status_bar);
        child = root;

        add_actions ();
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (keys);

        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((v, x, y) => {
            var list = (Gdk.FileList) v.get_boxed ();
            foreach (var f in list.get_files ()) if (f.get_path () != null && is_image (f.get_path ())) { open_path (f.get_path ()); return true; }
            return false;
        });
        stage.add_controller (drop);
        close_request.connect (() => { stop_slideshow (); generation++; return false; });

        if (sample) make_sample ();
        stage.grab_focus ();
    }

    // ── the toolbar ──

    private Gtk.Button tool (string icon, string tip, string action, string? text = null) {
        var b = new Gtk.Button ();
        if (text != null) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            if (icon.length > 0) row.append (new Gtk.Image.from_icon_name (icon));
            row.append (new Gtk.Label (text));
            b.child = row;
        } else b.icon_name = icon;
        b.add_css_class ("flat");
        b.tooltip_text = tip;
        b.action_name = "win." + action;
        b.focusable = false;
        return b;
    }

    private Gtk.Separator gap () {
        var s = new Gtk.Separator (Gtk.Orientation.VERTICAL);
        s.margin_start = 4; s.margin_end = 4; s.margin_top = 6; s.margin_bottom = 6;
        return s;
    }

    private Gtk.Box build_tools () {
        var t = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        t.add_css_class ("viewer-tools");
        Crimson.on_glass (t);
        t.append (tool ("document-open-symbolic", "Open a picture (Ctrl+O)", "open", "Open…"));
        t.append (tool ("go-previous-symbolic", "Previous picture (Left)", "prev"));
        t.append (tool ("go-next-symbolic", "Next picture (Right)", "next"));
        t.append (gap ());
        t.append (tool ("object-rotate-left-symbolic", "Turn left (Shift+R)", "rotl"));
        t.append (tool ("object-rotate-right-symbolic", "Turn right (R)", "rotr"));
        t.append (tool ("object-flip-horizontal-symbolic", "Flip horizontally (H)", "fliph"));
        t.append (tool ("object-flip-vertical-symbolic", "Flip vertically (V)", "flipv"));
        t.append (gap ());
        t.append (tool ("", "Fit large pictures to the window; small ones stay their size (F)", "fit", "Fit"));
        t.append (tool ("", "Zoom every picture to fill the window, enlarging small ones (Shift+F)", "zoomfit", "Zoom to fit"));
        t.append (tool ("", "Actual size (0)", "actual", "100%"));
        t.append (tool ("zoom-out-symbolic", "Zoom out (-)", "zoomout"));
        t.append (tool ("zoom-in-symbolic", "Zoom in (+)", "zoomin"));
        zoom_label.add_css_class ("lcd-digits");
        var readout = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        readout.add_css_class ("lcd-glass");
        readout.add_css_class ("zoom");
        readout.valign = Gtk.Align.CENTER;
        readout.append (zoom_label);
        t.append (readout);
        t.append (gap ());
        slide_button = tool ("media-playback-start-symbolic", "Start or stop the slideshow (S)", "slideshow", "Slideshow");
        t.append (slide_button);
        t.append (tool ("view-fullscreen-symbolic", "Full screen (F11)", "fullscreen"));
        t.append (tool ("view-grid-symbolic", "Show or hide the thumbnails (T)", "thumbs"));
        var spring = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        spring.hexpand = true;
        t.append (spring);
        t.append (tool ("applications-graphics-symbolic", "Edit in Paint (E)", "paint", "Edit in Paint"));
        var menu = new Menu ();
        menu.append ("Rename…", "win.rename");
        menu.append ("Move to Trash", "win.trash");
        var second = new Menu ();
        second.append ("Set as wallpaper", "win.wallpaper");
        second.append ("Copy file path", "win.copypath");
        second.append ("Save turned or flipped picture", "win.saverot");
        menu.append_section (null, second);
        more = new Gtk.MenuButton ();
        more.icon_name = "view-more-symbolic";
        more.tooltip_text = "More for this picture";
        more.menu_model = menu;
        more.add_css_class ("flat");
        more.focusable = false;
        t.append (more);
        return t;
    }

    private void add_actions () {
        string[] names = { "open", "prev", "next", "rotl", "rotr", "fliph", "flipv", "fit", "zoomfit", "actual", "zoomin",
                           "zoomout", "slideshow", "fullscreen", "thumbs", "paint", "rename", "trash", "wallpaper",
                           "copypath", "saverot" };
        foreach (var n in names) {
            var a = new SimpleAction (n, null);
            a.activate.connect (() => command (n));
            add_action (a);
        }
    }

    private void command (string cmd) {
        switch (cmd) {
        case "open": open_dialog (); break;
        case "prev": go (-1); break;
        case "next": go (1); break;
        case "rotl": turn (-90); break;
        case "rotr": turn (90); break;
        case "fliph": if (stage.sideways) stage.flip_v = !stage.flip_v; else stage.flip_h = !stage.flip_h; stage.refit (); break;
        case "flipv": if (stage.sideways) stage.flip_h = !stage.flip_h; else stage.flip_v = !stage.flip_v; stage.refit (); break;
        case "fit": set_fit (false); break;
        case "zoomfit": set_fit (true); break;
        case "actual": stage.zoom_centre (1); break;
        case "zoomin": stage.zoom_centre (stage.zoom * 1.25); break;
        case "zoomout": stage.zoom_centre (stage.zoom / 1.25); break;
        case "slideshow": if (slideshow != 0) stop_slideshow (); else start_slideshow (); break;
        case "fullscreen": toggle_full (); break;
        case "thumbs": strip_wanted = !strip_wanted; show_strip (); break;
        case "paint":
            if (path != null && !shell_open_app ("paint", path)) say ("Paint is part of the Crimson Banner desktop; it isn't running here.");
            break;
        case "rename": rename (); break;
        case "trash": trash (); break;
        case "wallpaper":
            if (path != null) say (shell_call ("SetWallpaper", new Variant ("(s)", path)) ? "Wallpaper changed." : "The wallpaper is the Crimson Banner desktop's; it isn't running here.");
            break;
        case "copypath": if (path != null) get_clipboard ().set_text (path); break;
        case "saverot": save_turned (); break;
        }
    }

    private bool on_key (uint key, uint code, Gdk.ModifierType mods) {
        if (get_focus () is Gtk.Text) return false;          // typing a new name
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0, shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        if (ctrl && (key == Gdk.Key.Left || key == Gdk.Key.Right || key == Gdk.Key.Up || key == Gdk.Key.Down)) {
            double step = shift ? 0.8 : 0.2;
            stage.pan (key == Gdk.Key.Left ? -step : key == Gdk.Key.Right ? step : 0, key == Gdk.Key.Up ? -step : key == Gdk.Key.Down ? step : 0);
            return true;
        }
        if (ctrl && (key == Gdk.Key.o || key == Gdk.Key.O)) { command ("open"); return true; }
        if (ctrl) return false;
        string? cmd = null;
        switch (key) {
        case Gdk.Key.Left: case Gdk.Key.Page_Up: cmd = "prev"; break;
        case Gdk.Key.Right: case Gdk.Key.Page_Down: case Gdk.Key.space: cmd = "next"; break;
        case Gdk.Key.R: cmd = "rotl"; break;
        case Gdk.Key.r: cmd = "rotr"; break;
        case Gdk.Key.l: case Gdk.Key.L: cmd = "rotl"; break;
        case Gdk.Key.h: case Gdk.Key.H: cmd = "fliph"; break;
        case Gdk.Key.v: case Gdk.Key.V: cmd = "flipv"; break;
        case Gdk.Key.F: cmd = "zoomfit"; break;
        case Gdk.Key.f: case 0x39: cmd = "fit"; break;
        case 0x30: case Gdk.Key.KP_0: cmd = "actual"; break;
        case Gdk.Key.plus: case Gdk.Key.equal: case Gdk.Key.KP_Add: cmd = "zoomin"; break;
        case Gdk.Key.minus: case Gdk.Key.KP_Subtract: cmd = "zoomout"; break;
        case Gdk.Key.s: case Gdk.Key.S: cmd = "slideshow"; break;
        case Gdk.Key.t: case Gdk.Key.T: cmd = "thumbs"; break;
        case Gdk.Key.e: case Gdk.Key.E: cmd = "paint"; break;
        case Gdk.Key.F2: cmd = "rename"; break;
        case Gdk.Key.Delete: cmd = "trash"; break;
        case Gdk.Key.F11: cmd = "fullscreen"; break;
        case Gdk.Key.Home: if (files.length > 0) go_to (0); return true;
        case Gdk.Key.End: if (files.length > 0) go_to (files.length - 1); return true;
        case Gdk.Key.Escape:
            if (slideshow != 0) stop_slideshow (); else if (full) toggle_full ();
            return true;
        }
        if (cmd == null) return false;
        command (cmd);
        return true;
    }

    // ── opening ──

    /// Shows a picture, and lets you browse the others in its folder.
    public void open_path (string given) {
        var p = File.new_for_path (given).get_path () ?? given;
        files = images_in (Path.get_dirname (p));
        index = -1;
        for (int i = 0; i < files.length; i++) if (files[i] == p) index = i;
        if (index < 0) { files += p; index = files.length - 1; }
        build_strip ();
        if (!show (files[index])) say ("Couldn't open that picture.");
    }

    private bool show (string file) {
        Gdk.Pixbuf pb;
        try { pb = new Gdk.Pixbuf.from_file (file); }
        catch (Error e) { return false; }
        pixbuf = pb;
        path = file;
        int origin = 1;
        var o = pb.get_option ("orientation");
        if (o != null) origin = int.parse (o);
        int rot; bool fh, fv;
        orientation (origin, out rot, out fh, out fv);
        stage.rot = rot; stage.flip_h = fh; stage.flip_v = fv;
        stage.texture = Gdk.Texture.for_pixbuf (pb);
        stage.fit = true;
        stage.sx = 0; stage.sy = 0;
        hint.visible = false;
        title = Path.get_basename (file) + " - Image Viewer";
        stage.refit ();
        sync_strip ();
        update_status ();
        return true;
    }

    private void go_to (int i) {
        if (files.length == 0) return;
        i = ((i % files.length) + files.length) % files.length;
        index = i;
        if (show (files[i])) return;
        // unreadable: dropped from the list, and on to the next (once)
        drop_at (i);
        if (files.length == 0) { clear (); return; }
        index = int.min (i, files.length - 1);
        if (!show (files[index])) clear ();
    }

    private void go (int delta) { if (files.length > 1) go_to (index + delta); }

    private void drop_at (int i) {
        string[] rest = {};
        for (int k = 0; k < files.length; k++) if (k != i) rest += files[k];
        files = rest;
        var c = strip.get_first_child ();
        for (int k = 0; k < i && c != null; k++) c = c.get_next_sibling ();
        if (c != null) strip.remove (c);
        show_strip ();
    }

    private void clear () {
        pixbuf = null;
        path = null;
        stage.texture = null;
        stage.queue_draw ();
        hint.visible = true;
        index = -1;
        stop_slideshow ();
        title = "Image Viewer";
        update_status ();
    }

    private void open_dialog () {
        var d = new Gtk.FileDialog ();
        d.title = "Open a picture";
        var f = new Gtk.FileFilter ();
        f.name = "Pictures";
        f.add_pixbuf_formats ();
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        if (path != null) d.initial_folder = File.new_for_path (Path.get_dirname (path));
        d.open.begin (this, null, (o, r) => {
            try {
                var file = d.open.end (r);
                if (file != null && file.get_path () != null) open_path (file.get_path ());
            } catch (Error e) { }
        });
    }

    // ── the view ──

    private void turn (int degrees) {
        stage.rot = ((stage.rot + degrees) % 360 + 360) % 360;
        stage.refit ();
    }

    private void set_fit (bool fill) {
        stage.fit = true;
        stage.fill = fill;
        settings.set_boolean ("view", "zoom-to-fit", fill);
        try { DirUtils.create_with_parents (config_dir (), 0700); settings.save_to_file (settings_file); } catch (Error e) { }
        stage.refit ();
    }

    private string? message;
    private uint message_timer;

    /// A message in the status bar for a few seconds.
    private void say (string text) {
        message = text;
        if (message_timer != 0) GLib.Source.remove (message_timer);
        message_timer = Timeout.add_seconds (5, () => { message = null; message_timer = 0; update_status (); return GLib.Source.REMOVE; });
        update_status ();
    }

    private void update_status () {
        zoom_label.label = stage.texture == null ? "" : zoom_text (stage.zoom);
        if (message != null) { status.label = message; return; }
        if (pixbuf == null || path == null) { status.label = "No image"; return; }
        int64 size = 0;
        string when = "";
        try {
            var info = File.new_for_path (path).query_info ("standard::size,time::modified", FileQueryInfoFlags.NONE);
            size = info.get_size ();
            when = info.get_modification_date_time ().to_local ().format ("%-d %b %Y %H:%M");
        } catch (Error e) { }
        var text = "%s   •   %d × %d px   •   %s   •   %s".printf (Path.get_basename (path), pixbuf.width, pixbuf.height, size_text (size), when);
        if (files.length > 1) text += "   •   %d of %d".printf (index + 1, files.length);
        status.label = text;
    }

    // ── the thumbnail strip ──

    private void show_strip () { strip_scroll.visible = strip_wanted && !full && files.length > 1; }

    private void build_strip () {
        int gen = ++generation;
        Gtk.Widget? c;
        while ((c = strip.get_first_child ()) != null) strip.remove (c);
        Gtk.Picture[] pictures = {};
        for (int i = 0; i < files.length; i++) {
            var b = new Gtk.Button ();
            b.focusable = false;
            b.tooltip_text = Path.get_basename (files[i]);
            var pic = new Gtk.Picture ();
            pic.content_fit = Gtk.ContentFit.COVER;
            pic.width_request = 84;
            pic.height_request = 60;
            b.child = pic;
            var f = files[i];
            b.clicked.connect (() => {
                for (int k = 0; k < files.length; k++) if (files[k] == f) { go_to (k); return; }
            });
            strip.append (b);
            pictures += pic;
        }
        show_strip ();
        // the pictures, made small away from the window, one at a time
        string[] todo = files;
        new Thread<void*> ("thumbnails", () => {
            for (int i = 0; i < todo.length; i++) {
                if (gen != generation) return null;
                Gdk.Pixbuf? small = null;
                try { small = new Gdk.Pixbuf.from_file_at_scale (todo[i], 168, 120, true); } catch (Error e) { }
                if (small == null) continue;
                var pb = small.apply_embedded_orientation () ?? small;
                int at = i;
                Idle.add (() => {
                    if (gen == generation && at < pictures.length) pictures[at].paintable = Gdk.Texture.for_pixbuf (pb);
                    return GLib.Source.REMOVE;
                });
            }
            return null;
        });
    }

    private void sync_strip () {
        int i = 0;
        for (var c = strip.get_first_child (); c != null; c = c.get_next_sibling (), i++) {
            if (i == index) {
                c.add_css_class ("on");
                var adj = strip_scroll.hadjustment;
                double x = i * 92.0;
                if (x < adj.value || x + 92 > adj.value + adj.page_size) adj.value = double.max (0, x - adj.page_size / 2 + 46);
            } else c.remove_css_class ("on");
        }
    }

    // ── slideshow and full screen ──

    private void start_slideshow () {
        if (files.length < 2) return;
        slideshow = Timeout.add_seconds (3, () => { go (1); return GLib.Source.CONTINUE; });
        set_slide_label ("media-playback-stop-symbolic", "Stop");
    }

    private void stop_slideshow () {
        if (slideshow != 0) { GLib.Source.remove (slideshow); slideshow = 0; }
        set_slide_label ("media-playback-start-symbolic", "Slideshow");
    }

    private void set_slide_label (string icon, string text) {
        if (slide_button == null) return;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.append (new Gtk.Image.from_icon_name (icon));
        row.append (new Gtk.Label (text));
        slide_button.child = row;
    }

    private void toggle_full () {
        full = !full;
        if (full) fullscreen (); else unfullscreen ();
        tools.visible = !full;
        stage.mounted = !full;
        stage.refit ();
        status_bar.visible = !full;
        Crimson.sheet_place (sheet, full ? "bare" : "under-bar over-foot");
        show_strip ();
    }

    // ── the file ──

    private void rename () {
        if (path == null) return;
        var old = path;
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        box.margin_start = 6; box.margin_end = 6; box.margin_top = 6; box.margin_bottom = 6;
        var entry = new Gtk.Entry ();
        entry.text = Path.get_basename (old);
        entry.width_chars = 30;
        var ok = Crimson.pill ("Rename", true);
        box.append (entry); box.append (ok);
        pop.child = box;
        pop.set_parent (more);
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); stage.grab_focus (); return GLib.Source.REMOVE; }));
        ok.clicked.connect (() => {
            var name = entry.text.strip ();
            pop.popdown ();
            if (name.length == 0 || name == Path.get_basename (old)) return;
            if (name.contains ("/") || name == "." || name == "..") { say ("That name has characters a file name can't have."); return; }
            var to = Path.build_filename (Path.get_dirname (old), name);
            if (FileUtils.test (to, FileTest.EXISTS)) { say ("There's already a file called %s.".printf (name)); return; }
            if (FileUtils.rename (old, to) != 0) { say ("Couldn't rename it."); return; }
            if (index >= 0 && index < files.length) files[index] = to;
            path = to;
            title = name + " - Image Viewer";
            int i = 0;
            for (var c = strip.get_first_child (); c != null; c = c.get_next_sibling (), i++) if (i == index) c.tooltip_text = name;
            update_status ();
        });
        entry.activate.connect (() => ok.clicked ());
        pop.popup ();
        entry.grab_focus ();
        entry.select_region (0, Path.get_basename (old).last_index_of ("."));
    }

    private void trash () {
        if (path == null) return;
        var file = path;
        Crimson.ask.begin (this, "Move “%s” to the Trash?".printf (Path.get_basename (file)), null, { "Cancel", "Move to Trash" }, 0, 1, false, (o, r) => {
            if (Crimson.ask.end (r) != 1) return;
            try { File.new_for_path (file).trash (); }
            catch (Error e) { say ("Couldn't move it to the Trash: " + e.message); return; }
            int i = index;
            drop_at (i);
            if (files.length == 0) { clear (); return; }
            go_to (int.min (i, files.length - 1));
        });
    }

    /// Turns and flips the file itself: PNG, JPEG and BMP in place, other kinds into a new PNG.
    private void save_turned () {
        if (pixbuf == null || path == null) return;
        Gdk.Pixbuf? pb = pixbuf;
        if (stage.flip_h) pb = pb.flip (true);
        if (stage.flip_v) pb = pb.flip (false);
        if (stage.rot == 90) pb = pb.rotate_simple (Gdk.PixbufRotation.CLOCKWISE);
        else if (stage.rot == 180) pb = pb.rotate_simple (Gdk.PixbufRotation.UPSIDEDOWN);
        else if (stage.rot == 270) pb = pb.rotate_simple (Gdk.PixbufRotation.COUNTERCLOCKWISE);
        if (pb == null) { say ("Couldn't turn the picture."); return; }
        var lower = path.down ();
        string target = path, kind = "png";
        if (lower.has_suffix (".jpg") || lower.has_suffix (".jpeg")) kind = "jpeg";
        else if (lower.has_suffix (".bmp")) kind = "bmp";
        else if (!lower.has_suffix (".png")) {
            var dot = path.last_index_of (".");
            target = (dot > path.last_index_of ("/") ? path.substring (0, dot) : path) + " (turned).png";
        }
        try {
            if (kind == "jpeg") pb.savev (target, kind, { "quality" }, { "92" });
            else pb.savev (target, kind, null, null);
        } catch (Error e) { say ("Couldn't save the picture: " + e.message); return; }
        open_path (target);
        say ("Saved " + Path.get_basename (target) + ".");
    }

    // ── the sample: four pictures in a folder of its own ──

    private void make_sample () {
        try {
            var dir = DirUtils.make_tmp ("viewer-sample-XXXXXX");
            string[] names = { "Harbour at dawn.png", "Hills in May.png", "The long field.png", "Winter light.png" };
            double[] hues = { 0.58, 0.12, 0.3, 0.62 };
            for (int i = 0; i < names.length; i++)
                sample_picture (1600, 1000, hues[i]).savev (Path.build_filename (dir, names[i]), "png", null, null);
            open_path (Path.build_filename (dir, names[1]));
        } catch (Error e) { warning ("%s", e.message); }
    }
}
