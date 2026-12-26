// SPDX-License-Identifier: GPL-3.0-or-later
// One PDF the document is made from: Folio's own copy of it, the reader that draws it, and what it already has on its
// pages (comments, form fields).
namespace Folio {

/// A page's words, and where each letter is.
public class PageText : Object {
    public string text = "";
    public unichar[] letters = {};
    public float[] at = {};             // x, y, right, bottom of each

    public Rect rect (int i) { return Rect (at[i * 4], at[i * 4 + 1], at[i * 4 + 2] - at[i * 4], at[i * 4 + 3] - at[i * 4 + 1]); }

    /// The letter nearest a point; how far off it is too.
    public int nearest (double x, double y, out double off) {
        int best = -1;
        off = double.MAX;
        for (int i = 0; i < letters.length; i++) {
            if (letters[i] == '\n') continue;
            var r = rect (i);
            double dx = double.max (0, double.max (r.x - x, x - r.x - r.w)), dy = double.max (0, double.max (r.y - y, y - r.y - r.h));
            double d = Math.hypot (dx, dy * 3);         // along a line before across lines
            if (d < off) { off = d; best = i; }
        }
        return best;
    }

    public string between (int a, int b) {
        var s = new StringBuilder ();
        for (int i = int.max (0, a); i <= b && i < letters.length; i++) s.append_unichar (letters[i]);
        return s.str;
    }

    /// The box of each line of these letters, four numbers each.
    public double[] boxes (int a, int b) {
        Rect[] r = {};
        bool open = false;
        Rect line = Rect (0, 0, 0, 0);
        for (int i = int.max (0, a); i <= b && i < letters.length; i++) {
            if (letters[i] == '\n') { if (open) r += line; open = false; continue; }
            var c = rect (i);
            if (c.w <= 0 || c.h <= 0) continue;
            // the same line: beside it, and level with it
            if (open && c.y < line.y + line.h * 0.6 && c.y + c.h > line.y + line.h * 0.4 && c.x >= line.x - 1 && c.x - line.x - line.w < 3 * c.h) line = line.with (c);
            else { if (open) r += line; line = c; open = true; }
        }
        if (open) r += line;
        double[] n = {};
        foreach (var one in r) { n += one.x; n += one.y; n += one.w; n += one.h; }
        return n;
    }

    private static bool in_word (unichar c) { return c.isalnum () || c == '\'' || c == '’' || c == '_' || c == '-' || c.ismark (); }

    public void word (int at, out int a, out int b) {
        a = b = at;
        if (at < 0 || at >= letters.length || !in_word (letters[at])) return;
        while (a > 0 && in_word (letters[a - 1])) a--;
        while (b + 1 < letters.length && in_word (letters[b + 1])) b++;
    }

    public void line (int at, out int a, out int b) {
        a = b = at;
        while (a > 0 && letters[a - 1] != '\n') a--;
        while (b + 1 < letters.length && letters[b + 1] != '\n') b++;
    }
}

public class Link : Object {
    public Rect area;
    public int page = -1;               // of the same file, or -1
    public double down;
    public string web = "";
}

public enum FieldKind { TEXT, CHOICE, CHECK, RADIO, BUTTON, SIGNATURE }

/// One place a field is on a page.
public class Widget : Object {
    public int page;
    public int origin;                  // which of the page's annotations
    public Rect box;
    public int turn = 0;                // quarter turns clockwise its words are drawn at
    public string on = "";              // the value it stands for when it's ticked
    public string back = "";
    public string edge = "";
    public double edge_width = 0;
}

public class Field : Object {
    public string key;                  // the source and the field's object
    public FieldKind kind;
    public string name = "";
    public string tip = "";
    public string value = "";           // as the file has it; a ticked box's or button's is its Widget.on, unticked ""
    public string[] options = {};       // a choice's: what's kept
    public string[] labels = {};        // and what's shown
    public bool editable = false;       // a choice that takes other words too
    public bool lines = false;
    public bool secret = false;
    public bool comb = false;
    public bool fixed_value = false;    // the author lets nobody change it
    public bool required = false;
    public int most = 0;                // letters, or 0
    public int align = 0;
    public double size = 0;             // 0: what fits
    public string font = "Sans";
    public string colour = "#000000";
    public GenericArray<Widget> widgets = new GenericArray<Widget> ();

