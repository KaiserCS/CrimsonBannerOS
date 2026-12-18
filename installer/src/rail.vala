// SPDX-License-Identifier: GPL-3.0-or-later
// The steps down the installer's left side, hung on a banner: a rod across the top, the cloth below it ending in a
// swallowtail, and the crimson coming down the cloth as the steps are done. The cloth is drawn; the steps on it are
// real labels, so a screen reader reads them.
namespace Installer {

public class Rail : Gtk.Widget {
    public const string[] STEPS = { "Language and region", "Disk", "Your account", "Review", "Install" };
    const int WIDTH = 276;          // wide enough that "Language and region" in bold stays on the cloth
    const double ROD_TOP = 26;
    const double CLOTH_X = 30;
    const double CLOTH_TOP = 31;
    const double CLOTH_BOTTOM = 34;
    const double TAIL = 40;
    const double ROW_TOP = 121;
    const double ROW = 48;

    private Gtk.Box rows;
    private Gtk.Label[] labels = {};
    private Gtk.DrawingArea[] marks = {};
    private int current = 0;          // 0–4; 5 when it's all done
    private double fill;              // how far down the crimson comes, drawn now
    private double fill_from;
    private int64 anim_start = -1;
    private uint tick = 0;

    public Rail () {
        add_css_class ("rail");
        rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        rows.margin_start = 46;
        rows.margin_end = (int) CLOTH_X + 8;   // the labels end inside the cloth, not past its edge
        rows.hexpand = false;
        rows.margin_top = (int) ROW_TOP;
        rows.valign = Gtk.Align.START;
        rows.set_parent (this);
        for (int i = 0; i < STEPS.length; i++) {
            int n = i;
            var mark = new Gtk.DrawingArea ();
            mark.set_size_request (14, 14);
            mark.valign = Gtk.Align.CENTER;
            mark.set_draw_func ((a, cr, w, h) => draw_mark (cr, n));
            var l = new Gtk.Label (STEPS[i]);
            l.xalign = 0;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.add_css_class ("rail-step");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.height_request = (int) ROW;
            row.append (mark);
            row.append (l);
            rows.append (row);
            labels += l;
            marks += mark;
        }
        update_rows ();
        fill = target ();
        update_property (Gtk.AccessibleProperty.LABEL, "Steps", -1);
    }

    ~Rail () {
        rows.unparent ();
    }

    /// Which step is being done: 0 to 4, or 5 when the system is installed.
    public void set_current (int step) {
        if (step == current) return;
        current = step;
        update_rows ();
        var animate = Gtk.Settings.get_default () != null && Gtk.Settings.get_default ().gtk_enable_animations && get_mapped ();
        if (!animate) { fill = target (); queue_draw (); return; }
        fill_from = fill;
        anim_start = -1;
        if (tick == 0) tick = add_tick_callback (step_fill);
    }

    public int get_current () { return current; }

    private void update_rows () {
        for (int i = 0; i < labels.length; i++) {
            labels[i].remove_css_class ("done");
            labels[i].remove_css_class ("current");
            if (i < current) labels[i].add_css_class ("done");
            else if (i == current) labels[i].add_css_class ("current");
            labels[i].tooltip_text = i < current ? "Done" : i == current ? "This step" : null;
            marks[i].queue_draw ();
        }
    }

    // down to the foot of the current step's row; the whole cloth once it's done
    private double target () {
        if (current >= STEPS.length) return 10000;
        return ROW_TOP - CLOTH_TOP + ROW * (current + 1);
    }

    private bool step_fill (Gtk.Widget w, Gdk.FrameClock clock) {
        var now = clock.get_frame_time ();
        if (anim_start < 0) anim_start = now;
        double t = double.min (1, (now - anim_start) / 450000.0);
        double e = 1 - Math.pow (1 - t, 3);   // ease out
        var to = double.min (target (), get_height ());
        var from = double.min (fill_from, get_height ());
        fill = from + (to - from) * e;
        queue_draw ();
        if (t >= 1) { fill = target (); tick = 0; return Source.REMOVE; }
        return Source.CONTINUE;
    }

    private void draw_mark (Cairo.Context cr, int i) {
        if (i < current) {
            cr.set_source_rgb (1, 1, 1);
            cr.set_line_width (2);
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            cr.move_to (2.6, 7.4);
            cr.line_to (5.2, 10);
            cr.line_to (11.4, 3.9);
            cr.stroke ();
        } else if (i == current) {
            cr.set_source_rgb (1, 1, 1);
            cr.arc (7, 7, 4, 0, 2 * Math.PI);
            cr.fill ();
        } else {
            cr.set_source_rgb (0x6E / 255.0, 0x71 / 255.0, 0x78 / 255.0);
            cr.set_line_width (1);
            cr.arc (7, 7, 3, 0, 2 * Math.PI);
            cr.stroke ();
        }
    }

