// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop: the wallpaper (and its slideshow) under everything, and the icons of the Desktop folder on a grid,
// each where it was dragged (session/layout.vala, the C# shell's desktop.json). redstar-comp gives it the "desktop"
// role: full screen, at the bottom, never on the taskbar. Each other screen has one too, showing the first's
// wallpaper (and following its slideshow) without the icons, as the C# shell and Windows keep them on one screen.
// As on Windows, the home folder and the Trash can sit among the icons (View → Desktop icons); icons are chosen by
// dragging a box round them or with the arrow keys and typing, dragged to other programs and onto folders or the
// Trash, and files dragged in from other programs land where they're dropped. Pictures show as small prints.
namespace Shell {

public class Desktop : Gtk.ApplicationWindow {
    public const string TITLE = "Crimson Banner desktop";
    /// the icons' grid from the screen's edge, as the C# shell's (DesktopIconsView.Pad)
    private const int PAD = 10;
    private unowned Desk desk;
    private Gtk.Picture wallpaper = new Gtk.Picture ();
    private Gtk.Fixed icons = new Gtk.Fixed ();
    /// the box dragged round icons to choose them
    private Gtk.Fixed band_layer = new Gtk.Fixed ();
    private Gtk.GestureDrag? band_drag = null;
    private Gtk.Box band = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Overlay overlay = new Gtk.Overlay ();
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
        overlay.child = wallpaper;
        icons.margin_start = icons.margin_top = PAD;
        overlay.add_overlay (icons);
        band.add_css_class ("desktop-band");
        band.visible = false;
        band_layer.can_target = false;
        band_layer.put (band, 0, 0);
        overlay.add_overlay (band_layer);
        child = overlay;

