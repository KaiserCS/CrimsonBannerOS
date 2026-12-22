// SPDX-License-Identifier: GPL-3.0-or-later
// A course and its folder (README.md, "The folder"): sessions, each with what it needs, in course.json, and the files they
// use beside it in files/. No GTK here, so the tests run anywhere.
namespace Lessons {

public errordomain CourseError { FORMAT, NEWER, UNSAFE, TOO_BIG }

/// Something to read for a session.
public class Reading : Object {
    public string title = "";
    public string where = "";       // the pages, a web address, where the book is kept

    public string text () {
        if (where.strip () == "") return title.strip ();
        return title.strip () == "" ? where.strip () : "%s (%s)".printf (title.strip (), where.strip ());
    }
}

public class Session : Object {
    public string id = Uuid.string_random ();
    public string title = "";
    public string aim = "";
    public string date = "";        // YYYY-MM-DD, or "" while it isn't settled
    public string time = "";        // HH:MM, or ""
    public string place = "";
    public int minutes = 0;         // 0: not said
    public string plan = "";        // how it runs, for whoever leads it
    public string notes = "";       // for whoever leads it
    public GenericArray<Reading> readings = new GenericArray<Reading> ();
    public string questions = "";   // to discuss, one on each line
    public GenericArray<string> files = new GenericArray<string> ();       // names in the course's files folder

    public string[] question_list () {
        string[] list = {};
        foreach (var q in questions.split ("\n")) if (q.strip () != "") list += q.strip ();
        return list;
    }

    public string[] reading_list () {
        string[] list = {};
        for (int i = 0; i < readings.length; i++) if (readings[i].text () != "") list += readings[i].text ();
        return list;
    }

    public bool has_file (string name) {
        for (int i = 0; i < files.length; i++) if (files[i] == name) return true;
        return false;
    }

    /// "Sat 16 January 2027, 14:00, 90 minutes, the library", as much of it as is known.
    public string when_and_where () {
        string[] parts = {};
        var d = Dates.parse (date);
        if (d != null) parts += d.format ("%a %-d %B %Y");
        if (time != "") parts += time;
        if (minutes > 0) parts += "%d minutes".printf (minutes);
        if (place.strip () != "") parts += place.strip ();
        return string.joinv (", ", parts);
    }

    public bool empty () {
        return title.strip () == "" && aim.strip () == "" && date == "" && time == "" && place.strip () == "" && plan.strip () == ""
            && notes.strip () == "" && reading_list ().length == 0 && question_list ().length == 0 && files.length == 0;
    }

    internal void write (Json.Builder b, bool dated) {
        b.begin_object ();
        put (b, "id", id);
        put (b, "title", title);
        put (b, "aim", aim);
        if (dated) {
            put (b, "date", date);
            put (b, "time", time);
            put (b, "place", place);
        }
        b.set_member_name ("minutes");
        b.add_int_value (minutes);
        put (b, "plan", plan);
        put (b, "notes", notes);
        put (b, "questions", questions);
        b.set_member_name ("readings");
        b.begin_array ();
        for (int i = 0; i < readings.length; i++) {
            b.begin_object ();
            put (b, "title", readings[i].title);
            put (b, "where", readings[i].where);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("files");
        b.begin_array ();
        for (int i = 0; i < files.length; i++) b.add_string_value (files[i]);
        b.end_array ();
        b.end_object ();
    }

    internal static Session read (Json.Object o, int number) throws CourseError {
        var s = new Session ();
        var at = "session %d".printf (number);
        var id = text (o, "id", at);
        if (id != "") s.id = id;
        s.title = text (o, "title", at);
        s.aim = text (o, "aim", at);
        s.date = text (o, "date", at);
        if (Dates.parse (s.date) == null) s.date = "";              // asked for again, not guessed at
        s.time = Dates.time (text (o, "time", at)) ?? "";
        s.place = text (o, "place", at);
        s.minutes = whole (o, "minutes", 0, at).clamp (0, 1440);
        s.plan = text (o, "plan", at);
        s.notes = text (o, "notes", at);
        s.questions = text (o, "questions", at);
        var readings = list (o, "readings", at);
        for (uint i = 0; readings != null && i < readings.get_length (); i++) {
            var n = readings.get_element (i);
            if (n.get_node_type () != Json.NodeType.OBJECT) throw new CourseError.FORMAT ("A reading of %s can't be read".printf (at));
            var r = new Reading ();
            r.title = text (n.get_object (), "title", at);
            r.where = text (n.get_object (), "where", at);
            s.readings.add (r);
        }
        var files = list (o, "files", at);
        for (uint i = 0; files != null && i < files.get_length (); i++) {
            var n = files.get_element (i);
            if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string))
                throw new CourseError.FORMAT ("A file of %s can't be read".printf (at));
            // the course may be someone else's: a name must never lead out of its folder
            if (!Course.safe_name (n.get_string ())) throw new CourseError.UNSAFE ("A file of %s has a name that isn't safe to use".printf (at));
            if (!s.has_file (n.get_string ())) s.files.add (n.get_string ());
        }
        return s;
    }
}

