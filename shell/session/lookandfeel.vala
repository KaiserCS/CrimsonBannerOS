// SPDX-License-Identifier: GPL-3.0-or-later
// The look of other programs and the pointer (the C# shell's Services/LookAndFeel.cs): GTK programs read
// ~/.config/gtk-3.0 and gtk-4.0/settings.ini and GNOME's settings (org.gnome.desktop.interface); Qt programs follow GTK
// (Qt's gtk3 platform theme) or qt6ct, in Crimson Banner's colours. Only when "Style other programs" is on: by default
// in a Crimson Banner session, not inside another desktop, whose settings those are. The pointer reaches redstar-comp
// at once (`cursor`). Light or dark and the accent come from the caller (Crimson.Theme isn't in the session library).
namespace Session.LookAndFeel {

    public const string OUR_THEME = "CrimsonBanner";
    public const string CRIMSON = "#C8102E";

    // A KDE app can activate kded6 over D-Bus. Its gtkconfig module then
    // copies Plasma's icon theme to GTK 3, GTK 4 and GSettings. kded6 reads
    // kded5rc. Supply a session default, leaving the user's KDE files alone.
    public class KdeDefaults : Object {
        private string? dir;
        public string search_path { get; private set; }

        public KdeDefaults (string runtime, string? existing) throws FileError {
            dir = DirUtils.mkdtemp (Path.build_filename (runtime, "crimson-xdg-XXXXXX"));
            if (dir == null) throw new FileError.FAILED ("Cannot create session defaults");
            FileUtils.set_contents (Path.build_filename (dir, "kded5rc"), "[Module-gtkconfig]\nautoload=false\n");
            search_path = dir + ":" + (existing == null || existing == "" ? "/etc/xdg" : existing);
        }

        ~KdeDefaults () {
            if (dir != null) {
                FileUtils.unlink (Path.build_filename (dir, "kded5rc"));
                DirUtils.remove (dir);
            }
        }
    }

    /// The pointer size: the chosen one, at least 48 with Accessibility → Large mouse pointer.
    public int cursor_size (Settings s) {
        int size = s.get_int ("CursorSize", 24);
        if (size < 12 || size > 256) size = 24;
        return s.get_bool ("LargeCursor", false) ? int.max (48, size) : size;
    }

    /// redstar-comp's line for the pointer.
    public string cursor_line (Settings s) {
        return "cursor\t%s\t%d".printf (s.cursor_theme, cursor_size (s));
    }

    private int pad_option (Settings s, string key) {
        var value = s.get_optional (key);
        return value == "on" ? 1 : value == "off" ? 2 : 0;
    }

    public string touchpad_line (Settings s) {
        return "touchpad\t%d%d%d".printf (pad_option (s, "TouchpadTap"),
            pad_option (s, "TouchpadNaturalScroll"), pad_option (s, "TouchpadDisableWhileTyping"));
    }

    public string mouse_line (Settings s) {
        int speed = s.get_int ("MouseSpeed", 100);
        if (speed < 50 || speed > 200) speed = 100;
        return "mouse\t%d\t%d".printf (speed, s.get_bool ("NaturalScrolling", false) ? 1 : 0);
    }

    /// Whether we write GTK's and Qt's settings: the person's choice, else only in a Crimson Banner session.
    public bool styles_other_programs (Settings s) {
        return s.get_bool ("StyleOtherApps", Environment.get_variable ("REDSTAR_SESSION") == "1");
    }

    private string[] system_data_dirs () {
        string[] d = {};
        foreach (var x in Environment.get_system_data_dirs ()) d += x;
        return d;
    }

    /// The system's copy of a GTK theme (share/themes/NAME, not a person's own), or null.
    public string? system_gtk_theme_dir (string name, string[]? dirs = null) {
        foreach (var d in dirs ?? system_data_dirs ()) {
            var t = Path.build_filename (d, "themes", name);
            if (FileUtils.test (Path.build_filename (t, "gtk-4.0"), FileTest.IS_DIR)
                || FileUtils.test (Path.build_filename (t, "gtk-3.0"), FileTest.IS_DIR)) return t;
        }
        return null;
    }

    private bool system_icon_theme (string name) {
        foreach (var d in system_data_dirs ())
            if (FileUtils.test (Path.build_filename (d, "icons", name, "index.theme"), FileTest.EXISTS)) return true;
        return false;
    }

