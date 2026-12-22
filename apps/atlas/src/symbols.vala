// SPDX-License-Identifier: GPL-3.0-or-later
// The useful places' symbols: a white picture on a disc in its group's colour, drawn with cairo in a square of 18
// points. Each group's picture differs as well as its colour, so nothing rests on the colour alone.
namespace Atlas.Symbols {
    public const double RADIUS = 9;

    public Rgb colour (string group) {
        switch (group) {
        case "health": return Rgb (0xC02434);
        case "transport": return Rgb (0x2C62A8);
        case "services": return Rgb (0x55606E);
        case "food": return Rgb (0xA8580C);
        default: return Rgb (0x7A3F96);
        }
    }

    /// A symbol on its disc, its middle at a point.
    public void draw (Cairo.Context cr, string symbol, string group, double x, double y) {
        var c = colour (group);
        cr.save ();
        cr.translate (x, y);
        cr.new_path ();
        cr.arc (0, 0, RADIUS, 0, 2 * Math.PI);
        cr.set_source_rgb (c.r / 255.0, c.g / 255.0, c.b / 255.0);
        cr.fill_preserve ();
        cr.set_source_rgba (1, 1, 1, 0.9);
        cr.set_line_width (1.2);
        cr.stroke ();
        cr.set_source_rgb (1, 1, 1);
        cr.set_line_width (1.5);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        picture (cr, symbol, c);
        cr.restore ();
    }

    private void lines (Cairo.Context cr, double[] p) {
        cr.move_to (p[0], p[1]);
        for (int i = 2; i + 1 < p.length; i += 2) cr.line_to (p[i], p[i + 1]);
    }

    private void shape (Cairo.Context cr, double[] p) { lines (cr, p); cr.close_path (); cr.fill (); }

    private void dot (Cairo.Context cr, double x, double y, double r) { cr.new_sub_path (); cr.arc (x, y, r, 0, 2 * Math.PI); cr.fill (); }

