// SPDX-License-Identifier: GPL-3.0-or-later
// Software Updates: which channel Crimson Banner OS updates from, and the system's waiting packages. On Arch the list
// comes from checkupdates (pacman-contrib, which never touches the system's own package lists) and Software installs
// them, with the programs' own updates; elsewhere PackageKit (pkcon) lists and installs them.

private class ChannelControls : Gtk.Box {
    private const string RELEASES_NOTE = "Each release, once it's been checked.";
    private const string TESTING_NOTE = "The newest changes, a few days or weeks before a release, and less checked: something may break. Going back to releases keeps the newer build until the next release overtakes it.";
    private Gtk.DropDown channel = new Gtk.DropDown.from_strings ({ "Releases (recommended)", "Testing: builds of main, before they're released" });
    private Gtk.Label note = Crimson.muted ("Looking…");
    private Gtk.Label status = Utility.status_line ();
    private string? helper;
    private bool loading = true;
    private bool sample;

    public ChannelControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.sample = sample;
        helper = Environment.find_program_in_path ("crimson-repo");
        channel.halign = Gtk.Align.START;
        channel.sensitive = false;
        channel.update_property (Gtk.AccessibleProperty.LABEL, "Update channel", -1);
        note.xalign = 0;
        note.wrap = true;
        append (channel);
        append (note);
        append (status);
        channel.notify["selected"].connect (() => { if (!loading) change.begin (channel.selected == 1); });
        if (sample) {
            channel.selected = 0;
            channel.sensitive = true;
            note.label = RELEASES_NOTE;
            return;
        }
        load.begin ();
    }

    private async void load () {
        loading = true;
        if (helper == null) {
            channel.visible = false;
            note.label = "The update channel can't be read here (crimson-repo is missing).";
            return;
        }
        string state = "";
        try { state = (yield settings_command ({ helper, "channel" })).strip (); } catch (Error error) { }
        switch (state) {
        case "releases":
        case "testing":
            channel.selected = state == "testing" ? 1 : 0;
            channel.sensitive = true;
            note.label = state == "testing" ? TESTING_NOTE : RELEASES_NOTE;
            break;
        case "disabled":
            channel.visible = false;
            note.label = "Updates from Crimson Banner OS's repository are off (sudo crimson-repo enable os turns them on).";
            break;
        case "local":
            channel.visible = false;
            note.label = "This system installs your own builds (./install-arch.sh), so it has no channel: ./install-arch.sh --pull updates it.";
            break;
        default:
            channel.visible = false;
            note.label = "The update channel can't be read here.";
            break;
        }
        loading = false;
    }

    private async void change (bool testing) {
        if (sample) return;
        var pkexec = Environment.find_program_in_path ("pkexec");
        if (pkexec == null || helper == null) { status.label = "pkexec or crimson-repo is missing."; return; }
        channel.sensitive = false;
        status.label = "Switching… (you'll be asked for the administrator password)";
        try {
            yield settings_command ({ pkexec, helper, "channel", testing ? "testing" : "releases" }, 300);
            note.label = testing ? TESTING_NOTE : RELEASES_NOTE;
            status.label = "Switched. Check for updates below to get it.";
        } catch (Error error) {
            status.label = "The channel wasn't changed: " + error.message;
        }
        yield load ();
    }
}

private class PackageUpdates : Gtk.Box {
    private Gtk.Label summary = new Gtk.Label ("");
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Button check = new Gtk.Button.with_label ("Check now");
    private Gtk.Button install = new Gtk.Button.with_label ("Install updates");
    private Gtk.Label status = Utility.status_line ();
    private string? checkupdates;
    private string? pkcon;
    private bool pacman;
    private bool sample;

