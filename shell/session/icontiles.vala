// SPDX-License-Identifier: GPL-3.0-or-later
// The icon theme's tiles for programs with a brand of their own (branding/README.md, "The icon theme"): Firefox, Steam,
// Discord… keep their own marks, set on the same glossy graphite key as every other icon, in the person's own copy of
// the theme (~/.local/share/icons/CrimsonBanner), so the Start menu, the taskbar and every window match. Only while
// Crimson Banner is the icon theme in use; again when a program is installed, updated or removed.
//
// Here: which programs need a tile, where the copy is, and what's kept in it. The drawing is the shell's
// (src/icontiles.vala), which has GTK and Cairo.
namespace Session.IconTiles {

    /// Raised when the key's look changes: a copy made for another one (or by hand, or an older shell) is moved aside
    /// and made again. 2: the glossy key (branding/deck_art.py), December 2026.
    public const string VERSION = "2";
    /// What the shell writes in the copy to say it's its own, and which tiles it made (one icon name a line).
    public const string STAMP = ".crimson-tiles";
    public const int[] SIZES = { 32, 48, 64, 128 };

    /// The person's copy of the theme.
    public string user_dir (string? data_dir = null) {
        return Path.build_filename (data_dir ?? Environment.get_user_data_dir (), "icons", LookAndFeel.OUR_THEME);
    }

    /// The installed theme (/usr/share/icons/CrimsonBanner), or null.
    public string? system_dir (string[]? dirs = null) {
        string[] d = dirs ?? Environment.get_system_data_dirs ();
        foreach (var x in d) {
            var at = Path.build_filename (x, "icons", LookAndFeel.OUR_THEME);
            if (FileUtils.test (Path.build_filename (at, "index.theme"), FileTest.EXISTS)) return at;
        }
        return null;
    }

    /// Whether the theme draws <name> itself: a picture of its own in any of its folders.
    public bool theme_draws (string theme_dir, string name) {
        foreach (var sub in new string[] { "scalable/apps", "32x32/apps", "48x48/apps", "64x64/apps", "128x128/apps" })
            foreach (var ext in new string[] { ".svg", ".png" })
                if (FileUtils.test (Path.build_filename (theme_dir, sub, name + ext), FileTest.EXISTS)) return true;
        return false;
    }

    /// The icon names that need a tile: every installed program's Icon= that the theme doesn't draw, but not ours
    /// (they're drawn), nor an icon given as a file (not looked up in a theme), nor a name that isn't a plain file name.
    public string[] wanted (App[] apps, string theme_dir) {
        var seen = new HashTable<string, bool> (str_hash, str_equal);
        string[] names = {};
        foreach (var a in apps) {
            if (a.ours || a.icon == null) continue;
            var n = a.icon.strip ();
            if (n == "" || n.contains ("/") || n.has_prefix (".") || seen.contains (n)) continue;
            // "name.png" in Icon= is allowed by older files: the theme is asked for the name without it
            if (n.has_suffix (".png") || n.has_suffix (".svg") || n.has_suffix (".xpm")) n = n[0:n.length - 4];
            if (n == "" || seen.contains (n)) continue;
            seen.insert (n, true);
            if (!theme_draws (theme_dir, n)) names += n;
        }
        return names;
    }

    /// The stamp's lines: the version, then the tiles made.
    public string stamp_text (string[] made) {
        var sb = new StringBuilder ("version " + VERSION + "\n");
        foreach (var n in made) sb.append (n).append_c ('\n');
        return sb.str;
    }

    /// The tiles a stamp lists, or null when the copy isn't the shell's own of this version (none, another version,
    /// made by hand or by an older export).
    public string[]? read_stamp (string dir) {
        string text;
        try { if (!FileUtils.get_contents (Path.build_filename (dir, STAMP), out text)) return null; }
        catch (FileError e) { return null; }
        var lines = text.split ("\n");
        if (lines.length == 0 || lines[0].strip () != "version " + VERSION) return null;
        string[] names = {};
        for (int i = 1; i < lines.length; i++) if (lines[i].strip () != "") names += lines[i].strip ();
        return names;
    }

    /// Where a copy that isn't the shell's own goes, so nothing the person made is lost:
    /// ~/.local/share/crimson-banner/old-icon-tiles/CrimsonBanner-<time>.
    public string aside_dir (string? data_dir = null, DateTime? now = null) {
        var t = (now ?? new DateTime.now_local ()).format ("%Y%m%d-%H%M%S");
        return Path.build_filename (data_dir ?? Environment.get_user_data_dir (), "crimson-banner", "old-icon-tiles",
                                    LookAndFeel.OUR_THEME + "-" + t);
    }

