// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's instruments, drawn with cairo (DESIGN.md, "Deck"): the dials (wind, pressure, humidity, UV index and the
// day's light), the rain gauge, and the paper chart of the coming hours. Dials keep their chrome and black faces in
// both themes and the chart its cream paper, as the LCD keeps its glass; high contrast draws them plainly, black with
// white lines. They are pictures of figures written beside them, so screen readers skip the dials and the gauge, and
// read the chart an hour at a time.
namespace Weather {

/// One of the theme's colours by its token's name (crimson-gtk/data/dark.css).
private Gdk.RGBA token (Gtk.Widget w, string name) {
    Gdk.RGBA c;
    if (!w.get_style_context ().lookup_color (name, out c)) c = w.get_color ();
    return c;
}

/// A round instrument: a chrome bezel, a black face, what the instrument puts on it, and a sheen of glass over all.
public abstract class Dial : Gtk.DrawingArea {
    protected bool plain;
    protected Gdk.RGBA accent;
    /// The face's centre and radius, while drawing.
    protected double cx;
    protected double cy;
    protected double r;

    protected Dial () {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        content_width = content_height = 92;
        halign = Gtk.Align.CENTER;
        plain = Crimson.Theme.high_contrast_from_settings ();
        set_draw_func (draw);
    }

    /// The scale, the letters and the needle.
    protected abstract void face (Cairo.Context cr);

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        accent = token (this, "accent");
        double outer = double.min (w, h) / 2.0 - 1;
        cx = w / 2.0; cy = h / 2.0;
        r = plain ? outer : outer * 0.89;
        if (!plain) {
            var bezel = new Cairo.Pattern.linear (0, cy - outer, 0, cy + outer);
            bezel.add_color_stop_rgb (0, 0.92, 0.92, 0.95);
            bezel.add_color_stop_rgb (0.5, 0.45, 0.45, 0.49);
            bezel.add_color_stop_rgb (1, 0.22, 0.22, 0.25);
            cr.set_source (bezel);
            cr.arc (cx, cy, outer, 0, 2 * Math.PI);
            cr.fill ();
        }
        var black = new Cairo.Pattern.radial (cx, cy - r * 0.3, r * 0.1, cx, cy, r);
        black.add_color_stop_rgb (0, 0.13, 0.13, 0.15);
        black.add_color_stop_rgb (1, 0.04, 0.04, 0.05);
        if (plain) cr.set_source_rgb (0, 0, 0); else cr.set_source (black);
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.fill_preserve ();
        cr.set_source_rgba (1, 1, 1, plain ? 1 : 0.12);
        cr.set_line_width (1);
        cr.stroke ();
        face (cr);
        if (plain) return;
        var glass = new Cairo.Pattern.linear (cx - r, cy - r, cx + r * 0.2, cy + r * 0.2);
        glass.add_color_stop_rgba (0, 1, 1, 1, 0.16);
        glass.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.set_source (glass);
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.fill ();
    }

    /// A tick across the rim at an angle (0 to the right, clockwise).
    protected void tick (Cairo.Context cr, double angle, bool major) {
        double from = r * (major ? 0.74 : 0.80), to = r * 0.90;
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_width (major ? 1.8 : 1);
        cr.set_source_rgba (1, 1, 1, major || plain ? 0.9 : 0.55);
        cr.move_to (cx + Math.cos (angle) * from, cy + Math.sin (angle) * from);
        cr.line_to (cx + Math.cos (angle) * to, cy + Math.sin (angle) * to);
        cr.stroke ();
    }