    public PackageUpdates (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.sample = sample;
        pacman = Environment.find_program_in_path ("pacman") != null && Environment.find_program_in_path ("pkexec") != null;
        checkupdates = Environment.find_program_in_path ("checkupdates");
        pkcon = Environment.find_program_in_path ("pkcon");
        summary.xalign = 0;
        summary.wrap = true;
        append (summary);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (pacman) install.label = "Install in Software";
        install.add_css_class ("suggested-action");
        install.tooltip_text = pacman ? "Software installs them, with your programs' own updates" : "PackageKit installs them; you'll be asked for the administrator password";
        check.clicked.connect (() => load.begin ());
        install.clicked.connect (() => install_updates.begin ());
        actions.append (check);
        actions.append (install);
        append (actions);
        append (status);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.max_content_height = 220;
        scroll.propagate_natural_height = true;
        scroll.child = list;
        append (scroll);
        if (sample) {
            summary.label = "3 updates are waiting.";
            foreach (var line in new string[] { "linux 6.18.43-1 → 6.18.44-1", "mesa 1:25.3.1-1 → 1:25.3.2-1", "crimson-banner-shell 26.12.2-1 → 26.12.3-1" })
                list.append (package_line (line));
            return;
        }
        load.begin ();
    }

    private static Gtk.Widget package_line (string text) {
        var l = new Gtk.Label (text);
        l.xalign = 0;
        l.add_css_class ("caption");
        l.selectable = true;
        l.ellipsize = Pango.EllipsizeMode.END;
        return l;
    }

    private async void load () {
        clear_rows (list);
        install.sensitive = false;
        if (!pacman && pkcon == null) {
            summary.label = "Install PackageKit to see and install the system's updates here.";
            check.visible = false;
            install.visible = false;
            return;
        }
        if (pacman && checkupdates == null) {
            summary.label = "Install pacman-contrib to see the waiting updates here; Software installs them either way.";
            check.visible = false;
            install.sensitive = true;
            return;
        }
        check.sensitive = false;
        summary.label = "Checking…";
        string[] lines = {};
        try {
            if (pacman) {
                // checkupdates exits 2 when nothing's waiting
                try {
                    var output = yield settings_command ({ checkupdates }, 120);
                    foreach (var line in output.split ("\n")) if (line.strip () != "") lines += line.strip ().replace (" -> ", " → ");
                } catch (Error error) {
                    if (error.message != "The system command failed.") throw error;
                }
            } else {
                var output = yield settings_command ({ pkcon, "get-updates", "--plain", "--noninteractive" }, 120);
                bool results = false;
                foreach (var line in output.split ("\n")) {
                    if (line.has_prefix ("Results:")) { results = true; continue; }
                    if (results && line.strip () != "") lines += line.strip ();
                }
            }
            if (lines.length == 0) summary.label = "The system is up to date.";
            else if (lines.length == 1) summary.label = "1 update is waiting.";
            else summary.label = "%d updates are waiting.".printf (lines.length);
            int shown = 0;
            foreach (var line in lines) {
                if (shown++ == 60) { list.append (package_line ("…and %d more.".printf (lines.length - 60))); break; }
                list.append (package_line (line));
            }
            install.sensitive = lines.length > 0 || pacman;
        } catch (Error error) {
            summary.label = "Couldn’t check: " + error.message;
            install.sensitive = pacman;
        }
        check.sensitive = true;
    }

    private async void install_updates () {
        if (sample) return;
        if (pacman) {
            var software = Environment.find_program_in_path ("crimson-software");
            if (software == null) { status.label = "Software isn't installed (crimson-software)."; return; }
            try { new Subprocess.newv ({ software, "--updates" }, SubprocessFlags.NONE); }
            catch (Error error) { status.label = "Couldn’t open Software: " + error.message; }
            return;
        }
        install.sensitive = false;
        check.sensitive = false;
        status.label = "Installing… (you'll be asked for the administrator password)";
        try {
            yield settings_command ({ pkcon, "update", "--noninteractive", "-y" }, 3600);
            status.label = "Updates installed. Restart if the kernel or graphics drivers were among them.";
        } catch (Error error) { status.label = "The updates weren't installed: " + error.message; }
        yield load ();
    }
}
