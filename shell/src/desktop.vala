// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop: the wallpaper (and its slideshow) under everything, and the icons of the Desktop folder on a grid,
// each where it was dragged (session/layout.vala, the C# shell's desktop.json). redstar-comp gives it the "desktop"
// role: full screen, at the bottom, never on the taskbar. Each other screen has one too, showing the first's
// wallpaper (and following its slideshow) without the icons, as the C# shell and Windows keep them on one screen.
namespace Shell {

public class Desktop : Gtk.ApplicationWindow {
    public const string TITLE = "Crimson Banner desktop";
    /// the icons' grid from the screen's edge, as the C# shell's (DesktopIconsView.Pad)
    private const int PAD = 10;
    private unowned Desk desk;
    private Gtk.Picture wallpaper = new Gtk.Picture ();
    private Gtk.Fixed icons = new Gtk.Fixed ();
    private Session.Layout layout;
    private string folder;
    private FileMonitor? monitor;
    private uint slideshow = 0;
    private uint refresh_later = 0;
    private string[] slides = {};
    private int slide = 0;
    private int last_rows = 0;
    private int last_cols = 0;
    /// the screen it covers ("": where redstar-comp puts it), and for another screen's, the first screen's desktop
    public string screen { get; private set; default = ""; }
    private Desktop? mirror = null;

    /// The wallpaper shown now (Task View's little desktops show it).
    public Gdk.Paintable? picture { get { return wallpaper.paintable; } }

    public Desktop (Desk desk, Desktop? mirror = null, string screen = "") {
        Object (application: desk, title: mirror == null ? TITLE : TITLE + " on " + screen, decorated: false);
        this.desk = desk;
        this.mirror = mirror;
        this.screen = screen;
        add_css_class ("crimson-desktop");
        folder = Environment.get_user_special_dir (UserDirectory.DESKTOP) ?? Path.build_filename (Environment.get_home_dir (), "Desktop");
        layout = new Session.Layout ();

        wallpaper.content_fit = Gtk.ContentFit.COVER;
        wallpaper.can_shrink = true;
        var overlay = new Gtk.Overlay ();
        overlay.child = wallpaper;
        icons.margin_start = icons.margin_top = PAD;
        overlay.add_overlay (icons);
        child = overlay;

        // a click on the empty desktop: nothing chosen; the right button: the desktop's menu
        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.pressed.connect ((n, x, y) => {
            if (click.get_current_button () == Gdk.BUTTON_SECONDARY) menu (x, y);
        });
        overlay.add_controller (click);
        // any click on the desktop declines Snap Assist (no window becomes the active one, so it can't tell)
        var decline = new Gtk.GestureClick ();
        decline.button = 0;
        decline.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        decline.pressed.connect (() => desk.decline_snap ());
        ((Gtk.Widget) this).add_controller (decline);
    }

    /// Placed by redstar-comp (the role), then shown.
    public void show_desktop () {
        if (desk.comp.connected) desk.comp.role ("desktop", title, 0, 0, 0, 0, screen);
        else {
            // not inside redstar-comp: the first screen's size, full screen if a window manager allows it
            var monitors = get_display ().get_monitors ();
            if (monitors.get_n_items () > 0) {
                var g = ((Gdk.Monitor) monitors.get_item (0)).geometry;
                set_default_size (g.width, g.height);
            }
            fullscreen ();
        }
        if (mirror != null) {
            // another screen's: the first's wallpaper, whatever it shows
            mirror.wallpaper.bind_property ("paintable", wallpaper, "paintable", BindingFlags.SYNC_CREATE);
            wallpaper.notify["paintable"].connect (() => plain (wallpaper.paintable == null));
            plain (wallpaper.paintable == null);
        } else {
            settings_changed ();
            watch_folder ();
        }
        present ();
    }

    /// To another screen (the first screen's desktop, when screens come and go).
    public void move_to (string screen) {
        if (this.screen == screen) return;
        this.screen = screen;
        if (desk.comp.connected) desk.comp.role ("desktop", title, 0, 0, 0, 0, screen);
    }

    private void plain (bool on) {
        if (on) add_css_class ("plain"); else remove_css_class ("plain");
    }

