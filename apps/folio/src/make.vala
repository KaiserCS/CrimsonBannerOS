// SPDX-License-Identifier: GPL-3.0-or-later
// New PDFs Folio makes itself: a blank page, a picture on a page, a page redacted, and the example.
namespace Folio.Make {

private Cairo.PdfSurface surface (string path, double w, double h) {
    var s = new Cairo.PdfSurface (path, w, h);
    s.set_metadata (Cairo.PdfMetadata.CREATOR, "Folio");
    return s;
}

private void done (Cairo.PdfSurface s) throws Error {
    s.finish ();
    if (s.status () != Cairo.Status.SUCCESS) throw new Trouble.FAILED ("the page couldn't be made: %s", s.status ().to_string ());
}

public async Source blank (Tools tools, double w, double h) throws Error {
    var name = tools.fresh ("blank") + ".pdf";
    var s = surface (tools.at (name), w, h);
    new Cairo.Context (s).show_page ();
    done (s);
    var r = new Source (tools, name, "Blank page");
    yield r.open (null);
    return r;
}

/// Pictures, each on a page of its own size (at 150 dots an inch, no larger than A4's long side and no smaller than 3 inches).
public async Source pictures (Tools tools, File[] files) throws Error {
    var name = tools.fresh ("picture") + ".pdf";
    var s = surface (tools.at (name), 595, 842);
    var cr = new Cairo.Context (s);
    foreach (var f in files) {
        uint8[] data;
        yield f.load_contents_async (null, out data, null);
        Gdk.Pixbuf p;
        try {
            p = yield new Gdk.Pixbuf.from_stream_async (new MemoryInputStream.from_data (data), null);
        } catch (Error e) { throw new Trouble.BROKEN ("%s isn't a picture that can be read", f.get_basename ()); }
        var turned = p.apply_embedded_orientation ();
        bool as_is = p.get_option ("orientation") == null || p.get_option ("orientation") == "1";
        double w = turned.width * 72.0 / 150, h = turned.height * 72.0 / 150;
        double most = 842 / double.max (w, h), least = 216 / double.max (w, h);
        double k = most < 1 ? most : least > 1 ? least : 1;
        w *= k;
        h *= k;
        s.set_size (w, h);
        var i = image (turned);
        // a photo goes in as the file it is
        if (as_is && data.length > 3 && data[0] == 0xFF && data[1] == 0xD8) attach (i, data);
        put (cr, i, w, h);
        cr.show_page ();
    }
    done (s);
    var r = new Source (tools, name, files.length == 1 ? files[0].get_basename () : "Pictures");
    yield r.open (null);
    return r;
}

private void attach (Cairo.ImageSurface i, uint8[] jpeg) {
    var keep = Memory.dup (jpeg, jpeg.length);
    Attach.mime (i, "image/jpeg", keep, jpeg.length, GLib.free, keep);
}

private void put (Cairo.Context cr, Cairo.ImageSurface i, double w, double h) {
    cr.save ();
    cr.scale (w / i.get_width (), h / i.get_height ());
    cr.set_source_surface (i, 0, 0);
    cr.paint ();
    cr.restore ();
}

public Cairo.ImageSurface image (Gdk.Pixbuf p) {
    int w = p.width, h = p.height, n = p.n_channels;
    var s = new Cairo.ImageSurface (p.has_alpha ? Cairo.Format.ARGB32 : Cairo.Format.RGB24, w, h);
    s.flush ();
    uint8* from = p.pixels, to = s.get_data ();
    for (int y = 0; y < h; y++) {
        uint8* a = from + (size_t) y * p.rowstride;
        uint32* b = (uint32*) (to + (size_t) y * s.get_stride ());
        for (int x = 0; x < w; x++, a += n) {
            uint32 o = n == 4 ? a[3] : 255;
            b[x] = o << 24 | (a[0] * o + 127) / 255 << 16 | (a[1] * o + 127) / 255 << 8 | (a[2] * o + 127) / 255;
        }
    }
    s.mark_dirty ();
    return s;
}

/// The ink in a picture of something written on paper, the paper made clear and the edges cut off. Null when there's none.
public Cairo.ImageSurface? without_paper (Cairo.ImageSurface from) {
    int w = from.get_width (), h = from.get_height (), l = w, t = h, r = -1, b = -1;
    var s = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
    var cr = new Cairo.Context (s);
    cr.set_source_rgb (1, 1, 1);
    cr.paint ();
    cr.set_source_surface (from, 0, 0);
    cr.paint ();
    s.flush ();
    uint32* a = (uint32*) s.get_data ();
    int row = s.get_stride () / 4;
    // the paper is most of the picture, so its lightness is what the lighter half has
    var many = new int[256];
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) many[light (a[y * row + x])]++;
    int paper = 255;
    for (int seen = 0; paper > 0 && seen + many[paper] < w * h / 2; paper--) seen += many[paper];
    int clear = paper * 82 / 100, solid = paper * 45 / 100;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        uint32 c = a[y * row + x];
        int k = light (c), o = k >= clear ? 0 : k <= solid ? 255 : 255 * (clear - k) / int.max (1, clear - solid);
        a[y * row + x] = (uint32) o << 24 | (c >> 16 & 255) * o / 255 << 16 | (c >> 8 & 255) * o / 255 << 8 | (c & 255) * o / 255;
        if (o > 60) { l = int.min (l, x); r = int.max (r, x); t = int.min (t, y); b = int.max (b, y); }
    }
    s.mark_dirty ();
    if (r - l < 4 || b - t < 2) return null;
    var cut = new Cairo.ImageSurface (Cairo.Format.ARGB32, r - l + 5, b - t + 5);
    var c2 = new Cairo.Context (cut);
    c2.set_source_surface (s, 2 - l, 2 - t);
    c2.paint ();
    return cut;
}

