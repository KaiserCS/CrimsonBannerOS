// SPDX-License-Identifier: GPL-3.0-or-later
// Task View (the C# shell's TaskViewWindow.cs; Super+Tab, or the button beside Start): over the whole screen, the open
// windows of the desktop in use as a multiviewer wall (WindowCard: each window a monitor with its label strip, the one
// that was in front with its tally lamp lit), sized so every window fits without scrolling; under it the keys it
// answers; and along the foot every desktop in a tray (DesktopTray). Click a window to go to it, a desktop to switch
// to it; rest the pointer on a desktop to see its windows; drag a window onto a desktop (or onto "New desktop") to
// move it there.
//
// The keyboard does all of it: Left and Right go through the windows and on into the desktops, Enter goes to a window
// or a desktop, Delete closes the window, the Menu key (or Shift+F10) offers a window's or a desktop's menu (move it
// to another desktop, show it on every desktop, close it; rename or close a desktop), F2 renames a desktop. Esc,
// Super+Tab again, or a click elsewhere closes it.
namespace Shell {

public class TaskView : Gtk.Window {
    public const string TITLE = "Crimson Banner Task View";
    private const int GAP = 22;
    private const int PAD = 7;              // the bezel round a monitor's picture (WindowCard)
    private const int STRIP = 38;           // its label strip
    private const int MAX_CARD = 460;

    private unowned Desk desk;
    private Gtk.Label heading = new Gtk.Label ("");
    private Gtk.Label count = new Gtk.Label ("");
    private Gtk.Box title_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
    private Gtk.Grid wall = new Gtk.Grid ();
    private Gtk.Box empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Label empty_text = new Gtk.Label ("");
    private DesktopTray tray;
    private WindowCard[] cards = {};
    private uint64 front;                   // the window that was in front when Task View opened
    private int shown;
    private bool busy = false;              // a menu or a drag is open: changes wait, and it stays open
    private bool pending = false;
    private bool was_active = false;
    private ulong on_windows = 0;
    private ulong on_desktops = 0;

    public TaskView (Desk desk) {
        Object (application: desk, title: TITLE, decorated: false);
        this.desk = desk;
        add_css_class ("crimson-taskview");
        shown = desk.comp.desktops.current;
        front = desk.comp.windows.active;

        heading.add_css_class ("tv-heading");
        heading.xalign = 0;
        count.add_css_class ("tv-count");
        count.valign = Gtk.Align.BASELINE;
        heading.valign = Gtk.Align.BASELINE;
        title_row.append (heading);
        title_row.append (count);
        wall.row_spacing = wall.column_spacing = GAP;
        wall.halign = Gtk.Align.CENTER;
        var stage = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
        stage.add_css_class ("tv-stage");
        stage.halign = Gtk.Align.CENTER;
        stage.valign = Gtk.Align.CENTER;
        stage.vexpand = true;
        stage.append (title_row);
        stage.append (wall);

        // nothing open: the empty state (DESIGN.md: a line icon, a line, a caption)
        empty.add_css_class ("tv-empty");
        empty.halign = empty.valign = Gtk.Align.CENTER;
        var ei = new Gtk.Image.from_icon_name ("focus-windows-symbolic");
        ei.pixel_size = 28;
        ei.add_css_class ("tv-empty-icon");
        empty.append (ei);
        var el = new Gtk.Label ("Nothing open");
        el.add_css_class ("tv-empty-title");
        empty.append (el);
        empty_text.add_css_class ("tv-empty-caption");
        empty_text.wrap = true;
        empty_text.max_width_chars = 48;
        empty_text.justify = Gtk.Justification.CENTER;
        empty.append (empty_text);
        stage.append (empty);

        var hints = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        hints.add_css_class ("tv-hints");
        hints.halign = Gtk.Align.CENTER;
        hint (hints, "Enter", "Go to window");
        hint (hints, "Delete", "Close window");
        hint (hints, "Menu", "Move to another desktop");
        hint (hints, "F2", "Rename desktop");

        tray = new DesktopTray (this, desk);
        var leave = new Gtk.EventControllerMotion ();
        leave.leave.connect (() => { if (!busy && shown != desk.comp.desktops.current && tray.focused () < 0) show_windows (desk.comp.desktops.current); });
        tray.add_controller (leave);

        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (stage);
        root.append (hints);
        root.append (tray);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        // before the buttons' own keys
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        ((Gtk.Widget) this).add_controller (keys);
        // a click on another window (or the taskbar) closes it
        notify["is-active"].connect (() => {
            if (is_active) was_active = true;
            else if (was_active && !busy && tray.renaming < 0) finish ();
        });

        on_windows = desk.comp.windows.changed.connect (changed);
        on_desktops = desk.comp.desktops.changed.connect (changed);
        rebuild ();
    }

    private void hint (Gtk.Box row, string key, string what) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var k = new Gtk.Label (key);
        k.add_css_class ("keycap");
        b.append (k);
        b.append (new Gtk.Label (what));
        row.append (b);
    }

