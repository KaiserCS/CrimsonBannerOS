// SPDX-License-Identifier: GPL-3.0-or-later
// A quiz and its file (README.md, "The file"): questions of three kinds, kept as JSON that any program can read. No GTK
// here, so the tests run anywhere.
namespace Quizzes {

public errordomain QuizError { FORMAT, NEWER }

/// What a question asks for: one of several choices, a short answer in words, or a discussion with points to raise.
public enum Kind {
    CHOICE, SHORT, DISCUSSION;

    public string id () {
        switch (this) {
        case CHOICE: return "choice";
        case SHORT: return "short";
        default: return "discussion";
        }
    }

    public string label () {
        switch (this) {
        case CHOICE: return "Multiple choice";
        case SHORT: return "Short answer";
        default: return "Discussion";
        }
    }

    public static bool parse (string text, out Kind kind) {
        kind = SHORT;
        foreach (var k in new Kind[] { CHOICE, SHORT, DISCUSSION })
            if (k.id () == text) { kind = k; return true; }
        return false;
    }
}

/// "A" for the first choice, "B" for the second. The editor stops at MAX_CHOICES, so one letter is enough.
public string letter (int i) {
    return "%c".printf ((char) ('A' + i));
}

public class Question : Object {
    public const int MAX_CHOICES = 8;

    public string id = Uuid.string_random ();
    public Kind kind = Kind.CHOICE;
    public string prompt = "";
    public GenericArray<string> choices = new GenericArray<string> ();
    public int right = -1;          // which choice is right; -1: none marked yet
    public string answer = "";      // a short answer, or a discussion's points to raise
    public string source = "";      // where to read more: a book and page, a law, a web address

    /// What's still missing before it can be asked, or null when it's ready.
    public string? missing () {
        if (prompt.strip () == "") return "Write the question";
        if (kind == Kind.CHOICE) {
            int written = 0;
            for (int i = 0; i < choices.length; i++) if (choices[i].strip () != "") written++;
            if (written < 2) return "Write at least two choices";
            if (right < 0 || right >= choices.length || choices[right].strip () == "") return "Mark the right choice";
        }
        if (kind == Kind.SHORT && answer.strip () == "") return "Write the answer";
        return null;            // a discussion can go without points to raise
    }

    /// The choices with something in them, as they're shown and printed; `at` is where the right one comes among them.
    public string[] written_choices (out int at) {
        string[] list = {};
        at = -1;
        for (int i = 0; i < choices.length; i++) {
            if (choices[i].strip () == "") continue;
            if (i == right) at = list.length;
            list += choices[i].strip ();
        }
        return list;
    }

    /// The answer in words, as the answer key and the cards give it.
    public string answer_text () {
        if (kind != Kind.CHOICE) return answer.strip ();
        int at;
        var list = written_choices (out at);
        return at < 0 ? "" : "%s. %s".printf (letter (at), list[at]);
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        put (b, "id", id);
        put (b, "kind", kind.id ());
        put (b, "question", prompt);
        if (kind == Kind.CHOICE) {
            b.set_member_name ("choices");
            b.begin_array ();
            for (int i = 0; i < choices.length; i++) b.add_string_value (choices[i]);
            b.end_array ();
            b.set_member_name ("right");
            b.add_int_value (right);
        } else {
            put (b, "answer", answer);
        }
        if (source != "") put (b, "source", source);
        b.end_object ();
    }

    public static Question read (Json.Object o, int number) throws QuizError {
        var q = new Question ();
        var where = "question %d".printf (number);
        q.id = text (o, "id", where);
        if (q.id == "") q.id = Uuid.string_random ();
        Kind kind;
        var said = text (o, "kind", where);
        if (!Kind.parse (said, out kind)) throw new QuizError.FORMAT ("%s is of a kind this version doesn't know: \"%s\"".printf (capital (where), said));
        q.kind = kind;
        q.prompt = text (o, "question", where);
        q.answer = text (o, "answer", where);
        q.source = text (o, "source", where);
        if (o.has_member ("choices")) {
            var node = o.get_member ("choices");
            if (node.get_node_type () != Json.NodeType.ARRAY) throw new QuizError.FORMAT ("The choices of %s aren't a list".printf (where));
            var list = node.get_array ();
            if (list.get_length () > MAX_CHOICES) throw new QuizError.FORMAT ("%s has more than %d choices".printf (capital (where), MAX_CHOICES));
            for (uint i = 0; i < list.get_length (); i++) {
                var c = list.get_element (i);
                if (c.get_node_type () != Json.NodeType.VALUE || c.get_value_type () != typeof (string))
                    throw new QuizError.FORMAT ("A choice of %s isn't text".printf (where));
                q.choices.add (c.get_string ());
            }
        }
        q.right = whole (o, "right", -1, where);
        if (q.right < -1 || q.right >= q.choices.length) q.right = -1;       // asked for again, not guessed at
        return q;
    }
}

public class Quiz : Object {
    public const string FORMAT = "crimson-quiz";
    public const int VERSION = 1;

    public string id = Uuid.string_random ();
    public string title = "";
    public string about = "";
    public GenericArray<Question> questions = new GenericArray<Question> ();
    public string path = "";        // where it's kept; "": nowhere yet

    public Quiz (string title = "") { this.title = title; }

    public Question? question (string id) {
        for (int i = 0; i < questions.length; i++) if (questions[i].id == id) return questions[i];
        return null;
    }

    public int index_of (string id) {
        for (int i = 0; i < questions.length; i++) if (questions[i].id == id) return i;
        return -1;
    }