    public string shown (string v) {
        for (int i = 0; i < options.length; i++) if (options[i] == v) return labels[i];
        return v;
    }

    public string label { get { return tip != "" ? tip : name; } }
}

public class Source : Object {
    private static int counter = 0;
    public int id;
    public string file { get; private set; }        // its name in the working folder
    public string name { get; private set; }        // what it was called
    public string? password = null;
    public Tools tools;

    public int count { get { return sizes.length / 2; } }
    private double[] sizes = {};
    public string[] labels = {};
    public Json.Object about = new Json.Object ();  // what the reader said when it opened it
    public Objects objects;
    public string locked_why = "";                  // why it can only be read
    public GenericArray<Field> fields = new GenericArray<Field> ();
    private HashTable<int, GenericArray<Mark>> found = new HashTable<int, GenericArray<Mark>> (direct_hash, direct_equal);
    private GenericSet<int> given = new GenericSet<int> (direct_hash, direct_equal);

    private Subprocess? reader = null;
    private DataInputStream answers;
    private OutputStream questions;
    private bool busy = false;
    private Queue<Turn> waiting = new Queue<Turn> ();
    private class Turn { public SourceFunc go; public Turn (owned SourceFunc f) { go = (owned) f; } }

    public Source (Tools tools, string file, string name) {
        this.tools = tools;
        this.file = file;
        this.name = name;
        id = counter++;
        objects = new Objects (tools, file, null);
    }

    public double width (int page) { return page >= 0 && page < count ? sizes[page * 2] : 612; }
    public double height (int page) { return page >= 0 && page < count ? sizes[page * 2 + 1] : 792; }

    /// Copies a file in to work on, so nothing that happens to it meanwhile matters.
    public static async Source take (Tools tools, File from) throws Error {
        var name = tools.fresh ("file") + ".pdf";
        yield from.copy_async (File.new_for_path (tools.at (name)), FileCopyFlags.TARGET_DEFAULT_PERMS | FileCopyFlags.OVERWRITE, Priority.DEFAULT, null, null);
        FileUtils.chmod (tools.at (name), 0600);
        return new Source (tools, name, from.get_basename () ?? "Document");
    }

    // ── the reader ──

    public class Answer : Object { public Json.Object said; public uint8[] data; }

    /// Asks the reader one thing, after what was asked before.
    public async Answer ask (Json.Object q) throws Error {
        if (busy) {
            // (next_turn () keeps <busy> set for whoever it calls)
            waiting.push_tail (new Turn (ask.callback));
            yield;
        }
        busy = true;
        try {
            for (int again = 0; ; again++) {
                try {
                    if (reader == null) yield start ();
                    return yield exchange (q);
                } catch (IOError e) {
                    // the reader is gone: once more with a new one, unless this question is what ends it
                    stop ();
                    if (again > 0) throw new Trouble.BROKEN ("this part of the file can't be read");
                }
            }
        } finally {
            next_turn ();
        }
    }

    private void next_turn () {
        busy = false;
        if (waiting.is_empty ()) return;
        busy = true;                    // it's the next one's turn, whoever asks meanwhile
        var t = waiting.pop_head ();
        Idle.add (() => { t.go (); return GLib.Source.REMOVE; });
    }

    private async void start () throws Error {
        reader = tools.start_reader ();
        answers = new DataInputStream (reader.get_stdout_pipe ());
        answers.byte_order = DataStreamByteOrder.HOST_ENDIAN;
        questions = reader.get_stdin_pipe ();
        if (count > 0) yield exchange (opening ());
    }

