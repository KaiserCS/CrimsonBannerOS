// SPDX-License-Identifier: GPL-3.0-or-later
// A whiteboard: pages without edges, each a list of marks, and its file (README.md, "The file"). A mark is never changed
// once it's on a page, only replaced, so an undo step is a list of what was there. No GTK here, so the tests run anywhere.
namespace Whiteboard {

public errordomain BoardError { FORMAT, NEWER }

public enum Kind {
    PEN, LINE, ARROW, BOX, OVAL, TEXT;

    public unowned string id () {
        switch (this) {
        case LINE: return "line";
        case ARROW: return "arrow";
        case BOX: return "box";
        case OVAL: return "oval";
        case TEXT: return "text";
        default: return "pen";
        }
    }

    public static Kind? from_id (string id) {
        foreach (var k in new Kind[] { PEN, LINE, ARROW, BOX, OVAL, TEXT }) if (k.id () == id) return k;
        return null;
    }
}

public struct Rect {
    public double x;
    public double y;
    public double w;
    public double h;

    public bool meets (Rect o) { return x <= o.x + o.w && o.x <= x + w && y <= o.y + o.h && o.y <= y + h; }

    public Rect grown (double by) { return { x - by, y - by, w + 2 * by, h + 2 * by }; }

    public Rect with (Rect o) {
        double l = double.min (x, o.x), t = double.min (y, o.y);
        return { l, t, double.max (x + w, o.x + o.w) - l, double.max (y + h, o.y + o.h) - t };
    }
}

/// One thing on a page. Places are in the page's own units, a screen's pixels at 100%.
public class Mark : Object {
    public const string[] COLOURS = { "ink", "red", "blue", "green", "orange" };
    public const double FAR = 1000000;          // no mark is further from the middle than this

    public Kind kind { get; private set; }
    public string colour { get; private set; }  // by name: ink is dark on a light board and light on a dark one
    public double width { get; private set; }   // of the line; of a text, its letters' height
    public double[] points;                     // x, y, x, y…: a pen's path; a shape's two corners; a text's top left
    public string text { get; private set; }
    public double[] pressure;                   // of a pen tablet, 0 to 1 at each of a path's points; empty: a mouse's or a finger's
    public Rect bounds { get; private set; }

    public Mark (Kind kind, string colour, double width, double[] points, string text = "", double[]? pressure = null) {
        this.kind = kind;
        this.colour = colour in COLOURS ? colour : "ink";
        this.width = width.clamp (1, 400);
        this.points = points;
        this.text = text;
        if (kind == Kind.PEN && pressure != null && pressure.length == points.length / 2) this.pressure = pressure;
        else this.pressure = {};
        if (kind == Kind.TEXT) {
            double w, h;
            Drawing.measure (text, this.width, out w, out h);
            bounds = { points[0], points[1], w, h };
            return;
        }
        double l = points[0], r = l, t = points[1], b = t;
        for (int i = 2; i + 1 < points.length; i += 2) {
            l = double.min (l, points[i]); r = double.max (r, points[i]);
            t = double.min (t, points[i + 1]); b = double.max (b, points[i + 1]);
        }
        Rect all = { l, t, r - l, b - t };
        bounds = all.grown (widest () / 2 + (kind == Kind.ARROW ? head () : 0));
    }

    /// How long an arrow's head is.
    public double head () { return 8 + width * 3; }

    /// How wide the line is where the pen pressed that hard: the width chosen at half its strength.
    public double width_at (double pressure) { return width * (0.25 + 1.5 * pressure); }

    private double widest () {
        double most = pressure.length == 0 ? 0.5 : 0;
        foreach (var p in pressure) most = double.max (most, p);
        return width_at (most);
    }

    public Mark moved (double dx, double dy) {
        var p = new double[points.length];
        for (int i = 0; i < p.length; i += 2) {
            p[i] = (points[i] + dx).clamp (-FAR, FAR);
            p[i + 1] = (points[i + 1] + dy).clamp (-FAR, FAR);
        }
        return new Mark (kind, colour, width, p, text, pressure);
    }

