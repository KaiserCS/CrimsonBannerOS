// SPDX-License-Identifier: GPL-3.0-or-later
// The keys along the top of Crimson Online, Encyclopedia and Files, as those of a good radio (DESIGN.md, "Crimson Online"): dark
// glass in chrome rims, Back and Forward set in one plate, and Menu a knob of turned metal. The buttons are ordinary ones; this
// is only their faces. A program that has them compiles this beside theme.vala; their sizes are in data/deck.css.
namespace Crimson {

/// A round key: `name` is what it does, `key` the keys that do it too.
public Gtk.Button nav_key (KeyFace.Sign sign, string name, string? key = null) {
    var b = new Gtk.Button ();
    b.child = new KeyFace (b, sign);
    b.add_css_class ("flat");                   // its face draws all of it
    label_key (b, name, key);
    return b;
}

/// The same for a button that opens something.
public void nav_menu (Gtk.MenuButton b, KeyFace.Sign sign, string name, string? key = null) {
    b.child = new KeyFace (b.get_first_child (), sign);
    b.has_frame = false;
    label_key (b, name, key);
}

private void label_key (Gtk.Widget b, string name, string? key) {
    b.add_css_class ("nav-key");
    b.valign = Gtk.Align.CENTER;
    b.tooltip_text = key != null ? "%s (%s)".printf (name, key) : name;
    b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
}

private Graphene.Rect round_at (float x, float y, float r) { return Graphene.Rect ().init (x - r, y - r, 2 * r, 2 * r); }
private Gdk.RGBA grey (float v, float alpha = 1) { return { v, v, v, alpha }; }

/// A key's face, drawn over the whole of its button. Its `color`, from deck.css, is the light in it.
public class KeyFace : Gtk.Widget {
    public enum Sign { BACK, FORWARD, RELOAD, STOP, HOME, MENU, CONTENTS, STAR, STARRED, LETTERS, UP, DOWN, PLUS, MINUS, GRID, COLUMNS, SPLIT }
    private const Gtk.StateFlags SHOWN = Gtk.StateFlags.PRELIGHT | Gtk.StateFlags.ACTIVE | Gtk.StateFlags.CHECKED | Gtk.StateFlags.INSENSITIVE;
    private unowned Gtk.Widget button;
    private Sign sign;
    private bool _chosen;

    /// The one in use of a set, such as Files' views: pressed in and lit for as long as it is.
    public bool chosen {
        get { return _chosen; }
        set {
            _chosen = value;
            if (value) button.add_css_class ("on"); else button.remove_css_class ("on");
            queue_draw ();
        }
    }

    static construct { set_css_name ("keyface"); }

    public KeyFace (Gtk.Widget button, Sign sign) {
        this.button = button;
        this.sign = sign;
        can_target = false;
        button.state_flags_changed.connect ((before) => {
            if (((before ^ this.button.get_state_flags ()) & SHOWN) != 0) queue_draw ();
        });
    }

    /// Reload is Stop while a page loads, and a star is filled once pressed.
    public void show_sign (Sign sign) {
        this.sign = sign;
        queue_draw ();
    }

    protected override void snapshot (Gtk.Snapshot s) {
        Graphene.Rect all;
        if (!button.compute_bounds (this, out all)) return;
        float x = all.origin.x + all.size.width / 2, y = all.origin.y + all.size.height / 2;
        float r = float.min (all.size.width, all.size.height) / 2;
        var state = button.get_state_flags ();
        bool off = (state & Gtk.StateFlags.INSENSITIVE) != 0, open = chosen || (state & Gtk.StateFlags.CHECKED) != 0;
        bool down = (state & Gtk.StateFlags.ACTIVE) != 0 || open, lit = !off && ((state & Gtk.StateFlags.PRELIGHT) != 0 || open);
        var window = get_root () as Gtk.Widget;
        if (window != null && window.has_css_class ("high-contrast")) {         // the button has its own edge there
            draw_sign (s, x, y, r, grey (1), grey (1));
            return;
        }
        // the rim: chrome in a dark seat, dull when there's nowhere to go
        disc (s, x, y, r, grey (0.02f), grey (0.02f));
        s.push_rounded_clip (Gsk.RoundedRect ().init_from_rect (round_at (x, y, r - 1), r - 1));
        float shine = off ? 0.42f : 1;
        Gsk.ColorStop[] chrome = { { 0, grey (0.96f * shine) }, { 0.36f, grey (0.62f * shine) }, { 0.52f, grey (0.27f * shine) },
            { 0.74f, grey (0.44f * shine) }, { 1, grey (0.80f * shine) } };
        s.append_linear_gradient (round_at (x, y, r), { x, y - r }, { x, y + r }, chrome);
        s.pop ();
        disc (s, x, y, r - 2.75f, grey (0.02f), grey (0.02f));

        float inside = r - 3.5f;
        var face = round_at (x, y, inside);
        s.push_rounded_clip (Gsk.RoundedRect ().init_from_rect (face, inside));
        if (sign == Sign.MENU) turned (s, face, x, y, down); else {
            Gsk.ColorStop[] glass = { { 0, grey (off ? 0.15f : down ? 0.05f : 0.25f) }, { 1, grey (off ? 0.09f : down ? 0.13f : 0.06f) } };
            s.append_linear_gradient (face, { x, y - inside }, { x, y + inside }, glass);
        }
        if (lit) glow (s, face, x, y + inside, inside, get_color ());
        else if (!off && sign != Sign.MENU) glow (s, face, x, y + inside, inside * 0.8f, { 0.72f, 0.74f, 0.80f, 0.42f });
        if (sign != Sign.MENU) reflection (s, face, x, y, inside, off ? 0.10f : down ? 0.12f : 0.40f);
        s.pop ();
        draw_sign (s, x, down && !open ? y + 0.5f : y, r, grey (1, off ? 0.36f : 1), grey (off ? 1 : 0.84f, off ? 0.36f : 1));
    }

