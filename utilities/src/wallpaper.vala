// SPDX-License-Identifier: GPL-3.0-or-later
// Wallpapers: "Find online" searches Wallhaven and Openverse for full-resolution wallpapers (at least the screen's
// size, as chosen), with previews; "Set as wallpaper" downloads the original to ~/Pictures/Wallpapers. "My
// wallpapers" shows the collection, saved ones or any folder, and the slideshow. The wallpaper itself is the shell's:
// it's set, and the slideshow chosen, through it on the session bus.
//   crimson-wallpaper [--online|--local|--choose] [--sample [online|local]] [--screenshot FILE] [--light]
//   --choose   My wallpapers, asking at once for a picture of your own (the desktop's "Change wallpaper…")
using Utility;

delegate void Act ();

int main (string[] args) {
    string start = "online";
    string[] rest = {};
    for (int i = 0; i < args.length; i++) {
        if (args[i] == "--online") { start = "online"; continue; }
        if (args[i] == "--local") { start = "local"; continue; }
        if (args[i] == "--choose") { start = "choose"; continue; }
        if (args[i] == "--sample" && i + 1 < args.length && !args[i + 1].has_prefix ("-")) { start = args[i + 1]; rest += args[i]; i++; continue; }
        rest += args[i];
    }
    return Utility.run ("org.redstaros.Wallpaper", rest, (app, sample) => new WallpaperWindow (app, sample, start));
}

/// Pictures made small on a thread of their own: a file, at a width, onto the pictures waiting for it.
class PicLoader : Object {
    private AsyncQueue<string> queue = new AsyncQueue<string> ();
    private HashTable<string, GenericArray<Gtk.Picture>> waiting = new HashTable<string, GenericArray<Gtk.Picture>> (str_hash, str_equal);
    private HashTable<string, Gdk.Texture> made = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private bool started;

    /// The picture small; with an `accent`, in that accent (Crimson.AccentPicture).
    public void load (string path, Gtk.Picture into, string accent = "") {
        // the accent is part of what's asked for, so one drawn in the last accent isn't shown for the next
        var file = accent == "" ? path : accent + "\t" + path;
        var t = made.lookup (file);
        if (t != null) { into.paintable = t; return; }
        var w = waiting.lookup (file);
        if (w != null) { w.add (into); return; }
        w = new GenericArray<Gtk.Picture> ();
        w.add (into);
        waiting.insert (file, w);
        if (!started) { started = true; new Thread<void*> ("pictures", work); }
        queue.push (file);
    }

    public void put (string file, Gdk.Texture t) {
        made.insert (file, t);
        var w = waiting.take (file);
        if (w != null) foreach (var p in w) p.paintable = t;
    }

    private void* work () {
        while (true) {
            var file = queue.pop ();
            int tab = file[0] == '#' ? file.index_of_char ('\t') : -1;
            Gdk.Pixbuf? pb = null;
            int w = 0, h = 0;
            try {
                Gdk.Pixbuf.get_file_info (file.substring (tab + 1), out w, out h);
                pb = new Gdk.Pixbuf.from_file_at_scale (file.substring (tab + 1), 480, 300, true);
                var turned = pb.apply_embedded_orientation ();
                if (turned != null) {
                    if ((pb.width > pb.height) != (turned.width > turned.height)) { int t = w; w = h; h = t; }
                    pb = turned;
                }
                if (tab > 0) pb = Crimson.AccentPicture.tinted (pb, file.substring (0, tab));
            } catch (Error e) { pb = null; }
            var done = pb;
            var f = file;
            Idle.add (() => {
                if (done != null) {
                    var texture = Gdk.Texture.for_pixbuf (done);
                    texture.set_data<int> ("original-width", w);
                    texture.set_data<int> ("original-height", h);
                    put (f, texture);
                }
                else waiting.remove (f);
                return GLib.Source.REMOVE;
            });
        }
    }
}

class WallpaperWindow : Gtk.ApplicationWindow {
    private bool sample;
    private PicLoader pics = new PicLoader ();
    private HashTable<string, string> prefs = new HashTable<string, string> (str_hash, str_equal);
    private Soup.Session? soup;
    private string placement = "cover";
    private int monitor_scale = 1;
    private int screen_w = 1920;
    private int screen_h = 1080;
    private Gtk.Stack tabs = new Gtk.Stack ();
    private Gtk.Button tab_online;
    private Gtk.Button tab_local;

    // online
    private Gtk.SearchEntry query = new Gtk.SearchEntry ();
    private Gtk.DropDown source = new Gtk.DropDown.from_strings ({ "Wallhaven", "Openverse (Creative Commons)" });
    private Gtk.DropDown sort = new Gtk.DropDown.from_strings ({ "Relevance", "Top", "Latest", "Random", "Most viewed" });
    private string[] sort_ids = { "relevance", "top", "latest", "random", "views" };
    private Gtk.DropDown size = new Gtk.DropDown.from_strings ({ "", "Full HD (1920 × 1080)", "QHD (2560 × 1440)", "4K (3840 × 2160)", "Any size" });
    private Gtk.ToggleButton cat_general = new Gtk.ToggleButton.with_label ("General");
    private Gtk.ToggleButton cat_anime = new Gtk.ToggleButton.with_label ("Anime");
    private Gtk.ToggleButton cat_people = new Gtk.ToggleButton.with_label ("People");
    private Gtk.Box categories = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    private Gtk.Box colours = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
    private Gtk.Box recent = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.FlowBox grid = new Gtk.FlowBox ();
    private Gtk.Button more;
    private string? colour;
    private WallQuery? last;
    private WallPage? last_page;
    private bool loading;
    private Cancellable? searching;