    /// The GTK theme in use: the one chosen, else Crimson Banner's own when it's installed, else none (GTK's own).
    public string? gtk_theme (Settings s) {
        var t = s.get_optional ("GtkTheme");
        if (t != null) return t;
        return system_gtk_theme_dir (OUR_THEME) != null ? OUR_THEME : null;
    }

    /// The icon theme in use: the one chosen, else Crimson Banner's own when it's installed, else the programs' own.
    public string? icon_theme (Settings s) {
        var t = s.get_optional ("IconTheme");
        if (t != null) return t;
        return system_icon_theme (OUR_THEME) ? OUR_THEME : null;
    }

    /// "Family 10.5": GTK's font names are in points, ours in pixels at 96 dpi.
    public string gtk_font (Settings s) {
        var px = s.get_double ("UiFontSize", 14);
        if (px < 9 || px > 28) px = 14;
        var pt = Math.rint (px * 0.75 * 2) / 2;      // half to even, as C#'s Math.Round
        var size = pt == Math.floor (pt) ? "%d".printf ((int) pt) : "%d.5".printf ((int) Math.floor (pt));
        return "%s %s".printf (s.get_optional ("UiFont") ?? "Sans", size);
    }

    /// GTK's settings.ini keys, "key=value".
    public string[] gtk_keys (Settings s, bool dark, string? gtk = null, string? icons = null) {
        string[] k = { "gtk-application-prefer-dark-theme=" + (dark ? "1" : "0"),
                       // GTK 4.20 and later choose a theme's dark sheet from this (written for GTK 4 only)
                       "gtk-interface-color-scheme=" + (dark ? "dark" : "light") };
        if (gtk != null) k += "gtk-theme-name=" + gtk;
        if (icons != null) k += "gtk-icon-theme-name=" + icons;
        var cursor = s.cursor_theme;
        k += "gtk-cursor-theme-name=" + cursor;
        k += "gtk-cursor-theme-size=" + cursor_size (s).to_string ();
        if (s.get_optional ("UiFont") != null) k += "gtk-font-name=" + gtk_font (s);
        return k;
    }

    /// Sets keys ("key=value") in one [section] of an ini text, keeping every other line as it was.
    public string merge_ini (string? text, string section, string[] values) {
        var lines = new GenericArray<string> ();
        if (text != null && text != "") {
            var parts = text.split ("\n");
            int n = parts.length;
            if (n > 0 && parts[n - 1] == "") n--;
            for (int i = 0; i < n; i++) lines.add (parts[i]);
        }
        int start = -1;
        for (int i = 0; i < lines.length; i++)
            if (lines[i].strip ().ascii_down () == "[" + section.ascii_down () + "]") { start = i; break; }
        if (start < 0) {
            if (lines.length > 0 && lines[lines.length - 1].strip () != "") lines.add ("");
            lines.add ("[" + section + "]");
            start = (int) lines.length - 1;
        }
        int end = start + 1;
        while (end < lines.length && !lines[end].chug ().has_prefix ("[")) end++;
        var done = new GenericSet<string> (str_hash, str_equal);
        for (int i = start + 1; i < end; i++) {
            var l = lines[i];
            var eq = l.index_of ("=");
            var t = l.chug ();
            if (eq <= 0 || t.has_prefix ("#") || t.has_prefix (";")) continue;
            var key = l[0:eq].strip ();
            foreach (var v in values) {
                var veq = v.index_of ("=");
                if (v[0:veq] == key) { lines[i] = v; done.add (key); }
            }
        }
        // new keys go after the section's last setting, before any blank lines that part it from the next
        int at = end;
        while (at > start + 1 && lines[at - 1].strip () == "") at--;
        foreach (var v in values) {
            var key = v[0:v.index_of ("=")];
            if (done.contains (key)) continue;
            done.add (key);
            lines.insert (at++, v);
        }
        var sb = new StringBuilder ();
        foreach (var l in lines.data) sb.append (l).append_c ('\n');
        return sb.str;
    }

    /// merge_ini on a file.
    public void write_ini (string path, string section, string[] values) throws Error {
        string? text = null;
        if (FileUtils.test (path, FileTest.EXISTS)) FileUtils.get_contents (path, out text);
        var merged = merge_ini (text, section, values);
        if (merged == text) return;
        DirUtils.create_with_parents (Path.get_dirname (path), 0755);
        FileUtils.set_contents (path, merged);
    }

