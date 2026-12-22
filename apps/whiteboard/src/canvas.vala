// SPDX-License-Identifier: GPL-3.0-or-later
// The board on the screen: drawing on it, choosing and moving what's there, and moving about it. What's settled is kept
// as a picture, so a long page doesn't slow the pen.
namespace Whiteboard {

public enum Tool {
    CHOOSE, HAND, PEN, RUBBER, LINE, ARROW, BOX, OVAL, TEXT;

    public Kind kind () {
        switch (this) {
        case LINE: return Kind.LINE;
        case ARROW: return Kind.ARROW;
        case BOX: return Kind.BOX;
        case OVAL: return Kind.OVAL;
        case TEXT: return Kind.TEXT;
        default: return Kind.PEN;
        }
    }
}

public class Canvas : Gtk.DrawingArea {
    public const double[] WIDTHS = { 2, 4, 10 };
    public const double[] LETTERS = { 20, 32, 56 };     // a text's, for each width
    private const double LEAST = 0.05;
    private const double MOST = 8;

    public Board board { get; private set; default = new Board (); }
    public Tool tool { get; private set; default = Tool.PEN; }
    public string colour { get; private set; default = "ink"; }
    public int weight { get; private set; default = 1; }
    public double zoom { get; private set; default = 1; }
    private double x = 0;               // the page's place at the top left
    private double y = 0;
    private bool fitted = false;        // the page has been brought into view since it was opened
    private bool placed = false;        // and the person has moved about or drawn since, so it stays where it is

    private GenericArray<Mark> chosen = new GenericArray<Mark> ();
    private Cairo.ImageSurface? settled = null;         // everything but what's being drawn or moved
    private double[] path = {};         // what's being drawn, or the box choosing
    private double[] pressure = {};     // how hard the pen pressed along it; empty without a pen tablet
    private bool pressing = false;      // a button, a pen or a finger is down, and what it does hasn't been dropped
    private bool turned = false;        // it's the pen's other end, which rubs whatever tool is chosen
    private bool drawing = false;
    private bool moving = false;
    private bool panning = false;
    private bool rubbed = false;
    private double from_x;              // where the drag began: on the page, and the view then
    private double from_y;
    private double was_x;
    private double was_y;
    private double by_x = 0;            // how far what's chosen has been moved
    private double by_y = 0;
    private double pointer_x = 0;
    private double pointer_y = 0;

    /// Something on the board changed.
    public signal void changed ();
    /// The tool, colour, width, view or what's chosen did.
    public signal void moved ();
    /// Words are wanted at a place on the page: a new text, or this one again.
    public signal void write (double x, double y, Mark? mark);

