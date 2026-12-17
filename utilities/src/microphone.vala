// SPDX-License-Identifier: GPL-3.0-or-later
// Voice Memos' microphone: an old studio microphone on a desk stand, drawn with Cairo. Skeuomorphic on purpose
// (DESIGN.md, "Deck keys"): chrome is chrome in both themes, as the LCD's glass is, and the lamp on the base lights in
// the LCD's red while a memo records. It is a picture only: screen readers skip it, the time and the Record key say
// what is happening, and high contrast leaves it out.

/// A desk microphone: a chrome capsule with a slatted grille, held in a yoke on a rod over a heavy round base.
public class VintageMic : Gtk.DrawingArea {
    private bool _live;
    /// Recording: the lamp on the base is lit.
    public bool live {
        get { return _live; }
        set { if (_live != value) { _live = value; queue_draw (); } }
    }

    public VintageMic () {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        content_height = 190;
        content_width = 150;
        hexpand = true;
        set_draw_func (draw);
    }

    // a chrome surface across a width: dark at the edges, a bright band left of centre, a softer one right of it
    private static Cairo.Pattern chrome (double x0, double x1) {
        var g = new Cairo.Pattern.linear (x0, 0, x1, 0);
        g.add_color_stop_rgb (0.00, 0.30, 0.30, 0.33);
        g.add_color_stop_rgb (0.18, 0.78, 0.78, 0.81);
        g.add_color_stop_rgb (0.32, 0.98, 0.98, 1.00);
        g.add_color_stop_rgb (0.48, 0.62, 0.62, 0.66);
        g.add_color_stop_rgb (0.70, 0.86, 0.86, 0.89);
        g.add_color_stop_rgb (1.00, 0.26, 0.26, 0.29);
        return g;
    }

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var root = get_root () as Gtk.Widget;
        if (root != null && root.has_css_class ("high-contrast")) return;
        // drawn on a 150 × 190 grid, scaled to fit and centred
        double s = double.min (width / 150.0, height / 190.0);
        cr.translate ((width - 150 * s) / 2, (height - 190 * s) / 2);
        cr.scale (s, s);
        double cx = 75;

        // the shadow on the desk
        cr.save ();
        cr.translate (cx, 178);
        cr.scale (1, 0.22);
        var shadow = new Cairo.Pattern.radial (0, 0, 10, 0, 0, 62);
        shadow.add_color_stop_rgba (0, 0, 0, 0, 0.45);
        shadow.add_color_stop_rgba (1, 0, 0, 0, 0);
        cr.set_source (shadow);
        cr.arc (0, 0, 62, 0, 2 * Math.PI);
        cr.fill ();
        cr.restore ();

        // the base: a heavy dome of dark enamel with a chrome rim
        cr.save ();
        cr.translate (cx, 168);
        cr.scale (1, 0.34);
        cr.arc (0, 0, 46, 0, 2 * Math.PI);
        cr.restore ();
        cr.set_source (chrome (cx - 46, cx + 46));
        cr.fill ();
        cr.save ();
        cr.translate (cx, 163);
        cr.scale (1, 0.34);
        cr.arc (0, 0, 43, 0, 2 * Math.PI);
        cr.restore ();
        var enamel = new Cairo.Pattern.linear (0, 148, 0, 178);
        enamel.add_color_stop_rgb (0, 0.30, 0.30, 0.34);
        enamel.add_color_stop_rgb (1, 0.07, 0.07, 0.08);
        cr.set_source (enamel);
        cr.fill ();
        // the lamp on the front of the base: the LCD's red, lit while recording
        if (_live) {
            var glow = new Cairo.Pattern.radial (cx, 170, 0, cx, 170, 14);
            glow.add_color_stop_rgba (0, 0.94, 0.13, 0.16, 0.65);
            glow.add_color_stop_rgba (1, 0.94, 0.13, 0.16, 0);
            cr.set_source (glow);
            cr.arc (cx, 170, 14, 0, 2 * Math.PI);
            cr.fill ();
        }
        var lamp = new Cairo.Pattern.radial (cx - 1.2, 168.8, 0.5, cx, 170, 4.2);
        if (_live) {
            lamp.add_color_stop_rgb (0, 1.0, 0.85, 0.85);
            lamp.add_color_stop_rgb (0.35, 0.94, 0.13, 0.16);
            lamp.add_color_stop_rgb (1, 0.48, 0.03, 0.09);
        } else {
            lamp.add_color_stop_rgb (0, 0.55, 0.40, 0.42);
            lamp.add_color_stop_rgb (0.4, 0.30, 0.10, 0.12);
            lamp.add_color_stop_rgb (1, 0.16, 0.05, 0.06);
        }
        cr.set_source (lamp);
        cr.arc (cx, 170, 4.2, 0, 2 * Math.PI);
        cr.fill ();

