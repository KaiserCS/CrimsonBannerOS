// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-installer: puts Crimson Banner OS on a disk, from the live system (ROADMAP, 5).
//   crimson-installer                       the installer
//   crimson-installer --test-plan FILE      fills its fields from FILE (KEY=VALUE lines: disk, layout=erase, fs, fullname, user,
//                                           password, hostname, autologin, keyboard, timezone), goes through the
//                                           pages and installs; exits 0 once installed, 1 if not (the ISO's test)
//   crimson-installer --sample [PAGE]       a page with sample choices, touching nothing: region, disk, alongside,
//                                           encrypted, manual, account, review, installing, done or failed
//   ... --screenshot FILE                   that page drawn to FILE (PNG), then closed (CI's check)
using Installer;

int main (string[] args) {
    string? plan_file = null;
    string? shot = null;
    string page = "region";
    var mode = Mode.NORMAL;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--test-plan" && i + 1 < args.length) { plan_file = args[++i]; mode = Mode.TEST; }
        else if (args[i] == "--sample") {
            mode = Mode.SAMPLE;
            if (i + 1 < args.length && !args[i + 1].has_prefix ("-")) page = args[++i];
        }
        else if (args[i] == "--screenshot" && i + 1 < args.length) { shot = args[++i]; if (mode == Mode.NORMAL) mode = Mode.SAMPLE; }
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-installer: puts Crimson Banner OS on this computer's disk.\n" +
                   "  --test-plan FILE   erase the named disk in FILE (requires layout=erase for the ISO test)\n" +
                   "  --sample [PAGE]    a page with sample choices: region, disk, keep-windows, alongside, encrypted, manual, manual-review, manual-change, account, review, installing, done, failed\n" +
                   "  --screenshot FILE  draw it to FILE, then close\n");
            return 0;
        }
        else { printerr ("crimson-installer: what's %s? (--help)\n", args[i]); return 2; }
    }

    var values = new HashTable<string, string> (str_hash, str_equal);
    if (plan_file != null) {
        string text;
        try { FileUtils.get_contents (plan_file, out text); }
        catch (FileError e) { printerr ("crimson-installer: %s\n", e.message); return 2; }
        foreach (var line in text.split ("\n")) {
            int eq = line.index_of_char ('=');
            if (line.strip () == "" || line.has_prefix ("#")) continue;
            if (eq <= 0) { printerr ("Malformed installer plan\n"); return 2; }
            string key = line.substring (0, eq).strip ();
            if (values.contains (key) || !(key in new string[] {"disk", "layout", "fs", "swap", "encrypt", "passphrase", "fullname", "user", "password",
                                                               "hostname", "autologin", "keyboard", "timezone", "locale", "rootpassword"})) {
                printerr ("Unknown or repeated installer setting\n");
                return 2;
            }
            values[key] = line.substring (eq + 1);
        }
        if (mode != Mode.TEST || shot != null || !values.contains ("disk") || values["disk"] == "" || values["layout"] != "erase" ||
            !((values["encrypt"] ?? "0") in new string[] {"0", "1"}) ||
            ((values["encrypt"] == "1") != values.contains ("passphrase")) ||
            !((values["swap"] ?? "auto") in Plan.SWAP) ||
            !((values["fs"] ?? "btrfs") in new string[] {"btrfs", "ext4", "xfs"}) ||
            !((values["autologin"] ?? "0") in new string[] {"0", "1"})) {
            printerr ("Invalid test plan. Specify a disk, layout=erase, a supported filesystem and valid options.\n");
            return 2;
        }
    }

    int result = 0;
    var app = new Gtk.Application ("org.redstaros.Installer", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        // always dark and always crimson: nobody has chosen a theme or an accent yet, but high contrast may be on
        Crimson.Theme.apply_mode (Crimson.Mode.DARK);
        Crimson.Theme.set_high_contrast (Crimson.Theme.high_contrast_from_settings ());
        var css = new Gtk.CssProvider ();
        css.load_from_resource ("/org/redstaros/installer/installer.css");
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
        var win = new InstallerWindow (app, mode);
        win.finished.connect ((ok, why) => {
            print (ok ? "crimson-installer: installed\n" : "crimson-installer: not installed: %s\n".printf (why));
            if (mode == Mode.TEST) { result = ok ? 0 : 1; Timeout.add_seconds (2, () => { app.quit (); return Source.REMOVE; }); }
        });
        win.present ();
        if (mode == Mode.TEST) win.run_test_plan (values);
        else if (mode == Mode.SAMPLE) win.show_sample (page);
        if (shot != null) Timeout.add (2000, () => { Crimson.save_screenshot (win.sample_dialog ?? win, shot); app.quit (); return Source.REMOVE; });
    });
    var status = app.run (new string[] { args[0] });
    return status != 0 ? status : result;
}
