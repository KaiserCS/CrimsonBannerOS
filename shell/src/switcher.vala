// SPDX-License-Identifier: GPL-3.0-or-later
// Alt+Tab (the C# shell's WindowSwitcher.cs): the windows of the desktop in use (or every desktop's), most recently
// used first. Hold Alt and press Tab (Shift+Tab, or the arrows) to move, let go of Alt to switch, Esc to cancel; a
// click on a window switches too. redstar-comp gives the shell every key while it's open ("key switcher-…"). A quick
// Alt+Tab switches without showing anything, so it doesn't flash.
//
// Two styles (Settings → Windows & desktops, AltTabStyle):
//   standard  a row of sources in a sunk bus on raised glass, in the middle of the screen (WindowCard, small), the
//             chosen one pressed in, and under the row a readout with the chosen window's whole title, its desktop
//             (when every desktop's windows are shown) and where it is in the list. Past what fits, the row scrolls to
//             keep the chosen one in the middle.
//   stack     the windows standing in a deep stack across the screen, turned towards you, the chosen one in front
//             (StackView); Tab rolls the front one to the back. The same readout under it.
// Either way the windows are a list for a screen reader, the chosen one selected.
namespace Shell {

public class Switcher : Gtk.Window {
    public const string TITLE = "Crimson Banner window switcher";
    private const int SHOW_AFTER = 120;           // ms: Alt held this long, it shows
    private const int SOURCE_W = 180;             // a source in the row, bezel included
    private const int SOURCE_GAP = 10;

    private unowned Desk desk;
    private Session.Win[] wins;
    private WindowCard[] sources = {};
    private StackView? stack = null;
    private Gtk.ScrolledWindow? row_scroll = null;
    private Gtk.Widget? fade_start = null;
    private Gtk.Widget? fade_end = null;
    private Gtk.Image readout_icon = new Gtk.Image ();
    private Gtk.Label readout_title = new Gtk.Label ("");
    private Gtk.Label readout_where = new Gtk.Label ("");
    private Gtk.Label readout_pos = new Gtk.Label ("");
    private bool all_desktops;
    private string style;
    private Gtk.Box readout;
    private int at;
    private uint show_later = 0;

    /// The window a tile was clicked on (the switcher closes and switches).
    public signal void picked (Session.Win w);

    /// style: "standard" or "stack"; all_desktops: every desktop's windows are listed, so each says where it is.
    public Switcher (Desk desk, Session.Win[] wins, int at, string style = "standard", bool all_desktops = false) {
        Object (application: desk, title: TITLE, decorated: false, resizable: false);
        this.desk = desk;
        this.wins = wins;
        this.at = at;
        this.all_desktops = all_desktops;
        add_css_class ("crimson-switcher");

        this.style = style;
        readout = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        readout.add_css_class ("sw-readout");
        readout_icon.pixel_size = 26;
        readout.append (readout_icon);
        readout_title.add_css_class ("sw-title");
        readout_title.xalign = 0;
        readout_title.hexpand = true;
        readout_title.ellipsize = Pango.EllipsizeMode.END;
        readout_title.max_width_chars = 40;
        readout.append (readout_title);
        readout_where.add_css_class ("sw-where");
        readout.append (readout_where);
        readout_pos.add_css_class ("sw-pos");
        readout.append (readout_pos);

    }