    /// Those with everything they need, in order: what is practised, presented and printed.
    public GenericArray<Question> ready () {
        var list = new GenericArray<Question> ();
        for (int i = 0; i < questions.length; i++) if (questions[i].missing () == null) list.add (questions[i]);
        return list;
    }

    /// Moves a question up (-1) or down (1); false at either end.
    public bool move (string id, int by) {
        int i = index_of (id), to = i + by;
        if (i < 0 || to < 0 || to >= questions.length) return false;
        var q = questions[i];
        questions.remove_index (i);
        questions.insert (to, q);
        return true;
    }

    public string to_text () {
        var b = new Json.Builder ();
        b.begin_object ();
        put (b, "format", FORMAT);
        b.set_member_name ("version");
        b.add_int_value (VERSION);
        put (b, "id", id);
        put (b, "title", title);
        put (b, "about", about);
        b.set_member_name ("questions");
        b.begin_array ();
        for (int i = 0; i < questions.length; i++) questions[i].write (b);
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.indent = 2;
        g.root = b.get_root ();
        return g.to_data (null) + "\n";
    }

    public static Quiz from_text (string data) throws Error {
        var parser = new Json.Parser ();
        try { parser.load_from_data (data); } catch (Error e) { throw new QuizError.FORMAT ("It isn't a quiz, or it's damaged"); }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new QuizError.FORMAT ("It isn't a quiz, or it's damaged");
        var o = root.get_object ();
        if (text (o, "format", "the file") != FORMAT) throw new QuizError.FORMAT ("It isn't a quiz");
        int version = whole (o, "version", 0, "the file");
        if (version > VERSION) throw new QuizError.NEWER ("It was made by a newer version of Quizzes. Update Quizzes to open it");
        if (version < 1) throw new QuizError.FORMAT ("It doesn't say which version of the format it's in");
        var quiz = new Quiz (text (o, "title", "the file"));
        var id = text (o, "id", "the file");
        if (id != "") quiz.id = id;
        quiz.about = text (o, "about", "the file");
        if (o.has_member ("questions")) {
            var node = o.get_member ("questions");
            if (node.get_node_type () != Json.NodeType.ARRAY) throw new QuizError.FORMAT ("Its questions aren't a list");
            var list = node.get_array ();
            for (uint i = 0; i < list.get_length (); i++) {
                var item = list.get_element (i);
                if (item.get_node_type () != Json.NodeType.OBJECT) throw new QuizError.FORMAT ("Question %u can't be read".printf (i + 1));
                var q = Question.read (item.get_object (), (int) i + 1);
                if (quiz.question (q.id) != null) q.id = Uuid.string_random ();     // one copied by hand
                quiz.questions.add (q);
            }
        }
        return quiz;
    }

    public static Quiz load (string path) throws Error {
        string data;
        FileUtils.get_contents (path, out data);
        if (!data.validate ()) throw new QuizError.FORMAT ("It isn't a quiz, or it's damaged");
        var quiz = from_text (data);
        quiz.path = path;
        return quiz;
    }

    /// Writes it whole beside the old file and then puts it in its place, so a full disk or a crash leaves the old one.
    public void save () throws Error { write_to (path); }

    public void write_to (string to) throws Error {
        FileUtils.set_contents (to, to_text ());
    }

    /// What a quiz's file's name ends in, and what it ended in before: those still open, and keep their names.
    public const string EXTENSION = ".cbquiz";
    public const string OLD_EXTENSION = ".quiz";

    public static bool is_name (string name) { return name.has_suffix (EXTENSION) || name.has_suffix (OLD_EXTENSION); }

    /// A name for a new file in a folder, from the title: no slashes or leading dots, and never one that's taken.
    public static string free_path (string folder, string title) {
        var name = new StringBuilder ();
        int at = 0;
        unichar c;
        while (title.get_next_char (ref at, out c)) name.append_unichar (c == '/' || c.iscntrl () ? ' ' : c);
        var stem = name.str.strip ();
        while (stem.has_prefix (".")) stem = stem.substring (1).strip ();
        while (stem.length > 120) stem = stem.substring (0, stem.index_of_nth_char (stem.char_count () - 1));
        if (stem == "") stem = "Quiz";
        var path = Path.build_filename (folder, stem);
        for (int n = 2; taken (path); n++) path = Path.build_filename (folder, "%s %d".printf (stem, n));
        return path + EXTENSION;
    }

    private static bool taken (string path) {
        return FileUtils.test (path + EXTENSION, FileTest.EXISTS) || FileUtils.test (path + OLD_EXTENSION, FileTest.EXISTS);
    }
}

internal void put (Json.Builder b, string name, string value) {
    b.set_member_name (name);
    b.add_string_value (value);
}

/// A member that has to be text if it's there; "" when it isn't.
internal string text (Json.Object o, string name, string where) throws QuizError {
    if (!o.has_member (name)) return "";
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string))
        throw new QuizError.FORMAT ("\"%s\" of %s isn't text".printf (name, where));
    return n.get_string ();
}

internal int whole (Json.Object o, string name, int otherwise, string where) throws QuizError {
    if (!o.has_member (name)) return otherwise;
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (int64))
        throw new QuizError.FORMAT ("\"%s\" of %s isn't a whole number".printf (name, where));
    return (int) n.get_int ().clamp (int.MIN, int.MAX);
}

internal string capital (string s) {
    return s == "" ? s : s.substring (0, 1).up () + s.substring (1);
}

}
