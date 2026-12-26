// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-folio-reader: Folio's half that touches PDFs, on Poppler. Folio starts it inside bubblewrap (tools.vala) with no
// network and only the document's folder. It answers questions, one JSON object a line, each with a line of JSON and then
// as many bytes as its "bytes" says. A PDF that breaks it takes nothing else down: Folio starts it again.
//
//   {"ask":"open","file":"in.pdf","password":"…"}     pages, title, outline and what the author allows
//   {"ask":"draw","page":0,"scale":1.5,"x":0,"y":0,"w":900,"h":1200,"turn":0,"hide":[3],"set":{"4":true}}
//                                                     that part of the page, ARGB32; without those annotations, with those boxes ticked
//   {"ask":"text","page":0}                           its words, and where each letter is
//   {"ask":"find","page":0,"text":"…","case":false,"whole":false}
//   {"ask":"links","page":0}    {"ask":"signatures"}

// In a namespace, and it must stay in one: a plain open () here would take the place of the C library's for Poppler too.
namespace Reader {

Poppler.Document? doc;
string file;
string? password;
/// Each page's annotations as they were at first, and which have been taken out since.
HashTable<int, Seen> seen;

class Seen : Object {
    public Poppler.Page page;
    public GenericArray<Poppler.Annot> annots = new GenericArray<Poppler.Annot> ();
    public double[] areas = {};         // four each
    public bool[] gone = {};