    /// The menu's Next wallpaper: the slideshow's next picture, else the Wallpapers program.
    public void next_wallpaper () {
        if (mirror != null) { mirror.next_wallpaper (); return; }
        if (slides.length > 1) { slide = (slide + 1) % slides.length; show_wallpaper (slides[slide]); }
        else desk.start_program ({ "crimson-wallpaper" });
    }

    /// The grid depends on the size the compositor gives the window.
    protected override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        if (refresh_later == 0)
            refresh_later = Idle.add (() => { refresh_later = 0; fill (); return Source.REMOVE; });
    }

    // ── the wallpaper ──

    public void settings_changed () {
        if (mirror != null) return;
        var path = desk.settings.wallpaper;
        if (slideshow != 0) { Source.remove (slideshow); slideshow = 0; }
        slides = {};
        if (desk.settings.slideshow && path != null) {
            // every picture in the wallpaper's folder, a new one every so many minutes
            var dir = Path.get_dirname (path);
            try {
                var d = Dir.open (dir);
                string? n;
                var list = new GenericArray<string> ();
                while ((n = d.read_name ()) != null) {
                    var low = n.down ();
                    if (low.has_suffix (".jpg") || low.has_suffix (".jpeg") || low.has_suffix (".png") || low.has_suffix (".webp"))
                        list.add (Path.build_filename (dir, n));
                }
                list.sort (strcmp);
                slides = list.data;
            } catch (FileError e) { }
            for (int i = 0; i < slides.length; i++) if (slides[i] == path) slide = i;
            if (slides.length > 1)
                slideshow = Timeout.add_seconds ((uint) int.max (1, desk.settings.slideshow_minutes) * 60, () => {
                    slide = (slide + 1) % slides.length;
                    show_wallpaper (slides[slide]);
                    return Source.CONTINUE;
                });
        }
        show_wallpaper (path);
    }

    private void show_wallpaper (string? path) {
        if (path != null && FileUtils.test (path, FileTest.EXISTS)) {
            wallpaper.set_filename (path);
            plain (false);
        } else {
            // none chosen (or gone): the theme's own deep red, drawn by the style sheet
            wallpaper.paintable = null;
            plain (true);
        }
    }

    // ── the icons ──

    private void watch_folder () {
        try {
            monitor = File.new_for_path (folder).monitor_directory (FileMonitorFlags.WATCH_MOVES);
            monitor.changed.connect (() => {
                if (refresh_later != 0) Source.remove (refresh_later);
                refresh_later = Timeout.add (250, () => { refresh_later = 0; last_rows = -1; fill (); return Source.REMOVE; });
            });
        } catch (Error e) { }
    }

    private struct Item { string name; string path; bool dir; int64 size; int64 modified; string type; }

    /// The Desktop folder's items, in the chosen order (folders first).
    private Item[] items () {
        var list = new GenericArray<Item?> ();
        try {
            var en = File.new_for_path (folder).enumerate_children ("standard::name,standard::type,standard::size,standard::is-hidden,time::modified,standard::content-type",
                                                                    FileQueryInfoFlags.NONE);
            FileInfo? info;
            while ((info = en.next_file ()) != null) {
                if (info.get_is_hidden () || info.get_name ().has_prefix (".")) continue;
                Item it = { info.get_name (), Path.build_filename (folder, info.get_name ()), info.get_file_type () == FileType.DIRECTORY,
                            info.get_size (), (int64) info.get_attribute_uint64 ("time::modified"), info.get_content_type () ?? "" };
                list.add (it);
            }
        } catch (Error e) { }
        var order = layout.sort;
        list.sort_with_data ((a, b) => {
            if (a.dir != b.dir) return a.dir ? -1 : 1;
            if (order == 1 && a.size != b.size) return a.size > b.size ? -1 : 1;
            if (order == 2) { var c = strcmp (ext (a.name), ext (b.name)); if (c != 0) return c; }
            if (order == 3 && a.modified != b.modified) return a.modified > b.modified ? -1 : 1;
            return strcmp (a.name.collate_key (), b.name.collate_key ());
        });
        Item[] r = {};
        foreach (var i in list.data) r += i;
        return r;
    }

    private static string ext (string name) { int i = name.last_index_of ("."); return i > 0 ? name.substring (i).down () : ""; }

