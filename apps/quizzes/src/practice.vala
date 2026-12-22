// SPDX-License-Identifier: GPL-3.0-or-later
// Practising with cards. Each question sits in a box; one you know moves up a box and rests longer before it comes back,
// one you miss returns to the first and is asked again before the round ends. (Sebastian Leitner's method.)
// What you knew is kept on this computer only, apart from the quiz's file, so passing a quiz on never passes on results.
namespace Quizzes {

/// How a question has gone for the person practising.
public class Mark : Object {
    public int box;             // 0: never known; up to RESTS.length
    public string due = "";     // the day it's next asked, YYYY-MM-DD; "": now
}

public class Progress : Object {
    /// Days a question rests in each box, from the first.
    public const int[] RESTS = { 1, 3, 7, 16, 35 };

    private HashTable<string, Mark> marks = new HashTable<string, Mark> (str_hash, str_equal);
    private string path;

    /// path "": kept nowhere (the example).
    public Progress (string path) { this.path = path; }

    /// The file for a quiz. Its id comes from a file someone else may have written, so it's never used as a name itself.
    public static string path_for (string quiz_id) {
        return Path.build_filename (Environment.get_user_data_dir (), "crimson-quizzes", "practice",
                                    Checksum.compute_for_string (ChecksumType.SHA256, quiz_id) + ".json");
    }

    /// What was kept, or nothing when there's none or it can't be read.
    public static Progress load (string path) {
        var p = new Progress (path);
        string data;
        try {
            if (path == "") return p;
            FileUtils.get_contents (path, out data);
            var parser = new Json.Parser ();
            parser.load_from_data (data);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return p;
            var o = root.get_object ();
            foreach (var id in o.get_members ()) {
                var n = o.get_member (id);
                if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                var m = new Mark ();
                m.box = whole (n.get_object (), "box", 0, "a mark").clamp (0, RESTS.length);
                m.due = text (n.get_object (), "due", "a mark");
                p.marks.insert (id, m);
            }
        } catch (Error e) { }
        return p;
    }

    public void save () throws Error {
        if (path == "") return;
        var b = new Json.Builder ();
        b.begin_object ();
        foreach (var id in marks.get_keys ()) {
            var m = marks.lookup (id);
            b.set_member_name (id);
            b.begin_object ();
            b.set_member_name ("box");
            b.add_int_value (m.box);
            put (b, "due", m.due);
            b.end_object ();
        }
        b.end_object ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        FileUtils.set_contents (path, g.to_data (null));
        FileUtils.chmod (path, 0600);
    }

    public bool any { get { return marks.size () > 0; } }

    public int box (string id) {
        var m = marks.lookup (id);
        return m == null ? 0 : m.box;
    }

    public bool due (string id, string today) {
        var m = marks.lookup (id);
        return m == null || strcmp (m.due, today) <= 0;
    }

    /// Known: up a box, unless it was missed earlier in the same round. Missed: back to the first, and due at once.
    public void answered (string id, bool knew, bool missed_before, DateTime today) {
        var m = marks.lookup (id) ?? new Mark ();
        if (!knew) {
            m.box = 0;
            m.due = "";
        } else {
            m.box = missed_before ? 1 : int.min (m.box + 1, RESTS.length);
            m.due = day (today.add_days (RESTS[m.box - 1]));
        }
        marks.insert (id, m);
    }

    public void forget () throws Error {
        marks.remove_all ();
        if (path != "" && FileUtils.test (path, FileTest.EXISTS) && FileUtils.remove (path) != 0)
            throw new FileError.FAILED ("The results couldn't be deleted");
    }

    public static string day (DateTime d) { return d.format ("%Y-%m-%d"); }
}

/// One sitting: the questions due, until each has been known once.
public class Round : Object {
    /// A missed question comes back after this many others, or at the end if fewer are left.
    public const int GAP = 3;

    private Progress progress;
    private DateTime today;
    private GenericArray<Question> queue = new GenericArray<Question> ();
    private GenericSet<string> missed = new GenericSet<string> (str_hash, str_equal);

    public int total { get; private set; }
    public int known { get; private set; default = 0; }
    public int missed_count { get { return (int) missed.length; } }

    /// everything: also those still resting.
    public Round (Quiz quiz, Progress progress, DateTime today, bool everything = false, Rand? shuffle = null) {
        this.progress = progress;
        this.today = today;
        var list = askable (quiz);
        for (int i = 0; i < list.length; i++)
            if (everything || progress.due (list[i].id, Progress.day (today))) queue.add (list[i]);
        if (shuffle != null)
            for (int i = queue.length - 1; i > 0; i--) {
                int k = shuffle.int_range (0, i + 1);
                var q = queue[i];
                queue[i] = queue[k];
                queue[k] = q;
            }
        total = queue.length;
    }

    /// The questions with an answer to check yourself against: a discussion has none.
    public static GenericArray<Question> askable (Quiz quiz) {
        var list = new GenericArray<Question> ();
        var ready = quiz.ready ();
        for (int i = 0; i < ready.length; i++) if (ready[i].kind != Kind.DISCUSSION) list.add (ready[i]);
        return list;
    }

    public static int due_count (Quiz quiz, Progress progress, DateTime today) {
        int n = 0;
        var list = askable (quiz);
        for (int i = 0; i < list.length; i++) if (progress.due (list[i].id, Progress.day (today))) n++;
        return n;
    }

    public Question? current { get { return queue.length > 0 ? queue[0] : null; } }

    public void answer (bool knew) {
        if (queue.length == 0) return;
        var q = queue[0];
        queue.remove_index (0);
        progress.answered (q.id, knew, missed.contains (q.id), today);
        if (knew) {
            known++;
        } else {
            missed.add (q.id);
            queue.insert (int.min (GAP, queue.length), q);
        }
    }
}

}
