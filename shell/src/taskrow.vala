// SPDX-License-Identifier: GPL-3.0-or-later
// The taskbar's row of program buttons (taskbar.vala), laid out as a box would lay them out, with the pinned ones
// movable. Hold a pinned button and drag it: it lifts and follows the pointer along the pins, and the others slide
// aside to show where it will go. Let go and it settles into the gap (Esc puts it back). A button can also be drawn
// away from its place and eased back (remember ()), so a pin moved from its menu slides there too. With Reduce
// motion the buttons take their places at once; the held one still follows the pointer. On a taskbar down the side of
// the screen (vertical) the row is a column, and a pin is dragged up and down it.
namespace Shell {

public class TaskRow : Gtk.Widget {
    public const int SPACING = 4;
    private const int64 SLIDE = 150000;          // µs: lifting, and the others making room (the banner's ease)
    private const int64 SETTLE = 200000;         // µs: the let-go button into its place, or back to its own
    private const double LIFT_SCALE = 0.08;      // the held button 8% bigger
    private const double LIFT_RISE = 2;          // and 2 px higher
    private const double BEYOND = 10;            // how far past the first or last pin it gives, pulled harder

    private unowned Session.Settings settings;

    /// How many of the first buttons are pinned, and can be moved among themselves.
    public int pinned { get; set; default = 0; }

    /// Laid out top to bottom (a taskbar at the left or right of the screen), not along a line.
    private bool _vertical = false;
    public bool vertical {
        get { return _vertical; }
        set { if (_vertical == value) return; _vertical = value; queue_resize (); }
    }

    /// A pinned button was dropped in another place: the from-th pinned button is to be the to-th.
    public signal void moved (int from, int to);
    /// A drag ended, moved or not, and its button has settled.
    public signal void released ();

    /// Held, or still settling: the buttons shouldn't be rebuilt under it.
    public bool busy { get { return held != null || settling != null; } }

    private Gtk.Widget? pressed = null;          // pressed on, not yet dragged past the threshold
    private Gtk.Widget? held = null;
    private Gtk.Widget? settling = null;
    private Gtk.Widget? leading = null;          // a pin moved from its menu, drawn over those it slides past
    private int from = 0;                        // the held button's place among the pins
    private int to = 0;                          // where it would go, were it let go now
    private bool cancelled = false;
    private Gtk.GestureDrag drag = new Gtk.GestureDrag ();
    private uint ticking = 0;
    private HashTable<string, double?>? remembered = null;
    private uint generation = 0;                 // counts clear ()s, so remember () waits for the new buttons
    private uint remembered_at = 0;
    private string? lead = null;

    class construct {
        set_css_name ("taskrow");
    }

    public TaskRow (Session.Settings settings) {
        this.settings = settings;
        drag.button = Gdk.BUTTON_PRIMARY;
        // before the button's own click, which claiming the drag cancels (so letting go doesn't open the program)
        drag.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        drag.drag_begin.connect (begin);
        drag.drag_update.connect (update);
        drag.cancel.connect (() => cancelled = true);
        drag.drag_end.connect (() => {
            pressed = null;
            if (held != null) drop (cancelled);
            cancelled = false;
        });
        add_controller (drag);
    }

    public override void dispose () {
        clear ();
        base.dispose ();
    }

    // ── the buttons ──

    public void append (Gtk.Widget button) {
        button.set_data<Glide> ("task-glide", new Glide ());
        button.set_parent (this);
    }

    public void clear () {
        held = settling = pressed = leading = null;
        Gtk.Widget? c;
        while ((c = get_first_child ()) != null) c.unparent ();
        generation++;
    }

    /// Where each button is drawn now, by its key ("task-key"): the buttons put in by the next clear () and
    /// append ()s start there and ease to their own places, the one for `lead` over the rest.
    public void remember (string? lead = null) {
        remembered = new HashTable<string, double?> (str_hash, str_equal);
        remembered_at = generation;
        this.lead = lead;
        for (var c = get_first_child (); c != null; c = c.get_next_sibling ()) {
            var key = c.get_data<string> ("task-key");
            var g = glide (c);
            if (key != null && g != null) remembered[key] = g.place + g.x.value;
        }
    }

