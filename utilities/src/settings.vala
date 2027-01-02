// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

internal partial class SettingsWindow : Gtk.ApplicationWindow, LocationOpener {
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box preferences = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
    private Gtk.Label page_title = Crimson.display ("Appearance");
    private Gtk.Label page_blurb = Crimson.muted ("");
    private const string[] NATIVE_PAGES = {"Appearance", "Taskbar", "Windows & desktops", "Notifications", "Tablet mode", "Sound", "Accessibility",
                                            "Power & battery", "Date & time", "Games", "Diagnostics",
                                            "Default apps", "Startup apps", "Region & keyboard", "Wi-Fi & Network", "VPN", "Bluetooth", "Mouse", "Displays", "Printers", "Users", "Crimson Online", "Account", "Software Updates", "About"};
    private const string[] LOCAL_PAGES = {"VPN", "Sound", "Date & time", "Games", "Diagnostics", "About"};
    private string selected = "Appearance";
    private string[] accent_entries = {};
    private string[] look_options = {};
    private Gtk.Box group;
    private Gtk.ScrolledWindow detail_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Widget? other_controls;
    private Gtk.Box pages = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Label status = status_line ();
    private Gtk.ScrolledWindow nav_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Button retry = Crimson.pill ("Try again");
    private DBusConnection? bus;
    private bool sample;
    private bool busy;
    private string[] waiting = {};        // "key\nvalue": changes made while the settings were being read
    private bool shell_available;
    private string[] directory = {};
    private HashTable<string, string> values = new HashTable<string, string> (str_hash, str_equal);
    // What the page was last built from, and when the desktop was last asked: coming back to the window doesn't
    // rebuild a page that hasn't changed (rebuilding closed any open menu on it).
    private string built_from = "";
    private int64 last_refresh = 0;

