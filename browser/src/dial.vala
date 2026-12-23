// SPDX-License-Identifier: GPL-3.0-or-later
// Turning back the dial: the scale under the address becomes the day, from its first tabs to now. The needle, dragged or moved with
// the arrow keys, stops at each time the tabs changed, and under it is what was open then.
namespace Online {

/// The scale as a day. At rest it's only the strip along the bottom of the tuner, where a drag begins.
public class Dial : Gtk.Widget {
    public signal void turned ();           // the needle is at another moment
    public signal void wanted ();           // pressed at rest: it should come on
    public signal void left ();             // Escape
    public signal void enter_list ();
    public signal void open_all ();
    private const int EDGE = 14;            // as the tuner's own scale
    private const int STRIP = 14;
    public DialRecord record;
    public int chosen = -1;                 // the moment the needle is at
    public bool on { get; private set; default = false; }
    public bool clock24;
    private int64 now;
    private int64 from;
    private int64 to = 1;
    private double pointer = -1;            // where it's being dragged, 0–1
    private Gtk.GestureDrag drag = new Gtk.GestureDrag ();

    static construct {
        set_css_name ("dial");
        set_accessible_role (Gtk.AccessibleRole.SLIDER);
    }

    public Dial () {
        hexpand = true;
        cursor = new Gdk.Cursor.from_name ("ew-resize", null);
        update_property (Gtk.AccessibleProperty.LABEL, "Dial", -1);
        update_property (Gtk.AccessibleProperty.ORIENTATION, Gtk.Orientation.HORIZONTAL, -1);
        rest ();
        drag.drag_begin.connect ((x, y) => {
            if (!on) wanted ();
            if (!on) { drag.set_state (Gtk.EventSequenceState.DENIED); return; }
            drag.set_state (Gtk.EventSequenceState.CLAIMED);
            grab_focus ();
            follow (x);
        });
        drag.drag_update.connect ((dx, dy) => {
            double x = 0, y = 0;
            if (on && drag.get_start_point (out x, out y)) follow (x + dx);
        });
        drag.drag_end.connect (() => { pointer = -1; queue_draw (); });
        add_controller (drag);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => on && (mods & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) == 0 && press (key));
        add_controller (keys);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.DISCRETE);
        wheel.scroll.connect ((dx, dy) => { if (on && dy != 0) step (dy > 0 ? 1 : -1); return on; });
        add_controller (wheel);
        notify["has-focus"].connect (queue_draw);
    }

    private void rest () {
        on = false;
        pointer = -1;
        focusable = false;
        valign = Gtk.Align.END;
        tooltip_text = "Turn back the dial (Ctrl+Shift+H)";
        update_state (Gtk.AccessibleState.HIDDEN, true, -1);
    }

    /// The scale becomes the last day there is, with the needle at now.
    public void come_on (int64 now, bool clock24) {
        this.now = now;
        this.clock24 = clock24;
        on = true;
        focusable = true;
        valign = Gtk.Align.FILL;
        tooltip_text = null;
        update_state (Gtk.AccessibleState.HIDDEN, false, -1);
        chosen = -1;
        choose (record.moments.length - 1);
        if (record.moments.length == 0) turned ();
        queue_resize ();
    }

    public void go_off () {
        rest ();
        queue_resize ();
    }

    /// The needle to moment `i`, and the scale to its day.
    public void choose (int i) {
        if (i < 0 || i >= record.moments.length || i == chosen) return;
        chosen = i;
        record.span (i, now, out from, out to);
        int first, last;
        record.day_of (i, out first, out last);
        update_property (Gtk.AccessibleProperty.VALUE_MIN, 1.0, -1);
        update_property (Gtk.AccessibleProperty.VALUE_MAX, (double) (last - first + 1), -1);
        update_property (Gtk.AccessibleProperty.VALUE_NOW, (double) (i - first + 1), -1);
        update_property (Gtk.AccessibleProperty.VALUE_TEXT, said (), -1);
        queue_draw ();
        turned ();
    }

    public void step (int by) { choose ((chosen + by).clamp (0, record.moments.length - 1)); }

    /// The day before this one, at its last moment; or the one after, at its first.
    public void step_day (int by) {
        if (!has_day (by)) return;
        int first, last;
        record.day_of (chosen, out first, out last);
        choose (by < 0 ? first - 1 : last + 1);
    }
    public bool has_day (int by) {
        if (chosen < 0) return false;
        int first, last;
        record.day_of (chosen, out first, out last);
        return by < 0 ? first > 0 : last < record.moments.length - 1;
    }

    public bool press (uint key) {
        switch (key) {
        case Gdk.Key.Left: case Gdk.Key.KP_Left: step (-1); return true;
        case Gdk.Key.Right: case Gdk.Key.KP_Right: step (1); return true;
        case Gdk.Key.Page_Up: case Gdk.Key.KP_Page_Up: hour (-1); return true;
        case Gdk.Key.Page_Down: case Gdk.Key.KP_Page_Down: hour (1); return true;
        case Gdk.Key.Home: case Gdk.Key.KP_Home: end (true); return true;
        case Gdk.Key.End: case Gdk.Key.KP_End: end (false); return true;
        case Gdk.Key.Down: case Gdk.Key.KP_Down: case Gdk.Key.Tab: enter_list (); return true;
        case Gdk.Key.Return: case Gdk.Key.KP_Enter: open_all (); return true;
        case Gdk.Key.Escape: left (); return true;
        }
        return false;
    }

    /// An hour back or on, and at least to the next moment.
    private void hour (int by) {
        if (chosen < 0) return;
        int64 goal = record.moments[chosen].at + by * 3600;
        int i = chosen + by;
        while (i > 0 && i < record.moments.length - 1 && (by < 0 ? record.moments[i].at > goal : record.moments[i].at < goal)) i += by;
        choose (i.clamp (0, record.moments.length - 1));
    }

    private void end (bool first_one) {
        if (chosen < 0) return;
        int first, last;
        record.day_of (chosen, out first, out last);
        choose (first_one ? first : last);
    }

    private void follow (double x) {
        if (chosen < 0) return;
        pointer = ((x - EDGE) / double.max (1, get_width () - 2 * EDGE)).clamp (0, 1);
        queue_draw ();
        choose (record.moment_at (from + (int64) (pointer * (to - from)), chosen));
    }

    /// "This morning, 10:42 AM, 6 tabs".
    public string said () {
        if (chosen < 0) return "Nothing yet";
        var m = record.moments[chosen];
        return "%s, %s, %s".printf (DialRecord.part_of_day (m.at, now), DialRecord.clock (m.at, clock24), count ());
    }
    public string count () {
        int n = chosen < 0 ? 0 : record.moments[chosen].pages.length;
        return n == 1 ? "1 tab" : "%d tabs".printf (n);
    }
    public string time () { return chosen < 0 ? "" : DialRecord.clock (record.moments[chosen].at, clock24); }
    public string when () { return chosen < 0 ? "" : DialRecord.part_of_day (record.moments[chosen].at, now); }

    protected override void measure (Gtk.Orientation o, int size, out int min, out int nat, out int min_base, out int nat_base) {
        min = nat = o == Gtk.Orientation.VERTICAL ? STRIP : 0;
        min_base = nat_base = -1;
    }

    private double place (int64 t) { return EDGE + ((double) (t - from) / (to - from)).clamp (0, 1) * (get_width () - 2 * EDGE); }

    protected override void snapshot (Gtk.Snapshot s) {
        int w = get_width (), h = get_height ();
        if (!on || w <= 2 * EDGE) return;
        var ink = get_color ();
        if (chosen < 0) { s.append_color (faint (ink, 0.4f), rect (EDGE, h - 8, w - 2 * EDGE, 1)); return; }
        // the hours, with their numbers where there's room, and the quarters between them
        double hour = (w - 2 * EDGE) * 3600.0 / (to - from);
        int each = hour >= 44 ? 1 : hour >= 22 ? 2 : hour >= 11 ? 4 : 8;
        double free = 0;
        for (int64 t = from; t <= to; t += 900) {
            bool full = (t - from) % 3600 == 0;
            if (!full && hour < 40) continue;
            double x = place (t);
            s.append_color (faint (ink, full ? 0.65f : 0.3f), rect (x, h - (full ? 10 : 7), 1, full ? 6 : 3));
            int o = new DateTime.from_unix_local (t).get_hour ();
            if (!full || o % each != 0) continue;
            string number = clock24 ? "%d".printf (o) : "%d".printf ((o + 11) % 12 + 1);
            if (!clock24 && (o % 12 == 0 || free == 0)) number += o < 12 ? " AM" : " PM";
            var words = create_pango_layout (number);
            int tw, th;
            words.get_pixel_size (out tw, out th);
            double left = (x - tw / 2.0).clamp (4, w - 4 - tw);
            if (left < free) continue;
            free = left + tw + 6;
            s.save ();
            s.translate (point (left, h - 11 - th));
            s.append_layout (words, faint (ink, 0.8f));
            s.restore ();
        }
        // where the tabs changed
        int first, last;
        record.day_of (chosen, out first, out last);
        var needle = Gdk.RGBA ();
        needle.parse (get_root () != null && ((Gtk.Widget) get_root ()).has_css_class ("high-contrast") ? "#FFD700" : "#FF6B72");
        for (int i = first; i <= last; i++) s.append_color (faint (needle, 0.75f), rect (place (record.moments[i].at) - 1, h - 4, 2, 3));
        // the needle: under the pointer while it's dragged, and then at the moment
        double at = pointer >= 0 ? EDGE + pointer * (w - 2 * EDGE) : place (record.moments[chosen].at);
        s.append_color (faint (needle, 0.3f), rect (at - 3, h - 24, 6, 23));
        s.append_color (needle, rect (at - 1, h - 24, 2, 23));
    }

    private static Gdk.RGBA faint (Gdk.RGBA c, float by) { var f = c; f.alpha *= by; return f; }
    private static Graphene.Point point (double x, double y) { var p = Graphene.Point (); p.init ((float) x, (float) y); return p; }
    private static Graphene.Rect rect (double x, double y, double w, double h) {
        var r = Graphene.Rect ();
        r.init ((float) x, (float) y, (float) w, (float) h);
        return r;
    }
}

