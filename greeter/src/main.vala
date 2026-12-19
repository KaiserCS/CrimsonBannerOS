// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-login: Crimson Banner OS's login screen. greetd starts it (through crimson-greeter, packaging/greeter);
//   crimson-login --demo                 a preview on a running desktop: any password works, nothing is started
//   crimson-login --demo --screenshot F  the preview drawn to F (PNG) once it's on screen, then closed (CI's check)
//   crimson-login --switch-from ID --unit U  on a spare console after a desktop's Switch user (crimson-greeter-switch):
//                                        offers "Back to" logind session ID, and stops systemd unit U once switched
using CrimsonLogin;

int main (string[] args) {
    bool demo = false;
    string? shot = null;
    string? switch_from = null, unit = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--demo") demo = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) { shot = args[++i]; demo = true; }
        else if (args[i] == "--switch-from" && i + 1 < args.length) switch_from = args[++i];
        else if (args[i] == "--unit" && i + 1 < args.length) unit = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-login: Crimson Banner OS's login screen, started by greetd.\n  --demo  a preview: any password works, nothing is started\n  --screenshot FILE  the preview, drawn to FILE\n  --switch-from SESSION --unit UNIT  after Switch user: back to SESSION, stop UNIT once switched\n");
            return 0;
        }
    }
    // logind's session ids are letters and digits ("3", "c2"); anything else is ignored
    if (switch_from != null && !Regex.match_simple ("^[A-Za-z0-9]+$", switch_from)) switch_from = null;
    Greetd greetd;
    if (demo) {
        greetd = new DemoGreetd ();
    } else {
        var sock = GreetdClient.socket_path ();
        if (sock == null) {
            printerr ("crimson-login is started by greetd (GREETD_SOCK isn't set). To look at it: crimson-login --demo\n");
            return 2;
        }
        try {
            greetd = GreetdClient.connect_to (sock);
        } catch (Error e) {
            printerr ("crimson-login: can't reach greetd at %s: %s\n", sock, e.message);
            return 1;
        }
    }

    var app = new Gtk.Application ("org.redstaros.Login", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        // Crimson Banner's GTK theme, always dark here, with what only the login screen has on top
        Crimson.Theme.apply_mode (Crimson.Mode.DARK);
        var css = new Gtk.CssProvider ();
        css.load_from_string (LoginWindow.CSS);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
        var win = new LoginWindow (app, greetd, demo, switch_from, unit);
        win.present ();
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return Source.REMOVE; });
    });
    return app.run (new string[] { args[0] });
}
