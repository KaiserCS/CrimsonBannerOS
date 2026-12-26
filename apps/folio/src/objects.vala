// SPDX-License-Identifier: GPL-3.0-or-later
// A PDF's objects, read through qpdf's JSON (https://qpdf.readthedocs.io, "qpdf JSON", version 2) a few at a time, so a
// book of a thousand pages isn't read whole to change one. References are "12 0 R", names "/Name", text "u:…" and bytes "b:…".
namespace Folio {

public class Objects : Object {
    public string file { get; private set; }
    private Tools tools;
    private string? password;
    private HashTable<string, Json.Node> got = new HashTable<string, Json.Node> (str_hash, str_equal);
    /// Each page's object, in order.
    public string[] pages = {};
    public int highest { get; private set; default = 0; }       // the last object's number
    private Json.Node? header = null;

    public Objects (Tools tools, string file, string? password) {
        this.tools = tools;
        this.file = file;
        this.password = password;
    }

    private async Json.Object ask (string[] what) throws Error {
        string[] a = { file };
        if (password != null) a += "--password=" + password;
        a += "--json=2";
        foreach (var w in what) a += w;
        var text = yield tools.qpdf (a);
        var p = new Json.Parser ();
        try { p.load_from_data (text, -1); } catch (Error e) { throw new Trouble.BROKEN ("its parts can't be read"); }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new Trouble.BROKEN ("its parts can't be read");
        return root.dup_object ();
    }

    /// The pages and the trailer. First of all.
    public async void open () throws Error {
        var o = yield ask ({ "--json-key=pages", "--json-key=qpdf", "--json-object=trailer", "--json-stream-data=none" });
        string[] all = {};
        var list = o.get_array_member ("pages");
        for (uint i = 0; i < list.get_length (); i++) all += list.get_object_element (i).get_string_member ("object");
        pages = all;
        take (o);
    }

    private void take (Json.Object o) {
        var q = o.get_array_member ("qpdf");
        header = q.get_element (0).copy ();
        highest = (int) q.get_object_element (0).get_int_member ("maxobjectid");
        q.get_object_element (1).foreach_member ((obj, name, n) => {
            var key = name.has_prefix ("obj:") ? name.substring (4) : name;
            var v = n.get_object ();
            got[key] = v.has_member ("value") ? v.get_member ("value") : v.get_object_member ("stream").get_member ("dict");
            if (v.has_member ("stream")) streams[key] = v.get_object_member ("stream").get_member ("data");
        });
    }

    public HashTable<string, Json.Node?> streams = new HashTable<string, Json.Node?> (str_hash, str_equal);

    /// Reads these objects, if they haven't been.
    public async void need (string[] refs) throws Error {
        string[] a = {};
        var asked = new GenericSet<string> (str_hash, str_equal);
        foreach (var r in refs) {
            if (!is_ref (r) || got.contains (r) || asked.contains (r)) continue;
            asked.add (r);
            var parts = r.split (" ");
            a += "--json-object=%s,%s".printf (parts[0], parts[1]);
        }
        for (int i = 0; i < a.length; i += 4000) {
            string[] some = { "--json-key=qpdf", "--json-stream-data=none" };
            for (int k = i; k < a.length && k < i + 4000; k++) some += a[k];
            take (yield ask (some));
        }
        // one the file names but doesn't have is null, by the PDF rules
        asked.foreach ((r) => { if (!got.contains (r)) got[r] = new Json.Node (Json.NodeType.NULL); });
    }

    /// Every object, with what's in the streams or without.
    public async void everything (bool data) throws Error {
        take (yield ask ({ "--json-key=qpdf", data ? "--json-stream-data=inline" : "--json-stream-data=none", "--decode-level=none" }));
    }

    public GenericArray<string> names () {
        var r = new GenericArray<string> ();
        got.foreach ((k, v) => r.add (k));
        return r;
    }

