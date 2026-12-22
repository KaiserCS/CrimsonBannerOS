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

    private void network_page () {
        panel ("Wi-Fi").append (new NetworkControls (bus, sample));
        panel ("Saved connections and VPN").append (new SavedConnections (sample));
    }

    private void bluetooth_page () {
        panel ("Devices").append (new BluetoothControls (sample));
    }

    private void printers_page () {
        var printers = panel ("Printers");
        var queue = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        printers.append (new PrinterControls (sample, queue));
        panel ("Print queue").append (queue);
    }

    private void displays_page () {
        panel ("Screens").append (new DisplayControls (bus, sample, this.values.lookup ("InRedStarComp") == "true"));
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
        panel ("People who can sign in").append (new UsersControls (sample));
    }

    private void online_page () {
        var search = panel ("Search and tabs");
        var engines = (this.values.lookup ("BrowserSearchEngines") ?? "").split ("\n");
        choice (search, "Search engine", "BrowserSearchEngine", engines, engines);
        toggle (search, "Show bookmarks beside the page", "BrowserShowBookmarksBar");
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
        var clear = panel ("Clear browsing data");
        var sites = panel ("Permissions and zoom for sites");
        var import_card = panel ("Bookmarks and history from another browser");
        preferences.append (new BrowserDataControls (bus, sample, clear, sites, import_card));
    }

    private void account_page () {
        var profile = panel ("Profile");
        profile.append (new AccountOverview (bus, sample, this.values.lookup ("AccountName") ?? "",
            this.values.lookup ("ComputerName") ?? "", this.values.lookup ("AccountType") ?? "", this.values.lookup ("AvatarPath") ?? "",
            this.values.lookup ("AvatarChoices") ?? ""));
        // the lock screen: the Linux password through PAM, or a password of its own
        var lock_card = panel ("Lock screen");
        bool pam = this.values.lookup ("SystemAuthAvailable") == "true";
        var own = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        toggle (lock_card, "The lock screen asks for my Linux password", "LockWithSystemPassword",
                (value) => { own.visible = !(value == "true" && pam); });
        if (!pam) add_note (lock_card, "The system's sign-in checks (PAM) aren't available here, so the lock screen has a password of its own.");
        own.visible = !(this.values.lookup ("LockWithSystemPassword") == "true" && pam);
        var current = new Gtk.PasswordEntry ();
        current.placeholder_text = this.values.lookup ("HasLockPassword") == "false" ? "Current lock password (there isn't one)" : "Current lock password";
        current.update_property (Gtk.AccessibleProperty.LABEL, "Current lock password", -1);
        var fresh = new Gtk.PasswordEntry ();
        fresh.show_peek_icon = true;
        fresh.placeholder_text = "New lock password (empty: none)";
        fresh.update_property (Gtk.AccessibleProperty.LABEL, "New lock password", -1);
        var again = new Gtk.PasswordEntry ();
        again.placeholder_text = "The new lock password again";
        again.update_property (Gtk.AccessibleProperty.LABEL, "New lock password again", -1);
        var change_lock = new Gtk.Button.with_label ("Change the lock password");
        change_lock.halign = Gtk.Align.START;
        change_lock.sensitive = ready;
        change_lock.clicked.connect (() => {
            if (fresh.text != again.text) { status.label = "The two new lock passwords aren't the same."; return; }
            set_lock_password.begin (current.text, fresh.text);
            current.text = "";
            fresh.text = "";
            again.text = "";
        });
        foreach (var w in new Gtk.Widget[] { current, fresh, again, change_lock }) own.append (w);
        lock_card.append (own);
        panel ("Linux password").append (new OwnPassword (sample));
        // what kind of account this is
        var kind = panel ("Account type");
        string[] ids = { "Admin", "Developer", "Child" };
        string[] names = { "Administrator", "Developer", "Child" };
        string[] what = { "Can install software and change the system.", "The same as an administrator account, for now.",
                          "Online apps and installed Linux apps are hidden from the Start menu." };
        Gtk.CheckButton? first = null;
        for (int i = 0; i < ids.length; i++) {
            string id = ids[i];
            var option = new Gtk.CheckButton ();
            var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            var name = new Gtk.Label (names[i]);
            name.xalign = 0;
            text.append (name);
            var line = Crimson.muted (what[i]);
            line.xalign = 0;
            line.wrap = true;
            line.add_css_class ("caption");
            text.append (line);
            option.child = text;
            if (first == null) first = option; else option.group = first;
            option.active = (this.values.lookup ("AccountType") ?? "Admin") == id;
            option.sensitive = ready;
            option.toggled.connect (() => {
                if (updating || !option.active || this.values.lookup ("AccountType") == id) return;
                if (set_setting ("AccountType", id)) status.label = "This is now %s account.".printf (id == "Admin" ? "an administrator" : id == "Child" ? "a child's" : "a developer");
            });
            kind.append (option);
        }
    }

    private async void set_lock_password (string current, string fresh) {
        if (sample) { status.label = "Example settings"; return; }
        try {
            var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetLockPassword",
                                        new Variant ("(ss)", current, fresh), new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 5000);
            status.label = reply.get_child_value (0).get_string ();
            this.values.insert ("HasLockPassword", fresh != "" ? "true" : "false");
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = error.message;
        }
    }

    private void updates_page () {
        bool self_updating = this.values.lookup ("SelfUpdating") == "true";
        var installed = panel ("Installed system");
        if (ready) {
            add_note (installed, "%s  ·  %s".printf (this.values.lookup ("InstalledVersion") ?? "", this.values.lookup ("InstallKind") ?? ""));
            if (self_updating) {
                toggle (installed, "Check for Crimson Banner OS updates automatically", "AutoUpdateCheck");
                var last = this.values.lookup ("LastUpdateCheck") ?? "";
                if (last != "") add_note (installed, "Last checked " + last);
                if (this.values.lookup ("HasUpdateFeed") == "true" || sample) installed.append (new ReleaseCheck (bus));
                // where releases are announced: a GitHub "releases/latest" address; empty is the build's own
                var source = new Gtk.Entry ();
                source.text = this.values.lookup ("UpdateUrl") ?? "";
                source.placeholder_text = "The build's own (https://api.github.com/repos/…/releases/latest)";
                source.hexpand = true;
                source.update_property (Gtk.AccessibleProperty.LABEL, "Update source", -1);
                var keep = new Gtk.Button.with_label ("Save");
                keep.clicked.connect (() => {
                    if (set_setting ("UpdateUrl", source.text.strip ())) status.label = "Update source saved.";
                    else status.label = "Write an https:// address, or leave it empty for the build's own.";
                });
                source.activate.connect (() => keep.clicked ());
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                row.append (source);
                row.append (keep);
                installed.append (settings_labelled_row ("Update source", row));
                string skipped = this.values.lookup ("SkippedVersion") ?? "";
                if (skipped != "") {
                    var unskip = new Gtk.Button.with_label ("Don't skip it");
                    unskip.clicked.connect (() => { if (set_setting ("SkippedVersion", "")) unskip.sensitive = false; });
                    installed.append (settings_labelled_row ("Skipped version " + skipped, unskip));
                }
            }
        }
        if (!self_updating) panel ("Update channel").append (new ChannelControls (sample));
        panel ("System packages").append (new PackageUpdates (sample));
    }

    // The same card as section (): a heading above it, the rows inside.
    private Gtk.Box panel (string title) {
        section (title);
        group.set_spacing (12);
        return group;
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
            string detail;
            if (this.values.lookup ("SessionManagesIdle") == "false") detail = "Your host desktop manages the screen and sleep timers for this session.";
            else if (inhibitors == "") detail = "Video playback can keep the screen on.";
            else detail = "Keeping the screen on right now: " + inhibitors + ".";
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