public class Course : Object {
    public const string FORMAT = "crimson-course";
    public const int VERSION = 1;
    public const string INDEX = "course.json";

    public string id = Uuid.string_random ();
    public string title = "";
    public string about = "";
    public GenericArray<Session> sessions = new GenericArray<Session> ();
    public string folder = "";      // where it's kept; "": nowhere (the example)

    public Course (string title = "") { this.title = title; }

    public string name { owned get { return title.strip () == "" ? "Untitled course" : title.strip (); } }

    public Session? session (string id) {
        for (int i = 0; i < sessions.length; i++) if (sessions[i].id == id) return sessions[i];
        return null;
    }

    public int index_of (string id) {
        for (int i = 0; i < sessions.length; i++) if (sessions[i].id == id) return i;
        return -1;
    }

    /// Moves a session up (-1) or down (1); false at either end. Its date goes with it.
    public bool move (string id, int by) {
        int i = index_of (id), to = i + by;
        if (i < 0 || to < 0 || to >= sessions.length) return false;
        var s = sessions[i];
        sessions.remove_index (i);
        sessions.insert (to, s);
        return true;
    }

    public static string session_name (Session s, int i) {
        return s.title.strip () == "" ? "Session %d".printf (i + 1) : s.title.strip ();
    }

    // ── the files ──

    public string file_path (string name) { return Path.build_filename (folder, "files", name); }

    /// One plain name: not a path, not hidden, nothing unprintable.
    public static bool safe_name (string name) {
        if (name == "" || !name.validate () || name.length > 255 || name.has_prefix (".") || name.contains ("/") || name.contains ("\\")) return false;
        int at = 0;
        unichar c;
        while (name.get_next_char (ref at, out c)) if (c.iscntrl ()) return false;
        return true;
    }

    /// Copies a file into the course for a session. One with the same name already there is kept, and this gets a number.
    public string add_file (Session s, string path) throws Error {
        var from = File.new_for_path (path);
        if (from.query_file_type (FileQueryInfoFlags.NONE) != FileType.REGULAR) throw new CourseError.FORMAT ("Only a file can be added");
        var plain = clean (Path.get_basename (path), 200);
        DirUtils.create_with_parents (Path.build_filename (folder, "files"), 0755);
        int dot = plain.last_index_of_char ('.');
        var stem = dot > 0 ? plain.substring (0, dot) : plain;
        var end = dot > 0 ? plain.substring (dot) : "";
        var name = plain;
        for (int n = 2; ; n++) {
            try {
                from.copy (File.new_for_path (file_path (name)), FileCopyFlags.TARGET_DEFAULT_PERMS);
                break;
            } catch (IOError.EXISTS e) {
                name = "%s %d%s".printf (stem, n, end);
            }
        }
        s.files.add (name);
        return name;
    }

    public bool uses (string name) {
        for (int i = 0; i < sessions.length; i++) if (sessions[i].has_file (name)) return true;
        return false;
    }

    // ── course.json ──

    /// dated: with the dates, times and places, which belong to one group rather than to the course.
    public string to_text (bool dated = true) {
        var b = new Json.Builder ();
        b.begin_object ();
        put (b, "format", FORMAT);
        b.set_member_name ("version");
        b.add_int_value (VERSION);
        put (b, "id", id);
        put (b, "title", title);
        put (b, "about", about);
        b.set_member_name ("sessions");
        b.begin_array ();
        for (int i = 0; i < sessions.length; i++) sessions[i].write (b, dated);
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.indent = 2;
        g.root = b.get_root ();
        return g.to_data (null) + "\n";
    }