    public void stop () {
        if (reader != null) reader.force_exit ();
        reader = null;
    }

    private Json.Object opening () {
        var q = question ("open");
        q.set_string_member ("file", file);
        if (password != null) q.set_string_member ("password", password);
        return q;
    }

    public static Json.Object question (string ask, int page = -1) {
        var q = new Json.Object ();
        q.set_string_member ("ask", ask);
        if (page >= 0) q.set_int_member ("page", page);
        return q;
    }

    private async Answer exchange (Json.Object q) throws Error {
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (q);
        var line = Json.to_string (n, false) + "\n";
        size_t sent;
        yield questions.write_all_async (line.data, Priority.DEFAULT, null, out sent);
        yield questions.flush_async ();
        var back = yield answers.read_line_utf8_async (Priority.DEFAULT, null);
        if (back == null) throw new IOError.CLOSED ("the reader stopped");
        var p = new Json.Parser ();
        p.load_from_data (back, -1);
        var a = new Answer ();
        a.said = p.get_root ().dup_object ();
        var size = (size_t) a.said.get_int_member ("bytes");
        if (size > 0) {
            a.data = new uint8[size];
            size_t got;
            yield answers.read_all_async (a.data, Priority.DEFAULT, null, out got);
            if (got != size) throw new IOError.CLOSED ("the reader stopped");
        }
        if (a.said.has_member ("error")) {
            if (a.said.get_string_member_with_default ("kind", "") == "password") throw new Trouble.PASSWORD ("it's locked with a password");
            throw new Trouble.BROKEN ("%s", a.said.get_string_member ("error"));
        }
        return a;
    }

    /// Opens it. Trouble.PASSWORD when it needs one, or this isn't it.
    public async void open (string? password) throws Error {
        this.password = password;
        about = (yield ask (opening ())).said;
        double[] s = {};
        string[] l = {};
        about.get_array_member ("pages").foreach_element ((a, i, n) => {
            var p = n.get_array ();
            s += double.max (1, p.get_double_element (0));
            s += double.max (1, p.get_double_element (1));
            l += p.get_string_element (2);
        });
        if (s.length == 0) throw new Trouble.BROKEN ("it has no pages");
        sizes = s;
        labels = l;
        objects = new Objects (tools, file, password);
        try {
            yield objects.open ();
            if (objects.pages.length != count) throw new Trouble.BROKEN ("its pages can't be counted");
            yield take_stock ();
        } catch (Error e) {
            // it can still be read
            debug ("only for reading: %s", e.message);
            locked_why = e.message;
            fields = new GenericArray<Field> ();
            found = new HashTable<int, GenericArray<Mark>> (direct_hash, direct_equal);
        }
    }

    /// Part of a page as a picture: <scale> dots a point, from (x, y) in those dots on the page as it's turned.
    public async Cairo.ImageSurface picture (int page, double scale, int x, int y, int w, int h, int turn, int[] hide, HashTable<string, bool>? ticks) throws Error {
        var q = question ("draw", page);
        q.set_double_member ("scale", scale);
        q.set_double_member ("x", x);
        q.set_double_member ("y", y);
        q.set_int_member ("w", w);
        q.set_int_member ("h", h);
        q.set_int_member ("turn", turn);
        var a = new Json.Array ();
        foreach (var k in hide) a.add_int_element (k);
        q.set_array_member ("hide", a);
        if (ticks != null && ticks.length > 0) {
            var t = new Json.Object ();
            ticks.foreach ((k, v) => t.set_boolean_member (k, v));
            q.set_object_member ("set", t);
        }
        var r = yield ask (q);
        var s = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
        int stride = (int) r.said.get_int_member ("stride");
        if (s.status () != Cairo.Status.SUCCESS || r.data.length < stride * h || s.get_stride () != stride) throw new Trouble.FAILED ("no memory for the page");
        s.flush ();
        Memory.copy (s.get_data (), r.data, stride * h);
        s.mark_dirty ();
        return s;
    }

