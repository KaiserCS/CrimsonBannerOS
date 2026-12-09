// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {
internal partial class SettingsWindow {
    private bool updating;
    private bool ready { get { return shell_available || sample; } }
    private bool set_setting (string key, string value) {
        if (sample) {
            this.values.insert (key, value);
            status.label = "Example settings";
            return true;
        }
        if (bus == null) return false;
        try {
            bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "SetSetting", new Variant ("(ss)", key, value), null, DBusCallFlags.NO_AUTO_START, 3000);
            this.values.insert (key, value);
            status.label = "";
            return true;
        } catch (Error error) {
            status.label = "Could not change this setting. Refresh settings and try again.";
            return false;
        }
    }

    private void open_advanced (Gtk.Box box, string target, string label) {
        var button = new Gtk.Button.with_label (label);
        button.halign = Gtk.Align.START;
        button.sensitive = ready && (sample || this.values.lookup ("SettingsHandoffs") == "true");
        button.clicked.connect (() => {
            if (sample) return;
            bool opened = shell_call ("OpenLegacySettingsPage", new Variant ("(s)", target));
            status.label = opened ? "" : "Could not open these settings. Refresh settings and try again.";
        });
        box.append (button);
    }

    private void network_page () {
        var box = panel ("Connections");
        open_advanced (box, "Wi-Fi & Network", "Connect to Wi-Fi or manage saved connections…");
        box.append (new NetworkControls (bus, sample));
    }

    private void bluetooth_page () {
        var box = panel ("Devices");
        open_advanced (box, "Bluetooth", "Pair or manage devices…");
        box.append (new BluetoothControls (sample));
    }

    private void printers_page () {
        var box = panel ("Printers and jobs");
        open_advanced (box, "Printers", "Add printers, print a test page or cancel jobs…");
        box.append (new PrinterControls (sample));
    }

    private void displays_page () {
        var monitors = panel ("Screens");
        add_note (monitors, "Set the resolution, rotation and position of each screen.");
        open_advanced (monitors, "Displays", "Configure screens…");
        var night = panel ("Night light");
        toggle (night, "Use warmer screen colours", "NightLight");
        if (this.values.lookup ("NightLightSupported") == "false")
            add_note (night, "This session’s display does not support night light.");
        string[] levels = {};
        string[] values = {};
        for (int k = 2000; k <= 5500; k += 100) {
            levels += "%d K".printf (k);
            values += k.to_string ();
        }
        choice (night, "Colour temperature", "NightLightKelvin", levels, values);
        var hours = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        hours.visible = this.values.lookup ("NightLightSchedule") == "hours";
        bool sunset = this.values.lookup ("CanScheduleSunset") == "true";
        string[] schedules = sunset ? new string[] { "Manual", "Sunset to sunrise", "Set hours" } : new string[] { "Manual", "Set hours" };
        string[] modes = sunset ? new string[] { "off", "sunset", "hours" } : new string[] { "off", "hours" };
        choice (night, "Schedule", "NightLightSchedule", schedules, modes, value => hours.visible = value == "hours");
        if (!sunset) add_note (night, "Sunset and sunrise times are unavailable for your time zone.");
        var from = new Gtk.Entry ();
        var to = new Gtk.Entry ();
        from.text = this.values.lookup ("NightLightFrom") ?? "21:00";
        to.text = this.values.lookup ("NightLightTo") ?? "07:00";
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
                this.values.insert ("NightLightFrom", from.text.strip ());
                this.values.insert ("NightLightTo", to.text.strip ());
                status.label = "Night light hours saved.";
            } else status.label = "Enter valid times as HH:mm, for example 21:00 and 07:00.";
        });
        hours.append (save);
        night.append (hours);
        var size = panel ("Text and app size");
        var open_size = new Gtk.Button.with_label ("Open Accessibility");
        open_size.halign = Gtk.Align.START;
        open_size.clicked.connect (() => open_location (File.new_for_uri ("redstar-settings:///accessibility")));
        size.append (open_size);
    }

    private void users_page () {
        var box = panel ("People who can sign in");
        open_advanced (box, "Users", "Add a user or manage accounts…");
        box.append (new UsersOverview (bus, sample));
    }

    private void online_page () {
        var search = panel ("Search and tabs");
        var engines = (this.values.lookup ("BrowserSearchEngines") ?? "").split ("\n");
        choice (search, "Search engine", "BrowserSearchEngine", engines, engines);
        toggle (search, "Show the bookmarks bar", "BrowserShowBookmarksBar");
        toggle (search, "Reopen the previous tabs when Crimson Online starts", "BrowserRestoreSession");
        var privacy = panel ("Privacy and safety");
        toggle (privacy, "Remember browsing history", "BrowserSaveHistory");
        toggle (privacy, "Block ads and trackers", "BrowserBlockTrackers");
        add_note (privacy, "Enter one blocked site per line. Its subdomains are blocked too.");
        var blocked = new Gtk.TextView ();
        blocked.buffer.text = this.values.lookup ("BrowserBlockedSites") ?? "";
        blocked.editable = this.values.contains ("BrowserBlockedSites");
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
        var data = panel ("Browser data and site permissions");
        add_note (data, "Clear data, manage tracker exceptions, permissions and zoom, or import bookmarks and history.");
        open_advanced (data, "Crimson Online", "Manage browser data and site settings…");
    }

    private void account_page () {
        var profile = panel ("Profile");
        profile.append (new AccountOverview (bus, sample, this.values.lookup ("AccountName") ?? "",
            this.values.lookup ("ComputerName") ?? "", this.values.lookup ("AccountType") ?? "", this.values.lookup ("AvatarPath") ?? ""));
        var access = panel ("Lock screen and account type");
        open_advanced (access, "Account", "Manage passwords or change the account type…");
    }

    private void updates_page () {
        var installed = panel ("Installed system");
        if (ready) {
            add_note (installed, "%s  ·  %s".printf (this.values.lookup ("InstalledVersion") ?? "", this.values.lookup ("InstallKind") ?? ""));
            if (this.values.lookup ("SelfUpdating") == "true") {
                toggle (installed, "Check for Crimson Banner OS updates automatically", "AutoUpdateCheck");
                var last = this.values.lookup ("LastUpdateCheck") ?? "";
                if (last != "") add_note (installed, "Last checked " + last);
                if (this.values.lookup ("HasUpdateFeed") == "true") installed.append (new ReleaseCheck (bus));
            }
        }
        var packages = panel ("Available updates");
        add_note (packages, "Check and install package updates, change the release channel or manage the update source.");
        open_advanced (packages, "Software Updates", "Manage software updates…");
    }

    private Gtk.Box panel (string title) {
        var box = Crimson.panel ();
        box.set_spacing (12);
        var label = Crimson.kicker (title);
        label.xalign = 0;
        box.append (label);
        preferences.append (box);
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
            if (this.values.lookup (key) == values[i]) selected = (uint) i;
        drop.selected = selected;
        drop.sensitive = ready && this.values.contains (key) && values.length > 0;
        drop.notify["selected"].connect (() => {
            if (updating || drop.selected >= values.length) return;
            uint old = selected;
            if (set_setting (key, values[drop.selected])) {
                selected = drop.selected;
                if (applied != null) applied (values[selected]);
                if (key == "Theme" || key == "Accent") {
                    var mode = this.values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK;
                    Crimson.Theme.apply_mode (mode, this.values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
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
        control.active = this.values.lookup (key) == "true";
        control.sensitive = ready && this.values.contains (key);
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

    private void add_note (Gtk.Box box, string text) {
        var note = Crimson.muted (text);
        note.xalign = 0;
        box.append (note);
    }

    private void power_page () {
        var level = this.values.lookup ("BatteryPercent");
        if (level != null) {
            var battery = panel ("Battery");
            bool charging = this.values.lookup ("BatteryCharging") == "true";
            var label = new Gtk.Label (charging ? "%s%%, charging".printf (level) : "%s%%".printf (level));
            label.xalign = 0;
            battery.append (label);
            var progress = new Gtk.ProgressBar ();
            progress.fraction = (int.parse (level) / 100.0).clamp (0, 1);
            progress.update_property (Gtk.AccessibleProperty.LABEL, "Battery level", -1);
            battery.append (progress);
        }

        var idle = panel ("When I’m away");
        if (ready) {
            var inhibitors = this.values.lookup ("IdleInhibitors") ?? "";
            var detail = this.values.lookup ("SessionManagesIdle") == "false"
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
        panel ("Power mode").append (new PowerProfiles (sample));
    }

    private void startup_page () {
        var section_box = panel ("Sign-in");
        toggle (section_box, "Start these programs when I sign in", "RunAutostart");
        if (ready && this.values.lookup ("SessionManagesIdle") == "false")
            add_note (section_box, "Your host desktop starts these programs. Changes here also apply there.");
        panel ("Startup programs").append (new StartupControls (bus, sample));
    }

    private void diagnostics_page () {
        var graphics = panel ("Graphics acceleration");
        choice (graphics, "Rendering mode", "Graphics", { "Automatic", "Always use the GPU", "Software only" },
            { "auto", "gpu", "software" });
        add_note (graphics, "Changes take effect the next time Crimson Banner OS starts.");
        var pointer = panel ("Pointer activity");
        toggle (pointer, "Record which controls the pointer enters and leaves", "TracePointer");
        add_note (pointer, "Sign out and back in to start recording. This can help diagnose flickering highlights.");
        panel ("System and logs").append (new DiagnosticsControls (bus, sample));
    }

    private void region_page () {
        panel ("Keyboard layouts").append (new KeyboardControls (bus, sample));
        var keys = panel ("Keyboard options");
        choice (keys, "Switch layouts with", "KeyboardSwitch", { "Alt+Shift", "Super+Space", "Ctrl+Shift", "Caps Lock" },
            { "grp:alt_shift_toggle", "grp:win_space_toggle", "grp:ctrl_shift_toggle", "grp:caps_toggle" });
        choice (keys, "Compose key", "KeyboardCompose", { "None", "Right Alt", "Menu", "Right Ctrl" },
            { "", "compose:ralt", "compose:menu", "compose:rctrl" });
        choice (keys, "Caps Lock", "KeyboardCapsLock", { "Caps Lock", "Escape", "Another Ctrl", "Nothing" },
            { "", "caps:escape", "ctrl:nocaps", "caps:none" });
        add_note (keys, "Changes take effect on this display now, and across the session at the next sign-in.");
        panel ("Language").append (new LanguageControls (sample));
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