    public void open () {
        if (desk.comp.connected) desk.comp.role ("bare", TITLE);
        fullscreen ();
        present ();
        Idle.add (() => {
            // the keyboard starts on the window that was in front
            foreach (var c in cards) if (c.win.id == front) { c.body.grab_focus (); return Source.REMOVE; }
            if (cards.length > 0) cards[0].body.grab_focus ();
            return Source.REMOVE;
        });
    }

    /// It closed (Esc, a click elsewhere, a window or a desktop chosen).
    public signal void closed ();
    private bool finished = false;

    public void finish () {
        if (finished) return;
        finished = true;
        if (on_windows != 0) { desk.comp.windows.disconnect (on_windows); on_windows = 0; }
        if (on_desktops != 0) { desk.comp.desktops.disconnect (on_desktops); on_desktops = 0; }
        closed ();
        destroy ();
    }

    private bool on_key (uint val, uint code, Gdk.ModifierType mods) {
        if (tray.renaming >= 0) return false;
        bool plain = (mods & Gdk.MODIFIER_MASK) == 0;
        bool shift = (mods & Gdk.MODIFIER_MASK) == Gdk.ModifierType.SHIFT_MASK;
        if (val == Gdk.Key.Escape) { finish (); return true; }
        if ((val == Gdk.Key.Left || val == Gdk.Key.Right) && plain) return step (val == Gdk.Key.Right ? 1 : -1);
        if ((val == Gdk.Key.Up || val == Gdk.Key.Down) && plain) return step_rows (val == Gdk.Key.Down ? 1 : -1);
        var card = focused_card ();
        int d = tray.focused ();
        if ((val == Gdk.Key.Delete || val == Gdk.Key.KP_Delete) && plain && card != null) {
            desk.comp.close_window (card.win.id);
            return true;
        }
        if (val == Gdk.Key.F2 && plain) { tray.start_rename (d >= 0 ? d : shown); return true; }
        if ((val == Gdk.Key.Menu && plain) || (val == Gdk.Key.F10 && shift)) {
            if (card != null) window_menu (card.win, card.body);
            else if (d >= 0) tray.menu (d);
            return true;
        }
        return false;
    }

    private WindowCard? focused_card () {
        var f = get_focus ();
        if (f == null) return null;
        foreach (var c in cards) if (f == c.body || f.is_ancestor (c)) return c;
        return null;
    }

    /// Left and Right, as in the C# shell: through the windows, then on into the desktops and "New desktop".
    private bool step (int by) {
        Gtk.Widget[] order = {};
        foreach (var c in cards) order += c.body;
        foreach (var k in tray.keys ()) order += k;
        if (order.length == 0) return false;
        var f = get_focus ();
        int i = -1;
        for (int k = 0; k < order.length && f != null; k++)
            if (f == order[k] || f.is_ancestor (order[k])) { i = k; break; }
        int next = i < 0 ? 0 : (i + by).clamp (0, order.length - 1);
        order[next].grab_focus ();
        focus_visible = true;          // moved by code, so GTK wouldn't show where it went
        return true;
    }

    /// Up and Down: a row of the wall at a time, then down into the desktops.
    private bool step_rows (int by) {
        int cols = int.max (1, columns);
        var card = focused_card ();
        if (card == null) {
            // in the tray: Up goes back to the wall's last row
            if (by < 0 && cards.length > 0 && tray.focused () >= 0) { cards[cards.length - 1].body.grab_focus (); focus_visible = true; return true; }
            return false;
        }
        int i = 0;
        for (int k = 0; k < cards.length; k++) if (cards[k] == card) i = k;
        int next = i + by * cols;
        if (next < 0) return true;
        if (next >= cards.length) {
            if (by > 0 && (i / cols) < (cards.length - 1) / cols) next = cards.length - 1;   // a short last row
            else { var ks = tray.keys (); if (ks.length > 0) { ks[int.min (shown, ks.length - 1)].grab_focus (); focus_visible = true; } return true; }
        }
        cards[next].body.grab_focus ();
        focus_visible = true;
        return true;
    }

    private void changed () {
        if (busy || tray.renaming >= 0) { pending = true; return; }
        if (shown >= desk.comp.desktops.count) shown = desk.comp.desktops.current;
        rebuild ();
    }

    public void rebuild () {
        pending = false;
        tray.build (shown);
        show_windows (shown);
    }

    /// Something changed while a drag was under way: rebuilt once it ends.
    public void later () { pending = true; }

    private void done_busy () {
        busy = false;
        if (pending) rebuild ();
    }

    /// The tray asks to show desktop d's windows (the pointer rested on it, or the keyboard reached it).
    public void preview (int d) {
        if (busy || shown == d) return;
        show_windows (d);
    }

    // ── the wall ──

    private int columns = 1;