    public static Course from_text (string data) throws CourseError {
        var parser = new Json.Parser ();
        try {
            if (!data.validate ()) throw new CourseError.FORMAT ("");
            parser.load_from_data (data);
        } catch (Error e) { throw new CourseError.FORMAT ("It isn't a course, or it's damaged"); }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new CourseError.FORMAT ("It isn't a course, or it's damaged");
        var o = root.get_object ();
        if (text (o, "format", "the course") != FORMAT) throw new CourseError.FORMAT ("It isn't a course");
        int version = whole (o, "version", 0, "the course");
        if (version > VERSION) throw new CourseError.NEWER ("It was made by a newer version of Lessons. Update Lessons to open it");
        if (version < 1) throw new CourseError.FORMAT ("It doesn't say which version of the format it's in");
        var c = new Course (text (o, "title", "the course"));
        var id = text (o, "id", "the course");
        if (id != "") c.id = id;
        c.about = text (o, "about", "the course");
        var sessions = list (o, "sessions", "the course");
        for (uint i = 0; sessions != null && i < sessions.get_length (); i++) {
            var n = sessions.get_element (i);
            if (n.get_node_type () != Json.NodeType.OBJECT) throw new CourseError.FORMAT ("Session %u can't be read".printf (i + 1));
            var s = Session.read (n.get_object (), (int) i + 1);
            if (c.session (s.id) != null) s.id = Uuid.string_random ();
            c.sessions.add (s);
        }
        return c;
    }

    public static Course load (string folder) throws Error {
        string data;
        FileUtils.get_contents (Path.build_filename (folder, INDEX), out data);
        var c = from_text (data);
        c.folder = folder;
        return c;
    }

    /// Replaces course.json whole, so a full disk or a crash leaves the old one.
    public void save () throws Error {
        FileUtils.set_contents (Path.build_filename (folder, INDEX), to_text ());
    }

    /// A new folder in `parent`, named after the title and made now, so it can't be taken in between.
    public static string make_folder (string parent, string title) throws Error {
        DirUtils.create_with_parents (parent, 0755);
        var stem = clean (title, 120);
        var name = stem;
        for (int n = 2; ; n++) {
            var path = Path.build_filename (parent, name);
            if (DirUtils.create (path, 0755) == 0) return path;
            if (errno != Posix.EEXIST) throw new FileError.FAILED ("The folder %s couldn't be made: %s".printf (path, strerror (errno)));
            name = "%s %d".printf (stem, n);
        }
    }

    /// Text as the name of a file or folder: no slashes, control characters or leading dots, and not too long.
    public static string clean (string text, int most) {
        var b = new StringBuilder ();
        int at = 0;
        unichar c;
        while (text.get_next_char (ref at, out c)) b.append_unichar (c == '/' || c == '\\' || c.iscntrl () ? ' ' : c);
        var s = b.str.strip ();
        while (s.has_prefix (".")) s = s.substring (1).strip ();
        while (s.length > most) s = s.substring (0, s.index_of_nth_char (s.char_count () - 1));
        return s == "" ? "Untitled" : s;
    }
}

internal void put (Json.Builder b, string name, string value) {
    b.set_member_name (name);
    b.add_string_value (value);
}

/// A member that has to be text if it's there; "" when it isn't.
internal string text (Json.Object o, string name, string where) throws CourseError {
    if (!o.has_member (name)) return "";
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string))
        throw new CourseError.FORMAT ("\"%s\" of %s isn't text".printf (name, where));
    return n.get_string ();
}

internal int whole (Json.Object o, string name, int otherwise, string where) throws CourseError {
    if (!o.has_member (name)) return otherwise;
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (int64))
        throw new CourseError.FORMAT ("\"%s\" of %s isn't a whole number".printf (name, where));
    return (int) n.get_int ().clamp (int.MIN, int.MAX);
}

internal Json.Array? list (Json.Object o, string name, string where) throws CourseError {
    if (!o.has_member (name)) return null;
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.ARRAY) throw new CourseError.FORMAT ("\"%s\" of %s isn't a list".printf (name, where));
    return n.get_array ();
}

}