        // the rod, with a collar where it meets the base
        cr.set_source (chrome (cx - 4, cx + 4));
        cr.rectangle (cx - 4, 108, 8, 52);
        cr.fill ();
        cr.set_source (chrome (cx - 9, cx + 9));
        rounded (cr, cx - 9, 152, 18, 8, 3);
        cr.fill ();

        // the yoke: a chrome U that holds the capsule by two knobs
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.set_line_width (6);
        cr.move_to (cx - 44, 58);
        cr.line_to (cx - 44, 96);
        cr.curve_to (cx - 44, 112, cx - 30, 114, cx, 114);
        cr.curve_to (cx + 30, 114, cx + 44, 112, cx + 44, 96);
        cr.line_to (cx + 44, 58);
        cr.set_source (chrome (cx - 47, cx + 47));
        cr.stroke ();
        foreach (double kx in new double[] { cx - 44, cx + 44 }) {
            var knob = new Cairo.Pattern.radial (kx - 2, 56, 1, kx, 58, 8);
            knob.add_color_stop_rgb (0, 1, 1, 1);
            knob.add_color_stop_rgb (0.5, 0.62, 0.62, 0.66);
            knob.add_color_stop_rgb (1, 0.22, 0.22, 0.25);
            cr.set_source (knob);
            cr.arc (kx, 58, 8, 0, 2 * Math.PI);
            cr.fill ();
        }

        // the capsule: a tall chrome pill with a dark mesh behind slats
        double x = cx - 36, y = 8, w = 72, h = 102;
        cr.set_source_rgba (0, 0, 0, 0.35);
        rounded (cr, x + 1, y + 3, w, h, 34);
        cr.fill ();
        cr.set_source (chrome (x, x + w));
        rounded (cr, x, y, w, h, 34);
        cr.fill ();
        var mesh = new Cairo.Pattern.linear (0, y + 6, 0, y + h - 6);
        mesh.add_color_stop_rgb (0, 0.16, 0.16, 0.18);
        mesh.add_color_stop_rgb (1, 0.05, 0.05, 0.06);
        cr.set_source (mesh);
        rounded (cr, x + 7, y + 7, w - 14, h - 14, 28);
        cr.fill_preserve ();
        cr.save ();
        cr.clip ();
        // the slats, each a thin chrome bar with a dark gap under it
        for (double sy = y + 12; sy < y + h - 8; sy += 7) {
            cr.set_source (chrome (x + 7, x + w - 7));
            cr.rectangle (x + 7, sy, w - 14, 3.2);
            cr.fill ();
            cr.set_source_rgba (0, 0, 0, 0.35);
            cr.rectangle (x + 7, sy + 3.2, w - 14, 1);
            cr.fill ();
        }
        // the spine down the middle
        cr.set_source (chrome (cx - 5, cx + 5));
        cr.rectangle (cx - 5, y, 10, h);
        cr.fill ();
        cr.restore ();
        // a sheen across the top of the capsule
        var sheen = new Cairo.Pattern.linear (0, y, 0, y + h * 0.45);
        sheen.add_color_stop_rgba (0, 1, 1, 1, 0.30);
        sheen.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.set_source (sheen);
        rounded (cr, x + 3, y + 2, w - 6, h * 0.45, 30);
        cr.fill ();
    }
}
