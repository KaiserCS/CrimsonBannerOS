// SPDX-License-Identifier: GPL-3.0-or-later
// How marks and form answers look. The same drawing is on the screen, in the saved file and in print.
namespace Folio.Drawing {

public void rgb (string colour, out double r, out double g, out double b) {
    var c = Mark.colour_or (colour, "#000000");
    r = (c[1].xdigit_value () * 16 + c[2].xdigit_value ()) / 255.0;
    g = (c[3].xdigit_value () * 16 + c[4].xdigit_value ()) / 255.0;
    b = (c[5].xdigit_value () * 16 + c[6].xdigit_value ()) / 255.0;
}

public string hex (double r, double g, double b) {
    return "#%02X%02X%02X".printf ((int) Math.round (r.clamp (0, 1) * 255), (int) Math.round (g.clamp (0, 1) * 255), (int) Math.round (b.clamp (0, 1) * 255));
}

private void ink (Cairo.Context cr, string colour, double opacity = 1) {
    double r, g, b;
    rgb (colour, out r, out g, out b);
    if (opacity < 1) cr.set_source_rgba (r, g, b, opacity); else cr.set_source_rgb (r, g, b);
}

public Pango.Layout layout (Cairo.Context cr, string words, string font, double size, double width, bool bold = false) {
    var l = Pango.cairo_create_layout (cr);
    // the same letters on the screen as on paper: no fitting to the screen's dots
    var o = new Cairo.FontOptions ();
    o.set_hint_style (Cairo.HintStyle.NONE);
    o.set_hint_metrics (Cairo.HintMetrics.OFF);
    Pango.cairo_context_set_font_options (l.get_context (), o);
    Pango.cairo_context_set_resolution (l.get_context (), 72);
    var d = Pango.FontDescription.from_string (font);
    d.set_absolute_size (size * Pango.SCALE);
    if (bold) d.set_weight (Pango.Weight.BOLD);
    l.set_font_description (d);
    if (width > 0) { l.set_width ((int) (width * Pango.SCALE)); l.set_wrap (Pango.WrapMode.WORD_CHAR); }
    l.set_text (words, -1);
    return l;
}

/// Room round a text's words in its box.
public const double PAD = 3;

/// How large a text's box has to be for its words, no wider than <most>.
public void text_size (Mark m, double most, out double w, out double h) {
    var s = new Cairo.ImageSurface (Cairo.Format.A8, 1, 1);
    var cr = new Cairo.Context (s);
    var l = layout (cr, m.text == "" ? " " : m.text, m.font, m.size, -1);
    Pango.Rectangle r;
    l.get_extents (null, out r);
    w = r.width / (double) Pango.SCALE + 2 * PAD + 1;
    if (w > most) { w = most; l = layout (cr, m.text, m.font, m.size, w - 2 * PAD); l.get_extents (null, out r); }
    h = r.height / (double) Pango.SCALE + 2 * PAD;
}

/// Draws a mark on a page in its file's points.
public void draw (Cairo.Context cr, Mark m) {
    cr.save ();
    if (m.turn != 0) {
        // upright for whoever put it there
        double cx = m.box.x + m.box.w / 2, cy = m.box.y + m.box.h / 2;
        cr.translate (cx, cy);
        cr.rotate (-m.turn * Math.PI / 2);
        double w = m.turn % 2 == 0 ? m.box.w : m.box.h, h = m.turn % 2 == 0 ? m.box.h : m.box.w;
        cr.translate (-w / 2, -h / 2);
        shape (cr, m, Rect (0, 0, w, h));
    } else shape (cr, m, m.box);
    cr.restore ();
}

private void shape (Cairo.Context cr, Mark m, Rect b) {
    cr.set_line_cap (Cairo.LineCap.ROUND);
    cr.set_line_join (Cairo.LineJoin.ROUND);
    cr.set_line_width (m.width);
    switch (m.kind) {
    case Kind.HIGHLIGHT:
        cr.set_operator (Cairo.Operator.MULTIPLY);
        ink (cr, m.colour, m.opacity);
        foreach (var r in m.runs) for (int i = 0; i + 3 < r.p.length; i += 4) cr.rectangle (r.p[i], r.p[i + 1], r.p[i + 2], r.p[i + 3]);
        cr.fill ();
        break;
    case Kind.UNDERLINE:
    case Kind.STRIKE:
        ink (cr, m.colour, m.opacity);
        cr.set_line_cap (Cairo.LineCap.BUTT);
        foreach (var r in m.runs) for (int i = 0; i + 3 < r.p.length; i += 4) {
            double y = r.p[i + 1] + r.p[i + 3] * (m.kind == Kind.UNDERLINE ? 0.93 : 0.55);
            cr.set_line_width ((r.p[i + 3] * 0.07).clamp (0.6, 3));
            cr.move_to (r.p[i], y);
            cr.line_to (r.p[i] + r.p[i + 2], y);
            cr.stroke ();
        }
        break;
    case Kind.NOTE: note (cr, m.colour, b); break;
    case Kind.TEXT:
        if (m.fill != "") { ink (cr, m.fill, m.opacity); cr.rectangle (b.x, b.y, b.w, b.h); cr.fill (); }
        if (m.width > 0) {
            ink (cr, m.colour, m.opacity);
            cr.rectangle (b.x + m.width / 2, b.y + m.width / 2, double.max (0, b.w - m.width), double.max (0, b.h - m.width));
            cr.stroke ();
        }
        ink (cr, m.colour, m.opacity);
        cr.move_to (b.x + PAD, b.y + PAD);
        Pango.cairo_show_layout (cr, layout (cr, m.text, m.font, m.size, double.max (1, b.w - 2 * PAD)));
        break;
    case Kind.PEN:
        ink (cr, m.colour, m.opacity);
        foreach (var r in m.runs) smooth (cr, r.p);
        cr.stroke ();
        break;
    case Kind.LINE:
    case Kind.ARROW:
        if (m.runs.length == 0 || m.runs[0].p.length < 4) break;
        ink (cr, m.colour, m.opacity);
        var p = m.runs[0].p;
        cr.move_to (p[0], p[1]);
        cr.line_to (p[2], p[3]);
        if (m.kind == Kind.ARROW) {
            double a = Math.atan2 (p[3] - p[1], p[2] - p[0]), l = m.width * 3 + 3;
            cr.move_to (p[2] - l * Math.cos (a - 0.5), p[3] - l * Math.sin (a - 0.5));
            cr.line_to (p[2], p[3]);
            cr.line_to (p[2] - l * Math.cos (a + 0.5), p[3] - l * Math.sin (a + 0.5));
        }
        cr.stroke ();
        break;
    case Kind.BOX:
    case Kind.OVAL:
        double half = m.width / 2;
        if (m.kind == Kind.BOX) cr.rectangle (b.x + half, b.y + half, double.max (0, b.w - m.width), double.max (0, b.h - m.width));
        else if (b.w > m.width && b.h > m.width) {
            cr.save ();
            cr.translate (b.x + b.w / 2, b.y + b.h / 2);
            cr.scale ((b.w - m.width) / 2, (b.h - m.width) / 2);
            cr.new_sub_path ();
            cr.arc (0, 0, 1, 0, 2 * Math.PI);
            cr.restore ();
        }
        if (m.fill != "") { ink (cr, m.fill, m.opacity); cr.fill_preserve (); }
        ink (cr, m.colour, m.opacity);
        cr.stroke ();
        break;
    case Kind.STAMP: stamp (cr, m, b); break;
    case Kind.TICK:
    case Kind.CROSS:
        ink (cr, m.colour, m.opacity);
        cr.set_line_width (double.min (b.w, b.h) * 0.13);
        double i = double.min (b.w, b.h) * 0.14;
        if (m.kind == Kind.TICK) { cr.move_to (b.x + i, b.y + b.h * 0.55); cr.line_to (b.x + b.w * 0.4, b.y + b.h - i); cr.line_to (b.x + b.w - i, b.y + i); }
        else { cr.move_to (b.x + i, b.y + i); cr.line_to (b.x + b.w - i, b.y + b.h - i); cr.move_to (b.x + b.w - i, b.y + i); cr.line_to (b.x + i, b.y + b.h - i); }
        cr.stroke ();
        break;
    case Kind.SIGNATURE: signature (cr, m, b); break;
    case Kind.REDACT:
        // not yet done: outlined and hatched, so the words can still be read and checked
        foreach (var r in m.runs) for (int k = 0; k + 3 < r.p.length; k += 4) {
            cr.save ();
            cr.rectangle (r.p[k], r.p[k + 1], r.p[k + 2], r.p[k + 3]);
            cr.set_source_rgba (0, 0, 0, 0.18);
            cr.fill_preserve ();
            cr.clip ();
            cr.set_line_width (0.8);
            cr.set_source_rgba (0.78, 0.06, 0.18, 0.55);
            for (double x = r.p[k] - r.p[k + 3]; x < r.p[k] + r.p[k + 2]; x += 5) { cr.move_to (x, r.p[k + 1] + r.p[k + 3]); cr.rel_line_to (r.p[k + 3], -r.p[k + 3]); }
            cr.stroke ();
            cr.rectangle (r.p[k], r.p[k + 1], r.p[k + 2], r.p[k + 3]);
            cr.set_line_width (2);
            cr.set_source_rgb (0.78, 0.06, 0.18);
            cr.stroke ();
            cr.restore ();
        }
        break;
    case Kind.REPLY: break;
    }
}

/// A pen's path, its corners rounded.
private void smooth (Cairo.Context cr, double[] p) {
    int n = p.length / 2;
    if (n == 0) return;
    cr.move_to (p[0], p[1]);
    if (n < 3) { cr.line_to (p[(n - 1) * 2], p[(n - 1) * 2 + 1]); return; }
    double x = p[0], y = p[1];
    for (int i = 1; i < n - 1; i++) {
        double cx = p[i * 2], cy = p[i * 2 + 1], ex = (cx + p[i * 2 + 2]) / 2, ey = (cy + p[i * 2 + 3]) / 2;
        cr.curve_to (x + (cx - x) * 2 / 3, y + (cy - y) * 2 / 3, ex + (cx - ex) * 2 / 3, ey + (cy - ey) * 2 / 3, ex, ey);
        x = ex;
        y = ey;
    }
    cr.line_to (p[n * 2 - 2], p[n * 2 - 1]);
}

private void round_box (Cairo.Context cr, Rect b, double r) {
    cr.new_sub_path ();
    cr.arc (b.x + b.w - r, b.y + r, r, -Math.PI / 2, 0);
    cr.arc (b.x + b.w - r, b.y + b.h - r, r, 0, Math.PI / 2);
    cr.arc (b.x + r, b.y + b.h - r, r, Math.PI / 2, Math.PI);
    cr.arc (b.x + r, b.y + r, r, Math.PI, 1.5 * Math.PI);
    cr.close_path ();
}

/// A note: a speech bubble with lines in it.
private void note (Cairo.Context cr, string colour, Rect b) {
    cr.save ();
    cr.translate (b.x, b.y);
    cr.scale (b.w / 20, b.h / 20);
    cr.move_to (5, 14);
    cr.line_to (5, 19);
    cr.line_to (10, 14.5);
    cr.close_path ();
    round_box (cr, Rect (1, 1.5, 18, 13.5), 3);
    ink (cr, colour);
    cr.fill_preserve ();
    cr.set_source_rgba (0, 0, 0, 0.45);
    cr.set_line_width (0.8);
    cr.stroke ();
    round_box (cr, Rect (1.4, 1.9, 17.2, 12.7), 2.7);
    ink (cr, colour);
    cr.fill ();
    double r, g, bl;
    rgb (colour, out r, out g, out bl);
    if (0.3 * r + 0.59 * g + 0.11 * bl > 0.6) cr.set_source_rgba (0, 0, 0, 0.7); else cr.set_source_rgb (1, 1, 1);
    cr.set_line_width (1.5);
    foreach (double y in new double[] { 5.8, 8.5, 11.2 }) { cr.move_to (5, y); cr.line_to (y > 11 ? 11 : 15, y); }
    cr.stroke ();
    cr.restore ();
}

private void stamp (Cairo.Context cr, Mark m, Rect b) {
    double edge = b.h * 0.06;
    ink (cr, m.colour, m.opacity);
    cr.set_line_width (edge);
    round_box (cr, Rect (b.x + edge, b.y + edge, b.w - 2 * edge, b.h - 2 * edge), b.h * 0.16);
    cr.stroke ();
    var l = layout (cr, m.text.up (), "Sans", 100, -1, true);
    Pango.Rectangle r;
    l.get_extents (null, out r);
    double lw = r.width / (double) Pango.SCALE, lh = r.height / (double) Pango.SCALE;
    if (lw <= 0) return;
    double s = double.min ((b.w - b.h * 0.5) / lw, b.h * 0.72 / lh);
    cr.translate (b.x + (b.w - lw * s) / 2, b.y + (b.h - lh * s) / 2);
    cr.scale (s, s);
    Pango.cairo_show_layout (cr, l);
}

/// How wide a stamp is for its height.
public double stamp_shape (string words) {
    var cr = new Cairo.Context (new Cairo.ImageSurface (Cairo.Format.A8, 1, 1));
    Pango.Rectangle r;
    layout (cr, words.up (), "Sans", 100, -1, true).get_extents (null, out r);
    return r.width / (double) r.height * 0.72 + 0.5;
}

private void signature (Cairo.Context cr, Mark m, Rect b) {
    if (m.picture != null) {
        var s = png (m.picture);
        if (s == null) return;
        cr.translate (b.x, b.y);
        cr.scale (b.w / s.get_width (), b.h / s.get_height ());
        cr.set_source_surface (s, 0, 0);
        cr.get_source ().set_filter (Cairo.Filter.BEST);
        cr.paint ();
        return;
    }
    if (m.runs.length > 0) {
        // the strokes lie in the mark's own box, whatever that is by now
        var was = new Mark (Kind.PEN, 0);
        was.runs = m.runs;
        was.measure ();
        ink (cr, m.colour, m.opacity);
        double pad = m.width;
        double sx = was.box.w > 0 ? (b.w - 2 * pad) / was.box.w : 1, sy = was.box.h > 0 ? (b.h - 2 * pad) / was.box.h : 1;
        foreach (var r in m.runs) {
            double[] p = r.p;
            for (int i = 0; i + 1 < p.length; i += 2) { p[i] = b.x + pad + (p[i] - was.box.x) * sx; p[i + 1] = b.y + pad + (p[i + 1] - was.box.y) * sy; }
            smooth (cr, p);
        }
        cr.stroke ();
        return;
    }
    ink (cr, m.colour, m.opacity);
    var l = layout (cr, m.text, m.font, 100, -1);
    Pango.Rectangle over, r;
    l.get_extents (out over, out r);
    double lw = double.max (over.width, r.width) / (double) Pango.SCALE, lh = r.height / (double) Pango.SCALE;
    if (lw <= 0) return;
    double f = double.min (b.w / lw, b.h / lh);
    cr.translate (b.x, b.y + (b.h - lh * f) / 2);
    cr.scale (f, f);
    Pango.cairo_show_layout (cr, l);
}

/// How wide a typed signature is for its height.
public double typed_shape (string words, string font) {
    var cr = new Cairo.Context (new Cairo.ImageSurface (Cairo.Format.A8, 1, 1));
    Pango.Rectangle over, r;
    layout (cr, words, font, 100, -1).get_extents (out over, out r);
    return double.max (over.width, r.width) / (double) int.max (1, r.height);
}

public Cairo.ImageSurface? png (Bytes data) {
    size_t at = 0;
    var s = new Cairo.ImageSurface.from_png_stream ((to) => {
        if (at + to.length > data.get_size ()) return Cairo.Status.READ_ERROR;
        Memory.copy (to, (uint8*) data.get_data () + at, to.length);
        at += to.length;
        return Cairo.Status.SUCCESS;
    });
    return s.status () == Cairo.Status.SUCCESS && s.get_width () > 0 ? s : null;
}

public Bytes to_png (Cairo.Surface s) {
    var b = new ByteArray ();
    s.write_to_png_stream ((d) => { b.append (d); return Cairo.Status.SUCCESS; });
    return ByteArray.free_to_bytes ((owned) b);
}

// ── form answers ──

/// A text or a choice as it's shown in its box on the page.
public void answer (Cairo.Context cr, Field f, Widget w, string value) {
    var b = w.box;
    cr.save ();
    cr.translate (b.x + b.w / 2, b.y + b.h / 2);
    cr.rotate (w.turn * Math.PI / 2);
    double bw = w.turn % 2 == 0 ? b.w : b.h, bh = w.turn % 2 == 0 ? b.h : b.w;
    cr.translate (-bw / 2, -bh / 2);
    if (w.back != "") { ink (cr, w.back); cr.rectangle (0, 0, bw, bh); cr.fill (); }
    if (w.edge != "" && w.edge_width > 0) { ink (cr, w.edge); cr.set_line_width (w.edge_width); cr.rectangle (w.edge_width / 2, w.edge_width / 2, bw - w.edge_width, bh - w.edge_width); cr.stroke (); }
    cr.rectangle (w.edge_width, w.edge_width, double.max (0, bw - 2 * w.edge_width), double.max (0, bh - 2 * w.edge_width));
    cr.clip ();
    ink (cr, f.colour);
    double pad = 2 + w.edge_width, size = letters (f, bw, bh, value);
    var shown = f.secret ? string.nfill (value.char_count (), '*') : value;
    if (f.comb && f.most > 0) {
        double cell = bw / f.most;
        unichar c;
        for (int i = 0, n = 0; shown.get_next_char (ref i, out c); n++) {
            var one = layout (cr, c.to_string (), f.font, size, -1);
            Pango.Rectangle r;
            one.get_extents (null, out r);
            cr.move_to (cell * n + (cell - r.width / (double) Pango.SCALE) / 2, (bh - r.height / (double) Pango.SCALE) / 2);
            Pango.cairo_show_layout (cr, one);
        }
    } else {
        var l = layout (cr, f.kind == FieldKind.CHOICE ? f.shown (value) : shown, f.font, size, f.lines ? bw - 2 * pad : -1);
        Pango.Rectangle r;
        l.get_extents (null, out r);
        double x = pad, tw = r.width / (double) Pango.SCALE;
        if (f.lines) l.set_alignment (f.align == 1 ? Pango.Alignment.CENTER : f.align == 2 ? Pango.Alignment.RIGHT : Pango.Alignment.LEFT);
        else if (f.align == 1) x = (bw - tw) / 2;
        else if (f.align == 2) x = bw - pad - tw;
        cr.move_to (x, f.lines ? pad : (bh - r.height / (double) Pango.SCALE) / 2);
        Pango.cairo_show_layout (cr, l);
    }
    cr.restore ();
}

/// The size of a field's letters: its own, or what fits when it leaves that open.
public double letters (Field f, double w, double h, string value) {
    if (f.size > 0) return f.size;
    if (f.lines) return 11;
    double size = (h * 0.66).clamp (4, 14);
    if (f.comb || value == "") return size;
    var cr = new Cairo.Context (new Cairo.ImageSurface (Cairo.Format.A8, 1, 1));
    Pango.Rectangle r;
    layout (cr, value, f.font, size, -1).get_extents (null, out r);
    double need = r.width / (double) Pango.SCALE, room = w - 6;
    return need > room && need > 0 ? double.max (4, size * room / need) : size;
}

}
