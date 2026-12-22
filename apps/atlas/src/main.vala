// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-atlas: Atlas. It goes online only to list the maps and download the one a person picks; no telemetry.
//   crimson-atlas [FILE.map]            open Atlas, with a Mapsforge map given (copied in with the others)
//   crimson-atlas --sample PAGE         the example island: map, map-search, map-street, map-route, map-measure, maps, about; nothing saved
//   crimson-atlas --palette day|night   the map's colours (with --sample)
//   crimson-atlas --screenshot FILE     draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-atlas --light               light, whatever the desktop says (with --screenshot)
using Atlas;

int main (string[] args) {
    bool light = false;
    string? shot = null, file = null, sample = null, palette = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--sample" && i + 1 < args.length) sample = args[++i];
        else if (args[i] == "--palette" && i + 1 < args.length) palette = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-atlas [FILE.map] [--sample map|map-search|map-street|map-route|map-measure|maps|about] [--palette day|night] [--screenshot FILE] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("-")) file = args[i];
    }

    var app = new Gtk.Application ("org.redstaros.Atlas", ApplicationFlags.NON_UNIQUE);
    string? sample_dir = null;
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        AtlasWindow win;
        if (sample != null) {
            try { sample_dir = DirUtils.make_tmp ("atlas-sample-XXXXXX"); }
            catch (Error e) { printerr ("%s\n", e.message); app.quit (); return; }
            win = new AtlasWindow (app, new MapStore (sample_dir), true);
            if (palette != null) win.use_colours (palette);
            win.sample (sample);
        } else {
            var store = new MapStore ();
            string? open = null;
            if (file != null && FileUtils.test (file, FileTest.IS_REGULAR) && MapFile.is_map_file (file)) {
                try {
                    DirUtils.create_with_parents (store.folder, 0755);
                    var dest = Path.build_filename (store.folder, Path.get_basename (file));
                    var from = File.new_for_path (file);
                    var to = File.new_for_path (dest);
                    if (!from.equal (to)) from.copy (to, FileCopyFlags.OVERWRITE);
                    open = dest;
                } catch (Error e) { printerr ("%s couldn't be copied in: %s\n", file, e.message); }
            }
            win = new AtlasWindow (app, store);
            if (open != null) {
                var o = open;
                Idle.add (() => { win.open_map (o); return GLib.Source.REMOVE; });
            }
        }
        win.present ();
        if (shot != null) Timeout.add (3000, () => { Crimson.save_screenshot (win, shot); app.quit (); return GLib.Source.REMOVE; });
    });
    var r = app.run (new string[] { args[0] });
    if (sample_dir != null) {
        try { new Subprocess.newv ({ "rm", "-rf", sample_dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    }
    return r;
}