    public static bool is_ref (string s) {
        if (!s.has_suffix (" R")) return false;
        var p = s.split (" ");
        return p.length == 3 && int.parse (p[0]) > 0;
    }

    public static unowned string? ref_of (Json.Node? n) {
        if (n == null || n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string)) return null;
        return is_ref (n.get_string ()) ? n.get_string () : null;
    }

    /// What a node is, through its reference if it's one that has been read.
    public Json.Node? follow (Json.Node? n) {
        var at = n;
        for (int i = 0; i < 8; i++) {
            var r = ref_of (at);
            if (r == null) break;
            at = got[r];
        }
        return at == null || at.is_null () ? null : at;
    }

    public Json.Object? dict (Json.Node? n) {
        var f = follow (n);
        return f != null && f.get_node_type () == Json.NodeType.OBJECT ? f.get_object () : null;
    }

    public Json.Array? array (Json.Node? n) {
        var f = follow (n);
        return f != null && f.get_node_type () == Json.NodeType.ARRAY ? f.get_array () : null;
    }

    public Json.Object? object (string r) { return dict (got[r]); }

    public Json.Node? key (Json.Object? d, string name) {
        return d == null || !d.has_member (name) ? null : follow (d.get_member (name));
    }

    /// Text or bytes as words; a name without its stroke; "" for anything else.
    public string text (Json.Object? d, string name) { return words (key (d, name)); }

    public static string words (Json.Node? n) {
        if (n == null || n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string)) return "";
        var s = n.get_string ();
        if (s.has_prefix ("u:") || s.has_prefix ("n:")) return s.substring (2);
        if (s.has_prefix ("b:")) {
            var b = new StringBuilder ();
            for (int i = 2; i + 1 < s.length; i += 2) b.append_unichar ((unichar) (s[i].xdigit_value () * 16 + s[i + 1].xdigit_value ()));
            return b.str;
        }
        return s.has_prefix ("/") ? s.substring (1) : s;
    }

    public static double number_of (Json.Node? n, double otherwise = 0) {
        if (n == null || n.get_node_type () != Json.NodeType.VALUE) return otherwise;
        var t = n.get_value_type ();
        if (t == typeof (int64)) return n.get_int ();
        if (t == typeof (double)) return n.get_double ();
        return otherwise;
    }

    public double number (Json.Object? d, string name, double otherwise = 0) { return number_of (key (d, name), otherwise); }

    public double[] numbers (Json.Node? n) {
        double[] r = {};
        var a = array (n);
        for (uint i = 0; a != null && i < a.get_length (); i++) r += number_of (follow (a.get_element (i)));
        return r;
    }

    public Json.Object? trailer { owned get { return dict (got["trailer"]); } }

    /// The JSON qpdf changes a file by: these objects, whole, in place of what they were.
    public string update (Json.Object objects) {
        var h = header.copy ();
        var top = new Json.Object ();
        var q = new Json.Array ();
        q.add_element (h);
        q.add_object_element (objects);
        top.set_array_member ("qpdf", q);
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (top);
        return Json.to_string (n, false);
    }

    // ── a page's place in the file's own coordinates ──

    /// Reads these pages, and what they take from the page tree above them.
    public async void need_pages (string[] refs) throws Error {
        yield need (refs);
        string[] up = refs;
        for (int i = 0; i < 40 && up.length > 0; i++) {
            string[] next = {};
            foreach (var r in up) {
                var d = object (r);
                if (d == null) continue;
                foreach (var k in new string[] { "/CropBox", "/MediaBox", "/Rotate", "/Annots" }) {
                    var x = d.has_member (k) ? ref_of (d.get_member (k)) : null;
                    if (x != null) next += x;
                }
                if (d.has_member ("/Parent") && !(d.has_member ("/MediaBox") && d.has_member ("/CropBox") && d.has_member ("/Rotate"))) {
                    var x = ref_of (d.get_member ("/Parent"));
                    if (x != null) next += x;
                }
            }
            yield need (next);
            up = {};
            foreach (var r in next) { var d = object (r); if (d != null && d.has_member ("/Kids")) up += r; }
        }
    }

    private Json.Node? inherited (string page, string name) {
        var d = object (page);
        for (int i = 0; i < 40 && d != null; i++) {
            var v = key (d, name);
            if (v != null) return v;
            d = dict (d.has_member ("/Parent") ? d.get_member ("/Parent") : null);
        }
        return null;
    }

    public Frame frame (string page) {
        var media = Frame.box (numbers (inherited (page, "/MediaBox")), { 0, 0, 612, 792 });
        var crop = Frame.box (numbers (inherited (page, "/CropBox")), media);
        // the part of the crop box that's on the page
        double[] b = { double.max (crop[0], media[0]), double.max (crop[1], media[1]), double.min (crop[2], media[2]), double.min (crop[3], media[3]) };
        if (b[2] <= b[0] || b[3] <= b[1]) b = media;
        int turn = (int) number_of (inherited (page, "/Rotate"));
        return new Frame (b, ((turn / 90) % 4 + 4) % 4);
    }
}

