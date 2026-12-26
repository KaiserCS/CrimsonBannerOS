// SPDX-License-Identifier: GPL-3.0-or-later
// What a taskbar button shows behind and over its icon (DESIGN.md, "Taskbar buttons"): the light under the pointer in
// the icon's own colour, how far the program's work has got, and the sign of work that has stopped.
namespace Shell {

/// Behind the icon. It draws over the whole button, whose padding is outside it.
private class TaskLight : Gtk.Widget {
    private unowned Gtk.Widget button;
    private unowned Gtk.Image icon;
    private string key;
    private Session.WorkState state;
    private double fraction = -1;

    /// Icons' colours, worked out once each: "" for one without a colour.
    private static HashTable<string, string>? colours = null;

    /// `key` names the icon's picture.
    public TaskLight (Gtk.Widget button, Gtk.Image icon, string key) {
        this.button = button;
        this.icon = icon;
        this.key = key;
        can_target = false;
        add_css_class ("task-light");
        button.state_flags_changed.connect ((before) => {
            if (((before ^ this.button.get_state_flags ()) & Gtk.StateFlags.PRELIGHT) != 0) queue_draw ();
        });
    }

    public void show_work (Session.Work? work) {
        fraction = work == null || work.state == Session.WorkState.UNKNOWN ? -1 : work.fraction;
        if (work != null) state = work.state;
        remove_css_class ("paused");
        remove_css_class ("failed");
        if (work != null && state == Session.WorkState.PAUSED) add_css_class ("paused");
        if (work != null && state == Session.WorkState.FAILED) add_css_class ("failed");
        queue_draw ();
    }

    public override void snapshot (Gtk.Snapshot s) {
        Graphene.Rect all;
        if (!button.compute_bounds (this, out all)) return;
        var window = get_root () as Gtk.Widget;
        if (window != null && window.has_css_class ("high-contrast")) {
            if (fraction < 0) return;
            // solid, along the foot, where the lamp was
            var foot = Graphene.Rect ().init (all.origin.x + 3, all.origin.y + all.size.height - 7, (float) ((all.size.width - 6) * fraction), 4);
            s.append_color ({ 1, 1, 1, 1 }, foot);
            return;
        }
        bool lit = (button.get_state_flags () & Gtk.StateFlags.PRELIGHT) != 0;
        if (fraction < 0 && !lit) return;
        var shape = Gsk.RoundedRect ().init_from_rect (all, 8);
        s.push_rounded_clip (shape);
        if (fraction >= 0) wash (s, all, shape);
        if (lit) glow (s, all, shape);
        s.pop ();
    }

    /// A channel sunk into the bar, filled with lit glass as far as the work has got.
    private void wash (Gtk.Snapshot s, Graphene.Rect all, Gsk.RoundedRect shape) {
        float x = all.origin.x, y = all.origin.y, w = all.size.width, h = all.size.height;
        s.append_color ({ 0, 0, 0, 0.30f }, all);
        s.append_inset_shadow (shape, { 0, 0, 0, 0.60f }, 0, 1.5f, 0, 4);
        var c = get_color ();
        var done = Graphene.Rect ().init (x, y, (float) (w * fraction), h);
        float end = x + done.size.width;
        // the glass: thinner in the middle, with the light gathering at its foot
        float full = state == Session.WorkState.UNDER_WAY ? 0.72f : 0.80f;
        Gsk.ColorStop[] body = { { 0, tone (c, 0, full * 0.75f) }, { 0.5f, tone (c, 0, full * 0.55f) }, { 1, tone (c, 0.10f, full) } };
        s.append_linear_gradient (done, { x, y }, { x, y + h }, body);
        // stopped work has no light at its end
        if (state == Session.WorkState.UNDER_WAY && fraction > 0 && fraction < 1) {
            Gsk.ColorStop[] behind = { { 0, tone (c, 0.45f, 0) }, { 1, tone (c, 0.45f, 0.60f) } };
            s.append_linear_gradient (Graphene.Rect ().init (float.max (x, end - 12), y, float.min (12, end - x), h), { end - 12, y }, { end, y }, behind);
            Gsk.ColorStop[] ahead = { { 0, tone (c, 0.25f, 0.45f) }, { 1, tone (c, 0.25f, 0) } };
            s.append_linear_gradient (Graphene.Rect ().init (end, y, 8, h), { end, y }, { end + 8, y }, ahead);
        }
        sheen (s, all, done, 0.26f);
        if (fraction > 0 && fraction < 1) {
            float bright = state == Session.WorkState.UNDER_WAY ? 0.95f : 0.45f;
            Gsk.ColorStop[] edge = { { 0, { 1, 1, 1, bright * 0.35f } }, { 0.55f, { 1, 1, 1, bright } }, { 1, { 1, 1, 1, bright * 0.35f } } };
            s.append_linear_gradient (Graphene.Rect ().init (end - 1, y, 1, h), { x, y }, { x, y + h }, edge);
        }
        // the channel's rim: dark above, catching the light below
        rim (s, all, shape, { 0, 0, 0, 0.45f }, { 1, 1, 1, 0.08f }, { 1, 1, 1, 0.26f });
    }