    private void fill () {
        int w = get_width (), h = get_height ();
        if (w <= 0 || h <= 0 || mirror != null) return;
        int cw, ch, ic;
        layout.cell_size (out cw, out ch, out ic);
        int rows = int.max (1, (h - 2 * PAD - Taskbar.HEIGHT) / ch), cols = int.max (1, (w - 2 * PAD) / cw);
        if (rows == last_rows && cols == last_cols) return;
        last_rows = rows; last_cols = cols;
        Gtk.Widget? c;
        while ((c = icons.get_first_child ()) != null) icons.remove (c);
        if (!layout.show_icons) return;
        var all = items ();
        string[] names = {};
        foreach (var i in all) names += i.name;
        var at = layout.place (names, rows, cols);
        foreach (var i in all) {
            int cell = at.lookup (i.name);
            var tile = icon_for (i, cw, ch, ic, rows, cols);
            icons.put (tile, (cell / rows) * cw, (cell % rows) * ch);
        }
    }

    private Gtk.Widget icon_for (Item item, int cw, int ch, int ic, int rows, int cols) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 5);
        box.add_css_class ("desktop-icon");
        if (layout.size == 0) box.add_css_class ("small");
        box.set_size_request (cw - 4, ch - 4);
        box.focusable = true;
        Gtk.Image image;
        var app = item.name.has_suffix (".desktop") ? Session.Apps.parse (item.path) : null;
        string label = item.name;
        if (app != null) {
            image = Icons.app (app, ic);
            label = app.name;
        } else {
            image = new Gtk.Image.from_gicon (item.dir ? new ThemedIcon ("folder") : ContentType.get_icon (item.type));
            image.pixel_size = ic;
        }
        box.append (image);
        var l = new Gtk.Label (label);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.lines = 2;
        l.ellipsize = Pango.EllipsizeMode.END;
        l.justify = Gtk.Justification.CENTER;
        l.max_width_chars = 10;
        box.append (l);
        box.tooltip_text = item.name;

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => {
            box.grab_focus ();
            if (n == 2) desk.open_path (item.path);
        });
        box.add_controller (click);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k) => {
            if (k == Gdk.Key.Return || k == Gdk.Key.KP_Enter) { desk.open_path (item.path); return true; }
            return false;
        });
        box.add_controller (keys);

        // dragged to another place on the grid: kept there
        var drag = new Gtk.GestureDrag ();
        double sx = 0, sy = 0;
        drag.drag_begin.connect ((x, y) => { icons.get_child_position (box, out sx, out sy); });
        drag.drag_update.connect ((dx, dy) => { if (dx.abs () + dy.abs () > 6) icons.move (box, sx + dx, sy + dy); });
        drag.drag_end.connect ((dx, dy) => {
            if (dx.abs () + dy.abs () <= 6) return;
            int col = ((int) (sx + dx + cw / 2) / cw).clamp (0, cols - 1), row = ((int) (sy + dy + ch / 2) / ch).clamp (0, rows - 1);
            layout.keep (item.name, col, row);
            try { layout.save (); } catch (Error e) { warning ("desktop.json: %s", e.message); }
            last_rows = -1;
            fill ();
        });
        box.add_controller (drag);
        return box;
    }

    // ── the desktop's menu ──

    private void menu (double x, double y) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        if (mirror == null) menu_item (box, pop, "Refresh", () => { layout = new Session.Layout (); last_rows = -1; fill (); });
        menu_item (box, pop, "Open the Desktop folder", () => desk.open_path (folder));
        menu_item (box, pop, "Next wallpaper", () => next_wallpaper ());
        menu_item (box, pop, "Wallpapers", () => desk.start_program ({ "crimson-wallpaper" }));
        menu_item (box, pop, "Display settings", () => desk.start_program ({ "crimson-settings", "crimson-settings:Displays" }));
        menu_item (box, pop, "Appearance", () => desk.start_program ({ "crimson-settings", "crimson-settings:Appearance" }));
        pop.child = box;
        pop.set_parent (child);
        pop.pointing_to = { (int) x, (int) y, 1, 1 };
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return Source.REMOVE; }));
        pop.popup ();
    }

    private void menu_item (Gtk.Box box, Gtk.Popover pop, string text, owned Callback act) {
        var b = new Gtk.Button.with_label (text);
        b.add_css_class ("flat");
        ((Gtk.Label) b.child).xalign = 0;
        b.clicked.connect (() => { pop.popdown (); act (); });
        box.append (b);
    }

    public delegate void Callback ();
}

}
