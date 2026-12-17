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

        // a click on the empty desktop: nothing chosen; the right button: the icon's menu or the desktop's
        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.pressed.connect ((n, x, y) => {
            if (click.get_current_button () == Gdk.BUTTON_SECONDARY) menu (x, y);
            else if (icon_at (x, y) == null && renaming == null) { select_only (null); grab_focus (); }
        });
        overlay.add_controller (click);
        var keys = new Gtk.EventControllerKey ();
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
        fill ();
    }

    private void show_wallpaper (string? path) {
        if (path != null && FileUtils.test (path, FileTest.EXISTS)) {
            wallpaper.set_filename (path);
            plain (false);
        } else {
            // none installed (or the chosen one gone): the theme's own deep red, drawn by the style sheet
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
        // the icons start clear of the taskbar, on whichever edge it is
        var edge = desk.settings.taskbar_edge;
        icons.margin_start = PAD + (edge == Session.TaskbarEdge.LEFT ? Taskbar.HEIGHT : 0);
        icons.margin_top = PAD + (edge == Session.TaskbarEdge.TOP ? Taskbar.HEIGHT : 0);
        int across = edge.vertical () ? Taskbar.HEIGHT : 0, down = edge.vertical () ? 0 : Taskbar.HEIGHT;
        int rows = int.max (1, (h - 2 * PAD - down) / ch), cols = int.max (1, (w - 2 * PAD - across) / cw);
        if (rows == last_rows && cols == last_cols) return;
        last_rows = rows; last_cols = cols;
        Gtk.Widget? c;
        while ((c = icons.get_first_child ()) != null) icons.remove (c);
        tiles.remove_all ();
        renaming = null;
        if (!layout.show_icons) return;
        var all = items ();
        string[] names = {};
        foreach (var i in all) names += i.name;
        var at = layout.place (names, rows, cols);
        var still = new GenericSet<string> (str_hash, str_equal);
        foreach (var i in all) {
            int cell = at.lookup (i.name);
            var tile = icon_for (i, cw, ch, ic, rows, cols);
            icons.put (tile, (cell / rows) * cw, (cell % rows) * ch);
            tiles.insert (i.path, tile);
            if (selected.contains (i.path)) still.add (i.path);
        }
        // what was chosen stays chosen, if it's still there
        selected = still;
        show_selection ();
    }

    /// Lays the icons out again now (after a change here; the folder watch catches the rest).
    private void refresh () { last_rows = -1; fill (); }

    // ── choosing ──

    /// the chosen icons (their paths), the cut ones (shown faded), and the one being renamed
    private GenericSet<string> selected = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, Gtk.Widget> tiles = new HashTable<string, Gtk.Widget> (str_hash, str_equal);
    private string[] cut_paths = {};
    private string? renaming = null;

    private void select_only (string? path) {
        selected.remove_all ();
        if (path != null) selected.add (path);
        show_selection ();
    }

    private void show_selection () {
        tiles.foreach ((path, tile) => {
            if (selected.contains (path)) tile.add_css_class ("selected"); else tile.remove_css_class ("selected");
            tile.opacity = path in cut_paths ? 0.55 : 1;
        });
    }

    private string[] chosen () {
        string[] r = {};
        selected.foreach ((p) => { if (FileUtils.test (p, FileTest.EXISTS)) r += p; });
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
        box.update_property (Gtk.AccessibleProperty.LABEL, label, -1);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => {
            box.grab_focus ();
            var state = click.get_current_event_state ();
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
                if (selected.contains (item.path)) selected.remove (item.path); else selected.add (item.path);
                show_selection ();
            } else if (!selected.contains (item.path)) select_only (item.path);
            if (n == 2) open_chosen ();
        });
        box.add_controller (click);

        // dragged to another place on the grid: kept there
        var drag = new Gtk.GestureDrag ();
        double sx = 0, sy = 0;
        drag.drag_begin.connect ((x, y) => { icons.get_child_position (box, out sx, out sy); });
        drag.drag_update.connect ((dx, dy) => { if (dx.abs () + dy.abs () > 6) icons.move (box, sx + dx, sy + dy); });
        drag.drag_end.connect ((dx, dy) => {
            if (dx.abs () + dy.abs () <= 6) return;
            int col = ((int) (sx + dx + cw / 2) / cw).clamp (0, cols - 1), row = ((int) (sy + dy + ch / 2) / ch).clamp (0, rows - 1);
            layout.keep (item.name, col, row);
            save_layout ();
            refresh ();
        });
        box.add_controller (drag);
        return box;
    }

    private void save_layout () {
        try { layout.save (); } catch (Error e) { warning ("desktop.json: %s", e.message); }
    }

    // ── doing things (the C# shell's DesktopIconsView) ──

    private void open_chosen () {
        foreach (var p in chosen ()) desk.open_path (p);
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

    /// To the bin (Files' Bin brings them back).
    private async void delete_chosen () {
        foreach (var p in chosen ()) {
            try { yield File.new_for_path (p).trash_async (Priority.DEFAULT, null); }
            catch (Error e) { desk.say ("Desktop", "Desktop", "“%s” couldn't be moved to the bin: %s".printf (Path.get_basename (p), e.message)); }
        }
        selected.remove_all ();
        refresh ();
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
        if (renaming != null || mirror != null) return false;
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0;
        switch (key) {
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
        return false;
    }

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
        if (hit != null) {
            if (!selected.contains (hit)) select_only (hit);
            var one = chosen ();
            var open = new GLib.Menu ();
            open.append ("Open", "dt.open");
            if (one.length == 1 && !FileUtils.test (one[0], FileTest.IS_DIR) && !one[0].has_suffix (".desktop"))
                open.append ("Open with Files", "dt.open-files");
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
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return Source.REMOVE; }));
        pop.popup ();
    }

    public delegate void Callback ();
}

}
