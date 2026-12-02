// SPDX-License-Identifier: GPL-3.0-or-later
// What Calculator, Clock, Notes and Voice Memos keep and work out, apart from their windows (so the tests need no
// screen): the calculator's arithmetic, times as a clock shows them, the notes on disk, and the recording pipeline.
namespace Utility {

/// The folder the shell keeps its things in: ~/.config/redstaros (its internal name).
public string config_dir () {
    var d = Path.build_filename (Environment.get_user_config_dir (), "redstaros");
    DirUtils.create_with_parents (d, 0755);
    return d;
}

// ───────── Calculator ─────────

/// A four-function calculator: chained operations (2 + 3 + … works out each as the next operator comes).
public class Calc : Object {
    public string display { get; private set; default = "0"; }
    /// What's waiting for the next number ("12 ×"), or "".
    public string pending { get; private set; default = ""; }
    private double accumulator;
    private string op = "";
    private bool start_new = true;

    public static double parse (string s) {
        double v;
        return double.try_parse (s, out v) ? v : 0;
    }

    /// As .NET's "G15": 15 significant figures, no trailing zeros, a point (not the locale's comma).
    public static string format (double v) {
        if (v.is_nan () || v.is_infinity () != 0) return "Error";
        char[] buf = new char[64];
        return v.format (buf, "%.15g").replace ("e+", "E+").replace ("e-", "E-");
    }

    public static string sign (string op) {
        switch (op) {
        case "-": return "−";
        case "*": return "×";
        case "/": return "÷";
        default: return op;
        }
    }

    public void digit (string d) {
        var current = display;
        if (current == "Error") { current = "0"; start_new = true; }
        if (start_new || current == "0") {
            display = d == "." ? "0." : d;
            start_new = false;
        } else if (d != "." || !current.contains (".")) display = current + d;
    }

    public void apply_op (string o) {
        if (op != "" && !start_new) evaluate ();
        accumulator = parse (display);
        op = o;
        start_new = true;
        pending = format (accumulator) + " " + sign (o);
    }

    public void equals () {
        evaluate ();
        op = "";
        start_new = true;
        pending = "";
    }

    private void evaluate () {
        var right = parse (display);
        double result;
        switch (op) {
        case "+": result = accumulator + right; break;
        case "-": result = accumulator - right; break;
        case "*": result = accumulator * right; break;
        case "/": result = accumulator / right; break;
        default: result = right; break;
        }
        display = format (result);
        accumulator = result.is_finite () ? result : 0;
    }

    /// CE: this number only.
    public void clear_entry () { display = "0"; start_new = true; }

    /// C: everything.
    public void clear_all () { display = "0"; accumulator = 0; op = ""; start_new = true; pending = ""; }

    public void backspace () {
        if (start_new) return;
        var t = display;
        display = t.length <= 1 || t == "Error" ? "0" : t.substring (0, t.length - 1);
        if (display == "-" || display == "") display = "0";
    }
}

// ───────── Clock ─────────

/// A stopwatch's time: minutes, seconds and hundredths ("03:07.25").
public string stopwatch_text (int64 usec) {
    int64 cs = usec / 10000;
    return "%02lld:%02lld.%02lld".printf (cs / 6000, (cs / 100) % 60, cs % 100);
}

/// A timer's time left, rounded up to the second ("04:59").
public string timer_text (int64 usec) {
    int64 secs = (usec + 999999) / 1000000;
    if (secs < 0) secs = 0;
    return "%02lld:%02lld".printf (secs / 60, secs % 60);
}

/// A recording's length ("1:05", "1:02:03").
public string duration_text (int64 usec) {
    int64 s = usec / 1000000;
    return s >= 3600 ? "%lld:%02lld:%02lld".printf (s / 3600, (s / 60) % 60, s % 60) : "%lld:%02lld".printf (s / 60, s % 60);
}

// ───────── Notes ─────────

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

// ───────── Voice Memos ─────────

/// ~/Music/Voice Memos.
public string memos_folder () {
    return Path.build_filename (Environment.get_home_dir (), "Music", "Voice Memos");
}

/// The recording pipeline: the default microphone to Ogg Opus; -e finishes the file properly when it's stopped.
public string[] record_args (string file) {
    return { "-e", "-q", "autoaudiosrc", "!", "audioconvert", "!", "audioresample", "!", "opusenc", "bitrate=64000", "!",
             "oggmux", "!", "filesink", "location=" + file };
}

/// A memo's file name, from the time it was started: "Memo 2026-12-02 19-04-05.ogg".
public string memo_name (DateTime t) { return t.format ("Memo %Y-%m-%d %H-%M-%S.ogg"); }

/// A name a person typed, made safe for a file: no slashes or control characters.
public string safe_name (string name) {
    var sb = new StringBuilder ();
    unichar c;
    int i = 0;
    var s = name.strip ();
    while (s.get_next_char (ref i, out c)) if (c != '/' && c != 0 && !c.iscntrl ()) sb.append_unichar (c);
    var r = sb.str.strip ();
    return r == "." || r == ".." ? "" : r;
}

}