    public Seen (Poppler.Page p) {
        page = p;
        var m = p.get_annot_mapping ();
        foreach (unowned Poppler.AnnotMapping a in m) {
            annots.add (a.annot);
            areas += a.area.x1; areas += a.area.y1; areas += a.area.x2; areas += a.area.y2;
            gone += false;
        }
    }
}

void load () throws Error {
    seen = new HashTable<int, Seen> (direct_hash, direct_equal);
    doc = new Poppler.Document.from_gfile (File.new_for_path (file), password, null);
}

Seen page_of (int n) throws Error {
    if (doc == null || n < 0 || n >= doc.get_n_pages ()) throw new IOError.INVALID_ARGUMENT ("no such page");
    if (!seen.contains (n)) {
        var p = doc.get_page (n);
        if (p == null) throw new IOError.FAILED ("the page can't be read");
        seen[n] = new Seen (p);
    }
    return seen[n];
}

/// The page a link or a bookmark goes to (from 0, or -1), and how far down it.
int aim (Poppler.Action action, out double down) {
    down = 0;
    if (action.type != Poppler.ActionType.GOTO_DEST || action.goto_dest.dest == null) return -1;
    unowned Poppler.Dest d = action.goto_dest.dest;
    int page = d.page_num;
    double top = d.top;
    bool has = d.change_top != 0;
    if (d.type == Poppler.DestType.NAMED) {
        if (d.named_dest == null) return -1;
        var f = doc.find_dest (d.named_dest);
        if (f == null) return -1;
        page = f.page_num;
        top = f.top;
        has = f.change_top != 0;
    }
    if (page < 1 || page > doc.get_n_pages ()) return -1;
    if (has) {
        double w, h;
        var p = doc.get_page (page - 1);
        if (p != null) { p.get_size (out w, out h); down = (h - top).clamp (0, h); }
    }
    return page - 1;
}

void outline (Json.Builder b, Poppler.IndexIter? iter, int depth, ref int count) {
    b.begin_array ();
    if (iter != null) do {
        if (++count > 20000) break;
        var a = iter.get_action ();
        double down;
        int page = aim (a, out down);
        b.begin_object ();
        b.set_member_name ("title"); b.add_string_value ((a.any.title ?? "").make_valid ());
        b.set_member_name ("page"); b.add_int_value (page);
        b.set_member_name ("down"); b.add_double_value (down);
        b.set_member_name ("open"); b.add_boolean_value (iter.is_open ());
        var kids = depth < 24 ? iter.get_child () : null;
        if (kids != null) { b.set_member_name ("inside"); outline (b, kids, depth + 1, ref count); }
        b.end_object ();
    } while (iter.next ());
    b.end_array ();
}

void put (Json.Builder b, string name, string? value) {
    b.set_member_name (name);
    b.add_string_value ((value ?? "").make_valid ());
}

void open (Json.Object q, Json.Builder b) throws Error {
    file = q.get_string_member ("file");
    password = q.has_member ("password") ? q.get_string_member ("password") : null;
    load ();
    b.set_member_name ("pages");
    b.begin_array ();
    for (int i = 0; i < doc.get_n_pages (); i++) {
        var p = doc.get_page (i);
        double w = 612, h = 792;
        string label = "";
        if (p != null) { p.get_size (out w, out h); label = p.get_label () ?? ""; }
        b.begin_array ();
        b.add_double_value (w);
        b.add_double_value (h);
        b.add_string_value (label.make_valid ());
        b.end_array ();
    }
    b.end_array ();
    put (b, "title", doc.get_title ());
    put (b, "author", doc.get_author ());
    put (b, "subject", doc.get_subject ());
    put (b, "keywords", doc.get_keywords ());
    put (b, "creator", doc.get_creator ());
    put (b, "producer", doc.get_producer ());
    put (b, "version", doc.get_pdf_version_string ());
    var made = doc.get_creation_date_time ();
    put (b, "made", made == null ? "" : made.format_iso8601 ());
    var may = doc.get_permissions ();
    b.set_member_name ("print"); b.add_boolean_value ((may & Poppler.Permissions.OK_TO_PRINT) != 0);
    b.set_member_name ("copy"); b.add_boolean_value ((may & Poppler.Permissions.OK_TO_COPY) != 0);
    b.set_member_name ("change"); b.add_boolean_value ((may & Poppler.Permissions.OK_TO_MODIFY) != 0);
    b.set_member_name ("outline");
    int count = 0;
    var top = new Poppler.IndexIter (doc);
    outline (b, top, 0, ref count);
}

uint8[] draw (Json.Object q, Json.Builder b) throws Error {
    int n = (int) q.get_int_member ("page"), w = (int) q.get_int_member ("w"), h = (int) q.get_int_member ("h"), turn = (int) q.get_int_member ("turn");
    double scale = q.get_double_member ("scale");
    if (w < 1 || h < 1 || (int64) w * h > 80000000) throw new IOError.INVALID_ARGUMENT ("too large a picture");
    var s = page_of (n);
    // an annotation that's wanted again (an undo) comes back with the file
    bool[] hide = {};
    foreach (var g in s.gone) hide += false;
    if (q.has_member ("hide")) q.get_array_member ("hide").foreach_element ((a, i, e) => { int k = (int) e.get_int (); if (k >= 0 && k < hide.length) hide[k] = true; });
    for (int k = 0; k < hide.length; k++) if (s.gone[k] && !hide[k]) { load (); s = page_of (n); break; }
    for (int k = 0; k < hide.length; k++) if (hide[k] && !s.gone[k]) { s.page.remove_annot (s.annots[k]); s.gone[k] = true; }
    if (q.has_member ("set")) {
        var set = q.get_object_member ("set");
        var fields = s.page.get_form_field_mapping ();
        // the ones that are off first: setting a round button on puts its others off
        for (int round = 0; round < 2; round++) set.foreach_member ((o, name, e) => {
            int k = int.parse (name);
            if (k < 0 || k >= s.gone.length || e.get_boolean () != (round == 1)) return;
            foreach (unowned Poppler.FormFieldMapping f in fields) {
                if (f.field.get_field_type () != Poppler.FormFieldType.BUTTON || !same_place (f.area, s.areas, k * 4)) continue;
                if (f.field.button_get_state () != e.get_boolean ()) f.field.button_set_state (e.get_boolean ());
                break;
            }
        });
    }
    var picture = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
    if (picture.status () != Cairo.Status.SUCCESS) throw new IOError.NO_SPACE ("no memory for the picture");
    var cr = new Cairo.Context (picture);
    cr.set_source_rgb (1, 1, 1);
    cr.paint ();
    cr.translate (-q.get_double_member ("x"), -q.get_double_member ("y"));
    cr.scale (scale, scale);
    double pw, ph;
    s.page.get_size (out pw, out ph);
    turned (cr, turn, pw, ph);
    s.page.render (cr);
    picture.flush ();
    b.set_member_name ("stride");
    b.add_int_value (picture.get_stride ());
    unowned uint8[] data = picture.get_data ();
    data.length = picture.get_stride () * h;
    return data;
}

bool same_place (Poppler.Rectangle a, double[] b, int at) {
    return Math.fabs (a.x1 - b[at]) < 0.6 && Math.fabs (a.y1 - b[at + 1]) < 0.6 && Math.fabs (a.x2 - b[at + 2]) < 0.6 && Math.fabs (a.y2 - b[at + 3]) < 0.6;
}

void turned (Cairo.Context cr, int quarters, double w, double h) {
    switch (quarters) {
    case 1: cr.translate (h, 0); cr.rotate (Math.PI / 2); break;
    case 2: cr.translate (w, h); cr.rotate (Math.PI); break;
    case 3: cr.translate (0, w); cr.rotate (-Math.PI / 2); break;
    }
}

uint8[] text (Json.Object q, Json.Builder b) throws Error {
    var p = page_of ((int) q.get_int_member ("page")).page;
    Poppler.Rectangle[] boxes = {};
    var words = p.get_text () ?? "";
    p.get_text_layout (out boxes);
    put (b, "text", words);
    // four floats a letter
    var f = new float[boxes.length * 4];
    for (int i = 0; i < boxes.length; i++) {
        f[i * 4] = (float) boxes[i].x1; f[i * 4 + 1] = (float) boxes[i].y1;
        f[i * 4 + 2] = (float) boxes[i].x2; f[i * 4 + 3] = (float) boxes[i].y2;
    }
    var r = new uint8[f.length * sizeof (float)];
    Memory.copy (r, f, r.length);
    return r;
}

void area (Json.Builder b, Poppler.Rectangle r, double h) {
    b.begin_array ();
    b.add_double_value (double.min (r.x1, r.x2));
    b.add_double_value (h - double.max (r.y1, r.y2));
    b.add_double_value (Math.fabs (r.x2 - r.x1));
    b.add_double_value (Math.fabs (r.y2 - r.y1));
    b.end_array ();
}

void find (Json.Object q, Json.Builder b) throws Error {
    var p = page_of ((int) q.get_int_member ("page")).page;
    double w, h;
    p.get_size (out w, out h);
    var how = Poppler.FindFlags.DEFAULT;
    if (q.get_boolean_member ("case")) how |= Poppler.FindFlags.CASE_SENSITIVE;
    else how |= Poppler.FindFlags.IGNORE_DIACRITICS;
    if (q.get_boolean_member ("whole")) how |= Poppler.FindFlags.WHOLE_WORDS_ONLY;
    b.set_member_name ("found");
    b.begin_array ();
    foreach (var r in p.find_text_with_options (q.get_string_member ("text"), how)) area (b, r, h);
    b.end_array ();
}

void links (Json.Object q, Json.Builder b) throws Error {
    var p = page_of ((int) q.get_int_member ("page")).page;
    double w, h;
    p.get_size (out w, out h);
    b.set_member_name ("links");
    b.begin_array ();
    foreach (unowned Poppler.LinkMapping l in p.get_link_mapping ()) {
        double down;
        int to = aim (l.action, out down);
        string? web = l.action.type == Poppler.ActionType.URI ? l.action.uri.uri : null;
        if (to < 0 && web == null) continue;        // one that would run a program or open another file does nothing here
        b.begin_object ();
        b.set_member_name ("area"); area (b, l.area, h);
        b.set_member_name ("page"); b.add_int_value (to);
        b.set_member_name ("down"); b.add_double_value (down);
        put (b, "web", web);
        b.end_object ();
    }
    b.end_array ();
}

void signatures (Json.Builder b) throws Error {
    b.set_member_name ("signatures");
    b.begin_array ();
    for (int i = 0; i < doc.get_n_pages (); i++) {
        var p = doc.get_page (i);
        if (p == null) continue;
        foreach (unowned Poppler.FormFieldMapping f in p.get_form_field_mapping ()) {
            if (f.field.get_field_type () != Poppler.FormFieldType.SIGNATURE) continue;
            SignatureInfo? info = null;
            try { info = SignatureInfo.check (f.field, 0, null); } catch (Error e) { }
            if (info == null || info.get_signature_status () == 5) continue;       // POPPLER_SIGNATURE_NOT_FOUND: a place to sign, empty
            b.begin_object ();
            put (b, "who", info.get_signer_name ());
            b.set_member_name ("status"); b.add_int_value (info.get_signature_status ());
            unowned DateTime? t = info.get_local_signing_time ();
            put (b, "when", t == null ? "" : t.format_iso8601 ());
            b.end_object ();
        }
    }
    b.end_array ();
}

int main () {
    // a file made to use up the computer gets this far and no further
    Limits.Limit most = { 6UL << 30, 6UL << 30 };
    Limits.set (Limits.MEMORY, most);
    var input = new DataInputStream (new UnixInputStream (0, false));
    var output = new UnixOutputStream (1, false);
    while (true) {
        string? line = null;
        try { line = input.read_line (); } catch (Error e) { }
        if (line == null) return 0;
        var b = new Json.Builder ();
        uint8[] data = {};
        b.begin_object ();
        try {
            var p = new Json.Parser ();
            p.load_from_data (line, -1);
            var q = p.get_root ().get_object ();
            switch (q.get_string_member ("ask")) {
            case "open": open (q, b); break;
            case "draw": data = draw (q, b); break;
            case "text": data = text (q, b); break;
            case "find": find (q, b); break;
            case "links": links (q, b); break;
            case "signatures": signatures (b); break;
            default: throw new IOError.INVALID_ARGUMENT ("no such question");
            }
        } catch (Error e) {
            b = new Json.Builder ();
            b.begin_object ();
            data = {};
            put (b, "error", e.message);
            if (e.domain == Quark.from_string ("poppler-quark") && e.code == 1) put (b, "kind", "password");     // POPPLER_ERROR_ENCRYPTED
        }
        b.set_member_name ("bytes");
        b.add_int_value (data.length);
        b.end_object ();
        try {
            output.write_all ((Json.to_string (b.get_root (), false) + "\n").data, null);
            if (data.length > 0) output.write_all (data, null);
        } catch (Error e) { return 1; }
    }
}

}