    private HashTable<int, PageText> texts = new HashTable<int, PageText> (direct_hash, direct_equal);

    /// If they've been read already.
    public PageText? words_now (int page) { return texts[page]; }

    public async PageText words (int page) throws Error {
        if (texts.contains (page)) return texts[page];
        var a = yield ask (question ("text", page));
        var t = new PageText ();
        t.text = a.said.get_string_member ("text");
        unichar c;
        unichar[] l = {};
        for (int i = 0; t.text.get_next_char (ref i, out c); ) l += c;
        int n = int.min (l.length, (int) (a.data.length / 16));
        t.letters = l[0:n];
        t.at = new float[n * 4];
        Memory.copy (t.at, a.data, n * 16);
        if (texts.length > 300) texts.remove_all ();
        texts[page] = t;
        return t;
    }

    public async Rect[] find (int page, string text, bool match_case, bool whole) throws Error {
        var q = question ("find", page);
        q.set_string_member ("text", text);
        q.set_boolean_member ("case", match_case);
        q.set_boolean_member ("whole", whole);
        var a = yield ask (q);
        Rect[] r = {};
        a.said.get_array_member ("found").foreach_element ((x, i, n) => { r += rect_of (n.get_array ()); });
        return r;
    }

    private static Rect rect_of (Json.Array a) {
        return Rect (a.get_double_element (0), a.get_double_element (1), a.get_double_element (2), a.get_double_element (3));
    }

    public async GenericArray<Link> links (int page) throws Error {
        var a = yield ask (question ("links", page));
        var r = new GenericArray<Link> ();
        a.said.get_array_member ("links").foreach_element ((x, i, n) => {
            var o = n.get_object ();
            var l = new Link ();
            l.area = rect_of (o.get_array_member ("area"));
            l.page = (int) o.get_int_member ("page");
            l.down = o.get_double_member ("down");
            l.web = o.get_string_member ("web");
            r.add (l);
        });
        return r;
    }

    public bool allows (string what) { return about.get_boolean_member_with_default (what, true); }

    // ── what's on its pages already ──

    /// Which of a page's annotations Folio took in as marks.
    public int[] imported (int page) {
        int[] r = {};
        var m = found[page];
        if (m != null) foreach (var x in m) r += x.origin;
        return r;
    }

    /// Those marks, for a page of the document that shows this one.
    public GenericArray<Mark> marks_for (Place p) {
        var r = new GenericArray<Mark> ();
        var m = found[p.page];
        if (m == null) return r;
        // the file's own names the first time; the same page again needs others
        bool again = given.contains (p.page);
        given.add (p.page);
        var names = new HashTable<string, string> (str_hash, str_equal);
        foreach (var x in m) names[x.id] = again ? Uuid.string_random () : x.id;
        foreach (var x in m) {
            var c = x.copy ();
            c.on = p.id;
            c.id = names[x.id];
            c.reply_to = x.reply_to == "" ? "" : names[x.reply_to] ?? "";
            r.add (c);
        }
        return r;
    }

    public GenericArray<Field> fields_on (int page) {
        var r = new GenericArray<Field> ();
        foreach (var f in fields) foreach (var w in f.widgets) if (w.page == page) { r.add (f); break; }
        return r;
    }

    public Field? field (string key) {
        foreach (var f in fields) if (f.key == key) return f;
        return null;
    }

