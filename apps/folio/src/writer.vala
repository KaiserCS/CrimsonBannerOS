// SPDX-License-Identifier: GPL-3.0-or-later
// Writes a document out as a PDF. qpdf puts the pages together, and then changes only the objects this names: the marks,
// the form's answers, the bookmarks and the details. Marks are ordinary annotations any PDF program shows, each with the
// drawing Folio shows; ours also carry how they were made, so they can be changed again later.
namespace Folio {

public class Options : Object {
    public bool flat = false;           // marks and answers become part of the pages
    public bool smaller = false;
    public bool unlock = false;         // leave off the password it has
    public string? lock_with = null;    // a new password to open it
    public int[]? only = null;          // these pages, or all
}

public class Writer : Object {
    private Tools tools;
    private Work work;
    private State state;
    private Options how;

    public Writer (Work work, Tools tools, State state, Options? how = null) {
        this.work = work;
        this.tools = tools;
        this.state = state;
        this.how = how ?? new Options ();
        if (this.how.flat) {
            // a note that can't be opened says nothing
            this.state = state.copy ();
            var m = this.state.marks;
            for (int i = m.length - 1; i >= 0; i--) if (m[i].kind == Kind.NOTE || m[i].kind == Kind.REPLY) m.remove_index (i);
        }
    }

    /// The new PDF's name in the working folder.
    public async string write () throws Error {
        var places = new GenericArray<Place> ();
        if (how.only == null) foreach (var p in state.places) places.add (p);
        else foreach (var i in how.only) places.add (state.places[i]);
        if (places.length == 0) throw new Trouble.FAILED ("there are no pages to write");
        foreach (var p in places) if (p.source.locked_why != "") throw new Trouble.FAILED ("%s can only be read: %s", p.source.name, p.source.locked_why);

        var first = work.sources[0];
        bool whole = places.length == first.count;
        for (int i = 0; whole && i < places.length; i++) whole = places[i].source == first && places[i].page == i && places[i].turn == 0;
        string[] made = {};
        try {
            string file = first.file;
            string? password = first.password;
            Objects o = first.objects;
            if (!whole || state.redacted) {
                file = tools.fresh ("pages") + ".pdf";
                made += file;
                yield gather (places, file);
                if (state.redacted) password = null;        // (made afresh, it has none until the end)
                o = new Objects (tools, file, password);
                yield o.open ();
                if (o.pages.length != places.length) throw new Trouble.FAILED ("the pages didn't come out as they should");
            }
            var update = yield changes (o, places, !whole || state.redacted);
            var changes_file = tools.fresh ("changes") + ".json";
            made += changes_file;
            FileUtils.set_contents (tools.at (changes_file), update);
            FileUtils.chmod (tools.at (changes_file), 0600);

            string[] a = { file };
            if (password != null) a += "--password=" + password;
            a += "--update-from-json=" + changes_file;
            a += "--object-streams=generate";
            if (how.flat) a += "--flatten-annotations=all";
            if (how.smaller) foreach (var x in new string[] { "--recompress-flate", "--compression-level=9", "--optimize-images", "--oi-min-width=64", "--oi-min-height=64" }) a += x;
            if (how.lock_with != null) foreach (var x in new string[] { "--encrypt", how.lock_with, how.lock_with, "256", "--" }) a += x;
            else if (how.unlock) a += "--decrypt";
            else if (state.redacted && first.password != null) foreach (var x in new string[] { "--encrypt", first.password, first.password, "256", "--" }) a += x;
            var done = tools.fresh ("done") + ".pdf";
            a += done;
            yield tools.qpdf (a);
            FileUtils.chmod (tools.at (done), 0600);
            return done;
        } finally {
            foreach (var f in made) FileUtils.unlink (tools.at (f));
        }
    }

