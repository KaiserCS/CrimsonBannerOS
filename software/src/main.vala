// SPDX-License-Identifier: GPL-3.0-or-later
// Software, the software centre.
//   crimson-software [--search WORDS | --updates] [--sample PAGE] [--screenshot FILE] [--light]
//   --search WORDS     opens on a search (the Start menu's "Find … in Software")
//   --updates          opens on Updates (Settings → Software Updates, the shell's notice of updates waiting)
//   --sample PAGE      sample programs, on a page: explore, crimson, arch, aur, flatpak, appimage, installed, updates,
//                      search, detail, aur-detail, review (an AUR package's build scripts), not-free or busy
//   --screenshot FILE  draws the window to FILE (PNG) once it's on screen, then closes (CI's check)
//   --light            light, whatever the desktop says
int main (string[] args) {
    bool light = false, updates = false;
    string? sample = null, shot = null, search = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--sample" && i + 1 < args.length) sample = args[++i];
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--search" && i + 1 < args.length) search = args[++i];
        else if (args[i] == "--updates") updates = true;
    }
    var app = new Gtk.Application ("org.redstaros.Software",
        sample != null || shot != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.HANDLES_COMMAND_LINE);
    Software.Window? win = null;
    app.activate.connect (() => {
        if (win != null) { win.present (); return; }
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        Software.add_css ();
        win = new Software.Window (app, sample);
        win.present ();
        if (search != null) win.search_for (search);
        else if (updates) win.show_updates ();
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return Source.REMOVE; });
    });
    // a second start (the Start menu's search, while Software is open): the running one searches
    app.command_line.connect ((cl) => {
        var argv = cl.get_arguments ();
        string? q = null;
        bool up = false;
        for (int i = 1; i < argv.length; i++) {
            if (argv[i] == "--search" && i + 1 < argv.length) q = argv[++i];
            else if (argv[i] == "--updates") up = true;
        }
        app.activate ();
        if (win != null) {
            if (q != null) win.search_for (q);
            else if (up) win.show_updates ();
        }
        return 0;
    });
    if (sample != null || shot != null) {
        string[] only = { args[0] };
        return app.run (only);
    }
    return app.run (args);
}
