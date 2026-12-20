// SPDX-License-Identifier: GPL-3.0-or-later
// A dial gauge, drawn with Cairo: Task Manager's processor and memory, Disks' fill. Skeuomorphic on purpose
// (DESIGN.md, "Deck keys"): a chrome bezel round a black face, white ticks, the last stretch of the scale in the
// warning colour, and a needle in the accent. Like the LCD's glass, it is the same in both themes. It is a picture
// only: the figure under it says the same in words, so screen readers skip it; high contrast draws it plainly.

/// A dial from 0 to 1 over a 240° sweep, with a needle at `fraction` and a short name on the face.
public class Gauge : Gtk.DrawingArea {
    /// Where the needle points, 0 to 1.
    public double fraction { get; set; }
    /// A word or two on the face, in capitals (CPU, MEMORY).
    public string face_label { get; set; default = ""; }
    /// Where the scale turns to the warning colour, 0 to 1.
    public double warn_from { get; set; default = 0.85; }

    private Gdk.RGBA accent;

    private const double SWEEP = 240.0 * Math.PI / 180.0;
    private const double START = (90.0 + 60.0) * Math.PI / 180.0;   // the scale starts at the lower left

    public Gauge (string face_label, int size = 120) {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION, face_label: face_label);
        content_width = size;
        content_height = size;
        halign = Gtk.Align.CENTER;
        Crimson.Mode mode;
        string a;
        Crimson.Theme.from_settings (out mode, out a);
        if (!accent.parse (a)) accent.parse (Crimson.Theme.DEFAULT_ACCENT);
        set_draw_func (draw);
        notify["fraction"].connect (() => queue_draw ());
        notify["face-label"].connect (() => queue_draw ());
    }

    private static double angle_at (double f) { return START + f.clamp (0, 1) * SWEEP; }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var root = get_root () as Gtk.Widget;
        paint (cr, width, height, fraction, warn_from, face_label, accent,
               root != null && root.has_css_class ("high-contrast"));
    }

    /// Also used inside Start's smaller instrument panels, without a separate widget.
    public static void paint (Cairo.Context cr, int width, int height, double fraction, double warn_from,
                              string face_label, Gdk.RGBA accent, bool plain) {
        double r = double.min (width, height) / 2.0 - 1;
        double cx = width / 2.0, cy = height / 2.0;

        // the bezel: a chrome ring, light from above
        if (!plain) {
            var bezel = new Cairo.Pattern.linear (0, cy - r, 0, cy + r);
            bezel.add_color_stop_rgb (0, 0.92, 0.92, 0.95);
            bezel.add_color_stop_rgb (0.5, 0.45, 0.45, 0.49);
            bezel.add_color_stop_rgb (1, 0.22, 0.22, 0.25);
            cr.set_source (bezel);
            cr.arc (cx, cy, r, 0, 2 * Math.PI);
            cr.fill ();
        }
        // the face
        double fr = plain ? r : r * 0.88;
        var face = new Cairo.Pattern.radial (cx, cy - fr * 0.3, fr * 0.1, cx, cy, fr);
        face.add_color_stop_rgb (0, 0.13, 0.13, 0.15);
        face.add_color_stop_rgb (1, 0.04, 0.04, 0.05);
        if (plain) cr.set_source_rgb (0, 0, 0); else cr.set_source (face);
        cr.arc (cx, cy, fr, 0, 2 * Math.PI);
        cr.fill_preserve ();
        cr.set_source_rgba (1, 1, 1, plain ? 1 : 0.12);
        cr.set_line_width (1);
        cr.stroke ();

        // the warning stretch of the scale, as a band inside the ticks
        cr.set_line_width (fr * 0.07);
        cr.set_source_rgba (0.85, 0.60, 0.12, plain ? 1 : 0.9);
        cr.arc (cx, cy, fr * 0.80, angle_at (warn_from), angle_at (1));
        cr.stroke ();

        // the ticks: ten long, with short ones between
        cr.set_line_cap (Cairo.LineCap.ROUND);
        for (int i = 0; i <= 20; i++) {
            double a = angle_at (i / 20.0);
            bool major = i % 2 == 0;
            double r0 = fr * (major ? 0.70 : 0.76), r1 = fr * 0.86;
            cr.set_line_width (major ? 2 : 1);
            cr.set_source_rgba (1, 1, 1, major ? 0.9 : 0.55);
            cr.move_to (cx + Math.cos (a) * r0, cy + Math.sin (a) * r0);
            cr.line_to (cx + Math.cos (a) * r1, cy + Math.sin (a) * r1);
            cr.stroke ();
        }

        // the name on the face, under the hub
        var layout = Pango.cairo_create_layout (cr);
        var font = new Pango.FontDescription ();
        font.set_family ("Noto Sans");
        font.set_weight (Pango.Weight.BOLD);
        font.set_absolute_size (fr * 0.15 * Pango.SCALE);
        layout.set_font_description (font);
        layout.set_text (face_label, -1);
        int tw, th;
        layout.get_pixel_size (out tw, out th);
        cr.set_source_rgba (1, 1, 1, 0.6);
        cr.move_to (cx - tw / 2.0, cy + fr * 0.36);
        Pango.cairo_show_layout (cr, layout);

        // the needle, in the accent, with a short tail, and the hub over it
        double na = angle_at (fraction);
        cr.save ();
        cr.translate (cx, cy);
        cr.rotate (na);
        if (!plain) {
            cr.set_source_rgba (0, 0, 0, 0.45);
            cr.move_to (-fr * 0.16, 2.5); cr.line_to (fr * 0.78, 1.5); cr.line_to (fr * 0.78, 3.5); cr.line_to (-fr * 0.16, 5.5);
            cr.close_path ();
            cr.fill ();
        }
        if (plain) cr.set_source_rgb (1, 0.84, 0); else cr.set_source_rgb (accent.red, accent.green, accent.blue);
        cr.move_to (-fr * 0.18, -2.4); cr.line_to (fr * 0.80, -0.8); cr.line_to (fr * 0.80, 0.8); cr.line_to (-fr * 0.18, 2.4);
        cr.close_path ();
        cr.fill ();
        cr.restore ();
        var hub = new Cairo.Pattern.radial (cx - 2, cy - 2, 0.5, cx, cy, fr * 0.11);
        hub.add_color_stop_rgb (0, 1, 1, 1);
        hub.add_color_stop_rgb (0.6, 0.55, 0.55, 0.59);
        hub.add_color_stop_rgb (1, 0.20, 0.20, 0.23);
        if (plain) cr.set_source_rgb (1, 1, 1); else cr.set_source (hub);
        cr.arc (cx, cy, fr * 0.11, 0, 2 * Math.PI);
        cr.fill ();

        // the glass over the face
        if (!plain) {
            var glass = new Cairo.Pattern.linear (cx - fr, cy - fr, cx + fr * 0.2, cy + fr * 0.2);
            glass.add_color_stop_rgba (0, 1, 1, 1, 0.16);
            glass.add_color_stop_rgba (1, 1, 1, 1, 0);
            cr.set_source (glass);
            cr.arc (cx, cy, fr, 0, 2 * Math.PI);
            cr.fill ();
        }
    }
}
