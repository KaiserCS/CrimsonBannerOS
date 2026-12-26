// SPDX-License-Identifier: GPL-3.0-or-later
// What's being done to a document: its pages in order, what has been put on them, the answers in its form, and undo.
// The files it's made from are never changed. A mark or a page isn't changed either but replaced, so what undo goes back
// to is a list of the ones there were. Places on a page are in points from its top left, as its file shows it.
namespace Folio {

public struct Rect {
    public double x; public double y; public double w; public double h;

    public Rect (double x, double y, double w, double h) { this.x = x; this.y = y; this.w = w; this.h = h; }

    public static Rect between (double ax, double ay, double bx, double by) {
        return Rect (double.min (ax, bx), double.min (ay, by), Math.fabs (bx - ax), Math.fabs (by - ay));
    }

    public bool holds (double px, double py, double near = 0) { return px >= x - near && px <= x + w + near && py >= y - near && py <= y + h + near; }
    public bool meets (Rect o) { return x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h; }
    public Rect grown (double by) { return Rect (x - by, y - by, w + 2 * by, h + 2 * by); }

    public Rect with (Rect o) {
        double l = double.min (x, o.x), t = double.min (y, o.y);
        return Rect (l, t, double.max (x + w, o.x + o.w) - l, double.max (y + h, o.y + o.h) - t);
    }
}

public enum Kind {
    HIGHLIGHT, UNDERLINE, STRIKE, NOTE, TEXT, PEN, LINE, ARROW, BOX, OVAL, STAMP, TICK, CROSS, SIGNATURE, REDACT, REPLY;

    private const string[] NAMES = { "highlight", "underline", "strike", "note", "text", "pen", "line", "arrow", "box", "oval", "stamp", "tick", "cross", "signature", "redact", "reply" };
    private const string[] WORDS = { "Highlight", "Underline", "Strikethrough", "Note", "Text", "Drawing", "Line", "Arrow", "Box", "Oval", "Stamp", "Tick", "Cross", "Signature", "To be redacted", "Reply" };

    public unowned string to_name () { return NAMES[(int) this]; }
    public unowned string words () { return WORDS[(int) this]; }

    public static int from_name (string s) {
        for (int i = 0; i < NAMES.length; i++) if (NAMES[i] == s) return i;
        return -1;
    }

    /// It lies on words, so it's made of boxes and doesn't move.
    public bool on_words () { return this == HIGHLIGHT || this == UNDERLINE || this == STRIKE; }
    /// It has a size of its own that can be pulled.
    public bool has_box () { return this == TEXT || this == BOX || this == OVAL || this == STAMP || this == TICK || this == CROSS || this == SIGNATURE || this == REDACT; }
}

/// A run of points: x, y, x, y…; for marks on words and for redactions, x, y, width, height of each box.
public class Run : Object {
    public double[] p;
    public Run (double[] p) { this.p = p; }
}

/// Something put on a page. Not changed once it's in a State: take a copy (), change that and put it in its place.
public class Mark : Object {
    public Kind kind;
    public string id = "";              // the annotation's name in the file (NM)
    public int on;                      // the Place it's on
    public string colour = "#C8102E";
    public string fill = "";            // "": none
    public double width = 2;            // of its lines
    public double opacity = 1;
    public Rect box = Rect (0, 0, 0, 0);
    public GenericArray<Run> runs = new GenericArray<Run> ();
    public string text = "";            // a text's words, a stamp's; otherwise what's said about it
    public string font = "Sans";
    public double size = 12;            // the letters', in points
    public int turn = 0;                // quarter turns, so it's upright on a page turned when it was put there
    public string who = "";
    public string when = "";            // ISO 8601
    public string reply_to = "";        // the id of what this answers
    public Bytes? picture = null;       // a signature's, as PNG
    public int origin = -1;             // which of the page's annotations it was in the file, or -1
    public bool touched = true;         // false: just as the file has it, so the file's own drawing is shown and kept
    public bool still = false;          // another program drew it in a way we can't: it can be answered or deleted