    /// Whether the mark passes within `reach` of a place. A box or an oval is its line, not what's inside it.
    public bool near (double x, double y, double reach) {
        if (!bounds.meets ({ x - reach, y - reach, 2 * reach, 2 * reach })) return false;
        double r = reach + widest () / 2;
        switch (kind) {
        case Kind.TEXT: return true;
        case Kind.BOX:
            double a = points[0], b = points[1], c = points[2], d = points[3];
            return away (x, y, a, b, c, b) <= r || away (x, y, c, b, c, d) <= r || away (x, y, c, d, a, d) <= r || away (x, y, a, d, a, b) <= r;
        case Kind.OVAL:
            double cx = (points[0] + points[2]) / 2, cy = (points[1] + points[3]) / 2;
            double rx = Math.fabs (points[2] - points[0]) / 2, ry = Math.fabs (points[3] - points[1]) / 2;
            double px = cx + rx, py = cy;
            for (int i = 1; i <= 64; i++) {
                double qx = cx + rx * Math.cos (i * Math.PI / 32), qy = cy + ry * Math.sin (i * Math.PI / 32);
                if (away (x, y, px, py, qx, qy) <= r) return true;
                px = qx; py = qy;
            }
            return false;
        default:
            if (points.length == 2) return Math.hypot (x - points[0], y - points[1]) <= r;
            for (int i = 0; i + 3 < points.length; i += 2)
                if (away (x, y, points[i], points[i + 1], points[i + 2], points[i + 3]) <= r) return true;
            return false;
        }
    }

    /// How far a place is from a straight piece.
    private static double away (double x, double y, double ax, double ay, double bx, double by) {
        double dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy;
        double t = l == 0 ? 0 : (((x - ax) * dx + (y - ay) * dy) / l).clamp (0, 1);
        return Math.hypot (x - ax - t * dx, y - ay - t * dy);
    }

    internal void write (Json.Builder b) {
        b.begin_object ();
        put (b, "kind", kind.id ());
        put (b, "colour", colour);
        put (b, "width", number (width));
        var s = new StringBuilder ();
        for (int i = 0; i + 1 < points.length; i += 2) {
            if (i > 0) s.append_c (' ');
            s.append (number (points[i]));
            s.append_c (',');
            s.append (number (points[i + 1]));
        }
        put (b, "points", s.str);
        if (pressure.length > 0) {
            string[] each = {};
            foreach (var p in pressure) each += "%d".printf ((int) Math.round (p * 100));
            put (b, "pressure", string.joinv (" ", each));
        }
        if (kind == Kind.TEXT) put (b, "text", text);
        b.end_object ();
    }

    internal static Mark read (Json.Object o, string where) throws BoardError {
        var kind = Kind.from_id (Whiteboard.text (o, "kind", where));
        if (kind == null) throw new BoardError.FORMAT ("%s has a mark of a kind that isn't known".printf (where));
        double width;
        if (!parse (Whiteboard.text (o, "width", where), out width)) throw new BoardError.FORMAT ("%s has a mark without a width".printf (where));
        double[] p = {};
        foreach (var pair in Whiteboard.text (o, "points", where).split (" ")) {
            if (pair == "") continue;
            var xy = pair.split (",");
            double x = 0, y = 0;
            if (xy.length != 2 || !parse (xy[0], out x) || !parse (xy[1], out y)) throw new BoardError.FORMAT ("%s has a mark that isn't in a place".printf (where));
            p += x.clamp (-FAR, FAR);
            p += y.clamp (-FAR, FAR);
        }
        bool enough = kind == Kind.PEN ? p.length >= 2 : p.length == (kind == Kind.TEXT ? 2 : 4);
        if (!enough) throw new BoardError.FORMAT ("%s has a mark that isn't whole".printf (where));
        double[] pressure = {};
        foreach (var part in Whiteboard.text (o, "pressure", where).split (" ")) {
            double n;
            if (part == "") continue;
            if (!parse (part, out n)) throw new BoardError.FORMAT ("%s has a mark whose pressure can't be read".printf (where));
            pressure += (n / 100).clamp (0, 1);
        }
        return new Mark (kind, Whiteboard.text (o, "colour", where), width, p, Whiteboard.text (o, "text", where), pressure);
    }

