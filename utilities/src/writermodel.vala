// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's document: blocks (paragraphs, tables, pictures, lines, page breaks), each paragraph a list of runs of
// text with one format. Offsets are byte offsets into a paragraph's UTF-8 text, as Pango counts them.
// Its own file is .cbdoc: this model as JSON. Text, Markdown and HTML here; OpenDocument and Word in writerformats.
namespace Utility {

public enum WStyle { NORMAL, H1, H2, H3, QUOTE, CODE }
public enum WList { NONE, BULLET, NUMBER }
public enum WAlign { LEFT, CENTER, RIGHT, JUSTIFY }
public enum WKind { PARA, TABLE, IMAGE, RULE, BREAK }

public const string CBDOC_TYPE = "application/x-crimson-document";

public string wstyle_name (WStyle s) {
    switch (s) {
    case WStyle.H1: return "h1";
    case WStyle.H2: return "h2";
    case WStyle.H3: return "h3";
    case WStyle.QUOTE: return "quote";
    case WStyle.CODE: return "code";
    default: return "normal";
    }
}

public WStyle wstyle_of (string? s) {
    switch (s) {
    case "h1": return WStyle.H1;
    case "h2": return WStyle.H2;
    case "h3": return WStyle.H3;
    case "quote": return WStyle.QUOTE;
    case "code": return WStyle.CODE;
    default: return WStyle.NORMAL;
    }
}

/// What people call the styles, for the style picker.
public string wstyle_label (WStyle s) {
    switch (s) {
    case WStyle.H1: return "Heading 1";
    case WStyle.H2: return "Heading 2";
    case WStyle.H3: return "Heading 3";
    case WStyle.QUOTE: return "Quote";
    case WStyle.CODE: return "Code";
    default: return "Body text";
    }
}

// the styles' sizes and spacing, in points: the editor, the PDF and the formats share them
public double wstyle_size (WStyle s) {
    switch (s) {
    case WStyle.H1: return 22;
    case WStyle.H2: return 16;
    case WStyle.H3: return 13;
    case WStyle.CODE: return 10;
    default: return 11;
    }
}
public bool wstyle_bold (WStyle s) { return s == WStyle.H1 || s == WStyle.H2 || s == WStyle.H3; }
public bool wstyle_italic (WStyle s) { return s == WStyle.QUOTE; }
public double wstyle_before (WStyle s) { return s == WStyle.H1 ? 14 : s == WStyle.H2 ? 12 : s == WStyle.H3 ? 9 : 0; }
public double wstyle_after (WStyle s) { return s == WStyle.H1 ? 8 : s == WStyle.H2 ? 6 : s == WStyle.H3 ? 4 : s == WStyle.CODE ? 1 : 6; }

public delegate void WRunFn (WRun r);
public delegate void WAct ();

public double wclamp (double v, double lo, double hi) { return v < lo ? lo : v > hi ? hi : v; }

/// A stretch of text in one format.
public class WRun : Object {
    public string text = "";
    public bool bold;
    public bool italic;
    public bool underline;
    public bool strike;
    public bool sup;
    public bool sub;
    public string? font;
    public double size;          // points; 0: the style's
    public string? color;        // #RRGGBB
    public string? highlight;
    public string? link;

    public WRun copy () { return copy_with (text); }

    public WRun copy_with (string t) {
        var r = new WRun ();
        r.text = t; r.bold = bold; r.italic = italic; r.underline = underline; r.strike = strike; r.sup = sup; r.sub = sub;
        r.font = font; r.size = size; r.color = color; r.highlight = highlight; r.link = link;
        return r;
    }

    public bool same_format (WRun o) {
        return bold == o.bold && italic == o.italic && underline == o.underline && strike == o.strike && sup == o.sup && sub == o.sub &&
               font == o.font && size == o.size && color == o.color && highlight == o.highlight && link == o.link;
    }

    public bool plain () { return same_format (new WRun ()); }
}

public class WPara : Object {
    public WStyle style;
    public WAlign align;
    public WList list;
    public int level;
    public double spacing = 1.0;
    public GenericArray<WRun> runs = new GenericArray<WRun> ();
    public int version;          // bumped on each change, so a layout knows it's stale

    public WPara.of_text (string t, WStyle s = WStyle.NORMAL) {
        style = s;
        if (t != "") { var r = new WRun (); r.text = t; runs.add (r); }
    }

    public string text () {
        var b = new StringBuilder ();
        foreach (var r in runs) b.append (r.text);
        return b.str;
    }

    public int length () {
        int n = 0;
        foreach (var r in runs) n += r.text.length;
        return n;
    }

    public void touch () { version++; }

    public WPara copy () {
        var p = shell ();
        foreach (var r in runs) p.runs.add (r.copy ());
        return p;
    }

    /// The paragraph's settings without its text.
    public WPara shell () {
        var p = new WPara ();
        p.style = style; p.align = align; p.list = list; p.level = level; p.spacing = spacing;
        return p;
    }

    /// A run boundary at off; the index of the run that starts there.
    private int split_run (int off) {
        int pos = 0;
        for (int i = 0; i < runs.length; i++) {
            var r = runs[i];
            if (off == pos) return i;
            if (off < pos + r.text.length) {
                int k = off - pos;
                var tail = r.copy_with (r.text.substring (k));
                r.text = r.text.substring (0, k);
                runs.insert (i + 1, tail);
                return i + 1;
            }
            pos += r.text.length;
        }
        return runs.length;
    }

    public void insert (int off, string t, WRun fmt) {
        if (t == "") return;
        off = clamp_int (off, 0, length ());
        int i = split_run (off);
        if (i > 0 && runs[i - 1].same_format (fmt)) runs[i - 1].text += t;
        else runs.insert (i, fmt.copy_with (t));
        normalize ();
        touch ();
    }

    public void remove_range (int start, int len) {
        if (len <= 0) return;
        start = clamp_int (start, 0, length ());
        int end = clamp_int (start + len, 0, length ());
        int a = split_run (start);
        int b = split_run (end);
        for (int i = b - 1; i >= a; i--) runs.remove_index (i);
        normalize ();
        touch ();
    }

    public void format (int start, int len, WRunFn f) {
        if (len <= 0) return;
        int end = clamp_int (start + len, 0, length ());
        int a = split_run (clamp_int (start, 0, end));
        int b = split_run (end);
        for (int i = a; i < b; i++) f (runs[i]);
        normalize ();
        touch ();
    }

    /// The format typing at off carries on with: the run the cursor is just after, else the first.
    public WRun format_at (int off) {
        if (runs.length == 0) return new WRun ();
        int pos = 0;
        WRun? before = null;
        foreach (var r in runs) {
            if (off > pos && off <= pos + r.text.length) { before = r; break; }
            pos += r.text.length;
        }
        var c = (before ?? runs[0]).copy_with ("");
        c.link = null;    // typing after a link isn't more of the link
        if (before != null && before.link != null && off < pos + before.text.length) c.link = before.link;
        return c;
    }

