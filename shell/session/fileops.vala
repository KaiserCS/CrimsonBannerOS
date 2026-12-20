// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's own file work, as the C# shell's FileOps and FileClipboard: a free name for something new or
// pasted, copying and moving into a folder, and files on the clipboard as other file managers put them (GNOME's
// copied-files list, which Files reads and writes too). Without GTK, for the tests.
namespace Session {

namespace FileOps {
    /// <dir>/<name>, or the first free "name (copy).ext", "name (copy 2).ext"… (a folder keeps its whole name).
    public string unique_path (string dir, string name) {
        var target = Path.build_filename (dir, name);
        if (!FileUtils.test (target, FileTest.EXISTS)) return target;
        string stem = name, ext = "";
        int dot = name.last_index_of (".");
        if (!FileUtils.test (target, FileTest.IS_DIR) && dot > 0) { stem = name[0:dot]; ext = name[dot:name.length]; }
        for (int i = 1; ; i++) {
            var candidate = Path.build_filename (dir, "%s (copy%s)%s".printf (stem, i > 1 ? " %d".printf (i) : "", ext));
            if (!FileUtils.test (candidate, FileTest.EXISTS)) return candidate;
        }
    }

    /// A copy of a file or a whole folder at dst.
    public void copy_tree (File src, File dst) throws Error {
        var type = src.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        if (type != FileType.DIRECTORY) {
            src.copy (dst, FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.ALL_METADATA);
            return;
        }
        dst.make_directory ();
        var en = src.enumerate_children ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        FileInfo? info;
        while ((info = en.next_file ()) != null)
            copy_tree (src.get_child (info.get_name ()), dst.get_child (info.get_name ()));
    }

    /// Copies it into dir (under a free name when the name is taken); where it went.
    public string copy_into (string path, string dir) throws Error {
        var to = unique_path (dir, Path.get_basename (path));
        copy_tree (File.new_for_path (path), File.new_for_path (to));
        return to;
    }

    /// Moves it into dir (copy, then delete, across drives); where it went. Already there: nothing to do.
    public string move_into (string path, string dir) throws Error {
        if (Path.get_dirname (path) == dir) return path;
        var to = unique_path (dir, Path.get_basename (path));
        var src = File.new_for_path (path);
        try {
            src.move (File.new_for_path (to), FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.ALL_METADATA);
        } catch (IOError.WOULD_RECURSE e) {
            copy_tree (src, File.new_for_path (to));
            remove_tree (src);
        }
        return to;
    }

    /// Deletes for good: a folder with everything in it (a link, not what it points to).
    public void remove_tree (File f) throws Error {
        if (f.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) == FileType.DIRECTORY) {
            var en = f.enumerate_children ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
            FileInfo? info;
            while ((info = en.next_file ()) != null) remove_tree (f.get_child (info.get_name ()));
        }
        f.delete ();
    }
}

/// The Trash on the desktop: the freedesktop.org Trash that GLib's g_file_trash fills and Files shows.
namespace Trash {
    /// ~/.local/share/Trash, or the tests' own.
    public string home (string? data_dir = null) {
        return Path.build_filename (data_dir ?? Environment.get_user_data_dir (), "Trash");
    }

    /// How many things are in it (each folder counted once).
    public int count (string? trash = null) {
        int n = 0;
        try {
            var d = Dir.open (Path.build_filename (trash ?? home (), "files"));
            while (d.read_name () != null) n++;
        } catch (FileError e) { }
        return n;
    }

    /// Empties it for good: each thing and the note of where it came from. What couldn't be deleted stays, and
    /// how many those were is returned (0: all gone).
    public int empty (string? trash = null) {
        var root = trash ?? home ();
        int left = 0;
        try {
            var files = Path.build_filename (root, "files");
            var d = Dir.open (files);
            string? n;
            string[] names = {};
            while ((n = d.read_name ()) != null) names += n;
            foreach (var name in names) {
                try {
                    FileOps.remove_tree (File.new_for_path (Path.build_filename (files, name)));
                    FileUtils.remove (Path.build_filename (root, "info", name + ".trashinfo"));
                } catch (Error e) { left++; }
            }
        } catch (FileError e) { }
        // notes left behind with nothing in the Trash for them
        try {
            var d = Dir.open (Path.build_filename (root, "info"));
            string? n;
            string[] stale = {};
            while ((n = d.read_name ()) != null)
                if (n.has_suffix (".trashinfo") && !FileUtils.test (Path.build_filename (root, "files", n[0:n.length - 10]), FileTest.EXISTS)) stale += n;
            foreach (var s in stale) FileUtils.remove (Path.build_filename (root, "info", s));
        } catch (FileError e) { }
        return left;
    }
}

namespace FileClip {
    /// GNOME's copied-files list: "cut" or "copy", then a URI on each line.
    public string to_text (string[] paths, bool cut) {
        var b = new StringBuilder (cut ? "cut" : "copy");
        foreach (var p in paths) {
            try { var uri = Filename.to_uri (p); b.append_c ('\n'); b.append (uri); } catch (ConvertError e) { }
        }
        return b.str;
    }

    /// The same as a URI list (one per line, CRLF).
    public string to_uri_list (string[] paths) {
        var b = new StringBuilder ();
        foreach (var p in paths) {
            try { b.append (Filename.to_uri (p)); b.append ("\r\n"); } catch (ConvertError e) { }
        }
        return b.str;
    }

    /// What was put on the clipboard: the paths, and whether they were cut. A copied-files list or a URI list.
    public string[] parse (string text, out bool cut) {
        cut = false;
        string[] paths = {};
        var lines = text.split ("\n");
        int start = 0;
        if (lines.length > 0 && (lines[0].strip () == "cut" || lines[0].strip () == "copy")) { cut = lines[0].strip () == "cut"; start = 1; }
        for (int i = start; i < lines.length; i++) {
            var l = lines[i].strip ();
            if (l == "" || l.has_prefix ("#")) continue;
            try { paths += Filename.from_uri (l); } catch (ConvertError e) { }
        }
        return paths;
    }
}

}