    private async void take_stock () throws Error {
        var o = objects;
        yield o.need_pages (o.pages);
        string[] refs = {};
        var root = o.trailer != null && o.trailer.has_member ("/Root") ? Objects.ref_of (o.trailer.get_member ("/Root")) : null;
        if (root != null) refs += root;
        foreach (var p in o.pages) {
            var a = o.array (o.key (o.object (p), "/Annots"));
            if (a != null) a.foreach_element ((x, i, n) => { var r = Objects.ref_of (n); if (r != null) refs += r; });
        }
        yield o.need (refs);

        // fields: up to what holds each one's name, and what its boxes can be
        var form = root == null ? null : o.object (root);
        string[] next = {};
        if (form != null && form.has_member ("/AcroForm")) { var r = Objects.ref_of (form.get_member ("/AcroForm")); if (r != null) next += r; }
        string[] up = refs;
        for (int depth = 0; depth < 12; depth++) {
            foreach (var r in up) {
                var d = o.object (r);
                if (d == null || (depth == 0 && o.text (d, "/Subtype") != "Widget")) continue;
                foreach (var k in new string[] { "/Parent", "/MK", "/AP", "/Opt", "/BS", "/N" }) if (d.has_member (k)) { var x = Objects.ref_of (d.get_member (k)); if (x != null) next += x; }
                var ap = o.dict (d.has_member ("/AP") ? d.get_member ("/AP") : null);
                if (ap != null && ap.has_member ("/N")) { var x = Objects.ref_of (ap.get_member ("/N")); if (x != null) next += x; }
            }
            if (next.length == 0) break;
            yield o.need (next);
            up = next;
            next = {};
        }
        var acro = o.dict (o.key (form, "/AcroForm"));

        var by_key = new HashTable<string, Field> (str_hash, str_equal);
        for (int p = 0; p < o.pages.length; p++) {
            var a = o.array (o.key (o.object (o.pages[p]), "/Annots"));
            if (a == null) continue;
            var frame = o.frame (o.pages[p]);
            var here = new GenericArray<Mark> ();
            var ids = new HashTable<string, string> (str_hash, str_equal);
            for (uint k = 0; k < a.get_length (); k++) {
                var node = a.get_element (k);
                var d = o.dict (node);
                if (d == null) continue;
                var r = Objects.ref_of (node) ?? "";
                if (o.text (d, "/Subtype") == "Widget") { take_field (acro, d, r, p, (int) k, frame, by_key); continue; }
                var m = take_mark (d, frame, (int) k);
                if (m == null) continue;
                if (m.id == "" || ids.contains ("id " + m.id)) m.id = "%d-%d-%u".printf (id, p, k);
                ids["id " + m.id] = "";
                if (r != "") ids[r] = m.id;
                m.set_data<string> ("irt", d.has_member ("/IRT") ? Objects.ref_of (d.get_member ("/IRT")) ?? "" : "");
                here.add (m);
            }
            foreach (var m in here) {
                var irt = m.get_data<string> ("irt");
                if (irt == "") continue;
                m.reply_to = ids[irt] ?? "";
                if (m.reply_to != "" && m.kind == Kind.NOTE) m.kind = Kind.REPLY;
            }
            if (here.length > 0) found[p] = here;
        }
    }

    private string colour_of (double[] c) {
        if (c.length == 1) return Drawing.hex (c[0], c[0], c[0]);
        if (c.length == 3) return Drawing.hex (c[0], c[1], c[2]);
        if (c.length == 4) return Drawing.hex ((1 - c[0]) * (1 - c[3]), (1 - c[1]) * (1 - c[3]), (1 - c[2]) * (1 - c[3]));
        return "";
    }

    /// The size and colour in a default appearance: "0 0 1 rg /Helv 12 Tf".
    private void default_look (string da, out double size, out string colour, out string font) {
        size = 0;
        colour = "#000000";
        font = "Sans";
        double[] n = {};
        string name = "";
        foreach (var w in da.replace ("\n", " ").replace ("\r", " ").split (" ")) {
            if (w == "") continue;
            double v;
            if (w[0] == '/') name = w.down ();
            else if (double.try_parse (w, out v)) n += v;
            else {
                if (w == "Tf" && n.length > 0) {
                    size = Math.fabs (n[n.length - 1]).clamp (0, 300);
                    if ("cour" in name || "mono" in name) font = "Monospace";
                    else if ("tim" in name || "tiro" in name || "serif" in name || "tibo" in name) font = "Serif";
                }
                else if (w == "g" || w == "rg" || w == "k") { var c = colour_of (n); if (c != "") colour = c; }
                n = {};
            }
        }
    }