    public Mark (Kind kind, int on) { this.kind = kind; this.on = on; }

    public Mark copy () {
        var m = new Mark (kind, on);
        m.id = id; m.colour = colour; m.fill = fill; m.width = width; m.opacity = opacity; m.box = box; m.runs = runs;
        m.text = text; m.font = font; m.size = size; m.turn = turn; m.who = who; m.when = when; m.reply_to = reply_to;
        m.picture = picture; m.origin = origin; m.touched = touched; m.still = still;
        return m;
    }

    /// The words are about the mark, rather than the mark itself.
    public bool commented { get { return kind != Kind.TEXT && kind != Kind.STAMP && kind != Kind.SIGNATURE && kind != Kind.TICK && kind != Kind.CROSS && kind != Kind.REDACT; } }

    /// Its box from its runs, where it's made of those.
    public void measure () {
        if (runs.length == 0) return;
        bool first = true;
        Rect r = Rect (0, 0, 0, 0);
        bool boxes = kind.on_words () || kind == Kind.REDACT;
        foreach (var run in runs) for (int i = 0; i + 1 < run.p.length; i += boxes ? 4 : 2) {
            var one = boxes ? Rect (run.p[i], run.p[i + 1], run.p[i + 2], run.p[i + 3]) : Rect (run.p[i], run.p[i + 1], 0, 0);
            r = first ? one : r.with (one);
            first = false;
        }
        box = r;
    }

    /// What it covers when drawn, wide enough for its lines and an arrow's head.
    public Rect extent { get {
        if (kind == Kind.PEN || kind == Kind.LINE) return box.grown (width / 2 + 1);
        if (kind == Kind.ARROW) return box.grown (width * 3 + 4);
        if (kind == Kind.UNDERLINE) return box.grown (1);
        return box;
    } }

    public Mark moved (double dx, double dy) {
        var m = copy ();
        m.touched = true;
        m.box.x += dx;
        m.box.y += dy;
        m.runs = new GenericArray<Run> ();
        bool boxes = kind.on_words () || kind == Kind.REDACT;
        foreach (var r in runs) {
            double[] p = r.p;
            for (int i = 0; i + 1 < p.length; i += boxes ? 4 : 2) { p[i] += dx; p[i + 1] += dy; }
            m.runs.add (new Run (p));
        }
        return m;
    }

    /// In a new box, its points going with it.
    public Mark fitted (Rect to) {
        var m = copy ();
        m.touched = true;
        m.box = to;
        if (runs.length > 0 && !kind.on_words ()) {
            m.runs = new GenericArray<Run> ();
            double sx = box.w > 0 ? to.w / box.w : 1, sy = box.h > 0 ? to.h / box.h : 1;
            bool boxes = kind == Kind.REDACT;
            foreach (var r in runs) {
                double[] p = r.p;
                for (int i = 0; i + 1 < p.length; i += boxes ? 4 : 2) {
                    p[i] = to.x + (p[i] - box.x) * sx;
                    p[i + 1] = to.y + (p[i + 1] - box.y) * sy;
                    if (boxes) { p[i + 2] *= sx; p[i + 3] *= sy; }
                }
                m.runs.add (new Run (p));
            }
        }
        return m;
    }

