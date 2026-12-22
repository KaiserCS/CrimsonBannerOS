// SPDX-License-Identifier: GPL-3.0-or-later
// How a board looks, the same on the screen, on paper and in a PDF.
namespace Whiteboard {

namespace Drawing {
    private Pango.Context? measuring = null;

    private Pango.Layout layout (Pango.Context context, string text, double height) {
        var l = new Pango.Layout (context);
        var f = Pango.FontDescription.from_string ("Sans");
        f.set_absolute_size (height * Pango.SCALE);
        l.set_font_description (f);
        l.set_text (text, -1);
        return l;
    }

    /// A Pango context whose letters are the same shape at every size, so a text's bounds hold at any zoom.
    private void steady (Pango.Context c) {
        var o = new Cairo.FontOptions ();
        o.set_hint_metrics (Cairo.HintMetrics.OFF);
        o.set_hint_style (Cairo.HintStyle.NONE);
        Pango.cairo_context_set_font_options (c, o);
        c.set_round_glyph_positions (false);
    }

    public void measure (string text, double height, out double w, out double h) {
        if (measuring == null) {
            measuring = Pango.cairo_create_context (new Cairo.Context (new Cairo.ImageSurface (Cairo.Format.A8, 1, 1)));
            steady (measuring);
        }
        int pw, ph;
        layout (measuring, text, height).get_size (out pw, out ph);
        w = (double) pw / Pango.SCALE;
        h = (double) ph / Pango.SCALE;
    }

    /// A colour's red, green and blue on a light or a dark board.
    public void rgb (string colour, bool dark, out double r, out double g, out double b) {
        uint32 c;
        switch (colour) {
        case "red": c = dark ? 0xff7a88 : 0xc8102e; break;
        case "blue": c = dark ? 0x86bbff : 0x1b57b0; break;
        case "green": c = dark ? 0x72d88e : 0x1a7238; break;
        case "orange": c = dark ? 0xffb860 : 0xa85200; break;
        case "ground": c = dark ? 0x17171b : 0xffffff; break;
        case "dot": c = dark ? 0x4a4a54 : 0xc4c4cc; break;
        default: c = dark ? 0xf4f4f6 : 0x1a1a1e; break;
        }
        r = ((c >> 16) & 255) / 255.0;
        g = ((c >> 8) & 255) / 255.0;
        b = (c & 255) / 255.0;
    }

    public void mark (Cairo.Context cr, Mark m, bool dark) {
        double r, g, b;
        rgb (m.colour, dark, out r, out g, out b);
        cr.save ();
        cr.set_source_rgb (r, g, b);
        cr.set_line_width (m.width);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.new_path ();
        unowned double[] p = m.points;
        switch (m.kind) {
        case Kind.TEXT:
            var c = Pango.cairo_create_context (cr);
            steady (c);
            cr.move_to (p[0], p[1]);
            Pango.cairo_show_layout (cr, layout (c, m.text, m.width));
            break;
        case Kind.BOX:
            cr.rectangle (double.min (p[0], p[2]), double.min (p[1], p[3]), Math.fabs (p[2] - p[0]), Math.fabs (p[3] - p[1]));
            cr.stroke ();
            break;
        case Kind.OVAL:
            cr.save ();
            cr.translate ((p[0] + p[2]) / 2, (p[1] + p[3]) / 2);
            // never quite flat: cairo stops drawing at a scale of nothing
            cr.scale (double.max (Math.fabs (p[2] - p[0]) / 2, 0.01), double.max (Math.fabs (p[3] - p[1]) / 2, 0.01));
            cr.arc (0, 0, 1, 0, 2 * Math.PI);
            cr.restore ();
            cr.stroke ();
            break;
        case Kind.ARROW:
            cr.move_to (p[0], p[1]);
            cr.line_to (p[2], p[3]);
            double a = Math.atan2 (p[1] - p[3], p[0] - p[2]), l = m.head ();
            cr.move_to (p[2] + l * Math.cos (a - 0.45), p[3] + l * Math.sin (a - 0.45));
            cr.line_to (p[2], p[3]);
            cr.line_to (p[2] + l * Math.cos (a + 0.45), p[3] + l * Math.sin (a + 0.45));
            cr.stroke ();
            break;
        default:
            path (cr, m);
            cr.stroke ();
            break;
        }
        cr.restore ();
    }

