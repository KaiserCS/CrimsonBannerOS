// SPDX-License-Identifier: GPL-3.0-or-later
// Task View (RedStarOS/Views/TaskViewWindow.cs; Super+Tab, or the button beside Start): over the whole screen, the open
// windows of the desktop in use as cards, and along the bottom every desktop and "New desktop". Click a window to go
// to it, a desktop to switch to it; point at a desktop to see its windows; drag a window onto a desktop (or onto "New
// desktop") to move it there. A right click offers more: move a window, show it on every desktop, close it; rename or
// close a desktop (a double click renames too). Esc, Super+Tab again, or a click elsewhere closes it.
//
// The cards show each program's icon, not a picture of the window: redstar-comp can't yet give the shell a copy of one
// window (DESKTOP-PLAN.md, step 4).
namespace Shell {

public class TaskView : Gtk.Window {
    public const string TITLE = "Crimson Banner Task View";
    private const int CARD_W = 300;
    private const int CARD_H = 180;

    private unowned Desk desk;
    private Gtk.Label heading = new Gtk.Label ("");
    private Gtk.FlowBox cards = new Gtk.FlowBox ();
    private Gtk.Label empty = new Gtk.Label ("");
    private Gtk.Box strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
    private Gtk.Widget[] desk_cards = {};
    private Gtk.Widget? new_card = null;
    private int shown;
    private int renaming = -1;
    private bool busy = false;                 // a menu or a drag is open: changes wait, and it stays open
    private bool pending = false;
    private bool was_active = false;
    private ulong on_windows = 0;
    private ulong on_desktops = 0;

