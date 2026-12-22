// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-theater: Theater Mode, the person's films, shows, music, pictures and sites from the couch. It goes online
// only for the sites they open, and then for the ad blocker's lists; no telemetry, no looking films up.
//   crimson-theater                      open it, over the whole screen
//   crimson-theater --window             in a window (F11 changes it)
//   crimson-theater --sample PAGE        an example library: home, films, shows, show, music, album, pictures, web,
//                                        directory, settings, found, options, keyboard, film, empty; nothing read or saved
//   crimson-theater --press "down ok"    with --sample: presses these (up, down, left, right, ok, back, options, next)
//                                        and prints where that leads
//   crimson-theater --screenshot FILE    draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-theater --size WxH           the window at that size (1280x720 otherwise)
using Theater;

[CCode (cname = "theater_add_face")]
extern void add_face ();

int main (string[] args) {
    bool windowed = false;
    int width = 0, height = 0;
    string? shot = null, sample = null, press = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--window") windowed = true;
        else if (args[i] == "--size" && i + 1 < args.length) { args[++i].scanf ("%dx%d", out width, out height); windowed = true; }
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--sample" && i + 1 < args.length) { sample = args[++i]; windowed = true; }
        else if (args[i] == "--press" && i + 1 < args.length) press = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-theater [--window] [--size WxH] [--sample PAGE] [--press KEYS] [--screenshot FILE]\n");
            return 0;
        }
    }
    add_face ();
    unowned string[]? none = null;
    Gst.init (ref none);
    Environment.set_application_name ("Theater Mode");
    // one at a time: a second start brings the first forward
    var app = new Gtk.Application ("org.redstaros.Theater", sample != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
    TheaterWindow? win = null;
    app.activate.connect (() => {
        if (win != null) { win.present (); return; }
        var choices = new Choices ();
        choices.keep = sample == null;
        int w = width > 0 ? width : 1280, h = height > 0 ? height : 720;
        if (!windowed) {
            var m = (Gdk.Monitor?) Gdk.Display.get_default ().get_monitors ().get_item (0);
            if (m != null) { w = m.geometry.width; h = m.geometry.height; }
        }
        Look.fit (w, h);
        win = new TheaterWindow (app, choices, sample != null);
        win.set_default_size (w, h);
        if (!windowed) win.fullscreen ();
        win.present ();
        if (sample == null) {
            win.begin ();
            win.look_again ();
        } else {
            try { if (sample != "empty") Sample.fill (win); } catch (Error e) { printerr ("theater: %s\n", e.message); }
            win.show_sample (sample);
            if (press != null) Timeout.add (700, () => {
                win.press_all (press);
                Timeout.add (500, () => { print ("%s\n", win.standing ()); if (shot == null) app.quit (); return Source.REMOVE; });
                return Source.REMOVE;
            });
        }
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return Source.REMOVE; });
    });
    int status = app.run (new string[] { args[0] });
    Sample.clear ();
    return status;
}