    /// A pen's path, rounded between its points. Where a pen tablet said how hard it was pressed, each piece is drawn on
    /// its own, as wide as that.
    private void path (Cairo.Context cr, Mark m) {
        unowned double[] p = m.points;
        bool varies = m.pressure.length > 0;
        if (varies) cr.set_line_width (m.width_at (m.pressure[0]));
        cr.move_to (p[0], p[1]);
        if (p.length < 6) {
            cr.line_to (p[p.length - 2], p[p.length - 1]);      // a dot is a line to where it starts
            return;
        }
        double x = p[0], y = p[1];
        for (int i = 2; i + 3 < p.length; i += 2) {
            double nx = (p[i] + p[i + 2]) / 2, ny = (p[i + 1] + p[i + 3]) / 2;
            cr.curve_to (x + (p[i] - x) * 2 / 3, y + (p[i + 1] - y) * 2 / 3, nx + (p[i] - nx) * 2 / 3, ny + (p[i + 1] - ny) * 2 / 3, nx, ny);
            x = nx; y = ny;
            if (!varies) continue;
            cr.set_line_width (m.width_at (m.pressure[i / 2]));
            cr.stroke ();
            cr.move_to (x, y);
        }
        cr.line_to (p[p.length - 2], p[p.length - 1]);
    }

    /// The board's ground, and its dots, over a view of the page: `scale` pixels to a unit, `x`, `y` at its top left.
    public void ground (Cairo.Context cr, Board board, double x, double y, double scale, double w, double h) {
        double r, g, b;
        rgb ("ground", board.dark, out r, out g, out b);
        cr.set_source_rgb (r, g, b);
        cr.paint ();
        if (!board.dots) return;
        double step = 40;
        while (step * scale < 20) step *= 2;                    // never so close that they're a grey
        rgb ("dot", board.dark, out r, out g, out b);
        cr.set_source_rgb (r, g, b);
        for (double gy = Math.ceil (y / step) * step; (gy - y) * scale < h; gy += step)
            for (double gx = Math.ceil (x / step) * step; (gx - x) * scale < w; gx += step)
                cr.rectangle (Math.round ((gx - x) * scale) - 1, Math.round ((gy - y) * scale) - 1, 2, 2);
        cr.fill ();
    }

    /// The scale and top left that show everything on a page in w by h, never larger than life.
    public void fit (Page page, double w, double h, double margin, out double scale, out double x, out double y, double most = 1) {
        Rect all;
        scale = most;
        x = y = -margin / most;
        if (!page.extent (out all)) return;
        scale = double.min (most, double.min ((w - 2 * margin) / double.max (all.w, 1), (h - 2 * margin) / double.max (all.h, 1)));
        x = all.x + all.w / 2 - w / 2 / scale;
        y = all.y + all.h / 2 - h / 2 / scale;
    }

    /// A page on a sheet of paper, sizes in points: always light, so it doesn't drink ink.
    public void sheet (Cairo.Context cr, Page page, double w, double h) {
        double scale, x, y;
        fit (page, w, h, 36, out scale, out x, out y, 0.75);
        cr.save ();
        cr.scale (scale, scale);
        cr.translate (-x, -y);
        for (int i = 0; i < page.marks.length; i++) mark (cr, page.marks[i], false);
        cr.restore ();
    }

    /// Every page as a PDF, sizes in points. The file is put in its place once it's whole.
    public void write_pdf (string path, Board board, double w, double h) throws Error {
        var part = path + ".part";
        var surface = new Cairo.PdfSurface (part, w, h);
        var cr = new Cairo.Context (surface);
        for (int i = 0; i < board.pages.length; i++) { sheet (cr, board.pages[i], w, h); cr.show_page (); }
        surface.finish ();
        if (surface.status () != Cairo.Status.SUCCESS || cr.status () != Cairo.Status.SUCCESS || FileUtils.rename (part, path) != 0) {
            FileUtils.remove (part);
            throw new FileError.FAILED ("The PDF couldn't be written there");
        }
    }
}

}