    /// The needle in the accent, with its shadow and the hub over it.
    protected void needle (Cairo.Context cr, double angle, bool arrow = false) {
        cr.save ();
        cr.translate (cx, cy);
        for (int pass = plain ? 1 : 0; pass < 2; pass++) {
            cr.save ();
            if (pass == 0) { cr.translate (0, 2); cr.set_source_rgba (0, 0, 0, 0.45); }
            else if (plain) cr.set_source_rgb (1, 0.84, 0);
            else cr.set_source_rgb (accent.red, accent.green, accent.blue);
            cr.rotate (angle);
            if (arrow) {
                cr.move_to (r * 0.70, 0);
                cr.line_to (r * 0.36, -r * 0.15);
                cr.line_to (r * 0.42, -1.4);
                cr.line_to (-r * 0.50, -1.4);
                cr.line_to (-r * 0.50, 1.4);
                cr.line_to (r * 0.42, 1.4);
                cr.line_to (r * 0.36, r * 0.15);
            } else {
                cr.move_to (-r * 0.20, -2.2);
                cr.line_to (r * 0.80, -0.8);
                cr.line_to (r * 0.80, 0.8);
                cr.line_to (-r * 0.20, 2.2);
            }
            cr.close_path ();
            cr.fill ();
            cr.restore ();
        }
        cr.restore ();
        var hub = new Cairo.Pattern.radial (cx - 1.5, cy - 1.5, 0.5, cx, cy, r * 0.12);
        hub.add_color_stop_rgb (0, 1, 1, 1);
        hub.add_color_stop_rgb (0.6, 0.55, 0.55, 0.59);
        hub.add_color_stop_rgb (1, 0.20, 0.20, 0.23);
        if (plain) cr.set_source_rgb (1, 1, 1); else cr.set_source (hub);
        cr.arc (cx, cy, r * 0.12, 0, 2 * Math.PI);
        cr.fill ();
    }

    /// A word or a letter centred on a point of the face.
    protected void letters (Cairo.Context cr, string text, double x, double y, double size) {
        var layout = create_pango_layout (text);
        var font = new Pango.FontDescription ();
        font.set_weight (Pango.Weight.BOLD);
        font.set_absolute_size (size * Pango.SCALE);
        layout.set_font_description (font);
        int w, h;
        layout.get_pixel_size (out w, out h);
        cr.set_source_rgba (1, 1, 1, plain ? 1 : 0.8);
        cr.move_to (x - w / 2.0, y - h / 2.0);
        Pango.cairo_show_layout (cr, layout);
    }
}

/// A figure on a scale from `min` to `max` over 240 degrees: pressure, humidity, the UV index. No needle while the
/// figure isn't known.
public class ScaleDial : Dial {
    private const double SWEEP = 240.0 * Math.PI / 180.0;
    private const double START = 150.0 * Math.PI / 180.0;
    private double at;
    private double min;
    private double max;
    private int steps;
    private string unit;
    private double warn_from;

    /// `steps`: the long ticks' intervals; `warn_from`: where the scale turns to the warning colour, NaN for nowhere.
    public ScaleDial (double at, double min, double max, int steps, string unit, double warn_from = double.NAN) {
        this.at = at; this.min = min; this.max = max; this.steps = steps; this.unit = unit; this.warn_from = warn_from;
    }

    private double angle (double v) { return START + ((v - min) / (max - min)).clamp (0, 1) * SWEEP; }

    protected override void face (Cairo.Context cr) {
        if (!warn_from.is_nan ()) {
            var c = token (this, "warning");
            cr.set_source_rgb (c.red, c.green, c.blue);
            cr.set_line_width (r * 0.08);
            cr.new_sub_path ();
            cr.arc (cx, cy, r * 0.66, angle (warn_from), angle (max));
            cr.stroke ();
        }
        for (int i = 0; i <= steps * 2; i++) tick (cr, START + SWEEP * i / (steps * 2), i % 2 == 0);
        letters (cr, unit, cx, cy + r * 0.52, r * 0.25);
        if (!at.is_nan ()) needle (cr, angle (at));
    }
}

/// A compass card with an arrow at the point the wind comes from, as a weather vane shows it.
public class WindDial : Dial {
    private double degrees;

    public WindDial (double degrees) { this.degrees = degrees; }

    protected override void face (Cairo.Context cr) {
        for (int i = 0; i < 24; i++) if (i % 6 != 0) tick (cr, i * Math.PI / 12, i % 3 == 0);
        letters (cr, "N", cx, cy - r * 0.78, r * 0.27);
        letters (cr, "E", cx + r * 0.78, cy, r * 0.27);
        letters (cr, "S", cx, cy + r * 0.78, r * 0.27);
        letters (cr, "W", cx - r * 0.78, cy, r * 0.27);
        if (!degrees.is_nan ()) needle (cr, (degrees - 90) * Math.PI / 180, true);
    }
}