    /// The pages in their order, turned, in a file of their own. The document's own file leads, so what isn't on a page
    /// (attachments, named places) stays; after a redaction nothing leads, so nothing of the kind does.
    private async void gather (GenericArray<Place> places, string to) throws Error {
        var first = work.sources[0];
        string[] a = {};
        if (state.redacted) a += "--empty";
        else {
            a += first.file;
            if (first.password != null) a += "--password=" + first.password;
        }
        a += "--pages";
        for (int i = 0; i < places.length; ) {
            var s = places[i].source;
            var range = new StringBuilder ();
            for (; i < places.length && places[i].source == s; i++) range.append ("%s%d".printf (range.len > 0 ? "," : "", places[i].page + 1));
            a += s.file;
            if (s.password != null) a += "--password=" + s.password;
            a += range.str;
        }
        a += "--";
        for (int t = 1; t < 4; t++) {
            var range = new StringBuilder ();
            for (int i = 0; i < places.length; i++) if (places[i].turn == t) range.append ("%s%d".printf (range.len > 0 ? "," : "", i + 1));
            if (range.len > 0) a += "--rotate=+%d:%s".printf (t * 90, range.str);
        }
        a += to;
        yield tools.qpdf (a);
    }

    // ── what changes ──

    private Objects o;
    private Json.Object changed;
    private int next;

    /// A new object's reference.
    private string put (Json.Object value) {
        var r = "%d 0 R".printf (next++);
        set_value (r, value);
        return r;
    }

    private void set_value (string r, Json.Object value) {
        var v = new Json.Object ();
        v.set_object_member ("value", value);
        changed.set_object_member ("obj:" + r, v);
    }

    /// The object as it is by now, to be changed.
    private Json.Object edit (string r) {
        var k = "obj:" + r;
        if (!changed.has_member (k)) {
            var d = o.object (r);
            var c = new Json.Object ();
            if (d != null) d.foreach_member ((x, name, n) => c.set_member (name, n.copy ()));
            set_value (r, c);
        }
        return changed.get_object_member (k).get_object_member ("value");
    }

    private static Json.Array list (double[] n) {
        var a = new Json.Array ();
        foreach (var x in n) a.add_double_element (Math.round (x * 1000) / 1000);
        return a;
    }

    private static Json.Array colour (string c) {
        double r, g, b;
        Drawing.rgb (c, out r, out g, out b);
        return list ({ r, g, b });
    }

    private static string text (string s) { return "u:" + s.replace ("\n", "\r"); }

    /// Now, or then, as a PDF writes it.
    public static string date (string iso) {
        var d = iso == "" ? null : new DateTime.from_iso8601 (iso, new TimeZone.utc ());
        return "u:" + (d ?? new DateTime.now_utc ()).to_utc ().format ("D:%Y%m%d%H%M%SZ");
    }