    /// Metal turned on a lathe: the light lies across it in streaks from the middle.
    private static void turned (Gtk.Snapshot s, Graphene.Rect face, float x, float y, bool down) {
        float k = down ? 0.62f : 1;
        Gsk.ColorStop[] streaks = { { 0, grey (0.50f * k) }, { 0.09f, grey (0.27f * k) }, { 0.20f, grey (0.15f * k) }, { 0.31f, grey (0.25f * k) },
            { 0.42f, grey (0.17f * k) }, { 0.50f, grey (0.34f * k) }, { 0.58f, grey (0.17f * k) }, { 0.69f, grey (0.25f * k) },
            { 0.80f, grey (0.15f * k) }, { 0.91f, grey (0.27f * k) }, { 1, grey (0.50f * k) } };
        s.append_conic_gradient (face, { x, y }, 0, streaks);
        // the tool's marks
        for (float at = face.size.width / 2 - 1.5f; at > 3; at -= 2.5f) {
            var ring = Gsk.RoundedRect ().init_from_rect (round_at (x, y, at), at);
            var line = grey (1, 0.055f);
            s.append_border (ring, { 0.75f, 0.75f, 0.75f, 0.75f }, { line, line, line, line });
        }
    }

    /// Light from under the key's foot.
    private static void glow (Gtk.Snapshot s, Graphene.Rect face, float x, float foot, float r, Gdk.RGBA c) {
        Gdk.RGBA half = c, none = c, core = { (c.red + 1) / 2, (c.green + 1) / 2, (c.blue + 1) / 2, c.alpha * 0.80f }, gone = core;
        half.alpha *= 0.45f;
        none.alpha = gone.alpha = 0;
        Gsk.ColorStop[] wide = { { 0, c }, { 0.55f, half }, { 1, none } }, small = { { 0, core }, { 1, gone } };
        s.append_radial_gradient (face, { x, foot }, r * 1.45f, r * 1.5f, 0, 1, wide);
        s.append_radial_gradient (face, { x, foot }, r * 0.8f, r * 0.42f, 0, 1, small);
    }

    /// The room's light on the glass, with a curved lower edge.
    private static void reflection (Gtk.Snapshot s, Graphene.Rect face, float x, float y, float r, float strength) {
        var bow = Graphene.Rect ().init (x - r * 1.25f, y - r * 1.75f, r * 2.5f, r * 1.75f);
        Graphene.Size corner = { bow.size.width / 2, bow.size.height / 2 };
        s.push_rounded_clip (Gsk.RoundedRect ().init (bow, corner, corner, corner, corner));
        Gsk.ColorStop[] light = { { 0, grey (1, strength) }, { 1, grey (1, strength * 0.25f) } };
        s.append_linear_gradient (face, { x, y - r }, { x, y }, light);
        s.pop ();
    }