    /// The room the wall has: the screen, less the heading, the hints and the tray.
    private void room (out int w, out int h) {
        int sw = get_width (), sh = get_height ();
        if (sw <= 0 || sh <= 0) {
            var mons = get_display ().get_monitors ();
            var m = mons.get_n_items () > 0 ? (Gdk.Monitor) mons.get_item (0) : null;
            if (m != null) {
                var g = m.get_geometry ();
                sw = g.width;
                sh = g.height;
            } else {
                sw = 1440;
                sh = 900;
            }
        }
        w = int.max (300, sw - 2 * 64);
        h = int.max (200, sh - 54 - 48 - 34 - 196);    // stage margins, heading, hints, tray
    }

    private void show_windows (int d) {
        shown = d;
        var ds = desk.comp.desktops;
        Gtk.Widget? c;
        while ((c = wall.get_first_child ()) != null) wall.remove (c);
        cards = {};
        var list = Session.Switching.on_desktop (desk.comp.windows, ds, d);
        heading.label = ds.count > 1 ? ds.name (d) : "Open windows";
        count.label = list.length == 1 ? "1 window" : "%d windows".printf (list.length);
        count.visible = list.length > 0;
        int aw, ah, card_w;
        room (out aw, out ah);
        columns = Session.Switching.wall_columns (list.length, aw, ah, GAP, PAD, STRIP, MAX_CARD, out card_w);
        for (int i = 0; i < list.length; i++) {
            var card = window_card (list[i], card_w);
            wall.attach (card, i % columns, i / columns);
            cards += card;
        }
        title_row.set_size_request (list.length > 0 ? columns * card_w + GAP * (columns - 1) : -1, -1);
        wall.visible = list.length > 0;
        empty.visible = list.length == 0;
        empty_text.label = ds.count > 1
            ? "Open an app from Start, or drag a window here from another desktop."
            : "Open an app from Start.";
        tray.mark_shown (d);
    }

    private WindowCard window_card (Session.Win w, int width) {
        var card = new WindowCard (desk, w, WindowCard.Size.WALL, width, w.id == front, true);
        var id = w.id;
        card.body.clicked.connect (() => { finish (); desk.comp.activate (id); });

        var menu = new Gtk.GestureClick ();
        menu.button = Gdk.BUTTON_SECONDARY;
        menu.pressed.connect (() => { menu.set_state (Gtk.EventSequenceState.CLAIMED); window_menu (w, card.body); });
        card.body.add_controller (menu);

        // dragged onto a desktop in the tray: moved there
        var drag = new Gtk.DragSource ();
        drag.actions = Gdk.DragAction.MOVE;
        double hold_x = 0, hold_y = 0;
        drag.prepare.connect ((x, y) => { hold_x = x; hold_y = y; return new Gdk.ContentProvider.for_value (id.to_string ()); });
        drag.drag_begin.connect ((d) => {
            busy = true;
            // the card as it looks, held where it was picked up (DragSource.set_icon: newer valac reads
            // DragIcon.get_for_drag as a constructor, so that isn't used)
            var snap = new Gtk.WidgetPaintable (card).get_current_image ();
            drag.set_icon (snap, (int) hold_x, (int) hold_y);
            card.opacity = 0.5;
        });
        drag.drag_end.connect ((d, del) => { card.opacity = 1; done_busy (); });
        card.body.add_controller (drag);
        return card;
    }

    public Gtk.Popover menu_at (Gtk.Widget at) {
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (at);
        busy = true;
        pop.closed.connect (() => Idle.add (() => {
            pop.unparent ();
            done_busy ();
            if (at.get_root () != null) at.grab_focus ();      // back where the keyboard was
            return Source.REMOVE;
        }));
        return pop;
    }

    public void item (Gtk.Box box, Gtk.Popover pop, string text, owned Desktop.Callback act) {
        var b = new Gtk.Button.with_label (text);
        b.add_css_class ("flat");
        ((Gtk.Label) b.child).xalign = 0;
        b.clicked.connect (() => { pop.popdown (); act (); });
        box.append (b);
    }

    /// Move to each other desktop or a new one, on every desktop (or this one only), close.
    private void window_menu (Session.Win w, Gtk.Widget at) {
        var ds = desk.comp.desktops;
        var pop = menu_at (at);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var id = w.id;
        int on = ds.desk_of (id);
        for (int i = 0; i < ds.count; i++) {
            if (i == on) continue;
            int d = i;
            item (box, pop, "Move to %s".printf (ds.name (d)), () => ds.move (id, d));
        }
        if (ds.count < Session.Desktops.MAX)
            item (box, pop, "Move to a new desktop", () => { int d = ds.add (); if (d >= 0) ds.move (id, d); });
        item (box, pop, on < 0 ? "Show on this desktop only" : "Show on every desktop", () => ds.move (id, on < 0 ? ds.current : -1));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        item (box, pop, "Close window", () => desk.comp.close_window (id));
        pop.child = box;
        pop.popup ();
    }
}

}
