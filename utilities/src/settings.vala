// SPDX-License-Identifier: GPL-3.0-or-later
// Native Settings and direct access to the remaining actions in the shell's Settings window.
using Utility;

private class SettingsWindow : Gtk.ApplicationWindow, Utility.RouteOpener {
    private HashTable<string, string> settings = new HashTable<string, string> (str_hash, str_equal);
    private Gtk.Box page = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.ListBox navigation = new Gtk.ListBox ();
    private DBusConnection? bus;
    private bool sample;
    private bool ready;
    private bool updating;
    private bool advanced_opened;
    private enum Page { APPEARANCE, ACCESSIBILITY, DESKTOP, WALLPAPERS, SOUND, POWER, DATE_TIME, DEFAULT_APPS, STARTUP,
        GAMES, DIAGNOSTICS, REGION, NETWORK, BLUETOOTH, DISPLAYS, PRINTERS, USERS, ONLINE, ACCOUNT, UPDATES }
    private const string[] PAGES = { "Appearance", "Accessibility", "Desktop & Taskbar", "Wallpapers", "Sound",
        "Power & battery", "Date & time", "Default apps", "Startup apps", "Games", "Diagnostics", "Region & keyboard",
        "Wi-Fi & Network", "Bluetooth", "Displays", "Printers", "Users", "Crimson Online", "Account", "Software Updates" };
    private string[] accents = {};