    /// A sign's outline, drawn 20 wide round the middle. Back's points left, and Forward is it turned round.
    private static string outline (Sign sign) {
        switch (sign) {
        case Sign.RELOAD: return "M 6.95 2.53 A 7.4 7.4 0 1 1 4.76 -5.67 L 3.09 -3.68 A 4.8 4.8 0 1 0 4.51 1.64 Z M 6.49 -7.73 L 8.13 -1.13 L 1.35 -1.61 Z";
        case Sign.STOP: return "M -4.6 -6.6 L 0 -2 L 4.6 -6.6 L 6.6 -4.6 L 2 0 L 6.6 4.6 L 4.6 6.6 L 0 2 L -4.6 6.6 L -6.6 4.6 L -2 0 L -6.6 -4.6 Z";
        case Sign.HOME: return "M 0 -8 L 8.2 -0.6 L 6.6 1.2 L 5.6 0.3 V 7 H 1.8 V 2.6 H -1.8 V 7 H -5.6 V 0.3 L -6.6 1.2 L -8.2 -0.6 Z";
        case Sign.MENU: return "M -6 -6 H 6 A 1 1 0 0 1 6 -4 H -6 A 1 1 0 0 1 -6 -6 Z M -6 -1 H 6 A 1 1 0 0 1 6 1 H -6 A 1 1 0 0 1 -6 -1 Z M -6 4 H 6 A 1 1 0 0 1 6 6 H -6 A 1 1 0 0 1 -6 4 Z";
        case Sign.CONTENTS: return "M -8 -6.2 H -5.6 V -3.8 H -8 Z M -3.4 -6.2 H 8 V -3.8 H -3.4 Z M -8 -1.2 H -5.6 V 1.2 H -8 Z M -3.4 -1.2 H 8 V 1.2 H -3.4 Z M -8 3.8 H -5.6 V 6.2 H -8 Z M -3.4 3.8 H 8 V 6.2 H -3.4 Z";
        case Sign.STAR: return "M 0.00 -8.40 L 2.29 -2.56 L 8.56 -2.18 L 3.71 1.81 L 5.29 7.88 L 0.00 4.50 L -5.29 7.88 L -3.71 1.81 L -8.56 -2.18 L -2.29 -2.56 Z M 0.00 -5.10 L -1.35 -1.26 L -5.42 -1.16 L -2.19 1.31 L -3.35 5.21 L 0.00 2.90 L 3.35 5.21 L 2.19 1.31 L 5.42 -1.16 L 1.35 -1.26 Z";
        case Sign.STARRED: return "M 0.00 -8.40 L 2.29 -2.56 L 8.56 -2.18 L 3.71 1.81 L 5.29 7.88 L 0.00 4.50 L -5.29 7.88 L -3.71 1.81 L -8.56 -2.18 L -2.29 -2.56 Z";
        case Sign.LETTERS: return "M -5.2 -6.5 H -2.8 L 1.4 6.5 H -1.2 L -2.1 3.6 H -5.9 L -6.8 6.5 H -9.4 Z M -4 -2.9 L -5.2 1.4 H -2.8 Z M 4.9 -1 H 6.7 L 9.6 6.5 H 7.6 L 7 4.8 H 4.6 L 4 6.5 H 2 Z M 5.8 1.2 L 5.1 3.3 H 6.5 Z";
        case Sign.UP: return "M 0 -5.4 L 7.6 2.2 L 5 4.8 L 0 -0.2 L -5 4.8 L -7.6 2.2 Z";
        case Sign.DOWN: return "M 0 5.4 L 7.6 -2.2 L 5 -4.8 L 0 0.2 L -5 -4.8 L -7.6 -2.2 Z";
        case Sign.PLUS: return "M -1.4 -7 H 1.4 V -1.4 H 7 V 1.4 H 1.4 V 7 H -1.4 V 1.4 H -7 V -1.4 H -1.4 Z";
        case Sign.MINUS: return "M -7 -1.4 H 7 V 1.4 H -7 Z";
        case Sign.GRID: return "M -7.2 -7.2 H -1.2 V -1.2 H -7.2 Z M 1.2 -7.2 H 7.2 V -1.2 H 1.2 Z M -7.2 1.2 H -1.2 V 7.2 H -7.2 Z M 1.2 1.2 H 7.2 V 7.2 H 1.2 Z";
        case Sign.COLUMNS: return "M -8 -6.8 H -3.8 V 6.8 H -8 Z M -2.1 -6.8 H 2.1 V 6.8 H -2.1 Z M 3.8 -6.8 H 8 V 6.8 H 3.8 Z";
        case Sign.SPLIT: return "M -8 -6.8 H -1.1 V 6.8 H -8 Z M 1.1 -6.8 H 8 V 6.8 H 1.1 Z";
        default: return "M -8.6 0 L -1.4 -7.2 L 1.2 -4.6 L -1.5 -1.9 H 7.6 V 1.9 H -1.5 L 1.2 4.6 L -1.4 7.2 Z";
        }
    }

