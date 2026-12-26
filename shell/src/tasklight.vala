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
        var shape = Gsk.RoundedRect ().init_from_rect (all, 8);
        s.push_rounded_clip (shape);
        if (fraction >= 0) wash (s, all);
        if ((button.get_state_flags () & Gtk.StateFlags.PRELIGHT) != 0) glow (s, all);
        s.pop ();
    }

    private void wash (Gtk.Snapshot s, Graphene.Rect all) {
        var c = get_color ();
        var done = Graphene.Rect ().init (all.origin.x, all.origin.y, (float) (all.size.width * fraction), all.size.height);
        c.alpha = state == Session.WorkState.UNDER_WAY ? 0.42f : 0.50f;
        s.append_color (c, done);
        // the glass over it, lit from above, and a lit edge where the work has got to
        Gsk.ColorStop[] gloss = { { 0, { 1, 1, 1, 0.22f } }, { 0.5f, { 1, 1, 1, 0.05f } }, { 0.5f, { 1, 1, 1, 0 } }, { 1, { 1, 1, 1, 0 } } };
        s.append_linear_gradient (done, { all.origin.x, all.origin.y }, { all.origin.x, all.origin.y + all.size.height }, gloss);
        if (fraction > 0 && fraction < 1)
            s.append_color ({ 1, 1, 1, 0.55f }, Graphene.Rect ().init (done.origin.x + done.size.width - 1, all.origin.y, 1, all.size.height));
    }

    /// From below, still, under the button's middle.
    private void glow (Gtk.Snapshot s, Graphene.Rect all) {
        var c = colour ();
        Graphene.Point foot = { all.origin.x + all.size.width / 2, all.origin.y + all.size.height };
        Gdk.RGBA strong = c, none = c, core = { (c.red + 1) / 2, (c.green + 1) / 2, (c.blue + 1) / 2, 0.75f }, core_none = core;
        strong.alpha = 0.70f;
        none.alpha = core_none.alpha = 0;
        Gsk.ColorStop[] wide = { { 0, strong }, { 1, none } }, small = { { 0, core }, { 1, core_none } };
        s.append_radial_gradient (all, foot, all.size.width * 0.80f, all.size.height * 0.95f, 0, 1, wide);
        s.append_radial_gradient (all, foot, all.size.width * 0.42f, all.size.height * 0.30f, 0, 1, small);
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
        disc (s, 0, w, h, dark);
        disc (s, 1.5f, w, h, get_color ());
        float x = w / 2, y = h / 2;
        if (state == Session.WorkState.FAILED) {
            s.append_color (mark, Graphene.Rect ().init (x - 1, y - 4, 2, 5));
            s.append_color (mark, Graphene.Rect ().init (x - 1, y + 2, 2, 2));
        } else {
            s.append_color (mark, Graphene.Rect ().init (x - 3, y - 3, 2, 6));
            s.append_color (mark, Graphene.Rect ().init (x + 1, y - 3, 2, 6));
        }
    }

    private static void disc (Gtk.Snapshot s, float inset, float w, float h, Gdk.RGBA c) {
        var r = Graphene.Rect ().init (inset, inset, w - 2 * inset, h - 2 * inset);
        s.push_rounded_clip (Gsk.RoundedRect ().init_from_rect (r, r.size.width / 2));
        s.append_color (c, r);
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