    public WRun? run_at (int off) {
        int pos = 0;
        foreach (var r in runs) {
            if (off < pos + r.text.length) return r;
            pos += r.text.length;
        }
        return null;
    }

    /// Cuts the paragraph at off; this keeps the head, the tail is returned.
    public WPara split_at (int off) {
        off = clamp_int (off, 0, length ());
        int i = split_run (off);
        var tail = shell ();
        for (int k = i; k < runs.length; k++) tail.runs.add (runs[k]);
        while (runs.length > i) runs.remove_index (runs.length - 1);
        tail.normalize ();
        normalize ();
        touch ();
        return tail;
    }

    public void append (WPara o) {
        foreach (var r in o.runs) runs.add (r.copy ());
        normalize ();
        touch ();
    }

    public void normalize () {
        for (int i = runs.length - 1; i >= 0; i--) if (runs[i].text == "") runs.remove_index (i);
        for (int i = runs.length - 1; i > 0; i--)
            if (runs[i - 1].same_format (runs[i])) { runs[i - 1].text += runs[i].text; runs.remove_index (i); }
    }

    /// Bold, italic and the rest across a range: true only when all of it has it.
    public bool all_have (int start, int end, string what) {
        if (end <= start) { var f = format_at (start); return run_flag (f, what); }
        int pos = 0;
        bool any = false;
        foreach (var r in runs) {
            int a = pos, b = pos + r.text.length;
            pos = b;
            if (b <= start || a >= end) continue;
            any = true;
            if (!run_flag (r, what)) return false;
        }
        return any;
    }
}

public bool run_flag (WRun r, string what) {
    switch (what) {
    case "bold": return r.bold;
    case "italic": return r.italic;
    case "underline": return r.underline;
    case "strike": return r.strike;
    case "sup": return r.sup;
    case "sub": return r.sub;
    default: return false;
    }
}

public void set_run_flag (WRun r, string what, bool on) {
    switch (what) {
    case "bold": r.bold = on; break;
    case "italic": r.italic = on; break;
    case "underline": r.underline = on; break;
    case "strike": r.strike = on; break;
    case "sup": r.sup = on; if (on) r.sub = false; break;
    case "sub": r.sub = on; if (on) r.sup = false; break;
    default: break;
    }
}

public class WBlock : Object {
    public WKind kind;
    public WPara? para;
    public GenericArray<GenericArray<WPara>>? rows;     // a table: one paragraph a cell
    public bool header_row;
    public Bytes? image;
    public string image_type = "image/png";
    public double img_w;                                 // points; 0: the picture's own
    public double img_h;
    public WAlign img_align = WAlign.CENTER;

    public WBlock.of (WPara p) { kind = WKind.PARA; para = p; }

    public WBlock.table (int r, int c) {
        kind = WKind.TABLE;
        rows = new GenericArray<GenericArray<WPara>> ();
        for (int i = 0; i < r; i++) {
            var row = new GenericArray<WPara> ();
            for (int j = 0; j < c; j++) row.add (new WPara ());
            rows.add (row);
        }
    }

    public WBlock copy () {
        var b = new WBlock ();
        b.kind = kind; b.header_row = header_row; b.image = image; b.image_type = image_type;
        b.img_w = img_w; b.img_h = img_h; b.img_align = img_align;
        if (para != null) b.para = para.copy ();
        if (rows != null) {
            b.rows = new GenericArray<GenericArray<WPara>> ();
            foreach (var row in rows) {
                var nr = new GenericArray<WPara> ();
                foreach (var c in row) nr.add (c.copy ());
                b.rows.add (nr);
            }
        }
        return b;
    }

    public int columns () {
        int n = 0;
        if (rows != null) foreach (var r in rows) n = int.max (n, r.length);
        return int.max (n, 1);
    }
}

public class WDoc : Object {
    internal Crimson.Core.WorkingFile working = new Crimson.Core.WorkingFile () { shared = true };
    public string import_loss = "";
    public GenericArray<WBlock> blocks = new GenericArray<WBlock> ();
    public bool letter = true;          // paper: US Letter, else A4
    public bool landscape;              // the paper on its side
    public bool page_numbers = true;
    public string title = "";           // the document's own title (its metadata), when it has one

    // the page as it's turned, in points, and the width between its margins of 2 cm
    public double page_width { get { return landscape ? paper_long : paper_short; } }
    public double page_height { get { return landscape ? paper_short : paper_long; } }
    public double body_width { get { return page_width - 4 * 72 / 2.54; } }
    private double paper_short { get { return letter ? 612 : 210 * 72 / 25.4; } }
    private double paper_long { get { return letter ? 792 : 297 * 72 / 25.4; } }

    /// What people call the paper, for the status line.
    public string paper_label () { return (letter ? "US Letter" : "A4") + (landscape ? ", landscape" : ""); }

    public static WDoc empty () {
        var d = new WDoc ();
        d.blocks.add (new WBlock.of (new WPara ()));
        return d;
    }

    /// Every paragraph in reading order, the cells of tables row by row.
    public GenericArray<WPara> all_paras () {
        var list = new GenericArray<WPara> ();
        foreach (var b in blocks) {
            if (b.kind == WKind.PARA && b.para != null) list.add (b.para);
            else if (b.kind == WKind.TABLE && b.rows != null) foreach (var row in b.rows) foreach (var c in row) list.add (c);
        }
        return list;
    }

    public WDoc copy () {
        var d = new WDoc ();
        // Undo restores the content, never the on-disk baseline from an earlier save.
        d.working = working;
        d.import_loss = import_loss;
        d.letter = letter; d.landscape = landscape; d.page_numbers = page_numbers; d.title = title;
        foreach (var b in blocks) d.blocks.add (b.copy ());
        return d;
    }

    /// At least one paragraph, and one after a closing table or picture, so the cursor has somewhere to be.
    public void ensure_valid () {
        if (blocks.length == 0 || blocks[blocks.length - 1].kind != WKind.PARA) blocks.add (new WBlock.of (new WPara ()));
        foreach (var b in blocks) {
            if (b.kind == WKind.PARA && b.para == null) b.para = new WPara ();
            if (b.kind == WKind.TABLE && (b.rows == null || b.rows.length == 0)) { var t = new WBlock.table (1, 1); b.rows = t.rows; }
            if (b.kind == WKind.TABLE) {
                int cols = b.columns ();
                foreach (var row in b.rows) while (row.length < cols) row.add (new WPara ());
            }
        }
    }

    public string plain_text () {
        var s = new StringBuilder ();
        foreach (var b in blocks) {
            if (b.kind == WKind.PARA) s.append (b.para.text ()).append_c ('\n');
            else if (b.kind == WKind.TABLE)
                foreach (var row in b.rows) {
                    string[] cells = {};
                    foreach (var c in row) cells += c.text ();
                    s.append (string.joinv ("\t", cells)).append_c ('\n');
                }
        }
        return s.str.chomp ();
    }

    public void counts (out int words, out int chars) {
        words = 0;
        chars = 0;
        foreach (var p in all_paras ()) {
            var t = p.text ();
            chars += t.char_count ();
            bool in_word = false;
            unichar c = 0;
            int i = 0;
            while (t.get_next_char (ref i, out c)) {
                if (c.isspace ()) in_word = false;
                else if (!in_word) { in_word = true; words++; }
            }
        }
    }