    public SettingsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "System Settings", default_width: 1040, default_height: 700);
        Crimson.glass_window (this);
        add_css_class ("settings-window");
        add_css_class ("deck-look");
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
        Crimson.on_glass (sidebar);
        sidebar.margin_bottom = 12;
        sidebar.append (Crimson.kicker ("Crimson Banner OS", true));
        sidebar.append (Crimson.display ("Settings"));
        search.placeholder_text = "Find a setting";
        search.update_property (Gtk.AccessibleProperty.LABEL, "Find a setting", -1);
        search.changed.connect (show_pages);
        search.activate.connect (() => pages.child_focus (Gtk.DirectionType.TAB_FORWARD));
        sidebar.append (search);
        nav_scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        nav_scroll.vexpand = true;
        nav_scroll.child = pages;
        sidebar.append (nav_scroll);
        root.append (sidebar);

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        content.margin_start = content.margin_end = 32;
        content.margin_top = content.margin_bottom = 24;
        content.width_request = 480;       // with the sidebar, inside a tablet held upright (800 wide)
        var heading = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        heading.append (page_title);
        page_blurb.xalign = 0;
        page_blurb.wrap = true;
        heading.append (page_blurb);
        content.append (heading);
        content.append (preferences);
        content.append (status);
        retry.halign = Gtk.Align.START;
        retry.clicked.connect (() => refresh.begin ());
        content.append (retry);
        var scroll = detail_scroll;
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scroll.hexpand = true;
        scroll.child = content;
        root.append (Crimson.deck_sheet (scroll, "beside"));
        set_child (root);
        // Ctrl+F finds a setting, as in every other program; Esc in the search clears it.
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, code, mods) => {
            if ((mods & Gdk.ModifierType.CONTROL_MASK) != 0 && (k == Gdk.Key.f || k == Gdk.Key.F)) {
                search.grab_focus ();
                search.select_region (0, -1);
                return true;
            }
            var current = get_focus ();
            if (k == Gdk.Key.Down && current != null && current.is_ancestor (search))
                return pages.child_focus (Gtk.DirectionType.TAB_FORWARD);
            if (k == Gdk.Key.F6) {
                if (current != null && current.is_ancestor (detail_scroll)) {
                    for (var item = pages.get_first_child (); item != null; item = item.get_next_sibling ())
                        if (item.has_css_class ("on")) return item.grab_focus ();
                    return search.grab_focus ();
                }
                return preferences.child_focus (Gtk.DirectionType.TAB_FORWARD) || detail_scroll.grab_focus ();
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        search.stop_search.connect (() => { search.text = ""; });
        notify["is-active"].connect (() => {
            if (is_active && !busy && GLib.get_monotonic_time () - last_refresh > 20 * TimeSpan.SECOND) refresh.begin ();
        });
        refresh.begin ();
    }

    public void open_location (File location) {
        string uri = location.get_uri ();
        // GVfs can return a local settings link with an empty authority and a leading slash.
        if (uri.has_prefix ("crimson-settings:///"))
            uri = "crimson-settings:" + uri.substring ("crimson-settings:///".length);
        // one page before 26.12.8: the taskbar's settings are what links to it were for
        if (uri == "redstar-settings:///desktop-taskbar" || uri == "crimson-settings:Desktop%20&%20Taskbar"
            || uri == "crimson-settings:Desktop%20%26%20Taskbar") uri = "crimson-settings:Taskbar";
        // "crimson-settings:Mouse/Pointer speed" is a setting on a page
        string place = uri.has_prefix ("crimson-settings:") ? Uri.unescape_string (uri.substring ("crimson-settings:".length)) ?? "" : "";
        var parts = place.split ("/", 2);
        foreach (var page in NATIVE_PAGES) {
            if (uri != "redstar-settings:///" + page.down ().replace (" & ", "-") &&
                !(parts.length > 0 && parts[0] == page)) continue;
            if (!shell_available && directory.length > 0 && !sample && !(page in LOCAL_PAGES)) return;
            selected = page;
            search.text = "";
            if (directory.length > 0) {
                show_section ();
                show_pages ();
            }
            if (parts.length == 2) seek (parts[1]);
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
        last_refresh = GLib.get_monotonic_time ();
        retry.visible = false;
        try {

            if (sample) {
                accent_entries = { "Crimson\t#C8102E", "Orange\t#E8590C", "Gold\t#D4A017", "Green\t#2F9E44",
                                   "Teal\t#0B7285", "Blue\t#1C7ED6", "Violet\t#5F3DC4", "Graphite\t#6B7280" };
                values.insert ("Accent", Crimson.Theme.DEFAULT_ACCENT);
                values.insert ("UiScale", "1");
                values.insert ("UiFontSize", "14");
                values.insert ("QtStyle", "gtk");
                values.insert ("Theme", "Dark");
                values.insert ("Sounds", "true");
                values.insert ("BrowserSearchEngines", "DuckDuckGo\nGoogle\nBing\nBrave\nStartpage\nWikipedia");
                values.insert ("BrowserSearchEngine", "DuckDuckGo");
                values.insert ("BrowserBlockedSites", "");
                values.insert ("MouseSpeed", "100");
                values.insert ("NaturalScrolling", "false");
                values.insert ("TouchpadTap", "default");
                values.insert ("TouchpadNaturalScroll", "default");
                values.insert ("TouchpadDisableWhileTyping", "default");
                values.insert ("CursorSize", "24");
                values.insert ("CursorTheme", "");
                values.insert ("ReduceMotion", "false");
                values.insert ("ScreenOffMinutes", "10");
                values.insert ("SleepMinutes", "0");
                foreach (string key in new string[] {"TaskbarLabels", "TaskbarPreviews", "TaskViewButton", "VoiceAssistantButton", "SnapAssist",
                                                       "StartBanner", "PeekDesktop", "WindowShadows", "AutoUpdateCheck",
                                                       "RunAutostart", "BrowserShowBookmarksBar", "BrowserRestoreSession",
                                                       "BrowserSaveHistory", "BrowserBlockTrackers", "LockOnScreenOff"})
                    values.insert (key, "true");
                values.insert ("VoiceWakeWord", "false");
                values.insert ("TaskbarPosition", "bottom");
                values.insert ("TaskbarOpacity", "60");
                values.insert ("GlassBlur", "50");
                values.insert ("TaskbarTint", "");
                values.insert ("WindowChrome", "metal");
                values.insert ("AltTabStyle", "standard");
                values.insert ("TabletMode", "auto");
                values.insert ("TabletEdgeLeft", "task-view");
                values.insert ("TabletEdgeRight", "sidebar");
                values.insert ("TabletEdgeTop", "none");
                values.insert ("TabletEdgeBottom", "start");
                foreach (string key in new string[] {"TabletFill", "TabletControls", "TabletKeyboard", "TabletActive",
                                                       "TabletTouchscreen", "TabletReports", "TabletFolded"})
                    values.insert (key, "true");
                foreach (string key in new string[] {"Clock24h", "TaskbarAllDesktops", "TaskbarAllScreens", "AltTabAllDesktops", "DoNotDisturb",
                                                       "HighContrast", "LargeCursor", "NightLight", "StyleOtherApps"})
                    values.insert (key, "false");
                values.insert ("InstalledVersion", "Crimson Banner OS 26.12.2");
                values.insert ("InstallKind", "Installed from the ISO");
                values.insert ("NightLightKelvin", "4000");
                values.insert ("NightLightSchedule", "off");
                values.insert ("LockWithSystemPassword", "true");
                values.insert ("SystemAuthAvailable", "true");
                values.insert ("HasLockPassword", "false");
                values.insert ("AccountType", "Admin");
                values.insert ("AccountName", "casey");
                values.insert ("AvatarChoices", Environment.get_variable ("CRIMSON_AVATARS") ?? "");
                values.insert ("ComputerName", "crimson-laptop");
                values.insert ("InRedStarComp", "true");
                values.insert ("BatteryPercent", "72");
                values.insert ("BatteryCharging", "false");
            } else {
                bus = yield Bus.get (BusType.SESSION);
                var settings = yield request ("GetSettings", null, "(a{ss})");
                var accents = yield request ("Accents", null, "(as)");
                accent_entries = accents.get_child_value (0).dup_strv ();
                var iter = settings.get_child_value (0).iterator ();
                string key, value;
                values.remove_all ();
                while (iter.next ("{ss}", out key, out value)) values.insert (key, value);
                var overview = yield request ("SettingsOverview", null, "(a{ss})");
                var details = overview.get_child_value (0).iterator ();
                while (details.next ("{ss}", out key, out value)) values.insert (key, value);
                if (values.contains ("UiFontSize") && look_options.length == 0) {
                    var options = yield request ("AppearanceOptions", null, "(as)");
                    look_options = options.get_child_value (0).dup_strv ();
                }
            }
            shell_available = !sample;
            directory = page_names ();
            string print = fingerprint ();
            if (print != built_from && waiting.length == 0) {
                built_from = print;
                show_section ();
                show_pages ();
            }
            preferences.sensitive = pages.sensitive = true;
            apply_accessibility ();
            if (!sample) Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                                                   values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            status.label = "";
        } catch (Error e) {
            shell_available = false;
            built_from = "";
            if (!(selected in LOCAL_PAGES)) selected = "Diagnostics";
            directory = LOCAL_PAGES;
            show_section ();
            preferences.sensitive = pages.sensitive = true;
            show_pages ();
            status.label = "Desktop controls are unavailable. Start the Crimson Banner desktop and try again.";
            retry.visible = true;
            waiting = {};
        }
        busy = false;
        run_waiting ();
    }

    private void run_waiting () {
        if (busy || waiting.length == 0) return;
        var next = waiting[0].split ("\n", 2);
        waiting = waiting[1:waiting.length];
        change.begin (next[0], next[1]);
    }

    private static string[] page_names () {
        string[] names = {};
        foreach (var match in Crimson.SettingsIndex.pages ("")) names += match.page;
        return names;
    }

    // Every value and page the window was built from, in one string.
    private string fingerprint () {
        var keys = values.get_keys ();
        keys.sort (strcmp);
        var all = new StringBuilder (string.joinv ("\n", directory));
        foreach (unowned string key in keys) all.append_printf ("\n%s=%s", key, values.lookup (key));
        return all.str;
    }

    private void section (string heading) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.append (Crimson.kicker (heading));
        group = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        box.append (group);
        preferences.append (box);
    }

    private static string blurb_for (string page) {
        switch (page) {
        case "Appearance": return "Light or dark, the accent colour, the glass, fonts and other programs.";
        case "Taskbar": return "Where the taskbar is, what it shows and the apps pinned to it.";
        case "Windows & desktops": return "Snapping, Alt+Tab, shadows and the desktops windows are on.";
        case "Notifications": return "When messages from apps may interrupt you.";
        case "Tablet mode": return "Larger controls, windows that fill the screen and swipes, for using this computer by touch.";
        case "Accessibility": return "Larger text, high contrast, less motion, the screen reader and the on-screen keyboard.";
        case "Wi-Fi & Network": return "Wireless networks nearby, airplane mode and this computer's connections.";
        case "VPN": return "Reach a workplace's or an organisation's network from elsewhere, or send your traffic through a server you trust.";
        case "Bluetooth": return "Turn Bluetooth on and see the devices around you.";
        case "Mouse": return "Adjust your mouse, touchpad and pointer.";
        case "Displays": return "Screens, and night light's warmer colours in the evening.";
        case "Sound": return "Where sound plays and records, how loud, and the desktop's own sounds.";
        case "Printers": return "Printers this computer knows and what they're printing.";
        case "Default apps": return "Which program opens each kind of file and link.";
        case "Startup apps": return "Programs that start when you sign in.";
        case "Crimson Online": return "The browser's search, tabs and privacy.";
        case "Games": return "The scores the games keep on this computer.";
        case "Account": return "Your name, picture and sign-in.";
        case "Users": return "The people who can sign in to this computer.";
        case "Region & keyboard": return "Language, keyboard layouts and the keys that switch them.";
        case "Date & time": return "The time zone, setting the clock from the network, and the clock's format.";
        case "Power & battery": return "The battery, the screen and sleep when you're away, and the power mode.";
        case "Software Updates": return "The installed system and its updates.";
        case "Diagnostics": return "What the system is doing, its logs, and tools for when something's wrong.";
        case "About": return "This system, its licence, and a way to tell the committee what you think.";
        default: return "";
        }
    }

    private void show_section () {
        other_controls = null;
        edge_screens = {};
        chrome_screens = {};
        tablet_now = null;
        if (page_title.label != selected) detail_scroll.vadjustment.value = 0;
        page_title.label = selected;
        page_blurb.label = blurb_for (selected);
        page_blurb.visible = page_blurb.label != "";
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
        case "VPN": vpn_page (); break;
        case "Bluetooth": bluetooth_page (); break;
        case "Mouse":
            section ("Movement");
            add_choice ("MouseSpeed", "Pointer speed", {"50%", "75%", "100%", "125%", "150%", "175%", "200%"},
                        {"50", "75", "100", "125", "150", "175", "200"});
            add_toggle ("NaturalScrolling", "Reverse the scroll wheel direction", "The page follows your finger, as on a phone.");
            section ("Touchpad");
            add_choice ("TouchpadTap", "Tap to click", {"Default", "On", "Off"}, {"default", "on", "off"},
                        "Default uses each touchpad’s own setting. Only supported features change.");
            add_choice ("TouchpadNaturalScroll", "Natural scrolling", {"Default", "On", "Off"}, {"default", "on", "off"});
            add_choice ("TouchpadDisableWhileTyping", "Disable touchpad while typing", {"Default", "On", "Off"}, {"default", "on", "off"});
            section ("Try it");
            group.append (new MousePad ());
            section ("Pointer");
            installed_choice ("CursorTheme", "Pointer theme");
            var install_cursor = Crimson.pill ("Install cursor theme…");
            install_cursor.sensitive = !sample;
            install_cursor.clicked.connect (() => install_cursor_theme.begin ());
            install_cursor.tooltip_text = "A ZIP or tar archive with one Xcursor theme in it";
            add_choice ("CursorSize", "Pointer size", {"24 px", "32 px", "40 px", "48 px", "64 px", "96 px"},
                        {"24", "32", "40", "48", "64", "96"});
            add_toggle ("LargeCursor", "Keep the pointer at least 48 px", "Also on Accessibility, as the large mouse pointer.");
            settings_key (group, install_cursor);
            break;
        case "Displays": displays_page (); break;
        case "Printers": printers_page (); break;
        case "Users": users_page (); break;
        case "Tablet mode": tablet_page (); break;
        case "Crimson Online": online_page (); break;
        case "Account": account_page (); break;
        case "Software Updates": updates_page (); break;
        case "About": about_page (); break;
        case "Appearance":
            section ("Theme packs");
            var theme_packs = new ThemePackControls (bus, sample, values);
            theme_packs.applied.connect (() => refresh.begin ());
            group.append (theme_packs);
            section ("Desktop theme");
            var modes = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            modes.homogeneous = true;
            Gtk.ToggleButton? first = null;
            foreach (string name in new string[] {"Light", "Dark"}) {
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
                button.active = (values.lookup ("Theme") == "Light" ? "Light" : "Dark") == mode;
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
            // the swatches spread evenly along the whole row, one column each: twelve columns for seven accents
            // left the row's right side empty, like places for colours that weren't there
            palette.homogeneous = true;
            palette.max_children_per_line = (uint) accent_entries.length.clamp (1, 12);
            palette.min_children_per_line = (uint) accent_entries.length.clamp (1, 4);
            palette.column_spacing = 2;
            Gtk.ToggleButton? first_colour = null;
            // an accent from a theme pack that isn't one of the list: shown too, chosen
            string[] colours = accent_entries;
            var accent_now = values.lookup ("Accent") ?? "";
            bool listed = false;
            foreach (var entry in accent_entries) if (entry.down ().has_suffix ("\t" + accent_now.down ())) listed = true;
            if (!listed && Crimson.ThemePack.is_hex (accent_now)) colours += "Theme pack colour\t" + accent_now;
            palette.max_children_per_line = (uint) colours.length.clamp (1, 12);
            foreach (var entry in colours) {
                var parts = entry.split ("\t", 2);
                if (parts.length != 2) continue;
                var rgba = Gdk.RGBA ();
                if (!rgba.parse (parts[1])) continue;
                string name = parts[0];
                string hex = parts[1];
                var swatch = new Gtk.ToggleButton ();
                swatch.add_css_class ("settings-swatch");
                if (first_colour == null) first_colour = swatch;
                else swatch.set_group (first_colour);
                var icon = new Gtk.DrawingArea ();
                icon.set_size_request (34, 34);
                icon.set_draw_func ((area, cr, width, height) => draw_drop (cr, width, height, rgba, swatch.active));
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
            if (values.contains ("TaskbarOpacity") || values.contains ("TaskbarTint") || values.contains ("WindowChrome")) {
                section ("Glass");
                if (values.contains ("TaskbarOpacity")) taskbar_opacity ();
                if (values.contains ("GlassBlur")) glass_blur ();
                if (values.contains ("TaskbarTint")) taskbar_tint ();
                if (values.contains ("WindowChrome")) window_chrome ();
            }
            if (sample || values.contains ("UiFontSize")) {
                section ("Fonts");
                installed_choice ("UiFont", "Interface font");
                add_choice ("UiFontSize", "Text size", {"11 px", "12 px", "13 px", "14 px", "15 px", "16 px", "18 px", "20 px"},
                            {"11", "12", "13", "14", "15", "16", "18", "20"});
                section ("Other programs");
                add_toggle ("StyleOtherApps", "Apply Crimson Banner styling to GTK and Qt programs",
                            "Off leaves other programs with the themes chosen in them.");
                var parent_box = group;
                group = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
                parent_box.append (group);
                other_controls = group;
                group.sensitive = values.lookup ("StyleOtherApps") == "true";
                installed_choice ("GtkTheme", "GTK theme");
                installed_choice ("IconTheme", "Icon theme");
                add_choice ("QtStyle", "Qt programs", {"Follow GTK", "Use qt6ct", "Leave unchanged"}, {"gtk", "qt6ct", "off"});
                section ("Desktop");
                settings_utility ("Choose a wallpaper…", "wallpaper");
                settings_utility ("Show the welcome tour", "welcome");
            }
            break;
        case "Accessibility":
            section ("Text and controls");
            add_choice ("UiScale", "Desktop scale", {"100%", "125%", "150%", "175%", "200%"},
                        {"1", "1.25", "1.5", "1.75", "2"},
                        "Makes everything bigger, from the next sign-in.");
            section ("Visibility and motion");
            add_toggle ("HighContrast", "Use high contrast", "Strong edges, with no glass or shadows.");
            add_toggle ("ReduceMotion", "Reduce motion on the desktop", "Windows and panels appear without sliding or fading.");
            if (values.contains ("LargeCursor")) {
                add_toggle ("LargeCursor", "Use a large mouse pointer");
                section ("Hearing");
                add_toggle ("Sounds", "Play system sounds");
                var test = Crimson.pill ("Preview notification sound");
                test.clicked.connect (() => preview_sound.begin ("notify"));
                settings_key (group, test);
                section ("Keyboard and screen reader");
                if (values.lookup ("ScreenReaderInstalled") == "true")
                    add_toggle ("ScreenReaderOn", "Read the screen aloud with Orca", "Super+Alt+S turns it on and off anywhere.");
                else group.append (Crimson.muted ("Install Orca to enable the screen reader."));
                string unavailable = values.lookup ("KeyboardUnavailable") ?? "";
                if (unavailable == "") settings_utility ("Show the on-screen keyboard", "keyboard");
                else group.append (Crimson.muted (unavailable));
                if (values.contains ("OnScreenKeyboardAuto"))
                    add_toggle ("OnScreenKeyboardAuto", "Show the on-screen keyboard when I choose a text box");
                settings_utility ("Show keyboard shortcuts", "shortcuts");
            }
            break;
        case "Taskbar":
            if (values.contains ("TaskbarPosition")) {
                section ("Taskbar position");
                taskbar_position ();
            }
            section ("What it shows");
            add_toggle ("TaskbarLabels", "Show window titles next to taskbar icons", "Off shows icons only, so more fit.");
            add_toggle ("TaskbarPreviews", "Show window previews when I point at a taskbar button");
            add_toggle ("TaskViewButton", "Show Task View next to Start", "Super+Tab opens it either way.");
            if (values.contains ("VoiceAssistantButton")) add_toggle ("VoiceAssistantButton", "Show Voice Assistant on the taskbar");
            if (values.contains ("VoiceWakeWord"))
                add_toggle ("VoiceWakeWord", "Listen for Voice Assistant’s wake word", "Keeps the microphone on while you’re signed in, and the taskbar’s microphone lit. Choose the word in Models, under Voice setup.");
            if (values.contains ("StartBanner")) {
                add_toggle ("StartBanner", "Show the banner on the Start button");
                add_toggle ("PeekDesktop", "Peek at the desktop when I point at Show desktop", "Windows turn clear until the pointer moves away.");
            }
            section ("Which windows it lists");
            add_toggle ("TaskbarAllDesktops", "Show windows from every desktop on the taskbar", "Off lists only the desktop you’re on.");
            if (values.contains ("TaskbarAllScreens")) add_toggle ("TaskbarAllScreens", "Show windows from every screen on each screen's taskbar", "Off lists only the windows on that screen.");
            if (values.contains ("StartBanner")) pinned_apps ();
            break;
        case "Windows & desktops":
            section ("Arranging windows");
            add_toggle ("SnapAssist", "Suggest another window when I snap a window", "Fills the other half of the screen with one click.");
            if (values.contains ("StartBanner")) {
                add_toggle ("WindowShadows", "Draw shadows under windows after the next sign-in", "Turn off on a slow graphics card.");
                section ("Switching between them");
                if (values.contains ("AltTabStyle"))
                    add_choice ("AltTabStyle", "Alt+Tab shows windows as", {"A row", "A stack"}, {"standard", "stack"});
                add_toggle ("AltTabAllDesktops", "Include windows from all desktops in Alt+Tab", "Off keeps to the desktop you’re on.");
                settings_utility ("Open Task View", "task-view");
                section ("Session options");
                add_toggle ("WaylandApps", "Run other programs natively on Wayland", "Sharper on scaled screens. Applies when Crimson Banner next starts.");
            }
            break;
        case "Notifications":
            section ("Pop-ups");
            add_toggle ("DoNotDisturb", "Keep notifications in the centre without showing pop-ups", "Do not disturb. They wait in the sidebar until you open it.");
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
            string[] keys = {"PongBest", "PongAiWins", "BlocksBest", "BreakerBest", "GemsBest", "MahjonggWins"};
            string[] labels = {"Ping Pong · Best solo rally", "Ping Pong · Wins against the computer",
                               "Blocks · Best score", "Brick Breaker · Best score", "Gems · Best score", "Mahjongg · Boards cleared"};
            for (int i = 0; i < keys.length; i++) {
                var score = new Gtk.Label (Games.grouped (scores == null ? 0 : scores.number (keys[i])));
                score.add_css_class ("numeric");
                group.append (settings_labelled_row (labels[i], score));
            }
            var reset = Crimson.pill ("Reset scores…");
            reset.halign = Gtk.Align.START;
            reset.sensitive = !sample;
            reset.clicked.connect (() => reset_scores.begin ());
            settings_key (group, reset);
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
            group.append (new AudioControls (true, sample));
            section ("Microphone");
            group.append (new AudioControls (false, sample));
            if (shell_available || sample) {
                section ("Desktop sounds");
                add_toggle ("Sounds", "Play system sounds");
                if (values.contains ("SoundTheme")) build_sound_themes ();
            }
            break;
        }
    }

    private void pinned_apps () {
        section ("Pinned apps");
        var pins = new GLib.List<string> ();
        values.foreach ((key, value) => { if (key.has_prefix ("TaskbarPin.")) pins.append (key); });
        pins.sort_with_data ((a, b) => strcmp (values.lookup ("TaskbarPinLabel." + a.substring ("TaskbarPin.".length)),
                                    values.lookup ("TaskbarPinLabel." + b.substring ("TaskbarPin.".length))));
        var expander = new Gtk.Expander ("Choose pinned apps");
        var pin_list = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        pin_list.margin_start = 22;
        pin_list.margin_top = 12;
        expander.child = pin_list;
        group.append (expander);
        group = pin_list;
        foreach (var key in pins) add_toggle (key, values.lookup ("TaskbarPinLabel." + key.substring ("TaskbarPin.".length)));
    }

    private async void reset_scores () {
        if ((yield Crimson.ask (this, "Reset game scores?", "Clear the scores on this computer?",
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
            var button = Crimson.pill (names[i]);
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

    private async void install_cursor_theme () {
        if (sample || busy) return;
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Install cursor theme";
        var types = new Gtk.FileFilter ();
        types.name = "Cursor theme archives";
        foreach (var suffix in new string[] {"zip", "tar", "tar.gz", "tgz", "tar.xz", "tar.bz2"})
            types.add_suffix (suffix);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (types);
        chooser.filters = filters;
        string? path;
        try {
            var file = yield chooser.open (this, null);
            path = file.get_path ();
        } catch (Error e) { return; }
        if (path == null) {
            status.label = "Choose an archive stored on this computer.";
            return;
        }
        if (busy) return;
        busy = true;
        preferences.sensitive = false;
        pages.sensitive = false;
        status.label = "Installing cursor theme…";
        try {
            var process = new Subprocess (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE,
                                          "crimson-install-cursor", path);
            string output, errors;
            yield process.communicate_utf8_async (null, null, out output, out errors);
            if (process.get_successful ()) {
                look_options = {};
                built_from = "";
                busy = false;
                yield refresh ();
                if (shell_available)
                    status.label = "Installed %s. Select it under Pointer theme.".printf (output.strip ());
                return;
            }
            status.label = errors.strip () == "" ? "Couldn’t install this cursor theme." : errors.strip ();
        } catch (Error e) {
            status.label = "Couldn’t install the cursor theme. " + e.message;
        }
        preferences.sensitive = pages.sensitive = true;
        busy = false;
    }

    private void installed_choice (string key, string label) {
        string[] names = {key == "CursorTheme" ? "Aero Glass (default)" : "System default"};
        string[] options = {""};
        string current = values.lookup (key) ?? "";
        foreach (var item in look_options) {
            var pair = item.split ("\t", 2);
            if (pair.length == 2 && pair[0] == key) {
                if (key == "CursorTheme" && pair[1] == "AeroGlass") continue;
                names += pair[1];
                options += pair[1];
            }
        }
        if (!(current in options)) { names += current; options += current; }
        add_choice (key, label, names, options);
    }

    private void settings_utility (string label, string id) {
        var button = Crimson.pill (label);
        button.halign = Gtk.Align.START;
        button.sensitive = !sample;
        button.clicked.connect (() => open_utility.begin (id));
        settings_key (group, button);
    }

    private async void open_utility (string id) {
        try { yield request ("OpenSettingsUtility", new Variant ("(s)", id), "()"); }
        catch (Error e) { status.label = "Couldn’t open the program. " + e.message; }
    }

    private void add_tool (string label, string id) {
        var button = Crimson.pill (label);
        button.halign = Gtk.Align.START;
        button.clicked.connect (() => launch_tool.begin (id, label));
        settings_key (group, button);
    }

    private async void launch_tool (string id, string label) {
        try {
            string[] paths = {};
            yield request ("OpenApp", new Variant.tuple ({ new Variant.string (id), new Variant.strv (paths) }), "()");
        } catch (Error e) { status.label = "Couldn’t open %s. Check the desktop connection.".printf (label); }
    }

    private void apply_accessibility () {
        Gtk.Settings.get_default ().gtk_enable_animations = values.lookup ("ReduceMotion") != "true";
        Crimson.Theme.set_high_contrast (values.lookup ("HighContrast") == "true");
    }

    /// A colour swatch as a drop of glossy enamel (the accents, the taskbar's tints): a shine across the top and a darker
    /// rim underneath; the chosen one wears a ring of itself, a little apart, and a tick.
    private static void draw_drop (Cairo.Context cr, int width, int height, Gdk.RGBA rgba, bool chosen) {
        if (chosen) {
            Gdk.cairo_set_source_rgba (cr, rgba);
            cr.set_line_width (2);
            cr.arc (width / 2.0, height / 2.0, 16, 0, 2 * Math.PI);
            cr.stroke ();
        }
        cr.arc (width / 2.0, height / 2.0, 12, 0, 2 * Math.PI);
        Gdk.cairo_set_source_rgba (cr, rgba);
        cr.fill_preserve ();
        var shade = new Cairo.Pattern.linear (0, height / 2.0 - 12, 0, height / 2.0 + 12);
        shade.add_color_stop_rgba (0, 1, 1, 1, 0.0);
        shade.add_color_stop_rgba (0.55, 1, 1, 1, 0.0);
        shade.add_color_stop_rgba (1, 0, 0, 0, 0.28);
        cr.set_source (shade);
        cr.fill ();
        var shine = new Cairo.Pattern.radial (width / 2.0, height / 2.0 - 7, 1, width / 2.0, height / 2.0 - 5, 9);
        shine.add_color_stop_rgba (0, 1, 1, 1, 0.65);
        shine.add_color_stop_rgba (1, 1, 1, 1, 0.0);
        cr.set_source (shine);
        cr.arc (width / 2.0, height / 2.0, 12, 0, 2 * Math.PI);
        cr.fill ();
        if (chosen) {
            cr.set_source_rgb (1, 1, 1);
            cr.set_line_width (2);
            cr.move_to (width / 2.0 - 5, height / 2.0);
            cr.rel_line_to (3, 3);
            cr.rel_line_to (7, -7);
            cr.stroke ();
        }
    }

    /// A slider for the glass, in percent. Saved a moment after it stops, so dragging doesn't send every step; the desktop
    /// follows as it's saved.
    private delegate void LevelFunc (int percent);

    private void glass_level (string key, string label, int least, int normal, owned LevelFunc? moved = null) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var text = new Gtk.Label (label);
        text.xalign = 0;
        row.append (text);
        var level = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, least, 100, 5);
        level.hexpand = true;
        level.draw_value = false;
        level.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        level.set_value (int.parse (values.lookup (key) ?? normal.to_string ()).clamp (least, 100));
        row.append (level);
        var percent = new Gtk.Label ("%d%%".printf ((int) level.get_value ()));
        percent.width_chars = 5;
        percent.xalign = 1;
        row.append (percent);
        uint later = 0;
        level.value_changed.connect (() => {
            int v = ((int) Math.round (level.get_value () / 5.0)) * 5;
            percent.label = "%d%%".printf (v);
            if (moved != null) moved (v);
            if (later != 0) Source.remove (later);
            later = Timeout.add (350, () => {
                later = 0;
                if (values.lookup (key) != v.to_string ()) change.begin (key, v.to_string ());
                return Source.REMOVE;
            });
        });
        level.destroy.connect (() => { if (later != 0) { Source.remove (later); later = 0; } });
        group.append (row);
    }

    /// How solid the taskbar's smoked glass is, from 30% (the faintest that keeps its labels readable) to 100%.
    private void taskbar_opacity () {
        // with glass title bars there, they share it (window_chrome)
        bool shared = values.contains ("WindowChrome");
        glass_percent = int.parse (values.lookup ("TaskbarOpacity") ?? "60").clamp (30, 100);
        glass_level ("TaskbarOpacity", shared ? "Glass opacity" : "Taskbar opacity", 30, 60, (v) => {
            // the glass title bars' preview follows the slider as it moves
            glass_percent = v;
            foreach (var screen in chrome_screens) screen.queue_draw ();
        });
        group.append (Crimson.muted (shared
            ? "For the taskbar and glass title bars. Lower lets more of the windows and wallpaper show through; windows you aren’t using are a little clearer, and high contrast always keeps them solid."
            : "The taskbar is smoked glass. Lower lets more of the windows and wallpaper show through; high contrast always keeps it solid."));
    }

    /// How soft what's behind the glass is, from 0% (clear) to 100%.
    private void glass_blur () {
        glass_level ("GlassBlur", "Glass blur", 0, 50);
        group.append (Crimson.muted ("Softens what shows through windows, the taskbar, Start and the sidebar. At 0% the glass is clear."));
    }

    /// The taskbar's tints: its own smoked glass, the accent, a few deep colours, and any colour at all (the last swatch,
    /// GTK's colour picker). Each swatch shows the colour as the taskbar will be drawn: a pale choice is deepened in its
    /// own hue so the white labels keep 4.5:1 (Crimson.Theme.taskbar_tint), and the note under them says so. The change
    /// applies at once, and the position tiles above take the tint too.
    private const string[] TINTS = { "Smoked glass\t", "Accent colour\taccent", "Crimson\t#7A0C1E", "Navy\t#14294B",
                                     "Forest\t#1E4A2C", "Plum\t#4A1D4E", "Bronze\t#5A3A1C", "Slate\t#2C3742" };
    private Gtk.DrawingArea[] edge_screens = {};
    private Gtk.DrawingArea[] chrome_screens = {};
    /// The glass's opacity as the slider has it (TaskbarOpacity), for the glass title bars' preview.
    private int glass_percent = 60;
    private delegate void RedrawFunc ();

    private string tint_now () {
        var t = values.lookup ("TaskbarTint") ?? "";
        return Crimson.Theme.is_taskbar_tint (t) ? t : "";
    }

    private Gdk.RGBA tint_shown (string tint) {
        var c = Gdk.RGBA ();
        c.parse (Crimson.Theme.taskbar_tint_hex (tint, values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT));
        return c;
    }

    private void taskbar_tint () {
        // "glass tint": glass title bars take it too (window_chrome)
        var text = new Gtk.Label (values.contains ("WindowChrome") ? "Glass tint" : "Taskbar tint");
        text.xalign = 0;
        group.append (text);
        var palette = new Gtk.FlowBox ();
        palette.selection_mode = Gtk.SelectionMode.NONE;
        palette.homogeneous = true;
        palette.max_children_per_line = TINTS.length + 1;
        palette.min_children_per_line = 5;
        palette.column_spacing = 2;
        palette.update_property (Gtk.AccessibleProperty.LABEL, text.label, -1);
        var note = Crimson.muted ("");
        string now = tint_now ();
        bool preset = false;
        foreach (var entry in TINTS) if (entry.split ("\t")[1].ascii_casecmp (now) == 0) preset = true;
        // the colour the custom swatch holds: the chosen one when it isn't one of the presets
        string custom = preset ? "" : now;
        bool quiet = false;
        Gtk.ToggleButton? first = null;
        Gtk.ToggleButton[] presets = {};

        // the note under the swatches, and the tiles above in the new tint
        Gtk.Widget[] drops = {};
        RedrawFunc redraw = () => {
            foreach (var d in drops) d.queue_draw ();
            foreach (var screen in edge_screens) screen.queue_draw ();
            foreach (var screen in chrome_screens) screen.queue_draw ();
            var t = tint_now ();
            var shown = Crimson.Theme.taskbar_tint_hex (t, values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            string asked = t == "accent" ? (values.lookup ("Accent") ?? "").up () : t.up ();
            note.label = t != "" && shown != asked
                ? "Drawn as %s, a deeper shade, so the taskbar’s labels stay readable.".printf (shown)
                : values.contains ("WindowChrome")
                    ? "Tints the taskbar and glass title bars. The last swatch picks any colour; pale colours are drawn deeper so labels stay readable, and high contrast keeps them black."
                    : "The last swatch picks any colour. Pale colours are drawn deeper so the labels stay readable; high contrast keeps the taskbar black.";
        };

        foreach (var entry in TINTS) {
            var parts = entry.split ("\t", 2);
            string name = parts[0], tint = parts[1];
            var swatch = new Gtk.ToggleButton ();
            swatch.add_css_class ("settings-swatch");
            if (first == null) first = swatch;
            else swatch.set_group (first);
            var icon = new Gtk.DrawingArea ();
            icon.set_size_request (34, 34);
            icon.set_draw_func ((area, cr, width, height) => draw_drop (cr, width, height, tint_shown (tint), swatch.active));
            drops += icon;
            swatch.child = icon;
            swatch.tooltip_text = name;
            swatch.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
            swatch.active = tint.ascii_casecmp (now) == 0;
            presets += swatch;
            swatch.toggled.connect (() => {
                icon.queue_draw ();
                if (!swatch.active || quiet) return;
                change.begin ("TaskbarTint", tint, (o, res) => { change.end (res); redraw (); });
            });
            palette.insert (swatch, -1);
        }

        // any colour: a key, not one of the group, that opens GTK's colour picker. It shows the colour wheel's hues
        // round a drop of the colour chosen with it, ringed and ticked while that colour is the tint.
        var any = new Gtk.Button ();
        any.add_css_class ("settings-swatch");
        var wheel = new Gtk.DrawingArea ();
        wheel.set_size_request (34, 34);
        wheel.set_draw_func ((area, cr, width, height) => {
            bool chosen = custom != "" && tint_now ().ascii_casecmp (custom) == 0;
            if (custom != "") draw_drop (cr, width, height, tint_shown (custom), chosen);
            if (chosen) return;
            double cx = width / 2.0, cy = height / 2.0;
            const int STEPS = 12;
            for (int i = 0; i < STEPS; i++) {
                float r, g, b;
                Gtk.hsv_to_rgb ((float) i / STEPS, 0.85f, 0.95f, out r, out g, out b);
                cr.set_source_rgb (r, g, b);
                cr.set_line_width (custom != "" ? 2 : 5);
                cr.arc (cx, cy, custom != "" ? 16 : 10, i * 2 * Math.PI / STEPS - Math.PI / 2,
                        (i + 1) * 2 * Math.PI / STEPS - Math.PI / 2 + 0.02);
                cr.stroke ();
            }
            if (custom == "") {
                // a plus: choose one
                cr.set_source_rgba (0.5, 0.5, 0.5, 0.9);
                cr.set_line_width (2);
                cr.move_to (cx - 4, cy);
                cr.rel_line_to (8, 0);
                cr.move_to (cx, cy - 4);
                cr.rel_line_to (0, 8);
                cr.stroke ();
            }
        });
        drops += wheel;
        any.child = wheel;
        any.tooltip_text = custom != "" ? "Custom colour (%s)…".printf (custom) : "Custom colour…";
        any.update_property (Gtk.AccessibleProperty.LABEL, "Custom colour", Gtk.AccessibleProperty.HAS_POPUP, true, -1);
        any.clicked.connect (() => {
            var dialog = new Gtk.ColorDialog ();
            dialog.title = text.label;
            dialog.with_alpha = false;
            var start = Gdk.RGBA ();
            if (!start.parse (custom != "" ? custom : "#2C3742")) start.parse (Crimson.Theme.TASKBAR_SMOKE);
            dialog.choose_rgba.begin (this, start, null, (o, res) => {
                Gdk.RGBA picked;
                try { picked = dialog.choose_rgba.end (res); } catch (Error e) { return; }   // dismissed: no change
                custom = "#%02X%02X%02X".printf ((int) (picked.red * 255 + 0.5), (int) (picked.green * 255 + 0.5),
                                                 (int) (picked.blue * 255 + 0.5));
                any.tooltip_text = "Custom colour (%s)…".printf (custom);
                // none of the presets is the tint now (a grouped toggle may be turned off from code, not by a click)
                quiet = true;
                foreach (var key in presets) key.active = false;
                quiet = false;
                change.begin ("TaskbarTint", custom, (o2, res2) => { change.end (res2); redraw (); });
            });
        });
        palette.insert (any, -1);
        group.append (palette);
        group.append (note);
        redraw ();
    }

    /// What window title bars are made of: brushed metal (the theme's, dark or light) or glass in the glass tint, as
    /// redstar-comp draws them (compositor/titlebar.c). Two small windows over the wallpaper, one in each; the glass one
    /// is drawn in the tint chosen above and follows it. The change applies at once.
    private void window_chrome () {
        group.append (new Gtk.Label ("Window title bars") { xalign = 0 });
        string[] kinds = { "metal", "glass" };
        string[] names = { "Brushed metal", "Glass" };
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.homogeneous = true;
        Gtk.ToggleButton? first = null;
        string now = values.lookup ("WindowChrome") == "glass" ? "glass" : "metal";
        for (int i = 0; i < kinds.length; i++) {
            string kind = kinds[i];
            var button = new Gtk.ToggleButton ();
            if (first == null) first = button;
            else button.set_group (first);
            var tile = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var screen = new Gtk.DrawingArea ();
            screen.add_css_class ("settings-edge");
            screen.set_content_height (58);
            screen.hexpand = true;
            screen.set_draw_func ((area, cr, w, h) => draw_window_on (cr, w, h, kind == "glass", tint_shown (tint_now ()),
                                                                     values.lookup ("Theme") == "Light", glass_percent / 100.0));
            chrome_screens += screen;
            tile.append (screen);
            var caption = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
            caption.halign = Gtk.Align.CENTER;
            var tick = new Gtk.Image.from_icon_name ("object-select-symbolic");
            caption.append (tick);
            caption.append (new Gtk.Label (names[i]));
            tile.append (caption);
            button.add_css_class ("settings-theme");
            button.child = tile;
            button.tooltip_text = "%s title bars".printf (names[i]);
            button.update_property (Gtk.AccessibleProperty.LABEL, "%s title bars".printf (names[i]), -1);
            button.active = now == kind;
            tick.visible = button.active;
            button.toggled.connect (() => {
                tick.visible = button.active;
                if (button.active && values.lookup ("WindowChrome") != kind) change.begin ("WindowChrome", kind);
            });
            row.append (button);
        }
        group.append (row);
    }

    /// A small window on a small screen: its title bar of brushed metal (the theme's), or a pane of glass in `tint` round
    /// the whole window, as opaque as `opacity`, with a reflection across it and the wallpaper showing through; the red star, and three keys (on
    /// glass one strip hanging from the top, Close wider and red), over a plain window body.
    private static void draw_window_on (Cairo.Context cr, int w, int h, bool glass, Gdk.RGBA tint, bool light, double opacity) {
        double x = w * 0.14, y = 9, ww = w * 0.72, bar = 15, wh = h - y + 4;
        // the window's shadow, then its body
        cr.set_source_rgba (0, 0, 0, 0.35);
        cr.rectangle (x + 1, y + 2, ww, wh);
        cr.fill ();
        if (glass) {
            // the glass's sides and foot, as thick as a pane
            cr.set_source_rgba (tint.red, tint.green, tint.blue, opacity);
            cr.rectangle (x, y + bar, ww, wh - bar);
            cr.fill ();
        }
        double side = glass ? 3 : 0;
        if (light) cr.set_source_rgb (0.96, 0.96, 0.97);
        else cr.set_source_rgb (0.13, 0.13, 0.15);
        cr.rectangle (x + side, y + bar, ww - 2 * side, wh - bar);
        cr.fill ();
        // the bar, its top corners rounded
        double r = 3;
        cr.new_sub_path ();
        cr.move_to (x, y + bar);
        cr.line_to (x, y + r);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.line_to (x + ww - r, y);
        cr.arc (x + ww - r, y + r, r, -Math.PI / 2, 0);
        cr.line_to (x + ww, y + bar);
        cr.close_path ();
        if (glass) {
            cr.set_source_rgba (tint.red, tint.green, tint.blue, opacity);
            cr.fill_preserve ();
            var sheen = new Cairo.Pattern.linear (0, y, 0, y + bar);
            sheen.add_color_stop_rgba (0, 1, 1, 1, 0.22);
            sheen.add_color_stop_rgba (0.5, 1, 1, 1, 0.03);
            sheen.add_color_stop_rgba (1, 0, 0, 0, 0.15);
            cr.set_source (sheen);
            cr.fill ();
            // the reflection: one band, leaning
            cr.save ();
            cr.rectangle (x, y, ww, bar);
            cr.clip ();
            cr.set_source_rgba (1, 1, 1, 0.10);
            cr.move_to (x + ww * 0.22 + bar, y);
            cr.rel_line_to (8, 0);
            cr.line_to (x + ww * 0.22 + 8, y + bar);
            cr.rel_line_to (-8, 0);
            cr.close_path ();
            cr.fill ();
            cr.restore ();
        } else {
            var metal = new Cairo.Pattern.linear (0, y, 0, y + bar);
            if (light) { metal.add_color_stop_rgb (0, 0.98, 0.98, 0.99); metal.add_color_stop_rgb (1, 0.84, 0.84, 0.86); }
            else { metal.add_color_stop_rgb (0, 0.22, 0.22, 0.24); metal.add_color_stop_rgb (1, 0.12, 0.12, 0.13); }
            cr.set_source (metal);
            cr.fill ();
        }
        // metal: the accent rule along its top and three keys; glass: the strip of keys, Close red
        Gdk.cairo_set_source_rgba (cr, Crimson.Theme.accent_rgba ());
        if (!glass) {
            cr.rectangle (x + r, y, ww - 2 * r, 1);
            cr.fill ();
        }
        cr.arc (x + 7, y + bar / 2 + 0.5, 2.5, 0, 2 * Math.PI);
        cr.fill ();
        bool white = !light;
        if (glass) {
            double sx = x + ww - 3 - 26;
            cr.set_source_rgba (0, 0, 0, 0.55);
            cr.rectangle (sx - 0.5, y, 27, 7.5);
            cr.fill ();
            cr.set_source_rgba (1, 1, 1, 0.30);
            cr.rectangle (sx, y, 14, 7);
            cr.fill ();
            cr.set_source_rgb (0.78, 0.12, 0.12);
            cr.rectangle (sx + 14, y, 12, 7);
            cr.fill ();
            cr.set_source_rgba (1, 1, 1, 0.35);
            cr.rectangle (sx, y, 26, 3);
            cr.fill ();
        } else {
            cr.set_source_rgba (white ? 1 : 0, white ? 1 : 0, white ? 1 : 0, 0.28);
            for (int k = 0; k < 3; k++) {
                cr.rectangle (x + ww - 10 - k * 9, y + 4, 7, 7);
                cr.fill ();
            }
        }
        // the title: on glass, dark letters on a white glow
        if (glass) {
            cr.set_source_rgba (1, 1, 1, 0.45);
            cr.rectangle (x + 12.5, y + bar / 2 - 2, ww * 0.22 + 3, 5);
            cr.fill ();
            cr.set_source_rgba (0.05, 0.05, 0.06, 0.85);
        } else cr.set_source_rgba (white ? 1 : 0, white ? 1 : 0, white ? 1 : 0, 0.75);
        cr.rectangle (x + 14, y + bar / 2 - 0.5, ww * 0.22, 2);
        cr.fill ();
    }

    /// Which edge of the screen the taskbar runs along: four small screens, each with the taskbar on its edge and
    /// Start's banner at its end, as the Theme tiles show the themes. The change applies at once.
    private void taskbar_position () {
        string[] edges = { "bottom", "top", "left", "right" };
        string[] names = { "Bottom", "Top", "Left", "Right" };
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.homogeneous = true;
        Gtk.ToggleButton? first = null;
        string now = (values.lookup ("TaskbarPosition") ?? "bottom").down ();
        for (int i = 0; i < edges.length; i++) {
            string edge = edges[i];
            var button = new Gtk.ToggleButton ();
            if (first == null) first = button;
            else button.set_group (first);
            var tile = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var screen = new Gtk.DrawingArea ();
            screen.add_css_class ("settings-edge");
            screen.set_content_height (58);
            screen.hexpand = true;
            screen.set_draw_func ((area, cr, w, h) => draw_taskbar_on (cr, w, h, edge, tint_shown (tint_now ())));
            edge_screens += screen;
            tile.append (screen);
            var caption = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
            caption.halign = Gtk.Align.CENTER;
            var tick = new Gtk.Image.from_icon_name ("object-select-symbolic");
            caption.append (tick);
            caption.append (new Gtk.Label (names[i]));
            tile.append (caption);
            button.add_css_class ("settings-theme");
            button.child = tile;
            button.tooltip_text = "Taskbar at the %s".printf (edge);
            button.update_property (Gtk.AccessibleProperty.LABEL, "Taskbar at the %s".printf (edge), -1);
            button.active = now == edge;
            tick.visible = button.active;
            button.toggled.connect (() => {
                tick.visible = button.active;
                if (button.active) change.begin ("TaskbarPosition", edge);
            });
            row.append (button);
        }
        group.append (row);
    }

    /// A small screen's taskbar: the desktop's dark band along `edge`, a hairline on its inner side, Start's crimson
    /// banner hanging from its first end and a few buttons after it. The screen itself is the tile's wallpaper.
    internal static void draw_taskbar_on (Cairo.Context cr, int w, int h, string edge, Gdk.RGBA tint) {
        const double DEPTH = 9;
        bool vertical = edge == "left" || edge == "right";
        double bx = edge == "right" ? w - DEPTH : 0, by = edge == "bottom" ? h - DEPTH : 0;
        double bw = vertical ? DEPTH : w, bh = vertical ? h : DEPTH;
        // the screen's corners are rounded (5 px, as the tile): the band is clipped to them
        double r = 5;
        cr.new_sub_path ();
        cr.arc (w - r, r, r, -Math.PI / 2, 0);
        cr.arc (w - r, h - r, r, 0, Math.PI / 2);
        cr.arc (r, h - r, r, Math.PI / 2, Math.PI);
        cr.arc (r, r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
        cr.clip ();
        cr.set_source_rgba (tint.red, tint.green, tint.blue, 0.92);
        cr.rectangle (bx, by, bw, bh);
        cr.fill ();
        cr.set_source_rgba (1, 1, 1, 0.18);
        switch (edge) {
            case "top": cr.rectangle (0, DEPTH - 1, w, 1); break;
            case "left": cr.rectangle (DEPTH - 1, 0, 1, h); break;
            case "right": cr.rectangle (w - DEPTH, 0, 1, h); break;
            default: cr.rectangle (0, h - DEPTH, w, 1); break;
        }
        cr.fill ();
        // Start: the banner always hangs straight down from its rod, whichever edge the taskbar is on
        double sx = vertical ? bx + DEPTH / 2 : 6, sy = vertical ? 2 : by;
        cr.set_source_rgb (0x55 / 255.0, 0x55 / 255.0, 0x5E / 255.0);
        cr.rectangle (sx - 3.5, sy, 7, 1);
        cr.fill ();
        cr.set_source_rgb (0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0);
        cr.move_to (sx - 2.5, sy + 0.5);
        cr.line_to (sx + 2.5, sy + 0.5);
        cr.line_to (sx + 2.5, sy + 7.5);
        cr.line_to (sx, sy + 6);
        cr.line_to (sx - 2.5, sy + 7.5);
        cr.close_path ();
        cr.fill ();
        // three buttons after it, and the clock at the far end
        cr.set_source_rgba (1, 1, 1, 0.55);
        for (int k = 0; k < 3; k++) {
            double at = 15 + k * 7;
            if (vertical) cr.rectangle (bx + DEPTH / 2 - 2, at, 4, 4);
            else cr.rectangle (at, by + DEPTH / 2 - 2, 4, 4);
        }
        if (vertical) cr.rectangle (bx + DEPTH / 2 - 2.5, h - 8, 5, 3);
        else cr.rectangle (w - 14, by + DEPTH / 2 - 1.5, 9, 3);
        cr.fill ();
    }

    private void add_choice (string key, string label, string[] names, string[] options, string detail = "") {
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
        group.append (settings_labelled_row (label, dropdown, detail));
    }

    // A setting that's on or off: its words, and a switch at the end of the row, as on every other page.
    private void add_toggle (string key, string label, string detail = "") {
        var control = new Gtk.Switch ();
        control.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        control.active = values.lookup (key) == "true";
        control.notify["active"].connect (() => change.begin (key, control.active ? "true" : "false"));
        group.append (settings_labelled_row (label, control, detail));
    }

    private async void change (string key, string value) {
        if (busy) { waiting += key + "\n" + value; return; }
        busy = true;
        var previous = get_focus ();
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
            if (previous != null && previous.is_ancestor (preferences) && get_focus () == null)
                previous.grab_focus ();
        } catch (Error e) {
            busy = false;
            built_from = "";              // rebuild, so the control goes back to the setting it has
            yield refresh ();
            status.label = "Couldn’t save the change. Check the desktop connection and try again.";
            return;
        }
        busy = false;
        run_waiting ();
    }

    private void show_pages () {
        clear_box (pages);
        if (directory.length == 0) return;
        string query = search.text.strip ();
        int matches = 0;
        string category = "";
        foreach (var match in Crimson.SettingsIndex.pages (query)) {
            if (!(match.page in directory)) continue;
            if (query == "" && directory.length > 1 && category_for (match.page) != category) {
                category = category_for (match.page);
                pages.append (Crimson.kicker (category));
            }
            add_page_button (match.page);
            matches++;
        }
        bool first = true;
        foreach (var match in Crimson.SettingsIndex.settings (query)) {
            if (!(match.page in directory)) continue;
            if (first) pages.append (Crimson.kicker ("Single settings"));
            first = false;
            add_setting_button (match);
            matches++;
        }
        if (matches == 0) pages.append (Crimson.muted ("No settings match your search."));
        else if (query == "") Idle.add (() => { reveal_page (); return Source.REMOVE; });
    }

    // One setting the search found: it opens its page there.
    private void add_setting_button (Crimson.SettingsIndex.Match match) {
        var button = Crimson.nav (match.setting);
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var label = new Gtk.Label (match.setting);
        label.xalign = 0;
        label.wrap = true;
        text.append (label);
        var page = Crimson.muted (match.page);
        page.add_css_class ("caption");
        text.append (page);
        button.child = text;
        button.update_property (Gtk.AccessibleProperty.LABEL, "%s, %s".printf (match.setting, match.page), -1);
        button.clicked.connect (() => {
            selected = match.page;
            status.label = "";
            for (var item = pages.get_first_child (); item != null; item = item.get_next_sibling ()) {
                var other = item.get_data<string> ("page");
                if (other != null) mark_page (item, other == selected);
            }
            show_section ();
            seek (match.setting);
        });
        pages.append (button);
    }

    // The sidebar scrolled so the page that's open is in it.
    private void reveal_page () {
        for (var item = pages.get_first_child (); item != null; item = item.get_next_sibling ())
            if (item.has_css_class ("on")) bring_into (nav_scroll, item, false);
    }

    private static bool bring_into (Gtk.ScrolledWindow scroll, Gtk.Widget item, bool top) {
        var viewport = scroll.child as Gtk.Viewport;
        var content = viewport != null ? viewport.child : scroll.child;
        Graphene.Rect at;
        if (content == null || !item.get_mapped ()) return false;
        if (!item.compute_bounds (content, out at)) return false;
        var v = scroll.vadjustment;
        if (at.size.height <= 0 || v.page_size <= 0) return false;
        double y = at.origin.y;
        if (y < v.value || y + at.size.height > v.value + v.page_size || top)
            v.value = (y - v.page_size / 3).clamp (0, double.max (0, v.upper - v.page_size));
        return true;
    }

    private string seeking = "";
    private uint seek_timer = 0;

    // Shows one setting on the page: scrolled to, marked for a moment, with the keyboard on its control. Some pages
    // ask the system what they show, so it's looked for until it's there, for three seconds.
    private void seek (string label) {
        seeking = label;
        if (seek_timer != 0) Source.remove (seek_timer);
        int tries = 0;
        seek_timer = Timeout.add (100, () => {
            var row = busy ? null : row_of (preferences, seeking);
            if (row != null && bring_into (detail_scroll, row, false)) {
                row.add_css_class ("settings-found");
                Timeout.add (2500, () => { row.remove_css_class ("settings-found"); return Source.REMOVE; });
                if (!(row is Gtk.Button && row.grab_focus ())) row.child_focus (Gtk.DirectionType.TAB_FORWARD);
            } else if (++tries < 30) return Source.CONTINUE;
            seek_timer = 0;
            return Source.REMOVE;
        });
    }

    // What a label on the page names: its row, its button, or what's under it.
    private static Gtk.Widget? row_of (Gtk.Widget from, string text) {
        for (var w = from.get_first_child (); w != null; w = w.get_next_sibling ()) {
            if (!w.get_mapped ()) continue;
            var label = w as Gtk.Label;
            if (label == null) {
                var inside = row_of (w, text);
                if (inside != null) return inside;
            } else if (label.label == text || (label.has_css_class ("kicker") && label.label == text.up ())) {
                var parent = label.get_parent ();
                var row = parent.get_parent ();
                if (row != null && row.has_css_class ("settings-row")) return row;
                var box = parent as Gtk.Box;
                return box != null && box.orientation == Gtk.Orientation.VERTICAL ? label.get_next_sibling () : parent;
            }
        }
        return null;
    }

    private static string category_for (string page) {
        switch (page) {
        case "Appearance": case "Wallpapers": case "Taskbar": case "Windows & desktops": case "Notifications": case "Tablet mode": case "Accessibility":
            return "Personalization";
        case "Wi-Fi & Network": case "VPN": case "Sound": case "Bluetooth": case "Mouse": case "Displays": case "Printers":
            return "Devices";
        case "Games": case "Default apps": case "Startup apps": case "Crimson Online":
            return "Applications";
        default: return "System";
        }
    }

    private static void mark_page (Gtk.Widget button, bool active) {
        if (active) button.add_css_class ("on"); else button.remove_css_class ("on");
        button.update_state (Gtk.AccessibleState.PRESSED,
            active ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
    }

    private void add_page_button (string page) {
        var button = Crimson.nav (page);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (new Gtk.Image.from_icon_name (icon_for (page)));
        var label = new Gtk.Label (page);
        label.xalign = 0;
        row.append (label);
        button.child = row;
        button.update_property (Gtk.AccessibleProperty.LABEL, page, -1);
        button.set_data<string> ("page", page);
        if (page in NATIVE_PAGES) mark_page (button, page == selected);
        button.clicked.connect (() => {
            if (page in NATIVE_PAGES) {
                for (var item = pages.get_first_child (); item != null; item = item.get_next_sibling ())
                    if (item.has_css_class ("on")) mark_page (item, false);
                mark_page (button, true);
                selected = page;
                status.label = "";
                show_section ();
                if (button.has_focus) preferences.child_focus (Gtk.DirectionType.TAB_FORWARD);
            } else if (page == "Wallpapers" && !sample) open_utility.begin ("wallpaper");
        });
        pages.append (button);
    }

    private static string icon_for (string page) {
        switch (page) {
        case "Appearance": return "applications-graphics-symbolic";
        case "Taskbar": return "user-desktop-symbolic";
        case "Windows & desktops": return "focus-windows-symbolic";
        case "Notifications": return "preferences-system-notifications-symbolic";
        case "Tablet mode": return "tablet-symbolic";
        case "Wallpapers": return "image-x-generic-symbolic";
        case "Wi-Fi & Network": return "network-wireless-symbolic";
        case "VPN": return "network-vpn-symbolic";
        case "Sound": return "audio-volume-high-symbolic";
        case "Bluetooth": return "bluetooth-active-symbolic";
        case "Mouse": return "input-mouse-symbolic";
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
        case "About": return "help-about-symbolic";
        case "Default apps": return "view-app-grid-symbolic";
        case "Startup apps": return "system-run-symbolic";
        case "Crimson Online": return "web-browser-symbolic";
        default: return "preferences-system-symbolic";
        }
    }
}
}

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args, (app, sample) => new Utility.SettingsWindow (app, sample));
}
