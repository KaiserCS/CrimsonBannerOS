// SPDX-License-Identifier: GPL-3.0-or-later
// Welcome: the first-run tour. The look (theme, accent), comfort (size, contrast, motion, sounds), what Windows calls
// things and what they're called here, bringing files from a Windows drive and bookmarks and history from another
// browser, and the shortcuts worth knowing. Every choice is the shell's, made through it on
// the session bus (SetSetting, checked there) and applied at once; all of it can be changed later in Settings.
//   crimson-welcome [--shortcuts] [--sample [look|comfort|windows|browser|shortcuts]] [--screenshot FILE] [--light]
using Utility;

int main (string[] args) {
    string start = "";
    string[] rest = {};
    for (int i = 0; i < args.length; i++) {
        if (args[i] == "--shortcuts") { start = "shortcuts"; continue; }
        if (args[i] == "--sample" && i + 1 < args.length && !args[i + 1].has_prefix ("-")) { start = args[i + 1]; rest += args[i]; i++; continue; }
        rest += args[i];
    }
    return Utility.run ("org.redstaros.Welcome", rest, (app, sample) => new WelcomeWindow (app, sample, start));
}

class WelcomeWindow : Gtk.ApplicationWindow {
    private bool sample;
    private Gtk.Stack pages = new Gtk.Stack ();
    private Gtk.Box dots = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Button back;
    private Gtk.Button next;
    private string[] steps = { "hello", "look", "comfort", "windows", "browser", "shortcuts" };
    private string[] step_names = { "Welcome", "Look", "Comfort", "Coming from Windows", "Files and bookmarks", "Shortcuts" };
    private int step;
    private HashTable<string, string> settings = new HashTable<string, string> (str_hash, str_equal);
    private bool done;
    private Gtk.Viewport bring_page = new Gtk.Viewport (null, null);     // made again when a Windows drive is opened
    private DiskPart? opened;                    // the Windows drive we opened, closed again at the end
    private WindowsDrive.Copy? copying;