    public SettingsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "System Settings", default_width: 960, default_height: 680);
        this.sample = sample;
        var outer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var title = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        title.margin_start = 20;
        title.margin_end = 20;
        title.margin_top = 16;
        title.margin_bottom = 16;
        var picture = new Gtk.Image.from_paintable (Utility.picture ("settings"));
        picture.pixel_size = 32;
        title.append (picture);
        var heading = new Gtk.Label ("System Settings");
        heading.add_css_class ("h2");
        heading.hexpand = true;
        heading.xalign = 0;
        title.append (heading);
        var refresh = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
        refresh.add_css_class ("flat");
        refresh.tooltip_text = "Refresh settings";
        refresh.update_property (Gtk.AccessibleProperty.LABEL, "Refresh settings", -1);
        refresh.clicked.connect (() => { load_settings (); show_page (); });
        title.append (refresh);
        outer.append (title);
        outer.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

        var content = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        content.vexpand = true;
        navigation.selection_mode = Gtk.SelectionMode.SINGLE;
        navigation.set_size_request (220, -1);
        foreach (string name in PAGES) {
            var row = new Gtk.ListBoxRow ();
            var label = new Gtk.Label (name);
            label.xalign = 0;
            label.margin_start = 16;
            label.margin_end = 16;
            label.margin_top = 12;
            label.margin_bottom = 12;
            row.child = label;
            navigation.append (row);
        }
        var nav_scroll = new Gtk.ScrolledWindow ();
        nav_scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        nav_scroll.child = navigation;
        content.append (nav_scroll);
        content.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hexpand = true;
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        page.margin_start = 28;
        page.margin_end = 28;
        page.margin_top = 24;
        page.margin_bottom = 24;
        page.hexpand = true;
        scroll.child = page;
        navigation.row_selected.connect (row => {
            if (!sample && row != null) {
                var selected = (Page) row.get_index ();
                if (selected == Page.POWER || selected == Page.ACCOUNT || selected == Page.DISPLAYS || selected == Page.UPDATES)
                    load_settings ();
            }
            show_page ();
            scroll.vadjustment.value = scroll.vadjustment.lower;
        });
        content.append (scroll);
        outer.append (content);
        status.xalign = 0;
        status.wrap = true;
        status.margin_start = 20;
        status.margin_end = 20;
        status.margin_top = 8;
        status.margin_bottom = 12;
        status.add_css_class ("caption");
        outer.append (status);
        child = outer;
        load_settings ();
        navigation.select_row (navigation.get_row_at_index (0));
        notify["is-active"].connect (() => {
            var selected = navigation.get_selected_row ();
            if (!sample && is_active && selected != null && ((Page) selected.get_index () == Page.WALLPAPERS || advanced_opened)) {
                advanced_opened = false;
                load_settings ();
                show_page ();
            }
        });
    }

    public void open_route (File request) {
        const string PREFIX = "crimson-settings:";
        var uri = request.get_uri ();
        if (!uri.has_prefix (PREFIX)) return;
        var name = Uri.unescape_string (uri.substring (PREFIX.length));
        for (int i = 0; i < PAGES.length; i++) {
            if (PAGES[i] != name) continue;
            var row = navigation.get_row_at_index (i);
            navigation.select_row (row);
            row.grab_focus ();
            navigation.add_tick_callback (() => {
                if (navigation.get_selected_row () != row) return Source.REMOVE;
                var viewport = navigation.get_parent () as Gtk.Viewport;
                if (viewport == null) return Source.REMOVE;
                var adjustment = viewport.vadjustment;
                Graphene.Rect bounds;
                if (!row.compute_bounds (navigation, out bounds) || adjustment.page_size == 0 || bounds.size.height <= 0)
                    return Source.CONTINUE;
                if (bounds.origin.y < adjustment.value || bounds.origin.y + bounds.size.height > adjustment.value + adjustment.page_size)
                    adjustment.value = bounds.origin.y;
                return Source.REMOVE;
            });
            return;
        }
    }

    private void load_settings () {
        settings.remove_all ();
        ready = false;
        accents = {};
        if (sample) {
            settings.insert ("Theme", "Dark");
            settings.insert ("Accent", "#C8102E");
            settings.insert ("NightLight", "true");
            settings.insert ("NightLightKelvin", "4200");
            settings.insert ("NightLightSchedule", "hours");
            settings.insert ("NightLightFrom", "21:00");
            settings.insert ("NightLightTo", "07:00");
            settings.insert ("NightLightSupported", "true");
            settings.insert ("CanScheduleSunset", "true");
            settings.insert ("AccountName", "Casey");
            settings.insert ("ComputerName", "crimson-desktop");
            settings.insert ("AccountType", "Admin");
            settings.insert ("InstalledVersion", "26.12");
            settings.insert ("InstallKind", "pacman package");
            settings.insert ("SelfUpdating", "false");
            settings.insert ("BrowserSearchEngine", "DuckDuckGo");
            settings.insert ("BrowserSearchEngines", "DuckDuckGo\nBing\nBrave");
            settings.insert ("BrowserShowBookmarksBar", "true");
            settings.insert ("BrowserRestoreSession", "true");
            settings.insert ("BrowserSaveHistory", "true");
            settings.insert ("BrowserBlockTrackers", "true");
            settings.insert ("BrowserBlockedSites", "");
            settings.insert ("UiFont", "");
            settings.insert ("UiFontSize", "14");
            settings.insert ("CursorTheme", "");
            settings.insert ("CursorSize", "24");
            settings.insert ("StyleOtherApps", "true");
            settings.insert ("GtkTheme", "CrimsonBanner");
            settings.insert ("IconTheme", "CrimsonBanner");
            settings.insert ("QtStyle", "gtk");
            settings.insert ("Qt6ctInstalled", "false");
            settings.insert ("Fullscreen", "true");
            settings.insert ("RunAutostart", "true");
            settings.insert ("Graphics", "auto");
            settings.insert ("TracePointer", "false");
            settings.insert ("KeyboardSwitch", "grp:alt_shift_toggle");
            settings.insert ("KeyboardCompose", "");
            settings.insert ("KeyboardCapsLock", "");
            settings.insert ("UiScale", "1");
            settings.insert ("HighContrast", "false");
            settings.insert ("ReduceMotion", "false");
            settings.insert ("Sounds", "true");
            settings.insert ("SoundTheme", "modern-minimal-ui");
            settings.insert ("SoundThemeLabel.modern-minimal-ui", "Modern Minimal UI");
            settings.insert ("SoundThemeLabel.crimson-banner", "Crimson Banner chimes");
            settings.insert ("SoundThemeCredit.modern-minimal-ui", "Modern Minimal UI by cadecomposer · CC BY-SA 4.0");
            settings.insert ("SoundThemeCredit.crimson-banner", "Crimson Banner’s own chimes");
            settings.insert ("WallpaperPath", "");
            settings.insert ("LargeCursor", "false");
            settings.insert ("DoNotDisturb", "false");
            settings.insert ("BatteryPercent", "76");
            settings.insert ("BatteryCharging", "false");
            settings.insert ("SessionManagesIdle", "true");
            settings.insert ("OnScreenKeyboardAvailable", "true");
            settings.insert ("OnScreenKeyboardSupported", "true");
            settings.insert ("ScreenOffMinutes", "10");
            settings.insert ("SleepMinutes", "30");
            settings.insert ("LockOnScreenOff", "true");
            settings.insert ("ScreenReaderOn", "false");
            settings.insert ("TaskbarPin.files", "true");
            settings.insert ("TaskbarPinLabel.files", "Files");
            settings.insert ("TaskbarPin.paint", "false");
            settings.insert ("TaskbarPinLabel.paint", "Paint");
            settings.insert ("SlideshowEnabled", "true");
            settings.insert ("SlideshowMinutes", "10");
            accents = { "Crimson\t#C8102E", "Blue\t#0078D4", "Green\t#107C10",
                        "Orange\t#D83B01", "Purple\t#744DA9", "Teal\t#00828A", "Gray\t#5D5A58" };
            foreach (string key in new string[] { "WindowShadows", "SnapAssist", "PeekDesktop", "TaskbarPreviews",
                "TaskViewButton", "StartBanner", "TaskbarLabels", "Clock24h", "WaylandApps" })
                settings.insert (key, "true");
            foreach (string key in new string[] { "TaskbarAllDesktops", "AltTabAllDesktops", "IsolateInput",
                "WaylandCompositor", "NativeWaylandShell" })
                settings.insert (key, "false");
            ready = true;
            status.label = "Example settings";
            return;
        }
        try {
            bus = Bus.get_sync (BusType.SESSION);
            var reply = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "GetSettings", null, new VariantType ("(a{ss})"), DBusCallFlags.NO_AUTO_START, 3000);
            var iter = reply.get_child_value (0).iterator ();
            string key, value;
            while (iter.next ("{ss}", out key, out value)) settings.insert (key, value);
            reply = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "Accents", null, new VariantType ("(as)"), DBusCallFlags.NO_AUTO_START, 3000);
            accents = reply.get_child_value (0).dup_strv ();
            ready = true;
            status.label = "";
            if (settings.lookup ("SettingsHandoffs") == "true") load_overview ();
        } catch (Error error) {
            bus = null;
            status.label = "Could not connect to the desktop. Open Settings in a Crimson Banner session, then refresh.";
        }
    }

    private void load_overview () {
        try {
            var reply = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "SettingsOverview", null, new VariantType ("(a{ss})"), DBusCallFlags.NO_AUTO_START, 3000);
            var iter = reply.get_child_value (0).iterator ();
            string key, value;
            while (iter.next ("{ss}", out key, out value)) settings.insert (key, value);
        } catch (Error error) {
            status.label = "Could not read the system overview. Refresh settings to try again.";
        }
    }

    private bool set_setting (string key, string value) {
        if (sample) {
            settings.insert (key, value);
            status.label = "Example settings";
            return true;
        }
        if (bus == null) return false;
        try {
            bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "SetSetting", new Variant ("(ss)", key, value), null, DBusCallFlags.NO_AUTO_START, 3000);
            settings.insert (key, value);
            status.label = "";
            return true;
        } catch (Error error) {
            status.label = "Could not change this setting. Refresh settings and try again.";
            return false;
        }
    }

    private void show_page () {
        if (navigation.get_selected_row () == null) return;
        while (page.get_first_child () != null) page.remove (page.get_first_child ());
        int selected = navigation.get_selected_row ().get_index ();
        var heading = new Gtk.Label (PAGES[selected]);
        heading.add_css_class ("h1");
        heading.xalign = 0;
        page.append (heading);
        switch ((Page) selected) {
        case Page.APPEARANCE: appearance_page (); break;
        case Page.ACCESSIBILITY: accessibility_page (); break;
        case Page.DESKTOP: desktop_page (); break;
        case Page.WALLPAPERS: wallpapers_page (); break;
        case Page.SOUND: sound_page (); break;
        case Page.POWER: power_page (); break;
        case Page.DATE_TIME: date_time_page (); break;
        case Page.DEFAULT_APPS:
            section ("Open files and links").append (new DefaultAppControls (bus, sample));
            break;
        case Page.STARTUP: startup_page (); break;
        case Page.GAMES: games_page (); break;
        case Page.DIAGNOSTICS: diagnostics_page (); break;
        case Page.REGION: region_page (); break;
        case Page.NETWORK: network_page (); break;
        case Page.BLUETOOTH: bluetooth_page (); break;
        case Page.DISPLAYS: displays_page (); break;
        case Page.PRINTERS: printers_page (); break;
        case Page.USERS: users_page (); break;
        case Page.ONLINE: online_page (); break;
        case Page.ACCOUNT: account_page (); break;
        case Page.UPDATES: updates_page (); break;
        }
    }

    private void open_advanced (Gtk.Box box, Page target, string label) {
        var button = new Gtk.Button.with_label (label);
        button.halign = Gtk.Align.START;
        button.sensitive = ready && (sample || settings.lookup ("SettingsHandoffs") == "true");
        button.clicked.connect (() => {
            if (sample) return;
            advanced_opened = shell_call ("OpenLegacySettingsPage", new Variant ("(s)", PAGES[(int) target]));
            status.label = advanced_opened ? "" : "Could not open these settings. Refresh settings and try again.";
        });
        box.append (button);
    }

    private void network_page () {
        var box = section ("Connections");
        open_advanced (box, Page.NETWORK, "Connect to Wi-Fi or manage saved connections…");
        box.append (new NetworkControls (bus, sample));
    }

    private void bluetooth_page () {
        var box = section ("Devices");
        open_advanced (box, Page.BLUETOOTH, "Pair or manage devices…");
        box.append (new BluetoothControls (sample));
    }

    private void printers_page () {
        var box = section ("Printers and jobs");
        open_advanced (box, Page.PRINTERS, "Add printers, print a test page or cancel jobs…");
        box.append (new PrinterControls (sample));
    }

    private void displays_page () {
        var monitors = section ("Screens");
        add_note (monitors, "Set the resolution, rotation and position of each screen.");
        open_advanced (monitors, Page.DISPLAYS, "Configure screens…");
        var night = section ("Night light");
        toggle (night, "Use warmer screen colours", "NightLight");
        if (settings.lookup ("NightLightSupported") == "false")
            add_note (night, "This session’s display does not support night light.");
        string[] levels = {};
        string[] values = {};
        for (int k = 2000; k <= 5500; k += 100) {
            levels += "%d K".printf (k);
            values += k.to_string ();
        }
        choice (night, "Colour temperature", "NightLightKelvin", levels, values);
        var hours = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        hours.visible = settings.lookup ("NightLightSchedule") == "hours";
        bool sunset = settings.lookup ("CanScheduleSunset") == "true";
        string[] schedules = sunset ? new string[] { "Manual", "Sunset to sunrise", "Set hours" } : new string[] { "Manual", "Set hours" };
        string[] modes = sunset ? new string[] { "off", "sunset", "hours" } : new string[] { "off", "hours" };
        choice (night, "Schedule", "NightLightSchedule", schedules, modes, value => hours.visible = value == "hours");
        if (!sunset) add_note (night, "Sunset and sunrise times are unavailable for your time zone.");
        var from = new Gtk.Entry ();
        var to = new Gtk.Entry ();
        from.text = settings.lookup ("NightLightFrom") ?? "21:00";
        to.text = settings.lookup ("NightLightTo") ?? "07:00";
        from.update_property (Gtk.AccessibleProperty.LABEL, "Night light start time", -1);
        to.update_property (Gtk.AccessibleProperty.LABEL, "Night light end time", -1);
        hours.append (settings_labelled_row ("Turn on at", from));
        hours.append (settings_labelled_row ("Turn off at", to));
        var save = new Gtk.Button.with_label ("Save hours");
        save.halign = Gtk.Align.START;
        save.sensitive = ready;
        save.clicked.connect (() => {
            if (sample) return;
            if (shell_call ("SetNightLightHours", new Variant ("(ss)", from.text.strip (), to.text.strip ()))) {
                settings.insert ("NightLightFrom", from.text.strip ());
                settings.insert ("NightLightTo", to.text.strip ());
                status.label = "Night light hours saved.";
            } else status.label = "Enter valid times as HH:mm, for example 21:00 and 07:00.";
        });
        hours.append (save);
        night.append (hours);
        var size = section ("Text and app size");
        var open_size = new Gtk.Button.with_label ("Open Accessibility");
        open_size.halign = Gtk.Align.START;
        open_size.clicked.connect (() => navigation.select_row (navigation.get_row_at_index ((int) Page.ACCESSIBILITY)));
        size.append (open_size);
    }

    private void users_page () {
        var box = section ("People who can sign in");
        open_advanced (box, Page.USERS, "Add a user or manage accounts…");
        box.append (new UsersOverview (bus, sample));
    }

    private void online_page () {
        var search = section ("Search and tabs");
        var engines = (settings.lookup ("BrowserSearchEngines") ?? "").split ("\n");
        choice (search, "Search engine", "BrowserSearchEngine", engines, engines);
        toggle (search, "Show the bookmarks bar", "BrowserShowBookmarksBar");
        toggle (search, "Reopen the previous tabs when Crimson Online starts", "BrowserRestoreSession");
        var privacy = section ("Privacy and safety");
        toggle (privacy, "Remember browsing history", "BrowserSaveHistory");
        toggle (privacy, "Block ads and trackers", "BrowserBlockTrackers");
        add_note (privacy, "Enter one blocked site per line. Its subdomains are blocked too.");
        var blocked = new Gtk.TextView ();
        blocked.buffer.text = settings.lookup ("BrowserBlockedSites") ?? "";
        blocked.editable = settings.contains ("BrowserBlockedSites");
        blocked.update_property (Gtk.AccessibleProperty.LABEL, "Blocked sites", -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.min_content_height = 100;
        scroll.child = blocked;
        privacy.append (scroll);
        var save = new Gtk.Button.with_label ("Save blocked sites");
        save.halign = Gtk.Align.START;
        save.sensitive = ready && blocked.editable;
        save.clicked.connect (() => {
            if (set_setting ("BrowserBlockedSites", blocked.buffer.text)) status.label = "Blocked sites saved.";
        });
        privacy.append (save);
        var data = section ("Browser data and site permissions");
        add_note (data, "Clear data, manage tracker exceptions, permissions and zoom, or import bookmarks and history.");
        open_advanced (data, Page.ONLINE, "Manage browser data and site settings…");
    }

    private void account_page () {
        var profile = section ("Profile");
        profile.append (new AccountOverview (bus, sample, settings.lookup ("AccountName") ?? "",
            settings.lookup ("ComputerName") ?? "", settings.lookup ("AccountType") ?? "", settings.lookup ("AvatarPath") ?? ""));
        var access = section ("Lock screen and account type");
        open_advanced (access, Page.ACCOUNT, "Manage passwords or change the account type…");
    }

    private void updates_page () {
        var installed = section ("Installed system");
        if (ready) {
            add_note (installed, "%s  ·  %s".printf (settings.lookup ("InstalledVersion") ?? "", settings.lookup ("InstallKind") ?? ""));
            if (settings.lookup ("SelfUpdating") == "true") {
                toggle (installed, "Check for Crimson Banner OS updates automatically", "AutoUpdateCheck");
                var last = settings.lookup ("LastUpdateCheck") ?? "";
                if (last != "") add_note (installed, "Last checked " + last);
                if (settings.lookup ("HasUpdateFeed") == "true") installed.append (new ReleaseCheck (bus));
            }
        }
        var packages = section ("Available updates");
        add_note (packages, "Check and install package updates, change the release channel or manage the update source.");
        open_advanced (packages, Page.UPDATES, "Manage software updates…");
    }

    private Gtk.Box section (string title) {
        var box = Crimson.panel ();
        box.set_spacing (12);
        var label = new Gtk.Label (title);
        label.add_css_class ("h2");
        label.xalign = 0;
        box.append (label);
        page.append (box);
        return box;
    }

    private delegate void SelectionApplied (string value);

    private void choice (Gtk.Box box, string label, string key, string[] names, owned string[] values,
                         owned SelectionApplied? applied = null, bool searchable = false) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var text = new Gtk.Label (label);
        text.xalign = 0;
        text.hexpand = true;
        text.wrap = true;
        row.append (text);
        var drop = new Gtk.DropDown.from_strings (names);
        drop.enable_search = searchable;
        drop.set_size_request (160, -1);
        drop.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        uint selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < values.length; i++)
            if (settings.lookup (key) == values[i]) selected = (uint) i;
        drop.selected = selected;
        drop.sensitive = ready && settings.contains (key) && values.length > 0;
        drop.notify["selected"].connect (() => {
            if (updating || drop.selected >= values.length) return;
            uint old = selected;
            if (set_setting (key, values[drop.selected])) {
                selected = drop.selected;
                if (applied != null) applied (values[selected]);
                if (key == "Theme" || key == "Accent") {
                    var mode = settings.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK;
                    Crimson.Theme.apply_mode (mode, settings.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
                }
            } else {
                updating = true;
                drop.selected = old;
                updating = false;
            }
        });
        row.append (drop);
        box.append (row);
    }

    private void toggle (Gtk.Box box, string label, string key, owned SelectionApplied? applied = null) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var text = new Gtk.Label (label);
        text.xalign = 0;
        text.hexpand = true;
        text.wrap = true;
        row.append (text);
        var control = new Gtk.Switch ();
        control.valign = Gtk.Align.CENTER;
        control.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        control.active = settings.lookup (key) == "true";
        control.sensitive = ready && settings.contains (key);
        control.notify["active"].connect (() => {
            if (updating) return;
            var value = control.active ? "true" : "false";
            if (set_setting (key, value)) {
                if (applied != null) applied (value);
            } else {
                updating = true;
                control.active = !control.active;
                updating = false;
            }
        });
        row.append (control);
        box.append (row);
    }

    private void appearance_page () {
        var theme = section ("Theme");
        choice (theme, "Window theme", "Theme", { "Dark", "Light", "System" }, { "Dark", "Light", "System" });
        string[] names = {};
        string[] values = {};
        foreach (string item in accents) {
            string[] parts = item.split ("\t", 2);
            if (parts.length == 2) {
                names += parts[0];
                values += parts[1];
            }
        }
        choice (theme, "Accent colour", "Accent", names, values);

        var choices = appearance_choices ();
        var fonts = section ("Fonts");
        installed_choice (fonts, "Interface font", "UiFont", choices, true);
        choice (fonts, "Text size", "UiFontSize", { "11 px", "12 px", "13 px", "14 px", "15 px", "16 px", "18 px", "20 px" },
            { "11", "12", "13", "14", "15", "16", "18", "20" });

        var pointer = section ("Mouse pointer");
        installed_choice (pointer, "Pointer theme", "CursorTheme", choices);
        choice (pointer, "Pointer size", "CursorSize", { "24 px", "32 px", "40 px", "48 px", "64 px", "96 px" },
            { "24", "32", "40", "48", "64", "96" });
        if (settings.lookup ("LargeCursor") == "true")
            add_note (pointer, "The larger mouse pointer setting keeps the pointer at 48 px or more.");

        var other = section ("Other programs");
        var style = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        style.sensitive = settings.lookup ("StyleOtherApps") == "true";
        toggle (other, "Style other programs to match Crimson Banner", "StyleOtherApps", value => style.sensitive = value == "true");
        add_note (other, "This changes GTK and Qt settings for this user. Some programs pick up the changes the next time they start.");
        installed_choice (style, "GTK theme", "GtkTheme", choices);
        installed_choice (style, "Icon theme", "IconTheme", choices);
        var qt = settings.lookup ("Qt6ctInstalled") == "true" ? "Use qt6ct" : "Use qt6ct (unavailable)";
        choice (style, "Qt programs", "QtStyle", { "Follow GTK", qt, "Leave Qt programs alone" }, { "gtk", "qt6ct", "off" });
        other.append (style);

        toggle (section ("Screen"), "Full-screen desktop", "Fullscreen");
        shell_action_button (section ("Getting started"), "Show the welcome again", "ShowWelcome",
            "Could not open Welcome. Check that it is installed and try again.");
    }

    private string[] appearance_choices () {
        if (sample) return { "UiFont\tDejaVu Sans", "UiFont\tNoto Sans", "CursorTheme\tAdwaita", "GtkTheme\tCrimsonBanner",
            "IconTheme\tCrimsonBanner", "IconTheme\tAdwaita" };
        if (!ready || bus == null) return {};
        try {
            var reply = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "AppearanceChoices", null, new VariantType ("(as)"), DBusCallFlags.NO_AUTO_START, 3000);
            return reply.get_child_value (0).dup_strv ();
        } catch (Error error) {
            status.label = "Could not list installed fonts and themes. Refresh settings and try again.";
            return {};
        }
    }

    private void installed_choice (Gtk.Box box, string label, string key, string[] choices, bool searchable = false) {
        string[] names = { "Default" };
        string[] values = { "" };
        string prefix = key + "\t";
        foreach (string item in choices) {
            if (!item.has_prefix (prefix)) continue;
            var value = item.substring (prefix.length);
            names += value;
            values += value;
        }
        var current = settings.lookup (key) ?? "";
        if (!(current in values)) {
            names += current;
            values += current;
        }
        choice (box, label, key, names, values, null, searchable);
    }

    private void add_note (Gtk.Box box, string text) {
        var note = Crimson.muted (text);
        note.xalign = 0;
        box.append (note);
    }

    private void desktop_page () {
        var taskbar = section ("Taskbar");
        toggle (taskbar, "Show Start as a hanging banner", "StartBanner");
        toggle (taskbar, "Show window titles beside taskbar icons", "TaskbarLabels");
        toggle (taskbar, "Preview windows when I point at a taskbar button", "TaskbarPreviews");
        toggle (taskbar, "Use a 24-hour clock", "Clock24h");

        var desktops = section ("Virtual desktops");
        toggle (desktops, "Show the Task View button next to Start", "TaskViewButton");
        toggle (desktops, "Show windows from every desktop on the taskbar", "TaskbarAllDesktops");
        toggle (desktops, "Show windows from every desktop in Alt+Tab", "AltTabAllDesktops");
        shell_action_button (desktops, "Open Task View", "ShowTaskView", "Could not open Task View. Check that the desktop is running.");

        var windows = section ("Windows");
        toggle (windows, "Suggest windows to fill the space after snapping", "SnapAssist");
        toggle (windows, "Peek at the desktop when I point at Show desktop", "PeekDesktop");

        var notifications = section ("Notifications");
        toggle (notifications, "Do not disturb", "DoNotDisturb");
        var notice = Crimson.muted ("Keep notifications in the notification centre until I turn Do not disturb off.");
        notice.xalign = 0;
        notice.wrap = true;
        notifications.append (notice);

        var startup = section ("Next session");
        var hint = new Gtk.Label ("These changes take effect the next time Crimson Banner OS starts.");
        hint.add_css_class ("caption");
        hint.xalign = 0;
        hint.wrap = true;
        startup.append (hint);
        toggle (startup, "Draw soft shadows under windows", "WindowShadows");
        toggle (startup, "Keep the keyboard and mouse inside Crimson Banner OS when it runs on another desktop", "IsolateInput");
        toggle (startup, "Run Crimson Banner OS in its own Wayland compositor (experimental)", "WaylandCompositor");
        toggle (startup, "Run other programs natively on Wayland inside the compositor", "WaylandApps");
        toggle (startup, "Draw the desktop shell natively on Wayland (experimental)", "NativeWaylandShell");

        var pin_labels = new List<string> ();
        foreach (string key in settings.get_keys ())
            if (key.has_prefix ("TaskbarPinLabel.")) pin_labels.prepend (key);
        if (pin_labels.length () > 0) {
            pin_labels.sort (strcmp);
            var pins = section ("Pinned apps");
            foreach (string key in pin_labels) {
                string id = key.substring ("TaskbarPinLabel.".length);
                toggle (pins, settings.lookup (key), "TaskbarPin." + id);
            }
        }
    }

    private void wallpapers_page () {
        var background = section ("Desktop background");
        if (ready) {
            var path = settings.lookup ("WallpaperPath") ?? "";
            var current = new Gtk.Label (path == "" ? "Default wallpaper" : Path.get_basename (path));
            current.xalign = 0;
            current.wrap = true;
            background.append (current);
            if (path != "") current.tooltip_text = path;

            var minutes = settings.lookup ("SlideshowMinutes") ?? "";
            var slideshow = settings.lookup ("SlideshowEnabled") == "true";
            var interval = minutes == "1" ? "Changes every minute" : "Changes every %s minutes".printf (minutes);
            var detail = Crimson.muted (slideshow ? interval : "Slideshow off");
            detail.xalign = 0;
            detail.wrap = true;
            background.append (detail);
        }

        var manage = new Gtk.Button.with_label ("Open Wallpapers");
        manage.add_css_class ("primary");
        manage.halign = Gtk.Align.START;
        manage.clicked.connect (() => {
            if (sample) return;
            try {
                new Subprocess (SubprocessFlags.NONE, "crimson-wallpaper", "--local");
                if (ready) status.label = "";
            } catch (Error error) {
                status.label = "Could not open Wallpapers. Check that it is installed and try again.";
            }
        });
        background.append (manage);
    }

    private void sound_page () {
        var output = section ("Output");
        output.append (new AudioControls (false, sample));
        var test = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        sound_preview (test, "Play test sound", "notify");
        output.append (test);
        section ("Input").append (new AudioControls (true, sample));

        var sounds = section ("System sounds");
        toggle (sounds, "Play system sounds", "Sounds");
        var themes = new List<string> ();
        foreach (string key in settings.get_keys ())
            if (key.has_prefix ("SoundThemeLabel.")) themes.prepend (key);
        themes.sort (strcmp);
        string[] names = {};
        string[] values = {};
        foreach (string key in themes) {
            names += settings.lookup (key);
            values += key.substring ("SoundThemeLabel.".length);
        }
        var credit = Crimson.muted (settings.lookup ("SoundThemeCredit." + (settings.lookup ("SoundTheme") ?? "")) ?? "");
        credit.xalign = 0;
        credit.wrap = true;
        credit.visible = credit.label != "";
        choice (sounds, "Sound theme", "SoundTheme", names, values, theme => {
            credit.label = settings.lookup ("SoundThemeCredit." + theme) ?? "";
            credit.visible = credit.label != "";
        });
        var previews = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        sound_preview (previews, "Play start-up", "startup");
        sound_preview (previews, "Play sign-in", "login");
        sound_preview (previews, "Play notification", "notify");
        sounds.append (previews);
        var more_previews = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        sound_preview (more_previews, "Play error", "error");
        sound_preview (more_previews, "Play screenshot", "camera");
        sounds.append (more_previews);
        sounds.append (credit);
    }

    private void sound_preview (Gtk.Box row, string label, string sound) {
        var action = new Gtk.Button.with_label (label);
        action.sensitive = ready;
        action.clicked.connect (() => {
            if (sample) return;
            if (shell_call ("PreviewSound", new Variant ("(s)", sound))) status.label = "";
            else status.label = "Could not preview the sound. Refresh settings and try again.";
        });
        row.append (action);
    }

    private void power_page () {
        var level = settings.lookup ("BatteryPercent");
        if (level != null) {
            var battery = section ("Battery");
            bool charging = settings.lookup ("BatteryCharging") == "true";
            var label = new Gtk.Label (charging ? "%s%%, charging".printf (level) : "%s%%".printf (level));
            label.xalign = 0;
            battery.append (label);
            var progress = new Gtk.ProgressBar ();
            progress.fraction = (int.parse (level) / 100.0).clamp (0, 1);
            progress.update_property (Gtk.AccessibleProperty.LABEL, "Battery level", -1);
            battery.append (progress);
        }

        var idle = section ("When I’m away");
        if (ready) {
            var inhibitors = settings.lookup ("IdleInhibitors") ?? "";
            var detail = settings.lookup ("SessionManagesIdle") == "false"
                ? "Your host desktop manages the screen and sleep timers for this session."
                : (inhibitors == "" ? "Video playback can keep the screen on."
                    : "Keeping the screen on right now: " + inhibitors + ".");
            var notice = Crimson.muted (detail);
            notice.xalign = 0;
            notice.wrap = true;
            idle.append (notice);
        }
        choice (idle, "Turn the screen off", "ScreenOffMinutes",
            { "Never", "After 1 minute", "After 2 minutes", "After 5 minutes", "After 10 minutes", "After 15 minutes",
              "After 30 minutes", "After 1 hour" }, { "0", "1", "2", "5", "10", "15", "30", "60" });
        choice (idle, "Put the computer to sleep", "SleepMinutes",
            { "Never", "After 10 minutes", "After 15 minutes", "After 30 minutes", "After 1 hour", "After 2 hours" },
            { "0", "10", "15", "30", "60", "120" });
        toggle (idle, "Lock the screen when it turns off and before sleeping", "LockOnScreenOff");
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        shell_action_button (actions, "Lock now", "LockScreen", "Could not lock the screen. Check that the desktop is running.");
        shell_action_button (actions, "Sleep now", "Suspend", "Could not request sleep. Check that the desktop is running.");
        idle.append (actions);
        section ("Power mode").append (new PowerProfiles (sample));
    }

    private void date_time_page () {
        section ("Date and time").append (new DateTimeControls (sample));
        toggle (section ("Clock"), "Use a 24-hour clock", "Clock24h");
    }

    private void startup_page () {
        var section_box = section ("Sign-in");
        toggle (section_box, "Start these programs when I sign in", "RunAutostart");
        if (ready && settings.lookup ("SessionManagesIdle") == "false")
            add_note (section_box, "Your host desktop starts these programs. Changes here also apply there.");
        section ("Startup programs").append (new StartupControls (bus, sample));
    }

    private void games_page () {
        var box = section ("Scores");
        var table = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.append (table);
        string[] labels = { "Ping Pong best solo rally", "Ping Pong wins against the computer", "Blocks best score",
            "Gems best score", "Mahjongg boards cleared" };
        string[] keys = { "PongBest", "PongAiWins", "BlocksBest", "GemsBest", "MahjonggWins" };
        int[] examples = { 21, 4, 12840, 7350, 3 };
        var scores = sample ? null : new Games.Scores ();
        Gtk.Label[] totals = {};
        for (int i = 0; i < labels.length; i++) {
            var total = new Gtk.Label (Games.grouped (sample ? examples[i] : scores.number (keys[i])));
            total.add_css_class ("monospace");
            totals += total;
            table.append (settings_labelled_row (labels[i], total));
        }
        var reset = new Gtk.Button.with_label ("Reset scores…");
        reset.halign = Gtk.Align.START;
        box.append (reset);
        reset.clicked.connect (() => {
            var dialog = new Gtk.AlertDialog ("Reset all game scores?");
            dialog.detail = "This sets the saved scores and win counts to zero.";
            dialog.buttons = { "Reset scores", "Cancel" };
            dialog.cancel_button = 1;
            dialog.default_button = 1;
            dialog.choose.begin (this, null, (obj, result) => {
                try {
                    if (dialog.choose.end (result) != 0) return;
                    if (!sample) scores.reset_scores ();
                    foreach (var total in totals) total.label = "0";
                    status.label = "Scores reset.";
                } catch (Error error) {
                    if (error is Gtk.DialogError.DISMISSED || error is Gtk.DialogError.CANCELLED) return;
                    status.label = "Could not reset the scores. Check that you can save your settings and try again.";
                }
            });
        });
    }

    private void diagnostics_page () {
        var graphics = section ("Graphics acceleration");
        choice (graphics, "Rendering mode", "Graphics", { "Automatic", "Always use the GPU", "Software only" },
            { "auto", "gpu", "software" });
        add_note (graphics, "Changes take effect the next time Crimson Banner OS starts.");
        var pointer = section ("Pointer activity");
        toggle (pointer, "Record which controls the pointer enters and leaves", "TracePointer");
        add_note (pointer, "Sign out and back in to start recording. This can help diagnose flickering highlights.");
        section ("System and logs").append (new DiagnosticsControls (bus, sample));
    }

    private void region_page () {
        section ("Keyboard layouts").append (new KeyboardControls (bus, sample));
        var keys = section ("Keyboard options");
        choice (keys, "Switch layouts with", "KeyboardSwitch", { "Alt+Shift", "Super+Space", "Ctrl+Shift", "Caps Lock" },
            { "grp:alt_shift_toggle", "grp:win_space_toggle", "grp:ctrl_shift_toggle", "grp:caps_toggle" });
        choice (keys, "Compose key", "KeyboardCompose", { "None", "Right Alt", "Menu", "Right Ctrl" },
            { "", "compose:ralt", "compose:menu", "compose:rctrl" });
        choice (keys, "Caps Lock", "KeyboardCapsLock", { "Caps Lock", "Escape", "Another Ctrl", "Nothing" },
            { "", "caps:escape", "ctrl:nocaps", "caps:none" });
        add_note (keys, "Changes take effect on this display now, and across the session at the next sign-in.");
        section ("Language").append (new LanguageControls (sample));
    }

    private void shell_action_button (Gtk.Box row, string label, string method, string error_message) {
        var action = new Gtk.Button.with_label (label);
        action.halign = Gtk.Align.START;
        action.sensitive = ready;
        action.clicked.connect (() => {
            if (sample) return;
            status.label = shell_call (method, new Variant.tuple ({})) ? "" : error_message;
        });
        row.append (action);
    }

    private void show_shortcuts () {
        var dialog = new Gtk.Window ();
        dialog.title = "Keyboard shortcuts";
        dialog.transient_for = this;
        dialog.modal = true;
        dialog.set_default_size (580, 440);
        var content = Utility.body ();
        content.set_spacing (12);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scroll.child = shortcut_grid ();
        scroll.vexpand = true;
        content.append (scroll);
        var close = new Gtk.Button.with_label ("Close");
        close.halign = Gtk.Align.END;
        close.clicked.connect (() => dialog.close ());
        content.append (close);
        dialog.child = content;
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, modifiers) => {
            if (key != Gdk.Key.Escape) return false;
            dialog.close ();
            return true;
        });
        content.add_controller (keys);
        dialog.present ();
    }

    private void accessibility_page () {
        var display = section ("Display");
        choice (display, "Interface size", "UiScale",
            { "100%", "125%", "150%", "175%", "200%" }, { "1", "1.25", "1.5", "1.75", "2" });
        var hint = new Gtk.Label ("Changes to interface size take effect at the next sign-in.");
        hint.add_css_class ("caption");
        hint.xalign = 0;
        hint.wrap = true;
        display.append (hint);
        toggle (display, "Use high contrast", "HighContrast");
        toggle (display, "Reduce motion", "ReduceMotion");
        toggle (display, "Use a larger mouse pointer", "LargeCursor");
        var sound = section ("Sound");
        toggle (sound, "Play system sounds", "Sounds");
        var previews = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        sound_preview (previews, "Play start-up", "startup");
        sound_preview (previews, "Play notification", "notify");
        sound_preview (previews, "Play error", "error");
        sound.append (previews);

        var keyboard = section ("Keyboard");
        var shortcuts = new Gtk.Button.with_label ("Show all shortcuts");
        shortcuts.halign = Gtk.Align.START;
        shortcuts.clicked.connect (show_shortcuts);
        keyboard.append (shortcuts);
        if (ready && settings.lookup ("OnScreenKeyboardAvailable") == "true") {
            shell_action_button (keyboard, "Show the on-screen keyboard", "ShowOnScreenKeyboard",
                "Could not open the on-screen keyboard. Refresh settings and try again.");
        } else if (ready && settings.contains ("OnScreenKeyboardSupported")) {
            var note = Crimson.muted (settings.lookup ("OnScreenKeyboardSupported") == "true"
                ? "Install Onboard to use the on-screen keyboard."
                : "An on-screen keyboard is unavailable in this session.");
            note.xalign = 0;
            note.wrap = true;
            keyboard.append (note);
        }
        var reader = section ("Screen reader");
        toggle (reader, "Read the screen aloud with Orca", "ScreenReaderOn");
        if (ready && !settings.contains ("ScreenReaderOn")) {
            var help = Crimson.muted ("Install Orca to use the screen reader.");
            help.xalign = 0;
            help.wrap = true;
            reader.append (help);
        }
    }
}

private async string settings_command (string[] argv, uint seconds = 5) throws Error {
    var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
    launcher.setenv ("LC_ALL", "C", true);
    var process = launcher.spawnv (argv);
    uint timer = 0;
    timer = Timeout.add_seconds (seconds, () => {
        timer = 0;
        process.force_exit ();
        return Source.REMOVE;
    });
    string? output, errors;
    try {
        yield process.communicate_utf8_async (null, null, out output, out errors);
    } finally {
        if (timer != 0) Source.remove (timer);
    }
    if (!process.get_successful ()) {
        var message = (errors ?? "").strip ();
        throw new IOError.FAILED (message == "" ? "The system command failed." : message);
    }
    return output ?? "";
}

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args, (app, sample) => new SettingsWindow (app, sample));
}