/// The day on a 24-hour face, noon at the top and midnight at the foot: the hours of light in the warning's amber,
/// and a hand at the place's own time.
public class DayDial : Dial {
    private double rise;
    private double fall;
    private double time;

    /// Hours since midnight; `rise` and `fall` NaN when the sun doesn't rise or set, or it isn't known.
    public DayDial (double rise, double fall, double time) { this.rise = rise; this.fall = fall; this.time = time; }

    private static double angle (double hour) { return (hour / 24 * 360 + 90) * Math.PI / 180; }

    protected override void face (Cairo.Context cr) {
        if (!rise.is_nan () && !fall.is_nan ()) {
            var c = token (this, "warning");
            cr.new_sub_path ();
            cr.move_to (cx, cy);
            cr.arc (cx, cy, r * 0.68, angle (rise), angle (fall));
            cr.close_path ();
            if (plain) { cr.set_source_rgb (1, 1, 1); cr.set_line_width (1); cr.stroke (); }
            else {
                var light = new Cairo.Pattern.radial (cx, cy, 0, cx, cy, r * 0.68);
                light.add_color_stop_rgba (0, c.red, c.green, c.blue, 0.25);
                light.add_color_stop_rgba (1, c.red, c.green, c.blue, 0.95);
                cr.set_source (light);
                cr.fill ();
            }
        }
        for (int i = 0; i < 24; i++) tick (cr, i * Math.PI / 12, i % 6 == 0);
        needle (cr, angle (time));
    }
}

/// A rain gauge: a glass tube marked every 5 mm up to 25, filled to the day's rain and melted snow.
public class RainGauge : Gtk.DrawingArea {
    private const double FULL = 25;
    private double mm;
    private bool plain;

    public RainGauge (double mm) {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        this.mm = mm;
        content_width = content_height = 92;
        halign = Gtk.Align.CENTER;
        plain = Crimson.Theme.high_contrast_from_settings ();
        set_draw_func (draw);
    }

    private static void tube (Cairo.Context cr, double x, double y, double w, double h) {
        double k = w / 2;
        cr.new_sub_path ();
        cr.arc (x + k, y + h - k, k, 0, Math.PI);
        cr.line_to (x, y);
        cr.line_to (x + w, y);
        cr.close_path ();
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        var ink = get_color ();
        var water = token (this, "tag_blue");
        double tw = 26, th = h - 12, x = w / 2.0 - tw / 2 - 6, y = 6;
        double foot = y + th - 4, top = y + 10;
        // the glass
        tube (cr, x, y, tw, th);
        cr.set_source_rgba (0, 0, 0, plain ? 1 : ink.red > 0.5 ? 0.28 : 0.08);
        cr.fill ();
        // the water: a little shows for any rain at all
        if (!mm.is_nan () && mm > 0) {
            double level = foot - double.max (4, (foot - top) * (mm / FULL).clamp (0, 1));
            cr.save ();
            tube (cr, x + 3, y, tw - 6, th - 3);
            cr.clip ();
            cr.rectangle (x, level, tw, foot + 4 - level);
            if (plain) cr.set_source_rgb (1, 1, 1);
            else {
                var fill = new Cairo.Pattern.linear (x, 0, x + tw, 0);
                fill.add_color_stop_rgb (0, water.red * 0.7, water.green * 0.7, water.blue * 0.7);
                fill.add_color_stop_rgb (0.35, water.red + (1 - water.red) * 0.35, water.green + (1 - water.green) * 0.35, water.blue + (1 - water.blue) * 0.35);
                fill.add_color_stop_rgb (1, water.red * 0.7, water.green * 0.7, water.blue * 0.7);
                cr.set_source (fill);
            }
            cr.fill ();
            cr.restore ();
        }
        // its walls and a line of light down them
        tube (cr, x + 0.5, y + 0.5, tw - 1, th - 1);
        cr.set_source_rgba (ink.red, ink.green, ink.blue, plain ? 1 : 0.55);
        cr.set_line_width (1);
        cr.stroke ();
        if (!plain) {
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_line_width (2.5);
            cr.set_source_rgba (1, 1, 1, 0.45);
            cr.move_to (x + 6.5, y + 6);
            cr.line_to (x + 6.5, y + th - 16);
            cr.stroke ();
        }
        // the marks
        cr.set_line_cap (Cairo.LineCap.BUTT);
        cr.set_line_width (1);
        cr.set_source_rgba (ink.red, ink.green, ink.blue, plain ? 1 : 0.7);
        for (int i = 0; i <= 5; i++) {
            double my = Math.floor (foot - (foot - top) * i / 5) + 0.5;
            cr.move_to (x + tw + 4, my);
            cr.line_to (x + tw + (i % 5 == 0 ? 14 : 9), my);
            cr.stroke ();
        }
    }
}