    /// The first heading, else the first line: a name for a document that has none yet.
    public string suggested_name () {
        foreach (var p in all_paras ()) {
            var t = p.text ().strip ();
            if (t == "") continue;
            if (t.char_count () > 60) t = t.substring (0, t.index_of_nth_char (60)).strip ();
            return t.replace ("/", "-");
        }
        return "Untitled";
    }
}

// ── .cbdoc: the model as JSON ──

string walign_name (WAlign a) { return a == WAlign.CENTER ? "center" : a == WAlign.RIGHT ? "right" : a == WAlign.JUSTIFY ? "justify" : "left"; }
WAlign walign_of (string? s) { return s == "center" ? WAlign.CENTER : s == "right" ? WAlign.RIGHT : s == "justify" ? WAlign.JUSTIFY : WAlign.LEFT; }

void para_json (Json.Builder b, WPara p) {
    b.begin_object ();
    if (p.style != WStyle.NORMAL) { b.set_member_name ("style"); b.add_string_value (wstyle_name (p.style)); }
    if (p.align != WAlign.LEFT) { b.set_member_name ("align"); b.add_string_value (walign_name (p.align)); }
    if (p.list != WList.NONE) { b.set_member_name ("list"); b.add_string_value (p.list == WList.BULLET ? "bullet" : "number"); }
    if (p.level != 0) { b.set_member_name ("level"); b.add_int_value (p.level); }
    if (p.spacing != 1.0) { b.set_member_name ("spacing"); b.add_double_value (p.spacing); }
    b.set_member_name ("runs");
    b.begin_array ();
    foreach (var r in p.runs) {
        b.begin_object ();
        b.set_member_name ("t"); b.add_string_value (r.text);
        if (r.bold) { b.set_member_name ("b"); b.add_boolean_value (true); }
        if (r.italic) { b.set_member_name ("i"); b.add_boolean_value (true); }
        if (r.underline) { b.set_member_name ("u"); b.add_boolean_value (true); }
        if (r.strike) { b.set_member_name ("s"); b.add_boolean_value (true); }
        if (r.sup) { b.set_member_name ("sup"); b.add_boolean_value (true); }
        if (r.sub) { b.set_member_name ("sub"); b.add_boolean_value (true); }
        if (r.font != null) { b.set_member_name ("font"); b.add_string_value (r.font); }
        if (r.size > 0) { b.set_member_name ("size"); b.add_double_value (r.size); }
        if (r.color != null) { b.set_member_name ("color"); b.add_string_value (r.color); }
        if (r.highlight != null) { b.set_member_name ("mark"); b.add_string_value (r.highlight); }
        if (r.link != null) { b.set_member_name ("link"); b.add_string_value (r.link); }
        b.end_object ();
    }
    b.end_array ();
    b.end_object ();
}

// Older documents can omit optional fields. Reject a present field of the
// wrong type before a save can silently replace the original content.
private string? cbdoc_string (Json.Object o, string key) throws Crimson.Core.DocumentError {
    var text = jtext (o, key);
    if (text == null && o.has_member (key))
        throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer text.");
    return text;
}

private bool cbdoc_flag (Json.Object o, string key, bool fallback = false) throws Crimson.Core.DocumentError {
    if (!o.has_member (key)) return fallback;
    var n = o.get_member (key);
    if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (bool))
        throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer option.");
    return n.get_boolean ();
}

private double cbdoc_number (Json.Object o, string key, double fallback = 0) throws Crimson.Core.DocumentError {
    if (!o.has_member (key)) return fallback;
    var n = o.get_member (key);
    if (n.get_node_type () != Json.NodeType.VALUE ||
        (n.get_value_type () != typeof (double) && n.get_value_type () != typeof (int64)) || !n.get_double ().is_finite ())
        throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer measurement.");
    return n.get_double ();
}

private WPara para_of_json (Json.Object o) throws Crimson.Core.DocumentError {
    var p = new WPara ();
    p.style = wstyle_of (cbdoc_string (o, "style"));
    p.align = walign_of (cbdoc_string (o, "align"));
    var l = cbdoc_string (o, "list");
    p.list = l == "bullet" ? WList.BULLET : l == "number" ? WList.NUMBER : WList.NONE;
    p.level = (int) wclamp (cbdoc_number (o, "level"), 0, 8);
    p.spacing = wclamp (cbdoc_number (o, "spacing", 1), 0.8, 3.0);
    if (o.has_member ("runs")) {
        if (o.get_member ("runs").get_node_type () != Json.NodeType.ARRAY)
            throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer paragraph.");
        foreach (var n in o.get_array_member ("runs").get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT)
                throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer text run.");
            var ro = n.get_object ();
            var r = new WRun ();
            r.text = cbdoc_string (ro, "t") ?? "";
            if (!r.text.validate ()) r.text = r.text.make_valid ();
            r.bold = cbdoc_flag (ro, "b");
            r.italic = cbdoc_flag (ro, "i");
            r.underline = cbdoc_flag (ro, "u");
            r.strike = cbdoc_flag (ro, "s");
            r.sup = cbdoc_flag (ro, "sup");
            r.sub = cbdoc_flag (ro, "sub");
            r.font = cbdoc_string (ro, "font");
            r.size = wclamp (cbdoc_number (ro, "size"), 0, 400);
            r.color = wcolor (cbdoc_string (ro, "color"));
            r.highlight = wcolor (cbdoc_string (ro, "mark"));
            r.link = cbdoc_string (ro, "link");
            p.runs.add (r);
        }
    }
    p.normalize ();
    return p;
}

/// A colour as #RRGGBB, or null when it isn't one.
public string? wcolor (string? s) {
    if (s == null) return null;
    var t = s.strip ().down ();
    if (t.has_prefix ("#") && t.length == 4) t = "#%c%c%c%c%c%c".printf (t[1], t[1], t[2], t[2], t[3], t[3]);
    if (t.has_prefix ("rgb")) {
        int a = t.index_of_char ('('), b = t.index_of_char (')');
        if (a < 0 || b < a) return null;
        var parts = t.substring (a + 1, b - a - 1).replace ("/", ",").replace (" ", ",").split (",");
        int[] v = {};
        foreach (var x in parts) if (x.strip () != "") v += clamp_int (int.parse (x.strip ()), 0, 255);
        if (v.length < 3 || (parts.length > 3 && t.contains ("rgba") && double.parse (parts[parts.length - 1]) < 0.01)) return null;
        return "#%02x%02x%02x".printf (v[0], v[1], v[2]);
    }
    switch (t) {
    case "black": return "#000000";
    case "white": return "#ffffff";
    case "red": return "#ff0000";
    case "green": return "#008000";
    case "blue": return "#0000ff";
    case "yellow": return "#ffff00";
    case "gray": case "grey": return "#808080";
    default: break;
    }
    if (!t.has_prefix ("#") || t.length != 7) return null;
    for (int i = 1; i < 7; i++) if (!t[i].isxdigit ()) return null;
    return t;
}