        // a click on the empty desktop: nothing chosen (Ctrl keeps what was); the right button: the icon's menu or
        // the desktop's
        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.pressed.connect ((n, x, y) => {
            if (click.get_current_button () == Gdk.BUTTON_SECONDARY) menu (x, y);
            else if (icon_at (x, y) == null && renaming == null) {
                if ((click.get_current_event_state () & Gdk.ModifierType.CONTROL_MASK) == 0) select_only (null);
                grab_focus ();
            }
        });
        overlay.add_controller (click);
        on_hold (overlay, (x, y) => menu (x, y));
        if (mirror == null) {
            make_band ();
            make_drop ();
        }
        // before the window's own keys, which would move the focus with the arrows
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, code, mods) => on_key (k, mods));
        ((Gtk.Widget) this).add_controller (keys);
        make_actions ();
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
            var monitors = get_display ().get_monitors ();
            monitors_changed (0, 0, monitors.get_n_items ());
            monitors.items_changed.connect (monitors_changed);
            settings_changed ();
            watch_folder ();
            watch_trash ();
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
        fill ();
    }

    // The other desktops mirror this texture, so include every display.
    private void monitors_changed (uint at, uint removed, uint added) {
        var monitors = get_display ().get_monitors ();
        for (uint i = at; i < at + added; i++) {
            var monitor = (Gdk.Monitor) monitors.get_item (i);
            monitor.notify["geometry"].connect (resize_wallpaper);
            monitor.notify["scale-factor"].connect (resize_wallpaper);
        }
        resize_wallpaper ();
    }

    // Geometry and scale can change together. Redraw once, keeping the current slide.
    private string? accent_path = null;
    private uint resize_later = 0;

    private void resize_wallpaper () {
        if (accent_path == null || resize_later != 0) return;
        resize_later = Idle.add (() => {
            resize_later = 0;
            var path = accent_path;
            if (path != null && get_display ().get_monitors ().get_n_items () > 0) show_wallpaper (path);
            return Source.REMOVE;
        });
    }

    /// The picture and the accent `wallpaper` was last drawn in, when it's one that follows the accent (else "").
    private string drawn_in = "";

    private string placement = "cover";

    private void place (Gdk.Paintable image, int width, int height) {
        if (placement == "cover") wallpaper.paintable = image;
        else wallpaper.paintable = new Crimson.Wallpaper (image, placement, width, height);
    }

    private void show_wallpaper (string? path) {
        placement = desk.settings.get_string ("WallpaperPlacement", "cover");
        if (path != null && FileUtils.test (path, FileTest.EXISTS)) {
            if (!show_in_accent (path)) {
                accent_path = null;
                drawn_in = "";
                wallpaper.set_filename (path);
                var image = wallpaper.paintable;
                if (image != null && placement != "cover")
                    place (image, image.get_intrinsic_width (), image.get_intrinsic_height ());
            }
            plain (false);
        } else {
            // none installed (or the chosen one gone): the theme's own deep red, drawn by the style sheet
            accent_path = null;
            drawn_in = "";
            wallpaper.paintable = null;
            plain (true);
        }
    }

    /// A wallpaper that follows the accent (Crimson.AccentPicture), in the chosen one; false for any other picture, or one that can't be read.
    /// Reuse the picture while the display bounds, accent and slide are unchanged.
    private bool show_in_accent (string path) {
        if (!Crimson.AccentPicture.follows (path, Session.Paths.wallpapers_dir ())) return false;
        var accent = desk.settings.accent;
        int width = 0, height = 0;
        var monitors = get_display ().get_monitors ();
        for (uint i = 0; i < monitors.get_n_items (); i++) {
            var m = (Gdk.Monitor) monitors.get_item (i);
            width = int.max (width, m.geometry.width * m.scale_factor);
            height = int.max (height, m.geometry.height * m.scale_factor);
        }
        var wanted = placement + "%dx%d\t%s\t%s".printf (width, height, accent, path);
        if (drawn_in == wanted) return true;
        try {
            int w, h;
            if (Gdk.Pixbuf.get_file_info (path, out w, out h) == null) return false;
            // Center and Tile show the picture at its own size, so they need every pixel
            bool own_size = placement == "center" || placement == "tile";
            int target = own_size ? w : Session.wallpaper_width (w, h, width, height);
            var picture = target > 0 && target < w ? new Gdk.Pixbuf.from_file_at_scale (path, target, -1, true)
                                                   : new Gdk.Pixbuf.from_file (path);
            place (Gdk.Texture.for_pixbuf (Crimson.AccentPicture.tinted (picture, accent)), w, h);
        } catch (Error e) {
            warning ("wallpaper: %s", e.message);
            return false;
        }
        accent_path = path;
        drawn_in = wanted;
        return true;
    }

    // ── the icons ──

    private void watch_folder () {
        try {
            monitor = File.new_for_path (folder).monitor_directory (FileMonitorFlags.WATCH_MOVES);
            monitor.changed.connect (() => {
                if (refresh_later != 0) Source.remove (refresh_later);
                // not while a name is being typed: that waits, and its own refresh follows
                refresh_later = Timeout.add (250, () => {
                    if (renaming != null) return Source.CONTINUE;
                    refresh_later = 0;
                    refresh ();
                    return Source.REMOVE;
                });
            });
        } catch (Error e) { }
    }

    /// The Trash filling or emptying: its icon changes.
    private void watch_trash () {
        try {
            var files = File.new_for_path (Path.build_filename (Session.Trash.home (), "files"));
            DirUtils.create_with_parents (files.get_path (), 0700);
            trash_monitor = files.monitor_directory (FileMonitorFlags.WATCH_MOVES);
            trash_monitor.changed.connect (() => show_trash_state ());
        } catch (Error e) { }
    }

    private FileMonitor? trash_monitor;
    private Gtk.Image? trash_image = null;

    private void show_trash_state () {
        if (trash_image == null) return;
        var n = Session.Trash.count ();
        trash_image.icon_name = n > 0 ? "user-trash-full" : "user-trash";
        var tile = tiles.lookup (Session.Layout.TRASH);
        // one string at a time: Vala frees a nested ?: of a literal and a printf before it's used
        string tip = "Trash (empty)";
        if (n == 1) tip = "Trash (1 item)";
        else if (n > 1) tip = "Trash (%d items)".printf (n);
        if (tile != null) tile.tooltip_text = tip;
    }

    /// system: the home folder's or the Trash's icon, by its name on the grid (Session.Layout.HOME, TRASH)
    private struct Item { string name; string path; bool dir; int64 size; int64 modified; string type; bool system; }

    private static bool is_system (string key) { return key == Session.Layout.HOME || key == Session.Layout.TRASH; }

    /// The Desktop folder's items, in the chosen order (folders first), after the home folder and the Trash.
    private Item[] items () {
        var list = new GenericArray<Item?> ();
        Item[] r = {};
        foreach (var n in layout.system_names ()) {
            Item it = { n, n, true, 0, 0, "", true };
            r += it;
        }
        try {
            var en = File.new_for_path (folder).enumerate_children ("standard::name,standard::type,standard::size,standard::is-hidden,time::modified,standard::content-type",
                                                                    FileQueryInfoFlags.NONE);
            FileInfo? info;
            while ((info = en.next_file ()) != null) {
                if (info.get_is_hidden () || info.get_name ().has_prefix (".")) continue;
                Item it = { info.get_name (), Path.build_filename (folder, info.get_name ()), info.get_file_type () == FileType.DIRECTORY,
                            info.get_size (), (int64) info.get_attribute_uint64 ("time::modified"), info.get_content_type () ?? "", false };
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
        foreach (var i in list.data) r += i;
        return r;
    }

    private static string ext (string name) { int i = name.last_index_of ("."); return i > 0 ? name.substring (i).down () : ""; }

    private void fill () {
        int w = get_width (), h = get_height ();
        if (w <= 0 || h <= 0 || mirror != null) return;
        int cw, ch, ic;
        layout.cell_size (out cw, out ch, out ic);
        // the icons start clear of the taskbar, on whichever edge it is
        var edge = desk.settings.taskbar_edge;
        icons.margin_start = PAD + (edge == Session.TaskbarEdge.LEFT ? desk.bar_depth : 0);
        icons.margin_top = PAD + (edge == Session.TaskbarEdge.TOP ? desk.bar_depth : 0);
        int across = edge.vertical () ? desk.bar_depth : 0, down = edge.vertical () ? 0 : desk.bar_depth;
        int rows = int.max (1, (h - 2 * PAD - down) / ch), cols = int.max (1, (w - 2 * PAD - across) / cw);
        if (rows == last_rows && cols == last_cols) return;
        last_rows = rows; last_cols = cols;
        Gtk.Widget? c;
        while ((c = icons.get_first_child ()) != null) icons.remove (c);
        tiles.remove_all ();
        placed.remove_all ();
        renaming = null;
        if (!layout.show_icons) return;
        var all = items ();
        string[] names = {};
        foreach (var i in all) names += i.name;
        var at = layout.place (names, rows, cols);
        var still = new GenericSet<string> (str_hash, str_equal);
        labels.remove_all ();
        trash_image = null;
        foreach (var i in all) {
            int cell = at.lookup (i.name);
            var tile = icon_for (i, cw, ch, ic);
            icons.put (tile, (cell / rows) * cw, (cell % rows) * ch);
            tiles.insert (i.path, tile);
            placed.insert (i.path, cell);
            if (selected.contains (i.path)) still.add (i.path);
        }
        grid_rows = rows; grid_cols = cols; cell_w = cw; cell_h = ch;
        show_trash_state ();
        // what was chosen stays chosen, if it's still there
        selected = still;
        show_selection ();
    }

    /// Our apps' pictures are in another accent (IconTiles): their icons drawn again, not while a name is being typed.
    public void pictures_changed () { if (renaming == null) refresh (); }

    /// Lays the icons out again now (after a change here; the folder watch catches the rest).
    private void refresh () { last_rows = -1; fill (); }

    // ── choosing ──

    /// the chosen icons (their paths), the cut ones (shown faded), and the one being renamed
    private GenericSet<string> selected = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, Gtk.Widget> tiles = new HashTable<string, Gtk.Widget> (str_hash, str_equal);
    private string[] cut_paths = {};
    private string? renaming = null;
    /// where each icon is (its path → col * rows + row), its label, and the grid
    private HashTable<string, int> placed = new HashTable<string, int> (str_hash, str_equal);
    private HashTable<string, string> labels = new HashTable<string, string> (str_hash, str_equal);
    private int grid_rows = 1;
    private int grid_cols = 1;
    private int cell_w = 1;
    private int cell_h = 1;
    /// the one the arrow keys move from (the last chosen)
    private string? at_key = null;

    private void select_only (string? path) {
        selected.remove_all ();
        if (path != null) selected.add (path);
        at_key = path;
        show_selection ();
    }

    private void show_selection () {
        tiles.foreach ((path, tile) => {
            if (selected.contains (path)) tile.add_css_class ("selected"); else tile.remove_css_class ("selected");
            tile.opacity = path in cut_paths ? 0.55 : 1;
        });
    }

    /// The chosen files (never the home folder's or the Trash's icon).
    private string[] chosen () {
        string[] r = {};
        selected.foreach ((p) => { if (!is_system (p) && FileUtils.test (p, FileTest.EXISTS)) r += p; });
        return r;
    }

    /// Everything chosen, the home folder and the Trash too.
    private string[] chosen_keys () {
        string[] r = {};
        selected.foreach ((p) => { if (tiles.contains (p)) r += p; });
        return r;
    }

    /// The icon under a point of the window, if any.
    private string? icon_at (double x, double y) {
        var w = pick (x, y, Gtk.PickFlags.DEFAULT);
        for (; w != null; w = w.get_parent ())
            if (w.has_css_class ("desktop-icon")) {
                string? found = null;
                tiles.foreach ((path, tile) => { if (tile == w) found = path; });
                return found;
            }
        return null;
    }

    private Gtk.Widget icon_for (Item item, int cw, int ch, int ic) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 5);
        box.add_css_class ("desktop-icon");
        if (layout.size == 0) box.add_css_class ("small");
        box.set_size_request (cw - 4, ch - 4);
        box.focusable = true;
        Gtk.Image image;
        var app = item.name.has_suffix (".desktop") ? Session.Apps.parse (item.path) : null;
        string label = item.name;
        if (item.path == Session.Layout.HOME) {
            image = new Gtk.Image.from_icon_name ("user-home");
            image.pixel_size = ic;
            label = Environment.get_real_name () != "Unknown" && Environment.get_real_name () != "" ? Environment.get_real_name () : Environment.get_user_name ();
        } else if (item.path == Session.Layout.TRASH) {
            image = new Gtk.Image.from_icon_name ("user-trash");
            image.pixel_size = ic;
            trash_image = image;
            label = "Trash";
        } else if (app != null) {
            image = Icons.app (app, ic);
            label = app.name;
        } else {
            image = new Gtk.Image.from_gicon (item.dir ? new ThemedIcon ("folder") : ContentType.get_icon (item.type));
            image.pixel_size = ic;
            if (!item.dir && item.type.has_prefix ("image/") && item.size > 0 && item.size < THUMB_LIMIT)
                thumbnail.begin (image, item.path, ic * scale_factor);
        }
        labels.insert (item.path, label);
        box.append (image);
        var l = new Gtk.Label (label);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.lines = 2;
        l.ellipsize = Pango.EllipsizeMode.END;
        l.justify = Gtk.Justification.CENTER;
        l.max_width_chars = 10;
        box.append (l);
        box.tooltip_text = item.system ? label : item.name;
        box.update_property (Gtk.AccessibleProperty.LABEL, label, -1);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => {
            box.grab_focus ();
            var state = click.get_current_event_state ();
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
                if (selected.contains (item.path)) selected.remove (item.path); else selected.add (item.path);
                show_selection ();
            } else if (!selected.contains (item.path)) select_only (item.path);
            else at_key = item.path;
            if (n == 2) open_chosen ();
        });
        box.add_controller (click);

        // dragged: to another place on the grid (kept there), onto a folder or the Trash, or to another program
        var drag = new Gtk.DragSource ();
        drag.actions = Gdk.DragAction.MOVE | Gdk.DragAction.COPY;
        double hx = 0, hy = 0;
        drag.prepare.connect ((x, y) => {
            if (renaming != null) return null;
            if (!selected.contains (item.path)) select_only (item.path);
            hx = x; hy = y;
            dragging = chosen_keys ();
            drag_anchor = item.path;
            File[] files = {};
            foreach (var p in chosen ()) files += File.new_for_path (p);
            Gdk.ContentProvider[] parts = {
                new Gdk.ContentProvider.for_value (new Gdk.FileList.from_array (files)),
                new Gdk.ContentProvider.for_bytes ("text/uri-list", new Bytes (Session.FileClip.to_uri_list (chosen ()).data))
            };
            return new Gdk.ContentProvider.union (parts);
        });
        drag.drag_begin.connect ((d) => {
            drag.set_icon (new Gtk.WidgetPaintable (box), (int) hx, (int) hy);
            drag_hotspot_x = hx; drag_hotspot_y = hy;
            // The button comes up in the drag, where the selection box's gesture can't see it: it would still be
            // waiting for that at the next press, and draw no box.
            if (band_drag != null) band_drag.reset ();
        });
        drag.drag_end.connect ((d, moved) => {
            dragging = null;
            drag_anchor = null;
            hover (null);
            // moved by another program: the folder watch lays them out again
        });
        box.add_controller (drag);
        return box;
    }

    /// pictures bigger than this keep the kind's icon (reading them would hold the desktop up)
    private const int64 THUMB_LIMIT = 40 * 1024 * 1024;

    /// A picture as a small print in place of the icon, read without holding up the desktop.
    private async void thumbnail (Gtk.Image image, string path, int size) {
        try {
            var stream = yield File.new_for_path (path).read_async (Priority.LOW, null);
            var pb = yield new Gdk.Pixbuf.from_stream_at_scale_async (stream, size, size, true, null);
            pb = pb.apply_embedded_orientation () ?? pb;
            image.paintable = Icons.print (pb, size);
        } catch (Error e) { }
    }

    // ── dragging ──

    /// the icons being dragged from this desktop (their keys), the one held, and where it was held
    private string[]? dragging = null;
    private string? drag_anchor = null;
    private double drag_hotspot_x = 0;
    private double drag_hotspot_y = 0;
    private Gtk.Widget? hovered = null;

    /// The box dragged on the empty desktop: the icons it touches are chosen (Ctrl adds them to what was).
    private void make_band () {
        var g = new Gtk.GestureDrag ();
        band_drag = g;
        g.button = Gdk.BUTTON_PRIMARY;
        double ox = 0, oy = 0;
        string[] before = {};
        g.drag_begin.connect ((x, y) => {
            if (icon_at (x, y) != null || renaming != null) { g.set_state (Gtk.EventSequenceState.DENIED); return; }
            ox = x; oy = y;
            before = (g.get_current_event_state () & Gdk.ModifierType.CONTROL_MASK) != 0 ? chosen_keys () : new string[] {};
        });
        g.drag_update.connect ((dx, dy) => {
            if (dx.abs () + dy.abs () < 4 && !band.visible) return;
            double x = dx < 0 ? ox + dx : ox, y = dy < 0 ? oy + dy : oy;
            double w = dx.abs (), h = dy.abs ();
            band.visible = true;
            band.set_size_request ((int) w, (int) h);
            band_layer.move (band, x, y);
            var area = Graphene.Rect () { origin = { (float) x, (float) y }, size = { (float) w, (float) h } };
            selected.remove_all ();
            foreach (var k in before) selected.add (k);
            tiles.foreach ((path, tile) => {
                Graphene.Rect r;
                if (tile.compute_bounds (overlay, out r) && r.intersection (area, null)) { selected.add (path); at_key = path; }
            });
            show_selection ();
        });
        g.drag_end.connect (() => { band.visible = false; });
        overlay.add_controller (g);
    }

    /// Drops: from this desktop (to another place, into a folder, into the Trash), or from another program (into
    /// the Desktop folder where dropped, or into the folder dropped on). Moved within one drive, copied from
    /// another or with Ctrl held, as on Windows.
    private void make_drop () {
        var target = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
        target.motion.connect ((x, y) => {
            var on = drop_place_at (x, y);
            hover (on != null ? tiles.lookup (on) : null);
            if (dragging != null && on == null) return Gdk.DragAction.MOVE;
            if (on == Session.Layout.TRASH) return Gdk.DragAction.MOVE;
            return copy_wanted (target, on ?? folder) ? Gdk.DragAction.COPY : Gdk.DragAction.MOVE;
        });
        target.leave.connect (() => hover (null));
        target.drop.connect ((v, x, y) => {
            hover (null);
            var on = drop_place_at (x, y);
            if (dragging != null && on == null) { move_icons (x, y); return true; }
            string[] paths = {};
            foreach (var f in ((Gdk.FileList) v.get_boxed ()).get_files ())
                if (f.get_path () != null) paths += f.get_path ();
            if (paths.length == 0) return false;
            if (on == Session.Layout.TRASH) { trash_paths.begin (paths); return true; }
            string dest = folder;
            if (on == Session.Layout.HOME) dest = Environment.get_home_dir ();
            else if (on != null) dest = on;
            bool copy = copy_wanted (target, dest);
            int col = ((int) (x - icons.margin_start) / cell_w).clamp (0, grid_cols - 1);
            int row = ((int) (y - icons.margin_top) / cell_h).clamp (0, grid_rows - 1);
            put_files (paths, dest, copy, on == null ? col : -1, row);
            return true;
        });
        overlay.add_controller (target);
    }

    /// The folder, home folder or Trash icon under a point that a drop would go into (not one being dragged).
    private string? drop_place_at (double x, double y) {
        var k = icon_at (x, y);
        if (k == null || (dragging != null && k in dragging)) return null;
        if (is_system (k) || FileUtils.test (k, FileTest.IS_DIR)) return k;
        return null;
    }

    private void hover (Gtk.Widget? tile) {
        if (hovered == tile) return;
        if (hovered != null) hovered.remove_css_class ("drop-target");
        hovered = tile;
        if (tile != null) tile.add_css_class ("drop-target");
    }

    /// Ctrl held, or a source that only lets it be copied: copied (put_files copies from another drive too).
    private bool copy_wanted (Gtk.DropTarget target, string dest) {
        var drop = target.current_drop;
        if (drop != null && (drop.actions & Gdk.DragAction.MOVE) == 0) return true;
        return (target.get_current_event_state () & Gdk.ModifierType.CONTROL_MASK) != 0;
    }

    /// On the same drive (moving is then only a new name).
    private static bool same_drive (string a, string b) {
        try {
            var fa = File.new_for_path (a).query_info ("id::filesystem", FileQueryInfoFlags.NONE).get_attribute_string ("id::filesystem");
            var fb = File.new_for_path (b).query_info ("id::filesystem", FileQueryInfoFlags.NONE).get_attribute_string ("id::filesystem");
            return fa != null && fa == fb;
        } catch (Error e) { return false; }
    }

    /// Dragged within the desktop: the held icon goes to the cell under the pointer, the others with it.
    private void move_icons (double x, double y) {
        if (drag_anchor == null || dragging == null) return;
        double left = x - drag_hotspot_x - icons.margin_start + cell_w / 2.0, top = y - drag_hotspot_y - icons.margin_top + cell_h / 2.0;
        int col = ((int) Math.floor (left / cell_w)).clamp (0, grid_cols - 1), row = ((int) Math.floor (top / cell_h)).clamp (0, grid_rows - 1);
        // by their names on the grid
        var at = new HashTable<string, int> (str_hash, str_equal);
        placed.foreach ((k, c) => at.insert (grid_name (k), c));
        string[] names = {};
        foreach (var k in dragging) names += grid_name (k);
        bool was_arranged = layout.auto_arrange;
        layout.keep_group (at, names, grid_name (drag_anchor), col, row, grid_rows, grid_cols);
        if (was_arranged != layout.auto_arrange) ((SimpleAction) actions.lookup_action ("auto-arrange")).set_state (new Variant.boolean (layout.auto_arrange));
        save_layout ();
        refresh ();
    }

    /// An icon's name on the grid: the file's name, or the home folder's or Trash's own.
    private static string grid_name (string key) { return is_system (key) ? key : Path.get_basename (key); }

    /// Files dropped into a folder (the Desktop's own: where dropped, when col isn't -1).
    private void put_files (string[] paths, string dest, bool copy, int col, int row) {
        string[] made = {};
        foreach (var p in paths) {
            if (p == dest || dest.has_prefix (p + "/")) continue;
            // from another drive: copied, as on Windows
            bool c = copy || (dragging == null && !same_drive (p, dest));
            try { made += c ? Session.FileOps.copy_into (p, dest) : Session.FileOps.move_into (p, dest); }
            catch (Error e) { desk.say ("Desktop", "Desktop", "“%s” couldn't be %s: %s".printf (Path.get_basename (p), c ? "copied" : "moved", e.message)); }
        }
        if (dest != folder || made.length == 0) { refresh (); return; }
        if (col >= 0) {
            // the first where it was dropped, the rest after it down the column
            for (int i = 0; i < made.length; i++) {
                int c = col + (row + i) / grid_rows, r = (row + i) % grid_rows;
                if (c < grid_cols) layout.keep (Path.get_basename (made[i]), c, r);
            }
            if (layout.auto_arrange) { layout.arrange (false); ((SimpleAction) actions.lookup_action ("auto-arrange")).set_state (new Variant.boolean (false)); }
            save_layout ();
        }
        refresh ();
        selected.remove_all ();
        foreach (var m in made) selected.add (m);
        show_selection ();
    }

    private void save_layout () {
        try { layout.save (); } catch (Error e) { warning ("desktop.json: %s", e.message); }
    }

    // ── doing things (the C# shell's DesktopIconsView) ──

    private void open_chosen () {
        foreach (var k in chosen_keys ()) {
            if (k == Session.Layout.HOME) desk.open_path (Environment.get_home_dir ());
            else if (k == Session.Layout.TRASH) { if (!desk.open_app ("files", { "trash:///" })) desk.start_program ({ "crimson-files", "trash:///" }); }
            else if (FileUtils.test (k, FileTest.EXISTS)) desk.open_path (k);
        }
    }

    /// Empty Trash…: asked first, as it can't be undone; then emptied away from the desktop's own work.
    private async void empty_trash () {
        int n = Session.Trash.count ();
        if (n == 0) return;
        var ask = new Gtk.AlertDialog ("Empty the Trash?");
        string what = n == 1 ? "item" : "%d items".printf (n);
        ask.detail = "The %s in it will be deleted for good. This can't be undone.".printf (what);
        ask.buttons = { "Cancel", "Empty Trash" };
        ask.cancel_button = 0;
        ask.default_button = 0;
        try { if ((yield ask.choose (this, null)) != 1) return; } catch (Error e) { return; }
        int left = 0;
        SourceFunc back = empty_trash.callback;
        new Thread<void> ("empty-trash", () => { left = Session.Trash.empty (); Idle.add ((owned) back); });
        yield;
        show_trash_state ();
        if (left > 0) desk.say ("Desktop", "Desktop", "%d %s couldn't be deleted from the Trash.".printf (left, left == 1 ? "item" : "items"));
    }

    private async void trash_paths (string[] paths) {
        foreach (var p in paths) {
            try { yield File.new_for_path (p).trash_async (Priority.DEFAULT, null); }
            catch (Error e) { desk.say ("Desktop", "Desktop", "“%s” couldn't be moved to the Trash: %s".printf (Path.get_basename (p), e.message)); }
        }
        refresh ();
    }

    /// Cut or copied: on the clipboard as Files and other file managers put them, so they paste there too.
    private void to_clipboard (bool cut) {
        var paths = chosen ();
        if (paths.length == 0) return;
        Gdk.ContentProvider[] parts = {
            new Gdk.ContentProvider.for_bytes ("x-special/gnome-copied-files", new Bytes (Session.FileClip.to_text (paths, cut).data)),
            new Gdk.ContentProvider.for_bytes ("text/uri-list", new Bytes (Session.FileClip.to_uri_list (paths).data)),
            new Gdk.ContentProvider.for_bytes ("text/plain;charset=utf-8", new Bytes (string.joinv ("\n", paths).data))
        };
        get_clipboard ().set_content (new Gdk.ContentProvider.union (parts));
        cut_paths = cut ? paths : new string[] {};
        show_selection ();
    }

    private bool can_paste () {
        var f = get_clipboard ().formats;
        return f.contain_mime_type ("x-special/gnome-copied-files") || f.contain_mime_type ("text/uri-list");
    }

    private async void paste () {
        var cb = get_clipboard ();
        string[] paths = {};
        bool cut = false;
        try {
            unowned string? mime;
            var stream = yield cb.read_async ({ "x-special/gnome-copied-files", "text/uri-list" }, Priority.DEFAULT, null, out mime);
            var mem = new MemoryOutputStream.resizable ();
            yield mem.splice_async (stream, OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET, Priority.DEFAULT, null);
            var bytes = mem.steal_as_bytes ();
            var text = (string) Bytes.unref_to_data (bytes);
            paths = Session.FileClip.parse (text ?? "", out cut);
        } catch (Error e) { return; }
        DirUtils.create_with_parents (folder, 0755);
        string[] made = {};
        foreach (var p in paths) {
            try { made += cut ? Session.FileOps.move_into (p, folder) : Session.FileOps.copy_into (p, folder); }
            catch (Error e) { desk.say ("Desktop", "Desktop", "“%s” couldn't be pasted: %s".printf (Path.get_basename (p), e.message)); }
        }
        if (cut) { cb.set_content (null); cut_paths = {}; }
        refresh ();
        selected.remove_all ();
        foreach (var m in made) selected.add (m);
        show_selection ();
    }

    /// To the Trash (Files' Trash brings them back).
    private async void delete_chosen () {
        var paths = chosen ();
        selected.remove_all ();
        yield trash_paths (paths);
    }

    /// A new folder or file with a free name, then named in place.
    private void make_new (string name, bool is_folder) {
        try {
            DirUtils.create_with_parents (folder, 0755);
            var path = Session.FileOps.unique_path (folder, name);
            if (is_folder) File.new_for_path (path).make_directory ();
            else FileUtils.set_contents (path, "");
            refresh ();
            select_only (path);
            rename (path);
        } catch (Error e) { desk.say ("Desktop", "Desktop", e.message); }
    }

    /// Renamed in place: the name in a box over the icon, its extension left out of the selection.
    private void rename (string path) {
        var tile = tiles.lookup (path);
        if (tile == null) return;
        var label = tile.get_last_child ();
        if (label == null || !(label is Gtk.Label)) return;
        renaming = path;
        var name = Path.get_basename (path);
        var entry = new Gtk.Entry ();
        entry.text = name;
        entry.xalign = 0.5f;
        entry.width_chars = 8;
        entry.add_css_class ("desktop-rename");
        label.visible = false;
        ((Gtk.Box) tile).append (entry);
        bool done = false;
        entry.activate.connect (() => { if (!done) { done = true; commit_rename (path, entry.text); } });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k) => {
            if (k != Gdk.Key.Escape) return false;
            done = true;
            renaming = null;
            refresh ();
            return true;
        });
        entry.add_controller (keys);
        var focus = new Gtk.EventControllerFocus ();
        // a click elsewhere on the desktop keeps the name; another window coming forward doesn't end it
        focus.leave.connect (() => { if (!done && renaming == path && is_active) { done = true; commit_rename (path, entry.text); } });
        entry.add_controller (focus);
        // a moment later, once it's laid out
        int dot = FileUtils.test (path, FileTest.IS_DIR) ? -1 : name.last_index_of (".");
        Idle.add (() => {
            entry.grab_focus ();
            entry.select_region (0, dot > 0 ? name.char_count (dot) : -1);
            return Source.REMOVE;
        });
    }

    private void commit_rename (string path, string typed) {
        renaming = null;
        var name = typed.strip ();
        var old = Path.get_basename (path);
        string? now = null;
        if (name != "" && name != old && !name.contains ("/")) {
            var to = Path.build_filename (Path.get_dirname (path), name);
            if (FileUtils.test (to, FileTest.EXISTS))
                desk.say ("Desktop", "Desktop", "There's already something called “%s” on the desktop.".printf (name));
            else if (FileUtils.rename (path, to) != 0)
                desk.say ("Desktop", "Desktop", "“%s” couldn't be renamed: %s".printf (old, strerror (errno)));
            else {
                // it keeps its place under its new name
                layout.rename (old, name);
                save_layout ();
                now = to;
            }
        }
        refresh ();
        if (now != null) select_only (now);
    }

    /// The desktop's keys, as on Windows (the C# shell's DesktopIconsView.OnKeyDown).
    private bool on_key (uint key, Gdk.ModifierType mods) {
        if (renaming != null || mirror != null || menu_up) return false;
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0, shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        switch (key) {
            case Gdk.Key.Left: case Gdk.Key.KP_Left: return arrow (-1, 0, shift);
            case Gdk.Key.Right: case Gdk.Key.KP_Right: return arrow (1, 0, shift);
            case Gdk.Key.Up: case Gdk.Key.KP_Up: return arrow (0, -1, shift);
            case Gdk.Key.Down: case Gdk.Key.KP_Down: return arrow (0, 1, shift);
            case Gdk.Key.Home: case Gdk.Key.End: {
                string? best = null;
                int bc = key == Gdk.Key.Home ? int.MAX : -1;
                placed.foreach ((k, c) => { if (key == Gdk.Key.Home ? c < bc : c > bc) { best = k; bc = c; } });
                if (best != null) choose_key (best, false);
                return true;
            }
            case Gdk.Key.Menu: case Gdk.Key.F10:
                if (key == Gdk.Key.F10 && !shift) return false;
                key_menu ();
                return true;
            case Gdk.Key.space:
                if (!ctrl || at_key == null) break;
                if (selected.contains (at_key)) selected.remove (at_key); else selected.add (at_key);
                show_selection ();
                return true;
            case Gdk.Key.Return: case Gdk.Key.KP_Enter: open_chosen (); return true;
            case Gdk.Key.F2: var c = chosen (); if (c.length == 1) rename (c[0]); return true;
            case Gdk.Key.Delete: delete_chosen.begin (); return true;
            case Gdk.Key.F5: refresh (); return true;
            case Gdk.Key.a: case Gdk.Key.A:
                if (!ctrl) return false;
                tiles.foreach ((p, t) => selected.add (p));
                show_selection ();
                return true;
            case Gdk.Key.c: case Gdk.Key.C: if (!ctrl) return false; to_clipboard (false); return true;
            case Gdk.Key.x: case Gdk.Key.X: if (!ctrl) return false; to_clipboard (true); return true;
            case Gdk.Key.v: case Gdk.Key.V: if (!ctrl) return false; paste.begin (); return true;
        }
        // typing a name's first letters chooses it
        unichar ch = (unichar) Gdk.keyval_to_unicode (key);
        if (ch != 0 && ch.isprint () && (mods & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)) == 0
            && !(ch == ' ' && typed == "")) {
            var now = get_monotonic_time ();
            if (now - typed_at > 1000000) typed = "";
            typed_at = now;
            typed += ch.to_string ();
            string[] order = {}, keys = {};
            int after = -1;
            for (int c = 0; c < grid_rows * grid_cols; c++) {
                string? k = null;
                placed.foreach ((p, at) => { if (at == c) k = p; });
                if (k == null) continue;
                if (k == at_key) after = keys.length;
                keys += k;
                order += labels.lookup (k) ?? Path.get_basename (k);
            }
            int i = Session.Layout.find_typed (order, typed, after);
            if (i >= 0) choose_key (keys[i], false);
            return true;
        }
        return false;
    }

    private string typed = "";
    private int64 typed_at = 0;

    /// An arrow key: the next icon that way is chosen (Shift: added to what's chosen).
    private bool arrow (int dx, int dy, bool add) {
        var next = Session.Layout.next_to (placed, at_key, dx, dy, grid_rows);
        if (next != null) choose_key (next, add);
        return true;
    }

    private void choose_key (string key, bool add) {
        if (add) { selected.add (key); at_key = key; show_selection (); }
        else select_only (key);
        var tile = tiles.lookup (key);
        if (tile != null) tile.grab_focus ();
    }

    /// The Menu key or Shift+F10: the chosen icon's menu beside it, else the desktop's.
    private void key_menu () {
        var tile = at_key != null && selected.contains (at_key) ? tiles.lookup (at_key) : null;
        if (tile != null) {
            Graphene.Rect r;
            if (tile.compute_bounds (overlay, out r)) { menu (r.origin.x + r.size.width / 2, r.origin.y + r.size.height / 2); return; }
        }
        menu (icons.margin_start + 4, icons.margin_top + 4);
    }

    private bool menu_up = false;

    // ── the menus ──

    private SimpleActionGroup actions = new SimpleActionGroup ();

    private void act (string name, owned Callback what) {
        var a = new SimpleAction (name, null);
        a.activate.connect (() => what ());
        actions.add_action (a);
    }

    /// The desktop's actions, for its menus (the C# shell's DesktopWindow.BuildDesktopMenu and the icons' menu).
    private void make_actions () {
        var size = new SimpleAction.stateful ("size", VariantType.STRING, new Variant.string (layout.size.to_string ()));
        size.activate.connect ((p) => {
            size.set_state (p);
            layout.size = int.parse (p.get_string ()).clamp (0, 2);
            save_layout ();
            refresh ();
        });
        actions.add_action (size);
        var sort = new SimpleAction ("sort", VariantType.STRING);
        sort.activate.connect ((p) => { layout.sort_by (int.parse (p.get_string ())); save_layout (); refresh (); });
        actions.add_action (sort);
        var arrange = new SimpleAction.stateful ("auto-arrange", null, new Variant.boolean (layout.auto_arrange));
        arrange.activate.connect (() => {
            layout.arrange (!layout.auto_arrange);
            arrange.set_state (new Variant.boolean (layout.auto_arrange));
            save_layout ();
            refresh ();
        });
        actions.add_action (arrange);
        var show = new SimpleAction.stateful ("show-icons", null, new Variant.boolean (layout.show_icons));
        show.activate.connect (() => {
            layout.show_icons = !layout.show_icons;
            show.set_state (new Variant.boolean (layout.show_icons));
            save_layout ();
            refresh ();
        });
        actions.add_action (show);
        act ("refresh", () => { layout = new Session.Layout (); refresh (); });
        act ("paste", () => paste.begin ());
        act ("new-folder", () => make_new ("New folder", true));
        act ("new-text", () => make_new ("New text document.txt", false));
        act ("terminal", () => desk.start_program ({ "crimson-terminal", "--dir", folder }));
        act ("display", () => desk.start_program ({ "crimson-settings", "crimson-settings:Displays" }));
        act ("wallpapers", () => desk.start_program ({ "crimson-wallpaper", "--local" }));
        act ("next-wallpaper", () => next_wallpaper ());
        act ("choose-picture", () => choose_picture.begin ());
        act ("online", () => desk.start_program ({ "crimson-wallpaper", "--online" }));
        act ("default-wallpaper", () => set_wallpaper (null));
        act ("appearance", () => desk.start_program ({ "crimson-settings", "crimson-settings:Appearance" }));
        act ("open", () => open_chosen ());
        act ("open-files", () => desk.open_path (folder));
        act ("cut", () => to_clipboard (true));
        act ("copy", () => to_clipboard (false));
        act ("rename", () => { var c = chosen (); if (c.length == 1) rename (c[0]); });
        act ("delete", () => delete_chosen.begin ());
        act ("empty-trash", () => empty_trash.begin ());
        act ("open-home-terminal", () => desk.start_program ({ "crimson-terminal", "--dir", Environment.get_home_dir () }));
        act ("copy-path", () => {
            var paths = chosen ();
            // quoted as Windows' Copy as path does, so a name with spaces pastes as one
            string[] quoted = {};
            foreach (var p in paths) quoted += "\"" + p + "\"";
            if (paths.length > 0) get_clipboard ().set_text (string.joinv (paths.length > 1 ? "\n" : "", quoted));
        });
        var open_with = new SimpleAction ("open-with", VariantType.STRING);
        open_with.activate.connect ((p) => {
            var info = new DesktopAppInfo (p.get_string ());
            if (info == null) return;
            List<File> files = new List<File> ();
            foreach (var c in chosen ()) files.append (File.new_for_path (c));
            try { info.launch (files, get_display ().get_app_launch_context ()); }
            catch (Error e) { desk.say ("Desktop", "Desktop", "%s couldn't open it: %s".printf (info.get_display_name (), e.message)); }
        });
        actions.add_action (open_with);
        var home = new SimpleAction.stateful ("show-home", null, new Variant.boolean (layout.show_home));
        home.activate.connect (() => {
            layout.show_home = !layout.show_home;
            home.set_state (new Variant.boolean (layout.show_home));
            save_layout ();
            refresh ();
        });
        actions.add_action (home);
        var trash = new SimpleAction.stateful ("show-trash", null, new Variant.boolean (layout.show_trash));
        trash.activate.connect (() => {
            layout.show_trash = !layout.show_trash;
            trash.set_state (new Variant.boolean (layout.show_trash));
            save_layout ();
            refresh ();
        });
        actions.add_action (trash);
        insert_action_group ("dt", actions);
    }

    private void set_wallpaper (string? path) {
        var main = mirror ?? this;
        desk.settings.set_string ("WallpaperPath", path);
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        main.settings_changed ();
    }

    /// Choose a picture…: one of your own as the wallpaper.
    private async void choose_picture () {
        var dialog = new Gtk.FileDialog ();
        dialog.title = "Choose a wallpaper";
        var filter = new Gtk.FileFilter ();
        filter.name = "Pictures";
        filter.add_mime_type ("image/*");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        dialog.filters = filters;
        var pictures = Environment.get_user_special_dir (UserDirectory.PICTURES);
        if (pictures != null) dialog.initial_folder = File.new_for_path (pictures);
        try {
            var f = yield dialog.open (this, null);
            if (f != null && f.get_path () != null) set_wallpaper (f.get_path ());
        } catch (Error e) { }
    }

    private void menu (double x, double y) {
        var hit = mirror == null ? icon_at (x, y) : null;
        var m = new GLib.Menu ();
        if (hit != null && is_system (hit)) {
            select_only (hit);
            var open = new GLib.Menu ();
            open.append ("Open", "dt.open");
            if (hit == Session.Layout.HOME) open.append ("Open in Terminal", "dt.open-home-terminal");
            m.append_section (null, open);
            if (hit == Session.Layout.TRASH) {
                ((SimpleAction) actions.lookup_action ("empty-trash")).set_enabled (Session.Trash.count () > 0);
                var empty = new GLib.Menu ();
                empty.append ("Empty Trash…", "dt.empty-trash");
                m.append_section (null, empty);
            }
            var hide = new GLib.Menu ();
            hide.append ("Show on the desktop", hit == Session.Layout.HOME ? "dt.show-home" : "dt.show-trash");
            m.append_section (null, hide);
        } else if (hit != null) {
            if (!selected.contains (hit)) select_only (hit);
            var one = chosen ();
            var open = new GLib.Menu ();
            open.append ("Open", "dt.open");
            if (one.length == 1 && !FileUtils.test (one[0], FileTest.IS_DIR) && !one[0].has_suffix (".desktop"))
                open.append ("Open with Files", "dt.open-files");
            var programs = open_with_menu (one);
            if (programs != null) open.append_submenu ("Open with", programs);
            m.append_section (null, open);
            var clip = new GLib.Menu ();
            clip.append ("Cut", "dt.cut");
            clip.append ("Copy", "dt.copy");
            m.append_section (null, clip);
            var change = new GLib.Menu ();
            if (one.length == 1) change.append ("Rename", "dt.rename");
            change.append ("Delete", "dt.delete");
            m.append_section (null, change);
            var files = new GLib.Menu ();
            files.append ("Copy as path", "dt.copy-path");
            files.append ("Show in Files", "dt.open-files");
            m.append_section (null, files);
        } else {
            if (mirror == null) {
                select_only (null);
                var view = new GLib.Menu ();
                var sizes = new GLib.Menu ();
                sizes.append ("Large icons", "dt.size::2");
                sizes.append ("Medium icons", "dt.size::1");
                sizes.append ("Small icons", "dt.size::0");
                view.append_section (null, sizes);
                var flags = new GLib.Menu ();
                flags.append ("Auto arrange icons", "dt.auto-arrange");
                flags.append ("Show desktop icons", "dt.show-icons");
                view.append_section (null, flags);
                var system = new GLib.Menu ();
                system.append ("Home folder", "dt.show-home");
                system.append ("Trash", "dt.show-trash");
                view.append_section ("Desktop icons", system);
                var sort = new GLib.Menu ();
                sort.append ("Name", "dt.sort::0");
                sort.append ("Size", "dt.sort::1");
                sort.append ("Item type", "dt.sort::2");
                sort.append ("Date modified", "dt.sort::3");
                var top = new GLib.Menu ();
                top.append_submenu ("View", view);
                top.append_submenu ("Sort by", sort);
                top.append ("Refresh", "dt.refresh");
                m.append_section (null, top);
                ((SimpleAction) actions.lookup_action ("paste")).set_enabled (can_paste ());
                var paste = new GLib.Menu ();
                paste.append ("Paste", "dt.paste");
                m.append_section (null, paste);
                var made = new GLib.Menu ();
                made.append ("Folder", "dt.new-folder");
                made.append ("Text document", "dt.new-text");
                var news = new GLib.Menu ();
                news.append_submenu ("New", made);
                m.append_section (null, news);
            }
            var look = new GLib.Menu ();
            var walls = new GLib.Menu ();
            walls.append ("Wallpapers…", "dt.wallpapers");
            walls.append ("Next wallpaper", "dt.next-wallpaper");
            walls.append ("Choose a picture…", "dt.choose-picture");
            walls.append ("Find wallpapers online…", "dt.online");
            walls.append ("Default wallpaper", "dt.default-wallpaper");
            look.append_section (null, walls);
            var settings = new GLib.Menu ();
            settings.append ("Appearance settings", "dt.appearance");
            look.append_section (null, settings);
            var end = new GLib.Menu ();
            end.append ("Open in Terminal", "dt.terminal");
            end.append ("Display settings", "dt.display");
            end.append_submenu ("Personalise", look);
            m.append_section (null, end);
        }
        var pop = new Gtk.PopoverMenu.from_model (m);
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (child);
        pop.pointing_to = { (int) x, (int) y, 1, 1 };
        pop.halign = Gtk.Align.START;
        // no icon's tooltip over the menu while it's up
        tiles.foreach ((p, t) => t.has_tooltip = false);
        pop.closed.connect (() => {
            menu_up = false;
            tiles.foreach ((p, t) => t.has_tooltip = true);
            Idle.add (() => { pop.unparent (); return Source.REMOVE; });
        });
        menu_up = true;
        pop.popup ();
    }

    /// Open with: the programs that say they open this kind of file (for several files, all of their kinds), the
    /// default first. None: no submenu.
    private GLib.Menu? open_with_menu (string[] paths) {
        if (paths.length == 0) return null;
        string[] types = {};
        foreach (var p in paths) {
            if (p.has_suffix (".desktop")) return null;
            try {
                var info = File.new_for_path (p).query_info ("standard::content-type", FileQueryInfoFlags.NONE);
                var t = info.get_content_type ();
                if (t != null && !(t in types)) types += t;
            } catch (Error e) { return null; }
        }
        if (types.length == 0) return null;
        var m = new GLib.Menu ();
        string[] seen = {};
        foreach (var info in AppInfo.get_recommended_for_type (types[0])) {
            var id = info.get_id ();
            if (id == null || id in seen || !info.should_show ()) continue;
            // a program for several kinds must open them all
            bool all = true;
            for (int i = 1; i < types.length && all; i++) {
                all = false;
                foreach (var o in AppInfo.get_recommended_for_type (types[i])) if (o.get_id () == id) { all = true; break; }
            }
            if (!all) continue;
            seen += id;
            var item = new GLib.MenuItem (info.get_display_name (), null);
            item.set_action_and_target_value ("dt.open-with", new Variant.string (id));
            if (info.get_icon () != null) item.set_icon (info.get_icon ());
            m.append_item (item);
            if (seen.length == 8) break;
        }
        return seen.length > 0 ? m : null;
    }

    public delegate void Callback ();
}

}