    private bool rgb (string hex, out double r, out double g, out double b) {
        r = g = b = 0;
        var h = hex.has_prefix ("#") ? hex.substring (1) : hex;
        if (h.length != 6) return false;
        int64 v;
        if (!int64.try_parse (h, out v, null, 16) || v < 0) return false;
        r = ((v >> 16) & 0xff) / 255.0;
        g = ((v >> 8) & 0xff) / 255.0;
        b = (v & 0xff) / 255.0;
        return true;
    }

    private void hsv (double r, double g, double b, out double h, out double s) {
        double max = double.max (r, double.max (g, b)), min = double.min (r, double.min (g, b)), d = max - min;
        if (d == 0) h = 0;
        else if (max == r) h = 60 * Math.fmod (Math.fmod ((g - b) / d, 6) + 6, 6);
        else if (max == g) h = 60 * ((b - r) / d + 2);
        else h = 60 * ((r - g) / d + 4);
        s = max == 0 ? 0 : d / max;
    }

    /// The GNOME accent (org.gnome.desktop.interface accent-color) nearest a colour: crimson is red, greys slate.
    public string gnome_accent (string hex) {
        double r, g, b, h, sat;
        if (!rgb (hex, out r, out g, out b)) return "red";
        hsv (r, g, b, out h, out sat);
        if (sat < 0.25) return "slate";
        string[] names = { "blue", "teal", "green", "yellow", "orange", "red", "pink", "purple" };
        string[] colours = { "#3584E4", "#2190A4", "#3A944A", "#C88800", "#ED5B00", "#E62D42", "#D56199", "#9141AC" };
        string best = "red";
        double best_d = double.MAX;
        for (int i = 0; i < names.length; i++) {
            double cr, cg, cb, ch, cs;
            rgb (colours[i], out cr, out cg, out cb);
            hsv (cr, cg, cb, out ch, out cs);
            double dh = (h - ch).abs ();
            dh = double.min (dh, 360 - dh);
            if (dh < best_d) { best_d = dh; best = names[i]; }
        }
        return best;
    }

    /// A qt6ct colour scheme in Crimson Banner's colours, the accent highlighting (QPalette's roles in order).
    public string qt_palette (string accent, bool dark) {
        double r, g, b;
        if (!rgb (accent, out r, out g, out b)) rgb (CRIMSON, out r, out g, out b);
        var a = "#ff%02x%02x%02x".printf ((int) Math.round (r * 255), (int) Math.round (g * 255), (int) Math.round (b * 255));
        // C#'s byte casts truncate: the same here, so both write the same file
        var link = dark ? "#ff%02x%02x%02x".printf ((int) (r * 255 * 0.55 + 255 * 0.45), (int) (g * 255 * 0.55 + 255 * 0.45),
                                                    (int) (b * 255 * 0.55 + 255 * 0.45)) : a;
        string[] active = dark
            ? new string[] { "#ffffffff", "#ff2a2a30", "#ff3a3a42", "#ff323238", "#ff121215", "#ff26262c", "#ffffffff", "#ffffffff", "#ffffffff",
                             "#ff141418", "#ff1c1c1f", "#ff000000", a, "#ffffffff", link, link, "#ff1f1f24", "#ff000000", "#ff26262c", "#ffffffff", "#ff969aa0", a }
            : new string[] { "#ff1a1a1e", "#ffffffff", "#ffffffff", "#fff2f2f5", "#ffc8c8cf", "#ffdcdce2", "#ff1a1a1e", "#ffffffff", "#ff1a1a1e",
                             "#ffffffff", "#fff6f6f8", "#ff9a9aa2", a, "#ffffffff", link, link, "#fff3f3f6", "#ff000000", "#ffffffff", "#ff1a1a1e", "#ff686b71", a };
        string[] disabled = active;
        foreach (int i in new int[] { 0, 6, 8 }) disabled[i] = dark ? "#ff6e6e76" : "#ffa0a0a8";
        disabled[12] = dark ? "#ff3a3a42" : "#ffdcdce2";
        return "[ColorScheme]\nactive_colors=" + string.joinv (", ", active) + "\ndisabled_colors=" + string.joinv (", ", disabled)
             + "\ninactive_colors=" + string.joinv (", ", active) + "\n";
    }

