// SPDX-License-Identifier: GPL-3.0-or-later
namespace Models.Assistant {
    // Brushed grille and an illuminated rim while the microphone is live.
    public void draw_mic (Cairo.Context cr, int width, int height, bool live) {
        cr.translate (width / 2.0, height / 2.0);
        cr.scale (width / 86.0, height / 86.0);
        cr.arc (0, 0, 40, 0, 2 * Math.PI);
        cr.set_source_rgb (0.10, 0.11, 0.13);
        cr.fill_preserve ();
        if (live) cr.set_source_rgb (1, 0.18, 0.29);
        else cr.set_source_rgb (0.45, 0.47, 0.50);
        cr.set_line_width (live ? 5 : 2);
        cr.stroke ();
        cr.set_line_cap (Cairo.LineCap.ROUND);
        var metal = new Cairo.Pattern.linear (-12, 0, 12, 0);
        metal.add_color_stop_rgb (0, 0.57, 0.60, 0.63);
        metal.add_color_stop_rgb (0.35, 1, 1, 1);
        metal.add_color_stop_rgb (1, 0.69, 0.71, 0.75);
        cr.set_source (metal);
        cr.set_line_width (22);
        cr.move_to (0, -15); cr.line_to (0, 0); cr.stroke ();
        cr.set_line_width (3);
        cr.move_to (-17, -3); cr.arc_negative (0, 0, 17, Math.PI, 0); cr.line_to (17, -3);
        cr.move_to (0, 17); cr.line_to (0, 25);
        cr.move_to (-9, 25); cr.line_to (9, 25); cr.stroke ();
        cr.set_source_rgb (0.18, 0.19, 0.21);
        cr.set_line_width (2);
        for (int y = -17; y <= 0; y += 5) {
            cr.move_to (-7, y); cr.line_to (7, y);
        }
        cr.stroke ();
    }
}