    private void draw_sign (Gtk.Snapshot s, float x, float y, float r, Gdk.RGBA above, Gdk.RGBA below) {
        var path = Gsk.Path.parse (outline (sign));
        float size = r / 20 * (sign == Sign.BACK || sign == Sign.FORWARD ? 1.12f : 1.05f);
        bool rtl = get_direction () == Gtk.TextDirection.RTL, mirrored = sign == (rtl ? Sign.BACK : Sign.FORWARD);
        s.save ();
        s.translate ({ x, y });
        s.scale (mirrored ? -size : size, size);
        if (above.alpha == 1) {                     // cut into the face: a dark edge over it
            s.save ();
            s.translate ({ 0, -1 });
            s.append_fill (path, Gsk.FillRule.WINDING, grey (0, 0.60f));
            s.restore ();
        }
        s.push_fill (path, Gsk.FillRule.WINDING);
        Gsk.ColorStop[] shade = { { 0, above }, { 1, below } };
        s.append_linear_gradient (round_at (0, 0, 10), { 0, -8 }, { 0, 8 }, shade);
        s.pop ();
        s.restore ();
    }

    private static void disc (Gtk.Snapshot s, float x, float y, float r, Gdk.RGBA above, Gdk.RGBA below) {
        var all = round_at (x, y, r);
        s.push_rounded_clip (Gsk.RoundedRect ().init_from_rect (all, r));
        Gsk.ColorStop[] shade = { { 0, above }, { 1, below } };
        s.append_linear_gradient (all, { x, y - r }, { x, y + r }, shade);
        s.pop ();
    }
}

/// The plate Back and Forward are set in: a round for each, drawn in where they meet.
public class NavPlate : Gtk.Box {
    private Gtk.Widget back;
    private Gtk.Widget forward;

    public NavPlate (Gtk.Widget back, Gtk.Widget forward) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 2);
        this.back = back;
        this.forward = forward;
        add_css_class ("nav-plate");
        valign = Gtk.Align.CENTER;
        append (back);
        append (forward);
    }

    protected override void snapshot (Gtk.Snapshot s) {
        var window = get_root () as Gtk.Widget;
        Graphene.Rect a = {}, b = {};
        if ((window == null || !window.has_css_class ("high-contrast")) && back.compute_bounds (this, out a) && forward.compute_bounds (this, out b)) {
            if (a.origin.x > b.origin.x) { var c = a; a = b; b = c; }           // right to left
            s.save ();
            s.translate ({ 0, 1 });
            s.append_fill (outline (a, b, 4), Gsk.FillRule.WINDING, grey (1, 0.24f));          // the lit lip under it
            s.restore ();
            s.append_fill (outline (a, b, 4), Gsk.FillRule.WINDING, grey (0.02f));
            var all = a.union (b);
            all.inset (-4, -4);
            float top = all.origin.y;
            s.push_fill (outline (a, b, 3), Gsk.FillRule.WINDING);
            Gsk.ColorStop[] metal = { { 0, grey (0.07f) }, { 0.35f, grey (0.17f) }, { 1, grey (0.30f) } };
            s.append_linear_gradient (all, { 0, top }, { 0, top + all.size.height }, metal);
            for (int y = 1; y < all.size.height; y += 2) s.append_color (grey (1, 0.028f), Graphene.Rect ().init (all.origin.x, top + y, all.size.width, 1));     // brushed
            s.pop ();
        }
        base.snapshot (s);
    }

    /// Round both keys, `by` outside them, with a curve between that touches each.
    private static Gsk.Path outline (Graphene.Rect a, Graphene.Rect b, float by) {
        double ra = a.size.height / 2 + by, rb = b.size.height / 2 + by, f = 14 - by;
        double ax = a.origin.x + a.size.width / 2, bx = b.origin.x + b.size.width / 2, y = a.origin.y + a.size.height / 2;
        double apart = bx - ax, da = ra + f, db = rb + f;
        double along = (apart * apart + da * da - db * db) / (2 * apart), up = Math.sqrt (double.max (da * da - along * along, 0));
        // where the curve's circle, at (along, up), touches the two
        double tax = ax + along * ra / da, tay = up * ra / da, tbx = bx - (apart - along) * rb / db, tby = up * rb / db;
        string arc = " A %s %s 0 %d %d %s %s";
        return Gsk.Path.parse ("M %s %s".printf (n (tax), n (y + tay)) + arc.printf (n (ra), n (ra), 1, 1, n (tax), n (y - tay))
            + arc.printf (n (f), n (f), 0, 0, n (tbx), n (y - tby)) + arc.printf (n (rb), n (rb), 1, 1, n (tbx), n (y + tby))
            + arc.printf (n (f), n (f), 0, 0, n (tax), n (y + tay)) + " Z");
    }
    private static string n (double v) { return v.format (new char[double.DTOSTR_BUF_SIZE], "%.3f"); }     // a point, whatever the language
}

}