    private void take_field (Json.Object? acro, Json.Object widget, string r, int page, int origin, Frame frame, HashTable<string, Field> by_key) {
        var o = objects;
        // the field is the nearest thing with a name; what isn't said on it is said above it
        Json.Object[] line = { widget };
        string? key = r;
        bool named = widget.has_member ("/T");
        string name = o.text (widget, "/T");
        var at = widget;
        for (int i = 0; i < 12 && at.has_member ("/Parent"); i++) {
            var up = Objects.ref_of (at.get_member ("/Parent"));
            var d = o.dict (at.get_member ("/Parent"));
            if (d == null || up == null) break;
            line += d;
            if (d.has_member ("/T")) {
                if (!named) { key = up; named = true; name = o.text (d, "/T"); }
                else name = o.text (d, "/T") + "." + name;
            }
            at = d;
        }
        if (key == "" || !named) return;
        Json.Node? type = said (line, "/FT");
        var ft = Objects.words (type);
        int flags = (int) Objects.number_of (said (line, "/Ff"));
        var f = by_key["%d:%s".printf (id, key)];
        if (f == null) {
            f = new Field ();
            f.key = "%d:%s".printf (id, key);
            f.name = name;
            f.tip = Objects.words (said (line, "/TU"));
            f.fixed_value = (flags & 1) != 0;
            f.required = (flags & 2) != 0;
            var v = said (line, "/V");
            switch (ft) {
            case "Tx":
                f.kind = FieldKind.TEXT;
                f.lines = (flags & (1 << 12)) != 0;
                f.secret = (flags & (1 << 13)) != 0;
                f.most = (int) Objects.number_of (said (line, "/MaxLen"));
                f.comb = (flags & (1 << 24)) != 0 && f.most > 0 && !f.lines && !f.secret;
                f.value = Objects.words (v).replace ("\r\n", "\n").replace ("\r", "\n");
                break;
            case "Ch":
                f.kind = FieldKind.CHOICE;
                f.editable = (flags & (1 << 18)) != 0;
                if (v != null && v.get_node_type () == Json.NodeType.ARRAY) v = v.get_array ().get_length () > 0 ? v.get_array ().get_element (0) : null;
                f.value = Objects.words (v);
                var opt = o.array (said (line, "/Opt"));
                string[] kept = {}, seen = {};
                for (uint i = 0; opt != null && i < opt.get_length (); i++) {
                    var n = o.follow (opt.get_element (i));
                    var pair = o.array (n);
                    kept += Objects.words (pair != null && pair.get_length () > 0 ? o.follow (pair.get_element (0)) : n);
                    seen += Objects.words (pair != null && pair.get_length () > 1 ? o.follow (pair.get_element (1)) : n);
                }
                f.options = kept;
                f.labels = seen;
                break;
            case "Btn":
                f.kind = (flags & (1 << 16)) != 0 ? FieldKind.BUTTON : (flags & (1 << 15)) != 0 ? FieldKind.RADIO : FieldKind.CHECK;
                f.value = Objects.words (v);
                if (f.value == "Off") f.value = "";
                break;
            case "Sig": f.kind = FieldKind.SIGNATURE; f.value = v == null ? "" : "signed"; break;
            default: return;
            }
            var da = said (line, "/DA") ?? o.key (acro, "/DA");
            default_look (Objects.words (da), out f.size, out f.colour, out f.font);
            f.align = (int) Objects.number_of (said (line, "/Q") ?? o.key (acro, "/Q"));
            by_key[f.key] = f;
            fields.add (f);
        }
        if (((int) o.number (widget, "/F") & 2) != 0) return;          // hidden
        var b = Frame.box (o.numbers (o.key (widget, "/Rect")), { 0, 0, 0, 0 });
        if (b[2] <= b[0] || b[3] <= b[1]) return;
        var w = new Widget ();
        w.page = page;
        w.origin = origin;
        w.box = frame.rect_to_view (b);
        var mk = o.dict (o.key (widget, "/MK"));
        w.turn = ((frame.turn - (int) o.number (mk, "/R") / 90) % 4 + 4) % 4;
        w.back = colour_of (o.numbers (o.key (mk, "/BG")));
        w.edge = colour_of (o.numbers (o.key (mk, "/BC")));
        if (w.edge != "") w.edge_width = o.number (o.dict (o.key (widget, "/BS")), "/W", 1);
        if (f.kind == FieldKind.CHECK || f.kind == FieldKind.RADIO) {
            var n = o.dict (o.key (o.dict (o.key (widget, "/AP")), "/N"));
            if (n != null) foreach (var state in n.get_members ()) if (state != "/Off") w.on = state.substring (1);
            if (w.on == "") w.on = f.kind == FieldKind.CHECK ? "Yes" : "";
            if (w.on == "") return;
        }
        f.widgets.add (w);
    }