    public Canvas () {
        Object (accessible_role: Gtk.AccessibleRole.IMG, focusable: true);
        hexpand = vexpand = true;
        set_draw_func (draw);
        resize.connect (() => { settled = null; if (!placed) fitted = false; });
        notify["scale-factor"].connect (() => redraw ());

        var drag = new Gtk.GestureDrag ();
        drag.button = 0;
        drag.drag_begin.connect ((sx, sy) => {
            uint b = drag.get_current_button ();
            if (b > 2) { drag.set_state (Gtk.EventSequenceState.DENIED); return; }
            grab_focus ();
            pressure = {};
            turned = false;
            var pen = pen_of (drag);
            if (pen != null) {
                turned = pen.tool_type == Gdk.DeviceToolType.ERASER;
                pressure = { strength (drag, 0) };
            }
            begin (sx, sy, b == 2, (drag.get_current_event_state () & Gdk.ModifierType.SHIFT_MASK) != 0);
        });
        drag.drag_update.connect ((dx, dy) => {
            double sx, sy;
            if (drag.get_start_point (out sx, out sy)) go_on (sx + dx, sy + dy, pressure.length > 0 ? strength (drag, pressure[pressure.length - 1]) : 0, (drag.get_current_event_state () & Gdk.ModifierType.SHIFT_MASK) != 0);
        });
        drag.drag_end.connect (() => finish ());
        drag.cancel.connect (() => drop ());
        add_controller (drag);

        var pinch = new Gtk.GestureZoom ();
        double start = 1, last_x = 0, last_y = 0;
        pinch.begin.connect (() => { drop (); start = zoom; pinch.get_bounding_box_center (out last_x, out last_y); });
        pinch.update.connect (() => {
            double cx, cy;
            if (!pinch.get_bounding_box_center (out cx, out cy)) return;
            pan (last_x - cx, last_y - cy);         // the page goes with the fingers
            zoom_to (start * pinch.get_scale_delta (), cx, cy);
            last_x = cx;
            last_y = cy;
        });
        add_controller (pinch);

        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((mx, my) => { pointer_x = mx; pointer_y = my; });
        add_controller (motion);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
        wheel.scroll.connect ((dx, dy) => {
            var state = wheel.get_current_event_state ();
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) { zoom_to (zoom * Math.pow (1.15, -dy), pointer_x, pointer_y); return true; }
            double step = wheel.get_unit () == Gdk.ScrollUnit.WHEEL ? 60 : 1;
            if ((state & Gdk.ModifierType.SHIFT_MASK) != 0 && dx == 0) pan (dy * step, 0); else pan (dx * step, dy * step);
            return true;
        });
        add_controller (wheel);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => key (k, m));
        add_controller (keys);
        state_flags_changed.connect (() => queue_draw ());
        choose_tool (Tool.PEN);
    }

    public void show_board (Board b) {
        board = b;
        show_page ();
    }

    /// The open page is another one, or was changed by something else than the pointer.
    public void show_page (bool same_view = false) {
        drop ();
        chosen = new GenericArray<Mark> ();
        if (!same_view) fitted = placed = false;
        redraw ();
    }

    public void redraw () {
        settled = null;
        var l = "Page %d of %d".printf (board.at + 1, board.pages.length);
        update_property (Gtk.AccessibleProperty.LABEL, l, Gtk.AccessibleProperty.DESCRIPTION, board.page.words (), -1);
        queue_draw ();
        moved ();
    }

    // ── tools ──

    public void choose_tool (Tool t) {
        drop ();
        tool = t;
        if (t != Tool.CHOOSE) chosen = new GenericArray<Mark> ();
        set_cursor_from_name (t == Tool.CHOOSE ? "default" : t == Tool.HAND ? "grab" : t == Tool.TEXT ? "text" : t == Tool.RUBBER ? "cell" : "crosshair");
        redraw ();
    }

    /// For what's drawn next, and what's chosen now.
    public void choose_colour (string c) {
        colour = c;
        if (chosen.length > 0) replace_chosen ((m) => new Mark (m.kind, c, m.width, m.points, m.text, m.pressure));
        moved ();
    }

    public void choose_weight (int w) {
        weight = w;
        if (chosen.length > 0) replace_chosen ((m) => new Mark (m.kind, m.colour, m.kind == Kind.TEXT ? LETTERS[w] : WIDTHS[w], m.points, m.text, m.pressure));
        moved ();
    }

    private delegate Mark Change (Mark m);

    private void replace_chosen (Change change) {
        board.remember ();
        var next = new GenericArray<Mark> ();
        var marks = board.page.marks;
        for (int i = 0; i < marks.length; i++) {
            if (!is_chosen (marks[i])) continue;
            marks[i] = change (marks[i]);
            next.add (marks[i]);
        }
        chosen = next;
        done ();
    }

    private bool is_chosen (Mark m) { return chosen.find (m); }
    public bool any_chosen { get { return chosen.length > 0; } }

    public void delete_chosen () {
        if (chosen.length == 0) return;
        board.remember ();
        for (int i = 0; i < chosen.length; i++) board.page.marks.remove (chosen[i]);
        chosen = new GenericArray<Mark> ();
        done ();
    }

    /// Puts a text on the page, in place of `old` if that's given; no words take it away.
    public void put_text (double px, double py, string words, Mark? old) {
        uint at = 0;
        bool there = old != null && board.page.marks.find (old, out at);
        if (words.strip () == "" && !there) return;
        if (there && old.text == words) return;
        board.remember ();
        if (words.strip () == "") board.page.marks.remove (old);
        else if (there) board.page.marks[(int) at] = new Mark (Kind.TEXT, old.colour, old.width, old.points, words);
        else board.page.marks.add (new Mark (Kind.TEXT, colour, LETTERS[weight], { px, py }, words));
        chosen = new GenericArray<Mark> ();
        done ();
    }

    private void done () { redraw (); changed (); }

    // ── the view ──

    public void pan (double dx, double dy) {
        placed = true;
        x = (x + dx / zoom).clamp (-Mark.FAR, Mark.FAR);
        y = (y + dy / zoom).clamp (-Mark.FAR, Mark.FAR);
        settled = null;
        queue_draw ();
    }

    public void zoom_to (double z, double cx, double cy) {
        placed = true;
        double px = x + cx / zoom, py = y + cy / zoom;
        zoom = z.clamp (LEAST, MOST);
        x = px - cx / zoom;
        y = py - cy / zoom;
        settled = null;
        queue_draw ();
        moved ();
    }

    public void zoom_by (double by) { zoom_to (zoom * by, get_width () / 2.0, get_height () / 2.0); }
    public void zoom_fit () { fitted = placed = false; settled = null; queue_draw (); }

    /// Where a place on the page is in the canvas.
    public Gdk.Rectangle on_screen (double px, double py) {
        return { (int) ((px - x) * zoom), (int) ((py - y) * zoom), 1, 1 };
    }

    // ── drawing ──

    private void draw (Gtk.DrawingArea a, Cairo.Context cr, int w, int h) {
        if (!fitted) {
            double z, nx, ny;
            Drawing.fit (board.page, w, h, 40, out z, out nx, out ny);
            zoom = double.max (z, LEAST);
            x = nx;
            y = ny;
            fitted = true;
            settled = null;
            Idle.add (() => { moved (); return Source.REMOVE; });
        }
        int f = scale_factor;
        if (settled == null) {
            settled = new Cairo.ImageSurface (Cairo.Format.RGB24, w * f, h * f);
            settled.set_device_scale (f, f);
            var s = new Cairo.Context (settled);
            Drawing.ground (s, board, x, y, zoom, w, h);
            place (s);
            Rect view = { x, y, w / zoom, h / zoom };
            var marks = board.page.marks;
            for (int i = 0; i < marks.length; i++)
                if (marks[i].bounds.meets (view) && !(moving && is_chosen (marks[i]))) Drawing.mark (s, marks[i], board.dark);
        }
        cr.set_source_surface (settled, 0, 0);
        cr.paint ();
        cr.save ();
        place (cr);
        if (moving) {
            cr.translate (by_x, by_y);
            for (int i = 0; i < chosen.length; i++) Drawing.mark (cr, chosen[i], board.dark);
        }
        if (drawing && tool != Tool.CHOOSE) Drawing.mark (cr, new Mark (tool.kind (), colour, WIDTHS[weight], path, "", pressure), board.dark);
        double r, g, b;
        Drawing.rgb ("blue", board.dark, out r, out g, out b);
        cr.set_source_rgb (r, g, b);
        cr.set_line_width (1.5 / zoom);
        for (int i = 0; i < chosen.length; i++) {
            var o = chosen[i].bounds.grown (5 / zoom);
            cr.rectangle (o.x, o.y, o.w, o.h);
        }
        cr.stroke ();
        if (drawing && tool == Tool.CHOOSE) {
            cr.set_dash ({ 5 / zoom, 4 / zoom }, 0);
            cr.rectangle (double.min (path[0], path[2]), double.min (path[1], path[3]), Math.fabs (path[2] - path[0]), Math.fabs (path[3] - path[1]));
            cr.stroke ();
        }
        cr.restore ();
        if (has_visible_focus ()) {
            cr.set_source_rgb (r, g, b);
            cr.set_line_width (2);
            cr.rectangle (2, 2, w - 4, h - 4);
            cr.stroke ();
        }
    }

    private void place (Cairo.Context cr) {
        cr.scale (zoom, zoom);
        cr.translate (-x, -y);
    }

    // ── the pointer ──

    /// The pen a gesture is made with; null for a mouse, a finger or a tablet's own mouse.
    private static Gdk.DeviceTool? pen_of (Gtk.GestureSingle gesture) {
        var e = gesture.get_current_event ();
        var t = e == null ? null : e.get_device_tool ();
        return t == null || t.tool_type == Gdk.DeviceToolType.MOUSE || t.tool_type == Gdk.DeviceToolType.LENS ? null : t;
    }

    /// How hard the pen is pressed now, or `last` when the event doesn't say. One that can't tell presses evenly.
    private static double strength (Gtk.GestureSingle gesture, double last) {
        var pen = pen_of (gesture);
        if (pen == null) return last;
        double p;
        if ((pen.axes & Gdk.AxisFlags.PRESSURE) == 0) return 0.5;
        return gesture.get_current_event ().get_axis (Gdk.AxisUse.PRESSURE, out p) ? p.clamp (0, 1) : last;
    }

    private void begin (double sx, double sy, bool middle, bool more) {
        drop ();
        pressing = placed = true;
        from_x = x + sx / zoom;
        from_y = y + sy / zoom;
        if (middle || tool == Tool.HAND) {
            panning = true;
            was_x = x + sx / zoom;
            was_y = y + sy / zoom;
            return;
        }
        double reach = 6 / zoom;
        if (turned) { rub (from_x, from_y); return; }
        switch (tool) {
        case Tool.RUBBER:
            rub (from_x, from_y);
            break;
        case Tool.TEXT:
            break;                      // on letting go
        case Tool.CHOOSE:
            int i = board.page.at (from_x, from_y, reach);
            if (i < 0) {
                if (!more) chosen = new GenericArray<Mark> ();
                path = { from_x, from_y, from_x, from_y };
                drawing = true;
            } else {
                var m = board.page.marks[i];
                if (!is_chosen (m)) {
                    if (!more) chosen = new GenericArray<Mark> ();
                    chosen.add (m);
                } else if (more) chosen.remove (m);
                by_x = by_y = 0;
                moving = chosen.length > 0;
            }
            redraw ();
            break;
        case Tool.PEN:
            path = { from_x, from_y };
            drawing = true;
            queue_draw ();
            break;
        default:
            path = { from_x, from_y, from_x, from_y };
            drawing = true;
            break;
        }
    }

    private void go_on (double sx, double sy, double strength, bool straight) {
        if (!pressing) return;
        if (panning) {
            x = was_x - sx / zoom;
            y = was_y - sy / zoom;
            settled = null;
            queue_draw ();
            return;
        }
        double px = x + sx / zoom, py = y + sy / zoom;
        if (moving) { by_x = px - from_x; by_y = py - from_y; }
        else if (turned || tool == Tool.RUBBER) { rub (px, py); return; }
        else if (!drawing) return;
        else if (tool == Tool.PEN) {
            int n = path.length;
            if (Math.hypot (px - path[n - 2], py - path[n - 1]) * zoom < 1.5) return;
            path += px;
            path += py;
            if (pressure.length > 0) pressure += strength;
        } else {
            double dx = px - from_x, dy = py - from_y;
            if (straight && (tool == Tool.LINE || tool == Tool.ARROW)) {
                double l = Math.hypot (dx, dy), a = Math.round (Math.atan2 (dy, dx) / (Math.PI / 4)) * Math.PI / 4;
                dx = l * Math.cos (a); dy = l * Math.sin (a);
            } else if (straight && tool != Tool.CHOOSE) {
                double l = double.max (Math.fabs (dx), Math.fabs (dy));
                dx = dx < 0 ? -l : l; dy = dy < 0 ? -l : l;
            }
            path[2] = from_x + dx;
            path[3] = from_y + dy;
        }
        queue_draw ();
    }

    private void finish () {
        bool drew = drawing, shifted = moving;
        if (!pressing) return;
        pressing = drawing = moving = rubbed = false;
        if (panning) { panning = false; return; }
        if (turned) return;
        if (shifted) {
            if (Math.hypot (by_x, by_y) * zoom < 3) { redraw (); return; }       // a click
            replace_chosen ((m) => m.moved (by_x, by_y));
        } else if (tool == Tool.TEXT) {
            int i = board.page.at (from_x, from_y, 2 / zoom);
            var m = i >= 0 && board.page.marks[i].kind == Kind.TEXT ? board.page.marks[i] : null;
            if (m != null) write (m.points[0], m.points[1], m); else write (from_x, from_y - LETTERS[weight] / 2, null);
        } else if (drew && tool == Tool.CHOOSE) {
            Rect box = { double.min (path[0], path[2]), double.min (path[1], path[3]), Math.fabs (path[2] - path[0]), Math.fabs (path[3] - path[1]) };
            var marks = board.page.marks;
            if (box.w * zoom > 3 || box.h * zoom > 3)
                for (int i = 0; i < marks.length; i++) if (marks[i].bounds.meets (box) && !is_chosen (marks[i])) chosen.add (marks[i]);
            redraw ();
        } else if (drew) {
            if (tool != Tool.PEN && Math.hypot (path[2] - path[0], path[3] - path[1]) * zoom < 3) { queue_draw (); return; }
            board.remember ();
            board.page.marks.add (new Mark (tool.kind (), colour, WIDTHS[weight], path, "", pressure));
            done ();
        }
    }

    /// Leaves what was being done half way.
    private void drop () {
        pressing = drawing = moving = panning = rubbed = false;
        settled = null;
        queue_draw ();
    }

    /// Takes away what the rubber touches, whole. One stroke of it is one step to undo.
    private void rub (double px, double py) {
        int i = board.page.at (px, py, 8 / zoom);
        if (i < 0) return;
        if (!rubbed) board.remember ();
        rubbed = true;
        while (i >= 0) {
            board.page.marks.remove_index (i);
            i = board.page.at (px, py, 8 / zoom);
        }
        done ();
    }

    // ── the keyboard ──

    private bool key (uint k, Gdk.ModifierType m) {
        if ((m & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
        double far = (m & Gdk.ModifierType.SHIFT_MASK) != 0 ? 80 : 10;
        switch (k) {
        case Gdk.Key.v: choose_tool (Tool.CHOOSE); return true;
        case Gdk.Key.h: choose_tool (Tool.HAND); return true;
        case Gdk.Key.p: choose_tool (Tool.PEN); return true;
        case Gdk.Key.e: choose_tool (Tool.RUBBER); return true;
        case Gdk.Key.l: choose_tool (Tool.LINE); return true;
        case Gdk.Key.a: choose_tool (Tool.ARROW); return true;
        case Gdk.Key.b: choose_tool (Tool.BOX); return true;
        case Gdk.Key.o: choose_tool (Tool.OVAL); return true;
        case Gdk.Key.t: choose_tool (Tool.TEXT); return true;
        case Gdk.Key.Delete: case Gdk.Key.BackSpace: delete_chosen (); return true;
        case Gdk.Key.bracketleft: step (-1); return true;
        case Gdk.Key.bracketright: step (1); return true;
        case Gdk.Key.Left: arrow (-far, 0); return true;
        case Gdk.Key.Right: arrow (far, 0); return true;
        case Gdk.Key.Up: arrow (0, -far); return true;
        case Gdk.Key.Down: arrow (0, far); return true;
        case Gdk.Key.Return: case Gdk.Key.KP_Enter:
            if (chosen.length == 1 && chosen[0].kind == Kind.TEXT) write (chosen[0].points[0], chosen[0].points[1], chosen[0]);
            else if (chosen.length == 0) write (x + get_width () / zoom / 3, y + get_height () / zoom / 3, null);
            return true;
        case Gdk.Key.Escape:
            if (chosen.length == 0) return false;
            chosen = new GenericArray<Mark> ();
            redraw ();
            return true;
        default:
            if (k >= Gdk.Key.@1 && k <= Gdk.Key.@5) { choose_colour (Mark.COLOURS[k - Gdk.Key.@1]); return true; }
            return false;
        }
    }

    /// An arrow key: moves what's chosen, or else the view.
    private void arrow (double dx, double dy) {
        if (chosen.length == 0) pan (dx * 4, dy * 4);
        else replace_chosen ((m) => m.moved (dx, dy));
    }

    /// Chooses the next mark, or the one before.
    private void step (int by) {
        var marks = board.page.marks;
        if (marks.length == 0) return;
        uint at = 0;
        int i = by > 0 ? 0 : marks.length - 1;
        if (chosen.length > 0 && marks.find (chosen[0], out at)) i = ((int) at + by + marks.length) % marks.length;
        var m = marks[i];
        choose_tool (Tool.CHOOSE);
        chosen = new GenericArray<Mark> ();
        chosen.add (m);
        // brought into view
        Rect view = { x, y, get_width () / zoom, get_height () / zoom };
        if (!m.bounds.meets (view)) { x = m.bounds.x - 40 / zoom; y = m.bounds.y - 40 / zoom; }
        redraw ();
        update_property (Gtk.AccessibleProperty.DESCRIPTION, m.kind == Kind.TEXT ? m.text : "%s, %s".printf (m.kind.id (), m.colour), -1);
    }
}

}
