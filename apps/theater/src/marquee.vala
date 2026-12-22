// SPDX-License-Identifier: GPL-3.0-or-later
// The marquee over the door: a box of milk glass lit from behind, with black letters set along its rails and a line of
// coloured ones under them. It names whatever is chosen, so the tiles under it can be pictures. The letters are cut
// from clear plates, as a cinema's are, so they're capitals; what's read out is the title as it's written.
namespace Theater {

public class Marquee : Gtk.Widget {
    private string title = "";
    private string line = "";
    private string detail = "";
    /// How brightly it's lit, 0 to 1: it goes out as a film begins.
    public double light { get; set; default = 1; }
    private Gdk.RGBA ink = { 0.62f, 0.05f, 0.14f, 1 };

    private const int HEIGHT = 236;
    private const int FRAME = 9;

    construct {
        add_css_class ("marquee");
        overflow = Gtk.Overflow.HIDDEN;
        notify["light"].connect (queue_draw);
        accessible_role = Gtk.AccessibleRole.STATUS;
    }

    public void show_words (string title, string line, string detail) {
        if (title == this.title && line == this.line && detail == this.detail) return;
        this.title = title;
        this.line = line;
        this.detail = detail;
        update_property (Gtk.AccessibleProperty.LABEL, string.joinv (". ", { title, line, detail }), -1);
        queue_draw ();
    }

    /// The accent, deepened so its letters read on lit glass.
    public void set_ink (string accent) {
        var c = Gdk.RGBA ();
        if (!c.parse (accent)) return;
        // lit glass is about 0.8 of white's luminance: 0.12 against it is 5:1
        while (Crimson.Theme.luminance (c.red, c.green, c.blue) > 0.12) { c.red *= 0.95f; c.green *= 0.95f; c.blue *= 0.95f; }
        ink = c;
        queue_draw ();
    }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = o == Gtk.Orientation.VERTICAL ? u (HEIGHT) : u (400);
        nat = min;
        min_base = nat_base = -1;
    }

    private bool plain () { return get_root () is Gtk.Widget && ((Gtk.Widget) get_root ()).has_css_class ("high-contrast"); }

    public override void snapshot (Gtk.Snapshot snap) {
        int w = get_width (), h = get_height ();
        if (w < 40 || h < 40) return;
        var area = Graphene.Rect ().init (0, 0, w, h);
        var cr = snap.append_cairo (area);
        double k = Look.factor, f = FRAME * k;
        bool contrast = plain ();
        double gx = f, gy = f, gw = w - 2 * f, gh = h - 2 * f;
        if (contrast) {
            cr.set_source_rgb (0, 0, 0);
            cr.paint ();
        } else {
            case_round (cr, w, h, k);
            glass (cr, gx, gy, gw, gh, k);
        }

        // the letters: the title on the upper rail, or over two in smaller ones; the lines under it along the foot
        double margin = 34 * k, room = gw - 2 * margin, foot = gy + gh - 22 * k;
        bool under = line != "" || detail != "";
        string[] rows = { title };
        double size = 118 * k;
        double wide = measure_letters (cr, title, size, k);
        if (wide > room) {
            size = double.max (size * room / wide, 84 * k);
            if (measure_letters (cr, title, size, k) > room) {
                size = 62 * k;
                rows = in_two (cr, title, size, k, room);
            }
        }
        double cap = size * 0.714, gap = 17 * k;       // Noto Sans' capitals
        double block = rows.length * cap + (rows.length - 1) * gap;
        double top = gy + 20 * k, space = (under ? foot - 44 * k : foot) - top;
        double y = top + (space - block) / 2 + cap;
        foreach (var r in rows) {
            if (!contrast) rail (cr, gx, y + 5 * k, gw, k);
            letters (cr, r, gx + margin, y, size, k, contrast, false);
            y += cap + gap;
        }
        if (under) {
            if (!contrast) rail (cr, gx, foot + 4 * k, gw, k);
            double x = gx + margin;
            if (line != "") x += letters (cr, cut (cr, line, 36 * k, k, room), x, foot, 36 * k, k, contrast, true) + 34 * k;
            if (detail != "") letters (cr, cut (cr, detail, 36 * k, k, room - (x - gx - margin)), x, foot, 36 * k, k, contrast, false);
        }
        if (contrast) {
            cr.set_source_rgb (1, 1, 1);
            cr.set_line_width (2);
            cr.rectangle (1, 1, w - 2, h - 2);
            cr.stroke ();
        } else if (light < 1) {
            cr.rectangle (gx, gy, gw, gh);
            cr.set_source_rgba (0.02, 0.02, 0.03, (1 - light) * 0.94);
            cr.fill ();
        }
    }

