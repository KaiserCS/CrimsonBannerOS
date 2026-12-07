// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

private class SettingsWindow : Gtk.ApplicationWindow {
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box preferences = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
    private Gtk.Label page_title = Crimson.display ("Appearance");
    private string selected = "Appearance";
    private string[] accent_entries = {};
    private Gtk.Box group;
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
        var scroll = new Gtk.ScrolledWindow ();
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scroll.hexpand = true;
        scroll.child = content;
        root.append (scroll);
        set_child (root);
        notify["is-active"].connect (() => { if (is_active && !busy) refresh.begin (); });
        refresh.begin ();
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
                directory = entries.get_child_value (0).dup_strv ();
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
            selected = "Diagnostics";
            directory = {"Diagnostics\tsystem snapshot kernel memory uptime"};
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
        page_title.label = selected;
        preferences.visible = true;
        clear_box (preferences);
        switch (selected) {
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
                tile.append (preview);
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
            section ("Colours");
            string[] names = {};
            string[] colours = {};
            foreach (var entry in accent_entries) {
                var parts = entry.split ("\t", 2);
                if (parts.length != 2) continue;
                names += parts[0];
                colours += parts[1];
            }
            add_choice ("Accent", "Accent colour", names, colours);
            break;
        case "Accessibility":
            section ("Text and controls");
            add_choice ("UiScale", "Desktop scale", {"100%", "125%", "150%", "175%", "200%"},
                        {"1", "1.25", "1.5", "1.75", "2"});
            section ("Visibility and motion");
            add_toggle ("HighContrast", "Use high contrast");
            add_toggle ("ReduceMotion", "Reduce motion on the desktop");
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
            break;
        case "Power & battery":
            string battery = values.lookup ("BatteryStatus") ?? "";
            if (battery != "") {
                section ("Battery");
                group.append (Crimson.muted (battery));
            }
            section ("When I’m away");
            add_choice ("ScreenOffMinutes", "Turn the screen off", {"Never", "1 minute", "2 minutes", "5 minutes",
                        "10 minutes", "15 minutes", "30 minutes", "1 hour"}, {"0", "1", "2", "5", "10", "15", "30", "60"});
            add_choice ("SleepMinutes", "Put the computer to sleep", {"Never", "10 minutes", "15 minutes",
                        "30 minutes", "1 hour", "2 hours"}, {"0", "10", "15", "30", "60", "120"});
            add_toggle ("LockOnScreenOff", "Lock when the screen turns off and before sleep");
            if (values.lookup ("ManagesIdle") == "false")
                group.append (Crimson.muted ("Your current desktop controls idle time. These choices apply in a Crimson Banner session."));
            break;
        case "Diagnostics":
            var snapshot = new SystemSnapshot ();
            preferences.append (snapshot);
            if (shell_available) {
                section ("System tools");
                add_tool ("Task Manager", "taskmgr");
                add_tool ("Disks", "disks");
                add_tool ("Software", "software");
            }
            break;
        case "Sound":
            section ("Desktop sounds");
            add_toggle ("Sounds", "Play system sounds");
            break;
        }
        if (shell_available) {
            var detail = new Gtk.Button.with_label ("All %s settings…".printf (selected.down ()));
            detail.halign = Gtk.Align.START;
            detail.clicked.connect (() => open_page.begin (selected));
            preferences.append (detail);
        }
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
        var dropdown = choice (names, 150);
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
            if (key == "Theme" || key == "Accent")
                Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                                          values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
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
        foreach (string entry in directory) {
            if (!entry.casefold ().contains (query)) continue;
            string page = entry.split ("\t", 2)[0];
            var button = Crimson.nav (page);
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name (icon_for (page)));
            var label = new Gtk.Label (page);
            label.xalign = 0;
            row.append (label);
            button.child = row;
            if (page == selected) button.add_css_class ("on");
            button.clicked.connect (() => {
                if (page == "Appearance" || page == "Accessibility" || page == "Sound" ||
                    page == "Desktop & Taskbar" || page == "Power & battery" || page == "Diagnostics") {
                    for (var item = pages.get_first_child (); item != null; item = item.get_next_sibling ())
                        item.remove_css_class ("on");
                    button.add_css_class ("on");
                    selected = page;
                    status.label = "";
                    show_section ();
                } else open_page.begin (page);
            });
            pages.append (button);
            matches++;
        }
        if (matches == 0) pages.append (Crimson.muted ("No settings pages match your search."));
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
        try { yield request ("OpenSettingsPage", new Variant ("(s)", page), "()"); }
        catch (Error e) { status.label = "Couldn’t open %s. Check the desktop connection and try again.".printf (page); }
    }
}
}

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args, (app, sample) => new Utility.SettingsWindow (app, sample));
}