    /// To a tenth, with a point whatever the language: 12, 12.5.
    private static string number (double n) {
        var buffer = new char[double.DTOSTR_BUF_SIZE];
        var s = n.format (buffer, "%.1f");
        if (s.has_suffix (".0")) s = s.substring (0, s.length - 2);
        return s == "-0" ? "0" : s;
    }

    private static bool parse (string s, out double n) {
        unowned string rest;
        n = 0;
        if (s == "" || !(s[0].isdigit () || s[0] == '-')) return false;
        if (!double.try_parse (s, out n, out rest) || rest != "") return false;
        return n.is_finite ();
    }
}

/// A page: what's on it, from the back to the front.
public class Page : Object {
    public GenericArray<Mark> marks = new GenericArray<Mark> ();

    public Page copy () {
        var p = new Page ();
        for (int i = 0; i < marks.length; i++) p.marks.add (marks[i]);
        return p;
    }

    /// Where everything is; false when nothing is.
    public bool extent (out Rect all) {
        all = {};
        for (int i = 0; i < marks.length; i++) all = i == 0 ? marks[0].bounds : all.with (marks[i].bounds);
        return marks.length > 0;
    }

    /// The front mark at a place, or -1.
    public int at (double x, double y, double reach) {
        for (int i = marks.length - 1; i >= 0; i--) if (marks[i].near (x, y, reach)) return i;
        return -1;
    }

    /// What's written on it, for a screen reader.
    public string words () {
        string[] w = {};
        for (int i = 0; i < marks.length; i++) if (marks[i].kind == Kind.TEXT) w += marks[i].text;
        int drawn = marks.length - w.length;
        if (marks.length == 0) return "Nothing on this page yet";
        if (drawn == 1) w += "1 drawing";
        else if (drawn > 1) w += "%d drawings".printf (drawn);
        return string.joinv (". ", w);
    }
}

public class Board : Object {
    public const string FORMAT = "crimson-board";
    public const int VERSION = 1;
    private const int STEPS = 200;              // how far back undo goes

    /// The pages as they were, and the one that was open.
    private class Step : Object {
        public GenericArray<Page> pages = new GenericArray<Page> ();
        public int at;
    }

    public string title = "";
    public bool dark = false;
    public bool dots = false;
    public GenericArray<Page> pages = new GenericArray<Page> ();
    public int at = 0;                          // the open page
    public string path = "";                    // "": nowhere (the example)
    private GenericArray<Step> before = new GenericArray<Step> ();
    private GenericArray<Step> after = new GenericArray<Step> ();

    public Board (string title = "") {
        this.title = title;
        pages.add (new Page ());
    }

    public string name { owned get { return title.strip () == "" ? "Untitled board" : title.strip (); } }
    public Page page { get { return pages[at]; } }
    public bool can_undo { get { return before.length > 0; } }
    public bool can_redo { get { return after.length > 0; } }

    private Step now () {
        var s = new Step ();
        for (int i = 0; i < pages.length; i++) s.pages.add (pages[i].copy ());
        s.at = at;
        return s;
    }

    /// Call before a change, so it can be undone.
    public void remember () {
        before.add (now ());
        if (before.length > STEPS) before.remove_index (0);
        after = new GenericArray<Step> ();
    }

    /// Takes back a remember() nothing came of.
    public void forget () { if (before.length > 0) before.remove_index (before.length - 1); }

    public bool undo () { return go (before, after); }
    public bool redo () { return go (after, before); }

    private bool go (GenericArray<Step> from, GenericArray<Step> to) {
        if (from.length == 0) return false;
        to.add (now ());
        var s = from[from.length - 1];
        from.remove_index (from.length - 1);
        pages = s.pages;
        at = s.at;
        return true;
    }

    /// A new page after the open one, and opens it.
    public void add_page () {
        remember ();
        pages.insert (++at, new Page ());
    }

    /// Takes the open page away; the last one is emptied instead.
    public void remove_page () {
        remember ();
        pages.remove_index (at);
        if (pages.length == 0) pages.add (new Page ());
        if (at >= pages.length) at = pages.length - 1;
    }

    // ── the file ──