    private async string changes (Objects objects, GenericArray<Place> places, bool gathered) throws Error {
        o = objects;
        changed = new Json.Object ();
        next = o.highest + 1;
        yield o.need_pages (o.pages);

        // which pages have anything new on them, and the annotations and fields there
        string[] want = {};
        var busy = new bool[places.length];
        for (int i = 0; i < places.length; i++) {
            var p = places[i];
            busy[i] = state.hidden (p).length > 0;
            foreach (var m in state.marks_on (p.id)) if (m.touched) busy[i] = true;
            foreach (var f in p.source.fields_on (p.page)) if (state.answers.contains (f.key)) busy[i] = true;
            if (!busy[i]) continue;
            var a = o.array (o.key (o.object (o.pages[i]), "/Annots"));
            if (a != null) a.foreach_element ((x, k, n) => { var r = Objects.ref_of (n); if (r != null) want += r; });
        }
        yield o.need (want);
        string[] up = want;
        for (int depth = 0; depth < 12 && up.length > 0; depth++) {
            string[] more = {};
            foreach (var r in up) {
                var d = o.object (r);
                if (d == null || (depth == 0 && o.text (d, "/Subtype") != "Widget")) continue;
                var x = d.has_member ("/Parent") ? Objects.ref_of (d.get_member ("/Parent")) : null;
                if (x != null) more += x;
            }
            yield o.need (more);
            up = more;
        }

        var looks = new Looks (tools);
        for (int i = 0; i < places.length; i++) if (busy[i]) page (places[i], o.pages[i], looks);
        var drawn = yield looks.finish (next);
        drawn.foreach_member ((x, name, n) => { changed.set_member (name, n); next++; });

        // the document's own parts
        var root = Objects.ref_of (o.trailer.get_member ("/Root"));
        yield o.need ({ root });
        var r = o.object (root);
        if (r != null && r.has_member ("/AcroForm") && state.answers.length > 0) {
            // a form that has its answers twice would go on showing the old ones
            yield o.need ({ Objects.ref_of (r.get_member ("/AcroForm")) ?? "" });
            var form = o.dict (r.get_member ("/AcroForm"));
            if (form != null && form.has_member ("/XFA")) {
                var at = Objects.ref_of (r.get_member ("/AcroForm"));
                if (at != null) edit (at).remove_member ("/XFA"); else edit (root).get_object_member ("/AcroForm").remove_member ("/XFA");
            }
        }
        if (state.bookmarks_changed || (state.redacted && state.bookmarks.length > 0)) bookmarks (edit (root), places);
        if (state.about_changed) yield about (root);
        if (gathered) yield leave_nothing (root);
        return o.update (changed);
    }

    private void page (Place p, string self, Looks looks) {
        // the page in the new file may be turned beyond its own
        var now = o.frame (self);
        double[] b = { now.x0, now.y0, now.x1, now.y1 };
        var frame = new Frame (b, ((now.turn - p.turn) % 4 + 4) % 4);

        var annots = new Json.Array ();
        string[] refs = {};
        var there = o.array (o.key (o.object (self), "/Annots"));
        var gone = new GenericSet<int> (direct_hash, direct_equal);
        foreach (var k in state.hidden (p)) gone.add (k);
        // names for the marks that stay as they are, for what answers them
        var by_id = new HashTable<string, string> (str_hash, str_equal);
        var marks = state.marks_on (p.id);
        foreach (var m in marks) if (!m.touched && there != null && m.origin < there.get_length ()) { var r = Objects.ref_of (there.get_element (m.origin)); if (r != null) by_id[m.id] = r; }
        if (there != null) for (uint k = 0; k < there.get_length (); k++) {
            var n = there.get_element (k);
            var d = o.dict (n);
            if (gone.contains ((int) k)) { refs += Objects.ref_of (n) ?? ""; continue; }
            // the pop-up of a note that went goes with it
            if (d != null && o.text (d, "/Subtype") == "Popup" && d.has_member ("/Parent")) {
                var of = Objects.ref_of (d.get_member ("/Parent"));
                bool with_it = false;
                foreach (int g in state.hidden (p)) if (g < there.get_length () && of != null && Objects.ref_of (there.get_element (g)) == of) with_it = true;
                if (with_it) continue;
            }
            annots.add_element (n.copy ());
        }

        foreach (var f in p.source.fields_on (p.page)) {
            if (!state.answers.contains (f.key)) continue;
            foreach (var w in f.widgets) if (w.page == p.page && there != null && w.origin < there.get_length ()) {
                var r = Objects.ref_of (there.get_element (w.origin));
                if (r != null) answer (f, w, r, state.answers[f.key], frame, looks);
            }
        }

        foreach (var m in marks) if (m.touched && m.kind != Kind.REDACT) by_id[m.id] = "%d 0 R".printf (next++);
        foreach (var m in marks) {
            if (!m.touched || m.kind == Kind.REDACT) continue;
            var d = annotation (m, frame, looks);
            d.set_string_member ("/P", self);
            if (m.reply_to != "" && by_id.contains (m.reply_to)) { d.set_string_member ("/IRT", by_id[m.reply_to]); d.set_string_member ("/RT", "/R"); }
            set_value (by_id[m.id], d);
            annots.add_string_element (by_id[m.id]);
        }
        edit (self).set_array_member ("/Annots", annots);
    }