/// Under the dial: the tabs that were open.
public class DialTabs : Gtk.Popover {
    public signal void open_one (string url, bool behind);
    public signal void open_all ();
    public signal void left ();
    public signal void back_to_dial ();
    private Dial dial;
    private Gtk.Widget under;
    private Gtk.Label heading = new Gtk.Label (null);
    private Gtk.Button before = new Gtk.Button.from_icon_name ("go-previous-symbolic");
    private Gtk.Button after = new Gtk.Button.from_icon_name ("go-next-symbolic");
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Label nothing = Crimson.muted ("");
    private Gtk.Button all = Crimson.pill ("Open All in a New Window", true);
    private Gtk.Button now = Crimson.pill ("Back to Now");

    private class Row : Gtk.ListBoxRow {
        public string url;
        public Row (DialPage p, bool open) {
            url = p.url;
            var name = p.title != "" ? p.title : p.url;
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            words.hexpand = true;
            var title = new Gtk.Label (name);
            var line = Crimson.muted (host (p.url) != "" ? host (p.url) : p.url.has_prefix ("file:") ? "On this computer" : p.url);
            foreach (var l in new Gtk.Label[] { title, line }) {
                l.xalign = 0;
                l.wrap = false;
                l.ellipsize = Pango.EllipsizeMode.END;
                words.append (l);
            }
            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            box.append (words);
            if (open) box.append (Crimson.muted ("Open now"));
            child = box;
            tooltip_text = p.url;
            update_property (Gtk.AccessibleProperty.LABEL, name + ", " + line.label + (open ? ", open now" : ""), -1);
        }
    }

