// SPDX-License-Identifier: GPL-3.0-or-later
// The weather pictures, drawn with cairo as line icons (DESIGN.md, Icons): a 24-unit grid, round caps and joins, in
// the colour of the text around them. Drawn here rather than taken from an icon theme, so they're there on every
// computer and match each other. No GTK here: the tests draw them to an image.
namespace Weather {

namespace Glyph {
    /// Draws a sky in the square at x, y of side `size`, in the cairo source colour already set.
    public void draw (Cairo.Context cr, Sky sky, bool night, double x, double y, double size) {
        cr.save ();
        cr.translate (x, y);
        cr.scale (size / 24.0, size / 24.0);
        // two units on the grid at icon sizes; large, about four and a half pixels, so a big picture isn't heavy
        double px = size / 24.0;
        cr.set_line_width (size <= 32 ? 2.0 : double.max (1.1, double.min (2.0, 4.5 / px)));
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        switch (sky) {
        case Sky.CLEAR:
            if (night) moon (cr, 12, 12, 7.5); else sun (cr, 12, 12, 4.5, 8.5);
            break;
        case Sky.FEW_CLOUDS:
            behind_cloud (cr, night, 8.5, 8.5, 3.2, 6.2, true);
            break;
        case Sky.PARTLY_CLOUDY:
            behind_cloud (cr, night, 9, 8, 3.6, 6.6, false);
            break;
        case Sky.OVERCAST:
            cloud_shape (cr, 2.5, 5.5, 19, 1.0);
            cr.stroke ();
            break;
        case Sky.FOG:
            cloud_shape (cr, 3.5, 2.5, 17, 0.85);
            cr.stroke ();
            line (cr, 4, 17.5, 20, 17.5);
            line (cr, 6, 21, 18, 21);
            break;
        case Sky.DRIZZLE:
            rain_cloud (cr);
            dot (cr, 8, 19.5); dot (cr, 12, 21); dot (cr, 16, 19.5);
            break;
        case Sky.RAIN:
            rain_cloud (cr);
            line (cr, 8, 18, 7, 21.5); line (cr, 12, 18, 11, 21.5); line (cr, 16, 18, 15, 21.5);
            break;
        case Sky.FREEZING:
            rain_cloud (cr);
            line (cr, 8, 18, 7, 21.5); dot (cr, 12, 20); line (cr, 16, 18, 15, 21.5);
            break;
        case Sky.SNOW:
            rain_cloud (cr);
            flake (cr, 8, 19.8); flake (cr, 16, 19.8);
            break;
        case Sky.SHOWERS:
            showers (cr, night);
            line (cr, 11, 19, 10, 22); line (cr, 16, 19, 15, 22);
            break;
        case Sky.SNOW_SHOWERS:
            showers (cr, night);
            flake (cr, 10.5, 20.2); flake (cr, 16.5, 20.2);
            break;
        case Sky.STORM:
            rain_cloud (cr);
            cr.move_to (13, 15.5);
            cr.line_to (10.5, 19.5);
            cr.line_to (13.5, 19.5);
            cr.line_to (11, 23);
            cr.stroke ();
            break;
        default:
            cloud_shape (cr, 2.5, 5.5, 19, 1.0);
            cr.stroke ();
            dot (cr, 12, 13);
            break;
        }
        cr.restore ();
    }

    private void line (Cairo.Context cr, double x1, double y1, double x2, double y2) {
        cr.move_to (x1, y1);
        cr.line_to (x2, y2);
        cr.stroke ();
    }

    private void dot (Cairo.Context cr, double x, double y) {
        cr.new_sub_path ();
        cr.arc (x, y, 1.15, 0, 2 * Math.PI);
        cr.fill ();
    }

    /// A small six-armed flake.
    private void flake (Cairo.Context cr, double x, double y) {
        double r = 1.9;
        for (int i = 0; i < 3; i++) {
            double a = i * Math.PI / 3 + Math.PI / 2;
            line (cr, x - r * Math.cos (a), y - r * Math.sin (a), x + r * Math.cos (a), y + r * Math.sin (a));
        }
    }

    private void sun (Cairo.Context cr, double cx, double cy, double r, double rays) {
        cr.new_sub_path ();
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.stroke ();
        double inner = r + (rays - r) * 0.42;
        for (int i = 0; i < 8; i++) {
            double a = i * Math.PI / 4;
            line (cr, cx + inner * Math.cos (a), cy + inner * Math.sin (a), cx + rays * Math.cos (a), cy + rays * Math.sin (a));
        }
    }

    /// A crescent: the outline of a disc with another disc taken out of its upper right.
    private void moon (Cairo.Context cr, double cx, double cy, double r) {
        // the cut's circle, centred up and to the right, of the same radius; the crescent is the outer arc from one
        // crossing to the other, then the cut's arc back
        double ox = cx + r * 0.62, oy = cy - r * 0.5;
        double ax, ay, bx, by;
        crossings (cx, cy, r, ox, oy, r, out ax, out ay, out bx, out by);
        double a1 = Math.atan2 (ay - cy, ax - cx), a2 = Math.atan2 (by - cy, bx - cx);
        double c1 = Math.atan2 (by - oy, bx - ox), c2 = Math.atan2 (ay - oy, ax - ox);
        cr.new_sub_path ();
        cr.arc (cx, cy, r, a1, a2);
        cr.arc_negative (ox, oy, r, c1, c2);
        cr.close_path ();
        cr.stroke ();
    }