    public string to_text () {
        var b = new Json.Builder ();
        b.begin_object ();
        put (b, "format", FORMAT);
        b.set_member_name ("version");
        b.add_int_value (VERSION);
        put (b, "title", title);
        b.set_member_name ("dark");
        b.add_boolean_value (dark);
        b.set_member_name ("dots");
        b.add_boolean_value (dots);
        b.set_member_name ("pages");
        b.begin_array ();
        for (int i = 0; i < pages.length; i++) {
            b.begin_array ();
            for (int k = 0; k < pages[i].marks.length; k++) pages[i].marks[k].write (b);
            b.end_array ();
        }
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.indent = 1;
        g.root = b.get_root ();
        return g.to_data (null) + "\n";
    }

    public static Board from_text (string data) throws BoardError {
        var parser = new Json.Parser ();
        try {
            if (!data.validate ()) throw new BoardError.FORMAT ("");
            parser.load_from_data (data);
        } catch (Error e) { throw new BoardError.FORMAT ("It isn't a whiteboard, or it's damaged"); }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new BoardError.FORMAT ("It isn't a whiteboard, or it's damaged");
        var o = root.get_object ();
        if (text (o, "format", "The board") != FORMAT) throw new BoardError.FORMAT ("It isn't a whiteboard");
        var v = o.get_member ("version");
        if (v == null || v.get_node_type () != Json.NodeType.VALUE || v.get_value_type () != typeof (int64) || v.get_int () < 1)
            throw new BoardError.FORMAT ("It doesn't say which version of the format it's in");
        if (v.get_int () > VERSION) throw new BoardError.NEWER ("It was made by a newer version of Whiteboard. Update Whiteboard to open it");
        var b = new Board (text (o, "title", "The board"));
        b.dark = flag (o, "dark");
        b.dots = flag (o, "dots");
        var pages = o.get_member ("pages");
        if (pages == null || pages.get_node_type () != Json.NodeType.ARRAY) throw new BoardError.FORMAT ("It has no pages");
        b.pages = new GenericArray<Page> ();
        foreach (var n in pages.get_array ().get_elements ()) {
            var where = "Page %d".printf (b.pages.length + 1);
            if (n.get_node_type () != Json.NodeType.ARRAY) throw new BoardError.FORMAT ("%s can't be read".printf (where));
            var p = new Page ();
            foreach (var m in n.get_array ().get_elements ()) {
                if (m.get_node_type () != Json.NodeType.OBJECT) throw new BoardError.FORMAT ("%s can't be read".printf (where));
                p.marks.add (Mark.read (m.get_object (), where));
            }
            b.pages.add (p);
        }
        if (b.pages.length == 0) b.pages.add (new Page ());
        return b;
    }

    public static Board load (string path) throws Error {
        string data;
        FileUtils.get_contents (path, out data);
        var b = from_text (data);
        b.path = path;
        return b;
    }

    /// Replaces the file whole, so a full disk or a crash leaves the old one.
    public void write_to (string to) throws Error { FileUtils.set_contents (to, to_text ()); }

    /// The title as a file's name: no slashes, control characters or leading dots, and not too long.
    public static string clean (string title) {
        var b = new StringBuilder ();
        int at = 0;
        unichar c;
        while (title.get_next_char (ref at, out c)) b.append_unichar (c == '/' || c.iscntrl () ? ' ' : c);
        var s = b.str.strip ();
        while (s.has_prefix (".")) s = s.substring (1).strip ();
        while (s.length > 120) s = s.substring (0, s.index_of_nth_char (s.char_count () - 1));
        return s == "" ? "Whiteboard" : s;
    }

    /// What a board's file's name ends in, and what it ended in before: those still open, and keep their names.
    public const string EXTENSION = ".cbboard";
    public const string OLD_EXTENSION = ".board";

    public static bool is_name (string name) { return name.has_suffix (EXTENSION) || name.has_suffix (OLD_EXTENSION); }

    /// Where a new board of that title goes: never over one that's there.
    public static string free_path (string folder, string title) {
        var stem = clean (title);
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
internal string text (Json.Object o, string name, string where) throws BoardError {
    if (!o.has_member (name)) return "";
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string))
        throw new BoardError.FORMAT ("%s can't be read: \"%s\" isn't text".printf (where, name));
    return n.get_string ();
}

private bool flag (Json.Object o, string name) {
    var n = o.get_member (name);
    return n != null && n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (bool) && n.get_boolean ();
}

}