    /// For a person's own copy of our GTK theme in their accent: whether one is wanted (not for crimson: the
    /// system's copy is crimson), whether the folder there is ours (crimson-gtk-theme marks its index.theme), and
    /// whether it is already in this accent.
    public void user_theme_plan (string accent, string? index_text, out bool want, out bool ours, out bool current) {
        ours = index_text != null && index_text.contains ("GtkTheme=CrimsonBanner") && index_text.contains ("# accent: ");
        current = ours && index_text.down ().contains ("# accent: " + accent.down ());
        want = accent.down () != CRIMSON.down ();
    }

    private void run (string[] argv) {
        try {
            Process.spawn_async (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL,
                                 null, null);
        } catch (Error e) { warning ("%s: %s", argv[0], e.message); }
    }

    private string config_home () { return Environment.get_user_config_dir (); }

    /// The person's copy of our theme, in their accent, made or removed to match.
    private void update_user_theme (Settings s, string accent) {
        var system = system_gtk_theme_dir (OUR_THEME);
        if (gtk_theme (s) != OUR_THEME || system == null) return;
        var dir = Path.build_filename (Environment.get_user_data_dir (), "themes", OUR_THEME);
        var index = Path.build_filename (dir, "index.theme");
        string? text = null;
        try { if (FileUtils.test (index, FileTest.EXISTS)) FileUtils.get_contents (index, out text); } catch (Error e) { }
        bool want, ours, current;
        user_theme_plan (accent, text, out want, out ours, out current);
        // made before the system's copy was last changed: made again, so a fix to the theme reaches it too
        if (current) {
            try {
                var mine = File.new_for_path (index).query_info (FileAttribute.TIME_MODIFIED, 0).get_modification_date_time ();
                var theirs = File.new_for_path (Path.build_filename (system, "index.theme"))
                                 .query_info (FileAttribute.TIME_MODIFIED, 0).get_modification_date_time ();
                if (theirs.compare (mine) > 0) current = false;
            } catch (Error e) { }
        }
        if (!want) {
            if (ours) run ({ "rm", "-rf", "--", dir });
            return;
        }
        if (current || (text != null && !ours)) return;   // up to date, or a folder of the person's own: left alone
        if (Environment.find_program_in_path ("crimson-gtk-theme") != null) run ({ "crimson-gtk-theme", dir, accent });
    }

    /// GTK's settings.ini (3 and 4), GNOME's interface settings and qt6ct's file, when we style other programs.
    public void apply_other_programs (Settings s, bool dark, string accent) {
        if (!styles_other_programs (s)) return;
        update_user_theme (s, accent);
        var gtk = gtk_theme (s);
        var icons = icon_theme (s);
        var keys = gtk_keys (s, dark, gtk, icons);
        foreach (var v in new string[] { "gtk-3.0", "gtk-4.0" }) {
            bool gtk4 = v == "gtk-4.0";
            string[] these = {};
            foreach (var k in keys) {
                // GTK 4 has no HighContrast theme of its own name; GTK 3 doesn't know the colour scheme key
                if (gtk4 && k == "gtk-theme-name=HighContrast") continue;
                if (!gtk4 && k.has_prefix ("gtk-interface-color-scheme=")) continue;
                these += k;
            }
            try { write_ini (Path.build_filename (config_home (), v, "settings.ini"), "Settings", these); }
            catch (Error e) { warning ("appearance: %s: %s", v, e.message); }
        }
        if (Environment.find_program_in_path ("gsettings") != null) {
            const string IFACE = "org.gnome.desktop.interface";
            run ({ "gsettings", "set", IFACE, "color-scheme", dark ? "prefer-dark" : "default" });
            // GNOME 47's accent (libadwaita programs, and the settings portal): the nearest of its named colours
            run ({ "gsettings", "set", IFACE, "accent-color", gnome_accent (accent) });
            if (gtk != null) run ({ "gsettings", "set", IFACE, "gtk-theme", gtk });
            if (icons != null) run ({ "gsettings", "set", IFACE, "icon-theme", icons });
            var cursor = s.cursor_theme;
            run ({ "gsettings", "set", IFACE, "cursor-theme", cursor });
            run ({ "gsettings", "set", IFACE, "cursor-size", cursor_size (s).to_string () });
            if (s.get_optional ("UiFont") != null) run ({ "gsettings", "set", IFACE, "font-name", gtk_font (s) });
        }
        if (s.get_string ("QtStyle", "gtk") == "qt6ct" && Environment.find_program_in_path ("qt6ct") != null) {
            string[] qt = {};
            if (icons != null) qt += "icon_theme=" + icons;
            qt += "style=Fusion";
            // Fusion's own palette highlights in blue: ours instead, in the accent, light or dark
            try {
                var scheme = Path.build_filename (config_home (), "qt6ct", "colors", "CrimsonBanner.conf");
                DirUtils.create_with_parents (Path.get_dirname (scheme), 0755);
                FileUtils.set_contents (scheme, qt_palette (accent, dark));
                qt += "custom_palette=true";
                qt += "color_scheme_path=" + scheme;
            } catch (Error e) { warning ("appearance: qt6ct colours: %s", e.message); }
            try { write_ini (Path.build_filename (config_home (), "qt6ct", "qt6ct.conf"), "Appearance", qt); }
            catch (Error e) { warning ("appearance: qt6ct: %s", e.message); }
        }
    }

