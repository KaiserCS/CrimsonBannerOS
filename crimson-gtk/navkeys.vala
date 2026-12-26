// SPDX-License-Identifier: GPL-3.0-or-later
// The keys along the top of Crimson Online, Encyclopedia and Files, as those of a good radio (DESIGN.md, "Crimson Online"): dark
// glass in chrome rims, Back and Forward set in one plate, and Menu a knob of turned metal.
// Files and Crimson Online have them as pills and tiles too, with line icons or words. The buttons are ordinary ones; this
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

/// A key with a line icon in place of a sign, as wide as deck.css makes it: a pill, or a tile with corners of `corner`.
public Gtk.Button icon_key (string icon, string name, string? key = null, float corner = 999) {
    var b = new Gtk.Button ();
    b.child = new KeyFace.with_icon (b, icon, corner);
    b.add_css_class ("flat");
    b.add_css_class ("icon-key");
    label_key (b, name, key);
    return b;
}

/// The same pill in words. The main one of several has a line of the accent inside its rim, and one that destroys something
/// (`risky`) a line of the danger colour. An extra has a thin, dull rim until it's pointed at: the class `quiet`, or `mini`.
public Gtk.Button word_key (string words, bool main = false) {
    var b = new Gtk.Button ();
    b.child = new KeyFace.with_words (b, words);
    b.add_css_class ("flat");
    b.add_css_class ("word-key");
    if (main) b.add_css_class ("main");
    label_key (b, words, null);
    b.tooltip_text = null;                      // it says so itself
    return b;
}

/// Other words on it.
public void reword_key (Gtk.Button b, string words) {
    ((KeyFace) b.child).say (words);
    b.update_property (Gtk.AccessibleProperty.LABEL, words, -1);
}

/// The same for a button that opens something, with an arrow after its words.
public void word_menu (Gtk.MenuButton b, string words) {
    b.child = new KeyFace.with_words (b.get_first_child (), words);
    b.child.margin_end = 6;
    b.always_show_arrow = true;
    b.has_frame = false;
    b.add_css_class ("word-key");
    label_key (b, words, null);
    b.tooltip_text = null;
}

/// From here on Crimson.pill () makes these, so a program's dialogs and questions have them too, and its print prompt.
public void glass_pills () {
    pill_maker = (text, accent) => word_key (text, accent);
    key_dresser = glass_key;
}

/// The same made of a button that has words or an icon already.
public void glass_key (Gtk.Button b) {
    string? words = b.label, icon = b.icon_name;
    if (words == null && icon == null) return;
    b.child = words != null ? new KeyFace.with_words (b, words) : new KeyFace.with_icon (b, icon, 999);
    foreach (unowned string c in new string[] { "pill", "deck-key" }) b.remove_css_class (c);
    b.add_css_class (words != null ? "word-key" : "icon-key");
    b.add_css_class ("flat");
    b.add_css_class ("nav-key");
    b.valign = Gtk.Align.CENTER;
}

/// The same round what a button has on it: a name that may be cut short, or an icon over its name. The program gives its size.
public void key_round (Gtk.Button b, Gtk.Widget inside, float corner = 999) {
    b.child = new KeyFace.round (b, inside, corner);
    b.add_css_class ("flat");
    b.add_css_class ("nav-key");
    b.add_css_class ("round-key");
}

/// The same for a button that opens something.
public void icon_menu (Gtk.MenuButton b, string icon, string name, string? key = null, float corner = 999) {
    b.child = new KeyFace.with_icon (b.get_first_child (), icon, corner);
    b.has_frame = false;
    b.add_css_class ("icon-key");
    label_key (b, name, key);
}

/// A switch of the same glass and chrome, with a knob of turned metal.
public void glass_switch (Gtk.Switch s) { s.add_css_class ("glass-switch"); }

/// What a key does, and the keys that do it too.
public void label_key (Gtk.Widget b, string name, string? key) {
    b.add_css_class ("nav-key");
    b.valign = Gtk.Align.CENTER;
    b.tooltip_text = key != null ? "%s (%s)".printf (name, key) : name;
    b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
}

private Graphene.Rect round_at (float x, float y, float r) { return Graphene.Rect ().init (x - r, y - r, 2 * r, 2 * r); }
private Gsk.RoundedRect rounded (Graphene.Rect all, float by, float corner) {       // `by` inside it
    var r = all;
    r.inset (by, by);
    return Gsk.RoundedRect ().init_from_rect (r, float.max (float.min (corner, float.min (all.size.width, all.size.height) / 2) - by, 0));
}
private Gdk.RGBA grey (float v, float alpha = 1) { return { v, v, v, alpha }; }