    /// Makes the copy ready: one that isn't ours of this version is moved aside (not deleted), and the folders and
    /// the installed theme's index.theme put in place. Returns the tiles it already holds (to keep), or null when it
    /// couldn't be made ready.
    public string[]? prepare (string dir, string system_theme_dir, string? data_dir = null) {
        string[]? kept = null;
        if (FileUtils.test (dir, FileTest.IS_DIR)) {
            kept = read_stamp (dir);
            if (kept == null) {
                var aside = aside_dir (data_dir);
                if (DirUtils.create_with_parents (Path.get_dirname (aside), 0755) != 0) return null;
                if (FileUtils.rename (dir, aside) != 0) return null;
            }
        }
        if (kept == null) kept = {};
        foreach (var s in SIZES)
            if (DirUtils.create_with_parents (Path.build_filename (dir, "%dx%d".printf (s, s), "apps"), 0755) != 0) return null;
        try {
            string index;
            FileUtils.get_contents (Path.build_filename (system_theme_dir, "index.theme"), out index);
            FileUtils.set_contents (Path.build_filename (dir, "index.theme"), index);
        } catch (FileError e) { return null; }
        return kept;
    }

    /// Brings the shell's own copy up to the installed theme's index.theme after an update, before GTK reads either:
    /// GTK takes the copy's index for the whole theme, so an older one would hide folders the update added until
    /// prepare runs. A copy that isn't the shell's is left alone. Whether it changed anything.
    public bool refresh_index (string dir, string system_theme_dir) {
        if (read_stamp (dir) == null) return false;
        var mine = Path.build_filename (dir, "index.theme");
        string now, was = "";
        try {
            FileUtils.get_contents (Path.build_filename (system_theme_dir, "index.theme"), out now);
            if (FileUtils.test (mine, FileTest.EXISTS)) FileUtils.get_contents (mine, out was);
            if (now == was) return false;
            FileUtils.set_contents (mine, now);
        } catch (FileError e) { return false; }
        return true;
    }

    /// A tile's file at one size.
    public string tile_path (string dir, string name, int size) {
        return Path.build_filename (dir, "%dx%d".printf (size, size), "apps", name + ".png");
    }

    // ── our own pictures in the person's accent (crimson-theme icons, crimson-gtk/theme-tool.vala) ──

    /// What crimson-theme writes in the copy: "accent #RRGGBB" (or "pending" while it works), then the files it made.
    public const string ACCENT_MARK = ".crimson-accent";

    /// The accent the copy's pictures are in, or null when they're the system's crimson (or only half made).
    public string? accent_of (string dir) {
        string text;
        try { if (!FileUtils.get_contents (Path.build_filename (dir, ACCENT_MARK), out text)) return null; }
        catch (FileError e) { return null; }
        var first = text.split ("\n", 2)[0].strip ();
        return first.has_prefix ("accent #") && first.length == 14 ? first.substring (7).up () : null;
    }

    /// Whether crimson-theme has to run for an accent: the pictures are in another one, or a crimson accent finds some
    /// left over, or the installed theme changed since they were made.
    public bool accent_wanted (string dir, string accent, string system_theme_dir) {
        var mark = Path.build_filename (dir, ACCENT_MARK);
        bool crimson = accent.up () == LookAndFeel.CRIMSON.up ();
        if (!FileUtils.test (mark, FileTest.EXISTS)) return !crimson;
        if (crimson || accent_of (dir) != accent.up ()) return true;
        try {
            var made = File.new_for_path (mark).query_info (FileAttribute.TIME_MODIFIED, 0).get_modification_date_time ();
            var theirs = File.new_for_path (Path.build_filename (system_theme_dir, "index.theme"))
                             .query_info (FileAttribute.TIME_MODIFIED, 0).get_modification_date_time ();
            return theirs.compare (made) > 0;
        } catch (Error e) { return false; }
    }

    /// Takes away the tiles of programs no longer installed (or that the theme draws now).
    public void remove_unwanted (string dir, string[] kept, string[] wanted) {
        foreach (var n in kept) {
            if (n in wanted) continue;
            foreach (var s in SIZES) FileUtils.unlink (tile_path (dir, n, s));
        }
    }
}
