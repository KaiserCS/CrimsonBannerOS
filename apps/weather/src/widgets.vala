// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's two drawn widgets: a sky's picture (Glyph, in the text's colour) and a day's range of temperatures
// against the week's.
namespace Weather {

/// A sky's picture, as an image with the conditions as its name for screen readers.
public class GlyphView : Gtk.Widget {
    public Sky sky;
    public bool night;
    public int size;

    public GlyphView (Sky sky, bool night, int size, string words) {
        Object (accessible_role: Gtk.AccessibleRole.IMG);
        this.sky = sky;
        this.night = night;
        this.size = size;
        width_request = size;
        height_request = size;
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.CENTER;
        update_property (Gtk.AccessibleProperty.LABEL, words, -1);
    }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        Graphene.Rect all = { { 0, 0 }, { w, h } };
        var cr = s.append_cairo (all);
        var c = get_color ();
        cr.set_source_rgba (c.red, c.green, c.blue, c.alpha);
        Glyph.draw (cr, sky, night, (w - size) / 2.0, (h - size) / 2.0, size);
    }
}

/// A day's low to high, placed on the week's coldest to warmest: a faint track with the day's part drawn over it.
public class RangeBar : Gtk.Widget {
    private double lo;
    private double hi;
    private double week_lo;
    private double week_hi;

    public RangeBar (double lo, double hi, double week_lo, double week_hi) {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        this.lo = lo; this.hi = hi; this.week_lo = week_lo; this.week_hi = week_hi;
        width_request = 72;
        height_request = 6;
        hexpand = false;
        valign = Gtk.Align.CENTER;
    }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        Graphene.Rect all = { { 0, 0 }, { w, h } };
        var cr = s.append_cairo (all);
        var c = get_color ();
        double r = h / 2.0;
        cr.set_source_rgba (c.red, c.green, c.blue, c.alpha * 0.14);
        pill (cr, 0, w, h, r);
        if (lo.is_nan () || hi.is_nan () || week_lo.is_nan () || week_hi.is_nan ()) return;
        double span = double.max (1, week_hi - week_lo);
        double a = (lo - week_lo) / span * w, b = (hi - week_lo) / span * w;
        if (b - a < h) { double m = (a + b) / 2; a = m - h / 2; b = m + h / 2; }
        cr.set_source_rgba (c.red, c.green, c.blue, c.alpha * 0.72);
        pill (cr, double.max (0, a), double.min (w, b), h, r);
    }

    private static void pill (Cairo.Context cr, double x0, double x1, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x0 + r, r, r, Math.PI / 2, 3 * Math.PI / 2);
        cr.arc (x1 - r, r, r, -Math.PI / 2, Math.PI / 2);
        cr.close_path ();
        cr.fill ();
    }
}

}