    /// Whether a press at this point is on it.
    public bool near (double px, double py, double slack) {
        if (!extent.holds (px, py, slack)) return false;
        if (kind.on_words () || kind == Kind.REDACT) {
            foreach (var r in runs) for (int i = 0; i + 3 < r.p.length; i += 4)
                if (Rect (r.p[i], r.p[i + 1], r.p[i + 2], r.p[i + 3]).holds (px, py, slack)) return true;
            return false;
        }
        if (kind == Kind.PEN || kind == Kind.LINE || kind == Kind.ARROW) {
            foreach (var r in runs) {
                if (r.p.length == 2 && Math.hypot (px - r.p[0], py - r.p[1]) <= width / 2 + slack) return true;
                for (int i = 0; i + 3 < r.p.length; i += 2)
                    if (from_line (px, py, r.p[i], r.p[i + 1], r.p[i + 2], r.p[i + 3]) <= width / 2 + slack) return true;
            }
            return false;
        }
        // an empty box or oval is taken by its line, so what's inside it can be reached
        if ((kind == Kind.BOX || kind == Kind.OVAL) && fill == "") {
            double edge = width / 2 + slack;
            if (kind == Kind.BOX) return !(box.w > 2 * edge && box.h > 2 * edge && box.grown (-edge).holds (px, py));
            double a = box.w / 2, b = box.h / 2;
            if (a < edge || b < edge) return true;
            double d = Math.hypot ((px - box.x - a) / a, (py - box.y - b) / b);
            return Math.fabs (d - 1) * double.min (a, b) <= edge;
        }
        return true;
    }

    private static double from_line (double x, double y, double ax, double ay, double bx, double by) {
        double dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy;
        double t = l == 0 ? 0 : (((x - ax) * dx + (y - ay) * dy) / l).clamp (0, 1);
        return Math.hypot (x - ax - t * dx, y - ay - t * dy);
    }

    // ── as it's kept inside its annotation, so ours can be changed again after it's saved ──

    public string to_text () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("v"); b.add_int_value (1);
        b.set_member_name ("kind"); b.add_string_value (kind.to_name ());
        b.set_member_name ("colour"); b.add_string_value (colour);
        b.set_member_name ("fill"); b.add_string_value (fill);
        b.set_member_name ("width"); b.add_double_value (width);
        b.set_member_name ("opacity"); b.add_double_value (opacity);
        b.set_member_name ("box"); numbers (b, { box.x, box.y, box.w, box.h });
        b.set_member_name ("runs");
        b.begin_array ();
        foreach (var r in runs) numbers (b, r.p);
        b.end_array ();
        b.set_member_name ("text"); b.add_string_value (text);
        b.set_member_name ("font"); b.add_string_value (font);
        b.set_member_name ("size"); b.add_double_value (size);
        b.set_member_name ("turn"); b.add_int_value (turn);
        if (picture != null) { b.set_member_name ("picture"); b.add_string_value (Base64.encode (picture.get_data ())); }
        b.end_object ();
        return Json.to_string (b.get_root (), false);
    }

    private static void numbers (Json.Builder b, double[] n) {
        b.begin_array ();
        foreach (var x in n) b.add_double_value (Math.round (x * 100) / 100);
        b.end_array ();
    }

    private static double[] read_numbers (Json.Object o, string name) {
        double[] r = {};
        if (o.has_member (name) && o.get_member (name).get_node_type () == Json.NodeType.ARRAY)
            o.get_array_member (name).foreach_element ((a, i, n) => { r += Objects.number_of (n); });
        return r;
    }

    /// Null when it isn't one of ours, or has been changed into something that isn't.
    public static Mark? from_text (string s, int on) {
        try {
            var p = new Json.Parser ();
            p.load_from_data (s, -1);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
            var o = root.get_object ();
            int k = Kind.from_name (o.get_string_member_with_default ("kind", ""));
            if (k < 0 || o.get_int_member_with_default ("v", 0) != 1) return null;
            var m = new Mark ((Kind) k, on);
            m.colour = colour_or (o.get_string_member_with_default ("colour", ""), "#C8102E");
            m.fill = colour_or (o.get_string_member_with_default ("fill", ""), "");
            m.width = o.get_double_member_with_default ("width", 2).clamp (0, 200);
            m.opacity = o.get_double_member_with_default ("opacity", 1).clamp (0.05, 1);
            var b = read_numbers (o, "box");
            if (b.length != 4) return null;
            m.box = Rect (b[0], b[1], b[2], b[3]);
            if (o.has_member ("runs")) {
                bool bad = false;
                o.get_array_member ("runs").foreach_element ((a, i, n) => {
                    double[] r = {};
                    if (n.get_node_type () != Json.NodeType.ARRAY) { bad = true; return; }
                    n.get_array ().foreach_element ((a2, i2, e) => { r += Objects.number_of (e); });
                    m.runs.add (new Run (r));
                });
                if (bad) return null;
            }
            m.text = o.get_string_member_with_default ("text", "");
            m.font = o.get_string_member_with_default ("font", "Sans");
            m.size = o.get_double_member_with_default ("size", 12).clamp (2, 400);
            m.turn = (int) o.get_int_member_with_default ("turn", 0) & 3;
            if (o.has_member ("picture")) m.picture = new Bytes (Base64.decode (o.get_string_member ("picture")));
            return m;
        } catch (Error e) { return null; }
    }