/// A key's face, drawn over the whole of its button. Its `color`, from deck.css, is the light in it.
public class KeyFace : Gtk.Widget {
    public enum Sign { BACK, FORWARD, RELOAD, STOP, HOME, MENU, CONTENTS, STAR, STARRED, LETTERS, UP, DOWN, PLUS, MINUS, DOWNLOAD, PUZZLE }
    private const Gtk.StateFlags SHOWN = Gtk.StateFlags.PRELIGHT | Gtk.StateFlags.ACTIVE | Gtk.StateFlags.CHECKED | Gtk.StateFlags.INSENSITIVE;
    private unowned Gtk.Widget button;
    private Sign sign;
    private string? icon;
    private Pango.Layout? words;
    private int words_wide;
    private Gtk.Widget? inside;
    private float corner = 999;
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

    public KeyFace.with_icon (Gtk.Widget button, string icon, float corner) {
        this (button, Sign.CONTENTS);
        this.icon = icon;
        this.corner = corner;
    }

    public KeyFace.with_words (Gtk.Widget button, string words) {
        this (button, Sign.CONTENTS);
        this.words = create_pango_layout (words);
    }

    public KeyFace.round (Gtk.Widget button, Gtk.Widget inside, float corner) {
        this (button, Sign.CONTENTS);
        this.inside = inside;
        this.corner = corner;
        layout_manager = new Gtk.BinLayout ();
        inside.set_parent (this);
    }

    public override void dispose () {
        if (inside != null) inside.unparent ();
        inside = null;
        base.dispose ();
    }

    /// Another icon on it.
    public void show_icon (string icon) {
        this.icon = icon;
        queue_draw ();
    }

    /// The words on it.
    public string said { get { return words != null ? words.get_text () : ""; } }
    public void say (string text) {
        words.set_text (text, -1);
        queue_resize ();
    }

    protected override void measure (Gtk.Orientation way, int for_size, out int least, out int natural, out int least_line, out int natural_line) {
        int w = 0, h = 0;
        if (words != null) words.get_pixel_size (out w, out h);
        least = natural = way == Gtk.Orientation.HORIZONTAL ? w : h;
        least_line = natural_line = -1;
    }

    protected override void css_changed (Gtk.CssStyleChange change) {
        base.css_changed (change);
        if (words == null) return;
        words.context_changed ();
        int w, h;
        words.get_pixel_size (out w, out h);
        // its font can come after it was measured, and a resize asked for in the middle of that is lost
        if (w != words_wide) Idle.add (() => { queue_resize (); return GLib.Source.REMOVE; });
        words_wide = w;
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
        bool plain = icon == null && words == null && inside == null;
        if (plain) all = round_at (x, y, r);
        var state = button.get_state_flags ();
        bool off = (state & Gtk.StateFlags.INSENSITIVE) != 0, open = chosen || (state & Gtk.StateFlags.CHECKED) != 0;
        bool down = (state & Gtk.StateFlags.ACTIVE) != 0 || open, lit = !off && ((state & Gtk.StateFlags.PRELIGHT) != 0 || open);
        var window = get_root () as Gtk.Widget;
        if (window != null && window.has_css_class ("high-contrast")) {         // the button has its own edge there
            if (inside != null) snapshot_child (inside, s); else draw_sign (s, x, y, r, grey (1), grey (1));
            return;
        }
        bool lined = marked ("main") || marked ("risky");
        bool quiet = !lined && !lit && (marked ("quiet") || marked ("mini"));
        body (s, all, corner, off, down, lit, lined && !off, quiet, plain && sign == Sign.MENU, get_color ());
        if (inside != null) { snapshot_child (inside, s); return; }
        draw_sign (s, x, down && !open ? y + 0.5f : y, r, grey (1, off ? 0.36f : 1), grey (off ? 1 : 0.84f, off ? 0.36f : 1));
    }

    /// A menu's key has its classes on the Gtk.MenuButton round it.
    private bool marked (string style) {
        return button.has_css_class (style) || button.parent is Gtk.MenuButton && button.parent.has_css_class (style);
    }