    private static Glide? glide (Gtk.Widget c) { return c.get_data<Glide> ("task-glide"); }

    // ── laid out as a box along the row (across, or down when vertical), each button drawn where its glide has it ──

    private Gtk.Orientation along { get { return _vertical ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL; } }

    protected override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                     out int minimum_baseline, out int natural_baseline) {
        minimum = natural = 0;
        minimum_baseline = natural_baseline = -1;
        int n = 0;
        for (var c = get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (!c.should_layout ()) continue;
            int m, nat;
            c.measure (orientation, -1, out m, out nat, null, null);
            if (orientation == along) { minimum += m; natural += nat; n++; }
            else { minimum = int.max (minimum, m); natural = int.max (natural, nat); }
        }
        if (n > 1) { minimum += SPACING * (n - 1); natural += SPACING * (n - 1); }
    }

    // places and glides run from the row's start (its right edge, right to left; its top in a column), as a box's do
    private bool rtl { get { return !_vertical && get_direction () == Gtk.TextDirection.RTL; } }

    /// A transform to `at` along the row and `across` it (the row's length is `length`, the button's `size`).
    private Gsk.Transform to_place (double at, double across, int length, int size) {
        double main = rtl ? length - at - size : at;
        return new Gsk.Transform ().translate (_vertical ? Graphene.Point () { x = (float) across, y = (float) main }
                                                         : Graphene.Point () { x = (float) main, y = (float) across });
    }

    protected override void size_allocate (int width, int height, int baseline) {
        bool fresh = remembered != null && remembered_at != generation;
        // along the row (x, w: across, or down a column) and across it (thick)
        int length = _vertical ? height : width, thick = _vertical ? width : height;
        int x = 0;
        for (var c = get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (!c.should_layout ()) continue;
            int m, w;
            c.measure (along, -1, out m, out w, null, null);
            int cw = _vertical ? thick : w, chh = _vertical ? w : thick;
            var g = glide (c);
            if (g == null) {
                c.allocate (cw, chh, _vertical ? -1 : baseline, to_place (x, 0, length, w));
                x += w + SPACING;
                continue;
            }
            g.place = x;
            g.width = w;
            if (fresh) {
                var key = c.get_data<string> ("task-key");
                double? was = key != null ? remembered[key] : null;
                if (key != null && key == lead) leading = c;
                if (was != null && (double) was != x) {
                    g.x.jump ((double) was - x);
                    ease (g.x, 0, SLIDE);
                }
            }
            double s = 1 + LIFT_SCALE * g.lift.value;
            // lifted: higher on a row; in a column it only grows (rising would move it along the column)
            var t = to_place (x + g.x.value, _vertical ? 0 : -LIFT_RISE * g.lift.value, length, w);
            if (s != 1) {
                t = t.translate ({ cw / 2.0f, chh / 2.0f });
                t = t.scale ((float) s, (float) s);
                t = t.translate ({ -cw / 2.0f, -chh / 2.0f });
            }
            c.allocate (cw, chh, _vertical ? -1 : baseline, t);
            x += w + SPACING;
        }
        if (fresh) { remembered = null; lead = null; tick (); }
    }

    /// The held (or settling, or leading) button drawn over the others it passes; under it, while held, the slot it
    /// will settle into, sunk into the glass.
    protected override void snapshot (Gtk.Snapshot snapshot) {
        var top = held ?? settling ?? leading;
        if (held != null) slot (snapshot);
        for (var c = get_first_child (); c != null; c = c.get_next_sibling ())
            if (c != top) snapshot_child (c, snapshot);
        if (top != null) snapshot_child (top, snapshot);
    }