/// How a page as it's shown (points from its top left, down and to the right) lies in the file's coordinates.
public class Frame : Object {
    public double x0; public double y0; public double x1; public double y1;
    public int turn;            // quarter turns clockwise, by the page's own Rotate

    public Frame (double[] box, int turn) { x0 = box[0]; y0 = box[1]; x1 = box[2]; y1 = box[3]; this.turn = turn; }

    public static double[] box (double[] n, double[] otherwise) {
        if (n.length != 4 || n[0] == n[2] || n[1] == n[3]) return otherwise;
        return { double.min (n[0], n[2]), double.min (n[1], n[3]), double.max (n[0], n[2]), double.max (n[1], n[3]) };
    }

    public double width { get { return turn % 2 == 0 ? x1 - x0 : y1 - y0; } }
    public double height { get { return turn % 2 == 0 ? y1 - y0 : x1 - x0; } }

    public void to_file (double vx, double vy, out double x, out double y) {
        switch (turn) {
        case 1: x = x0 + vy; y = y0 + vx; break;
        case 2: x = x1 - vx; y = y0 + vy; break;
        case 3: x = x1 - vy; y = y1 - vx; break;
        default: x = x0 + vx; y = y1 - vy; break;
        }
    }

    public void to_view (double x, double y, out double vx, out double vy) {
        switch (turn) {
        case 1: vx = y - y0; vy = x - x0; break;
        case 2: vx = x1 - x; vy = y - y0; break;
        case 3: vx = y1 - y; vy = x1 - x; break;
        default: vx = x - x0; vy = y1 - y; break;
        }
    }

    /// A box as shown, as the file's lower left and upper right.
    public double[] rect_to_file (Rect r) {
        double ax, ay, bx, by;
        to_file (r.x, r.y, out ax, out ay);
        to_file (r.x + r.w, r.y + r.h, out bx, out by);
        return { double.min (ax, bx), double.min (ay, by), double.max (ax, bx), double.max (ay, by) };
    }

    public Rect rect_to_view (double[] b) {
        double ax, ay, bx, by;
        to_view (b[0], b[1], out ax, out ay);
        to_view (b[2], b[3], out bx, out by);
        return Rect.between (ax, ay, bx, by);
    }

    /// The matrix that keeps a drawing upright for the reader on a page that's turned <quarters>.
    public static double[] upright (int quarters) {
        switch (((quarters % 4) + 4) % 4) {
        case 1: return { 0, 1, -1, 0, 0, 0 };
        case 2: return { -1, 0, 0, -1, 0, 0 };
        case 3: return { 0, -1, 1, 0, 0, 0 };
        default: return { 1, 0, 0, 1, 0, 0 };
        }
    }
}

}