    /// The name of the small GTK theme the on-screen keyboard is started with, which only it has.
    private const string KEYBOARD_THEME = "CrimsonKeyboard";

    /// How the on-screen keyboard (Squeekboard) is started, in our look (crimson-gtk/data/squeekboard). It takes its style
    /// sheet from its own resources, by the GTK theme's name, before any theme's or person's: GLib lays our folder over
    /// those (G_RESOURCE_OVERLAYS). The theme is one of its own, in `theme_dir` (keyboard_theme's text, as gtk.css), laid
    /// among GTK's built-in ones the same way. Another GTK theme, or other programs left as they are, keeps Squeekboard's
    /// own look. High contrast has it black and white in any.
    public string[] keyboard_command (Settings s, string theme_dir, string[]? dirs = null) {
        if (s.high_contrast || (styles_other_programs (s) && gtk_theme (s) == OUR_THEME))
            foreach (var d in dirs ?? system_data_dirs ()) {
                var look = Path.build_filename (d, "crimson-banner", "squeekboard", s.high_contrast ? "high-contrast" : "glass");
                if (!FileUtils.test (look, FileTest.IS_DIR)) continue;
                return { "env", "GTK_THEME=" + KEYBOARD_THEME,
                         "G_RESOURCE_OVERLAYS=/sm/puri/squeekboard=%s:/org/gtk/libgtk/theme/%s=%s".printf (look, KEYBOARD_THEME, theme_dir),
                         "squeekboard" };
            }
        return { "squeekboard" };
    }

    /// The keyboard's GTK theme: ours where it's installed (for its menu of layouts), with the accent and the glass as
    /// they are now, and no ground in the window under the keys, or the pane would be laid on something solid.
    public string keyboard_theme (bool dark, string accent, string glass, string[]? dirs = null) {
        var file = dark ? "gtk-dark.css" : "gtk.css";
        var ours = system_gtk_theme_dir (OUR_THEME, dirs);
        var sheet = ours != null ? Path.build_filename (ours, "gtk-3.0", file) : "";
        var start = FileUtils.test (sheet, FileTest.EXISTS) ? File.new_for_path (sheet).get_uri ()
                                                            : "resource:///org/gtk/libgtk/theme/Adwaita/" + file;
        return "@import url(\"%s\");\n@define-color accent %s;\n@define-color glass_pane %s;\n".printf (start, accent, glass)
             + "window, window.background { background-color: transparent; background-image: none; }\n";
    }

    /// What everything the shell starts from now on inherits: the pointer, the keyboard, Qt's look.
    public void apply_environment (Settings s) {
        var env = SessionEnv.build (s);
        foreach (var k in new string[] { "XCURSOR_SIZE", "XCURSOR_THEME", "XKB_DEFAULT_LAYOUT", "XKB_DEFAULT_VARIANT",
                                         "XKB_DEFAULT_OPTIONS", "QT_QPA_PLATFORMTHEME" }) {
            if (!env.contains (k)) continue;
            var v = env.lookup (k);
            if (v == null) Environment.unset_variable (k);
            else Environment.set_variable (k, v, true);
        }
    }
}