    private void build_row (Gtk.Box readout) {
        var row = (Gtk.Box) Object.new (typeof (Gtk.Box), "orientation", Gtk.Orientation.HORIZONTAL, "spacing", SOURCE_GAP,
                                        "accessible-role", Gtk.AccessibleRole.LIST);
        row.update_property (Gtk.AccessibleProperty.LABEL, "Windows", -1);
        for (int i = 0; i < wins.length; i++) {
            var card = new WindowCard (desk, wins[i], WindowCard.Size.SOURCE, SOURCE_W, i == 0, false);
            card.body.focusable = false;
            int n = i;
            card.body.clicked.connect (() => { this.at = n; picked (wins[n]); });
            row.append (card);
            sources += card;
        }
        // as many as fit across most of the screen; past that the row scrolls
        int screen_w = 1440;
        var mons = Gdk.Display.get_default ().get_monitors ();
        if (mons.get_n_items () > 0) screen_w = ((Gdk.Monitor) mons.get_item (0)).get_geometry ().width;
        int fit = int.max (1, (int) ((screen_w * 0.88 - 48) / (SOURCE_W + SOURCE_GAP)));
        int shown = int.min (wins.length, fit);
        row_scroll = new Gtk.ScrolledWindow ();
        row_scroll.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        row_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        row_scroll.propagate_natural_height = true;
        row_scroll.set_size_request (shown * SOURCE_W + (shown - 1) * SOURCE_GAP, -1);
        row_scroll.child = row;
        var bus = new Gtk.Overlay ();
        bus.add_css_class ("sw-bus");
        bus.child = row_scroll;
        if (wins.length > shown) {
            var s = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            s.add_css_class ("sw-fade");
            s.add_css_class ("start");
            s.halign = Gtk.Align.START;
            s.set_size_request (56, -1);
            s.can_target = false;
            bus.add_overlay (s);
            var e = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            e.add_css_class ("sw-fade");
            e.add_css_class ("end");
            e.halign = Gtk.Align.END;
            e.set_size_request (56, -1);
            e.can_target = false;
            bus.add_overlay (e);
            fade_start = s;
            fade_end = e;
            row_scroll.hadjustment.notify["value"].connect (fades);
            // laid out (or out again): the chosen one back in the middle
            row_scroll.hadjustment.changed.connect (centre);
        }
        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        frame.add_css_class ("switch-frame");
        frame.add_css_class ("sw-standard");
        frame.append (bus);
        frame.append (readout);
        child = frame;
    }

    private void build_stack (Gtk.Box readout) {
        add_css_class ("stack");
        stack = new StackView (desk, wins, at, desk.settings.reduce_motion);
        stack.picked.connect ((n) => { this.at = n; picked (wins[n]); });
        var over = new Gtk.Overlay ();
        over.child = stack;
        readout.add_css_class ("pill");
        readout.halign = Gtk.Align.CENTER;
        readout.valign = Gtk.Align.END;
        readout.margin_bottom = 76;
        over.add_overlay (readout);
        child = over;
    }

    /// Shown a moment later, unless Alt was let go already (then it's closed before anyone sees it).
    public void open () {
        // the stack needs a renderer that draws in 3D; where the desktop draws with Cairo (no GPU, or Graphics:
        // software) the row stands in
        if (style == "stack" && !cairo_only ()) build_stack (readout);
        else build_row (readout);
        highlight ();
        if (stack != null) {
            resizable = true;
            if (desk.comp.connected) desk.comp.role ("bare", TITLE);
            fullscreen ();
        } else if (desk.comp.connected) desk.comp.role ("panel", TITLE, 0);
        show_later = Timeout.add (SHOW_AFTER, () => { show_later = 0; present (); return Source.REMOVE; });
    }

    private bool cairo_only () {
        foreach (var w in desk.get_windows ()) {
            var r = w.get_renderer ();
            if (r != null) return r is Gsk.CairoRenderer;
        }
        return false;
    }

    public void move (int by) {
        at = Session.Switching.step (at, by, wins.length);
        if (stack != null) stack.roll (at, by);
        highlight ();
    }

    public Session.Win? chosen () { return at >= 0 && at < wins.length ? wins[at] : null; }

    public void finish () {
        if (show_later != 0) { Source.remove (show_later); show_later = 0; }
        destroy ();
    }

    private void highlight () {
        for (int i = 0; i < sources.length; i++) sources[i].set_chosen (i == at);
        var w = chosen ();
        if (w == null) return;
        var icon = desk.window_icon (w, 26);
        readout_icon.paintable = icon.paintable;
        if (icon.paintable == null) readout_icon.icon_name = icon.icon_name;
        readout_title.label = w.title != "" ? w.title : w.app_id;
        var ds = desk.comp.desktops;
        int on = ds.desk_of (w.id);
        string where = "";
        if (all_desktops && ds.count > 1) where = on < 0 ? "Every desktop" : ds.name (on);
        readout_where.label = where;
        readout_where.visible = where != "";
        readout_pos.label = "%d of %d".printf (at + 1, wins.length);
        update_property (Gtk.AccessibleProperty.DESCRIPTION, readout_title.label, -1);
        if (row_scroll != null) Idle.add (() => { centre (); return Source.REMOVE; });
    }

    /// The chosen source in the middle of the row, as near as the ends allow.
    private void centre () {
        if (row_scroll == null || at >= sources.length) return;
        var adj = row_scroll.hadjustment;
        double mid = at * (SOURCE_W + SOURCE_GAP) + SOURCE_W / 2.0;
        adj.value = (mid - adj.page_size / 2).clamp (adj.lower, double.max (adj.lower, adj.upper - adj.page_size));
        fades ();
    }

