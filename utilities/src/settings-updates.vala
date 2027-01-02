// SPDX-License-Identifier: GPL-3.0-or-later
// Software Updates: which channel Crimson Banner OS updates from, and the system's waiting packages. On Arch the list
// comes from checkupdates (pacman-contrib, which never touches the system's own package lists) and Software installs
// them, with the programs' own updates; elsewhere Core reads PackageKit and pkcon installs them.

// Keep the existing privileged clients and their time limits outside Core.
// Closing a client does not prove that a system transaction was rolled back.
private async void package_operation (string[] argv, uint seconds) throws Error {
    Subprocess client;
    try {
        var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
        launcher.setenv ("LC_ALL", "C", true);
        client = launcher.spawnv (argv);
    } catch (Error e) {
        throw new IOError.FAILED ("Could not start the package manager.");
    }
    uint timer = 0;
    timer = Timeout.add_seconds (seconds, () => {
        timer = 0;
        client.force_exit ();
        return Source.REMOVE;
    });
    try {
        yield client.wait_async ();
        if (timer == 0) throw new IOError.TIMED_OUT ("The request timed out. Check its status before retrying.");
        if (!client.get_successful ()) throw new IOError.FAILED ("The package manager did not confirm the change.");
    } finally {
        if (timer != 0) Source.remove (timer);
    }
}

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
            yield package_operation ({ pkexec, helper, "channel", testing ? "testing" : "releases" }, 300);
            note.label = testing ? TESTING_NOTE : RELEASES_NOTE;
            status.label = "Switched. Check for updates below to get it.";
        } catch (Error error) {
            status.label = error.message;
        }
        yield load ();
    }
}

private class PackageUpdates : Gtk.Box {
    private Gtk.Label summary = new Gtk.Label ("");
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Button check = Crimson.pill ("Check now");
    private Gtk.Button install = Crimson.pill ("Install updates");
    private Gtk.Label status = Utility.status_line ();
    private Crimson.Core.UpdateDiscovery discovery = new Crimson.Core.UpdateDiscovery ();
    private Gtk.Label verified = Crimson.muted ("");
    private string? pkcon;
    private bool pacman;
    private bool sample;

    public PackageUpdates (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.sample = sample;
        pacman = discovery.arch.available;
        pkcon = Environment.find_program_in_path ("pkcon");
        summary.xalign = 0;
        summary.wrap = true;
        append (summary);
        verified.xalign = 0;
        verified.wrap = true;
        verified.visible = !sample;
        append (verified);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (pacman) install.label = "Install in Software";
        install.add_css_class ("accent");
        install.tooltip_text = pacman ? "Software installs them, with your programs' own updates" : "PackageKit installs them; you'll be asked for the administrator password";
        check.clicked.connect (() => { if (!sample) load.begin (); });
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

    private void show_verification (DateTime? time) {
        verified.label = time == null ? "No successful check recorded." :
            "Last verified " + time.to_local ().format ("%x %X") + ".";
    }

    private async void load () {
        clear_rows (list);
        install.sensitive = false;
        check.sensitive = false;
        summary.label = "Checking…";
        show_verification (discovery.last_verified ());
        Crimson.Core.UpdateReport report;
        try { report = yield discovery.check (); }
        catch (IOError e) { check.sensitive = true; return; }
        check.sensitive = true;
        show_verification (report.last_verified);
        var count = report.packages.length;
        switch (report.state) {
        case Crimson.Core.UpdateState.FRESH:
            if (count == 0) summary.label = "The system is up to date.";
            else if (count == 1) summary.label = "1 update is waiting.";
            else summary.label = "%d updates are waiting.".printf (count);
            break;
        case Crimson.Core.UpdateState.CACHED:
            summary.label = "Last sync: %d pending. ".printf (count) +
                (pacman ? "Install pacman-contrib for a fresh check." : "PackageKit could only read the cached list.");
            break;
        case Crimson.Core.UpdateState.OFFLINE:
            summary.label = "You’re offline. Check again when connected.";
            break;
        case Crimson.Core.UpdateState.UNAVAILABLE:
            summary.label = "PackageKit is unavailable. Install it to check for updates here.";
            break;
        case Crimson.Core.UpdateState.FAILED:
            summary.label = "Couldn’t check for updates. Try again later.";
            break;
        }
        for (int i = 0; i < int.min (count, 60); i++) {
            var update = report.packages[i];
            list.append (package_line (pacman ? "%s %s → %s".printf (update.name, update.installed, update.version) :
                "%s %s%s".printf (update.name, update.version, update.security ? " (security)" : "")));
        }
        if (count > 60) list.append (package_line ("…and %d more.".printf (count - 60)));
        if (pacman && !discovery.arch.can_install)
            status.label = "Installing updates requires pkexec.";
        else if (pacman && Environment.find_program_in_path ("crimson-software") == null)
            status.label = "Software isn't installed (crimson-software).";
        else if (!pacman && pkcon == null && count > 0)
            status.label = "Installing updates requires pkcon.";
        else
            install.sensitive = pacman || count > 0;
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
            yield package_operation ({ pkcon, "update", "--noninteractive", "-y" }, 3600);
            status.label = "Updates installed. Restart if the kernel or graphics drivers were among them.";
        } catch (Error error) { status.label = error.message; }
        yield load ();
    }
}
