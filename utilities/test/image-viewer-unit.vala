// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/image-viewer", () => {
        try {
            yes (is_image ("a.JPG") && is_image ("b.webp") && !is_image ("c.txt") && !is_image ("png"), "pictures by their ending");
            var dir = DirUtils.make_tmp ("viewer-XXXXXX");
            foreach (var n in new string[] { "b.png", "A.jpg", "notes.txt", ".hidden.png", "c.gif" })
                FileUtils.set_contents (Path.build_filename (dir, n), "x");
            var found = images_in (dir);
            eq (found.length.to_string (), "3", "three pictures, hidden ones left out");
            eq (Path.get_basename (found[0]), "A.jpg", "by name, capitals aside");
            eq (Path.get_basename (found[2]), "c.gif", "by name");
            eq (images_in (dir, 2).length.to_string (), "2", "at most as many as asked");
            try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }

            int rot; bool h, v;
            orientation (6, out rot, out h, out v);
            yes (rot == 90 && !h && !v, "EXIF 6: turned right");
            orientation (5, out rot, out h, out v);
            yes (rot == 270 && h && !v, "EXIF 5: flipped, then turned left");
            orientation (1, out rot, out h, out v);
            yes (rot == 0 && !h && !v, "EXIF 1: as it is");

            yes (fit_zoom (4000, 2000, 0, 1000, 1000, false) == 0.25, "a large picture shrinks to fit");
            yes (fit_zoom (400, 200, 0, 1000, 1000, false) == 1, "fit: a small one stays its size");
            yes (fit_zoom (400, 200, 0, 1000, 1000, true) == 2.5, "zoom to fit: a small one fills");
            yes (fit_zoom (2000, 1000, 90, 1000, 1000, false) == 0.5, "sideways: its height across");
            yes (clamp_zoom (100) == 32 && clamp_zoom (0) == 0.02, "zoom kept to 2%–3200%");
            eq (zoom_text (0.8649), "86%", "zoom as a percentage");
            eq (size_text (500), "1 KB", "at least a kilobyte");
            eq (size_text (655360), "640 KB", "kilobytes");
            eq (size_text (2516582), "2.4 MB", "megabytes, one place, with a point");
            eq (size_text (3145728), "3 MB", "no .0");
        } catch (Error e) { error (e.message); }
    });

    return Test.run ();
}