    public static string colour_or (string s, string otherwise) {
        if (s.length != 7 || s[0] != '#') return otherwise;
        for (int i = 1; i < 7; i++) if (!s[i].isxdigit ()) return otherwise;
        return s;
    }
}

/// A page of the document: a page of one of its files, and how far it has been turned.
public class Place : Object {
    public int id;
    public Source source;
    public int page;
    public int turn = 0;                // quarter turns clockwise, beyond the file's own

    public Place (int id, Source source, int page, int turn = 0) { this.id = id; this.source = source; this.page = page; this.turn = turn & 3; }

    /// The page's size as its file shows it, and as the person has turned it.
    public double file_w { get { return source.width (page); } }
    public double file_h { get { return source.height (page); } }
    public double w { get { return turn % 2 == 0 ? file_w : file_h; } }
    public double h { get { return turn % 2 == 0 ? file_h : file_w; } }

    /// From the turned page to the file's.
    public void inward (double x, double y, out double fx, out double fy) {
        switch (turn) {
        case 1: fx = y; fy = file_h - x; break;
        case 2: fx = file_w - x; fy = file_h - y; break;
        case 3: fx = file_w - y; fy = x; break;
        default: fx = x; fy = y; break;
        }
    }

    public void outward (double fx, double fy, out double x, out double y) {
        switch (turn) {
        case 1: x = file_h - fy; y = fx; break;
        case 2: x = file_w - fx; y = file_h - fy; break;
        case 3: x = fy; y = file_w - fx; break;
        default: x = fx; y = fy; break;
        }
    }

    public Rect rect_outward (Rect r) {
        double ax, ay, bx, by;
        outward (r.x, r.y, out ax, out ay);
        outward (r.x + r.w, r.y + r.h, out bx, out by);
        return Rect.between (ax, ay, bx, by);
    }

    public Rect rect_inward (Rect r) {
        double ax, ay, bx, by;
        inward (r.x, r.y, out ax, out ay);
        inward (r.x + r.w, r.y + r.h, out bx, out by);
        return Rect.between (ax, ay, bx, by);
    }
}

public class Bookmark : Object {
    public string title;
    public int on;                      // the Place it goes to, or -1
    public double down;                 // points from the top of the page, as its file shows it
    public GenericArray<Bookmark> inside = new GenericArray<Bookmark> ();

    public Bookmark (string title, int on, double down) { this.title = title; this.on = on; this.down = down; }

    public Bookmark copy () {
        var b = new Bookmark (title, on, down);
        foreach (var i in inside) b.inside.add (i.copy ());
        return b;
    }
}

/// How the document stands. A copy shares its pages and marks.
public class State : Object {
    public GenericArray<Place> places = new GenericArray<Place> ();
    public GenericArray<Mark> marks = new GenericArray<Mark> ();
    /// Form answers that differ from the file's, by Field.key.
    public HashTable<string, string> answers = new HashTable<string, string> (str_hash, str_equal);
    public GenericArray<Bookmark> bookmarks = new GenericArray<Bookmark> ();
    public bool bookmarks_changed = false;
    public string title = "";
    public string author = "";
    public string subject = "";
    public string keywords = "";
    public bool about_changed = false;
    public bool redacted = false;       // something was redacted: nothing of the old file but its pages may be kept
    public string did = "";             // what was done to get here, for Undo's name