private int light (uint32 c) { return (int) (((c >> 16 & 255) * 3 + (c >> 8 & 255) * 6 + (c & 255)) / 10); }

private Gdk.Pixbuf pixbuf (Cairo.ImageSurface s) {
    int w = s.get_width (), h = s.get_height ();
    var p = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, w, h);
    uint8* from = s.get_data (), to = p.pixels;
    for (int y = 0; y < h; y++) {
        uint32* a = (uint32*) (from + (size_t) y * s.get_stride ());
        uint8* b = to + (size_t) y * p.rowstride;
        for (int x = 0; x < w; x++, b += 3) { b[0] = (uint8) (a[x] >> 16); b[1] = (uint8) (a[x] >> 8); b[2] = (uint8) a[x]; }
    }
    return p;
}

/// A page with all that's on it, as a PNG.
public async void picture_of (State state, Place place, double dots, string to) throws Error {
    double k = double.min (dots / 72, 14000 / double.max (place.w, place.h));
    var look = new Look (state, place);
    var i = yield place.source.picture (place.page, k, 0, 0, int.max (1, (int) Math.ceil (place.w * k)), int.max (1, (int) Math.ceil (place.h * k)), place.turn, look.hide, look.ticks);
    var cr = new Cairo.Context (i);
    cr.scale (k, k);
    turn_to (cr, place);
    look.draw (cr);
    var s = i.write_to_png (to);
    if (s != Cairo.Status.SUCCESS) throw new Trouble.FAILED ("the picture couldn't be written: %s", s.to_string ());
}

/// The page once more as a picture, with what's to be redacted painted black: nothing under the black is in the new file.
/// Marks and answers on the page are part of the picture.
public async Source redacted (Tools tools, State state, Place place) throws Error {
    const double DOTS = 200;
    double w = place.file_w, h = place.file_h, k = double.min (DOTS / 72, 7000 / double.max (w, h));
    int pw = (int) Math.ceil (w * k), ph = (int) Math.ceil (h * k);
    var look = new Look (state, place);
    var i = yield place.source.picture (place.page, k, 0, 0, pw, ph, 0, look.hide, look.ticks);
    var cr = new Cairo.Context (i);
    cr.scale (k, k);
    look.draw (cr, true);
    cr.set_operator (Cairo.Operator.SOURCE);
    cr.set_source_rgb (0, 0, 0);
    cr.set_antialias (Cairo.Antialias.NONE);
    foreach (var m in state.marks_on (place.id)) if (m.kind == Kind.REDACT)
        foreach (var r in m.runs) for (int n = 0; n + 3 < r.p.length; n += 4) { cr.rectangle (r.p[n], r.p[n + 1], r.p[n + 2], r.p[n + 3]); cr.fill (); }
    // a page of words is smaller, and sharper, as it is; a scan or a photo as a JPEG
    var flat = new Cairo.ImageSurface (Cairo.Format.RGB24, pw, ph);
    var c2 = new Cairo.Context (flat);
    c2.set_source_surface (i, 0, 0);
    c2.paint ();
    flat.flush ();
    if (Drawing.to_png (flat).get_size () > 1500000) {
        var p = pixbuf (flat);
        uint8[] jpeg;
        p.save_to_buffer (out jpeg, "jpeg", "quality", "88");
        attach (flat, jpeg);
    }
    var name = tools.fresh ("redacted") + ".pdf";
    var s = surface (tools.at (name), w, h);
    var sheet = new Cairo.Context (s);
    put (sheet, flat, pw / k, ph / k);
    sheet.show_page ();
    done (s);
    var made = new Source (tools, name, place.source.name);
    yield made.open (null);
    return made;
}