    public DialTabs (Dial dial, Gtk.Widget under) {
        this.dial = dial;
        this.under = under;
        autohide = false;
        has_arrow = false;
        position = Gtk.PositionType.BOTTOM;
        add_css_class ("finds");
        add_css_class ("dial-tabs");
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        top.add_css_class ("dial-top");
        heading.xalign = 0;
        heading.hexpand = true;
        heading.ellipsize = Pango.EllipsizeMode.END;
        heading.add_css_class ("heading");
        top.append (heading);
        name_key (before, "The day before");
        name_key (after, "The day after");
        before.clicked.connect (() => dial.step_day (-1));
        after.clicked.connect (() => dial.step_day (1));
        top.append (before);
        top.append (after);
        list.selection_mode = Gtk.SelectionMode.NONE;
        list.update_property (Gtk.AccessibleProperty.LABEL, "Tabs open then", -1);
        list.row_activated.connect ((r) => open_one (((Row) r).url, false));
        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.released.connect ((n, x, y) => {
            var r = list.get_row_at_y ((int) y) as Row;
            if (r != null) open_one (r.url, true);
        });
        list.add_controller (middle);
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.propagate_natural_height = true;
        scroll.max_content_height = 340;
        scroll.child = list;
        nothing.wrap = true;
        nothing.xalign = 0;
        nothing.max_width_chars = 46;
        nothing.add_css_class ("dial-nothing");
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        keys.add_css_class ("dial-keys");
        keys.halign = Gtk.Align.END;
        now.clicked.connect (() => left ());
        all.clicked.connect (() => open_all ());
        keys.append (now);
        keys.append (all);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        box.append (top);
        box.append (scroll);
        box.append (nothing);
        box.append (keys);
        child = box;
        var press = new Gtk.EventControllerKey ();
        press.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        press.key_pressed.connect ((key, code, mods) => {
            if (key == Gdk.Key.Escape) { left (); return true; }
            var first = list.get_row_at_index (0);
            if (key == Gdk.Key.Up && first != null && first.has_focus) { back_to_dial (); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (press);
        set_parent (under);
    }

    private static void name_key (Gtk.Button b, string name) {
        b.add_css_class ("flat");
        b.tooltip_text = name;
        b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
    }

    /// What was open at the dial's moment. `open`: what is now.
    public void show_moment (GenericSet<string> open, bool remembers) {
        Gtk.Widget? old;
        while ((old = list.get_first_child ()) != null) list.remove (old);
        bool some = dial.chosen >= 0;
        if (some) foreach (var p in dial.record.moments[dial.chosen].pages) list.append (new Row (p, p.url in open));
        heading.label = some ? new DateTime.from_unix_local (dial.record.moments[dial.chosen].at).format ("%A, %-d %B") : "Turn back the dial";
        scroll.visible = all.visible = before.visible = after.visible = some;
        scroll.vadjustment.value = 0;
        nothing.visible = !some || !remembers;
        if (!remembers) nothing.label = "Remember History is off, so the tabs you open aren't being remembered here.";
        else nothing.label = "The tabs you have open are remembered here for a week, on this computer only. Come back once you've opened a few.";
        before.sensitive = dial.has_day (-1);
        after.sensitive = dial.has_day (1);
        child.width_request = int.max (260, int.min (560, under.get_width () - 24));
        popup ();
    }

    public void focus_list () {
        var r = list.get_row_at_index (0);
        if (r != null) r.grab_focus (); else now.grab_focus ();
    }

    /// For the self-test.
    public string rows () {
        var out = new StringBuilder ();
        for (int i = 0; list.get_row_at_index (i) != null; i++) out.append (((Row) list.get_row_at_index (i)).url + "\n");
        return out.str;
    }
    public string words { get { return nothing.visible ? nothing.label : ""; } }
    public void press_all () { all.clicked (); }
}

}