    /// The case: dark metal, lit along the top.
    private void case_round (Cairo.Context cr, double w, double h, double k) {
        var metal = new Cairo.Pattern.linear (0, 0, 0, h);
        metal.add_color_stop_rgb (0, 0.27, 0.27, 0.30);
        metal.add_color_stop_rgb (0.06, 0.15, 0.15, 0.17);
        metal.add_color_stop_rgb (1, 0.07, 0.07, 0.08);
        cr.set_source (metal);
        cr.paint ();
        cr.set_source_rgba (1, 1, 1, 0.28);
        cr.rectangle (0, 0, w, k);
        cr.fill ();
    }

    /// Milk glass over three tubes: brightest before each, falling off to the corners.
    private void glass (Cairo.Context cr, double x, double y, double w, double h, double k) {
        cr.save ();
        cr.rectangle (x, y, w, h);
        cr.clip ();
        cr.set_source_rgb (0.875, 0.878, 0.842);
        cr.paint ();
        for (int i = 0; i < 3; i++) {
            double ty = y + h * (0.2 + 0.3 * i);
            var tube = new Cairo.Pattern.linear (0, ty - h * 0.24, 0, ty + h * 0.24);
            tube.add_color_stop_rgba (0, 1, 1, 0.975, 0);
            tube.add_color_stop_rgba (0.5, 1, 1, 0.975, 0.66);
            tube.add_color_stop_rgba (1, 1, 1, 0.975, 0);
            cr.set_source (tube);
            cr.paint ();
        }
        foreach (bool right in new bool[] { false, true }) {
            double e = right ? x + w : x;
            var end = new Cairo.Pattern.linear (e, 0, right ? e - w * 0.09 : e + w * 0.09, 0);
            end.add_color_stop_rgba (0, 0.36, 0.35, 0.30, 0.42);
            end.add_color_stop_rgba (1, 0.36, 0.35, 0.30, 0);
            cr.set_source (end);
            cr.paint ();
        }
        var lip = new Cairo.Pattern.linear (0, y, 0, y + 16 * k);
        lip.add_color_stop_rgba (0, 0, 0, 0, 0.42);
        lip.add_color_stop_rgba (1, 0, 0, 0, 0);
        cr.set_source (lip);
        cr.paint ();
        cr.restore ();
    }

    /// A rail the letters stand on.
    private void rail (Cairo.Context cr, double x, double y, double w, double k) {
        cr.rectangle (x, y, w, 2.5 * k);
        cr.set_source_rgba (0.24, 0.24, 0.22, 0.42);
        cr.fill ();
        cr.rectangle (x, y + 2.5 * k, w, 1.5 * k);
        cr.set_source_rgba (1, 1, 1, 0.75);
        cr.fill ();
    }

    private Pango.Layout layout_for (Cairo.Context cr, string text, double size) {
        var l = Pango.cairo_create_layout (cr);
        var d = new Pango.FontDescription ();
        d.set_family ("Noto Sans");
        d.set_stretch (Pango.Stretch.EXTRA_CONDENSED);
        d.set_weight (Pango.Weight.BOLD);
        d.set_absolute_size (size * Pango.SCALE);
        l.set_font_description (d);
        l.set_text (text, -1);
        return l;
    }

    /// Whether a line can be set a letter at a time: not in scripts whose letters join or stack.
    private static bool separate (string text) {
        unichar c;
        for (int i = 0; text.get_next_char (ref i, out c);) {
            if (c.ismark ()) return false;
            if (c < 0x590 || (c >= 0x1E00 && c < 0x2FFF) || (c >= 0x3000 && c < 0xA000) || (c >= 0xAC00 && c < 0xD7B0) || (c >= 0xFF00 && c < 0xFFF0)) continue;
            return false;
        }
        return true;
    }