    private void picture (Cairo.Context cr, string symbol, Rgb c) {
        switch (symbol) {
        case "cross":
            cr.rectangle (-1.5, -5, 3, 10); cr.rectangle (-5, -1.5, 10, 3); cr.fill ();
            break;
        case "plane":
            shape (cr, { 0, -5.5, 1, -4, 1, -1.5, 5.5, 1.5, 5.5, 2.7, 1, 1.4, 0.8, 3.8, 2.2, 4.8, 2.2, 5.6, 0, 5, -2.2, 5.6, -2.2, 4.8, -0.8, 3.8, -1, 1.4, -5.5, 2.7, -5.5, 1.5, -1, -1.5, -1, -4 });
            break;
        case "train": case "bus":
            bool train = symbol == "train";
            cr.rectangle (-3.8, -5, 7.6, 8.2); cr.fill ();
            cr.set_source_rgb (c.r / 255.0, c.g / 255.0, c.b / 255.0);
            cr.rectangle (-2.7, -3.8, 5.4, 3.4); cr.fill ();
            dot (cr, -2, 1.5, 0.8); dot (cr, 2, 1.5, 0.8);
            cr.set_source_rgb (1, 1, 1);
            if (train) { lines (cr, { -2, 3.4, -3.6, 5.4 }); lines (cr, { 2, 3.4, 3.6, 5.4 }); cr.stroke (); }
            else { cr.rectangle (-3.2, 3, 1.7, 2.2); cr.rectangle (1.5, 3, 1.7, 2.2); cr.fill (); }
            break;
        case "boat":
            shape (cr, { -5.4, 1, 5.4, 1, 3.6, 4.6, -3.6, 4.6 });
            shape (cr, { -0.4, -5.4, -0.4, 0, -4, 0 });
            shape (cr, { 0.8, -4, 0.8, 0, 3.8, 0 });
            break;
        case "shield":
            shape (cr, { 0, -5.4, 4.4, -3.8, 4.2, 0.6, 2.4, 3.6, 0, 5.4, -2.4, 3.6, -4.2, 0.6, -4.4, -3.8 });
            break;
        case "flame":
            cr.move_to (0.4, -5.8);
            cr.curve_to (1, -2.6, 4.2, -1.6, 4, 1.8);
            cr.curve_to (3.9, 4.2, 2, 5.4, 0, 5.4);
            cr.curve_to (-2.4, 5.4, -4, 3.8, -4, 1.6);
            cr.curve_to (-4, -0.4, -2.8, -1.4, -2.2, -2.8);
            cr.curve_to (-1.6, -1.8, -1.2, -1.4, -0.8, -1.2);
            cr.curve_to (-0.4, -2.6, -0.6, -4.4, 0.4, -5.8);
            cr.fill ();
            break;
        case "columns":
            shape (cr, { 0, -5.4, 5.2, -2.4, -5.2, -2.4 });
            foreach (var x in new double[] { -3.4, 0, 3.4 }) { cr.rectangle (x - 0.8, -1.6, 1.6, 4.4); cr.fill (); }
            cr.rectangle (-5, 3.4, 10, 1.6); cr.fill ();
            break;
        case "cap":
            shape (cr, { 0, -4.4, 6, -1.4, 0, 1.6, -6, -1.4 });
            shape (cr, { -3.2, 1, 0, 2.6, 3.2, 1, 3.2, 3.4, 0, 4.8, -3.2, 3.4 });
            break;
        case "book":
            shape (cr, { -0.5, -3, -5, -4.2, -5, 3, -0.5, 4.4 });
            shape (cr, { 0.5, -3, 5, -4.2, 5, 3, 0.5, 4.4 });
            break;
        case "post":
            shape (cr, { -5, -3.6, 5, -3.6, 0, 0.6 });
            shape (cr, { -5, -2.2, 0, 2, 5, -2.2, 5, 3.6, -5, 3.6 });
            break;
        case "bag":
            shape (cr, { -4.2, -1.8, 4.2, -1.8, 4.8, 4.8, -4.8, 4.8 });
            cr.arc (0, -2, 2.3, Math.PI, 2 * Math.PI); cr.stroke ();
            break;
        case "pump":
            cr.rectangle (-4.2, -4.8, 5.4, 9.6); cr.fill ();
            lines (cr, { 1.6, 0.2, 3, 0.2, 3, 3.4, 4.6, 3.4, 4.6, -2.2, 3, -4 }); cr.set_line_width (1.1); cr.stroke ();
            cr.set_source_rgb (c.r / 255.0, c.g / 255.0, c.b / 255.0);
            cr.rectangle (-3.1, -3.6, 3.2, 2.8); cr.fill ();
            break;
        case "bolt":
            shape (cr, { 1.4, -5.8, -3.6, 0.8, -0.4, 0.8, -1.4, 5.8, 3.6, -1, 0.4, -1 });
            break;
        case "bed":
            cr.rectangle (-5.4, -3.8, 1.5, 7.8); cr.rectangle (-5.4, 0.2, 10.8, 2.2); cr.rectangle (3.9, 0.2, 1.5, 3.8); cr.fill ();
            cr.rectangle (-1, -2.4, 6.4, 2); cr.fill ();
            dot (cr, -2.4, -1.4, 1.1);
            break;
        case "tent":
            cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
            lines (cr, { 0, -4.8, 5.6, 4.2, -5.6, 4.2 }); cr.close_path ();
            lines (cr, { 0, 0, 2, 4.2, -2, 4.2 }); cr.close_path ();
            cr.fill ();
            break;
        case "fork":
            lines (cr, { -2.6, -4.8, -2.6, 5 }); lines (cr, { -4.4, -4.8, -4.4, -1.6, -0.8, -1.6, -0.8, -4.8 }); cr.set_line_width (1.2); cr.stroke ();
            shape (cr, { 2.4, -5.2, 4, -3.6, 4, 0.6, 2.4, 0.6 });
            lines (cr, { 2.9, 0.6, 2.9, 5 }); cr.set_line_width (1.4); cr.stroke ();
            break;
        case "cup":
            shape (cr, { -4.4, -3.2, 2.6, -3.2, 2.2, 2.2, 1, 3.4, -2.8, 3.4, -4, 2.2 });
            cr.arc (2.8, -0.8, 1.7, -Math.PI / 2, Math.PI / 2); cr.set_line_width (1.2); cr.stroke ();
            lines (cr, { -4.6, 5, 2.8, 5 }); cr.stroke ();
            break;
        case "drop":
            cr.move_to (0, -5.6);
            cr.curve_to (2, -2.4, 3.8, -0.4, 3.8, 1.8);
            cr.arc (0, 1.8, 3.8, 0, Math.PI);
            cr.curve_to (-3.8, -0.4, -2, -2.4, 0, -5.6);
            cr.fill ();
            break;
        case "wc":
            dot (cr, -2.8, -3.8, 1.3); dot (cr, 2.8, -3.8, 1.3);
            cr.rectangle (-4.2, -2, 2.8, 4); cr.rectangle (-3.8, 2, 2, 3.2); cr.fill ();
            shape (cr, { 2.8, -2.4, 5, 2.4, 0.6, 2.4 });
            cr.rectangle (1.9, 2, 1.8, 3.2); cr.fill ();
            break;
        case "parking":
            cr.set_line_width (2);
            cr.move_to (-2, 4.6); cr.line_to (-2, -4.2); cr.line_to (0.6, -4.2);
            cr.arc (0.6, -1.6, 2.6, -Math.PI / 2, Math.PI / 2);
            cr.line_to (-2, 1);
            cr.stroke ();
            break;
        default:      // a star
            for (int i = 0; i < 10; i++) {
                double r = i % 2 == 0 ? 5.8 : 2.4, a = -Math.PI / 2 + i * Math.PI / 5;
                if (i == 0) cr.move_to (r * Math.cos (a), r * Math.sin (a)); else cr.line_to (r * Math.cos (a), r * Math.sin (a));
            }
            cr.close_path ();
            cr.fill ();
            break;
        }
    }
}
