// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-folio: read, comment on, fill in, sign, redact and arrange PDFs.
//   crimson-folio [FILE…]                open PDFs, each in a window of its own
//   crimson-folio --example              a made-up document to try it with; it's never saved over anything
//   crimson-folio --page NAME            with the example: comment, sign, pages, redact, find, bookmarks, comments, signature…
//   crimson-folio --screenshot FILE      draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-folio --size WxH             the window's size (with --screenshot)
//   crimson-folio --light                light, whatever the desktop says (with --screenshot)
using Folio;

int main (string[] args) {
    bool use_example = false, light = false;
    string? shot = null, start = null;
    string[] files = {};
    int width = 0, height = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--size" && i + 1 < args.length) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-folio [FILE…] [--example] [--page NAME] [--screenshot FILE] [--size WxH] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) files += args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Folio", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        FolioWindow? win = null;
        for (int i = 0; i < int.max (1, files.length); i++) {
            var w = new FolioWindow (app);
            if (width > 0 && height > 0) w.set_default_size (width, height);
            if (win == null) win = w;
            w.present ();
            if (files.length > 0) w.open_file.begin (File.new_for_commandline_arg (files[i]));
        }
        if (use_example) win.open_example.begin (start);
        if (shot != null) Timeout.add (4000, () => {
            Crimson.save_screenshot (Crimson.last_ask ?? win, shot);
            app.quit ();
            return GLib.Source.REMOVE;
        });
    });
    return app.run (new string[] { args[0] });
}
