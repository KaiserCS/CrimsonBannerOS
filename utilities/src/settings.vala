// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

internal partial class SettingsWindow : Gtk.ApplicationWindow, LocationOpener {
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box preferences = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
    private Gtk.Label page_title = Crimson.display ("Appearance");
    private const string[] NATIVE_PAGES = {"Appearance", "Desktop & Taskbar", "Sound", "Accessibility",
                                            "Power & battery", "Date & time", "Games", "Diagnostics",
                                            "Default apps", "Startup apps", "Region & keyboard", "Wi-Fi & Network", "Bluetooth", "Displays", "Printers", "Users", "Crimson Online", "Account", "Software Updates"};
    private const string[] LOCAL_PAGES = {"Sound", "Date & time", "Games", "Diagnostics"};
    private string selected = "Appearance";
    private string[] accent_entries = {};
    private string[] look_options = {};
    private Gtk.Box group;
    private Gtk.ScrolledWindow detail_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Widget? other_controls;
    private Gtk.Box pages = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Label status = status_line ();
    private Gtk.Button retry = new Gtk.Button.with_label ("Try again");
    private DBusConnection? bus;
    private bool sample;
    private bool busy;
    private bool shell_available;
    private string[] directory = {};
    private HashTable<string, string> values = new HashTable<string, string> (str_hash, str_equal);

