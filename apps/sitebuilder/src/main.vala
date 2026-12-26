// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-sitebuilder: makes the pages of a signed site by typing on them.
//   crimson-sitebuilder [FOLDER]            open a site (otherwise the list of them)
//   crimson-sitebuilder --example           a made-up branch's site to try it with, in a folder that's deleted at the end
//   crimson-sitebuilder --page NAME         with the example: part, site, page2, new, try or publish
//   crimson-sitebuilder --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-sitebuilder --size WxH          the window's size (with --screenshot)
//   crimson-sitebuilder --light             light, whatever the desktop says (with --screenshot)
using SiteBuilder;

void clear (string dir) {
    try {
        var d = Dir.open (dir);
        unowned string? n;
        while ((n = d.read_name ()) != null) {
            var p = Path.build_filename (dir, n);
            if (FileUtils.test (p, FileTest.IS_DIR) && !FileUtils.test (p, FileTest.IS_SYMLINK)) clear (p); else FileUtils.unlink (p);
        }
    } catch (Error e) { }
    DirUtils.remove (dir);
}

int main (string[] args) {
    bool use_example = false, light = false;
    string? shot = null, folder = null, start = null;
    int width = 0, height = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--size" && i + 1 < args.length) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-sitebuilder [FOLDER] [--example] [--page NAME] [--screenshot FILE] [--size WxH] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) folder = args[i];
    }

    string? temp = null;
    var app = new Gtk.Application ("org.redstaros.SiteBuilder", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        dress ();
        var win = new BuilderWindow (app);
        if (width > 0 && height > 0) win.set_default_size (width, height);
        if (use_example) try {
            temp = DirUtils.make_tmp ("crimson-sitebuilder-XXXXXX");
            win.open_new (Starts.example (), temp);
            switch (start) {
            case "part": win.choose (1, true); break;
            case "site": win.show_whole (); break;
            case "page2": win.go_page (1); break;
            case "new": win.open_new (Starts.make ("Ashford Tenants' Union", 0), temp); break;
            case "try": Timeout.add (1200, () => { win.lookup_action ("try").activate (null); return Source.REMOVE; }); break;
            case "publish":             // with something to find
                win.go_page (0);
                win.insert ("picture");
                win.page.parts[0].values["date"] = "2020-01-14";
                win.changed ();
                win.publish ();
                break;
            }
        } catch (Error e) { printerr ("sitebuilder: %s\n", e.message); }
        else if (folder != null) win.open_folder (File.new_for_commandline_arg (folder).get_path () ?? folder);
        win.present ();
        if (shot != null) Timeout.add (start == "try" ? 4500 : 3000, () => {
            Gtk.Window what = win;
            foreach (var t in Gtk.Window.list_toplevels ()) if (t is PublishWindow) what = (Gtk.Window) t;
            // (a window that's about to be laid out again gives no picture at that moment: WebKit's scroll bar fades for some seconds)
            int tries = 0;
            Timeout.add (100, () => {
                if (!Crimson.save_screenshot (what, shot) && ++tries < 30) return Source.CONTINUE;
                app.quit ();
                return Source.REMOVE;
            });
            return Source.REMOVE;
        });
    });
    int done = app.run (new string[] { args[0] });
    if (temp != null) clear (temp);
    return done;
}
