// SPDX-License-Identifier: GPL-3.0-or-later
// The steps down the installer's left side, hung on a banner: a rod across the top, the cloth below it ending in a
// swallowtail, and the crimson coming down the cloth as the steps are done. While the system is being copied the crimson
// goes on down with it, to the foot when it's installed. It's the cloth of Start's banner, with its folds and its gold
// stitch. The cloth is drawn; the steps on it are real labels, so a screen reader reads them.
namespace Installer {

public class Rail : Gtk.Widget {
    public const string[] STEPS = { "Region", "Disk", "Account", "Review", "Install" };
    const int WIDTH = 216;
    const double ROD_TOP = 26;
    const double CLOTH_X = 26;
    const double CLOTH_TOP = 31;
    const double CLOTH_BOTTOM = 34;
    const double TAIL = 40;
    const double ROW_TOP = 121;
    const double ROW = 48;

    private Gtk.Box rows;
    private Gtk.Label[] labels = {};
    private StepMark[] marks = {};
    private int current = 0;          // 0–4; 5 when it's all done
    private double part = 0;          // how much of the last step is done, 0 to 1
    private double fill;              // how far down the crimson comes, drawn now
    private double fill_from;
    private int64 anim_start = -1;
    private uint tick = 0;

    public Rail () {
        add_css_class ("rail");
        rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        rows.margin_start = 48;
        rows.margin_end = (int) CLOTH_X + 8;   // the labels end inside the cloth, not past its edge
        rows.hexpand = false;
        rows.margin_top = (int) ROW_TOP;
        rows.valign = Gtk.Align.START;
        rows.set_parent (this);
        for (int i = 0; i < STEPS.length; i++) {
            var mark = new StepMark ();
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
        part = 0;
        update_rows ();
        come_down ();
    }

    /// How much of the step being done is done: the crimson goes that far down what's left of the cloth.
    public void set_part (double done) {
        part = done.clamp (0, 1);
        come_down ();
    }

    private void come_down () {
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
            marks[i].show_state (i < current ? StepMark.State.DONE : i == current ? StepMark.State.NOW : StepMark.State.TO_COME);
        }
    }

    // down to the foot of the current step's row; the whole cloth once it's done
    private double target () {
        if (current >= STEPS.length) return 10000;
        double foot = ROW_TOP - CLOTH_TOP + ROW * (current + 1);
        return foot + part * double.max (0, get_height () - CLOTH_BOTTOM - CLOTH_TOP - foot);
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
        if (tick == 0) fill = target ();         // a taller window has more cloth
    }

    public override void snapshot (Gtk.Snapshot s) {
        int w = get_width (), h = get_height ();
        var bounds = Graphene.Rect ();
        bounds.init (0, 0, w, h);
        var cr = s.append_cairo (bounds);
        draw_banner (cr, w, h);
        snapshot_child (rows, s);
    }

    private static void cloth (Cairo.Context cr, double l, double top, double r, double bottom, double inset) {
        double tail = TAIL * (r - l - 2 * inset) / (r - l);
        cr.move_to (l + inset, top + inset);
        cr.line_to (r - inset, top + inset);
        cr.line_to (r - inset, bottom - inset * 1.7);
        cr.line_to ((l + r) / 2, bottom - inset * 1.7 - tail);
        cr.line_to (l + inset, bottom - inset * 1.7);
        cr.close_path ();
    }