    // always WIDTH across, whatever its labels would like
    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum_baseline = natural_baseline = -1;
        if (orientation == Gtk.Orientation.HORIZONTAL) { minimum = natural = WIDTH; return; }
        int m, n, mb, nb;
        rows.measure (orientation, WIDTH, out m, out n, out mb, out nb);
        minimum = m + 120;
        natural = n + 120;
    }

    public override void size_allocate (int width, int height, int baseline) {
        int m, n, mb, nb;
        rows.measure (Gtk.Orientation.VERTICAL, width, out m, out n, out mb, out nb);
        rows.allocate (width, n, -1, null);
    }

    public override void snapshot (Gtk.Snapshot s) {
        int w = get_width (), h = get_height ();
        var bounds = Graphene.Rect ();
        bounds.init (0, 0, w, h);
        var cr = s.append_cairo (bounds);
        draw_banner (cr, w, h);
        snapshot_child (rows, s);
    }

    private void draw_banner (Cairo.Context cr, int w, int h) {
        // the backdrop, and its edge
        var bg = new Cairo.Pattern.linear (0, 0, 0, h);
        bg.add_color_stop_rgb (0, 0x14 / 255.0, 0x14 / 255.0, 0x16 / 255.0);
        bg.add_color_stop_rgb (1, 0x09 / 255.0, 0x09 / 255.0, 0x0A / 255.0);
        cr.set_source (bg);
        cr.paint ();
        cr.set_source_rgba (1, 1, 1, 0.06);
        cr.rectangle (w - 1, 0, 1, h);
        cr.fill ();

        // the cloth, with the swallowtail cut out of its foot
        double l = CLOTH_X, r = w - CLOTH_X, top = CLOTH_TOP, bottom = h - CLOTH_BOTTOM;
        cr.save ();
        cr.move_to (l, top);
        cr.line_to (r, top);
        cr.line_to (r, bottom);
        cr.line_to ((l + r) / 2, bottom - TAIL);
        cr.line_to (l, bottom);
        cr.close_path ();
        cr.clip ();
        cr.set_source_rgb (0x1D / 255.0, 0x1D / 255.0, 0x21 / 255.0);
        cr.paint ();
        double reach = double.min (fill, bottom - top);
        var red = new Cairo.Pattern.linear (l, 0, r, 0);
        red.add_color_stop_rgb (0, 0xD4 / 255.0, 0x23 / 255.0, 0x40 / 255.0);
        red.add_color_stop_rgb (0.55, 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0);
        red.add_color_stop_rgb (1, 0x8E / 255.0, 0x0C / 255.0, 0x21 / 255.0);
        cr.set_source (red);
        cr.rectangle (l, top, r - l, reach);
        cr.fill ();
        if (current < STEPS.length) {     // the crimson's leading edge
            cr.set_source_rgba (1, 1, 1, 0.35);
            cr.rectangle (l, top + reach, r - l, 2);
            cr.fill ();
        }
        draw_star (cr, w / 2.0, top + 30 + 19, 20);
        cr.restore ();

        // the rod it hangs from
        double rl = 14, rr = w - 14, rh = 10, rad = 5;
        cr.save ();
        cr.set_source_rgba (0, 0, 0, 0.45);
        rounded (cr, rl, ROD_TOP + 2, rr - rl, rh, rad);
        cr.fill ();
        var rod = new Cairo.Pattern.linear (0, ROD_TOP, 0, ROD_TOP + rh);
        rod.add_color_stop_rgb (0, 0x4A / 255.0, 0x4B / 255.0, 0x50 / 255.0);
        rod.add_color_stop_rgb (1, 0x23 / 255.0, 0x23 / 255.0, 0x27 / 255.0);
        cr.set_source (rod);
        rounded (cr, rl, ROD_TOP, rr - rl, rh, rad);
        cr.fill ();
        cr.restore ();
    }

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    // a five-pointed star, white, centred on (cx, cy)
    private static void draw_star (Cairo.Context cr, double cx, double cy, double radius) {
        cr.set_source_rgb (1, 1, 1);
        for (int i = 0; i < 10; i++) {
            double a = -Math.PI / 2 + i * Math.PI / 5;
            double rr = i % 2 == 0 ? radius : radius * 0.4;
            double x = cx + rr * Math.cos (a), y = cy + 2 + rr * Math.sin (a);
            if (i == 0) cr.move_to (x, y); else cr.line_to (x, y);
        }
        cr.close_path ();
        cr.fill ();
    }
}

}
