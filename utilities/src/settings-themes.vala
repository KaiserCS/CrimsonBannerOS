// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → Appearance → Theme packs: the accent, the glass and the title bars in one file (crimson-gtk/themepack.vala,
// crimson-gtk/THEME-PACKS.md). Choose one of the installed packs, open one someone has shared, or save the look you
// have now as a pack to share. Applying a pack sets the same settings the rest of Appearance and Desktop & Taskbar do,
// through the desktop, so it checks every value and everything that follows those settings follows the pack.

private class ThemePackControls : Gtk.Box {
    private DBusConnection? bus;
    private bool sample;
    private HashTable<string, string> values;
    private Gtk.FlowBox packs = new Gtk.FlowBox ();
    private Gtk.Label status = Utility.status_line ();
    private bool applying = false;

    /// A pack was applied: the window reads the settings again.
    public signal void applied ();

    // for the pictures CI draws, which have no desktop or installed packs
    private const string[] SAMPLES = {
        "[Crimson Banner Theme]\nFormat=1\nName=Crimson Banner\nAccent=#C8102E\nGlassTint=\nGlassOpacity=60\nTitleBars=metal\n",
        "[Crimson Banner Theme]\nFormat=1\nName=Harbour\nAccent=#0078D4\nGlassTint=accent\nGlassOpacity=70\nTitleBars=glass\n",
        "[Crimson Banner Theme]\nFormat=1\nName=Allotment\nAccent=#107C10\nGlassTint=#1E3A24\nGlassOpacity=65\nTitleBars=metal\n",
        "[Crimson Banner Theme]\nFormat=1\nName=Foundry\nAccent=#D83B01\nGlassTint=accent\nGlassOpacity=55\nTitleBars=glass\n"
    };

