// SPDX-License-Identifier: GPL-3.0-or-later
// Which program opens which kind of file (Settings → Apps → Default apps), as the C# shell's DefaultApps kept it, in
// ~/.config/redstaros/default-apps.json: "redstar" (Crimson Banner's own app), "system" (the desktop's default, what
// xdg-open would choose) or a program's .desktop file. With "other programs too", xdg-mime is told as well.
namespace Session {

public class DefaultApps : Object {
    /// id, label, our app's name, our app (a built-in id), extensions, mime types (each list split by ';').
    public const string[,] KINDS = {
        { "web", "Web browser", "Crimson Online", "online", "", "x-scheme-handler/http;x-scheme-handler/https;text/html" },
        { "documents", "Documents", "Writer", "writer", ".docx;.txt;.md;.html;.htm;.rtf;.odt",
          "application/vnd.openxmlformats-officedocument.wordprocessingml.document;text/plain;text/markdown" },
        { "sheets", "Spreadsheets", "Sheets", "sheets", ".xlsx;.csv;.tsv;.ods",
          "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet;application/vnd.oasis.opendocument.spreadsheet;text/csv;text/tab-separated-values" },
        { "pdf", "PDF documents", "Crimson Online", "online", ".pdf", "application/pdf" },
        { "images", "Pictures", "Image Viewer", "imageviewer", ".png;.jpg;.jpeg;.gif;.webp;.bmp;.svg;.tif;.tiff",
          "image/png;image/jpeg;image/gif;image/webp" },
        { "media", "Video", "Video", "video", ".mp4;.mkv;.webm;.avi;.mov", "video/mp4;video/x-matroska;video/webm" },
        { "music", "Music", "Music", "music", ".mp3;.ogg;.opus;.flac;.wav;.m4a;.aac",
          "audio/mpeg;audio/ogg;audio/flac;audio/x-wav;audio/mp4" },
    };

    public string path;
    private HashTable<string, string> map = new HashTable<string, string> (str_hash, str_equal);

    public DefaultApps (string? path = null) {
        this.path = path ?? Paths.config_file ("default-apps.json");
        load ();
    }

    public void load () {
        map.remove_all ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            root.get_object ().foreach_member ((o, k, n) => {
                if (n.get_value_type () == typeof (string)) map.insert (k, n.get_string ());
            });
        } catch (Error e) { }
    }

    public static int index_of (string kind) {
        for (int i = 0; i < KINDS.length[0]; i++) if (KINDS[i, 0] == kind) return i;
        return -1;
    }

    /// "redstar", "system" or a .desktop file.
    public string choice (string kind) {
        var v = map.lookup (kind);
        return v != null ? v : kind == "pdf" ? "system" : "redstar";
    }

    public void choose (string kind, string value, bool system_wide) throws Error {
        map.insert (kind, value);
        var b = new Json.Builder ();
        b.begin_object ();
        map.foreach ((k, v) => { b.set_member_name (k); b.add_string_value (v); });
        b.end_object ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        FileUtils.set_contents (path, g.to_data (null));
        int i = index_of (kind);
        if (!system_wide || !value.has_suffix (".desktop") || i < 0 || Environment.find_program_in_path ("xdg-mime") == null) return;
        foreach (var mime in KINDS[i, 5].split (";")) {
            try {
                Process.spawn_async (null, { "xdg-mime", "default", Path.get_basename (value), mime }, null,
                                     SpawnFlags.SEARCH_PATH, null, null);
            } catch (SpawnError e) { warning ("xdg-mime: %s", e.message); }
        }
    }

    /// The kind a file is, by its extension (null: none of these).
    public static string? kind_for (string path) {
        var base_name = Path.get_basename (path);
        int dot = base_name.last_index_of (".");
        if (dot < 0) return null;
        var ext = base_name.substring (dot).down ();
        for (int i = 0; i < KINDS.length[0]; i++)
            foreach (var e in KINDS[i, 4].split (";")) if (e != "" && e == ext) return KINDS[i, 0];
        return null;
    }
}

}