    public State copy () {
        var s = new State ();
        foreach (var p in places) s.places.add (p);
        foreach (var m in marks) s.marks.add (m);
        answers.foreach ((k, v) => { s.answers[k] = v; });
        s.bookmarks = bookmarks;
        s.bookmarks_changed = bookmarks_changed;
        s.title = title; s.author = author; s.subject = subject; s.keywords = keywords;
        s.about_changed = about_changed;
        s.redacted = redacted;
        return s;
    }

    public Place? place (int id) {
        foreach (var p in places) if (p.id == id) return p;
        return null;
    }

    public int index_of (int id) {
        for (int i = 0; i < places.length; i++) if (places[i].id == id) return i;
        return -1;
    }

    public Mark? mark (string id) {
        foreach (var m in marks) if (m.id == id) return m;
        return null;
    }

    public GenericArray<Mark> marks_on (int place) {
        var r = new GenericArray<Mark> ();
        foreach (var m in marks) if (m.on == place) r.add (m);
        return r;
    }

    /// Which of a page's annotations aren't to be drawn as the file has them: deleted, or changed since.
    public int[] hidden (Place p) {
        var there = new GenericSet<int> (direct_hash, direct_equal);
        foreach (var m in marks) if (m.on == p.id && m.origin >= 0 && !m.touched) there.add (m.origin);
        int[] r = {};
        foreach (int o in p.source.imported (p.page)) if (!there.contains (o)) r += o;
        return r;
    }
}

/// The document being worked on.
public class Work : Object {
    public const int MOST = 200;

    public State now { get; private set; default = new State (); }
    private GenericArray<State> past = new GenericArray<State> ();
    private GenericArray<State> future = new GenericArray<State> ();
    private State? kept = null;         // as it was last saved
    private int ids = 0;
    public GenericArray<Source> sources = new GenericArray<Source> ();
    public signal void changed ();

    public bool can_undo { get { return past.length > 0; } }
    public bool can_redo { get { return future.length > 0; } }
    public string undo_name { get { return can_undo ? now.did : ""; } }
    public string redo_name { get { return can_redo ? future[future.length - 1].did : ""; } }
    public bool unsaved { get { return kept != now; } }

    public int new_id () { return ++ids; }

    /// Starts from here, with nothing to undo.
    public void begin (State s, bool saved) {
        now = s;
        past = new GenericArray<State> ();
        future = new GenericArray<State> ();
        kept = saved ? s : null;
        changed ();
    }

    public void saved (State s) { kept = s; changed (); }

    /// Puts a changed copy of the state in its place. <did> names it: "highlight", "delete pages".
    public void put (State s, string did) {
        s.did = did;
        past.add (now);
        if (past.length > MOST) past.remove_index (0);
        future = new GenericArray<State> ();
        now = s;
        changed ();
    }

    public void undo () {
        if (!can_undo) return;
        future.add (now);
        now = past.steal_index (past.length - 1);
        changed ();
    }

    public void redo () {
        if (!can_redo) return;
        past.add (now);
        now = future.steal_index (future.length - 1);
        changed ();
    }

    // ── marks ──

    public void add (Mark m) {
        if (m.id == "") m.id = Uuid.string_random ();
        if (m.when == "") m.when = new DateTime.now_utc ().format_iso8601 ();
        var s = now.copy ();
        s.marks.add (m);
        put (s, m.kind.words ().down ());
    }

    /// Several, undone together.
    public void add_all (GenericArray<Mark> all) {
        if (all.length == 0) return;
        if (all.length == 1) { add (all[0]); return; }
        var s = now.copy ();
        foreach (var m in all) {
            m.id = Uuid.string_random ();
            m.when = new DateTime.now_utc ().format_iso8601 ();
            s.marks.add (m);
        }
        put (s, all[0].kind.words ().down ());
    }

    /// In place of the mark with the same id.
    public void change (Mark m, string did) {
        var s = now.copy ();
        for (int i = 0; i < s.marks.length; i++) if (s.marks[i].id == m.id) {
            m.touched = true;
            m.when = new DateTime.now_utc ().format_iso8601 ();
            s.marks[i] = m;
            put (s, did);
            return;
        }
    }