public string cbdoc_text (WDoc d) {
    var b = new Json.Builder ();
    b.begin_object ();
    b.set_member_name ("format"); b.add_string_value ("crimson-document");
    b.set_member_name ("version"); b.add_int_value (1);
    if (d.title != "") { b.set_member_name ("title"); b.add_string_value (d.title); }
    b.set_member_name ("paper"); b.add_string_value (d.letter ? "letter" : "a4");
    if (d.landscape) { b.set_member_name ("orientation"); b.add_string_value ("landscape"); }
    b.set_member_name ("pageNumbers"); b.add_boolean_value (d.page_numbers);
    b.set_member_name ("blocks");
    b.begin_array ();
    foreach (var bl in d.blocks) {
        switch (bl.kind) {
        case WKind.PARA:
            para_json (b, bl.para);
            break;
        case WKind.TABLE:
            b.begin_object ();
            b.set_member_name ("table");
            b.begin_array ();
            foreach (var row in bl.rows) {
                b.begin_array ();
                foreach (var c in row) para_json (b, c);
                b.end_array ();
            }
            b.end_array ();
            if (bl.header_row) { b.set_member_name ("header"); b.add_boolean_value (true); }
            b.end_object ();
            break;
        case WKind.IMAGE:
            b.begin_object ();
            b.set_member_name ("image"); b.add_string_value (bl.image != null ? Base64.encode ((uchar[]) bl.image.get_data ()) : "");
            b.set_member_name ("type"); b.add_string_value (bl.image_type);
            if (bl.img_w > 0) { b.set_member_name ("w"); b.add_double_value (bl.img_w); }
            if (bl.img_h > 0) { b.set_member_name ("h"); b.add_double_value (bl.img_h); }
            b.set_member_name ("align"); b.add_string_value (walign_name (bl.img_align));
            b.end_object ();
            break;
        case WKind.RULE:
            b.begin_object (); b.set_member_name ("rule"); b.add_boolean_value (true); b.end_object ();
            break;
        case WKind.BREAK:
            b.begin_object (); b.set_member_name ("pageBreak"); b.add_boolean_value (true); b.end_object ();
            break;
        }
    }
    b.end_array ();
    b.end_object ();
    return json_text (b.get_root (), false);
}

private Crimson.Core.RecordSchema cbdoc_schema () {
    return new Crimson.Core.RecordSchema ("crimson-document", 1, "blocks", Crimson.Core.LegacyHeader.NO_VERSION);
}

public WDoc? cbdoc_parse (string text) {
    try { return cbdoc_schema ().parse<WDoc> (text, cbdoc_decode); }
    catch (Error e) { return null; }
}

private WDoc cbdoc_decode (Json.Object o, int version, Crimson.Core.WorkingFile working) throws Error {
    var d = new WDoc ();
    d.working = working;
    d.working.shared = true;
    d.title = cbdoc_string (o, "title") ?? "";
    d.letter = cbdoc_string (o, "paper") == "letter";
    d.landscape = cbdoc_string (o, "orientation") == "landscape";
    d.page_numbers = cbdoc_flag (o, "pageNumbers", true);
    foreach (var n in o.get_array_member ("blocks").get_elements ()) {
        var bo = n.get_object ();
        if (bo.has_member ("table")) {
            if (bo.get_member ("table").get_node_type () != Json.NodeType.ARRAY)
                throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer table.");
            var bl = new WBlock ();
            bl.kind = WKind.TABLE;
            bl.rows = new GenericArray<GenericArray<WPara>> ();
            bl.header_row = cbdoc_flag (bo, "header");
            foreach (var rn in bo.get_array_member ("table").get_elements ()) {
                if (rn.get_node_type () != Json.NodeType.ARRAY)
                    throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer table row.");
                var row = new GenericArray<WPara> ();
                foreach (var cn in rn.get_array ().get_elements ()) {
                    if (cn.get_node_type () != Json.NodeType.OBJECT)
                        throw new Crimson.Core.DocumentError.INVALID_FORMAT ("Invalid Writer table cell.");
                    row.add (para_of_json (cn.get_object ()));
                }
                if (row.length > 0) bl.rows.add (row);
            }
            if (bl.rows.length > 0) d.blocks.add (bl);
        } else if (bo.has_member ("image")) {
            var bl = new WBlock ();
            bl.kind = WKind.IMAGE;
            var data = Base64.decode (cbdoc_string (bo, "image") ?? "");
            bl.image = new Bytes ((uint8[]) data);
            bl.image_type = cbdoc_string (bo, "type") ?? "image/png";
            bl.img_w = cbdoc_number (bo, "w");
            bl.img_h = cbdoc_number (bo, "h");
            bl.img_align = walign_of (cbdoc_string (bo, "align") ?? "center");
            if (data.length > 0) d.blocks.add (bl);
        } else if (bo.has_member ("rule")) {
            var bl = new WBlock (); bl.kind = WKind.RULE; d.blocks.add (bl);
        } else if (bo.has_member ("pageBreak")) {
            var bl = new WBlock (); bl.kind = WKind.BREAK; d.blocks.add (bl);
        } else d.blocks.add (new WBlock.of (para_of_json (bo)));
    }
    d.ensure_valid ();
    return d;
}

// ── plain text ──

public WDoc wdoc_from_text (string text) {
    var d = new WDoc ();
    var t = text.replace ("\r\n", "\n").replace ("\r", "\n");
    if (!t.validate ()) t = t.make_valid ();
    foreach (var line in t.split ("\n")) d.blocks.add (new WBlock.of (new WPara.of_text (line)));
    // a file that ends with a newline doesn't end with an empty paragraph
    if (d.blocks.length > 1 && t.has_suffix ("\n")) d.blocks.remove_index (d.blocks.length - 1);
    d.ensure_valid ();
    return d;
}

// ── Markdown ──

string md_escape (string s) {
    var b = new StringBuilder ();
    unichar c = 0;
    int i = 0;
    while (s.get_next_char (ref i, out c)) {
        if (c == '*' || c == '_' || c == '`' || c == '[' || c == ']' || c == '\\' || c == '~') b.append_c ('\\');
        b.append_unichar (c);
    }
    return b.str;
}

string md_inline (WPara p) {
    var b = new StringBuilder ();
    foreach (var r in p.runs) {
        var t = md_escape (r.text);
        if (r.font != null && r.font.down ().contains ("mono")) t = "`" + r.text + "`";
        if (r.strike) t = "~~" + t + "~~";
        if (r.italic && !wstyle_italic (p.style)) t = "*" + t + "*";
        if (r.bold && !wstyle_bold (p.style)) t = "**" + t + "**";
        if (r.link != null) t = "[" + t + "](" + r.link + ")";
        b.append (t);
    }
    return b.str;
}