    // the preview
    private Gtk.Box preview = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Picture preview_pic = new Gtk.Picture ();
    private Gtk.Label preview_title = new Gtk.Label ("");
    private Gtk.Label preview_info = new Gtk.Label ("");
    private Gtk.Button set_btn;
    private Gtk.Button save_btn;
    private Gtk.ProgressBar progress = new Gtk.ProgressBar ();
    private Gtk.Label preview_status = new Gtk.Label ("");
    private WallResult? selected;
    private Gtk.Widget? selected_card;
    private Binding? preview_bind;

    // mine
    private Gtk.FlowBox local_grid = new Gtk.FlowBox ();
    private Gtk.Label folder_label = new Gtk.Label ("");
    private Gtk.CheckButton slideshow = new Gtk.CheckButton.with_label ("Change the wallpaper every");
    private Gtk.SpinButton minutes = new Gtk.SpinButton.with_range (1, 1440, 1);
    private string? folder;
    private bool local_dirty = true;
    private string accent = "";

    public WallpaperWindow (Gtk.Application app, bool sample, string start) {
        Object (application: app, title: "Wallpapers");
        this.sample = sample;
        set_default_size (1060, 720);
        wall_css ();
        load_settings ();
        var mon = Gdk.Display.get_default ().get_monitors ().get_item (0) as Gdk.Monitor;
        if (mon != null) {
            var g = mon.geometry;
            monitor_scale = mon.scale_factor;
            screen_w = g.width * mon.scale_factor;
            screen_h = g.height * mon.scale_factor;
        }
        if (sample) { screen_w = 2560; screen_h = 1440; }

        var b = body ();
        Gtk.Box actions;
        b.append (header ("settings", "Wallpapers", out actions));
        var seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        seg.add_css_class ("deck-seg");
        tab_online = new Gtk.Button.with_label ("Find online");
        tab_local = new Gtk.Button.with_label ("My wallpapers");
        tab_online.clicked.connect (() => show_tab ("online"));
        tab_local.clicked.connect (() => show_tab ("local"));
        seg.append (tab_online);
        seg.append (tab_local);
        seg.valign = Gtk.Align.CENTER;
        var position = new Gtk.DropDown.from_strings ({ "Cover", "Tile", "Center", "Stretch" });
        string[] modes = { "cover", "tile", "center", "stretch" };
        position.add_css_class ("wall-placement");
        position.update_property (Gtk.AccessibleProperty.LABEL, "Placement", -1);
        position.tooltip_text = "How pictures fill the desktop, including slideshows";
        for (int i = 0; i < modes.length; i++)
            if (prefs.lookup ("WallpaperPlacement") == modes[i]) position.selected = i;
        placement = modes[position.selected];
        position.notify["selected"].connect (() => {
            if (position.selected >= modes.length) return;
            var next = modes[position.selected];
            if (next == placement) return;
            if (!sample && !shell_call ("SetSetting", new Variant ("(ss)", "WallpaperPlacement", next))) {
                for (int i = 0; i < modes.length; i++) if (modes[i] == placement) position.selected = i;
                var alert = new Gtk.AlertDialog ("The desktop couldn't save the wallpaper placement.");
                alert.show (this);
                return;
            }
            placement = next;
            if (folder != null) load_folder (folder, false);
        });
        seg.prepend (position);
        actions.append (seg);
        tabs.add_named (online_page (), "online");
        tabs.add_named (local_page (), "local");
        tabs.vexpand = true;
        b.append (tabs);
        child = glass_page (this, b);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => { if (k == Gdk.Key.Escape) { close (); return true; } return false; });
        ((Gtk.Widget) b).add_controller (keys);
        close_request.connect (() => { if (searching != null) searching.cancel (); return false; });
        // the accent may change while this is open: back at the window, the prints that follow it are drawn again
        accent = chosen_accent ();
        notify["is-active"].connect (() => {
            if (!is_active || chosen_accent () == accent) return;
            accent = chosen_accent ();
            if (folder != null) load_folder (folder, false);
        });
        show_tab (start == "local" || start == "choose" ? "local" : "online");
        if (start == "choose" && !sample) map.connect (() => { if (!asked) { asked = true; choose_picture.begin (); } });
        if (start == "online") search.begin (true);
    }

    private static bool css_added;

    private static void wall_css () {
        if (css_added) return;
        css_added = true;
        var css = new StringBuilder ("""
            window .deck-seg > dropdown.wall-placement > button { border-radius: 999px; margin: 0 1px; padding: 0 14px; }
            button.wall-card { padding: 7px; border-radius: 3px; border: none; background-color: #4A3424;
                background-image: linear-gradient(135deg, #74513A, #3E2A1A 40%, #5E412A 68%, #33231A);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), inset 0 -1px rgba(0, 0, 0, 0.55), 0 0 0 1px rgba(0, 0, 0, 0.6),
                    0 3px 4px rgba(0, 0, 0, 0.35), 0 8px 16px rgba(0, 0, 0, 0.30); }
            button.wall-card:hover { background-image: linear-gradient(135deg, #82593F, #47301E 40%, #694930 68%, #3A281D); }
            button.wall-card.on { box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), inset 0 -1px rgba(0, 0, 0, 0.55),
                    0 0 0 1px rgba(0, 0, 0, 0.6), 0 0 0 4px @accent, 0 0 16px alpha(@accent, 0.55); }
            button.wall-card overlay { border-radius: 0; }
            button.wall-card picture { border-radius: 0; border: 5px solid #F3EEE1; }
            .wall-badge { color: #2B2112; border-radius: 2px; padding: 1px 7px; font-size: 10.5px; font-weight: bold; margin: 10px;
                background-image: linear-gradient(to bottom, #EED58C, #C9A24A 55%, #A88234);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.55), 0 0 0 1px rgba(60, 40, 10, 0.55), 0 1px 2px rgba(0, 0, 0, 0.4); }
            .wall-credit { margin: 7px 0 0 0; font-weight: normal; }
            .wall-saved { color: #FFFFFF; background-image: linear-gradient(to bottom, #3DA35A, #1D7A3A);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.35), 0 0 0 1px rgba(0, 40, 10, 0.6); }
            .wall-preview { background-color: @panel; border: 1px solid @panel_border; border-radius: 12px; padding: 22px; }
            .wall-preview > picture { border-radius: 0; border: 6px solid #F3EEE1; background-color: #F3EEE1; margin-bottom: 8px;
                outline: 8px solid #5A3E28; outline-offset: 0;
                box-shadow: 0 0 0 9px #1A120C, 0 10px 18px 6px rgba(0, 0, 0, 0.40); }
            .high-contrast button.wall-card { background: black; box-shadow: none; border: 2px solid white; }
            .high-contrast button.wall-card.on { border-color: #FFD700; }
            .high-contrast button.wall-card picture, .high-contrast .wall-preview > picture { border-color: black; box-shadow: none; }
            .high-contrast .wall-badge, .high-contrast .wall-saved { background: black; color: white; box-shadow: none; border: 1px solid white; }
            button.chip { border-radius: 999px; padding: 2px 10px; min-height: 0; font-size: 12.5px; }
            togglebutton.cat, button.cat { border-radius: 999px; padding: 3px 12px; min-height: 0; }
            button.colour { border-radius: 999px; min-width: 22px; min-height: 22px; padding: 0; border: 1px solid alpha(@fg, 0.3);
                box-shadow: inset 0 3px 3px -1px rgba(255, 255, 255, 0.45), inset 0 -2px 3px rgba(0, 0, 0, 0.35), 0 1px 2px rgba(0, 0, 0, 0.4); }
            button.colour.on { box-shadow: inset 0 3px 3px -1px rgba(255, 255, 255, 0.45), inset 0 -2px 3px rgba(0, 0, 0, 0.35), 0 0 0 2px @accent; }
        """);
        foreach (var hex in WALL_PALETTE) css.append ("button.c-%s { background: #%s; }\n".printf (hex, hex));
        var p = new Gtk.CssProvider ();
        p.load_from_string (css.str);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    private void show_tab (string name) {
        tabs.visible_child_name = name;
        if (name == "online") { tab_online.add_css_class ("on"); tab_local.remove_css_class ("on"); query.grab_focus (); }
        else {
            tab_local.add_css_class ("on");
            tab_online.remove_css_class ("on");
            if (local_dirty) { local_dirty = false; load_folder (default_folder (), false); }
        }
    }

    // ── the shell's settings ──

    private void load_settings () {
        if (sample) {
            var root = Path.build_filename (Environment.get_tmp_dir (), "crimson-wallpaper-sample");
            DirUtils.create_with_parents (root, 0755);
            for (int i = 0; i < 9; i++) {
                var f = Path.build_filename (root, "wallpaper-%d.png".printf (i));
                if (!FileUtils.test (f, FileTest.EXISTS)) { try { sample_picture (480, 270, i * 0.11).save (f, "png"); } catch (Error e) { } }
            }
            prefs.insert ("CollectionFolder", root);
            prefs.insert ("WallpaperPath", Path.build_filename (root, "wallpaper-2.png"));
            prefs.insert ("SlideshowEnabled", "true");
            prefs.insert ("SlideshowMinutes", "30");
            return;
        }
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            var r = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "GetSettings",
                                   null, new VariantType ("(a{ss})"), DBusCallFlags.NO_AUTO_START, 3000);
            var iter = r.get_child_value (0).iterator ();
            string k, v;
            while (iter.next ("{ss}", out k, out v)) prefs.insert (k, v);
        } catch (Error e) { }
    }

    private static string chosen_accent () {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        return accent;
    }

    private void set_setting (string key, string value) {
        prefs.insert (key, value);
        if (!sample) shell_call ("SetSetting", new Variant ("(ss)", key, value));
    }

    private bool set_wallpaper (string? path) {
        prefs.insert ("WallpaperPath", path ?? "");
        if (sample) return true;
        return shell_call ("SetWallpaper", new Variant ("(s)", path ?? ""));
    }

    private string default_folder () {
        var f = prefs.lookup ("WallpaperFolder") ?? "";
        if (f != "" && FileUtils.test (f, FileTest.IS_DIR)) return f;
        if (wall_images_in (wall_save_folder (), 1).length > 0) return wall_save_folder ();
        return prefs.lookup ("CollectionFolder") ?? wall_save_folder ();
    }

    // ── find online ──

    private Gtk.Widget online_page () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        query.placeholder_text = "Search wallpapers: mountains, city at night, space, minimal…";
        query.hexpand = true;
        query.activate.connect (() => search.begin (true));
        top.append (query);
        var go = Crimson.pill ("Search", true);
        go.clicked.connect (() => search.begin (true));
        top.append (go);
        page.append (top);

        var filters = new Gtk.FlowBox ();
        filters.selection_mode = Gtk.SelectionMode.NONE;
        filters.max_children_per_line = 8;
        filters.column_spacing = 14;
        filters.row_spacing = 6;
        filters.append (labelled ("Index", source));
        filters.append (labelled ("Sort", sort));
        filters.append (labelled ("At least", size));
        foreach (var t in new Gtk.ToggleButton[] { cat_general, cat_anime, cat_people }) {
            t.add_css_class ("cat");
            t.toggled.connect (() => { if (last != null) search.begin (true); });
            categories.append (t);
        }
        cat_general.active = true;
        filters.append (categories);
        page.append (filters);
        var sizes = new Gtk.StringList (null);
        sizes.append ("Fits my screen (%d × %d)".printf (screen_w, screen_h));
        foreach (var s in new string[] { "Full HD (1920 × 1080)", "QHD (2560 × 1440)", "4K (3840 × 2160)", "Any size" }) sizes.append (s);
        size.model = sizes;
        size.selected = 0;
        source.notify["selected"].connect (() => {
            categories.visible = source.selected == 0;
            colours.visible = source.selected == 0;
            if (last != null) search.begin (true);
        });
        sort.notify["selected"].connect (() => { if (last != null) search.begin (true); });
        size.notify["selected"].connect (() => { if (last != null) search.begin (true); });

        var any = new Gtk.Button.with_label ("Any");
        any.add_css_class ("chip");
        any.add_css_class ("on");
        any.tooltip_text = "Any colour";
        any.clicked.connect (() => pick_colour (null, any));
        colours.append (any);
        foreach (var hex in WALL_PALETTE) {
            var c = new Gtk.Button ();
            c.add_css_class ("colour");
            c.add_css_class ("c-" + hex);
            c.tooltip_text = "Mostly #" + hex;
            c.valign = Gtk.Align.CENTER;
            var h = hex;
            c.clicked.connect (() => pick_colour (h, c));
            colours.append (c);
        }
        page.append (colours);
        page.append (recent);
        status.add_css_class ("muted");
        status.xalign = 0;
        status.wrap = true;
        page.append (status);
        show_recent ();

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.vexpand = true;
        grid.selection_mode = Gtk.SelectionMode.NONE;
        grid.homogeneous = true;
        grid.max_children_per_line = 8;
        grid.column_spacing = 18;
        grid.row_spacing = 18;
        grid.valign = Gtk.Align.START;
        more = Crimson.pill ("Load more");
        more.halign = Gtk.Align.CENTER;
        more.visible = false;
        more.clicked.connect (() => search.begin (false));
        var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        inner.append (grid);
        inner.append (more);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = inner;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.edge_reached.connect ((pos) => { if (pos == Gtk.PositionType.BOTTOM && more.visible) search.begin (false); });
        row.append (scroll);

        preview.add_css_class ("wall-preview");
        preview.width_request = 300;
        preview.visible = false;
        preview_pic.content_fit = Gtk.ContentFit.CONTAIN;
        preview_pic.height_request = 170;
        preview.append (preview_pic);
        preview_title.add_css_class ("heading");
        preview_title.xalign = 0;
        preview_title.wrap = true;
        preview.append (preview_title);
        preview_info.add_css_class ("muted");
        preview_info.xalign = 0;
        preview_info.wrap = true;
        preview.append (preview_info);
        set_btn = Crimson.pill ("Set as wallpaper", true);
        set_btn.clicked.connect (() => download.begin (true));
        preview.append (set_btn);
        progress.visible = false;
        preview.append (progress);
        save_btn = Crimson.pill ("Save to My wallpapers");
        save_btn.clicked.connect (() => download.begin (false));
        preview.append (save_btn);
        var page_btn = Crimson.pill ("Open its page");
        page_btn.clicked.connect (() => { if (selected != null && !sample) open_link (this, selected.page_url); });
        preview.append (page_btn);
        preview_status.xalign = 0;
        preview_status.wrap = true;
        preview_status.add_css_class ("caption");
        preview.append (preview_status);
        row.append (preview);
        page.append (row);
        return page;
    }

    /// A card's picture at a fixed size, whatever the picture's own: it fills the frame (cropped) and doesn't
    /// widen it, so the grid fits as many as there's room for.
    private static Gtk.Overlay frame (Gtk.Picture pic) {
        var o = new Gtk.Overlay ();
        var room = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        room.set_size_request (232, 131);
        o.child = room;
        pic.content_fit = Gtk.ContentFit.COVER;
        pic.can_shrink = true;
        pic.overflow = Gtk.Overflow.HIDDEN;
        o.add_overlay (pic);
        o.overflow = Gtk.Overflow.HIDDEN;
        return o;
    }

    private Gtk.Box labelled (string text, Gtk.Widget w) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var l = Crimson.muted (text);
        l.valign = Gtk.Align.CENTER;
        l.wrap = false;
        b.append (l);
        b.append (w);
        return b;
    }

    private void pick_colour (string? hex, Gtk.Button b) {
        var c = colours.get_first_child ();
        while (c != null) { c.remove_css_class ("on"); c = c.get_next_sibling (); }
        b.add_css_class ("on");
        colour = hex;
        search.begin (true);
    }

    private string recent_file () { return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "wallpaper-searches.json"); }

    private string[] recent_searches () {
        string[] list = {};
        var p = new Json.Parser ();
        try { p.load_from_file (recent_file ()); } catch (Error e) { return list; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return list;
        foreach (var n in root.get_array ().get_elements ()) if (n.get_value_type () == typeof (string)) list += n.get_string ();
        return list;
    }

    private void remember (string q) {
        if (sample) return;
        var list = wall_remember (recent_searches (), q);
        var b = new Json.Builder ();
        b.begin_array ();
        foreach (var s in list) b.add_string_value (s);
        b.end_array ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        try {
            DirUtils.create_with_parents (Path.get_dirname (recent_file ()), 0700);
            FileUtils.set_contents (recent_file (), g.to_data (null));
        } catch (Error e) { }
        show_recent ();
    }

    private void show_recent () {
        var c = recent.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); recent.remove (c); c = n; }
        var list = sample ? new string[] { "mountains", "city at night", "minimal red" } : recent_searches ();
        recent.visible = list.length > 0;
        if (list.length == 0) return;
        var l = Crimson.muted ("Recent:");
        l.valign = Gtk.Align.CENTER;
        recent.append (l);
        for (int i = 0; i < list.length && i < 8; i++) {
            var b = new Gtk.Button.with_label (list[i]);
            b.add_css_class ("chip");
            b.add_css_class ("flat");
            var q = list[i];
            b.clicked.connect (() => { query.text = q; search.begin (true); });
            recent.append (b);
        }
    }

    private Soup.Session session () {
        if (soup == null) {
            soup = new Soup.Session ();
            soup.user_agent = "CrimsonBanner-Wallpapers";
            soup.timeout = 30;
        }
        return soup;
    }

    private async Bytes fetch (string url, Cancellable? cancel) throws Error {
        var msg = new Soup.Message ("GET", url);
        var bytes = yield session ().send_and_read_async (msg, Priority.DEFAULT, cancel);
        if (msg.status_code == 429) throw new IOError.BUSY ("The wallpaper index is busy (too many searches). Wait a minute and try again.");
        if (msg.status_code < 200 || msg.status_code >= 300) throw new IOError.FAILED ("The wallpaper index answered %u %s.", msg.status_code, msg.reason_phrase ?? "");
        return bytes;
    }

    private static string text_of (Bytes b) {
        unowned uint8[] data = b.get_data ();
        var s = new StringBuilder.sized (data.length + 1);
        s.append_len ((string) data, data.length);
        return s.str;
    }

    private WallQuery current_query () {
        var q = new WallQuery ();
        q.text = query.text;
        q.source = WALL_SOURCES[source.selected];
        q.sort = sort_ids[sort.selected];
        int[,] dims = { { screen_w, screen_h }, { 1920, 1080 }, { 2560, 1440 }, { 3840, 2160 }, { 0, 0 } };
        q.min_width = dims[size.selected, 0];
        q.min_height = dims[size.selected, 1];
        q.general = cat_general.active;
        q.anime = cat_anime.active;
        q.people = cat_people.active;
        q.colour = colour;
        return q;
    }

    private async void search (bool fresh) {
        if (loading && !fresh) return;
        if (!fresh && (last == null || last_page == null || last_page.page >= last_page.last_page)) return;
        if (searching != null) searching.cancel ();
        var cancel = new Cancellable ();
        searching = cancel;
        loading = true;
        var q = fresh ? current_query () : last.next_page (last_page);
        if (fresh) {
            var c = grid.get_first_child ();
            while (c != null) { var n = c.get_next_sibling (); grid.remove (c); c = n; }
            if (q.text.strip () != "") remember (q.text);
        }
        if (!fresh) status.label = "Loading more…";
        else if (q.text.strip () == "") status.label = "Loading popular wallpapers…";
        else status.label = "Searching %s for “%s”…".printf (wall_source_name (q.source), q.text.strip ());
        more.visible = false;
        WallPage page;
        if (sample) page = sample_page ();
        else {
            try {
                var url = q.source == "openverse" ? openverse_url (q) : wallhaven_url (q);
                var got = yield fetch (url, cancel);
                var json = text_of (got);
                page = q.source == "openverse" ? parse_openverse (json, q.page, q.min_width, q.min_height) : parse_wallhaven (json, q.page);
            } catch (Error e) {
                if (cancel.is_cancelled ()) return;
                page = new WallPage ();
                page.error = e is IOError.BUSY || e.message.has_prefix ("The wallpaper index") ? e.message : "Couldn't reach the wallpaper index. Check your internet connection.";
            }
        }
        if (searching == cancel) loading = false;
        if (cancel.is_cancelled ()) return;
        last = q;
        last_page = page;
        if (page.error != null) { status.label = page.error; return; }
        foreach (var r in page.items) grid.append (card (r, cancel));
        int shown = 0;
        var ch = grid.get_first_child ();
        while (ch != null) { shown++; ch = ch.get_next_sibling (); }
        if (shown == 0) status.label = "Nothing found. Try other words, a lower resolution, or the other index.";
        else {
            var words = new StringBuilder ();
            words.append ("%s wallpapers".printf (page.total > 0 ? page.total.to_string () : shown.to_string ()));
            if (q.text.strip () == "") { if (q.source == "wallhaven") words.append (": this year's most popular"); }
            else words.append (" for “%s”".printf (q.text.strip ()));
            if (q.min_width > 0) words.append (" · at least %d × %d".printf (q.min_width, q.min_height));
            words.append (" · " + wall_source_name (q.source));
            status.label = words.str;
        }
        more.visible = page.page < page.last_page && page.items.length > 0;
    }

    private WallPage sample_page () {
        var page = new WallPage ();
        string[] titles = { "General wallpaper", "General wallpaper", "Nature wallpaper", "General wallpaper", "City wallpaper", "Space wallpaper", "General wallpaper", "Nature wallpaper" };
        int[,] dims = { { 3840, 2160 }, { 2560, 1440 }, { 3840, 2160 }, { 1920, 1080 }, { 5120, 2880 }, { 2560, 1440 }, { 3840, 2160 }, { 2560, 1440 } };
        var root = prefs.lookup ("CollectionFolder") ?? "/tmp";
        for (int i = 0; i < titles.length; i++) {
            var r = new WallResult ();
            r.source = "wallhaven";
            r.id = "s%d".printf (i);
            r.title = titles[i];
            r.thumb_url = Path.build_filename (root, "wallpaper-%d.png".printf (i));
            r.full_url = r.thumb_url;
            r.width = dims[i, 0];
            r.height = dims[i, 1];
            r.page_url = "https://wallhaven.cc";
            page.items.add (r);
        }
        page.total = 2481;
        page.last_page = 4;
        return page;
    }

    private Gtk.Widget card (WallResult r, Cancellable cancel) {
        var b = new Gtk.Button ();
        b.add_css_class ("wall-card");
        b.tooltip_text = r.title + (r.resolution != "" ? ", " + r.resolution : "");
        var pic = new Gtk.Picture ();
        var o = frame (pic);
        if (r.width > 0) {
            var badge = new Gtk.Label ((r.quality != "" ? r.quality + " · " : "") + r.resolution);
            badge.add_css_class ("wall-badge");
            badge.halign = Gtk.Align.END;
            badge.valign = Gtk.Align.END;
            o.add_overlay (badge);
        }
        var saved = new Gtk.Label ("Saved");
        saved.add_css_class ("wall-badge");
        saved.add_css_class ("wall-saved");
        saved.halign = Gtk.Align.START;
        saved.valign = Gtk.Align.START;
        saved.visible = !sample && FileUtils.test (wall_local_path (r, wall_save_folder ()), FileTest.EXISTS);
        o.add_overlay (saved);
        b.child = o;
        b.halign = Gtk.Align.CENTER;
        b.set_data<Gtk.Label> ("saved", saved);
        b.clicked.connect (() => pick (r, b, pic));
        var twice = new Gtk.GestureClick ();
        twice.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        twice.pressed.connect ((n, x, y) => { if (n == 2) { pick (r, b, pic); download.begin (true); } });
        b.add_controller (twice);
        if (sample && selected == null) pick (r, b, pic);              // the sample shows its preview
        if (sample) pics.load (r.thumb_url, pic);
        else thumb.begin (r.thumb_url, pic, cancel);
        return b;
    }

    private async void thumb (string url, Gtk.Picture pic, Cancellable cancel) {
        var cache = Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "wallthumbs");
        var file = Path.build_filename (cache, Checksum.compute_for_string (ChecksumType.SHA1, url) + ".img");
        if (!FileUtils.test (file, FileTest.EXISTS)) {
            try {
                var bytes = yield fetch (url, cancel);
                DirUtils.create_with_parents (cache, 0700);
                FileUtils.set_data (file + ".part", bytes.get_data ());
                FileUtils.rename (file + ".part", file);
            } catch (Error e) { return; }
        }
        pics.load (file, pic);
    }

    private void pick (WallResult r, Gtk.Widget card, Gtk.Picture pic) {
        if (selected_card != null) selected_card.remove_css_class ("on");
        selected_card = card;
        card.add_css_class ("on");
        selected = r;
        preview.visible = true;
        if (preview_bind != null) preview_bind.unbind ();
        preview_bind = pic.bind_property ("paintable", preview_pic, "paintable", BindingFlags.SYNC_CREATE);   // when it comes
        preview_title.label = r.title;
        var lines = new StringBuilder ();
        if (r.resolution != "") {
            lines.append ("%s (%s)".printf (r.resolution, r.quality));
            if (r.width >= screen_w && r.height >= screen_h) lines.append (", sharp on your screen");
            else lines.append (", smaller than your screen");
            lines.append ("\n");
        }
        lines.append (wall_source_name (r.source));
        if (r.creator != null) lines.append ("\nBy " + r.creator);
        if (r.licence != null) lines.append ("\n" + r.licence + ": its credit is kept in Wallpapers/credits.txt");
        preview_info.label = lines.str;
        var saved = !sample && FileUtils.test (wall_local_path (r, wall_save_folder ()), FileTest.EXISTS);
        preview_status.label = saved ? "Saved in " + short_path (wall_local_path (r, wall_save_folder ())) : "";
        save_btn.sensitive = !saved;
        progress.visible = false;
    }

    private string short_path (string p) {
        var home = Environment.get_home_dir ();
        return p.has_prefix (home) ? "~" + p.substring (home.length) : p;
    }

    private async void download (bool apply) {
        var r = selected;
        if (r == null) return;
        var chosen = selected_card;
        if (sample) { preview_status.label = "Wallpaper set."; return; }
        set_btn.sensitive = false;
        save_btn.sensitive = false;
        progress.fraction = 0;
        progress.visible = true;
        preview_status.label = "Downloading the full-size picture…";
        var folder = wall_save_folder ();
        var target = wall_local_path (r, folder);
        try {
            if (!FileUtils.test (target, FileTest.EXISTS)) {
                DirUtils.create_with_parents (folder, 0755);
                var msg = new Soup.Message ("GET", r.full_url);
                var input = yield session ().send_async (msg, Priority.DEFAULT, null);
                if (msg.status_code < 200 || msg.status_code >= 300) throw new IOError.FAILED ("the server answered %u %s", msg.status_code, msg.reason_phrase ?? "");
                int64 total = msg.response_headers.get_content_length ();
                var part = File.new_for_path (target + ".part");
                var output = yield part.replace_async (null, false, FileCreateFlags.REPLACE_DESTINATION, Priority.DEFAULT, null);
                int64 done = 0;
                while (true) {
                    var chunk = yield input.read_bytes_async (65536, Priority.DEFAULT, null);
                    if (chunk.get_size () == 0) break;
                    yield output.write_bytes_async (chunk, Priority.DEFAULT, null);
                    done += chunk.get_size ();
                    if (total > 0) progress.fraction = (double) done / total;
                }
                yield output.close_async (Priority.DEFAULT, null);
                FileUtils.rename (target + ".part", target);
                if (r.source == "openverse") {
                    try {
                        var credits = File.new_for_path (Path.build_filename (folder, "credits.txt"));
                        var s = credits.append_to (FileCreateFlags.NONE);
                        s.write (wall_credit (r, target).data);
                        s.close ();
                    } catch (Error e) { }
                }
            }
            progress.fraction = 1;
            if (apply && !set_wallpaper (target)) preview_status.label = "Saved, but the desktop isn't running to show it: " + short_path (target);
            else preview_status.label = (apply ? "Wallpaper set. " : "Saved. ") + "File: " + short_path (target);
            if (chosen != null) { var badge = chosen.get_data<Gtk.Label> ("saved"); if (badge != null) badge.visible = true; }
            local_dirty = true;
        } catch (Error e) {
            preview_status.label = "Couldn't download it: " + e.message;
        }
        progress.visible = false;
        set_btn.sensitive = true;
        save_btn.sensitive = !FileUtils.test (target, FileTest.EXISTS);
    }

    // ── my wallpapers ──

    private Gtk.Widget local_page () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var bar = new Gtk.FlowBox ();
        bar.selection_mode = Gtk.SelectionMode.NONE;
        bar.max_children_per_line = 8;
        bar.column_spacing = 6;
        bar.row_spacing = 6;
        bar.append (button ("Crimson Banner collection (4K)", () => load_folder (prefs.lookup ("CollectionFolder") ?? wall_save_folder (), true)));
        bar.append (button ("Saved wallpapers", () => load_folder (wall_save_folder (), true)));
        bar.append (button ("Pictures", () => load_folder (Environment.get_user_special_dir (UserDirectory.PICTURES) ?? Path.build_filename (Environment.get_home_dir (), "Pictures"), true)));
        bar.append (button ("Choose a picture…", () => choose_picture.begin ()));
        bar.append (button ("Choose a folder…", () => choose_folder.begin ()));
        bar.append (button ("Use the default wallpaper", () => { set_wallpaper (null); mark_current (); }));
        bar.append (button ("Show in Files", () => { if (!sample) show_folder (this, folder ?? wall_save_folder ()); }));
        page.append (bar);
        folder_label.xalign = 0;
        folder_label.ellipsize = Pango.EllipsizeMode.MIDDLE;
        folder_label.add_css_class ("muted");
        page.append (folder_label);
        var slide = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        slideshow.active = prefs.lookup ("SlideshowEnabled") == "true";
        minutes.value = double.parse (prefs.lookup ("SlideshowMinutes") ?? "10");
        slideshow.toggled.connect (() => set_setting ("SlideshowEnabled", slideshow.active ? "true" : "false"));
        minutes.value_changed.connect (() => set_setting ("SlideshowMinutes", ((int) minutes.value).to_string ()));
        slide.append (slideshow);
        slide.append (minutes);
        var l = new Gtk.Label ("minutes, with the pictures in this folder");
        slide.append (l);
        page.append (slide);
        local_grid.selection_mode = Gtk.SelectionMode.NONE;
        local_grid.homogeneous = true;
        local_grid.max_children_per_line = 8;
        local_grid.column_spacing = 18;
        local_grid.row_spacing = 18;
        local_grid.valign = Gtk.Align.START;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = local_grid;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        page.append (scroll);
        return page;
    }

    private Gtk.Button button (string text, owned Act act) {
        var b = new Gtk.Button.with_label (text);
        b.clicked.connect (() => act ());
        return b;
    }

    private bool asked;

    /// A picture of your own, from anywhere, as the wallpaper.
    private async void choose_picture () {
        var d = new Gtk.FileDialog ();
        d.title = "Change wallpaper";
        var images = new Gtk.FileFilter ();
        images.name = "Pictures";
        images.add_pixbuf_formats ();
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (images);
        d.filters = filters;
        d.default_filter = images;
        try {
            var f = yield d.open (this, null);
            if (f != null && f.get_path () != null && set_wallpaper (f.get_path ())) mark_current ();
        } catch (Error e) { }
    }

    private async void choose_folder () {
        var d = new Gtk.FileDialog ();
        d.title = "Choose a folder of wallpapers";
        try {
            var f = yield d.select_folder (this, null);
            if (f != null && f.get_path () != null) load_folder (f.get_path (), true);
        } catch (Error e) { }
    }

    private void load_folder (owned string dir, bool remember) {
        if (remember) set_setting ("WallpaperFolder", dir);
        folder = dir;
        folder_label.label = short_path (dir);
        var c = local_grid.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); local_grid.remove (c); c = n; }
        var files = wall_images_in (dir);
        if (files.length == 0) {
            var l = Crimson.muted (dir == wall_save_folder () ? "No saved wallpapers yet: find some under Find online." : "No pictures in this folder.");
            l.xalign = 0;
            local_grid.append (l);
            return;
        }
        var credits = wall_credits_in (dir);
        foreach (var f in files) {
            var b = new Gtk.Button ();
            b.add_css_class ("wall-card");
            var name = Path.get_basename (f);
            bool follows = Crimson.AccentPicture.follows (f, prefs.lookup ("CollectionFolder") ?? "");
            // the plaque's lines, and the tooltip's, whose credit keeps its web address
            string[] plaque_lines = {}, lines = { name };
            if (credits[name] != null) { plaque_lines += wall_credit_short (credits[name]); lines += credits[name]; }
            if (follows) { plaque_lines += "Follows your accent colour"; lines += "Follows your accent colour"; }
            b.tooltip_text = string.joinv ("\n", lines);
            b.update_property (Gtk.AccessibleProperty.LABEL,
                               plaque_lines.length > 0 ? name + ", " + string.joinv (", ", plaque_lines) : name, -1);
            var pic = new Gtk.Picture ();
            if (plaque_lines.length > 0) {
                // who made it, on a plaque under the print: their licences ask for it where the picture is shown
                // (or, on those that do, that it follows the accent)
                var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
                card.append (frame (pic));
                var plaque = new Gtk.Label (string.joinv ("\n", plaque_lines));
                plaque.add_css_class ("wall-badge");
                plaque.add_css_class ("wall-credit");
                plaque.wrap = true;
                plaque.wrap_mode = Pango.WrapMode.WORD_CHAR;
                plaque.max_width_chars = 30;
                plaque.justify = Gtk.Justification.CENTER;
                plaque.halign = Gtk.Align.CENTER;
                card.append (plaque);
                b.child = card;
            } else b.child = frame (pic);
            b.valign = Gtk.Align.START;
            b.halign = Gtk.Align.CENTER;
            b.set_data<string> ("file", f);
            var file = f;
            b.clicked.connect (() => {
                if (!set_wallpaper (file)) { folder_label.label = "The desktop isn't running to show it."; return; }
                mark_current ();
            });
            var source_pic = new Gtk.Picture ();
            var mode = placement;
            int sw = screen_w / monitor_scale, sh = screen_h / monitor_scale;
            source_pic.notify["paintable"].connect ((source, spec) => {
                var image = ((Gtk.Picture) source).paintable;
                if (image != null)
                    pic.paintable = new Crimson.Wallpaper (image, mode, image.get_data<int> ("original-width"),
                                                          image.get_data<int> ("original-height"), sw, sh);
            });
            pics.load (f, source_pic, follows ? accent : "");
            local_grid.append (b);
        }
        mark_current ();
    }

    private void mark_current () {
        var current = prefs.lookup ("WallpaperPath") ?? "";
        var c = local_grid.get_first_child ();
        while (c != null) {
            var b = ((Gtk.FlowBoxChild) c).child;
            if (b != null && b.get_data<string> ("file") != null) {
                if (b.get_data<string> ("file") == current) b.add_css_class ("on"); else b.remove_css_class ("on");
            }
            c = c.get_next_sibling ();
        }
    }
}