    private Json.Object annotation (Mark m, Frame frame, Looks looks) {
        var d = new Json.Object ();
        d.set_string_member ("/Type", "/Annot");
        var box = m.kind == Kind.NOTE || m.kind == Kind.REPLY ? m.box : m.extent;
        d.set_array_member ("/Rect", list (frame.rect_to_file (box)));
        d.set_string_member ("/NM", "u:" + m.id);
        d.set_string_member ("/M", date (m.when));
        if (m.who != "") d.set_string_member ("/T", "u:" + m.who);
        d.set_int_member ("/F", m.kind == Kind.REPLY ? 30 : m.kind == Kind.NOTE ? 28 : 4);
        d.set_array_member ("/C", colour (m.colour));
        if (m.opacity < 1) d.set_double_member ("/CA", m.opacity);
        if (m.text != "") d.set_string_member ("/Contents", text (m.text));
        var line = new Json.Object ();
        line.set_double_member ("/W", m.width);
        var lead = m.runs.length > 0 ? m.runs[0].p : new double[0];
        switch (m.kind) {
        case Kind.HIGHLIGHT: case Kind.UNDERLINE: case Kind.STRIKE:
            d.set_string_member ("/Subtype", m.kind == Kind.HIGHLIGHT ? "/Highlight" : m.kind == Kind.UNDERLINE ? "/Underline" : "/StrikeOut");
            double[] q = {};
            foreach (var r in m.runs) for (int i = 0; i + 3 < r.p.length; i += 4) {
                double l = r.p[i], t = r.p[i + 1], e = l + r.p[i + 2], f = t + r.p[i + 3];
                double[] corners = { l, t, e, t, l, f, e, f };
                for (int k = 0; k < 8; k += 2) { double x, y; frame.to_file (corners[k], corners[k + 1], out x, out y); q += x; q += y; }
            }
            d.set_array_member ("/QuadPoints", list (q));
            break;
        case Kind.NOTE: case Kind.REPLY:
            d.set_string_member ("/Subtype", "/Text");
            d.set_string_member ("/Name", "/Comment");
            break;
        case Kind.TEXT:
            d.set_string_member ("/Subtype", "/FreeText");
            double r1, g1, b1;
            Drawing.rgb (m.colour, out r1, out g1, out b1);
            char[] n1 = new char[32], n2 = new char[32], n3 = new char[32], n4 = new char[32];
            d.set_string_member ("/DA", "u:%s %s %s rg /Helv %s Tf".printf (r1.format (n1, "%.3f"), g1.format (n2, "%.3f"), b1.format (n3, "%.3f"), m.size.format (n4, "%.2f")));
            if (m.fill != "") d.set_array_member ("/C", colour (m.fill)); else d.remove_member ("/C");
            d.set_object_member ("/BS", line);
            break;
        case Kind.PEN:
            d.set_string_member ("/Subtype", "/Ink");
            var strokes = new Json.Array ();
            foreach (var r in m.runs) strokes.add_array_element (list (in_file (frame, r.p)));
            d.set_array_member ("/InkList", strokes);
            d.set_object_member ("/BS", line);
            break;
        case Kind.LINE: case Kind.ARROW:
            d.set_string_member ("/Subtype", "/Line");
            d.set_array_member ("/L", list (in_file (frame, lead)));
            var ends = new Json.Array ();
            ends.add_string_element ("/None");
            ends.add_string_element (m.kind == Kind.ARROW ? "/OpenArrow" : "/None");
            d.set_array_member ("/LE", ends);
            d.set_object_member ("/BS", line);
            break;
        case Kind.BOX: case Kind.OVAL:
            d.set_string_member ("/Subtype", m.kind == Kind.BOX ? "/Square" : "/Circle");
            if (m.fill != "") d.set_array_member ("/IC", colour (m.fill));
            d.set_object_member ("/BS", line);
            break;
        default:
            d.set_string_member ("/Subtype", "/Stamp");
            d.set_string_member ("/Name", "/" + m.kind.to_name ());
            d.set_string_member ("/Subj", "u:" + m.kind.words ());
            break;
        }
        // a picture too large to carry twice can't be changed again, only deleted
        if (m.kind != Kind.REPLY && !m.still && (m.picture == null || m.picture.get_size () < 300000)) d.set_string_member ("/CrimsonFolio", "u:" + m.to_text ());
        if (m.kind != Kind.REPLY) {
            var at = "%d 0 R".printf (next++);
            looks.add (at, box, frame.turn, (cr) => Drawing.draw (cr, m));
            var ap = new Json.Object ();
            ap.set_string_member ("/N", at);
            d.set_object_member ("/AP", ap);
        }
        return d;
    }