    /// Where the held pin will go: a well pressed into the taskbar's glass (as the sidebar's and Start's wells are),
    /// fading in as the pin lifts; under high contrast a gold outline (the chosen thing's colour there).
    private void slot (Gtk.Snapshot snapshot) {
        var g = glide (held);
        if (g == null) return;
        var list = pins ();
        int length = _vertical ? get_height () : get_width (), thick = _vertical ? get_width () : get_height ();
        double at = resting (list);
        double main = rtl ? length - at - g.width : at;
        float inset = 3, a = (float) g.lift.value.clamp (0, 1);
        if (a <= 0) return;
        var box = _vertical ? Graphene.Rect ().init (inset, (float) main + inset, thick - 2 * inset, g.width - 2 * inset)
                            : Graphene.Rect ().init ((float) main + inset, inset, g.width - 2 * inset, thick - 2 * inset);
        var r = Graphene.Size ().init (8, 8);
        var round = Gsk.RoundedRect ().init (box, r, r, r, r);
        var root = get_root () as Gtk.Widget;
        if (root != null && root.has_css_class ("high-contrast")) {
            var gold = Gdk.RGBA () { red = 1, green = 0.843f, blue = 0, alpha = a };
            snapshot.append_border (round, { 2, 2, 2, 2 }, { gold, gold, gold, gold });
            return;
        }
        // the lit lip along its lower edge, then the well itself, dark and shadowed from above
        var lip = Gsk.RoundedRect ().init (box.offset_r (0, 1), r, r, r, r);
        snapshot.push_rounded_clip (lip);
        snapshot.append_color ({ 1, 1, 1, 0.10f * a }, lip.bounds);
        snapshot.pop ();
        snapshot.push_rounded_clip (round);
        snapshot.append_color ({ 0, 0, 0, 0.30f * a }, box);
        snapshot.pop ();
        snapshot.append_inset_shadow (round, { 0, 0, 0, 0.55f * a }, 0, 2, 0, 5);
        snapshot.append_border (round, { 1, 1, 1, 1 }, { { 0, 0, 0, 0.35f * a }, { 0, 0, 0, 0.35f * a }, { 0, 0, 0, 0.35f * a }, { 0, 0, 0, 0.35f * a } });
    }

    // ── dragging a pin ──

    private Gtk.Widget[] pins () {
        Gtk.Widget[] list = {};
        for (var c = get_first_child (); c != null && list.length < pinned; c = c.get_next_sibling ())
            if (c.should_layout ()) list += c;
        return list;
    }

    private void begin (double x, double y) {
        pressed = null;
        if (busy) { drag.set_state (Gtk.EventSequenceState.DENIED); return; }
        // the button under the press, if it's a pin (and there's another pin to move it past)
        var w = pick (x, y, Gtk.PickFlags.DEFAULT);
        while (w != null && w.get_parent () != this) w = w.get_parent ();
        var list = pins ();
        if (w == null || list.length < 2 || !(w in list)) { drag.set_state (Gtk.EventSequenceState.DENIED); return; }
        pressed = w;
    }

    private void update (double dx, double dy) {
        if (held == null) {
            if (pressed == null) return;
            int threshold = get_settings ().gtk_dnd_drag_threshold;
            if (dx * dx + dy * dy < threshold * threshold) return;
            // past the threshold: the drag's, not a click
            drag.set_state (Gtk.EventSequenceState.CLAIMED);
            lift (pressed);
            pressed = null;
        }
        follow (_vertical ? dy : rtl ? -dx : dx);
    }

    private void lift (Gtk.Widget button) {
        var list = pins ();
        held = button;
        for (int i = 0; i < list.length; i++) if (list[i] == button) from = to = i;
        held.add_css_class ("held");
        ease (glide (held).lift, 1, SLIDE);
    }

    /// The held button `dx` from its place (within the pins, giving a little past the ends); the others make room.
    private void follow (double dx) {
        var list = pins ();
        var g = glide (held);
        var first = glide (list[0]);
        var last = glide (list[list.length - 1]);
        double lo = first.place - g.place, hi = last.place + last.width - g.width - g.place;
        double x = dx;
        if (x < lo) x = lo - give (lo - x);
        else if (x > hi) x = hi + give (x - hi);
        g.x.jump (x);
        // its place: after every other pin whose middle it has passed
        double middle = g.place + x + g.width / 2.0;
        int k = 0;
        foreach (var c in list) {
            var o = glide (c);
            if (c != held && o.place + o.width / 2.0 < middle) k++;
        }
        if (k != to) { to = k; make_room (list); }
        queue_allocate ();
        tick ();
    }