/// The coming hours on a recorder's chart paper: each hour's time and sky, the temperature as a line in the accent's
/// ink with its figure over each point, and the chance of rain or snow as blue bars along the foot. The hour being
/// lived is washed in the accent, the night's hours shaded.
/// A widget of its own rather than a Gtk.Box, which can't take the keyboard focus.
public class HourChart : Gtk.Widget {
    private const int COLUMN = 35;
    private const int HEIGHT = 196;
    private const double LINE_TOP = 76;
    private const double LINE_FOOT = 128;
    private const double RAIN_TOP = 142;
    private const double RAIN_FOOT = 174;

    private GenericArray<Hour> hours;
    private Units units;
    private string[] when = {};
    private int current = -1;
    private bool plain;

    public HourChart (Forecast f, GenericArray<Hour> hours, int64 now, Units units, bool h24) {
        Object (accessible_role: Gtk.AccessibleRole.LIST);
        var columns = new Gtk.BoxLayout (Gtk.Orientation.HORIZONTAL);
        columns.homogeneous = true;
        layout_manager = columns;
        this.hours = hours;
        this.units = units;
        plain = Crimson.Theme.high_contrast_from_settings ();
        add_css_class ("weather-chart");
        height_request = HEIGHT;
        update_property (Gtk.AccessibleProperty.LABEL, "Next %d hours".printf (hours.length), -1);
        for (int i = 0; i < hours.length; i++) {
            var h = hours[i];
            if (h.time <= now && now < h.time + 3600) current = i;
            when += i == current ? "Now" : Clock.hour (f.local (h.time), h24);
            // the hour itself, empty: the chart draws it, and this names it for screen readers and the pointer
            var cell = (Gtk.Widget) Object.new (typeof (Gtk.Box), "accessible-role", Gtk.AccessibleRole.LIST_ITEM);
            cell.width_request = COLUMN;
            cell.hexpand = true;
            var words = "%s: %s, %s".printf (when[i], units.temperature (h.temperature), Conditions.words (h.code));
            if (!h.rain_chance.is_nan ()) words += ", %s chance of rain or snow".printf (Units.percent (h.rain_chance));
            cell.update_property (Gtk.AccessibleProperty.LABEL, words, -1);
            cell.tooltip_text = words;
            cell.set_parent (this);
        }
    }

    public override void dispose () {
        Gtk.Widget? c;
        while ((c = get_first_child ()) != null) c.unparent ();
        base.dispose ();
    }

    private void write (Cairo.Context cr, string text, double x, double y, double size, bool bold) {
        var layout = create_pango_layout (text);
        var font = new Pango.FontDescription ();
        font.set_weight (bold ? Pango.Weight.BOLD : Pango.Weight.NORMAL);
        font.set_absolute_size (size * Pango.SCALE);
        layout.set_font_description (font);
        int w, h;
        layout.get_pixel_size (out w, out h);
        cr.move_to (x - w / 2.0, y - h / 2.0);
        Pango.cairo_show_layout (cr, layout);
    }

