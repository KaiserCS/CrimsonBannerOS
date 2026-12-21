// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's small drawn widgets: a sky's picture (Glyph, in the text's colour, or painted on a small pane) and a
// day's range of temperatures against the week's.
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

/// A small pane of a sky: its painted picture on its own colours (skyart.vala), for a place in the sidebar and a day of
/// the week. In high contrast, or for a sky without colours, its line icon.
public Gtk.Widget sky_pane (int code, bool night, string words) {
    var colours = Conditions.sky_class (code, night);
    if (colours == "" || Crimson.Theme.high_contrast_from_settings ()) {
        var g = new GlyphView (Conditions.sky (code), night, 24, words);
        g.width_request = 40;
        return g;
    }
    var pane = (Gtk.Box) Object.new (typeof (Gtk.Box), "accessible-role", Gtk.AccessibleRole.IMG);
    pane.add_css_class ("sky-small");
    pane.add_css_class (colours);
    pane.overflow = Gtk.Overflow.HIDDEN;
    pane.hexpand = false;       // (its picture expands inside it)
    pane.halign = Gtk.Align.CENTER;
    pane.valign = Gtk.Align.CENTER;
    var art = new SkyArt (code, night, 24);
    art.hexpand = true;
    pane.append (art);
    pane.update_property (Gtk.AccessibleProperty.LABEL, words, -1);
    return pane;
}

/// A day's low to high, placed on the week's coldest to warmest: a sunk tube, the day's part
/// filled in the text's colour with a highlight along it, as mercury in a thermometer.
public class RangeBar : Gtk.Widget {
    private double lo;
    private double hi;
    private double week_lo;
    private double week_hi;

    public RangeBar (double lo, double hi, double week_lo, double week_hi) {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        this.lo = lo; this.hi = hi; this.week_lo = week_lo; this.week_hi = week_hi;
        width_request = 72;
        height_request = 8;
        hexpand = true;
        valign = Gtk.Align.CENTER;
    }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        Graphene.Rect all = { { 0, 0 }, { w, h } };
        var cr = s.append_cairo (all);
        var c = get_color ();
        double r = h / 2.0;
        bool plain = Crimson.Theme.high_contrast_from_settings ();
        if (plain) cr.set_source_rgba (1, 1, 1, 0.35);
        else {
            var groove = new Cairo.Pattern.linear (0, 0, 0, h);
            groove.add_color_stop_rgba (0, 0, 0, 0, 0.42);
            groove.add_color_stop_rgba (1, c.red, c.green, c.blue, 0.14);
            cr.set_source (groove);
        }
        pill (cr, 0, w, h, r);
        if (lo.is_nan () || hi.is_nan () || week_lo.is_nan () || week_hi.is_nan ()) return;
        double span = double.max (1, week_hi - week_lo);
        double a = (lo - week_lo) / span * w, b = (hi - week_lo) / span * w;
        if (b - a < h) { double m = (a + b) / 2; a = m - h / 2; b = m + h / 2; }
        cr.set_source_rgba (c.red, c.green, c.blue, c.alpha * (plain ? 1 : 0.78));
        pill (cr, double.max (0, a), double.min (w, b), h, r);
        if (plain) return;
        var shine = new Cairo.Pattern.linear (0, 0, 0, h);
        shine.add_color_stop_rgba (0, 1, 1, 1, 0.45);
        shine.add_color_stop_rgba (0.5, 1, 1, 1, 0);
        shine.add_color_stop_rgba (1, 0, 0, 0, 0.35);
        cr.set_source (shine);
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