public string wdoc_to_markdown (WDoc d) {
    var s = new StringBuilder ();
    int[] counters = new int[9];
    bool in_code = false;
    foreach (var bl in d.blocks) {
        if (bl.kind != WKind.PARA || bl.para.style != WStyle.CODE) {
            if (in_code) { s.append ("```\n\n"); in_code = false; }
        }
        switch (bl.kind) {
        case WKind.PARA:
            var p = bl.para;
            if (p.style == WStyle.CODE) {
                if (!in_code) { s.append ("```\n"); in_code = true; }
                s.append (p.text ()).append_c ('\n');
                continue;
            }
            var indent = string.nfill (p.level * 2, ' ');
            if (p.list == WList.BULLET) s.append (indent + "- " + md_inline (p) + "\n");
            else if (p.list == WList.NUMBER) {
                int lv = clamp_int (p.level, 0, 8);
                counters[lv]++;
                for (int k = lv + 1; k < 9; k++) counters[k] = 0;
                s.append ("%s%d. %s\n".printf (indent, counters[lv], md_inline (p)));
                continue;
            } else {
                if (s.len > 0 && !s.str.has_suffix ("\n\n")) s.append_c ('\n');
                switch (p.style) {
                case WStyle.H1: s.append ("# "); break;
                case WStyle.H2: s.append ("## "); break;
                case WStyle.H3: s.append ("### "); break;
                case WStyle.QUOTE: s.append ("> "); break;
                default: break;
                }
                s.append (md_inline (p)).append ("\n\n");
            }
            for (int k = 0; k < 9; k++) counters[k] = 0;
            break;
        case WKind.TABLE:
            if (!s.str.has_suffix ("\n\n") && s.len > 0) s.append_c ('\n');
            for (int r = 0; r < bl.rows.length; r++) {
                s.append ("|");
                foreach (var c in bl.rows[r]) s.append (" " + md_inline (c).replace ("|", "\\|") + " |");
                s.append_c ('\n');
                if (r == 0) { s.append ("|"); for (int k = 0; k < bl.rows[r].length; k++) s.append (" --- |"); s.append_c ('\n'); }
            }
            s.append_c ('\n');
            break;
        case WKind.RULE:
            s.append ("---\n\n");
            break;
        default:
            break;
        }
    }
    if (in_code) s.append ("```\n");
    return s.str.strip () + "\n";
}

/// **bold**, *italic*, ~~struck~~, `code` and [links](…) into runs.
public void md_add_inline (WPara p, string text) {
    var fmt = new WRun ();
    var buf = new StringBuilder ();
    int i = 0;
    WAct flush = () => { if (buf.len > 0) { var r = fmt.copy_with (buf.str); p.runs.add (r); buf.truncate (0); } };
    while (i < text.length) {
        char c = text[i];
        if (c == '\\' && i + 1 < text.length) { buf.append_c (text[i + 1]); i += 2; continue; }
        if (text.substring (i).has_prefix ("**")) { flush (); fmt.bold = !fmt.bold; i += 2; continue; }
        if (text.substring (i).has_prefix ("~~")) { flush (); fmt.strike = !fmt.strike; i += 2; continue; }
        if (c == '*' || (c == '_' && (i == 0 || !text[i - 1].isalnum ()) || (c == '_' && fmt.italic))) { flush (); fmt.italic = !fmt.italic; i++; continue; }
        if (c == '`') {
            int end = text.index_of_char ('`', i + 1);
            if (end > i) {
                flush ();
                var r = fmt.copy_with (text.substring (i + 1, end - i - 1));
                r.font = "Noto Sans Mono";
                p.runs.add (r);
                i = end + 1;
                continue;
            }
        }
        if (c == '[') {
            int close = text.index_of ("](", i);
            int end = close > 0 ? text.index_of_char (')', close) : -1;
            if (close > i && end > close) {
                flush ();
                var inner = new WPara ();
                md_add_inline (inner, text.substring (i + 1, close - i - 1));
                var url = text.substring (close + 2, end - close - 2).strip ();
                foreach (var r in inner.runs) {
                    r.bold = r.bold || fmt.bold; r.italic = r.italic || fmt.italic;
                    r.link = url;
                    p.runs.add (r);
                }
                i = end + 1;
                continue;
            }
        }
        buf.append_c (c);
        i++;
    }
    flush ();
    p.normalize ();
}

public WDoc wdoc_from_markdown (string md) {
    var d = new WDoc ();
    var lines = md.replace ("\r\n", "\n").split ("\n");
    bool code = false;
    WBlock? table = null;
    var para = new StringBuilder ();
    WStyle para_style = WStyle.NORMAL;
    WAct end_para = () => {
        if (para.len > 0) {
            var p = new WPara ();
            p.style = para_style;
            md_add_inline (p, para.str.strip ());
            d.blocks.add (new WBlock.of (p));
            para.truncate (0);
        }
        para_style = WStyle.NORMAL;
    };
    MatchInfo? m = null;
    Regex? list_re = null, num_re = null;
    try {
        list_re = new Regex ("^(\\s*)[-*+]\\s+(.*)$");
        num_re = new Regex ("^(\\s*)\\d+[.)]\\s+(.*)$");
    } catch (RegexError e) { }
    foreach (var raw in lines) {
        var line = raw.chomp ();
        if (line.strip ().has_prefix ("```")) { end_para (); code = !code; continue; }
        if (code) { d.blocks.add (new WBlock.of (new WPara.of_text (line, WStyle.CODE))); continue; }
        var st = line.strip ();
        if (st.has_prefix ("|") && st.has_suffix ("|") && st.length > 1) {
            end_para ();
            var cells = st.substring (1, st.length - 2).split ("|");
            bool sep = true;
            foreach (var c in cells) if (c.strip ().replace ("-", "").replace (":", "") != "") sep = false;
            if (sep) { if (table != null) table.header_row = true; continue; }
            if (table == null) { table = new WBlock (); table.kind = WKind.TABLE; table.rows = new GenericArray<GenericArray<WPara>> (); d.blocks.add (table); }
            var row = new GenericArray<WPara> ();
            foreach (var c in cells) { var p = new WPara (); md_add_inline (p, c.strip ()); row.add (p); }
            table.rows.add (row);
            continue;
        }
        table = null;
        if (st == "") { end_para (); continue; }
        if (st == "---" || st == "***" || st == "___") { end_para (); var r = new WBlock (); r.kind = WKind.RULE; d.blocks.add (r); continue; }
        if (st.has_prefix ("#")) {
            end_para ();
            int n = 0;
            while (n < st.length && st[n] == '#') n++;
            var p = new WPara ();
            p.style = n == 1 ? WStyle.H1 : n == 2 ? WStyle.H2 : WStyle.H3;
            md_add_inline (p, st.substring (n).strip ());
            d.blocks.add (new WBlock.of (p));
            continue;
        }
        if (list_re != null && list_re.match (line, 0, out m) && m != null) {
            end_para ();
            var p = new WPara ();
            p.list = WList.BULLET;
            p.level = clamp_int (m.fetch (1).length / 2, 0, 8);
            md_add_inline (p, m.fetch (2));
            d.blocks.add (new WBlock.of (p));
            continue;
        }
        m = null;
        if (num_re != null && num_re.match (line, 0, out m) && m != null) {
            end_para ();
            var p = new WPara ();
            p.list = WList.NUMBER;
            p.level = clamp_int (m.fetch (1).length / 2, 0, 8);
            md_add_inline (p, m.fetch (2));
            d.blocks.add (new WBlock.of (p));
            continue;
        }
        m = null;
        if (st.has_prefix (">")) {
            if (para_style != WStyle.QUOTE) end_para ();
            para_style = WStyle.QUOTE;
            para.append (st.substring (1).strip ()).append_c (' ');
            continue;
        }
        para.append (st).append_c (' ');
    }
    end_para ();
    d.ensure_valid ();
    return d;
}