    private void fades () {
        if (row_scroll == null || fade_start == null) return;
        var adj = row_scroll.hadjustment;
        fade_start.visible = adj.value > adj.lower + 1;
        fade_end.visible = adj.value < adj.upper - adj.page_size - 1;
    }
}

/// Alt+Tab's Stack style: each window at its own shape under a title bar, standing in a deep stack turned towards the
/// viewer, the chosen one in front and each further one darker. Each is placed with a 3D transform when it's laid out
/// (Gsk.Transform's perspective and rotate_3d), so it is still a widget: its picture keeps coming from redstar-comp, and
/// a click finds it. A roll eases over 200 ms, or jumps when motion is reduced.
public class StackView : Gtk.Widget {
    private const int DEPTH = 7;                 // windows drawn, the front one included
    private const int ROLL_MS = 200;

    private StackCard[] cards = {};
    private int at;
    private double[] from = {};
    private double[] to = {};
    private int64 started = 0;
    private uint tick = 0;
    private bool still;
    private int rolled_by = 0;
    private double scale = 1;                     // the pictures' width against the 600 px the depths were made for

    public signal void picked (int index);

    public StackView (Desk desk, Session.Win[] wins, int at, bool reduce_motion) {
        Object (accessible_role: Gtk.AccessibleRole.LIST);
        this.at = at;
        this.still = reduce_motion;
        hexpand = vexpand = true;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("sw-stack");
        update_property (Gtk.AccessibleProperty.LABEL, "Windows", -1);
        // the windows as large as the screen allows: the front one takes up most of it
        int screen_w = 1440, screen_h = 900;
        var mons = Gdk.Display.get_default ().get_monitors ();
        if (mons.get_n_items () > 0) {
            var g = ((Gdk.Monitor) mons.get_item (0)).get_geometry ();
            screen_w = g.width;
            screen_h = g.height;
        }
        int pw, ph;
        Session.Switching.stack_picture (screen_w, screen_h, out pw, out ph);
        scale = pw / 600.0;
        for (int i = 0; i < wins.length; i++) {
            var c = new StackCard (desk, wins[i], pw, ph);
            int n = i;
            c.clicked.connect (() => picked (n));
            // a window's new picture: the whole stack drawn again, since what changed is seen through a 3D transform
            c.updated.connect (() => queue_draw ());
            c.set_parent (this);
            c.set_chosen (i == at);
            cards += c;
        }
        place (at);
        foreach (var d in to) from += d;
        restack ();
        destroy.connect (() => { if (tick != 0) { remove_tick_callback (tick); tick = 0; } });
    }

    public override void dispose () {
        foreach (var c in cards) c.unparent ();
        cards = {};
        base.dispose ();
    }

    /// Each window's depth: 0 in front, then behind it in Alt+Tab's order, round the end.
    private void place (int front) {
        to = {};
        int n = cards.length;
        for (int i = 0; i < n; i++) to += (double) (((i - front) % n + n) % n);
    }

    public void roll (int now_at, int by) {
        from = current ();
        at = now_at;
        rolled_by = by;
        place (at);
        for (int i = 0; i < cards.length; i++) cards[i].set_chosen (i == at);
        restack ();
        if (still || get_frame_clock () == null) { from = to; queue_allocate (); return; }
        started = get_frame_clock ().get_frame_time ();
        if (tick == 0) tick = add_tick_callback ((w, clock) => {
            queue_allocate ();
            if (progress () >= 1) { tick = 0; from = to; return Source.REMOVE; }
            return Source.CONTINUE;
        });
    }

    private double progress () {
        if (started == 0 || get_frame_clock () == null) return 1;
        double t = (get_frame_clock ().get_frame_time () - started) / (ROLL_MS * 1000.0);
        return t.clamp (0, 1);
    }

    private double[] current () {
        double t = ease (progress ());
        double[] r = {};
        for (int i = 0; i < cards.length; i++) r += depth_at (i, t);
        return r;
    }

    private static double ease (double t) { return 1 - Math.pow (1 - t, 3); }

    /// Where window i stands part way through a roll. The one going from the front to the back (or the back to the
    /// front) passes out past the front, fading, rather than through the others.
    private double depth_at (int i, double t) {
        if (i >= from.length || i >= to.length) return 0;
        double a = from[i], b = to[i];
        if (Math.fabs (b - a) <= 1.01) return a + (b - a) * t;
        if (rolled_by > 0) return t < 1 ? -t : b;          // front → back: out towards the viewer
        return t < 1 ? -(1 - t) : b;                        // back → front: in from the viewer
    }

