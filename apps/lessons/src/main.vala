// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-lessons: lay a course out as sessions, print it, date it and pass it on.
//   crimson-lessons [FILE]              open a course pack as a new course, or a course's folder (otherwise the list)
//   crimson-lessons --example           a made-up course to try it with; nothing is saved
//   crimson-lessons --page NAME         start on a page: courses, course, session, dates, print
//   crimson-lessons --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-lessons --scroll SHARE      scrolled down that share of the page, 0 to 1 (with --screenshot)
//   crimson-lessons --size WxH          the window's size (with --screenshot)
//   crimson-lessons --light             light, whatever the desktop says (with --screenshot)
using Lessons;

int main (string[] args) {
    bool use_example = false, light = false;
    string? shot = null, file = null, start = null;
    int width = 0, height = 0;
    double scroll = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--scroll" && i + 1 < args.length) scroll = double.parse (args[++i]);
        else if (args[i] == "--size" && i + 1 < args.length) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-lessons [FILE] [--example] [--page NAME] [--screenshot FILE] [--scroll SHARE] [--size WxH] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) file = args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Lessons", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        var win = new LessonsWindow (app, use_example ? example () : null);
        if (width > 0 && height > 0) win.set_default_size (width, height);
        if (file != null) win.open_path (file);
        if (start != null) win.start_on (start);
        win.present ();
        if (scroll > 0) win.scroll_to (scroll);
        if (shot != null) Timeout.add (2500, () => {
            Crimson.save_screenshot (win, shot);
            app.quit ();
            return Source.REMOVE;
        });
    });
    return app.run (new string[] { args[0] });
}