    /// The key itself, without a sign: `lined` with a line of its light inside the rim, `quiet` with a thin, dull rim.
    internal static void body (Gtk.Snapshot s, Graphene.Rect all, float corner, bool off, bool down, bool lit, bool lined, bool quiet, bool knob, Gdk.RGBA light) {
        float x = all.origin.x + all.size.width / 2, y = all.origin.y + all.size.height / 2;
        float r = float.min (all.size.width, all.size.height) / 2, wide = all.size.width / all.size.height;
        // the rim: chrome in a dark seat, dull when there's nowhere to go
        fill (s, rounded (all, 0, corner), grey (0.02f));
        s.push_rounded_clip (rounded (all, 1, corner));
        float shine = off ? 0.42f : quiet ? 0.50f : 1;
        Gsk.ColorStop[] chrome = { { 0, grey (0.96f * shine) }, { 0.36f, grey (0.62f * shine) }, { 0.52f, grey (0.27f * shine) },
            { 0.74f, grey (0.44f * shine) }, { 1, grey (0.80f * shine) } };
        s.append_linear_gradient (all, { x, y - r }, { x, y + r }, chrome);
        s.pop ();
        float rim = quiet ? 2 : 2.75f, deep = quiet ? 2.5f : lined ? 4 : 3.5f;
        fill (s, rounded (all, rim, corner), lined ? light : grey (0.02f));

        float inside = r - deep;
        var shape = rounded (all, deep, corner);
        var face = shape.bounds;
        s.push_rounded_clip (shape);
        if (knob) turned (s, face, x, y, down); else {
            Gsk.ColorStop[] glass = { { 0, grey (off ? 0.15f : down ? 0.05f : 0.25f) }, { 1, grey (off ? 0.09f : down ? 0.13f : 0.06f) } };
            s.append_linear_gradient (face, { x, y - inside }, { x, y + inside }, glass);
        }
        if (lit) glow (s, face, x, y + inside, inside, wide, light);
        else if (!off && !knob) glow (s, face, x, y + inside, inside * 0.8f, wide, { 0.72f, 0.74f, 0.80f, quiet ? 0.20f : 0.42f });
        if (!knob) reflection (s, face, x, y, inside, wide, off ? 0.10f : down ? 0.12f : quiet ? 0.24f : 0.40f);
        s.pop ();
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

    /// Light from under the key's foot, in the middle of a long one.
    private static void glow (Gtk.Snapshot s, Graphene.Rect face, float x, float foot, float r, float wide_by, Gdk.RGBA c) {
        float across = float.min (wide_by, 4);
        Gdk.RGBA half = c, none = c, core = { (c.red + 1) / 2, (c.green + 1) / 2, (c.blue + 1) / 2, c.alpha * 0.80f }, gone = core;
        half.alpha *= 0.45f;
        none.alpha = gone.alpha = 0;
        Gsk.ColorStop[] wide = { { 0, c }, { 0.55f, half }, { 1, none } }, small = { { 0, core }, { 1, gone } };
        s.append_radial_gradient (face, { x, foot }, r * 1.45f * across, r * 1.5f, 0, 1, wide);
        s.append_radial_gradient (face, { x, foot }, r * 0.8f * across, r * 0.42f, 0, 1, small);
    }

    /// The room's light on the glass, with a curved lower edge: on a long key it's level, and curves at the ends.
    private static void reflection (Gtk.Snapshot s, Graphene.Rect face, float x, float y, float r, float across, float strength) {
        float half = float.min (r * 1.25f * across, r * across + r * 0.6f);
        var bow = Graphene.Rect ().init (x - half, y - r * 1.75f, 2 * half, r * 1.75f);
        Graphene.Size corner = { float.min (half, r * 8), bow.size.height / 2 };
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
        case Sign.DOWNLOAD: return "M -1.9 -7.8 H 1.9 V -1.8 H 5.6 L 0 3.9 L -5.6 -1.8 H -1.9 Z M -7 5.2 H 7 V 7.8 H -7 Z";
        case Sign.PUZZLE: return "M -7 -4.4 H -3.2 A 2.5 2.5 0 1 1 1.2 -4.4 H 5 V -0.6 A 2.5 2.5 0 1 1 5 3.8 V 7.6 H 1.2 A 2.5 2.5 0 1 0 -3.2 7.6 H -7 V 3.8 A 2.5 2.5 0 1 0 -7 -0.6 Z";
        default: return "M -8.6 0 L -1.4 -7.2 L 1.2 -4.6 L -1.5 -1.9 H 7.6 V 1.9 H -1.5 L 1.2 4.6 L -1.4 7.2 Z";
        }
    }