// ── HTML ──

string html_runs (WPara p) {
    var b = new StringBuilder ();
    foreach (var r in p.runs) {
        var t = Markup.escape_text (r.text).replace ("\n", "<br>");
        string[] css = {};
        if (r.color != null) css += "color:" + r.color;
        if (r.highlight != null) css += "background:" + r.highlight;
        if (r.font != null) css += "font-family:'" + r.font.replace ("'", "") + "'";
        if (r.size > 0) css += "font-size:%gpt".printf (r.size);
        if (css.length > 0) t = "<span style=\"%s\">%s</span>".printf (string.joinv (";", css), t);
        if (r.sup) t = "<sup>" + t + "</sup>";
        if (r.sub) t = "<sub>" + t + "</sub>";
        if (r.strike) t = "<s>" + t + "</s>";
        if (r.underline) t = "<u>" + t + "</u>";
        if (r.italic) t = "<em>" + t + "</em>";
        if (r.bold) t = "<strong>" + t + "</strong>";
        if (r.link != null) t = "<a href=\"%s\">%s</a>".printf (Markup.escape_text (r.link), t);
        b.append (t);
    }
    return b.str;
}

public string wdoc_to_html (WDoc d, string title) {
    var s = new StringBuilder ();
    s.append ("<!doctype html>\n<html><head><meta charset=\"utf-8\"><title>%s</title>\n".printf (Markup.escape_text (title)));
    s.append ("<style>body{font-family:'Noto Serif',serif;max-width:46em;margin:2em auto;padding:0 1em;line-height:1.5}table{border-collapse:collapse}td,th{border:1px solid #999;padding:4px 8px}blockquote{color:#555}</style>\n</head><body>\n");
    var open_lists = new GenericArray<string> ();
    WAct close_lists = () => { for (int i = open_lists.length - 1; i >= 0; i--) s.append ("</%s>\n".printf (open_lists[i])); open_lists = new GenericArray<string> (); };
    foreach (var bl in d.blocks) {
        if (bl.kind != WKind.PARA || bl.para.list == WList.NONE) close_lists ();
        switch (bl.kind) {
        case WKind.PARA:
            var p = bl.para;
            string align = p.align != WAlign.LEFT ? " style=\"text-align:%s\"".printf (walign_name (p.align)) : "";
            if (p.list != WList.NONE) {
                string tag = p.list == WList.BULLET ? "ul" : "ol";
                while (open_lists.length > p.level + 1) { s.append ("</%s>\n".printf (open_lists[open_lists.length - 1])); open_lists.remove_index (open_lists.length - 1); }
                while (open_lists.length < p.level + 1) { s.append ("<%s>\n".printf (tag)); open_lists.add (tag); }
                s.append ("<li%s>%s</li>\n".printf (align, html_runs (p)));
                continue;
            }
            switch (p.style) {
            case WStyle.H1: s.append ("<h1%s>%s</h1>\n".printf (align, html_runs (p))); break;
            case WStyle.H2: s.append ("<h2%s>%s</h2>\n".printf (align, html_runs (p))); break;
            case WStyle.H3: s.append ("<h3%s>%s</h3>\n".printf (align, html_runs (p))); break;
            case WStyle.QUOTE: s.append ("<blockquote><p%s>%s</p></blockquote>\n".printf (align, html_runs (p))); break;
            case WStyle.CODE: s.append ("<pre>%s</pre>\n".printf (Markup.escape_text (p.text ()))); break;
            default: s.append ("<p%s>%s</p>\n".printf (align, p.length () == 0 ? "<br>" : html_runs (p))); break;
            }
            break;
        case WKind.TABLE:
            s.append ("<table>\n");
            for (int r = 0; r < bl.rows.length; r++) {
                s.append ("<tr>");
                var tag = r == 0 && bl.header_row ? "th" : "td";
                foreach (var c in bl.rows[r]) s.append ("<%s>%s</%s>".printf (tag, html_runs (c), tag));
                s.append ("</tr>\n");
            }
            s.append ("</table>\n");
            break;
        case WKind.IMAGE:
            if (bl.image != null) {
                var size = bl.img_w > 0 ? " width=\"%d\"".printf ((int) (bl.img_w * 96 / 72)) : "";
                s.append ("<p style=\"text-align:%s\"><img src=\"data:%s;base64,%s\"%s alt=\"\"></p>\n".printf (walign_name (bl.img_align), bl.image_type, Base64.encode ((uchar[]) bl.image.get_data ()), size));
            }
            break;
        case WKind.RULE:
            s.append ("<hr>\n");
            break;
        case WKind.BREAK:
            s.append ("<div style=\"page-break-after:always\"></div>\n");
            break;
        }
    }
    close_lists ();
    s.append ("</body></html>\n");
    return s.str;
}

/// HTML into a document: headings, paragraphs, lists, quotes, code, tables, pictures (data: or beside the file),
/// lines and the common inline formats. What it doesn't know becomes text.
public WDoc wdoc_from_html (string html, string? base_dir = null) {
    var d = new WDoc ();
    Html.Doc* doc = Html.Doc.read_memory ((char[]) html.data, html.length, "", "utf-8",
        Html.ParserOption.RECOVER | Html.ParserOption.NOERROR | Html.ParserOption.NOWARNING | Html.ParserOption.NONET);
    if (doc == null) return wdoc_from_text (html);
    Xml.Node* root = doc->get_root_element ();
    Xml.Node* body = root;
    for (Xml.Node* n = root != null ? root->children : null; n != null; n = n->next)
        if (n->type == Xml.ElementType.ELEMENT_NODE && n->name == "body") body = n;
    for (Xml.Node* n = root != null ? root->children : null; n != null; n = n->next)
        if (n->type == Xml.ElementType.ELEMENT_NODE && n->name == "head")
            for (Xml.Node* h = n->children; h != null; h = h->next) if (h->name == "title") d.title = h->get_content ().strip ();
    var w = new HtmlWalk (d, base_dir);
    if (body != null) w.blocks (body, WStyle.NORMAL, WList.NONE, -1, WAlign.LEFT);
    delete doc;
    d.ensure_valid ();
    // nothing but empty paragraphs: the HTML had no body we understood
    return d;
}

class HtmlWalk {
    private WDoc d;
    private string? base_dir;
    private WPara? cur;
    public HtmlWalk (WDoc d, string? base_dir) { this.d = d; this.base_dir = base_dir; }

