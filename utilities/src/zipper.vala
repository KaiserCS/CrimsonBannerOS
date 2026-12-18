// SPDX-License-Identifier: GPL-3.0-or-later
// A document pouch for the drop target. Mix the deck's glass and lettering for the steel, paper
// and cloth, so the illustration keeps its materials on both backdrops.
namespace Unpack {
class Zipper : Gtk.DrawingArea {
    private Gdk.RGBA ink;
    private Gdk.RGBA paper;
    private Gdk.RGBA accent;

    public Zipper (int width) {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        content_width = width;
        content_height = width * 3 / 4;
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.CENTER;
        set_draw_func (draw);
    }

    private static void round_rect (Cairo.Context c, double x, double y, double w, double h, double r) {
        c.new_sub_path ();
        c.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        c.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        c.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        c.arc (x + r, y + r, r, Math.PI, 1.5 * Math.PI);
        c.close_path ();
    }

    private Gdk.RGBA tone (double light) {
        var colour = ink;
        colour.red += (float) (light * (paper.red - ink.red));
        colour.green += (float) (light * (paper.green - ink.green));
        colour.blue += (float) (light * (paper.blue - ink.blue));
        colour.alpha = 1;
        return colour;
    }

    private void shade (Cairo.Context c, double y, double height, double[] stops) {
        var g = new Cairo.Pattern.linear (0, y, 0, y + height);
        for (int i = 0; i < stops.length; i++) {
            var colour = tone (stops[i]);
            g.add_color_stop_rgb ((double) i / (stops.length - 1), colour.red, colour.green, colour.blue);
        }
        c.set_source (g);
        c.fill ();
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context c, int width, int height) {
        var style = get_style_context ();
        style.lookup_color ("lcd_glass", out ink);
        style.lookup_color ("lcd_text", out paper);
        style.lookup_color ("accent", out accent);
        c.scale (width / 240.0, height / 180.0);
        round_rect (c, 21, 51, 198, 115, 16);
        shade (c, 51, 16, { 0.52, 0.2, 0.04 });
        // The letter and the small print tucked in behind the zip.
        c.save ();
        c.translate (44, 27);
        c.rotate (-0.14);
        round_rect (c, 0, 0, 103, 100, 5);
        shade (c, 0, 90, { 1, 0.86, 0.44 });
        Gdk.cairo_set_source_rgba (c, tone (0.48));
        for (int i = 0; i < 5; i++) {
            round_rect (c, 12, 12 + i * 10, i == 0 ? 33 : 74, 4, 2);
            c.fill ();
        }
        c.restore ();
        c.save ();
        c.translate (125, 10);
        c.rotate (0.18);
        round_rect (c, 0, 0, 81, 92, 4);
        shade (c, 0, 88, { 1, 0.95, 0.55 });
        c.rectangle (6, 6, 69, 62);
        shade (c, 6, 60, { 0.34, 0.78 });
        c.arc (55, 22, 7, 0, 2 * Math.PI);
        Gdk.cairo_set_source_rgba (c, paper);
        c.fill ();
        c.move_to (6, 50); c.line_to (25, 26); c.line_to (47, 49); c.line_to (62, 36);
        c.line_to (75, 48); c.line_to (75, 67); c.line_to (6, 67);
        shade (c, 26, 40, { 0.32, 0.1 });
        c.restore ();

        round_rect (c, 18, 68, 204, 102, 15);
        shade (c, 68, 102, { 0.57, 0.16, 0.15, 0.08, 0.03 });
        round_rect (c, 19, 70, 202, 97, 14);
        shade (c, 70, 97, { 0.29, 0.18, 0.24, 0.17, 0.1 });
        if (width > 100) {
            c.save ();
            round_rect (c, 25, 75, 190, 86, 10);
            c.set_dash ({ 3, 3 }, 0);
            c.set_line_width (1);
            Gdk.cairo_set_source_rgba (c, tone (0.44));
            c.stroke ();
            c.restore ();
        }
        c.rectangle (19, 94, 202, 16);
        shade (c, 94, 16, { 0.01, 0.07, 0.02, 0.38 });
        for (int i = 0; i < 33; i++) {
            double x = 21 + 6 * i;
            round_rect (c, x, 96, 4, 7, 1);
            round_rect (c, x + 3, 101, 4, 6, 1);
        }
        shade (c, 96, 11, { 0.62, 0.94, 0.44, 0.8, 0.33 });
        // A steel slider with an enamel pull.
        round_rect (c, 145, 90, 27, 23, 7);
        shade (c, 90, 23, { 0.94, 0.48, 0.9, 0.27 });
        c.translate (158, 102);
        c.rotate (0.34);
        round_rect (c, -6, 0, 12, 22, 5);
        shade (c, 0, 22, { 0.12, 0.94, 0.38 });
        round_rect (c, -10, 13, 20, 39, 5);
        round_rect (c, -4, 33, 8, 12, 2);
        c.set_fill_rule (Cairo.FillRule.EVEN_ODD);
        Gdk.cairo_set_source_rgba (c, accent);
        c.fill_preserve ();
        c.set_source_rgba (paper.red, paper.green, paper.blue, 0.38);
        c.set_line_width (1.2);
        c.stroke ();
    }
}
}
