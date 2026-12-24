// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-news: News, the feeds a person follows, read on this computer. It goes online only to ask feeds for their
// articles (fetch.vala); no telemetry.
//   crimson-news                        the window (a second start brings the first window forward)
//   crimson-news --follow ADDRESS       follow a site or feed, in the window that's open or a new one (Crimson Online)
//   crimson-news --sample PAGE          made-up feeds (front, unread, all, saved, feeds, empty); nothing fetched or saved
//   crimson-news --screenshot FILE      draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-news --light                light, whatever the desktop says (with --screenshot)
using News;

int main (string[] args) {
    bool light = false;
    string? shot = null, sample = null, follow = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--sample" && i + 1 < args.length) sample = args[++i];
        else if (args[i] == "--follow" && i + 1 < args.length) follow = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-news [--follow ADDRESS] [--sample front|unread|all|saved|feeds|empty] [--screenshot FILE] [--light]\n");
            return 0;
        }
    }

    // one window with one file: a second start brings the first forward (samples stand alone)
    var app = new Gtk.Application ("org.redstaros.News", sample != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
    app.activate.connect (() => {
        if (app.active_window != null) { app.active_window.present (); return; }
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        NewsWindow win;
        if (sample != null) {
            var now = new DateTime.now_utc ().to_unix ();
            var store = sample == "empty" ? new Store (null) : Samples.store (now);
            win = new NewsWindow (app, store, true);
            win.sample (sample);
        } else {
            var store = new Store (Store.default_file ());
            store.load ();
            win = new NewsWindow (app, store);
        }
        win.present ();
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return GLib.Source.REMOVE; });
    });
    // reaches the News that's open already, too
    var asked = new SimpleAction ("follow", VariantType.STRING);
    asked.activate.connect ((address) => {
        app.activate ();
        var win = app.active_window as NewsWindow;
        if (win != null) win.follow (address.get_string ());
    });
    app.add_action (asked);
    if (follow != null && sample == null) {
        try { app.register (); app.activate_action ("follow", new Variant.string (follow)); }
        catch (Error e) { printerr ("crimson-news: %s\n", e.message); return 1; }
    }
    return app.run (new string[] { args[0] });
}
