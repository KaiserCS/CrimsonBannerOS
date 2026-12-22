// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-whiteboard: draw and write with a group on pages without edges.
//   crimson-whiteboard [FILE]              open a board (otherwise the list of them)
//   crimson-whiteboard --example           a made-up board to try it with; nothing is saved
//   crimson-whiteboard --page NAME         with the example: timer, dark or full
//   crimson-whiteboard --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-whiteboard --size WxH          the window's size (with --screenshot)
//   crimson-whiteboard --light             light, whatever the desktop says (with --screenshot)
using Whiteboard;

int main (string[] args) {
    bool use_example = false, light = false;
    string? shot = null, file = null, start = null;
    int width = 0, height = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--size" && i + 1 < args.length) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-whiteboard [FILE] [--example] [--page NAME] [--screenshot FILE] [--size WxH] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) file = args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Whiteboard", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        var win = new BoardWindow (app, use_example ? example () : null);
        if (width > 0 && height > 0) win.set_default_size (width, height);
        if (file != null) win.open_path (file);
        if (start != null) win.start_on (start);
        win.present ();
        if (shot != null) Timeout.add (2500, () => {
            Crimson.save_screenshot (win, shot);
            app.quit ();
            return Source.REMOVE;
        });
    });
    return app.run (new string[] { args[0] });
}
