// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

/// A note: a plain .txt file (so other programs can edit it too), and whether it's pinned.
public class Note : Object {
    public string path;
    public string text = "";
    public DateTime modified = new DateTime.now_local ();
    public bool pinned;

    public Note (string path) { this.path = path; }

    private string[] lines () {
        string[] l = {};
        foreach (var line in text.split ("\n")) { var t = line.strip (); if (t.length > 0) l += t; }
        return l;
    }

    public string title {
        owned get {
            var l = lines ();
            if (l.length == 0) return "New note";
            return l[0].char_count () > 60 ? l[0].substring (0, l[0].index_of_nth_char (60)) : l[0];
        }
    }

    public string preview {
        owned get {
            var l = lines ();
            if (l.length < 2) return "No additional text";
            return l[1].char_count () > 80 ? l[1].substring (0, l[1].index_of_nth_char (80)) : l[1];
        }
    }

    public string date_text {
        owned get {
            var now = new DateTime.now_local ();
            bool today = modified.get_year () == now.get_year () && modified.get_day_of_year () == now.get_day_of_year ();
            return today ? modified.format ("%H:%M") : modified.format ("%-d %b");
        }
    }
}

/// The notes in ~/.config/redstaros/notes, with pins.json listing the pinned ones by file name.
public class NoteStore : Object {
    public string folder { get; private set; }
    public GenericArray<Note> notes = new GenericArray<Note> ();

    public NoteStore (string? folder = null) {
        this.folder = folder ?? Path.build_filename (config_dir (), "notes");
        DirUtils.create_with_parents (this.folder, 0755);
    }

    private string pins_file { owned get { return Path.build_filename (folder, "pins.json"); } }

    public void load () {
        notes = new GenericArray<Note> ();
        var pins = new GenericSet<string> (str_hash, str_equal);
        try {
            var p = new Json.Parser ();
            p.load_from_file (pins_file);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.ARRAY)
                root.get_array ().foreach_element ((a, i, n) => { if (n.get_value_type () == typeof (string)) pins.add (n.get_string ()); });
        } catch (Error e) { }
        try {
            var d = Dir.open (folder);
            string? name;
            while ((name = d.read_name ()) != null) {
                if (!name.has_suffix (".txt")) continue;
                var f = Path.build_filename (folder, name);
                try {
                    var n = new Note (f);
                    string t;
                    FileUtils.get_contents (f, out t);
                    n.text = t.validate () ? t : t.make_valid ();
                    n.modified = modified_of (f);
                    n.pinned = pins.contains (name);
                    notes.add (n);
                } catch (Error e) { }          // unreadable: left out
            }
        } catch (Error e) { }
    }

    private static DateTime modified_of (string f) {
        try {
            var info = File.new_for_path (f).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
            var t = info.get_modification_date_time ();
            if (t != null) return t.to_local ();
        } catch (Error e) { }
        return new DateTime.now_local ();
    }

    public Note create () throws Error {
        var path = Path.build_filename (folder, Uuid.string_random ().replace ("-", "") + ".txt");
        FileUtils.set_contents (path, "");
        var n = new Note (path);
        notes.add (n);
        return n;
    }

    public void save (Note n, string text) throws Error {
        FileUtils.set_contents (n.path, text);
        n.text = text;
        n.modified = new DateTime.now_local ();
    }

    public void save_pins () {
        var b = new Json.Builder ();
        b.begin_array ();
        for (int i = 0; i < notes.length; i++) if (notes[i].pinned) b.add_string_value (Path.get_basename (notes[i].path));
        b.end_array ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        try { g.to_file (pins_file); } catch (Error e) { }
    }

    /// Pinned first, then the latest; only those with the words searched for (any case).
    public GenericArray<Note> list (string query) {
        var q = query.strip ().casefold ();
        var l = new GenericArray<Note> ();
        for (int i = 0; i < notes.length; i++) if (q.length == 0 || notes[i].text.casefold ().contains (q)) l.add (notes[i]);
        l.sort ((a, b) => {
            if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
            return b.modified.compare (a.modified);
        });
        return l;
    }

    public Note? latest () {
        Note? best = null;
        for (int i = 0; i < notes.length; i++) if (best == null || notes[i].modified.compare (best.modified) > 0) best = notes[i];
        return best;
    }

    /// Takes a note off the list (its file stays until forget, so Undo can bring it back).
    public void take (Note n) { notes.remove (n); }
    public void give_back (Note n) { notes.add (n); }
    public void forget (Note n) { FileUtils.remove (n.path); save_pins (); }
}

public string word_count (string text) {
    int words = 0;
    bool in_word = false;
    unichar c;
    int i = 0;
    while (text.get_next_char (ref i, out c)) {
        if (c.isspace ()) in_word = false;
        else if (!in_word) { in_word = true; words++; }
    }
    int chars = text.char_count ();
    return "%d word%s  ·  %d characters".printf (words, words == 1 ? "" : "s", chars);
}

}