    private Json.Node? said (Json.Object[] line, string name) {
        foreach (var d in line) { var v = objects.key (d, name); if (v != null) return v; }
        return null;
    }

    /// An annotation as a mark, or null for one that isn't a comment (a link, a pop-up, a film).
    private Mark? take_mark (Json.Object d, Frame frame, int origin) {
        var o = objects;
        var sub = o.text (d, "/Subtype");
        var rect = Frame.box (o.numbers (o.key (d, "/Rect")), { 0, 0, 0, 0 });
        var box = frame.rect_to_view (rect);
        if (((int) o.number (d, "/F") & 2) != 0 && !d.has_member ("/IRT")) return null;      // hidden (a reply always is)
        Mark? m = null;
        if (d.has_member ("/CrimsonFolio")) {
            m = Mark.from_text (o.text (d, "/CrimsonFolio"), 0);
            // moved or reworded by another program since: then what the file says counts
            if (m != null) {
                var was = m.kind == Kind.NOTE ? m.box : m.extent;
                if (Math.fabs (was.x - box.x) > 1 || Math.fabs (was.y - box.y) > 1 || Math.fabs (was.w - box.w) > 1 || Math.fabs (was.h - box.h) > 1) m = null;
            }
            if (m != null && m.kind == Kind.TEXT && o.text (d, "/Contents").replace ("\r", "\n") != m.text) m = null;
        }
        if (m == null) {
            Kind kind;
            switch (sub) {
            case "Highlight": kind = Kind.HIGHLIGHT; break;
            case "Underline": case "Squiggly": kind = Kind.UNDERLINE; break;
            case "StrikeOut": kind = Kind.STRIKE; break;
            case "Text": kind = Kind.NOTE; break;
            case "FreeText": kind = Kind.TEXT; break;
            case "Ink": kind = Kind.PEN; break;
            case "Line": kind = Kind.LINE; break;
            case "Square": kind = Kind.BOX; break;
            case "Circle": kind = Kind.OVAL; break;
            case "Stamp": case "Polygon": case "PolyLine": case "Caret": kind = Kind.STAMP; break;
            default: return null;
            }
            m = new Mark (kind, 0);
            m.box = box;
            var c = colour_of (o.numbers (o.key (d, "/C")));
            m.colour = c != "" ? c : kind == Kind.HIGHLIGHT || kind == Kind.NOTE ? "#FFD84D" : "#000000";
            m.fill = colour_of (o.numbers (o.key (d, "/IC")));
            m.opacity = o.number (d, "/CA", 1).clamp (0.05, 1);
            var bs = o.dict (o.key (d, "/BS"));
            var border = o.numbers (o.key (d, "/Border"));
            m.width = o.number (bs, "/W", border.length >= 3 ? border[2] : 1);
            switch (kind) {
            case Kind.HIGHLIGHT: case Kind.UNDERLINE: case Kind.STRIKE:
                var q = o.numbers (o.key (d, "/QuadPoints"));
                double[] b = {};
                for (int i = 0; i + 7 < q.length; i += 8) {
                    double l = double.MAX, t = double.MAX, r = -double.MAX, f = -double.MAX;
                    for (int k = 0; k < 8; k += 2) {
                        double x, y;
                        frame.to_view (q[i + k], q[i + k + 1], out x, out y);
                        l = double.min (l, x); r = double.max (r, x); t = double.min (t, y); f = double.max (f, y);
                    }
                    b += l; b += t; b += r - l; b += f - t;
                }
                if (b.length == 0) b = { box.x, box.y, box.w, box.h };
                m.runs.add (new Run (b));
                m.measure ();
                break;
            case Kind.PEN:
                var list = o.array (o.key (d, "/InkList"));
                for (uint i = 0; list != null && i < list.get_length (); i++) {
                    var stroke = in_view (frame, o.numbers (list.get_element (i)));
                    if (stroke.length >= 2) m.runs.add (new Run (stroke));
                }
                if (m.runs.length == 0) m.still = true; else m.measure ();
                break;
            case Kind.LINE:
                var p = in_view (frame, o.numbers (o.key (d, "/L")));
                var le = o.array (o.key (d, "/LE"));
                if (le != null && le.get_length () == 2 && Objects.words (o.follow (le.get_element (1))) != "None") m.kind = Kind.ARROW;
                if (p.length == 4) { m.runs.add (new Run (p)); m.measure (); } else m.still = true;
                break;
            case Kind.NOTE: m.box = Rect (box.x, box.y, 20, 20); break;
            case Kind.TEXT:
                string font;
                default_look (o.text (d, "/DA"), out m.size, out m.colour, out font);
                m.font = font;
                if (m.size == 0) m.size = 12;
                m.fill = c;
                m.turn = 0;
                if (bs == null && border.length < 3) m.width = 0;
                break;
            case Kind.STAMP: m.still = true; m.turn = 0; break;
            default: break;
            }
            m.text = o.text (d, "/Contents").replace ("\r\n", "\n").replace ("\r", "\n");
            if (kind == Kind.STAMP && m.text == "") m.text = o.text (d, "/Subj") != "" ? o.text (d, "/Subj") : o.text (d, "/Name");
        } else if (m.commented) m.text = o.text (d, "/Contents").replace ("\r\n", "\n").replace ("\r", "\n");
        m.origin = origin;
        m.touched = false;
        m.id = o.text (d, "/NM");
        m.who = o.text (d, "/T");
        m.when = date (o.text (d, "/M"));
        return m;
    }

    private static double[] in_view (Frame f, double[] p) {
        double[] r = {};
        for (int i = 0; i + 1 < p.length; i += 2) { double x, y; f.to_view (p[i], p[i + 1], out x, out y); r += x; r += y; }
        return r;
    }

    /// "D:20261226094100+01'00'" as ISO 8601, or "".
    public static string date (string d) {
        var s = d.has_prefix ("D:") ? d.substring (2) : d;
        int n = 0;
        while (n < s.length && s[n].isdigit ()) n++;
        if (n < 8) return "";
        var t = s.substring (0, n) + "00000000000000".substring (int.min (n, 14));
        var zone = s.substring (n).replace ("'", ":");
        if (zone.has_suffix (":")) zone = zone.substring (0, zone.length - 1);
        if (zone == "" || zone[0] == 'Z') zone = "Z";
        var when = new DateTime.from_iso8601 ("%s-%s-%sT%s:%s:%s%s".printf (t.substring (0, 4), t.substring (4, 2), t.substring (6, 2), t.substring (8, 2), t.substring (10, 2), t.substring (12, 2), zone), new TimeZone.utc ());
        return when == null ? "" : when.format_iso8601 ();
    }
}

}