    /// Past an end the button moves less the further it goes, never more than BEYOND.
    private static double give (double over) { return BEYOND * over / (over + BEYOND * 2); }

    /// The pins as they would be with the held one at `to`: the others eased to their places in that order.
    private void make_room (Gtk.Widget[] list) {
        double x = glide (list[0]).place;
        int at = 0;
        for (int i = 0; i <= list.length; i++) {
            if (at == to) { x += glide (held).width + SPACING; at++; }
            if (i == list.length) break;
            if (list[i] == held) continue;
            var o = glide (list[i]);
            ease (o.x, x - o.place, SLIDE);
            x += o.width + SPACING;
            at++;
        }
    }

    /// Where the held button would rest at `to`.
    private double resting (Gtk.Widget[] list) {
        double x = glide (list[0]).place;
        int at = 0;
        foreach (var c in list) {
            if (at == to) break;
            if (c == held) continue;
            x += glide (c).width + SPACING;
            at++;
        }
        return x;
    }

    private void drop (bool back) {
        var list = pins ();
        if (back) { to = from; make_room (list); }
        var g = glide (held);
        ease (g.x, resting (list) - g.place, SETTLE);
        ease (g.lift, 0, SETTLE);
        settling = held;
        held = null;
        tick ();
    }

    /// Esc while dragging: the button goes back to its place.
    public bool cancel () {
        if (held == null) return false;
        cancelled = true;
        drag.reset ();
        return true;
    }

    // ── easing ──

    private void ease (Tween t, double to, int64 length) {
        var clock = get_frame_clock ();
        if (settings.reduce_motion || clock == null || !get_mapped ()) { t.jump (to); queue_allocate (); return; }
        t.go (to, length, clock.get_frame_time ());
    }

    /// Every glide moved on a frame; when the settling button arrives, the drop is told.
    private void tick () {
        if (ticking == 0 && get_frame_clock () != null && get_mapped ())
            ticking = add_tick_callback ((w, clock) => {
                bool moving = step (clock.get_frame_time ());
                queue_allocate ();
                if (!moving) { ticking = 0; settled (); return Source.REMOVE; }
                return Source.CONTINUE;
            });
        else if (ticking == 0) settled ();
    }

    private bool step (int64 now) {
        bool moving = false;
        for (var c = get_first_child (); c != null; c = c.get_next_sibling ()) {
            var g = glide (c);
            if (g == null) continue;
            if (g.x.step (now)) moving = true;
            if (g.lift.step (now)) moving = true;
        }
        return moving;
    }

    private void settled () {
        leading = null;
        if (settling == null) return;
        // nothing moving now: the button's where it was dropped, the others where they made room
        settling.remove_css_class ("held");
        settling = null;
        if (to != from) moved (from, to);
        released ();
    }
}

/// A value easing from where it is to where it's going (a cubic ease-out, as the banner's), by frame time.
private class Tween {
    public double value = 0;
    private double from = 0;
    private double target = 0;
    private int64 start = -1;
    private int64 length = 1;

    public void jump (double to) { value = from = target = to; start = -1; }

    public void go (double to, int64 length, int64 now) {
        if (start >= 0 && to == target) return;
        if (start < 0 && value == to) return;
        from = value;
        target = to;
        start = now;
        this.length = int64.max (1, length);
    }

    /// Moved on to frame time `now`; true while it hasn't arrived.
    public bool step (int64 now) {
        if (start < 0) return false;
        double t = double.min (1, double.max (0, (now - start) / (double) length));
        value = from + (target - from) * (1 - Math.pow (1 - t, 3));
        if (t >= 1) { start = -1; value = target; return false; }
        return true;
    }
}

/// One button's drawing away from its place: x along the row (down it in a column), and how lifted (0 to 1); and its
/// place and width along the row, from the layout.
private class Glide {
    public Tween x = new Tween ();
    public Tween lift = new Tween ();
    public int place = 0;
    public int width = 0;
}

}
