// SPDX-License-Identifier: GPL-3.0-or-later
namespace Games {

public class BreakerArt : Object {
    // Enamel colours belong to the game pieces. Window controls follow the theme.
    private const string[] PALETTE = { "#e20b32", "#fa5809", "#ffba00", "#02c651", "#00c6ce", "#1262ee", "#9924dc" };

    private void enamel (Cairo.Context cr, double x, double y, double w, double h, string paint, bool plain) {
        if (!plain) {
            rounded (cr, x, y + 3, w, h, 6);
            cr.set_source_rgba (0, 0, 0, 0.7);
            cr.fill ();
        }
        rounded (cr, x, y, w, h, 6);
        colour (cr, paint);
        cr.fill_preserve ();
        if (!plain) {
            var glaze = new Cairo.Pattern.linear (x, y, x, y + h);
            glaze.add_color_stop_rgba (0, 1, 1, 1, 0.7);
            glaze.add_color_stop_rgba (0.10, 1, 1, 1, 0.18);
            glaze.add_color_stop_rgba (0.42, 1, 1, 1, 0.03);
            glaze.add_color_stop_rgba (0.46, 0, 0, 0, 0.06);
            glaze.add_color_stop_rgba (0.88, 0, 0, 0, 0.2);
            glaze.add_color_stop_rgba (1, 0, 0, 0, 0.57);
            cr.set_source (glaze);
            cr.fill_preserve ();
        }
        cr.set_source_rgba (1, 1, 1, plain ? 1 : 0.4);
        cr.set_line_width (1);
        cr.stroke ();
        if (!plain) {
            rounded (cr, x + 5, y + 2, w - 10, 1.6, 1);
            cr.set_source_rgba (1, 1, 1, 0.86);
            cr.fill ();
        }
    }

    public void paint (Cairo.Context cr, Breaker b, bool plain, bool effects) {
        cr.set_source_rgb (0.058, 0.059, 0.073);
        cr.paint ();
        if (!plain) {
            cr.set_source_rgba (1, 1, 1, 0.12);
            for (int y = 15; y < Breaker.HEIGHT; y += 20)
                for (int x = 10; x < Breaker.WIDTH; x += 20)
                    cr.rectangle (x, y, 1.4, 1.4);
            cr.fill ();
        }
        for (int i = 0; i < b.bricks.length; i++) {
            if (b.bricks[i]) enamel (cr, Breaker.bx (i), Breaker.by (i), Breaker.BW, Breaker.BH,
                                    PALETTE[i / Breaker.COLS], plain);
        }
        if (effects && b.flash > 0) {
            double t = 1 - b.flash / 0.24;
            for (int j = 0; j < 6; j++) {
                cr.save ();
                cr.translate (Breaker.bx (b.last_hit) + 36 + Math.cos (j * 2.4) * 44 * t,
                              Breaker.by (b.last_hit) + 18 + Math.sin (j * 2.4) * 32 * t + 35 * t * t);
                cr.rotate (j + t * 4);
                colour (cr, PALETTE[b.last_hit / Breaker.COLS], 1 - t * t);
                cr.rectangle (-3, -3, 7, 5);
                cr.fill ();
                cr.restore ();
            }
        }
        if (b.shield) {
            rounded (cr, 4, Breaker.FLOOR, Breaker.WIDTH - 8, 5, 2);
            colour (cr, PALETTE[4]);
            cr.fill ();
            cr.set_source_rgb (1, 1, 1);
            for (int i = 12; i < Breaker.WIDTH; i += 24) cr.rectangle (i, Breaker.FLOOR, 12, 2);
            cr.fill ();
        }
        // Chrome grip with enamel caps.
        cr.save ();
        cr.translate (b.bat, Breaker.BAT_Y);
        rounded (cr, -b.half, 0, 2 * b.half, 26, 13);
        cr.clip ();
        enamel (cr, -b.half, 0, 2 * b.half, 26, PALETTE[0], plain);
        var steel = new Cairo.Pattern.linear (0, 0, 0, 26);
        steel.add_color_stop_rgb (0, 0.62, 0.62, 0.65);
        steel.add_color_stop_rgb (0.23, 1, 1, 1);
        steel.add_color_stop_rgb (0.58, 0.46, 0.46, 0.47);
        steel.add_color_stop_rgb (0.9, 0.2, 0.2, 0.21);
        steel.add_color_stop_rgb (1, 0.82, 0.82, 0.85);
        if (plain) cr.set_source_rgb (1, 1, 1);
        else cr.set_source (steel);
        cr.rectangle (-b.half + 20, 0, 2 * b.half - 40, 26);
        cr.fill ();
        cr.restore ();
        if (b.drop != Breaker.Bonus.NONE) {
            cr.save ();
            cr.translate (b.drop_x, b.drop_y);
            int tint = b.drop == Breaker.Bonus.WIDE ? 6 : b.drop == Breaker.Bonus.SHIELD ? 5 : 0;
            enamel (cr, -20, -13, 40, 26, PALETTE[tint], plain);
            cr.set_source_rgb (1, 1, 1);
            cr.set_line_width (3);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            if (b.drop == Breaker.Bonus.WIDE) {
                cr.move_to (-12, 0);
                cr.line_to (12, 0);
                foreach (int side in new int[] { -1, 1 }) {
                    cr.move_to (6 * side, -6);
                    cr.line_to (12 * side, 0);
                    cr.line_to (6 * side, 6);
                }
            } else if (b.drop == Breaker.Bonus.SHIELD) {
                cr.move_to (0, -8);
                cr.line_to (8, -5);
                cr.curve_to (8, 2, 6, 5, 0, 9);
                cr.curve_to (-6, 5, -8, 2, -8, -5);
                cr.close_path ();
            } else {
                cr.move_to (-8, 0);
                cr.line_to (8, 0);
                cr.move_to (0, -8);
                cr.line_to (0, 8);
            }
            cr.stroke ();
            cr.restore ();
        }
        if (effects && b.phase == Breaker.Phase.PLAYING) {
            cr.save ();
            cr.translate (b.x, b.y);
            cr.rotate (Math.atan2 (b.vy, b.vx));
            var tail = new Cairo.Pattern.linear (-68, 0, 0, 0);
            tail.add_color_stop_rgba (0, 1, 1, 1, 0);
            tail.add_color_stop_rgba (1, 1, 1, 1, 0.38);
            cr.set_source (tail);
            cr.move_to (-68, 0);
            cr.line_to (0, -8);
            cr.line_to (0, 8);
            cr.fill ();
            cr.restore ();
        }
        var pearl = new Cairo.Pattern.radial (b.x - 3, b.y - 5, 1, b.x, b.y, Breaker.RADIUS);
        pearl.add_color_stop_rgb (0, 1, 1, 1);
        pearl.add_color_stop_rgb (0.88, 0.53, 0.53, 0.55);
        pearl.add_color_stop_rgb (1, 0.94, 0.94, 0.96);
        if (plain) cr.set_source_rgb (1, 1, 1);
        else cr.set_source (pearl);
        cr.arc (b.x, b.y, Breaker.RADIUS, 0, 2 * Math.PI);
        cr.fill ();
    }
}
}
