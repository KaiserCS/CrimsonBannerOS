// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-archive: People's Archive. It goes online only when a person searches or downloads; no telemetry.
//   crimson-archive [FILE]              open the shelf, and a book given (an EPUB or text file) on it
//   crimson-archive --sample PAGE       a sample shelf (shelf, find, sources, reader, summary); nothing fetched or saved
//   crimson-archive --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-archive --light             light, whatever the desktop says (with --screenshot)
using PeoplesArchive;

int main (string[] args) {
    bool light = false;
    string? shot = null, file = null, sample = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--sample" && i + 1 < args.length) sample = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-archive [FILE] [--sample shelf|find|sources|reader|summary] [--screenshot FILE] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("-")) file = args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Archive", ApplicationFlags.NON_UNIQUE);
    string? sample_dir = null;
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        Gtk.Window shown;
        if (sample != null) {
            Library lib;
            try {
                sample_dir = DirUtils.make_tmp ("peoples-archive-sample-XXXXXX");
                lib = Samples.shelf (sample_dir);
            } catch (Error e) { printerr ("The sample shelf couldn't be made: %s\n", e.message); app.quit (); return; }
            var win = new ArchiveWindow (app, lib, true);
            shown = win;
            if (sample == "reader" || sample == "summary") {
                ShelfBook? m = null;
                for (int i = 0; i < lib.books.length; i++) if (lib.books[i].title.has_prefix ("Manifesto")) m = lib.books[i];
                try {
                    var reader = new ReaderWindow (app, lib, m, win.settings);
                    shown = reader;
                    if (sample == "summary") Idle.add (() => { reader.sample_summary (); return GLib.Source.REMOVE; });
                }
                catch (Error e) { printerr ("%s\n", e.message); app.quit (); return; }
            } else win.sample (sample);
        } else {
            var win = new ArchiveWindow (app, new Library (Library.default_folder ()));
            shown = win;
            if (file != null && FileUtils.test (file, FileTest.IS_REGULAR)) {
                var f = file;
                Idle.add (() => { win.open_file (f); return GLib.Source.REMOVE; });
            }
        }
        shown.present ();
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (shown, shot); app.quit (); return GLib.Source.REMOVE; });
    });
    var r = app.run (new string[] { args[0] });
    if (sample_dir != null) {
        try { new Subprocess.newv ({ "rm", "-rf", sample_dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    }
    return r;
}