    private const double SPACE = 0.24;          // of a letter's size, between words
    private const double GAP = 0.055;           // between plates

    private double measure_letters (Cairo.Context cr, string words, double size, double k) { return run (cr, words, 0, 0, size, k, false, false, false); }
    private double letters (Cairo.Context cr, string words, double x, double y, double size, double k, bool contrast, bool coloured) {
        return run (cr, words, x, y, size, k, contrast, coloured, true);
    }

    /// One line of letters with their feet at y; how wide it came out.
    private double run (Cairo.Context cr, string words, double x, double y, double size, double k, bool contrast, bool coloured, bool draw) {
        var text = (words.normalize (-1, NormalizeMode.DEFAULT_COMPOSE) ?? words).up ();
        double from = x;
        int w, h;
        if (!separate (text)) {
            var l = layout_for (cr, text, size);
            l.get_pixel_size (out w, out h);
            if (draw) { cr.move_to (x, y - l.get_baseline () / (double) Pango.SCALE); fill_letters (cr, l, contrast, coloured); }
            return w;
        }
        unichar c;
        for (int i = 0; text.get_next_char (ref i, out c);) {
            if (c.isspace ()) { x += size * SPACE; continue; }
            var l = layout_for (cr, c.to_string (), size);
            Pango.Rectangle drawn, taken;
            l.get_extents (out drawn, out taken);
            double wide = taken.width / (double) Pango.SCALE;
            if (draw) {
                if (!contrast) plate (cr, x - size * GAP / 2, y - size * 0.80, wide + size * GAP, size * 0.86, k);
                cr.move_to (x, y - l.get_baseline () / (double) Pango.SCALE);
                fill_letters (cr, l, contrast, coloured);
            }
            x += wide + size * GAP;
        }
        return x - from;
    }

    private void fill_letters (Cairo.Context cr, Pango.Layout l, bool contrast, bool coloured) {
        if (contrast) { if (coloured) cr.set_source_rgb (1, 0.843, 0); else cr.set_source_rgb (1, 1, 1); }
        else if (coloured) cr.set_source_rgb (ink.red, ink.green, ink.blue);
        else cr.set_source_rgb (0.075, 0.075, 0.085);
        Pango.cairo_show_layout (cr, l);
    }

    /// The clear plate a letter is printed on: seen by its edges.
    private void plate (Cairo.Context cr, double x, double y, double w, double h, double k) {
        double t = double.max (0.6, k);
        cr.rectangle (x, y, w, h);
        cr.set_source_rgba (0.30, 0.30, 0.26, 0.045);
        cr.fill ();
        cr.rectangle (x + w - t, y, t, h);
        cr.set_source_rgba (0.24, 0.24, 0.20, 0.17);
        cr.fill ();
        cr.rectangle (x, y, t, h);
        cr.set_source_rgba (1, 1, 1, 0.5);
        cr.fill ();
    }

    /// Words over two rails, the first as full as it goes, the second cut when it must be.
    private string[] in_two (Cairo.Context cr, string words, double size, double k, double room) {
        var parts = words.split (" ");
        string first = "";
        int i = 0;
        for (; i < parts.length; i++) {
            var more = first == "" ? parts[i] : first + " " + parts[i];
            if (first != "" && measure_letters (cr, more, size, k) > room) break;
            first = more;
        }
        first = cut (cr, first, size, k, room);
        if (i >= parts.length) return { first };
        return { first, cut (cr, string.joinv (" ", parts[i:parts.length]), size, k, room) };
    }

    private string cut (Cairo.Context cr, string words, double size, double k, double room) {
        if (words == "" || measure_letters (cr, words, size, k) <= room) return words;
        // halving, as each try sets the whole line
        int lo = 0, hi = words.char_count ();
        while (lo < hi) {
            int mid = (lo + hi + 1) / 2;
            if (measure_letters (cr, words.substring (0, words.index_of_nth_char (mid)).strip () + "…", size, k) <= room) lo = mid; else hi = mid - 1;
        }
        return lo == 0 ? "" : words.substring (0, words.index_of_nth_char (lo)).strip () + "…";
    }
}

}