    public TaskView (Desk desk) {
        Object (application: desk, title: TITLE, decorated: false);
        this.desk = desk;
        add_css_class ("crimson-taskview");
        shown = desk.comp.desktops.current;

        var top = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
        top.margin_top = 48;
        top.margin_bottom = 24;
        top.margin_start = top.margin_end = 40;
        heading.add_css_class ("tv-heading");
        top.append (heading);
        cards.selection_mode = Gtk.SelectionMode.NONE;
        cards.halign = Gtk.Align.CENTER;
        cards.valign = Gtk.Align.START;
        cards.homogeneous = true;
        cards.row_spacing = 0;
        cards.column_spacing = 0;
        top.append (cards);
        empty.add_css_class ("tv-empty");
        empty.wrap = true;
        empty.max_width_chars = 48;
        empty.justify = Gtk.Justification.CENTER;
        empty.margin_top = 60;
        top.append (empty);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = top;

        var strip_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        strip_row.halign = Gtk.Align.CENTER;
        strip_row.append (strip);
        strip_row.append (new_desktop_card ());
        var strip_scroll = new Gtk.ScrolledWindow ();
        strip_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        strip_scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        strip_scroll.propagate_natural_height = true;
        strip_scroll.child = strip_row;
        strip_scroll.vexpand = false;
        var bar = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        bar.add_css_class ("tv-strip");
        bar.vexpand = false;
        bar.valign = Gtk.Align.END;
        bar.append (strip_scroll);
        var leave = new Gtk.EventControllerMotion ();
        leave.leave.connect (() => { if (!busy && shown != desk.comp.desktops.current) show_windows (desk.comp.desktops.current); });
        bar.add_controller (leave);

        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (scroll);
        root.append (bar);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Escape && renaming < 0) { finish (); return true; }
            if ((val == Gdk.Key.Left || val == Gdk.Key.Right) && renaming < 0
                && (mods & Gdk.MODIFIER_MASK) == 0) return step (val == Gdk.Key.Right ? 1 : -1);
            return false;
        });
        // before the cards' own arrow keys, which stop at the end of a line
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        ((Gtk.Widget) this).add_controller (keys);
        // a click on another window (or the taskbar) closes it
        notify["is-active"].connect (() => {
            if (is_active) was_active = true;
            else if (was_active && !busy && renaming < 0) finish ();
        });

        on_windows = desk.comp.windows.changed.connect (changed);
        on_desktops = desk.comp.desktops.changed.connect (changed);
        rebuild ();
    }

    public void open () {
        if (desk.comp.connected) desk.comp.role ("bare", TITLE);
        fullscreen ();
        present ();
        Idle.add (() => {
            var first = cards.get_child_at_index (0);
            if (first != null) first.child_focus (Gtk.DirectionType.TAB_FORWARD);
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

    /// Left and Right, as in the C# shell: through the windows, then on into the desktops and "New desktop".
    private bool step (int by) {
        Gtk.Widget[] order = {};
        for (var c = cards.get_first_child (); c != null; c = c.get_next_sibling ()) {
            var b = ((Gtk.FlowBoxChild) c).child;
            if (b != null) order += b;
        }
        foreach (var w in desk_cards) order += ((Gtk.Overlay) w).child;
        if (new_card != null) order += new_card;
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

    private void changed () {
        if (busy || renaming >= 0) { pending = true; return; }
        if (shown >= desk.comp.desktops.count) shown = desk.comp.desktops.current;
        rebuild ();
    }

    private void rebuild () {
        pending = false;
        build_strip ();
        show_windows (shown);
    }

    private void done_busy () {
        busy = false;
        if (pending) rebuild ();
    }

    // ── the windows ──

    private void show_windows (int d) {
        shown = d;
        var ds = desk.comp.desktops;
        Gtk.Widget? c;
        while ((c = cards.get_first_child ()) != null) cards.remove (c);
        var list = Session.Switching.on_desktop (desk.comp.windows, ds, d);
        heading.label = ds.count > 1 ? ds.name (d) : "Open windows";
        foreach (var w in list) cards.append (window_card (w));
        // as many to a line as there are (up to four), so the cards sit in the middle
        cards.max_children_per_line = uint.max (1, uint.min (4, list.length));
        cards.min_children_per_line = cards.max_children_per_line;
        cards.visible = list.length > 0;
        empty.visible = list.length == 0;
        empty.label = ds.count > 1
            ? "Nothing open on %s. Open an app from Start, or drag a window here from another desktop.".printf (ds.name (d))
            : "Nothing open. Open an app from Start.";
        for (int i = 0; i < desk_cards.length; i++) {
            if (i == d) desk_cards[i].add_css_class ("shown");
            else desk_cards[i].remove_css_class ("shown");
        }
    }

    private Gtk.Widget window_card (Session.Win w) {
        var card = new Gtk.Button ();
        card.add_css_class ("viewcard");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var small = desk.window_icon (w, 20);
        small.valign = Gtk.Align.CENTER;
        head.append (small);
        var t = new Gtk.Label (w.title != "" ? w.title : w.app_id);
        t.xalign = 0;
        t.hexpand = true;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.max_width_chars = 30;
        head.append (t);
        var close = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close.add_css_class ("cardclose");
        close.tooltip_text = "Close window";
        var id = w.id;
        close.clicked.connect (() => desk.comp.close_window (id));
        head.append (close);
        box.append (head);
        var picture = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        picture.add_css_class ("tv-picture");
        picture.set_size_request (CARD_W, CARD_H);
        var big = desk.window_icon (w, 64);
        big.vexpand = true;
        big.valign = Gtk.Align.CENTER;
        big.halign = Gtk.Align.CENTER;
        picture.append (big);
        if (w.minimized) picture.opacity = 0.55;
        box.append (picture);
        card.child = box;
        card.update_property (Gtk.AccessibleProperty.LABEL, w.title, -1);
        card.clicked.connect (() => { finish (); desk.comp.activate (id); });

        var menu = new Gtk.GestureClick ();
        menu.button = Gdk.BUTTON_SECONDARY;
        menu.pressed.connect (() => { menu.set_state (Gtk.EventSequenceState.CLAIMED); window_menu (w, card); });
        card.add_controller (menu);

        // dragged onto a desktop in the strip: moved there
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
        card.add_controller (drag);
        return card;
    }

    private Gtk.Popover menu_at (Gtk.Widget at) {
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (at);
        busy = true;
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); done_busy (); return Source.REMOVE; }));
        return pop;
    }

    private void item (Gtk.Box box, Gtk.Popover pop, string text, owned Desktop.Callback act) {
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

    // ── the desktops ──

    private void build_strip () {
        Gtk.Widget? c;
        while ((c = strip.get_first_child ()) != null) strip.remove (c);
        desk_cards = {};
        for (int i = 0; i < desk.comp.desktops.count; i++) {
            var card = desktop_card (i);
            desk_cards += card;
            strip.append (card);
        }
    }

    /// A little picture of the desktop (the wallpaper, its windows' icons), its name, and a close button.
    private Gtk.Widget desktop_card (int d) {
        var ds = desk.comp.desktops;
        bool current = d == ds.current;
        var mini = new Gtk.Overlay ();
        mini.add_css_class ("tv-mini");
        mini.set_size_request (176, 99);
        mini.overflow = Gtk.Overflow.HIDDEN;
        var wall = new Cover (176, 99, 6);
        if (desk.desktop != null && desk.desktop.picture != null) wall.paintable = desk.desktop.picture;
        else mini.add_css_class ("plain");
        wall.opacity = 0.9;
        mini.child = wall;
        var icons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        icons.halign = icons.valign = Gtk.Align.CENTER;
        var own = Session.Switching.only_on (desk.comp.windows, ds, d);
        for (int i = 0; i < own.length && i < 5; i++) icons.append (desk.window_icon (own[i], 26));
        if (own.length > 5) {
            var more = new Gtk.Label ("+%d".printf (own.length - 5));
            more.add_css_class ("tv-more");
            icons.append (more);
        }
        mini.add_overlay (icons);

        Gtk.Widget label;
        if (renaming == d) {
            var entry = new Gtk.Entry ();
            entry.text = ds.name (d);
            entry.width_chars = 16;
            entry.halign = Gtk.Align.CENTER;
            entry.activate.connect (() => finish_rename (d, entry.text));
            var esc = new Gtk.EventControllerKey ();
            esc.key_pressed.connect ((val, code, mods) => {
                if (val == Gdk.Key.Escape) { finish_rename (-1, ""); return true; }
                return false;
            });
            entry.add_controller (esc);
            var focus = new Gtk.EventControllerFocus ();
            focus.leave.connect (() => { if (renaming == d) finish_rename (d, entry.text); });
            entry.add_controller (focus);
            Idle.add (() => { entry.grab_focus (); return Source.REMOVE; });
            label = entry;
        } else {
            var l = new Gtk.Label (ds.name (d));
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 20;
            label = l;
        }
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.append (mini);
        box.append (label);
        var body = new Gtk.Button ();
        body.add_css_class ("deskcard");
        if (current) body.add_css_class ("current");
        body.child = box;
        body.tooltip_text = current ? "%s (in use)".printf (ds.name (d)) : "Switch to %s".printf (ds.name (d));
        body.clicked.connect (() => { if (renaming == d) return; finish (); ds.switch_to (d); });
        var hover = new Gtk.EventControllerMotion ();
        hover.enter.connect (() => { if (!busy && shown != d) show_windows (d); });
        body.add_controller (hover);
        var twice = new Gtk.GestureClick ();
        twice.pressed.connect ((n, x, y) => { if (n == 2) start_rename (d); });
        body.add_controller (twice);
        var right = new Gtk.GestureClick ();
        right.button = Gdk.BUTTON_SECONDARY;
        right.pressed.connect (() => {
            right.set_state (Gtk.EventSequenceState.CLAIMED);
            var pop = menu_at (body);
            var mb = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            item (mb, pop, "Rename", () => start_rename (d));
            if (ds.count > 1) item (mb, pop, "Close desktop", () => ds.close (d));
            pop.child = mb;
            pop.popup ();
        });
        body.add_controller (right);
        accept_drops (body, d);

        var wrap = new Gtk.Overlay ();
        wrap.valign = Gtk.Align.START;
        wrap.child = body;
        if (ds.count > 1) {
            var x = new Gtk.Button.from_icon_name ("window-close-symbolic");
            x.add_css_class ("cardclose");
            x.add_css_class ("ondesk");
            x.halign = Gtk.Align.END;
            x.valign = Gtk.Align.START;
            x.margin_top = x.margin_end = 2;
            x.tooltip_text = "Close desktop (its windows move to the one on its left)";
            x.clicked.connect (() => ds.close (d));
            wrap.add_overlay (x);
        }
        return wrap;
    }

    private Gtk.Widget new_desktop_card () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var plus = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        plus.add_css_class ("tv-new");
        plus.set_size_request (176, 99);
        var i = new Gtk.Image.from_icon_name ("list-add-symbolic");
        i.pixel_size = 28;
        i.vexpand = true;
        plus.append (i);
        box.append (plus);
        box.append (new Gtk.Label ("New desktop"));
        var card = new Gtk.Button ();
        card.add_css_class ("deskcard");
        card.valign = Gtk.Align.START;
        card.child = box;
        card.tooltip_text = "New desktop (Super+Ctrl+D)";
        new_card = card;
        card.clicked.connect (() => desk.comp.desktops.add ());
        accept_drops (card, -1);
        return card;
    }

    /// A window card dropped here: moved to desktop d (-1: a new one).
    private void accept_drops (Gtk.Widget target, int d) {
        var drop = new Gtk.DropTarget (typeof (string), Gdk.DragAction.MOVE);
        drop.enter.connect (() => { target.add_css_class ("drop"); return Gdk.DragAction.MOVE; });
        drop.leave.connect (() => target.remove_css_class ("drop"));
        drop.drop.connect ((v, x, y) => {
            target.remove_css_class ("drop");
            uint64 id;
            if (!uint64.try_parse ((string) v, out id)) return false;
            var ds = desk.comp.desktops;
            int to = d >= 0 ? d : ds.add ();
            if (to >= 0) ds.move (id, to);
            pending = true;
            return true;
        });
        target.add_controller (drop);
    }

    private void start_rename (int d) {
        renaming = d;
        build_strip ();
        show_windows (shown);
    }

    private void finish_rename (int d, string name) {
        renaming = -1;
        if (d >= 0) desk.comp.desktops.rename (d, name);
        rebuild ();
    }
}

}