    /// With what answers it.
    public void remove (string[] ids) {
        var gone = new GenericSet<string> (str_hash, str_equal);
        foreach (var i in ids) gone.add (i);
        var s = now.copy ();
        bool more = true;
        while (more) {
            more = false;
            foreach (var m in s.marks) if (m.reply_to != "" && gone.contains (m.reply_to) && !gone.contains (m.id)) { gone.add (m.id); more = true; }
        }
        int before = s.marks.length;
        for (int i = s.marks.length - 1; i >= 0; i--) if (gone.contains (s.marks[i].id)) s.marks.remove_index (i);
        if (s.marks.length != before) put (s, ids.length == 1 ? "delete " + now.mark (ids[0]).kind.words ().down () : "delete marks");
    }

    public void answer (string key, string value) {
        if (now.answers[key] == value) return;
        var s = now.copy ();
        s.answers[key] = value;
        put (s, "form answer");
    }

    // ── pages ──

    private static bool among (int[] list, int n) {
        foreach (var x in list) if (x == n) return true;
        return false;
    }

    public void turn_pages (int[] at, int quarters) {
        var s = now.copy ();
        foreach (var i in at) { var p = s.places[i]; s.places[i] = new Place (p.id, p.source, p.page, p.turn + quarters + 4); }
        put (s, at.length == 1 ? "turn page" : "turn pages");
    }

    /// False when that would leave no pages.
    public bool remove_pages (int[] at) {
        if (at.length == 0 || at.length >= now.places.length) return false;
        var s = now.copy ();
        s.places = new GenericArray<Place> ();
        var gone = new GenericSet<int> (direct_hash, direct_equal);
        for (int i = 0; i < now.places.length; i++) if (among (at, i)) gone.add (now.places[i].id); else s.places.add (now.places[i]);
        for (int i = s.marks.length - 1; i >= 0; i--) if (gone.contains (s.marks[i].on)) s.marks.remove_index (i);
        put (s, at.length == 1 ? "delete page" : "delete pages");
        return true;
    }

    /// Moves these pages, in their order, to before the page now at <to> (or to the end). Gives where they are after.
    public int[] move_pages (int[] at, int to) {
        var moving = new GenericArray<Place> ();
        var rest = new GenericArray<Place> ();
        int before = 0;
        for (int i = 0; i < now.places.length; i++) {
            if (among (at, i)) moving.add (now.places[i]);
            else { if (i < to) before++; rest.add (now.places[i]); }
        }
        int[] landed = {};
        var s = now.copy ();
        s.places = new GenericArray<Place> ();
        for (int i = 0; i < before; i++) s.places.add (rest[i]);
        foreach (var p in moving) { landed += s.places.length; s.places.add (p); }
        for (int i = before; i < rest.length; i++) s.places.add (rest[i]);
        bool same = true;
        for (int i = 0; i < s.places.length; i++) if (s.places[i] != now.places[i]) same = false;
        if (!same) put (s, at.length == 1 ? "move page" : "move pages");
        return landed;
    }

    /// All of a file's pages, or these, with what's on them, before the page now at <to>.
    public int[] insert (Source from, int to, int[]? which = null) {
        var s = now.copy ();
        if (!has_source (from)) sources.add (from);
        int[] landed = {};
        int count = which == null ? from.count : which.length;
        for (int i = 0; i < count; i++) {
            var p = new Place (new_id (), from, which == null ? i : which[i]);
            s.places.insert (to + i, p);
            landed += to + i;
            foreach (var m in from.marks_for (p)) s.marks.add (m);
        }
        put (s, count == 1 ? "insert page" : "insert pages");
        return landed;
    }

    private bool has_source (Source x) {
        foreach (var s in sources) if (s == x) return true;
        return false;
    }