    /// Where two circles cross (they must): the two points, a first going clockwise round the first circle.
    private void crossings (double x0, double y0, double r0, double x1, double y1, double r1,
                            out double ax, out double ay, out double bx, out double by) {
        double dx = x1 - x0, dy = y1 - y0;
        double d = Math.sqrt (dx * dx + dy * dy);
        double a = (r0 * r0 - r1 * r1 + d * d) / (2 * d);
        double h = Math.sqrt (double.max (0, r0 * r0 - a * a));
        double mx = x0 + a * dx / d, my = y0 + a * dy / d;
        // the two points either side of the line between the centres
        double px = mx + h * dy / d, py = my - h * dx / d;
        double qx = mx - h * dy / d, qy = my + h * dx / d;
        // a: the point whose angle round the first circle comes first going clockwise from the second centre
        double ap = Math.atan2 (py - y0, px - x0), aq = Math.atan2 (qy - y0, qx - x0), ac = Math.atan2 (dy, dx);
        double sp = norm (ap - ac), sq = norm (aq - ac);
        if (sp < sq) { ax = px; ay = py; bx = qx; by = qy; } else { ax = qx; ay = qy; bx = px; by = py; }
    }

    private double norm (double a) {
        while (a < 0) a += 2 * Math.PI;
        while (a >= 2 * Math.PI) a -= 2 * Math.PI;
        return a;
    }

    /// The outline of a cloud with a flat bottom: three bumps over a base `w` wide, its bottom-left at x, y + h.
    /// `scale` shrinks it about its left end (for a cloud under rain).
    public void cloud_shape (Cairo.Context cr, double x, double y, double w, double scale) {
        double s = w / 19.0 * scale;
        double bottom = y + 12.5 * s;
        // the bumps: left small, middle big, right medium, all sitting on the base
        double lx = x + 4 * s, lr = 3.5 * s, ly = bottom - lr;
        double mx = x + 9.5 * s, mr = 5.5 * s, my = bottom - 7 * s;
        double rx = x + 14.5 * s, rr = 4.5 * s, ry = bottom - rr;
        double ax, ay, bx, by;
        cr.new_sub_path ();
        cr.move_to (lx, bottom);
        cr.line_to (rx, bottom);
        // round the right bump, up to where it meets the middle one
        crossings (rx, ry, rr, mx, my, mr, out ax, out ay, out bx, out by);
        double top_r_x = ay < by ? ax : bx, top_r_y = ay < by ? ay : by;
        cr.arc_negative (rx, ry, rr, Math.PI / 2, Math.atan2 (top_r_y - ry, top_r_x - rx));
        // over the middle one, to the left bump
        crossings (mx, my, mr, lx, ly, lr, out ax, out ay, out bx, out by);
        double top_l_x = ay < by ? ax : bx, top_l_y = ay < by ? ay : by;
        cr.arc_negative (mx, my, mr, Math.atan2 (top_r_y - my, top_r_x - mx), Math.atan2 (top_l_y - my, top_l_x - mx));
        // round the left bump, down to the base
        cr.arc_negative (lx, ly, lr, Math.atan2 (top_l_y - ly, top_l_x - lx), Math.PI / 2);
        cr.close_path ();
    }

    /// The cloud that rain, snow and storms fall from: high in the square, leaving room underneath.
    private void rain_cloud (Cairo.Context cr) {
        cloud_shape (cr, 2.5, 1.5, 19, 1.0);
        cr.stroke ();
    }

    /// A sun (or moon) half hidden by a cloud in front of it. `small`: a lighter cloud, for a mainly clear sky.
    private void behind_cloud (Cairo.Context cr, bool night, double cx, double cy, double r, double rays, bool small) {
        cr.save ();
        cr.push_group ();
        if (night) moon (cr, cx, cy, r + 1.5); else sun (cr, cx, cy, r, rays);
        // the cloud in front: clear what's behind it, then draw its edge
        double x = small ? 9 : 5.5, y = small ? 10 : 8.5, w = small ? 13.5 : 17;
        cloud_shape (cr, x, y, w, 1.0);
        cr.set_operator (Cairo.Operator.CLEAR);
        cr.set_line_width (cr.get_line_width () * 2.2);
        cr.stroke_preserve ();
        cr.fill ();
        cr.set_operator (Cairo.Operator.OVER);
        cr.set_line_width (cr.get_line_width () / 2.2);
        cloud_shape (cr, x, y, w, 1.0);
        cr.stroke ();
        cr.pop_group_to_source ();
        cr.paint ();
        cr.restore ();   // the colour again, not the group, for what's drawn after (rain, snow)
    }

    /// A sun (or moon) behind a cloud, with room for showers under it.
    private void showers (Cairo.Context cr, bool night) {
        cr.save ();
        cr.push_group ();
        if (night) moon (cr, 7.5, 7, 4.5); else sun (cr, 8, 7.5, 3, 5.8);
        cloud_shape (cr, 6, 5.5, 15.5, 1.0);
        cr.set_operator (Cairo.Operator.CLEAR);
        cr.set_line_width (cr.get_line_width () * 2.2);
        cr.stroke_preserve ();
        cr.fill ();
        cr.set_operator (Cairo.Operator.OVER);
        cr.set_line_width (cr.get_line_width () / 2.2);
        cloud_shape (cr, 6, 5.5, 15.5, 1.0);
        cr.stroke ();
        cr.pop_group_to_source ();
        cr.paint ();
        cr.restore ();   // the colour again, not the group, for what's drawn after (rain, snow)
    }
}

}