    public SettingsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "System Settings", default_width: 880, default_height: 590);
        this.sample = sample;
        var styles = new Gtk.CssProvider ();
        styles.load_from_resource ("/org/redstaros/settings/settings.css");
        Gtk.StyleContext.add_provider_for_display (get_display (), styles, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        var sidebar = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        sidebar.add_css_class ("settings-sidebar");
        sidebar.width_request = 212;
        sidebar.margin_start = sidebar.margin_end = 12;
        sidebar.margin_top = 20;
        sidebar.margin_bottom = 12;
        sidebar.append (Crimson.kicker ("Crimson Banner OS", true));
        sidebar.append (Crimson.display ("Settings"));
        search.placeholder_text = "Find a setting";
        search.search_changed.connect (show_pages);
        sidebar.append (search);
        var nav_scroll = new Gtk.ScrolledWindow ();
        nav_scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        nav_scroll.vexpand = true;
        nav_scroll.child = pages;
        sidebar.append (nav_scroll);
        root.append (sidebar);
        root.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        content.margin_start = content.margin_end = 24;
        content.margin_top = content.margin_bottom = 22;
        content.append (page_title);
        content.append (preferences);
        content.append (status);
        retry.halign = Gtk.Align.START;
        retry.clicked.connect (() => refresh.begin ());
        content.append (retry);
        var scroll = detail_scroll;
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scroll.hexpand = true;
        scroll.child = content;
        root.append (scroll);
        set_child (root);
        notify["is-active"].connect (() => { if (is_active && !busy) refresh.begin (); });
        refresh.begin ();
    }

    public void open_location (File location) {
        string uri = location.get_uri ();
        foreach (var page in NATIVE_PAGES) {
            if (uri != "redstar-settings:///" + page.down ().replace (" & ", "-") &&
                !(uri.has_prefix ("crimson-settings:") && Uri.unescape_string (uri.substring ("crimson-settings:".length)) == page)) continue;
            if (!shell_available && directory.length > 0 && !sample && !(page in LOCAL_PAGES)) return;
            selected = page;
            search.text = "";
            if (directory.length > 0) {
                show_section ();
                show_pages ();
            }
            break;
        }
    }

    private async Variant request (string method, Variant? args, string result_type) throws Error {
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                               method, args, new VariantType (result_type), DBusCallFlags.NO_AUTO_START, 3000);
    }

    private static void clear_box (Gtk.Box box) {
        Gtk.Widget? child;
        while ((child = box.get_first_child ()) != null) box.remove (child);
    }

    private async void refresh () {
        if (busy) return;
        busy = true;
        preferences.sensitive = pages.sensitive = false;
        retry.visible = false;
        status.label = "Reading settings…";
        try {

            if (sample) {
                accent_entries = { "Crimson\t#C8102E", "Green\t#107C10" };
                values.insert ("Accent", Crimson.Theme.DEFAULT_ACCENT);
                values.insert ("UiScale", "1");
                values.insert ("Theme", "Dark");
                values.insert ("Sounds", "true");
                values.insert ("ReduceMotion", "false");
                values.insert ("ScreenOffMinutes", "10");
                values.insert ("SleepMinutes", "0");
                directory = { "Desktop & Taskbar\tclock previews", "Power & battery\tidle sleep lock",
                              "Diagnostics\ttools kernel memory uptime", "Appearance\ttheme accent colour", "Accessibility\ttext motion",
                              "Displays\tmonitor resolution", "Sound\taudio volume", "Wi-Fi & Network\tinternet" };
            } else {
                bus = yield Bus.get (BusType.SESSION);
                var settings = yield request ("GetSettings", null, "(a{ss})");
                var entries = yield request ("SettingsPages", null, "(as)");
                var accents = yield request ("Accents", null, "(as)");
                accent_entries = accents.get_child_value (0).dup_strv ();
                var iter = settings.get_child_value (0).iterator ();
                string key, value;
                values.remove_all ();
                while (iter.next ("{ss}", out key, out value)) values.insert (key, value);
                if (values.contains ("SettingsHandoffs")) {
                    var overview = yield request ("SettingsOverview", null, "(a{ss})");
                    var details = overview.get_child_value (0).iterator ();
                    while (details.next ("{ss}", out key, out value)) values.insert (key, value);
                }
                directory = entries.get_child_value (0).dup_strv ();
                if (values.contains ("UiFontSize") && look_options.length == 0) {
                    var options = yield request ("AppearanceOptions", null, "(as)");
                    look_options = options.get_child_value (0).dup_strv ();
                }
            }
            shell_available = !sample;
            show_section ();
            preferences.sensitive = pages.sensitive = true;
            apply_accessibility ();
            if (!sample) Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                                                   values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            status.label = "";
            show_pages ();
        } catch (Error e) {
            shell_available = false;
            if (!(selected in LOCAL_PAGES)) selected = "Diagnostics";
            directory = {"Sound\taudio microphone volume", "Games\tscores", "Date & time\ttimezone network clock",
                         "Diagnostics\tsystem snapshot kernel memory uptime"};
            show_section ();
            preferences.sensitive = pages.sensitive = true;
            show_pages ();
            status.label = "Desktop controls are unavailable. Start the Crimson Banner desktop and try again.";
            retry.visible = true;
        }
        busy = false;
    }

    private void section (string heading) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.append (Crimson.kicker (heading));
        group = Crimson.panel ();
        box.append (group);
        preferences.append (box);
    }

    private void show_section () {
        other_controls = null;
        if (page_title.label != selected) detail_scroll.vadjustment.value = 0;
        page_title.label = selected;
        preferences.visible = true;
        clear_box (preferences);
        switch (selected) {
        case "Default apps":
            section ("Open files and links");
            group.append (new DefaultAppControls (bus, sample));
            break;
        case "Startup apps": startup_page (); break;
        case "Region & keyboard": region_page (); break;
        case "Wi-Fi & Network": network_page (); break;
        case "Bluetooth": bluetooth_page (); break;
        case "Displays": displays_page (); break;
        case "Printers": printers_page (); break;
        case "Users": users_page (); break;
        case "Crimson Online": online_page (); break;
        case "Account": account_page (); break;
        case "Software Updates": updates_page (); break;
        case "Appearance":
            section ("Desktop theme");
            var modes = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            modes.homogeneous = true;
            Gtk.ToggleButton? first = null;
            foreach (string name in new string[] {"Light", "Dark", "System"}) {
                string mode = name;
                var button = new Gtk.ToggleButton ();
                if (first == null) first = button;
                else button.set_group (first);
                var tile = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
                var preview = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
                preview.add_css_class ("settings-preview");
                preview.add_css_class (mode.down ());
                var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
                side.add_css_class ("mini-sidebar");
                preview.append (side);
                var lines = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
                lines.hexpand = true;
                lines.valign = Gtk.Align.CENTER;
                lines.margin_start = lines.margin_end = 6;
                for (int i = 0; i < 2; i++) {
                    var line = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
                    lines.append (line);
                }
                preview.append (lines);
                var stage = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
                stage.add_css_class ("settings-desktop");
                stage.append (preview);
                tile.append (stage);
                var caption = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
                caption.halign = Gtk.Align.CENTER;
                var tick = new Gtk.Image.from_icon_name ("object-select-symbolic");
                caption.append (tick);
                caption.append (new Gtk.Label (mode));
                tile.append (caption);
                button.add_css_class ("settings-theme");
                button.child = tile;
                button.update_property (Gtk.AccessibleProperty.LABEL, mode, -1);
                button.active = values.lookup ("Theme") == mode;
                tick.visible = button.active;
                button.toggled.connect (() => {
                    tick.visible = button.active;
                    if (button.active) change.begin ("Theme", mode);
                });
                modes.append (button);
            }
            group.append (modes);
            section ("Accent colour");
            var palette = new Gtk.FlowBox ();
            palette.selection_mode = Gtk.SelectionMode.NONE;
            palette.homogeneous = false;
            palette.max_children_per_line = 8;
            palette.column_spacing = 4;
            Gtk.ToggleButton? first_colour = null;
            foreach (var entry in accent_entries) {
                var parts = entry.split ("\t", 2);
                if (parts.length != 2) continue;
                var rgba = Gdk.RGBA ();
                if (!rgba.parse (parts[1])) continue;
                string name = parts[0];
                string hex = parts[1];
                var swatch = new Gtk.ToggleButton ();
                if (first_colour == null) first_colour = swatch;
                else swatch.set_group (first_colour);
                var icon = new Gtk.DrawingArea ();
                icon.set_size_request (26, 26);
                icon.set_draw_func ((area, cr, width, height) => {
                    cr.arc (width / 2.0, height / 2.0, 11, 0, 2 * Math.PI);
                    Gdk.cairo_set_source_rgba (cr, rgba);
                    cr.fill ();
                    if (swatch.active) {
                        cr.set_source_rgb (1, 1, 1);
                        cr.set_line_width (2);
                        cr.move_to (width / 2.0 - 5, height / 2.0);
                        cr.rel_line_to (3, 3);
                        cr.rel_line_to (7, -7);
                        cr.stroke ();
                    }
                });
                swatch.child = icon;
                swatch.tooltip_text = name;
                swatch.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
                swatch.active = hex.ascii_casecmp (values.lookup ("Accent") ?? "") == 0;
                swatch.toggled.connect (() => {
                    icon.queue_draw ();
                    if (swatch.active) change.begin ("Accent", hex);
                });
                palette.insert (swatch, -1);
            }
            group.append (palette);
            if (sample || values.contains ("UiFontSize")) {
                section ("Fonts");
                installed_choice ("UiFont", "Interface font");
                add_choice ("UiFontSize", "Text size", {"11 px", "12 px", "13 px", "14 px", "15 px", "16 px", "18 px", "20 px"},
                            {"11", "12", "13", "14", "15", "16", "18", "20"});
                section ("Mouse pointer");
                installed_choice ("CursorTheme", "Pointer theme");
                add_choice ("CursorSize", "Pointer size", {"24 px", "32 px", "40 px", "48 px", "64 px", "96 px"},
                            {"24", "32", "40", "48", "64", "96"});
                section ("Other programs");
                add_toggle ("StyleOtherApps", "Apply Crimson Banner styling to GTK and Qt programs");
                var parent_box = group;
                group = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
                parent_box.append (group);
                other_controls = group;
                group.sensitive = values.lookup ("StyleOtherApps") == "true";
                installed_choice ("GtkTheme", "GTK theme");
                installed_choice ("IconTheme", "Icon theme");
                add_choice ("QtStyle", "Qt programs", {"Follow GTK", "Use qt6ct", "Leave unchanged"}, {"gtk", "qt6ct", "off"});
                section ("Desktop");
                add_toggle ("Fullscreen", "Use the full screen for the desktop");
                settings_utility ("Choose a wallpaper…", "wallpaper");
                settings_utility ("Show the welcome tour", "welcome");
            }
            break;
        case "Accessibility":
            section ("Text and controls");
            add_choice ("UiScale", "Desktop scale", {"100%", "125%", "150%", "175%", "200%"},
                        {"1", "1.25", "1.5", "1.75", "2"});
            section ("Visibility and motion");
            add_toggle ("HighContrast", "Use high contrast");
            add_toggle ("ReduceMotion", "Reduce motion on the desktop");
            if (values.contains ("LargeCursor")) {
                add_toggle ("LargeCursor", "Use a large mouse pointer");
                section ("Hearing");
                add_toggle ("Sounds", "Play system sounds");
                var test = new Gtk.Button.with_label ("Preview notification sound");
                test.clicked.connect (() => preview_sound.begin ("notify"));
                group.append (test);
                section ("Keyboard and screen reader");
                if (values.lookup ("ScreenReaderInstalled") == "true")
                    add_toggle ("ScreenReaderOn", "Read the screen aloud with Orca");
                else group.append (Crimson.muted ("Install Orca to enable the screen reader."));
                string unavailable = values.lookup ("KeyboardUnavailable") ?? "";
                if (unavailable == "") settings_utility ("Show the on-screen keyboard", "keyboard");
                else group.append (Crimson.muted (unavailable));
                settings_utility ("Show keyboard shortcuts", "shortcuts");
            }
            break;
        case "Desktop & Taskbar":
            section ("Taskbar");
            add_toggle ("TaskbarLabels", "Show window titles next to taskbar icons");
            add_toggle ("TaskbarPreviews", "Show window previews when I point at a taskbar button");
            add_toggle ("Clock24h", "Use a 24-hour clock");
            section ("Windows and desktops");
            add_toggle ("TaskViewButton", "Show Task View next to Start");
            add_toggle ("TaskbarAllDesktops", "Show windows from every desktop on the taskbar");
            add_toggle ("SnapAssist", "Suggest another window when I snap a window");
            if (values.contains ("StartBanner")) {
                add_toggle ("AltTabAllDesktops", "Include windows from all desktops in Alt+Tab");
                add_toggle ("StartBanner", "Show the banner on the Start button");
                add_toggle ("PeekDesktop", "Peek at the desktop when I point at Show desktop");
                add_toggle ("WindowShadows", "Draw shadows under windows after the next sign-in");
                settings_utility ("Open Task View", "task-view");
                section ("Notifications");
                add_toggle ("DoNotDisturb", "Keep notifications in the centre without showing pop-ups");
                section ("Pinned apps");
                var pins = new GLib.List<string> ();
                values.foreach ((key, value) => { if (key.has_prefix ("TaskbarPin.")) pins.append (key); });
                pins.sort_with_data ((a, b) => strcmp (values.lookup ("TaskbarPinLabel." + a.substring ("TaskbarPin.".length)),
                                            values.lookup ("TaskbarPinLabel." + b.substring ("TaskbarPin.".length))));
                var expander = new Gtk.Expander ("Choose pinned apps");
                var pin_list = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
                expander.child = pin_list;
                group.append (expander);
                group = pin_list;
                foreach (var key in pins) add_toggle (key, values.lookup ("TaskbarPinLabel." + key.substring ("TaskbarPin.".length)));
                section ("Session options");
                group.append (Crimson.muted ("Changes apply when Crimson Banner next starts. Ctrl+Shift releases or captures input in an isolated desktop."));
                add_toggle ("IsolateInput", "Keep keyboard and mouse input inside the desktop");
                add_toggle ("WaylandCompositor", "Use the Crimson Banner Wayland compositor");
                add_toggle ("WaylandApps", "Run other programs natively on Wayland");
                add_toggle ("NativeWaylandShell", "Use native Wayland for the shell (experimental)");
            }
            break;
        case "Power & battery":
            power_page ();
            break;
        case "Date & time":
            section ("Time zone and synchronization");
            group.append (new TimeControls ());
            if (shell_available || sample) {
                section ("Clock");
                add_toggle ("Clock24h", "Use a 24-hour clock");
            }
            break;
        case "Games":
            section ("Scores on this computer");
            var scores = sample ? null : new Games.Scores ();
            string[] keys = {"PongBest", "PongAiWins", "BlocksBest", "GemsBest", "MahjonggWins"};
            string[] labels = {"Ping Pong · Best solo rally", "Ping Pong · Wins against the computer",
                               "Blocks · Best score", "Gems · Best score", "Mahjongg · Boards cleared"};
            for (int i = 0; i < keys.length; i++) {
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
                var label = new Gtk.Label (labels[i]);
                label.xalign = 0;
                label.hexpand = true;
                row.append (label);
                row.append (new Gtk.Label (Games.grouped (scores == null ? 0 : scores.number (keys[i]))));
                group.append (row);
            }
            var reset = new Gtk.Button.with_label ("Reset scores…");
            reset.halign = Gtk.Align.START;
            reset.sensitive = !sample;
            reset.clicked.connect (() => reset_scores.begin ());
            group.append (reset);
            break;
        case "Diagnostics":
            var snapshot = new SystemSnapshot ();
            preferences.append (snapshot);
            if (shell_available) {
                diagnostics_page ();
                section ("System tools");
                add_tool ("Task Manager", "taskmgr");
                add_tool ("Disks", "disks");
                add_tool ("Software", "software");
            }
            break;
        case "Sound":
            section ("Output");
            group.append (new AudioControls (true));
            section ("Microphone");
            group.append (new AudioControls (false));
            if (shell_available || sample) {
                section ("Desktop sounds");
                add_toggle ("Sounds", "Play system sounds");
                if (values.contains ("SoundTheme")) build_sound_themes ();
            }
            break;
        }
        bool complete = selected == "Games" || selected == "Date & time" ||
            (selected == "Appearance" && values.contains ("UiFontSize")) ||
            (selected == "Sound" && values.contains ("SoundTheme")) ||
            (selected == "Desktop & Taskbar" && values.contains ("StartBanner")) ||
            (selected == "Accessibility" && values.contains ("LargeCursor"));
        if (shell_available && !complete && (selected == "Power & battery" || selected == "Diagnostics" || !values.contains ("SettingsHandoffs"))) {
            var detail = new Gtk.Button.with_label ("All %s settings…".printf (selected.down ()));
            detail.halign = Gtk.Align.START;
            detail.clicked.connect (() => open_page.begin (selected));
            preferences.append (detail);
        }
    }

    private async void reset_scores () {
        if ((yield Crimson.ask (this, "Reset game scores?", "Clear the five scores on this computer?",
                                {"Cancel", "Reset scores"}, 0, 1, true)) != 1) return;
        try {
            new Games.Scores ().reset_scores ();
            show_section ();
            status.label = "Scores reset.";
        } catch (Error e) { status.label = "Couldn’t reset scores. " + e.message; }
    }

    private void build_sound_themes () {
        string[] labels = {};
        string[] options = {};
        foreach (string row in look_options) {
            var fields = row.split ("\t", 3);
            if (fields.length != 3 || fields[0] != "SoundTheme") continue;
            options += fields[1];
            labels += fields[2];
        }
        add_choice ("SoundTheme", "Sound theme", labels, options);
        section ("Preview sounds");
        var buttons = new Gtk.FlowBox ();
        buttons.selection_mode = Gtk.SelectionMode.NONE;
        string[] events = {"startup", "login", "notify", "error", "camera"};
        string[] names = {"Start-up", "Sign-in", "Notification", "Error", "Screenshot"};
        for (int i = 0; i < events.length; i++) {
            string id = events[i];
            var button = new Gtk.Button.with_label (names[i]);
            button.clicked.connect (() => preview_sound.begin (id));
            buttons.insert (button, -1);
        }
        group.append (buttons);
        group.append (Crimson.muted (values.lookup ("SoundThemeCredit." + (values.lookup ("SoundTheme") ?? "")) ?? ""));
    }

    private async void preview_sound (string id) {
        try { yield request ("PreviewSound", new Variant ("(s)", id), "()"); }
        catch (Error e) { status.label = "Couldn’t play this sound. " + e.message; }
    }

    private void installed_choice (string key, string label) {
        string[] names = {"System default"};
        string[] options = {""};
        string current = values.lookup (key) ?? "";
        foreach (var item in look_options) {
            var pair = item.split ("\t", 2);
            if (pair.length == 2 && pair[0] == key) {
                names += pair[1];
                options += pair[1];
            }
        }
        if (!(current in options)) { names += current; options += current; }
        add_choice (key, label, names, options);
    }

    private void settings_utility (string label, string id) {
        var button = new Gtk.Button.with_label (label);
        button.sensitive = !sample;
        button.clicked.connect (() => open_utility.begin (id));
        group.append (button);
    }

    private async void open_utility (string id) {
        try { yield request ("OpenSettingsUtility", new Variant ("(s)", id), "()"); }
        catch (Error e) { status.label = "Couldn’t open the program. " + e.message; }
    }

    private void add_tool (string label, string id) {
        var button = new Gtk.Button.with_label (label);
        button.clicked.connect (() => launch_tool.begin (id, label));
        group.append (button);
    }

    private async void launch_tool (string id, string label) {
        try {
            string[] paths = {};
            yield request ("OpenApp", new Variant.tuple ({ new Variant.string (id), new Variant.strv (paths) }), "()");
        } catch (Error e) { status.label = "Couldn’t open %s. Check the desktop connection.".printf (label); }
    }

    private void apply_accessibility () {
        Gtk.Settings.get_default ().gtk_enable_animations = values.lookup ("ReduceMotion") != "true";
        if (values.lookup ("HighContrast") == "true") add_css_class ("high-contrast");
        else remove_css_class ("high-contrast");
    }

    private void add_choice (string key, string label, string[] names, string[] options) {
        var dropdown = Utility.choice (names, 150);
        dropdown.enable_search = options.length > 12;
        dropdown.selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < options.length; i++)
            if (options[i].ascii_casecmp (values.lookup (key) ?? "") == 0) dropdown.selected = i;
        dropdown.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        string[] choices = options.copy ();
        dropdown.notify["selected"].connect (() => {
            if (dropdown.selected < choices.length) change.begin (key, choices[dropdown.selected]);
        });
        var row = form_row (label, dropdown);
        row.get_first_child ().hexpand = true;
        group.append (row);
    }

    private void add_toggle (string key, string label) {
        var check = new Gtk.CheckButton.with_label (label);
        check.active = values.lookup (key) == "true";
        check.toggled.connect (() => change.begin (key, check.active ? "true" : "false"));
        group.append (check);
    }

    private async void change (string key, string value) {
        if (busy) return;
        busy = true;
        preferences.sensitive = false;
        try {
            if (!sample) yield request ("SetSetting", new Variant ("(ss)", key, value), "()");
            values.insert (key, value);
            if (key == "SoundTheme") {
                busy = false;
                yield refresh ();
                return;
            }
            if (key == "Theme" || key == "Accent")
                Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                                          values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            if (key == "StyleOtherApps" && other_controls != null) other_controls.sensitive = value == "true";
            apply_accessibility ();
            status.label = key == "UiScale" ? "The new size takes effect the next time you sign in." : "";
            preferences.sensitive = true;
        } catch (Error e) {
            busy = false;
            yield refresh ();
            status.label = "Couldn’t save the change. Check the desktop connection and try again.";
            return;
        }
        busy = false;
    }

    private void show_pages () {
        clear_box (pages);
        string query = search.text.strip ().casefold ();
        if (directory.length == 0) return;
        int matches = 0;
        foreach (string category in new string[] {"Personalization", "Devices", "System", "Applications"}) {
            bool first = true;
            foreach (string entry in directory) {
                if (!entry.casefold ().contains (query)) continue;
                string page = entry.split ("\t", 2)[0];
                if (category_for (page) != category) continue;
                if (first && query == "" && directory.length > 1) pages.append (Crimson.kicker (category));
                first = false;
                add_page_button (page);
                matches++;
            }
        }
        if (matches == 0) pages.append (Crimson.muted ("No settings pages match your search."));
    }

    private static string category_for (string page) {
        switch (page) {
        case "Appearance": case "Wallpapers": case "Desktop & Taskbar": case "Accessibility":
            return "Personalization";
        case "Wi-Fi & Network": case "Sound": case "Bluetooth": case "Displays": case "Printers":
            return "Devices";
        case "Games": case "Default apps": case "Startup apps": case "Crimson Online":
            return "Applications";
        default: return "System";
        }
    }

    private void add_page_button (string page) {
        var button = Crimson.nav (page);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (new Gtk.Image.from_icon_name (icon_for (page)));
        var label = new Gtk.Label (page);
        label.xalign = 0;
        row.append (label);
        button.child = row;
        if (page == selected) button.add_css_class ("on");
        button.clicked.connect (() => {
            if (page in NATIVE_PAGES) {
                for (var item = pages.get_first_child (); item != null; item = item.get_next_sibling ())
                    item.remove_css_class ("on");
                button.add_css_class ("on");
                selected = page;
                status.label = "";
                show_section ();
            } else if (page == "Wallpapers" && values.contains ("UiFontSize")) open_utility.begin ("wallpaper");
            else open_page.begin (page);
        });
        pages.append (button);
    }

    private static string icon_for (string page) {
        switch (page) {
        case "Appearance": return "applications-graphics-symbolic";
        case "Desktop & Taskbar": return "user-desktop-symbolic";
        case "Wallpapers": return "image-x-generic-symbolic";
        case "Wi-Fi & Network": return "network-wireless-symbolic";
        case "Sound": return "audio-volume-high-symbolic";
        case "Bluetooth": return "bluetooth-active-symbolic";
        case "Displays": return "video-display-symbolic";
        case "Printers": return "printer-symbolic";
        case "Accessibility": return "preferences-desktop-accessibility-symbolic";
        case "Power & battery": return "battery-symbolic";
        case "Date & time": return "preferences-system-time-symbolic";
        case "Region & keyboard": return "input-keyboard-symbolic";
        case "Users": case "Account": return "avatar-default-symbolic";
        case "Software Updates": return "software-update-available-symbolic";
        case "Diagnostics": return "utilities-system-monitor-symbolic";
        case "Games": return "applications-games-symbolic";
        default: return "preferences-system-symbolic";
        }
    }

    private async void open_page (string page) {
        if (sample) return;
        try { yield request (values.contains ("UiFontSize") ? "OpenSettingsDetails" : "OpenSettingsPage", new Variant ("(s)", page), "()"); }
        catch (Error e) { status.label = "Couldn’t open %s. Check the desktop connection and try again.".printf (page); }
    }
}
}

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args, (app, sample) => new Utility.SettingsWindow (app, sample));
}