    public ThemePackControls (DBusConnection? bus, bool sample, HashTable<string, string> values) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        this.values = values;
        packs.selection_mode = Gtk.SelectionMode.NONE;
        packs.homogeneous = true;
        packs.min_children_per_line = 2;
        packs.max_children_per_line = 4;
        packs.column_spacing = 8;
        packs.row_spacing = 8;
        append (packs);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var open = new Gtk.Button.with_label ("Open a theme pack…");
        open.clicked.connect (() => open_pack.begin ());
        var share = new Gtk.Button.with_label ("Save this look as a pack…");
        share.clicked.connect (() => save_pack.begin ());
        actions.append (open);
        actions.append (share);
        append (actions);
        var note = Crimson.muted ("A theme pack sets the accent colour, the glass's tint and opacity and the title bars. "
                                  + "GTK programs, the icons and Firefox's highlights follow it. Share yours as a .crimson-theme file.");
        append (note);
        append (status);
        fill ();
    }

    private Crimson.ThemePack[] list () {
        if (!sample) return Crimson.ThemePack.installed ();
        Crimson.ThemePack[] all = {};
        foreach (var text in SAMPLES) {
            try { all += Crimson.ThemePack.parse (text); } catch (Error e) { critical ("sample pack: %s", e.message); }
        }
        return all;
    }

    private void fill () {
        Gtk.Widget? child;
        while ((child = packs.get_first_child ()) != null) packs.remove (child);
        Gtk.ToggleButton? first = null;
        var all = list ();
        foreach (var p in all) {
            var pack = p;
            var button = new Gtk.ToggleButton ();
            if (first == null) first = button;
            else button.set_group (first);
            button.add_css_class ("settings-theme");
            var tile = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var preview = new Gtk.DrawingArea ();
            preview.content_height = 54;
            preview.content_width = 96;
            preview.set_draw_func ((area, cr, w, h) => draw_preview (cr, w, h, pack));
            tile.append (preview);
            var caption = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
            caption.halign = Gtk.Align.CENTER;
            var tick = new Gtk.Image.from_icon_name ("object-select-symbolic");
            caption.append (tick);
            var name = new Gtk.Label (pack.name);
            name.ellipsize = Pango.EllipsizeMode.END;
            name.max_width_chars = 18;
            caption.append (name);
            tile.append (caption);
            button.child = tile;
            button.tooltip_text = pack.comment != "" ? pack.comment : pack.name;
            button.update_property (Gtk.AccessibleProperty.LABEL, pack.name + " theme pack", -1);
            if (pack.comment != "") button.update_property (Gtk.AccessibleProperty.DESCRIPTION, pack.comment, -1);
            button.active = pack.matches (values);
            tick.visible = button.active;
            button.toggled.connect (() => {
                tick.visible = button.active;
                if (button.active && !applying && !pack.matches (values)) apply.begin (pack);
            });
            packs.insert (button, -1);
        }
        if (all.length == 0) packs.insert (Crimson.muted ("No theme packs are installed. Open one someone has shared."), -1);
    }

    /// A small picture of the pack: the desktop light or dark, a window with its accent key, and the glass along the
    /// bottom in its tint and opacity.
    private void draw_preview (Cairo.Context cr, int w, int h, Crimson.ThemePack pack) {
        var theme = pack.mode != "" ? pack.mode : (values.lookup ("Theme") ?? "Dark");
        bool light = theme == "Light";
        var bg = Gdk.RGBA ();
        bg.parse (light ? "#E8E8EC" : "#1C1C1F");
        rounded (cr, 0, 0, w, h, 6);
        Gdk.cairo_set_source_rgba (cr, bg);
        cr.fill ();
        // a window, its title bar in metal or glass
        var win = Gdk.RGBA ();
        win.parse (light ? "#FFFFFF" : "#2A2A2F");
        rounded (cr, w * 0.14, h * 0.12, w * 0.62, h * 0.56, 4);
        Gdk.cairo_set_source_rgba (cr, win);
        cr.fill ();
        var tint = Gdk.RGBA ();
        tint.parse (Crimson.Theme.taskbar_tint_hex (pack.glass_tint, pack.accent));
        if (pack.title_bars == "glass") {
            tint.alpha = (float) (pack.glass_opacity / 100.0);
            Gdk.cairo_set_source_rgba (cr, tint);
        } else cr.set_source_rgb (0.55, 0.56, 0.6);
        cr.rectangle (w * 0.14 + 2, h * 0.12 + 2, w * 0.62 - 4, h * 0.11);
        cr.fill ();
        // the accent key
        var accent = Gdk.RGBA ();
        accent.parse (pack.accent);
        rounded (cr, w * 0.48, h * 0.48, w * 0.22, h * 0.13, h * 0.065);
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.fill ();
        // the taskbar's glass
        tint.alpha = (float) (pack.glass_opacity / 100.0);
        cr.rectangle (0, h * 0.8, w, h * 0.2);
        Gdk.cairo_set_source_rgba (cr, tint);
        cr.fill ();
        cr.set_source_rgba (1, 1, 1, 0.22);
        cr.rectangle (0, h * 0.8, w, 1);
        cr.fill ();
    }

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    private async void apply (Crimson.ThemePack pack) {
        applying = true;
        sensitive = false;
        try {
            foreach (var line in pack.settings ()) {
                var kv = line.split ("\t", 2);
                if (!sample)
                    yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetSetting",
                                    new Variant ("(ss)", kv[0], kv[1]), null, DBusCallFlags.NO_AUTO_START, 3000);
                values.insert (kv[0], kv[1]);
            }
            status.label = "Applied %s.".printf (pack.name);
        } catch (Error e) {
            status.label = "Couldn’t apply %s. Check the desktop connection and try again.".printf (pack.name);
        }
        sensitive = true;
        applying = false;
        applied ();
    }

    private async void open_pack () {
        if (sample) return;
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Open a theme pack";
        var types = new Gtk.FileFilter ();
        types.name = "Theme packs (.crimson-theme)";
        types.add_pattern ("*" + Crimson.ThemePack.EXTENSION);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (types);
        chooser.filters = filters;
        string? path = null;
        try {
            var file = yield chooser.open (get_root () as Gtk.Window, null);
            path = file.get_path ();
        } catch (Error e) { return; }      // dismissed
        if (path == null) return;
        try {
            var installed = Crimson.ThemePack.install (path);
            var pack = Crimson.ThemePack.load (installed);
            fill ();
            yield apply (pack);
        } catch (Crimson.ThemePackError e) {
            status.label = "That file can’t be used as a theme pack. %s".printf (e.message);
        } catch (Error e) {
            status.label = "Couldn’t open that theme pack: %s".printf (e.message);
        }
    }

    private async void save_pack () {
        if (sample) return;
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Save this look as a theme pack";
        chooser.initial_name = "My look" + Crimson.ThemePack.EXTENSION;
        string? path = null;
        try {
            var file = yield chooser.save (get_root () as Gtk.Window, null);
            path = file.get_path ();
        } catch (Error e) { return; }      // dismissed
        if (path == null) return;
        if (!path.has_suffix (Crimson.ThemePack.EXTENSION)) path += Crimson.ThemePack.EXTENSION;
        var name = Path.get_basename (path);
        name = name[0:name.length - Crimson.ThemePack.EXTENSION.length].replace ("_", " ").replace ("-", " ").strip ();
        if (name == "") name = "My look";
        try {
            var pack = Crimson.ThemePack.from_settings (name, values);
            FileUtils.set_contents (path, pack.to_text ());
            status.label = "Saved %s. Send the file to share the look.".printf (Path.get_basename (path));
        } catch (Error e) {
            status.label = "Couldn’t save the theme pack: %s".printf (e.message);
        }
    }
}
