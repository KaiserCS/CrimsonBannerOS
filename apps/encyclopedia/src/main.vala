// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-encyclopedia: Encyclopedia. It goes online only for the list of encyclopedias and to download one; no telemetry.
//   crimson-encyclopedia [FILE.zim]         open Encyclopedia, with a ZIM file given (used where it is)
//   crimson-encyclopedia --sample FILE.zim  that file alone, nothing saved (test/make-example.vala writes one)
//     --page PAGE                           home, article, search, saved, get, about, none
//     --article ADDRESS, --search WORDS     what to show there
//     --list FILE                           a list of encyclopedias saved from Kiwix, for --page get
//   crimson-encyclopedia --screenshot FILE  draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//     --size WxH, --light                   the window's size; light, whatever the desktop says
using Encyclopedia;

int main (string[] args) {
    bool light = false;
    string? shot = null, file = null, sample = null, list = null;
    string page = "home", address = "Encyclopedia", words = "press";
    int width = 0, height = 0;
    for (int i = 1; i < args.length; i++) {
        bool more = i + 1 < args.length;
        if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && more) shot = args[++i];
        else if (args[i] == "--size" && more) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--sample" && more) sample = args[++i];
        else if (args[i] == "--page" && more) page = args[++i];
        else if (args[i] == "--article" && more) { page = "article"; address = args[++i]; }
        else if (args[i] == "--search" && more) { page = "search"; words = args[++i]; }
        else if (args[i] == "--list" && more) list = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-encyclopedia [FILE.zim] [--sample FILE.zim] [--page home|article|search|saved|get|about|none] [--article ADDRESS] [--search WORDS] [--list FILE] [--screenshot FILE] [--size WxH] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("-")) file = args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Encyclopedia", sample != null || shot != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.HANDLES_OPEN);
    int status = 0;
    EncyclopediaWindow? win = null;
    app.startup.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        EncyclopediaWindow.light_asked = light;
    });
    app.activate.connect (() => {
        if (win != null) { win.present (); return; }
        var library = sample != null ? new Library.only (page == "none" ? null : sample) : new Library ();
        win = new EncyclopediaWindow (app, library, new Kiwix ());
        ((Gtk.Widget) win).destroy.connect (() => win = null);
        if (width > 0 && height > 0) win.set_default_size (width, height);
        win.present ();
        if (sample != null && page != "none") {
            if (library.books.length == 0) { printerr ("%s\n", library.troubles.length > 0 ? library.troubles[0] : "no file"); status = 1; app.quit (); return; }
            var b = library.books[0];
            switch (page) {
            case "article": win.open_article (b, address); break;
            case "search": win.search.text = words; win.look_for (); break;
            case "saved":
                foreach (var t in new string[] { "Bread", "Tide", "Eight-hour_day" }) try { library.keep_article (b, t, t.replace ("_", " ")); } catch (Error e) { }
                win.show_page ("saved");
                break;
            case "get": case "about": win.show_page (page); break;
            default: break;
            }
        }
        if (list != null) try {
            string xml;
            FileUtils.get_contents (list, out xml);
            var offers = Kiwix.arrange (Kiwix.read_list (xml));
            win.get_page.show_offers (offers);
            if (offers.length > 1) win.get_page.show_work (offers[1].editions[0], offers[1].editions[0].size / 3, offers[1].editions[0].size, false);
        } catch (Error e) { printerr ("%s: %s\n", list, e.message); status = 1; }
        // (a slow machine may still be loading the article, or between two layouts: looked at again for ten seconds)
        int looks = 0;
        if (shot != null) Timeout.add (3000, () => {
            Timeout.add (500, () => {
                bool last = ++looks >= 20;
                if (win.article.web.is_loading && !last) return Source.CONTINUE;
                bool drawn = Crimson.save_screenshot (win, shot);
                if (!drawn && !last) return Source.CONTINUE;
                if (!drawn) status = 1;
                app.quit ();
                return Source.REMOVE;
            });
            return Source.REMOVE;
        });
    });
    app.open.connect ((files) => {
        app.activate ();
        foreach (var f in files) if (f.get_path () != null) win.open_file.begin (f.get_path ());
    });
    int ran = app.run (file != null ? new string[] { args[0], file } : new string[] { args[0] });
    return status != 0 ? status : ran;
}