    /// The draw order: back to front.
    private void restack () {
        int[] order = {};
        for (int i = 0; i < cards.length; i++) order += i;
        // deepest first (a handful of windows: a simple sort)
        for (int i = 1; i < order.length; i++)
            for (int j = i; j > 0 && to[order[j]] > to[order[j - 1]]; j--) { int x = order[j]; order[j] = order[j - 1]; order[j - 1] = x; }
        Gtk.Widget? prev = null;
        foreach (var i in order) {
            cards[i].insert_after (this, prev);
            prev = cards[i];
        }
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_b, out int nat_b) {
        min = nat = 0;
        min_b = nat_b = -1;
        foreach (var c in cards) { int m, n, mb, nb; c.measure (o, -1, out m, out n, out mb, out nb); }
    }

    public override void size_allocate (int width, int height, int baseline) {
        double t = ease (progress ());
        // the vanishing point, and the front window's centre
        float vx = width * 0.30f, vy = height * 0.38f;
        float fx = width * 0.58f, fy = height * 0.47f;
        for (int i = 0; i < cards.length; i++) {
            var c = cards[i];
            double d = depth_at (i, t);
            bool shown = d > -1 && d < DEPTH;
            // changed only when it changes: setting it queues a new layout, and doing so every layout never ends
            if (c.get_child_visible () != shown) c.set_child_visible (shown);
            if (!shown) continue;
            int cw, ch, m, mb, nb;
            c.measure (Gtk.Orientation.HORIZONTAL, -1, out m, out cw, out mb, out nb);
            c.measure (Gtk.Orientation.VERTICAL, cw, out m, out ch, out mb, out nb);
            float x = fx - vx - (float) (d * width * 0.105), y = fy - vy - (float) (d * height * 0.06);
            // the depth and the eye's distance grow with the windows, so a larger stack is the same shape, only
            // larger: with a fixed eye a wide window's near edge comes so close that it runs off the screen
            float z = (float) (-d * 230 * scale);
            var tr = new Gsk.Transform ()
                .translate ({ vx, vy })
                .perspective ((float) (1300 * scale))
                .translate_3d ({ x, y, z })
                .rotate_3d (-28, Graphene.Vec3.y_axis ())
                .translate ({ -cw / 2.0f, -ch / 2.0f });
            c.shade (d < 0 ? 0 : double.min (0.4, d * 0.07), d < 0 ? 1 + d : 1);
            c.allocate (cw, ch, -1, tr);
        }
    }
}

/// One window in the stack: a title bar like the window's own (the accent's rule on the front one) over its picture.
public class StackCard : Gtk.Button {
    private Gtk.Widget dim = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);

    /// Its window's picture changed.
    public signal void updated ();

    public StackCard (Desk desk, Session.Win w, int width, int height) {
        Object (accessible_role: Gtk.AccessibleRole.LIST_ITEM);
        add_css_class ("stack-card");
        focusable = false;
        string shown = w.title != "" ? w.title : w.app_id;
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("stack-bar");
        bar.append (desk.window_icon (w, 16));
        var t = new Gtk.Label (shown);
        t.ellipsize = Pango.EllipsizeMode.END;
        t.xalign = 0;
        t.hexpand = true;
        bar.append (t);
        var pic = new WindowPicture (desk, w, width, height, desk.window_icon (w, 64));
        pic.own_shape = true;
        pic.updated.connect (() => updated ());
        pic.add_css_class ("stack-screen");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.append (bar);
        box.append (pic);
        var over = new Gtk.Overlay ();
        over.child = box;
        dim.add_css_class ("stack-dim");
        dim.can_target = false;
        over.add_overlay (dim);
        child = over;
        update_property (Gtk.AccessibleProperty.LABEL, shown, -1);
    }

    /// Darker the further back (dark 0–1); see-through while it passes the front (alpha).
    public void shade (double dark, double alpha) {
        if (dim.opacity != dark) dim.opacity = dark;
        double a = alpha.clamp (0, 1);
        if (opacity != a) opacity = a;
    }

    public void set_chosen (bool on) {
        if (on) add_css_class ("chosen");
        else remove_css_class ("chosen");
        update_state (Gtk.AccessibleState.SELECTED, on, -1);
    }
}

}