    private static double[] in_file (Frame f, double[] p) {
        double[] r = {};
        for (int i = 0; i + 1 < p.length; i += 2) { double x, y; f.to_file (p[i], p[i + 1], out x, out y); r += x; r += y; }
        return r;
    }

    private void answer (Field f, Widget w, string self, string value, Frame frame, Looks looks) {
        // the nearest thing with a name holds the answer
        var at = self;
        for (int i = 0; i < 12; i++) {
            var d = o.object (at);
            if (d == null || d.has_member ("/T") || !d.has_member ("/Parent")) break;
            at = Objects.ref_of (d.get_member ("/Parent")) ?? at;
        }
        var field = edit (at);
        var widget = edit (self);
        if (f.kind == FieldKind.CHECK || f.kind == FieldKind.RADIO) {
            field.set_string_member ("/V", value == "" ? "/Off" : "/" + value);
            widget.set_string_member ("/AS", value != "" && value == w.on ? "/" + w.on : "/Off");
            return;
        }
        field.set_string_member ("/V", text (value));
        if (field.has_member ("/RV")) field.remove_member ("/RV");
        if (field.has_member ("/I")) field.remove_member ("/I");
        var ap = new Json.Object ();
        var drawing = "%d 0 R".printf (next++);
        looks.add (drawing, w.box, frame.turn, (cr) => Drawing.answer (cr, f, w, value));
        ap.set_string_member ("/N", drawing);
        widget.set_object_member ("/AP", ap);
    }

    private void bookmarks (Json.Object root, GenericArray<Place> places) {
        if (state.bookmarks.length == 0) { if (root.has_member ("/Outlines")) root.remove_member ("/Outlines"); return; }
        var top = new Json.Object ();
        var r = put (top);
        top.set_string_member ("/Type", "/Outlines");
        shelf (state.bookmarks, r, top, places);
        root.set_string_member ("/Outlines", r);
    }

    private void shelf (GenericArray<Bookmark> list_of, string above, Json.Object parent, GenericArray<Place> places) {
        string? before = null;
        Json.Object? last = null;
        for (int i = 0; i < list_of.length; i++) {
            var b = list_of[i];
            var d = new Json.Object ();
            var r = put (d);
            d.set_string_member ("/Title", "u:" + b.title);
            d.set_string_member ("/Parent", above);
            for (int k = 0; k < places.length; k++) if (places[k].id == b.on) {
                var p = places[k];
                var now = o.frame (o.pages[k]);
                double[] box = { now.x0, now.y0, now.x1, now.y1 };
                double x, y;
                new Frame (box, ((now.turn - p.turn) % 4 + 4) % 4).to_file (0, b.down, out x, out y);
                var dest = new Json.Array ();
                dest.add_string_element (o.pages[k]);
                dest.add_string_element ("/XYZ");
                dest.add_null_element ();
                dest.add_double_element (Math.round (y));
                dest.add_null_element ();
                d.set_array_member ("/Dest", dest);
                break;
            }
            if (before != null) { d.set_string_member ("/Prev", before); last.set_string_member ("/Next", r); }
            else parent.set_string_member ("/First", r);
            before = r;
            last = d;
            if (b.inside.length > 0) shelf (b.inside, r, d, places);
        }
        parent.set_string_member ("/Last", before);
        parent.set_int_member ("/Count", list_of.length);
    }