    private void draw_banner (Cairo.Context cr, int w, int h) {
        bool plain = Parts.high_contrast (this);
        double l = CLOTH_X, r = w - CLOTH_X, top = CLOTH_TOP, bottom = h - CLOTH_BOTTOM;
        double reach = double.min (fill, bottom - top);
        if (!plain) for (int i = 4; i >= 1; i--) {       // its shadow on the glass
            cr.save ();
            cr.translate (0, i * 2);
            cloth (cr, l - i, top, r + i, bottom, 0);
            Parts.rgb (cr, 0x000000, 0.09);
            cr.fill ();
            cr.restore ();
        }
        // the cloth, with the swallowtail cut out of its foot: graphite to come, crimson as far as the steps have
        cr.save ();
        cloth (cr, l, top, r, bottom, 0);
        cr.clip ();
        Parts.rgb (cr, plain ? 0x000000 : 0x26262B);
        cr.paint ();
        Parts.rgb (cr, 0xC8102E);
        cr.rectangle (l, top, r - l, reach);
        cr.fill ();
        if (!plain) {
            // the folds it hangs in, over both, and the shade under the rod
            var folds = new Cairo.Pattern.linear (l, 0, r, 0);
            Parts.stop (folds, 0, 0x000000, 0.34);
            Parts.stop (folds, 0.10, 0xFFFFFF, 0.05);
            Parts.stop (folds, 0.24, 0x000000, 0.10);
            Parts.stop (folds, 0.42, 0xFFFFFF, 0.13);
            Parts.stop (folds, 0.60, 0x000000, 0.04);
            Parts.stop (folds, 0.76, 0x000000, 0.20);
            Parts.stop (folds, 0.88, 0xFFFFFF, 0.03);
            Parts.stop (folds, 1, 0x000000, 0.42);
            cr.set_source (folds);
            cr.paint ();
            var shade = new Cairo.Pattern.linear (0, top, 0, bottom);
            Parts.stop (shade, 0, 0x000000, 0.42);
            Parts.stop (shade, 0.06, 0x000000, 0);
            Parts.stop (shade, 1, 0x000000, 0.18);
            cr.set_source (shade);
            cr.paint ();
        }
        if (reach < bottom - top) {       // the crimson's leading edge
            Parts.rgb (cr, 0xFFFFFF, plain ? 1 : 0.35);
            cr.rectangle (l, top + reach, r - l, 2);
            cr.fill ();
        }
        // the gold stitch, inside the edge
        cloth (cr, l, top, r, bottom, 7);
        Parts.rgb (cr, 0xFFDCA0, plain ? 1 : 0.5);
        cr.set_line_width (1.2);
        cr.set_dash (new double[] { 5, 4 }, 0);
        cr.stroke ();
        cr.restore ();
        Parts.rgb (cr, 0x5A0010, 0.6);
        star (cr, w / 2.0, top + 50, 21);
        Parts.rgb (cr, 0xFFFFFF);
        star (cr, w / 2.0, top + 48.5, 21);
        if (plain) {
            cloth (cr, l, top, r, bottom, 0.5);
            Parts.rgb (cr, 0xFFFFFF);
            cr.set_line_width (1);
            cr.stroke ();
        }

        // the rod it hangs from, a knob on each end
        double rl = 14, rr = w - 14, rh = 10;
        Parts.rgb (cr, 0x000000, 0.45);
        Parts.rounded (cr, rl, ROD_TOP + 3, rr - rl, rh, rh / 2);
        cr.fill ();
        metal (cr, rl, ROD_TOP, rr - rl, rh, rh / 2);
        metal (cr, rl - 6, ROD_TOP - 2, 14, rh + 4, 6);
        metal (cr, rr - 8, ROD_TOP - 2, 14, rh + 4, 6);
    }

    private static void metal (Cairo.Context cr, double x, double y, double w, double h, double r) {
        var g = new Cairo.Pattern.linear (0, y, 0, y + h);
        Parts.stop (g, 0, 0xA6A8AF);
        Parts.stop (g, 0.35, 0x6A6C73);
        Parts.stop (g, 1, 0x26272B);
        Parts.rounded (cr, x, y, w, h, r);
        cr.set_source (g);
        cr.fill_preserve ();
        Parts.rgb (cr, 0x000000, 0.55);
        cr.set_line_width (1);
        cr.stroke ();
    }

    // a five-pointed star centred on (cx, cy)
    private static void star (Cairo.Context cr, double cx, double cy, double radius) {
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