    public override void snapshot (Gtk.Snapshot s) {
        double w = get_width (), col = w / hours.length;
        Graphene.Rect all = { { 0, 0 }, { (float) w, get_height () } };
        var cr = s.append_cairo (all);
        var ink = get_color ();         // the paper's own ink (.weather-chart)
        var accent = token (this, "accent");
        var water = token (this, "tag_blue");

        // the night and the hour being lived, behind everything
        for (int i = 0; i < hours.length; i++) {
            if (plain) {
                if (i != current) continue;
                cr.set_source_rgb (1, 0.84, 0);
                cr.set_line_width (2);
                cr.rectangle (i * col + 2, 2, col - 4, HEIGHT - 4);
                cr.stroke ();
                continue;
            }
            if (i != current && hours[i].is_day) continue;
            if (i == current) cr.set_source_rgba (accent.red, accent.green, accent.blue, 0.13);
            else cr.set_source_rgba (ink.red, ink.green, ink.blue, 0.06);
            cr.rectangle (i * col, 0, col, HEIGHT);
            cr.fill ();
        }
        // the paper's ruling
        cr.set_line_width (1);
        cr.set_source_rgba (water.red, water.green, water.blue, plain ? 0 : 0.28);
        for (int i = 1; i < hours.length; i++) {
            double x = Math.floor (i * col) + 0.5;
            cr.move_to (x, 52);
            cr.line_to (x, RAIN_FOOT);
        }
        for (double y = 52; y <= RAIN_FOOT; y += (RAIN_FOOT - 52) / 8) {
            cr.move_to (0, Math.floor (y) + 0.5);
            cr.line_to (w, Math.floor (y) + 0.5);
        }
        cr.stroke ();

        double lo = double.NAN, hi = double.NAN;
        for (int i = 0; i < hours.length; i++) {
            var t = hours[i].temperature;
            if (t.is_nan ()) continue;
            if (lo.is_nan () || t < lo) lo = t;
            if (hi.is_nan () || t > hi) hi = t;
        }
        // at least six degrees from foot to top, so a still day draws a nearly level line
        double middle = (lo + hi) / 2, span = double.max (6, hi - lo);

        // the rain: a bar for each hour's chance
        for (int i = 0; i < hours.length; i++) {
            var p = hours[i].rain_chance;
            if (p.is_nan () || p < 1) continue;
            double bar = (RAIN_FOOT - RAIN_TOP) * (p / 100).clamp (0, 1);
            if (plain) cr.set_source_rgb (1, 1, 1); else cr.set_source_rgba (water.red, water.green, water.blue, 0.75);
            cr.rectangle (i * col + col * 0.24, RAIN_FOOT - bar, col * 0.52, bar);
            cr.fill ();
        }

        // the temperature's line, broken where an hour has none
        cr.set_line_width (2.2);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        if (plain) cr.set_source_rgb (1, 1, 1); else cr.set_source_rgb (accent.red * 0.9, accent.green * 0.9, accent.blue * 0.9);
        bool down = false;
        double px = 0, py = 0;
        for (int i = 0; i < hours.length; i++) {
            var t = hours[i].temperature;
            if (t.is_nan ()) { down = false; continue; }
            double x = (i + 0.5) * col, y = height_of (t, middle, span);
            if (down) cr.curve_to (px + col / 2, py, x - col / 2, y, x, y); else cr.move_to (x, y);
            px = x; py = y;
            down = true;
        }
        cr.stroke ();

        for (int i = 0; i < hours.length; i++) {
            var h = hours[i];
            double x = (i + 0.5) * col;
            if (!h.temperature.is_nan ()) {
                double y = height_of (h.temperature, middle, span);
                if (plain) cr.set_source_rgb (1, 1, 1); else cr.set_source_rgb (accent.red * 0.9, accent.green * 0.9, accent.blue * 0.9);
                cr.new_sub_path ();
                cr.arc (x, y, i == current ? 4 : 2.6, 0, 2 * Math.PI);
                cr.fill ();
                cr.set_source_rgba (ink.red, ink.green, ink.blue, 1);
                write (cr, units.temperature (h.temperature), x + 1.5, y - 13, 12.5, true);
            }
            cr.set_source_rgba (ink.red, ink.green, ink.blue, plain || i == current ? 1 : 0.8);
            write (cr, when[i], x, 14, 10.5, i == current);
            Glyph.draw (cr, Conditions.sky (h.code), !h.is_day, x - 11, 25, 22);
            if (!h.rain_chance.is_nan () && h.rain_chance >= 10) write (cr, Units.percent (h.rain_chance), x, 185, 10.5, false);
        }
        base.snapshot (s);
    }

    private static double height_of (double t, double middle, double span) {
        return (LINE_TOP + LINE_FOOT) / 2 - (t - middle) / span * (LINE_FOOT - LINE_TOP);
    }
}

}