    private async void about (string root) throws Error {
        var at = o.trailer.has_member ("/Info") ? Objects.ref_of (o.trailer.get_member ("/Info")) : null;
        if (at != null) yield o.need ({ at });
        Json.Object d;
        if (at != null) d = edit (at);
        else {
            d = new Json.Object ();
            var r = put (d);
            var t = new Json.Object ();
            o.trailer.foreach_member ((x, name, n) => t.set_member (name, n.copy ()));
            t.set_string_member ("/Info", r);
            var v = new Json.Object ();
            v.set_object_member ("value", t);
            changed.set_object_member ("trailer", v);
        }
        string[] names = { "/Title", "/Author", "/Subject", "/Keywords" }, values = { state.title, state.author, state.subject, state.keywords };
        for (int i = 0; i < 4; i++) if (values[i] != "") d.set_string_member (names[i], "u:" + values[i]); else if (d.has_member (names[i])) d.remove_member (names[i]);
        d.set_string_member ("/ModDate", date (""));
        // the same details a second time, as they were
        var r2 = o.object (root);
        if (r2 != null && r2.has_member ("/Metadata")) edit (root).remove_member ("/Metadata");
    }

    /// A page that was left out must not stay in the file because a link or a bookmark still points at it.
    private async void leave_nothing (string root) throws Error {
        yield o.everything (false);
        var kept = new GenericSet<string> (str_hash, str_equal);
        foreach (var p in o.pages) kept.add (p);
        foreach (var r in o.names ()) {
            if (r == "trailer" || kept.contains (r)) continue;
            var d = o.object (r);
            if (d == null || o.text (d, "/Type") != "Page" || d.has_member ("/Kids")) continue;
            var v = new Json.Object ();
            v.set_null_member ("value");
            changed.set_object_member ("obj:" + r, v);
        }
    }
}

/// The drawings of marks and answers, made by Cairo as pages of one small PDF, so any script's letters come with their
/// font, and then taken apart into the pieces ("form XObjects") annotations are drawn with.
public class Looks : Object {
    public delegate void Drawer (Cairo.Context cr);
    private class Look { public Drawer draw; public Rect box; public int turn; public string at; }

    private Tools tools;
    private GenericArray<Look> all = new GenericArray<Look> ();

    public Looks (Tools tools) { this.tools = tools; }

    /// <draw> draws in the page's points. The drawing will be object <at>.
    public void add (string at, Rect box, int turn, owned Drawer draw) {
        var l = new Look ();
        l.at = at;
        l.box = box;
        l.turn = turn;
        l.draw = (owned) draw;
        all.add (l);
    }

