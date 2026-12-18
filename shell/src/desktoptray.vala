// SPDX-License-Identifier: GPL-3.0-or-later
// Task View's desktops (taskview.vala): a bank of raised keys in a sunk tray along its foot, one for each virtual
// desktop and one for a new desktop. Each key shows a little picture of its desktop (the wallpaper, its own windows'
// icons), then a tally lamp lit for the desktop in use, its name and how many windows it has. The desktop whose
// windows Task View shows is pressed in. Rest the pointer on a key and Task View shows that desktop's windows; click
// it to switch there; drop a window card on it to move the window. A double click or F2 renames; a right click or the
// Menu key offers Rename and Close.
namespace Shell {

public class DesktopTray : Gtk.Box {
    private const int MINI_W = 182;
    private const int MINI_H = 102;
    private const int DWELL = 250;          // ms the pointer rests on a key before its windows show

    private unowned TaskView view;
    private unowned Desk desk;
    private Gtk.Box bank = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
    private Gtk.Button[] bodies = {};
    private Gtk.Button new_key;
    private uint dwell = 0;
    /// The desktop being renamed (-1: none).
    public int renaming { get; private set; default = -1; }

    public DesktopTray (TaskView view, Desk desk) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 14);
        this.view = view;
        this.desk = desk;
        add_css_class ("tv-tray");
        halign = Gtk.Align.FILL;
        valign = Gtk.Align.END;
        vexpand = false;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        row.halign = Gtk.Align.CENTER;
        row.hexpand = true;
        row.append (bank);
        new_key = new_desktop_key ();
        row.append (new_key);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        scroll.propagate_natural_height = true;
        scroll.hexpand = true;
        scroll.vexpand = false;
        scroll.child = row;
        append (scroll);
        destroy.connect (() => { if (dwell != 0) { Source.remove (dwell); dwell = 0; } });
    }

    /// The keys in order, for Left and Right (the desktops, then New desktop).
    public Gtk.Widget[] keys () {
        Gtk.Widget[] r = {};
        foreach (var b in bodies) r += b;
        r += new_key;
        return r;
    }

    /// The desktop whose key holds the keyboard (-1: none, or New desktop).
    public int focused () {
        var f = view.get_focus ();
        for (int i = 0; i < bodies.length && f != null; i++)
            if (f == bodies[i] || f.is_ancestor (bodies[i])) return i;
        return -1;
    }

    public void build (int shown) {
        Gtk.Widget? c;
        while ((c = bank.get_first_child ()) != null) bank.remove (c);
        bodies = {};
        for (int i = 0; i < desk.comp.desktops.count; i++) bank.append (desktop_key (i, i == shown));
    }

    public void mark_shown (int shown) {
        for (int i = 0; i < bodies.length; i++) {
            if (i == shown) bodies[i].add_css_class ("shown");
            else bodies[i].remove_css_class ("shown");
        }
    }

    private Gtk.Box lamp (bool on) {
        var l = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        l.add_css_class ("tally");
        if (on) l.add_css_class ("on");
        l.valign = Gtk.Align.CENTER;
        l.set_size_request (9, 9);
        return l;
    }

    private Gtk.Widget desktop_key (int d, bool shown) {
        var ds = desk.comp.desktops;
        bool current = d == ds.current;
        var mini = new Gtk.Overlay ();
        mini.add_css_class ("tv-mini");
        mini.set_size_request (MINI_W, MINI_H);
        mini.overflow = Gtk.Overflow.HIDDEN;
        var wall = new Cover (MINI_W, MINI_H, 6);
        if (desk.desktop != null && desk.desktop.picture != null) wall.paintable = desk.desktop.picture;
        else mini.add_css_class ("plain");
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

        var label = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        label.add_css_class ("dkey-label");
        label.append (lamp (current));
        if (renaming == d) {
            var entry = new Gtk.Entry ();
            entry.text = ds.name (d);
            entry.width_chars = 12;
            entry.hexpand = true;
            entry.update_property (Gtk.AccessibleProperty.LABEL, "Desktop name", -1);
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
            label.append (entry);
        } else {
            var l = new Gtk.Label (ds.name (d));
            l.add_css_class ("dkey-name");
            l.xalign = 0;
            l.hexpand = true;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 14;
            label.append (l);
            var all = Session.Switching.on_desktop (desk.comp.windows, ds, d).length;
            if (all > 0) {
                var n = new Gtk.Label (all.to_string ());
                n.add_css_class ("dkey-count");
                label.append (n);
            }
        }
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.append (mini);
        box.append (label);
        var body = new Gtk.Button ();
        body.add_css_class ("dkey");
        if (shown) body.add_css_class ("shown");
        body.child = box;
        var count = Session.Switching.on_desktop (desk.comp.windows, ds, d).length;
        body.update_property (Gtk.AccessibleProperty.LABEL, ds.name (d),
            Gtk.AccessibleProperty.DESCRIPTION, "%s%d %s".printf (current ? "In use, " : "", count, count == 1 ? "window" : "windows"), -1);
        body.tooltip_text = current ? "%s (in use)".printf (ds.name (d)) : "Switch to %s".printf (ds.name (d));
        body.clicked.connect (() => { if (renaming == d) return; view.finish (); ds.switch_to (d); });
        var hover = new Gtk.EventControllerMotion ();
        hover.enter.connect (() => {
            if (dwell != 0) Source.remove (dwell);
            dwell = Timeout.add (DWELL, () => { dwell = 0; view.preview (d); return Source.REMOVE; });
        });
        hover.leave.connect (() => { if (dwell != 0) { Source.remove (dwell); dwell = 0; } });
        body.add_controller (hover);
        // the keyboard on a key shows its windows at once
        var focus_on = new Gtk.EventControllerFocus ();
        focus_on.enter.connect (() => view.preview (d));
        body.add_controller (focus_on);
        var twice = new Gtk.GestureClick ();
        twice.pressed.connect ((n, x, y) => { if (n == 2) start_rename (d); });
        body.add_controller (twice);
        var right = new Gtk.GestureClick ();
        right.button = Gdk.BUTTON_SECONDARY;
        right.pressed.connect (() => { right.set_state (Gtk.EventSequenceState.CLAIMED); menu (d); });
        body.add_controller (right);
        accept_drops (body, d);
        bodies += body;

        var wrap = new Gtk.Overlay ();
        wrap.add_css_class ("dkey-wrap");
        wrap.valign = Gtk.Align.END;
        wrap.child = body;
        if (ds.count > 1) {
            var x = new Gtk.Button.from_icon_name ("window-close-symbolic");
            x.add_css_class ("wcard-close");
            x.add_css_class ("ondesk");
            x.halign = Gtk.Align.END;
            x.valign = Gtk.Align.START;
            x.margin_top = x.margin_end = 12;
            x.tooltip_text = "Close desktop (its windows move to the one on its left)";
            x.update_property (Gtk.AccessibleProperty.LABEL, "Close %s".printf (ds.name (d)), -1);
            x.clicked.connect (() => ds.close (d));
            wrap.add_overlay (x);
        }
        return wrap;
    }

    private Gtk.Button new_desktop_key () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var plus = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        plus.add_css_class ("tv-new");
        plus.set_size_request (MINI_W, MINI_H);
        var i = new Gtk.Image.from_icon_name ("list-add-symbolic");
        i.pixel_size = 26;
        i.vexpand = true;
        plus.append (i);
        box.append (plus);
        var label = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        label.add_css_class ("dkey-label");
        var l = new Gtk.Label ("New desktop");
        l.add_css_class ("dkey-name");
        l.xalign = 0;
        label.append (l);
        box.append (label);
        var key = new Gtk.Button ();
        key.add_css_class ("dkey");
        key.add_css_class ("add");
        key.valign = Gtk.Align.END;
        key.child = box;
        key.tooltip_text = "New desktop (Super+Ctrl+D)";
        key.clicked.connect (() => desk.comp.desktops.add ());
        accept_drops (key, -1);
        return key;
    }

    /// Rename and Close, from a right click or the Menu key.
    public void menu (int d) {
        if (d < 0 || d >= bodies.length) return;
        var ds = desk.comp.desktops;
        var pop = view.menu_at (bodies[d]);
        var mb = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        view.item (mb, pop, "Rename", () => start_rename (d));
        if (ds.count > 1) view.item (mb, pop, "Close desktop", () => ds.close (d));
        pop.child = mb;
        pop.popup ();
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
            view.later ();
            return true;
        });
        target.add_controller (drop);
    }

    public void start_rename (int d) {
        renaming = d;
        view.rebuild ();
    }

    private void finish_rename (int d, string name) {
        if (renaming < 0) return;
        renaming = -1;
        if (d >= 0) desk.comp.desktops.rename (d, name);
        view.rebuild ();
        // back on the key that was renamed
        if (d >= 0 && d < bodies.length) Idle.add (() => { if (d < bodies.length) bodies[d].grab_focus (); return Source.REMOVE; });
    }
}

}