    /// From below, still, under the button's middle: the button is a glass key lit in its icon's colour.
    private void glow (Gtk.Snapshot s, Graphene.Rect all, Gsk.RoundedRect shape) {
        var c = colour ();
        float x = all.origin.x, y = all.origin.y, w = all.size.width, h = all.size.height;
        Graphene.Point foot = { x + w / 2, y + h };
        Gsk.ColorStop[] wide = { { 0, tone (c, 0, 0.78f) }, { 0.55f, tone (c, 0, 0.30f) }, { 1, tone (c, 0, 0) } };
        s.append_radial_gradient (all, foot, w * 0.85f, h, 0, 1, wide);
        Gsk.ColorStop[] core = { { 0, tone (c, 0.60f, 0.85f) }, { 1, tone (c, 0.60f, 0) } };
        s.append_radial_gradient (all, foot, w * 0.46f, h * 0.30f, 0, 1, core);
        sheen (s, all, all, 0.22f);
        // the edges carry the light up from the foot
        rim (s, all, shape, { 1, 1, 1, 0.34f }, tone (c, 0.35f, 0.42f), tone (c, 0.70f, 0.90f));
    }

    /// A hairline round the button, shading from its top to its foot.
    private static void rim (Gtk.Snapshot s, Graphene.Rect all, Gsk.RoundedRect shape, Gdk.RGBA top, Gdk.RGBA middle, Gdk.RGBA foot) {
        Gdk.RGBA solid = { 1, 1, 1, 1 };
        s.push_mask (Gsk.MaskMode.ALPHA);
        s.append_border (shape, { 1, 1, 1, 1 }, { solid, solid, solid, solid });
        s.pop ();
        Gsk.ColorStop[] shade = { { 0, top }, { 0.4f, middle }, { 0.75f, middle }, { 1, foot } };
        s.append_linear_gradient (all, all.origin, { all.origin.x, all.origin.y + all.size.height }, shade);
        s.pop ();
    }

    /// The reflection over a button's top half, with a curved lower edge, on the part of it in `within`.
    private static void sheen (Gtk.Snapshot s, Graphene.Rect all, Graphene.Rect within, float strength) {
        float x = all.origin.x, y = all.origin.y, w = all.size.width, h = all.size.height;
        var bow = Graphene.Rect ().init (x - w * 0.35f, y - h * 0.55f, w * 1.7f, h);
        var oval = Gsk.RoundedRect ();
        Graphene.Size corner = { bow.size.width / 2, bow.size.height / 2 };
        oval.init (bow, corner, corner, corner, corner);
        s.push_clip (within);
        s.push_rounded_clip (oval);
        Gsk.ColorStop[] light = { { 0, { 1, 1, 1, strength } }, { 1, { 1, 1, 1, strength * 0.22f } } };
        s.append_linear_gradient (all, { x, y }, { x, y + h * 0.45f }, light);
        s.pop ();
        s.pop ();
    }

    /// `c` taken `white` of the way to white, at this strength.
    private static Gdk.RGBA tone (Gdk.RGBA c, float white, float alpha) {
        return { c.red + (1 - c.red) * white, c.green + (1 - c.green) * white, c.blue + (1 - c.blue) * white, alpha };
    }