    private WAlign align_of (Xml.Node* n, WAlign inherited) {
        var a = n->get_prop ("align");
        var st = n->get_prop ("style") ?? "";
        var m = css_value (st, "text-align") ?? a;
        return m != null ? walign_of (m.down ()) : inherited;
    }

    public static string? css_value (string style, string name) {
        foreach (var part in style.split (";")) {
            int c = part.index_of_char (':');
            if (c < 0) continue;
            if (part.substring (0, c).strip ().down () == name) return part.substring (c + 1).strip ();
        }
        return null;
    }

    private void end_para () { cur = null; }

    private WPara para (WStyle s, WList l, int level, WAlign a) {
        if (cur == null) {
            cur = new WPara ();
            cur.style = s; cur.list = l; cur.level = int.max (level, 0); cur.align = a;
            d.blocks.add (new WBlock.of (cur));
        }
        return cur;
    }

    public void blocks (Xml.Node* parent, WStyle s, WList l, int level, WAlign a) {
        for (Xml.Node* n = parent->children; n != null; n = n->next) {
            if (n->type == Xml.ElementType.TEXT_NODE || n->type == Xml.ElementType.CDATA_SECTION_NODE) {
                var t = collapse (n->content);
                if (t.strip () == "" && cur == null) continue;
                inline_text (para (s, l, level, a), t, new WRun ());
                continue;
            }
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            var name = n->name.down ();
            var al = align_of (n, a);
            switch (name) {
            case "script": case "style": case "head": case "noscript": case "template":
                break;
            case "h1": case "h2": case "h3": case "h4": case "h5": case "h6":
                end_para ();
                var hp = para (name == "h1" ? WStyle.H1 : name == "h2" ? WStyle.H2 : WStyle.H3, WList.NONE, 0, al);
                inlines (n, hp, new WRun ());
                end_para ();
                break;
            case "p": case "div": case "section": case "article": case "header": case "footer": case "main": case "figure": case "figcaption": case "dd": case "dt": case "nav": case "aside": case "center":
                end_para ();
                if (has_block_children (n)) blocks (n, s, l, level, name == "center" ? WAlign.CENTER : al);
                else { var p = para (s, l, level, name == "center" ? WAlign.CENTER : al); inlines (n, p, new WRun ()); }
                if (name == "div" && (n->get_prop ("style") ?? "").contains ("page-break")) { var b = new WBlock (); b.kind = WKind.BREAK; d.blocks.add (b); }
                end_para ();
                break;
            case "blockquote":
                end_para ();
                blocks (n, WStyle.QUOTE, l, level, al);
                end_para ();
                break;
            case "pre":
                end_para ();
                foreach (var line in n->get_content ().replace ("\r", "").split ("\n")) d.blocks.add (new WBlock.of (new WPara.of_text (line, WStyle.CODE)));
                if (d.blocks.length > 0 && d.blocks[d.blocks.length - 1].para != null && d.blocks[d.blocks.length - 1].para.length () == 0) d.blocks.remove_index (d.blocks.length - 1);
                break;
            case "ul": case "ol":
                end_para ();
                blocks (n, s, name == "ul" ? WList.BULLET : WList.NUMBER, level + 1, al);
                end_para ();
                break;
            case "li":
                end_para ();
                var lp = para (s, l == WList.NONE ? WList.BULLET : l, level, al);
                for (Xml.Node* c = n->children; c != null; c = c->next) {
                    if (c->type == Xml.ElementType.ELEMENT_NODE && (c->name == "ul" || c->name == "ol")) { end_para (); blocks_one (c, s, level + 1, al); }
                    else if (c->type == Xml.ElementType.ELEMENT_NODE && c->name == "p") inlines (c, para (s, l == WList.NONE ? WList.BULLET : l, level, al), new WRun ());
                    else one_inline (c, cur ?? lp, new WRun ());
                }
                end_para ();
                break;
            case "table":
                end_para ();
                table (n);
                break;
            case "hr":
                end_para ();
                var r = new WBlock (); r.kind = WKind.RULE; d.blocks.add (r);
                break;
            case "img":
                end_para ();
                image (n, al);
                break;
            case "br":
                if (cur != null) cur.insert (cur.length (), "\n", cur.format_at (cur.length ()));
                break;
            default:
                one_inline (n, para (s, l, level, a), new WRun ());
                break;
            }
        }
    }

    private void blocks_one (Xml.Node* list, WStyle s, int level, WAlign a) {
        blocks (list, s, list->name == "ul" ? WList.BULLET : WList.NUMBER, level, a);
    }

    private static bool has_block_children (Xml.Node* n) {
        for (Xml.Node* c = n->children; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            switch (c->name.down ()) {
            case "p": case "div": case "h1": case "h2": case "h3": case "h4": case "h5": case "h6": case "ul": case "ol": case "table":
            case "blockquote": case "pre": case "hr": case "section": case "article": case "figure": case "img":
                return true;
            default: break;
            }
        }
        return false;
    }

    private static string collapse (string t) {
        var b = new StringBuilder ();
        bool space = false;
        unichar c = 0;
        int i = 0;
        while (t.get_next_char (ref i, out c)) {
            if (c == ' ' || c == '\n' || c == '\t' || c == '\r') { if (!space) b.append_c (' '); space = true; }
            else { b.append_unichar (c); space = false; }
        }
        return b.str;
    }

    private void inline_text (WPara p, string t, WRun fmt) {
        var text = t;
        if (p.length () == 0) text = text.chug ();
        if (text == "") return;
        p.runs.add (fmt.copy_with (text));
        p.normalize ();
    }

    public void inlines (Xml.Node* parent, WPara p, WRun fmt) {
        for (Xml.Node* n = parent->children; n != null; n = n->next) one_inline (n, p, fmt);
        // no trailing space
        if (p.runs.length > 0) { var last = p.runs[p.runs.length - 1]; last.text = last.text.chomp (); p.normalize (); }
    }

    private void one_inline (Xml.Node* n, WPara p, WRun fmt) {
        if (n->type == Xml.ElementType.TEXT_NODE || n->type == Xml.ElementType.CDATA_SECTION_NODE) { inline_text (p, collapse (n->content), fmt); return; }
        if (n->type != Xml.ElementType.ELEMENT_NODE) return;
        var f = fmt.copy ();
        switch (n->name.down ()) {
        case "b": case "strong": f.bold = true; break;
        case "i": case "em": case "cite": f.italic = true; break;
        case "u": case "ins": f.underline = true; break;
        case "s": case "strike": case "del": f.strike = true; break;
        case "sup": f.sup = true; break;
        case "sub": f.sub = true; break;
        case "code": case "tt": case "kbd": f.font = "Noto Sans Mono"; break;
        case "a": f.link = n->get_prop ("href"); break;
        case "br": p.runs.add (f.copy_with ("\n")); p.normalize (); return;
        case "img": return;
        case "script": case "style": return;
        default: break;
        }
        var st = n->get_prop ("style");
        if (st != null) {
            var c = wcolor (css_value (st, "color"));
            if (c != null) f.color = c;
            var bg = wcolor (css_value (st, "background-color") ?? css_value (st, "background"));
            if (bg != null) f.highlight = bg;
            var fw = css_value (st, "font-weight");
            if (fw != null && (fw == "bold" || fw == "700" || fw == "800" || fw == "900")) f.bold = true;
            if ((css_value (st, "font-style") ?? "") == "italic") f.italic = true;
            var fs = css_value (st, "font-size");
            if (fs != null && fs.has_suffix ("pt")) f.size = wclamp (double.parse (fs.substring (0, fs.length - 2)), 4, 200);
            var ff = css_value (st, "font-family");
            if (ff != null) f.font = ff.split (",")[0].replace ("'", "").replace ("\"", "").strip ();
        }
        for (Xml.Node* c = n->children; c != null; c = c->next) one_inline (c, p, f);
    }