    /// The same pages once more, each after itself.
    public void repeat (int[] at) {
        var s = now.copy ();
        s.places = new GenericArray<Place> ();
        for (int i = 0; i < now.places.length; i++) {
            var p = now.places[i];
            s.places.add (p);
            if (!among (at, i)) continue;
            var again = new Place (new_id (), p.source, p.page, p.turn);
            s.places.add (again);
            var names = new HashTable<string, string> (str_hash, str_equal);
            foreach (var m in now.marks_on (p.id)) names[m.id] = Uuid.string_random ();
            foreach (var m in now.marks_on (p.id)) {
                var c = m.copy ();
                c.on = again.id;
                c.id = names[m.id];
                if (names.contains (c.reply_to)) c.reply_to = names[c.reply_to];
                s.marks.add (c);
            }
        }
        put (s, at.length == 1 ? "duplicate page" : "duplicate pages");
    }

    public void set_bookmarks (GenericArray<Bookmark> b, string did) {
        var s = now.copy ();
        s.bookmarks = b;
        s.bookmarks_changed = true;
        put (s, did);
    }

    public void set_about (string title, string author, string subject, string keywords) {
        if (now.title == title && now.author == author && now.subject == subject && now.keywords == keywords) return;
        var s = now.copy ();
        s.title = title; s.author = author; s.subject = subject; s.keywords = keywords;
        s.about_changed = true;
        put (s, "change of details");
    }
}

/// A document just opened: its pages, what's on them, and its bookmarks and details.
public State first_state (Work work, Source s) {
    var st = new State ();
    for (int i = 0; i < s.count; i++) {
        var p = new Place (work.new_id (), s, i);
        st.places.add (p);
        foreach (var m in s.marks_for (p)) st.marks.add (m);
    }
    st.title = s.about.get_string_member_with_default ("title", "");
    st.author = s.about.get_string_member_with_default ("author", "");
    st.subject = s.about.get_string_member_with_default ("subject", "");
    st.keywords = s.about.get_string_member_with_default ("keywords", "");
    if (s.about.has_member ("outline")) shelf (s.about.get_array_member ("outline"), st, st.bookmarks);
    return st;
}

/// Several files as one document, each with a bookmark that holds its own.
public State combined (Work work, GenericArray<Source> all) {
    var st = new State ();
    foreach (var s in all) {
        work.sources.add (s);
        var one = first_state (work, s);
        foreach (var p in one.places) st.places.add (p);
        foreach (var m in one.marks) st.marks.add (m);
        if (all.length == 1) { st.bookmarks = one.bookmarks; break; }
        var name = s.name.down ().has_suffix (".pdf") ? s.name.substring (0, s.name.length - 4) : s.name;
        var b = new Bookmark (name, one.places[0].id, 0);
        b.inside = one.bookmarks;
        st.bookmarks.add (b);
        st.bookmarks_changed = true;
    }
    return st;
}

private void shelf (Json.Array from, State st, GenericArray<Bookmark> to) {
    from.foreach_element ((a, i, n) => {
        var o = n.get_object ();
        int page = (int) o.get_int_member ("page");
        var b = new Bookmark (o.get_string_member ("title"), page >= 0 && page < st.places.length ? st.places[page].id : -1, o.get_double_member ("down"));
        if (o.has_member ("inside")) shelf (o.get_array_member ("inside"), st, b.inside);
        to.add (b);
    });
}

/// "1-3, 7" as pages from 0, in the order written; null when it isn't that or a page isn't there.
public int[]? pages_from (string words, int count) {
    int[] r = {};
    foreach (var part in words.replace ("–", "-").split (",")) {
        var s = part.strip ();
        if (s == "") continue;
        var ends = s.split ("-");
        if (ends.length > 2) return null;
        int[] n = {};
        foreach (var e in ends) {
            int v;
            if (!int.try_parse (e.strip (), out v) || v < 1 || v > count) return null;
            n += v;
        }
        int a = n[0], b = n[n.length - 1];
        for (int i = a; a <= b ? i <= b : i >= b; i += a <= b ? 1 : -1) r += i - 1;
    }
    return r.length == 0 ? null : r;
}

}