    /// Every object the drawings need, as qpdf's update takes them; those that aren't a drawing itself are numbered from <next>.
    public async Json.Object finish (int next) throws Error {
        var made = new Json.Object ();
        if (all.length == 0) return made;
        var file = tools.fresh ("looks") + ".pdf";
        var s = new Cairo.PdfSurface (tools.at (file), 10, 10);
        var cr = new Cairo.Context (s);
        foreach (var l in all) {
            s.set_size (double.max (1, l.box.w), double.max (1, l.box.h));
            cr.save ();
            cr.translate (-l.box.x, -l.box.y);
            l.draw (cr);
            cr.restore ();
            cr.show_page ();
        }
        s.finish ();
        if (s.status () != Cairo.Status.SUCCESS) throw new Trouble.FAILED ("the marks couldn't be drawn: %s", s.status ().to_string ());
        try {
            var o = new Objects (tools, file, null);
            yield o.open ();
            yield o.everything (true);
            var names = new HashTable<string, string> (str_hash, str_equal);
            var wanted = new GenericArray<string> ();
            for (int i = 0; i < all.length; i++) {
                var l = all[i];
                var page = o.object (o.pages[i]);
                var content = Objects.ref_of (page.get_member ("/Contents"));
                if (content == null || !o.streams.contains (content)) throw new Trouble.FAILED ("the marks couldn't be drawn");
                var d = new Json.Object ();
                o.object (content).foreach_member ((x, name, n) => { if (name != "/Length") d.set_member (name, n.copy ()); });
                d.set_string_member ("/Type", "/XObject");
                d.set_string_member ("/Subtype", "/Form");
                d.set_array_member ("/BBox", numbers ({ 0, 0, double.max (1, l.box.w), double.max (1, l.box.h) }));
                d.set_array_member ("/Matrix", numbers (Frame.upright (l.turn)));
                var res = o.key (page, "/Resources");
                if (res != null) d.set_member ("/Resources", renamed (res, names, wanted, ref next));
                made.set_object_member ("obj:" + l.at, stream (d, o.streams[content]));
            }
            // and what those name, and what that does
            for (int i = 0; i < wanted.length; i++) {
                var node = o.follow (new Json.Node.alloc ().init_string (wanted[i]));
                var v = node == null ? new Json.Node (Json.NodeType.NULL) : renamed (node, names, wanted, ref next);
                Json.Object value;
                if (o.streams.contains (wanted[i])) { if (v.get_object ().has_member ("/Length")) v.get_object ().remove_member ("/Length"); value = stream (v.get_object (), o.streams[wanted[i]]); }
                else { value = new Json.Object (); value.set_member ("value", v); }
                made.set_object_member ("obj:" + names[wanted[i]], value);
            }
        } finally { FileUtils.unlink (tools.at (file)); }
        return made;
    }

    private static Json.Array numbers (double[] n) {
        var a = new Json.Array ();
        foreach (var x in n) a.add_double_element (Math.round (x * 1000) / 1000);
        return a;
    }

    private static Json.Object stream (Json.Object dict, Json.Node data) {
        var s = new Json.Object ();
        s.set_object_member ("dict", dict);
        s.set_member ("data", data.copy ());
        var v = new Json.Object ();
        v.set_object_member ("stream", s);
        return v;
    }

    /// A copy whose references are the new file's; one met for the first time is numbered and added to <wanted>.
    private static Json.Node renamed (Json.Node n, HashTable<string, string> names, GenericArray<string> wanted, ref int next) {
        var r = Objects.ref_of (n);
        if (r != null) {
            if (!names.contains (r)) { names[r] = "%d 0 R".printf (next++); wanted.add (r); }
            var s = new Json.Node (Json.NodeType.VALUE);
            s.set_string (names[r]);
            return s;
        }
        if (n.get_node_type () == Json.NodeType.OBJECT) {
            var o = new Json.Object ();
            foreach (var name in n.get_object ().get_members ()) o.set_member (name, renamed (n.get_object ().get_member (name), names, wanted, ref next));
            var c = new Json.Node (Json.NodeType.OBJECT);
            c.set_object (o);
            return c;
        }
        if (n.get_node_type () == Json.NodeType.ARRAY) {
            var a = new Json.Array ();
            for (uint i = 0; i < n.get_array ().get_length (); i++) a.add_element (renamed (n.get_array ().get_element (i), names, wanted, ref next));
            var c = new Json.Node (Json.NodeType.ARRAY);
            c.set_array (a);
            return c;
        }
        return n.copy ();
    }
}

}
