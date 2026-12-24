// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-quotes: Daily Quotes, a quotation a day from the Marxist-Leninist tradition. It opens at sign-in and never
// goes online itself: "Read the source" hands the page's address to the browser.
//   crimson-quotes                      today's quotation (or the window that's open already)
//   crimson-quotes --date YYYY-MM-DD    as if it were that day
//   crimson-quotes --screenshot FILE    draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-quotes --size WxH           the window's size (with --screenshot)
//   crimson-quotes --light              light, whatever the desktop says (with --screenshot)
using Quotes;

int main (string[] args) {
    bool light = false;
    string? shot = null;
    DateTime? day = null;
    int width = 0, height = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--size" && i + 1 < args.length) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--date" && i + 1 < args.length) {
            day = new DateTime.from_iso8601 (args[++i] + "T12:00:00", new TimeZone.local ());
            if (day == null) { printerr ("crimson-quotes: %s isn't a day (YYYY-MM-DD)\n", args[i]); return 2; }
        }
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-quotes [--date YYYY-MM-DD] [--screenshot FILE] [--size WxH] [--light]\n");
            return 0;
        }
    }

    // opened at sign-in and again from Start, it's the same window; a day or a picture asked for has one of its own
    var app = new Gtk.Application ("org.redstaros.Quotes", day != null || shot != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
    int status = 0;
    app.activate.connect (() => {
        if (app.active_window != null) { app.active_window.present (); return; }
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        QuotesWindow win;
        try {
            win = new QuotesWindow (app, Collection.built_in (), day);
        } catch (Error e) {
            printerr ("crimson-quotes: %s\n", e.message);
            status = 1;
            return;
        }
        if (width > 0 && height > 0) win.set_default_size (width, height);
        win.present ();
        if (shot != null) Timeout.add (2500, () => {
            Crimson.save_screenshot (win, shot);
            app.quit ();
            return Source.REMOVE;
        });
    });
    int ran = app.run (new string[] { args[0] });
    return status != 0 ? status : ran;
}
