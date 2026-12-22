// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-quizzes: write questions once, then practise them, present them to a group or print them.
//   crimson-quizzes [FILE]              open a quiz (otherwise the list of yours)
//   crimson-quizzes --example           a made-up quiz to try it with; nothing is saved
//   crimson-quizzes --page NAME         start on a page: quizzes, questions, question, practise, answer (a card turned over), present, presenting, present-answer, print
//   crimson-quizzes --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-quizzes --size WxH          the window's size (with --screenshot)
//   crimson-quizzes --light             light, whatever the desktop says (with --screenshot)
using Quizzes;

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
            print ("crimson-quizzes [FILE] [--example] [--page NAME] [--screenshot FILE] [--size WxH] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) file = args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Quizzes", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        var win = new QuizWindow (app, use_example ? example () : null);
        if (width > 0 && height > 0) win.set_default_size (width, height);
        if (file != null) win.open_path (file);
        if (start != null) win.start_on (start);
        win.present ();
        if (shot != null) Timeout.add (2500, () => {
            Crimson.save_screenshot (win.presenter != null ? (Gtk.Window) win.presenter : win, shot);
            app.quit ();
            return Source.REMOVE;
        });
    });
    return app.run (new string[] { args[0] });
}