    private void table (Xml.Node* t) {
        var b = new WBlock ();
        b.kind = WKind.TABLE;
        b.rows = new GenericArray<GenericArray<WPara>> ();
        collect_rows (t, b);
        if (b.rows.length > 0) { d.blocks.add (b); d.ensure_valid (); d.blocks.remove_index (d.blocks.length - 1); }
    }

    private void collect_rows (Xml.Node* parent, WBlock b) {
        for (Xml.Node* n = parent->children; n != null; n = n->next) {
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            var name = n->name.down ();
            if (name == "thead" || name == "tbody" || name == "tfoot") { collect_rows (n, b); continue; }
            if (name != "tr") continue;
            var row = new GenericArray<WPara> ();
            for (Xml.Node* c = n->children; c != null; c = c->next) {
                if (c->type != Xml.ElementType.ELEMENT_NODE || (c->name != "td" && c->name != "th")) continue;
                if (b.rows.length == 0 && c->name == "th") b.header_row = true;
                var p = new WPara ();
                inlines (c, p, new WRun ());
                row.add (p);
            }
            if (row.length > 0) b.rows.add (row);
        }
    }

    private void image (Xml.Node* n, WAlign a) {
        var src = n->get_prop ("src");
        if (src == null) return;
        Bytes? data = null;
        string type = "image/png";
        if (src.has_prefix ("data:")) {
            int comma = src.index_of_char (',');
            if (comma > 0 && src.substring (0, comma).contains ("base64")) {
                data = new Bytes ((uint8[]) Base64.decode (src.substring (comma + 1)));
                type = src.substring (5, src.index_of_char (';') - 5);
            }
        } else if (base_dir != null && !src.contains ("://")) {
            var path = Path.build_filename (base_dir, Uri.unescape_string (src) ?? src);
            try { uint8[] raw; FileUtils.get_data (path, out raw); data = new Bytes (raw); } catch (Error e) { }
            type = src.down ().has_suffix (".jpg") || src.down ().has_suffix (".jpeg") ? "image/jpeg" : "image/png";
        }
        if (data == null) return;
        var b = new WBlock ();
        b.kind = WKind.IMAGE;
        b.image = data;
        b.image_type = type;
        b.img_align = a == WAlign.LEFT ? WAlign.CENTER : a;
        var w = n->get_prop ("width");
        if (w != null && int.parse (w) > 0) b.img_w = int.parse (w) * 72.0 / 96.0;
        d.blocks.add (b);
    }
}

// ── opening and saving, by the file's name ──

public const string[] WRITER_OPENS = { ".cbdoc", ".odt", ".docx", ".md", ".markdown", ".html", ".htm", ".txt", ".text" };

public string wfile_ext (string path) {
    var base_name = Path.get_basename (path).down ();
    int dot = base_name.last_index_of_char ('.');
    return dot >= 0 ? base_name.substring (dot) : "";
}

public bool writer_opens (string path) {
    var e = wfile_ext (path);
    foreach (var x in WRITER_OPENS) if (x == e) return true;
    return false;
}

/// Opens any file Writer reads; plain text for what it doesn't know.
public WDoc wdoc_open (string path) throws Error {
    var e = wfile_ext (path);
    if (e == ".odt") return odt_read (path);
    if (e == ".docx") return docx_read (path);
    if (e == ".cbdoc") {
        try { return cbdoc_schema ().load<WDoc> (path, cbdoc_decode); }
        catch (Crimson.Core.DocumentError.INVALID_FORMAT e) {
            throw new WriterError.UNREADABLE ("This isn't a Writer document, or it's damaged.");
        }
    }
    uint8[] raw;
    FileUtils.get_data (path, out raw);
    var text = (string) raw;
    if (raw.length > 0 && raw[raw.length - 1] != 0) {
        var s = new StringBuilder.sized (raw.length + 1);
        s.append_len ((string) raw, raw.length);
        text = s.str;
    }
    if (!text.validate ()) text = text.make_valid ();
    if (e == ".md" || e == ".markdown") return wdoc_from_markdown (text);
    if (e == ".html" || e == ".htm") return wdoc_from_html (text, Path.get_dirname (path));
    return wdoc_from_text (text);
}

/// Saves in the format the name asks for. Writes beside it first, so a failed save leaves the old file whole.
public void wdoc_save (WDoc d, string path, Crimson.Core.WorkingFile? confirmed = null) throws Error {
    var e = wfile_ext (path);
    bool copy_only = d.import_loss != "";
    if (FileUtils.test (path, FileTest.EXISTS | FileTest.IS_SYMLINK)) {
        if (copy_only) throw new IOError.EXISTS ("Choose a new name to keep the original document.");
        // Also protect an import selected again via Save As after saving a copy.
        if ((e == ".docx" || e == ".odt") && new WriterLoss ().scan (wzip_read (path), e == ".docx") != "")
            throw new IOError.EXISTS ("The existing document has content Writer cannot preserve. Choose a new name.");
    }
    if (e == ".cbdoc") {
        var text = cbdoc_text (d);
        if (confirmed != null) d.working.save_as (path, text, confirmed);
        else d.working.save (path, text);
        return;
    }
    var tmp = path + "." + Uuid.string_random () + ".saving";
    try {
        if (e == ".odt") odt_write (d, tmp);
        else if (e == ".docx") docx_write (d, tmp);
        else {
            string text;
            if (e == ".md" || e == ".markdown") text = wdoc_to_markdown (d);
            else if (e == ".html" || e == ".htm") text = wdoc_to_html (d, d.title != "" ? d.title : Path.get_basename (path));
            else if (e == ".txt" || e == ".text") text = d.plain_text () + "\n";
            else text = cbdoc_text (d);
            FileUtils.set_contents (tmp, text);
        }
        if (copy_only) {
            File.new_for_path (tmp).move (File.new_for_path (path), FileCopyFlags.NONE);
        } else if (FileUtils.rename (tmp, path) != 0) {
            throw new IOError.FAILED ("couldn't put the saved file in place");
        }
    } finally { FileUtils.remove (tmp); }
}

/// Formats that keep only words and headings: saving to them loses pictures, colours and the like.
public bool wformat_loses (string path) {
    var e = wfile_ext (path);
    return e == ".md" || e == ".markdown" || e == ".txt" || e == ".text";
}

}