    private Gdk.RGBA colour () {
        if (colours == null) colours = new HashTable<string, string> (str_hash, str_equal);
        var known = colours.lookup (key);
        if (known == null) {
            known = read ();
            colours.insert (key, known);
        }
        Gdk.RGBA c = { 1, 1, 1, 1 };
        if (known != "") c.parse (known);
        return c;
    }

    private string read () {
        const int SIZE = 48;
        Gdk.Paintable? picture = icon.get_paintable ();
        if (picture == null && icon.icon_name != null)
            picture = Gtk.IconTheme.get_for_display (get_display ()).lookup_icon (icon.icon_name, null, SIZE, 1, Gtk.TextDirection.NONE, 0);
        var native = get_native ();
        if (picture == null || native == null) return "";
        var drawing = new Gtk.Snapshot ();
        picture.snapshot (drawing, SIZE, SIZE);
        var node = drawing.free_to_node ();
        if (node == null) return "";
        var texture = native.get_renderer ().render_texture (node, Graphene.Rect ().init (0, 0, SIZE, SIZE));
        var pixels = new uint8[SIZE * SIZE * 4];
        texture.download (pixels, SIZE * 4);
        double r, g, b;
        if (!Session.strongest_colour (pixels, SIZE, SIZE, SIZE * 4, out r, out g, out b)) return "";
        return "#%02X%02X%02X".printf ((uint) (r * 255), (uint) (g * 255), (uint) (b * 255));
    }
}

/// On the icon's corner: two bars for work that's paused, an exclamation mark for work that failed.
private class TaskSign : Gtk.Widget {
    private Session.WorkState state;

    construct {
        can_target = false;
        visible = false;
        halign = Gtk.Align.END;
        valign = Gtk.Align.END;
        add_css_class ("task-sign");
        set_size_request (14, 14);
    }

    public void show_work (Session.Work? work) {
        visible = work != null && (work.state == Session.WorkState.PAUSED || work.state == Session.WorkState.FAILED);
        if (work != null) state = work.state;
        remove_css_class ("failed");
        if (state == Session.WorkState.FAILED) add_css_class ("failed");
        queue_draw ();
    }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        Gdk.RGBA dark = { 0.05f, 0.05f, 0.06f, 1 }, mark = state == Session.WorkState.FAILED ? Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 1 } : dark;
        var c = get_color ();
        // enamel in a metal rim, lit from above
        disc (s, 0, w, h, dark, dark);
        disc (s, 0.75f, w, h, { 0.93f, 0.93f, 0.95f, 1 }, { 0.42f, 0.42f, 0.46f, 1 });
        disc (s, 1.75f, w, h, { c.red + (1 - c.red) * 0.18f, c.green + (1 - c.green) * 0.18f, c.blue + (1 - c.blue) * 0.18f, 1 },
              { c.red * 0.78f, c.green * 0.78f, c.blue * 0.78f, 1 });
        float x = w / 2, y = h / 2;
        if (state == Session.WorkState.FAILED) {
            s.append_color (mark, Graphene.Rect ().init (x - 1, y - 4, 2, 5));
            s.append_color (mark, Graphene.Rect ().init (x - 1, y + 2, 2, 2));
        } else {
            s.append_color (mark, Graphene.Rect ().init (x - 3, y - 3, 2, 6));
            s.append_color (mark, Graphene.Rect ().init (x + 1, y - 3, 2, 6));
        }
    }

    private static void disc (Gtk.Snapshot s, float inset, float w, float h, Gdk.RGBA above, Gdk.RGBA below) {
        var r = Graphene.Rect ().init (inset, inset, w - 2 * inset, h - 2 * inset);
        s.push_rounded_clip (Gsk.RoundedRect ().init_from_rect (r, r.size.width / 2));
        Gsk.ColorStop[] shade = { { 0, above }, { 1, below } };
        s.append_linear_gradient (r, { 0, inset }, { 0, h - inset }, shade);
        s.pop ();
    }
}

/// The parts of one button that work changes.
private class TaskFace : Object {
    public Session.TaskItem item;
    public Gtk.Widget button;
    public TaskLight light;
    public TaskSign sign;
    public string tip = "";
}

}