    public WelcomeWindow (Gtk.Application app, bool sample, string start) {
        Object (application: app, title: "Welcome to Crimson Banner OS");
        this.sample = sample;
        set_default_size (780, 560);
        add_css_class ("deck-look");
        welcome_css ();
        load_settings ();

        pages.transition_type = Gtk.StackTransitionType.CROSSFADE;
        pages.vexpand = true;
        pages.add_named (scrolled (hello ()), "hello");
        pages.add_named (scrolled (look ()), "look");
        pages.add_named (scrolled (comfort ()), "comfort");
        pages.add_named (scrolled (windows ()), "windows");
        bring_page.child = browser ();
        pages.add_named (scrolled (bring_page), "browser");
        pages.add_named (scrolled (shortcuts ()), "shortcuts");

        var footer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        footer.margin_start = 24; footer.margin_end = 24; footer.margin_top = 12; footer.margin_bottom = 18;
        var skip = Crimson.pill ("Skip");
        skip.add_css_class ("flat");
        skip.tooltip_text = "Skip the welcome";
        skip.clicked.connect (() => finish ());
        footer.append (skip);
        dots.hexpand = true;
        dots.halign = Gtk.Align.CENTER;
        dots.valign = Gtk.Align.CENTER;
        footer.append (dots);
        back = Crimson.pill ("Back");
        back.clicked.connect (() => go (step - 1));
        footer.append (back);
        next = Crimson.pill ("Next", true);
        next.clicked.connect (() => { if (step == steps.length - 1) finish (); else go (step + 1); });
        footer.append (next);

        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (pages);
        root.append (footer);
        child = Crimson.glass_page (this, root, null, footer);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.Escape) { finish (); return true; }
            if (k == Gdk.Key.Left && (m & Gdk.ModifierType.ALT_MASK) != 0 && step > 0) { go (step - 1); return true; }
            return false;
        });
        root.add_controller (keys);
        close_request.connect (() => {
            if (copying != null) { ask_to_stop.begin (); return true; }
            mark_done ();
            if (opened == null) return false;
            shut_drive.begin ();
            return true;
        });
        int first = 0;
        for (int i = 0; i < steps.length; i++) if (steps[i] == start) first = i;
        go (first);
    }

    private static bool css_added;

    private static void welcome_css () {
        if (css_added) return;
        css_added = true;
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            .welcome-title { font-size: 26px; font-weight: 700; }
            .welcome-big { font-size: 30px; font-weight: 700; }
            .welcome-text { font-size: 14px; }
            /* on the deck (DESIGN.md, "Deck keys"): the steps as lamps, lit in the accent; the themes as raised keys pressed in
               when chosen; the accent colours as glossy enamel; the shortcuts' keys as raised keycaps */
            .step-dot { min-width: 9px; min-height: 9px; border-radius: 999px; background-color: alpha(@fg, 0.18);
                box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.55), 0 1px alpha(@fg, 0.08); }
            .step-dot.on { min-width: 22px; background-color: @accent;
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.45), rgba(255, 255, 255, 0.0) 60%);
                box-shadow: 0 0 0 1px shade(@accent, 0.5), 0 0 8px alpha(@accent, 0.70); }
            button.theme-card { padding: 8px; border-radius: 14px; border: none;
                background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
            button.theme-card:hover { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
            button.theme-card.on { background-color: mix(@backdrop_top, @fg, 0.04); background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.30); }
            .theme-preview { border-radius: 8px; padding: 10px; min-width: 130px; min-height: 66px; box-shadow: inset 0 1px 3px rgba(0, 0, 0, 0.45), 0 0 0 1px rgba(0, 0, 0, 0.35); }
            .theme-preview.light { background-color: #F3F3F3; } .theme-preview.dark { background-color: #202020; }
            .bar-strong { min-height: 10px; min-width: 80px; border-radius: 3px; }
            .bar-soft { min-height: 8px; min-width: 110px; border-radius: 3px; }
            .light .bar-strong, .light .bar-soft { background-color: #202020; } .dark .bar-strong, .dark .bar-soft { background-color: #F3F3F3; }
            .system .bar-strong, .system .bar-soft { background-color: #8A8A8A; }
            .bar-soft { opacity: 0.4; } .bar-strong { opacity: 0.75; }
            .bar-accent { min-height: 14px; min-width: 46px; border-radius: 4px; background-color: @accent; margin-top: 8px; }
            button.swatch { border-radius: 999px; padding: 4px; min-width: 36px; min-height: 36px; border: 2px solid transparent; background: none; box-shadow: none; }
            button.swatch.on { border-color: @fg; }
            .swatch-dot { border-radius: 999px; min-width: 28px; min-height: 28px;
                background-image: radial-gradient(ellipse at 50% 18%, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 55%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.25));
                box-shadow: inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.35); }
            .key-cap { font-family: monospace; font-size: 12.5px; padding: 3px 9px 5px; border-radius: 6px; border: none;
                background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
            .high-contrast button.theme-card, .high-contrast .key-cap, .high-contrast .swatch-dot, .high-contrast .step-dot { background-image: none; box-shadow: none; }
            .high-contrast button.theme-card, .high-contrast .key-cap { border: 1px solid white; }
            .high-contrast button.theme-card.on { border: 2px solid #FFD700; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    private Gtk.Widget scrolled (Gtk.Widget page) {
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        page.margin_start = 36; page.margin_end = 36; page.margin_top = 28; page.margin_bottom = 8;
        s.child = page;
        return s;
    }

    private void go (int i) {
        step = i.clamp (0, steps.length - 1);
        pages.visible_child_name = steps[step];
        back.visible = step > 0;
        next.label = step == steps.length - 1 ? "Start using Crimson Banner OS" : "Next";
        var c = dots.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); dots.remove (c); c = n; }
        for (int d = 0; d < steps.length; d++) {
            var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            dot.add_css_class ("step-dot");
            if (d == step) dot.add_css_class ("on");
            dot.valign = Gtk.Align.CENTER;
            dot.tooltip_text = step_names[d];
            dots.append (dot);
        }
        next.grab_focus ();
    }

    private void finish () {
        mark_done ();
        close ();
    }

    private void mark_done () {
        if (done) return;
        done = true;
        if (!sample) set_setting ("WelcomeDone", "true");
    }

    // ── the shell's settings, over the session bus ──

    private void load_settings () {
        settings.insert ("Theme", "Dark");
        settings.insert ("Accent", Crimson.Theme.DEFAULT_ACCENT);
        settings.insert ("UiScale", "1");
        if (sample) return;
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            var r = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "GetSettings",
                                   null, new VariantType ("(a{ss})"), DBusCallFlags.NO_AUTO_START, 3000);
            var iter = r.get_child_value (0).iterator ();
            string k, v;
            while (iter.next ("{ss}", out k, out v)) settings.insert (k, v);
        } catch (Error e) { }
    }

    private string[] ask_list (string method) {
        if (sample) return {};
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            var r = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", method,
                                   null, new VariantType ("(as)"), DBusCallFlags.NO_AUTO_START, 3000);
            return r.get_child_value (0).dup_strv ();
        } catch (Error e) { return {}; }
    }

    private bool set_setting (string key, string value) {
        settings.insert (key, value);
        if (sample) return true;
        return shell_call ("SetSetting", new Variant ("(ss)", key, value));
    }

    /// The look chosen, on this window too (System is dark, as the shell's own default).
    private void restyle () {
        var mode = settings.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK;
        Crimson.Theme.apply_mode (mode, settings.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
    }

    // ── the pages ──

    private Gtk.Box page (string title, string text) {
        var p = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        var t = new Gtk.Label (title);
        t.add_css_class ("welcome-title");
        t.xalign = 0;
        t.wrap = true;
        p.append (t);
        var d = Crimson.muted (text);
        d.add_css_class ("welcome-text");
        d.xalign = 0;
        d.wrap = true;
        p.append (d);
        return p;
    }

    private Gtk.Label section (string text) {
        var k = Crimson.kicker (text);
        k.margin_top = 8;
        k.xalign = 0;
        return k;
    }

    private Gtk.Widget hello () {
        var p = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        p.halign = Gtk.Align.CENTER;
        p.margin_top = 20;
        var mark = new Gtk.DrawingArea ();
        mark.set_size_request (96, 96);
        mark.halign = Gtk.Align.CENTER;
        mark.set_draw_func ((a, cr, w, h) => {
            // the brand's red star
            double cx = w / 2.0, cy = h / 2.0 + 4, ro = h * 0.48, ri = ro * 0.40;
            cr.set_source_rgb (0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0);
            for (int i = 0; i < 10; i++) {
                double r = i % 2 == 0 ? ro : ri;
                double ang = -Math.PI / 2 + i * Math.PI / 5;
                if (i == 0) cr.move_to (cx + r * Math.cos (ang), cy + r * Math.sin (ang));
                else cr.line_to (cx + r * Math.cos (ang), cy + r * Math.sin (ang));
            }
            cr.close_path ();
            cr.fill ();
        });
        p.append (mark);
        var t = new Gtk.Label ("Welcome to Crimson Banner OS");
        t.add_css_class ("welcome-big");
        p.append (t);
        var d = Crimson.muted ("A few quick choices and you're ready. Everything here can be changed later in Settings.");
        d.add_css_class ("welcome-text");
        d.wrap = true;
        d.justify = Gtk.Justification.CENTER;
        d.max_width_chars = 56;
        p.append (d);
        var facts = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 22);
        facts.halign = Gtk.Align.CENTER;
        facts.margin_top = 10;
        string[,] f = { { "web-browser-symbolic", "Crimson Online" }, { "x-office-document-symbolic", "Writer, Sheets, Slides" },
                        { "utilities-terminal-symbolic", "Terminal" }, { "folder-symbolic", "Files" } };
        for (int i = 0; i < f.length[0]; i++) {
            var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var img = new Gtk.Image.from_icon_name (f[i, 0]);
            img.pixel_size = 18;
            b.append (img);
            b.append (new Gtk.Label (f[i, 1]));
            facts.append (b);
        }
        p.append (facts);
        // a new computer, or a reinstall: everything back from Backup's drive (BACKUP-PLAN.md)
        if (Environment.find_program_in_path ("crimson-backup") != null || sample) {
            var again = Crimson.panel (Gtk.Orientation.HORIZONTAL, 12);
            again.margin_top = 18;
            var icon = new Gtk.Image.from_icon_name ("document-open-recent-symbolic");
            icon.pixel_size = 22;
            again.append (icon);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            var t2 = new Gtk.Label ("Coming from another computer, or reinstalling?");
            t2.add_css_class ("heading");
            t2.xalign = 0;
            words.append (t2);
            var d2 = Crimson.muted ("Bring back your files and apps from a backup drive.");
            d2.add_css_class ("caption");
            words.append (d2);
            again.append (words);
            var go = Crimson.pill ("Restore from a backup…");
            go.valign = Gtk.Align.CENTER;
            go.clicked.connect (() => {
                if (sample) return;
                try { new Subprocess.newv ({ "crimson-backup", "--restore-all" }, SubprocessFlags.NONE); }
                catch (Error e) { warning ("crimson-backup: %s", e.message); }
            });
            again.append (go);
            p.append (again);
        }
        return p;
    }

    private Gtk.Widget look () {
        var p = page ("Choose your look", "Light or dark. The accent colour is used for buttons, selections and highlights.");
        p.append (section ("Theme"));
        var themes = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        Gtk.Button[] cards = {};
        string[] names = { "Light", "Dark" };
        foreach (var name in names) {
            var b = new Gtk.Button ();
            b.add_css_class ("theme-card");
            var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var prev = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            prev.add_css_class ("theme-preview");
            prev.add_css_class (name.down ());
            foreach (var cls in new string[] { "bar-strong", "bar-soft", "bar-accent" }) {
                var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
                bar.add_css_class (cls);
                bar.halign = Gtk.Align.START;
                prev.append (bar);
            }
            inner.append (prev);
            inner.append (new Gtk.Label (name));
            b.child = inner;
            b.tooltip_text = name + " theme";
            if ((settings.lookup ("Theme") == "Light" ? "Light" : "Dark") == name) b.add_css_class ("on");
            cards += b;
            themes.append (b);
        }
        for (int i = 0; i < cards.length; i++) {
            var name = names[i];
            var me = cards[i];
            me.clicked.connect (() => {
                foreach (var o in cards) o.remove_css_class ("on");
                me.add_css_class ("on");
                set_setting ("Theme", name);
                restyle ();
            });
        }
        p.append (themes);

        p.append (section ("Accent colour"));
        var swatches = new Gtk.FlowBox ();
        swatches.selection_mode = Gtk.SelectionMode.NONE;
        swatches.max_children_per_line = 10;
        swatches.column_spacing = 6;
        var accents = ask_list ("Accents");
        if (accents.length == 0) accents = { "Blue\t#0078D4", "Crimson\t#C8102E", "Green\t#107C10", "Orange\t#D83B01", "Purple\t#744DA9", "Teal\t#00828A", "Gray\t#5D5A58" };
        Gtk.Button[] sw = {};
        var css = new StringBuilder ();
        for (int i = 0; i < accents.length; i++) {
            var parts = accents[i].split ("\t");
            if (parts.length < 2 || !Crimson.Theme.is_colour (parts[1])) continue;
            css.append (".accent-%d { background-color: %s; }\n".printf (i, parts[1]));
            var b = new Gtk.Button ();
            b.add_css_class ("swatch");
            b.halign = Gtk.Align.CENTER;
            b.valign = Gtk.Align.CENTER;
            var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            dot.add_css_class ("swatch-dot");
            dot.set_size_request (28, 28);              // round, however wide the row makes the button
            dot.halign = Gtk.Align.CENTER;
            dot.valign = Gtk.Align.CENTER;
            dot.add_css_class ("accent-%d".printf (i));
            b.child = dot;
            b.tooltip_text = parts[0];
            if ((settings.lookup ("Accent") ?? "").down () == parts[1].down ()) b.add_css_class ("on");
            var hex = parts[1];
            sw += b;
            b.clicked.connect (() => {
                foreach (var o in sw) o.remove_css_class ("on");
                b.add_css_class ("on");
                set_setting ("Accent", hex);
                restyle ();
            });
            swatches.append (b);
        }
        var provider = new Gtk.CssProvider ();
        provider.load_from_string (css.str);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3);
        p.append (swatches);
        var wall = Crimson.pill ("Find a wallpaper…");
        wall.halign = Gtk.Align.START;
        wall.clicked.connect (() => {
            if (sample) return;
            try { Pid pid; Process.spawn_async (null, { "crimson-wallpaper", "--online" }, null, SpawnFlags.SEARCH_PATH, null, out pid); }
            catch (Error e) { shell_open_app ("settings"); }
        });
        p.append (wall);
        return p;
    }

    private Gtk.Widget comfort () {
        var p = page ("Make it comfortable", "Size, contrast and motion. These are also in Settings → Accessibility.");
        p.append (section ("Size of text and controls"));
        string[] labels = { "100% (normal)", "125%", "150%", "175%", "200%" };
        string[] values = { "1", "1.25", "1.5", "1.75", "2" };
        var size = new Gtk.DropDown.from_strings (labels);
        size.halign = Gtk.Align.START;
        size.width_request = 220;
        double now = double.parse (settings.lookup ("UiScale") ?? "1");
        for (int i = 0; i < values.length; i++) if (Math.fabs (double.parse (values[i]) - now) < 0.01) size.selected = i;
        var note = Crimson.muted ("");
        note.xalign = 0;
        size.notify["selected"].connect (() => {
            set_setting ("UiScale", values[size.selected]);
            note.label = "The new size is used the next time you sign in.";
        });
        p.append (size);
        p.append (note);
        p.append (section ("Seeing and hearing"));
        p.append (check ("High contrast (stronger text, borders and focus outlines)", "HighContrast"));
        p.append (check ("Reduce motion (no sliding or fading animations)", "ReduceMotion"));
        p.append (check ("Play system sounds (start-up, notifications)", "Sounds"));
        return p;
    }

    private Gtk.CheckButton check (string text, string key) {
        var c = new Gtk.CheckButton.with_label (text);
        c.active = settings.lookup (key) == "true";
        c.toggled.connect (() => set_setting (key, c.active ? "true" : "false"));
        return c;
    }

    private Gtk.Widget windows () {
        var p = page ("Coming from Windows?", "Most things work the way you know. A few have other names here. If you haven't used Windows, go on to the next page.");
        string[,] names = {
            { "File Explorer", "Files" }, { "Control Panel, Settings", "System Settings" },
            { "Microsoft Store, Add or remove programs", "Software" }, { "Word, Excel, PowerPoint", "Writer, Sheets, Slides" },
            { "Snipping Tool", "Screenshot" }, { "Recycle Bin", "Trash" }, { "Properties", "Details, in Files" },
            { "Command Prompt, PowerShell", "Terminal" }, { "Disk Management", "Disks" }, { "Windows key", "Super" }
        };
        var g = new Gtk.Grid ();
        g.column_spacing = 28;
        g.row_spacing = 9;
        g.attach (section ("On Windows"), 0, 0);
        g.attach (section ("Here"), 1, 0);
        for (int i = 0; i < names.length[0]; i++) {
            var there = Crimson.muted (names[i, 0]);
            there.xalign = 0;
            there.wrap = true;
            var here = new Gtk.Label (names[i, 1]);
            here.add_css_class ("heading");
            here.xalign = 0;
            here.wrap = true;
            g.attach (there, 0, i + 1);
            g.attach (here, 1, i + 1);
        }
        p.append (g);
        var more = Crimson.muted ("Word, Excel and PowerPoint files open in Writer, Sheets and Slides. Programs made for Windows (.exe) don't run by themselves: " +
                                  "look in Software for the same program or a free one like it.");
        more.xalign = 0;
        more.wrap = true;
        more.margin_top = 6;
        p.append (more);
        return p;
    }

    // ── files from a Windows drive ──

    private void show_bring_page () { bring_page.child = browser (); }

    private void windows_files (Gtk.Box p) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        p.append (section ("Files from Windows"));
        p.append (box);
        if (sample) {
            var home = "/run/media/ana/Windows/Users/Ana";
            person_files (box, "Ana", { new WindowsDrive.Folder ("Documents", home + "/Documents", UserDirectory.DOCUMENTS),
                                        new WindowsDrive.Folder ("Pictures", home + "/OneDrive/Pictures", UserDirectory.PICTURES, true) });
            return;
        }
        bool any = false;
        foreach (var root in WindowsDrive.roots ())
            foreach (var who in WindowsDrive.people (root)) {
                var folders = WindowsDrive.folders (who);
                if (folders.length == 0) continue;
                person_files (box, who.name, (owned) folders);
                any = true;
            }
        if (any) return;
        var looking = Crimson.muted ("Looking for a Windows drive…");
        looking.xalign = 0;
        looking.wrap = true;
        box.append (looking);
        offer_drives.begin (box, looking);
    }

    // the drives that may hold Windows and aren't open yet: opening one of the computer's own asks for the password
    private async void offer_drives (Gtk.Box box, Gtk.Label said) {
        bool locked = false;
        int found = 0;
        try {
            var disks = yield list_disks ();
            foreach (var d in disks) foreach (var part in d.parts) {
                if (part.fs_type == "BitLocker") locked = true;
                // recovery and reserved partitions are far smaller than any Windows
                if (part.fs_type != "ntfs" || part.mount_point != null || part.size < 10000000000) continue;
                var which = part;
                var name = part.label != "" ? part.label : d.name;
                var open = Crimson.pill ("Look on “%s” (%s)…".printf (name, drive_size (part.size)));
                open.halign = Gtk.Align.START;
                open.clicked.connect (() => {
                    open.sensitive = false;
                    open_drive.begin (which, said, (o, r) => open.sensitive = true);
                });
                box.append (open);
                found++;
            }
        } catch (Error e) { message ("drives: %s", e.message); }
        said.label = found > 0 ? "Opening a Windows drive only reads it: nothing on it is changed."
                   : locked ? "The Windows drive here is locked with BitLocker. Turn BitLocker off in Windows to bring your files."
                   : "No Windows drive was found. If your files are on another drive, connect it, then open this tour again from Settings.";
    }

    private async void open_drive (DiskPart part, Gtk.Label said) {
        try {
            if (opened != null) { var before = opened; opened = null; yield unmount (before); }
            part.mount_point = yield Utility.mount (part, true);
            opened = part;
        } catch (Error e) { said.label = "Couldn't open it: %s".printf (e.message); return; }
        foreach (var root in WindowsDrive.roots ())
            foreach (var who in WindowsDrive.people (root)) if (WindowsDrive.folders (who).length > 0) { show_bring_page (); return; }
        said.label = "There are no Windows accounts with files on it.";
    }

    private void person_files (Gtk.Box box, string name, owned WindowsDrive.Folder[] folders) {
        var who = new Gtk.Label ("%s’s folders".printf (name));
        who.add_css_class ("heading");
        who.xalign = 0;
        box.append (who);
        var flow = new Gtk.FlowBox ();
        flow.selection_mode = Gtk.SelectionMode.NONE;
        flow.max_children_per_line = 3;
        flow.column_spacing = 14;
        Gtk.CheckButton[] picks = {};
        foreach (var f in folders) {
            var c = new Gtk.CheckButton.with_label (f.label);
            c.active = f.place != UserDirectory.DOWNLOAD;
            c.tooltip_text = f.path;
            picks += c;
            flow.append (c);
        }
        box.append (flow);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var go = Crimson.pill ("Copy to this computer", true);
        go.valign = Gtk.Align.START;
        var stop = Crimson.pill ("Stop");
        stop.valign = Gtk.Align.START;
        stop.visible = false;
        var status = Crimson.muted ("Each goes in a “From Windows” folder in the same place here. The originals stay where they are.");
        status.xalign = 0;
        status.wrap = true;
        status.hexpand = true;
        row.append (go);
        row.append (stop);
        row.append (status);
        box.append (row);
        stop.clicked.connect (() => { if (copying != null) copying.cancel.cancel (); });
        go.clicked.connect (() => {
            WindowsDrive.Folder[] chosen = {};
            for (int i = 0; i < picks.length; i++) if (picks[i].active) chosen += folders[i];
            if (chosen.length == 0) { status.label = "Pick at least one folder."; return; }
            if (sample || copying != null) return;
            go.sensitive = false;
            stop.visible = true;
            copy_folders.begin ((owned) chosen, status, (o, r) => { go.sensitive = true; stop.visible = false; });
        });
    }

    private async void copy_folders (owned WindowsDrive.Folder[] chosen, Gtk.Label status) {
        var copy = new WindowsDrive.Copy ();
        copying = copy;                                   // from here, closing the window asks
        status.label = "Counting the files…";
        try {
            yield copy.count (chosen);
            var room = File.new_for_path (Environment.get_home_dir ()).query_filesystem_info ("filesystem::free").get_attribute_uint64 ("filesystem::free");
            if ((uint64) copy.total + 1000000000 > room) {
                copying = null;
                status.label = "There isn't room: the files take %s and %s is free. Pick fewer folders.".printf (drive_size (copy.total), drive_size (room));
                return;
            }
        } catch (Error e) {
            copying = null;
            if (e is IOError.CANCELLED) status.label = "Stopped. Nothing was copied.";
            else status.label = "Couldn't read the files: %s".printf (e.message);
            return;
        }
        copy.progress.connect (() => {
            status.label = "Copying %s… %s of %s".printf (copy.current, drive_size (int64.min (copy.done, copy.total)), drive_size (copy.total));
        });
        yield copy.run (chosen, (place) => { return Environment.get_user_special_dir (place) ?? Environment.get_home_dir (); });
        copying = null;
        var files = "%d file%s".printf (copy.files, copy.files == 1 ? "" : "s");
        if (copy.cancel.is_cancelled ()) status.label = "Stopped after %s. Look for “From Windows” in each folder.".printf (files);
        else if (copy.missed > 0) status.label = "Copied %s. %d couldn't be copied, the first being %s. Files that OneDrive keeps online have to be downloaded in Windows first.".printf (files, copy.missed, copy.first_missed);
        else status.label = "Copied %s. Look for “From Windows” in each folder.".printf (files);
    }

    private async void ask_to_stop () {
        if ((yield Crimson.ask (this, "Stop copying your files?", "What has been copied so far stays.", { "Keep copying", "Stop" }, 0, 1, true)) != 1) return;
        if (copying != null) copying.cancel.cancel ();
        while (copying != null) { Timeout.add (50, ask_to_stop.callback); yield; }
        close ();
    }

    private async void shut_drive () {
        var part = opened;
        opened = null;
        try { yield unmount (part); } catch (Error e) { message ("the Windows drive stays open: %s", e.message); }
        close ();
    }

    private Gtk.Widget browser () {
        var p = page ("Bring your files and bookmarks", "Copy your files from a Windows drive, and bookmarks and history from browsers there or on this computer. The originals stay as they are.");
        windows_files (p);
        var found = sample ? new string[] { "Firefox\tfirefox\t/home/ana/.mozilla/firefox/x1.default-release", "Microsoft Edge, Ana on Windows\tchromium\t/run/media/ana/Windows/Users/Ana/AppData/Local/Microsoft/Edge/User Data/Default" }
                           : ask_list ("BrowserSources");
        p.append (section ("Bookmarks and history"));
        if (found.length == 0) {
            var none = Crimson.muted ("No other browsers were found. You can import later from Crimson Online → Settings.");
            none.xalign = 0;
            none.wrap = true;
            p.append (none);
            return p;
        }
        Gtk.CheckButton[] picks = {};
        string[] dirs = {};
        foreach (var line in found) {
            var parts = line.split ("\t");
            if (parts.length < 3) continue;
            var c = new Gtk.CheckButton.with_label (parts[0]);
            c.active = picks.length == 0;
            c.tooltip_text = parts[2];
            picks += c;
            dirs += parts[2];
            p.append (c);
        }
        var what = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        var marks = new Gtk.CheckButton.with_label ("Bookmarks");
        marks.active = true;
        var history = new Gtk.CheckButton.with_label ("History");
        history.active = true;
        what.append (marks);
        what.append (history);
        p.append (what);
        var go = Crimson.pill ("Import", true);
        go.halign = Gtk.Align.START;
        var status = new Gtk.Label ("");
        status.xalign = 0;
        status.wrap = true;
        status.add_css_class ("heading");
        go.clicked.connect (() => {
            string[] chosen = {};
            for (int i = 0; i < picks.length; i++) if (picks[i].active) chosen += dirs[i];
            if (chosen.length == 0) { status.label = "Pick at least one browser."; return; }
            go.sensitive = false;
            status.label = "Importing…";
            import_all.begin ((owned) chosen, marks.active, history.active, (o, r) => {
                status.label = import_all.end (r);
                go.sensitive = true;
            });
        });
        p.append (go);
        p.append (status);
        return p;
    }

    private async string import_all (owned string[] dirs, bool marks, bool history) {
        if (sample) return "Imported 214 bookmarks and 1,862 history entries.";
        int b = 0, h = 0;
        string notes = "";
        try {
            var bus = yield Bus.get (BusType.SESSION);
            foreach (var d in dirs) {
                var r = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "ImportBrowser",
                                        new Variant ("(sbb)", d, marks, history), new VariantType ("(iis)"), DBusCallFlags.NO_AUTO_START, 120000, null);
                int bb, hh;
                string note;
                r.get ("(iis)", out bb, out hh, out note);
                b += bb;
                h += hh;
                if (note != "" && !notes.contains (note)) notes += " " + note;
            }
        } catch (Error e) {
            return "Couldn't import: " + e.message;
        }
        return "Imported %d bookmark%s and %d history entr%s.%s".printf (b, b == 1 ? "" : "s", h, h == 1 ? "y" : "ies", notes);
    }

    private Gtk.Widget shortcuts () {
        var p = page ("Shortcuts worth knowing", "Press Super (the Windows key) any time to search apps, files, settings and the web.");
        p.append (shortcut_grid ());
        return p;
    }
}