/// Redacts every page that has something marked for it. Gives how many pages that was.
public async int redact (Tools tools, Work work) throws Error {
    var was = work.now;
    var s = was.copy ();
    int count = 0;
    for (int i = 0; i < was.places.length; i++) {
        var p = was.places[i];
        bool any = false;
        foreach (var m in was.marks_on (p.id)) if (m.kind == Kind.REDACT) any = true;
        if (!any) continue;
        var made = yield redacted (tools, was, p);
        work.sources.add (made);
        s.places[i] = new Place (p.id, made, 0, p.turn);
        for (int k = s.marks.length - 1; k >= 0; k--) if (s.marks[k].on == p.id) s.marks.remove_index (k);
        count++;
    }
    if (count == 0) return 0;
    if (work.now != was) throw new Trouble.FAILED ("the document changed meanwhile, so nothing was redacted; try again");
    s.redacted = true;
    // the title and the rest may say what was taken out
    s.title = s.author = s.subject = s.keywords = "";
    s.about_changed = true;
    work.put (s, "redaction");
    return count;
}

}

namespace Folio {

/// Puts the page's file coordinates where <cr> has the top left of the page as it's turned.
public void turn_to (Cairo.Context cr, Place p) {
    switch (p.turn) {
    case 1: cr.translate (p.file_h, 0); cr.rotate (Math.PI / 2); break;
    case 2: cr.translate (p.file_w, p.file_h); cr.rotate (Math.PI); break;
    case 3: cr.translate (0, p.file_w); cr.rotate (-Math.PI / 2); break;
    }
}

/// What has to be drawn for a page besides what its file draws.
public class Look : Object {
    public int[] hide;
    public HashTable<string, bool> ticks = new HashTable<string, bool> (str_hash, str_equal);
    private GenericArray<Mark> marks = new GenericArray<Mark> ();
    private State state;
    private Place place;

    public Look (State state, Place place, string without = "") {
        this.state = state;
        this.place = place;
        int[] out_of_sight = state.hidden (place);
        foreach (var m in state.marks_on (place.id)) if (m.touched && !(m.id != "" && m.id in without)) marks.add (m);
        bool ticked = false;
        foreach (var f in place.source.fields_on (place.page)) {
            bool new_answer = state.answers.contains (f.key);
            var value = new_answer ? state.answers[f.key] : f.value;
            bool button = f.kind == FieldKind.CHECK || f.kind == FieldKind.RADIO;
            if (button && new_answer) ticked = true;
            foreach (var w in f.widgets) if (w.page == place.page) {
                if (button) ticks[w.origin.to_string ()] = value != "" && value == w.on;
                else if (new_answer) out_of_sight += w.origin;
            }
        }
        if (!ticked) ticks.remove_all ();
        hide = out_of_sight;
    }

    /// What the file's own drawing depends on: the same string, the same picture.
    public string key { owned get {
        var s = new StringBuilder ();
        foreach (var k in hide) s.append ("%d,".printf (k));
        s.append (";");
        foreach (var k in ticks.get_keys ()) s.append ("%s%c".printf (k, ticks[k] ? '+' : '-'));
        return s.str;
    } }

    /// In the page's points, as its file shows it.
    public void draw (Cairo.Context cr, bool without_redactions = false) {
        foreach (var f in place.source.fields_on (place.page)) {
            if (f.kind != FieldKind.TEXT && f.kind != FieldKind.CHOICE || !state.answers.contains (f.key)) continue;
            foreach (var w in f.widgets) if (w.page == place.page) Drawing.answer (cr, f, w, state.answers[f.key]);
        }
        foreach (var m in marks) if (!(without_redactions && m.kind == Kind.REDACT)) Drawing.draw (cr, m);
    }
}

}