    private void draw_sign (Gtk.Snapshot s, float x, float y, float r, Gdk.RGBA above, Gdk.RGBA below) {
        if (words != null) {
            // its capitals in the middle, as the icons beside it are: the line's own middle is lower
            Pango.Rectangle capital, line;
            create_pango_layout ("H").get_extents (out capital, null);
            words.get_pixel_extents (null, out line);
            s.save ();
            s.translate ({ Math.roundf ((get_width () - line.width) / 2f), Math.floorf (y - (capital.y + capital.height / 2f) / Pango.SCALE) - 1 });
            if (above.alpha == 1) s.append_layout (words, grey (0, 0.60f));
            s.translate ({ 0, 1 });
            s.append_layout (words, above);
            s.restore ();
            return;
        }
        if (icon != null) {
            int px = r < 12 ? 12 : 16;
            var picture = Gtk.IconTheme.get_for_display (get_display ()).lookup_icon (icon, null, px, get_scale_factor (), get_direction (), Gtk.IconLookupFlags.FORCE_SYMBOLIC);
            s.save ();
            s.translate ({ x - px / 2, y - px / 2 - 1 });
            if (above.alpha == 1) picture.snapshot_symbolic (s, px, px, { grey (0, 0.60f) });
            s.translate ({ 0, 1 });
            picture.snapshot_symbolic (s, px, px, { above });
            s.restore ();
            return;
        }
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

    private static void fill (Gtk.Snapshot s, Gsk.RoundedRect shape, Gdk.RGBA c) {
        s.push_rounded_clip (shape);
        s.append_color (c, shape.bounds);
        s.pop ();
    }
}

/// Brushed graphite inside `inner`, in a dark edge out to `outer`, with a lit lip under it.
private void metal_plate (Gtk.Snapshot s, Gsk.Path outer, Gsk.Path inner, Graphene.Rect all) {
    s.save ();
    s.translate ({ 0, 1 });
    s.append_fill (outer, Gsk.FillRule.WINDING, grey (1, 0.24f));
    s.restore ();
    s.append_fill (outer, Gsk.FillRule.WINDING, grey (0.02f));
    float top = all.origin.y;
    s.push_fill (inner, Gsk.FillRule.WINDING);
    Gsk.ColorStop[] metal = { { 0, grey (0.07f) }, { 0.35f, grey (0.17f) }, { 1, grey (0.30f) } };
    s.append_linear_gradient (all, { 0, top }, { 0, top + all.size.height }, metal);
    for (int y = 1; y < all.size.height; y += 2) s.append_color (grey (1, 0.028f), Graphene.Rect ().init (all.origin.x, top + y, all.size.width, 1));     // brushed
    s.pop ();
}

/// A tray of the same metal as Back and Forward's plate, for a row of icon keys: a pill.
public class KeyTray : Gtk.Box {
    /// Without its metal, while there's only one key in it.
    public bool bare { get { return _bare; } set {
        _bare = value;
        if (value) add_css_class ("bare"); else remove_css_class ("bare");
    } }
    private bool _bare;

    public KeyTray () {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 2);
        add_css_class ("key-plate");
        valign = Gtk.Align.CENTER;
    }

    protected override void snapshot (Gtk.Snapshot s) {
        var window = get_root () as Gtk.Widget;
        Graphene.Rect all = {};                     // with its padding, which its width leaves out
        if (!bare && (window == null || !window.has_css_class ("high-contrast")) && compute_bounds (this, out all)) {
            metal_plate (s, pill (all, 0), pill (all, 1), all);
        }
        base.snapshot (s);
    }

    private static Gsk.Path pill (Graphene.Rect all, float by) {
        var b = new Gsk.PathBuilder ();
        b.add_rounded_rect (rounded (all, by, 999));
        return b.to_path ();
    }
}

/// A key with buttons of its own on it, such as a tab with its cross: pressed in and lit while it has the class `on`, and
/// quiet while it doesn't.
public class KeyBox : Gtk.Box {
    private float corner;

    public KeyBox (float corner = 999) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);
        this.corner = corner;
        add_css_class ("key-box");
        state_flags_changed.connect (() => queue_draw ());
        notify["css-classes"].connect (() => queue_draw ());
    }

    protected override void snapshot (Gtk.Snapshot s) {
        var window = get_root () as Gtk.Widget;
        Graphene.Rect all = {};
        if ((window == null || !window.has_css_class ("high-contrast")) && compute_bounds (this, out all)) {
            bool on = has_css_class ("on"), over = (get_state_flags () & Gtk.StateFlags.PRELIGHT) != 0;
            Gdk.RGBA light;
            if (!get_style_context ().lookup_color ("accent", out light)) light = get_color ();
            KeyFace.body (s, all, corner, false, on, on || over, false, !on && !over, false, light);
        }
        base.snapshot (s);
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
            var all = a.union (b);
            all.inset (-4, -4);
            metal_plate (s, outline (a, b, 4), outline (a, b, 3), all);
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
