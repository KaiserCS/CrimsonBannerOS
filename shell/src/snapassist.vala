// SPDX-License-Identifier: GPL-3.0-or-later
// Snap Assist (RedStarOS/Views/SnapAssist.cs): after a window is dropped at a side or a corner of the screen,
// redstar-comp says "snapped", and the other windows of the desktop in use are offered for the half left over. A
// click snaps one there; Esc, or a click anywhere else, declines. redstar-comp places it as a panel centred in that
// half (its role's centre).
namespace Shell {

public class SnapAssist : Gtk.Window {
    public const string TITLE = "Crimson Banner Snap Assist";
    private const int PER_LINE = 3;        // pictures three to a line fit in half a screen 1280 wide

    private unowned Desk desk;
    private string fill;
    private bool done = false;
    private ulong watch = 0;

    /// Closed: chosen or declined.
    public signal void ended ();

    public SnapAssist (Desk desk, Session.Win[] wins, string fill) {
        Object (application: desk, title: TITLE, decorated: false, resizable: false);
        this.desk = desk;
        this.fill = fill;
        add_css_class ("crimson-switcher");

        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        frame.add_css_class ("switch-frame");
        var heading = new Gtk.Label ("Choose a window for the %s half".printf (fill));
        heading.add_css_class ("snap-heading");
        heading.xalign = 0;
        heading.margin_start = 6;
        frame.append (heading);

        var flow = new Gtk.FlowBox ();
        flow.selection_mode = Gtk.SelectionMode.NONE;
        flow.homogeneous = true;
        int n = int.min (wins.length, 12);
        flow.max_children_per_line = int.min (PER_LINE, int.max (1, n));
        flow.min_children_per_line = int.min (PER_LINE, int.max (1, n));
        flow.row_spacing = 0;
        flow.column_spacing = 0;
        for (int i = 0; i < n; i++) {
            var w = wins[i];
            var card = new Gtk.Button ();
            card.add_css_class ("switch-tile");
            card.add_css_class ("snap-card");
            var inside = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            inside.valign = Gtk.Align.CENTER;
            // its title with its icon, over a picture of it (WindowPicture: the icon until redstar-comp's picture
            // comes, then kept up to date)
            var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            head.append (desk.window_icon (w, 16));
            var l = new Gtk.Label (w.title);
            l.xalign = 0;
            l.hexpand = true;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 18;
            l.width_chars = 18;
            head.append (l);
            inside.append (head);
            inside.append (new WindowPicture (desk, w, 176, 110, desk.window_icon (w, 48)));
            if (w.minimized) card.add_css_class ("minimized");
            card.child = inside;
            card.tooltip_text = "Snap “%s” to the %s".printf (w.title, fill);
            var id = w.id;
            card.clicked.connect (() => choose (id));
            flow.append (card);
        }
        frame.append (flow);
        child = frame;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, state) => {
            if (val == Gdk.Key.Escape) { finish (); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        // a click on a window (it becomes the active one: while this has the keyboard none is) declines
        uint64 at_first = desk.comp.windows.active;
        bool had_keyboard = false;
        watch = desk.comp.windows.changed.connect (() => {
            var a = desk.comp.windows.active;
            if (a == 0) had_keyboard = true;
            else if (had_keyboard || a != at_first) finish ();
        });
    }

    /// Placed by redstar-comp in the middle of the half left over (centre: its x in the layout).
    public void open (int centre) {
        if (desk.comp.connected) desk.comp.role ("panel", TITLE, 0, centre);
        present ();
    }

    private void choose (uint64 id) {
        desk.comp.activate (id);       // a minimised one comes back first
        desk.comp.snap (id, fill);
        finish ();
    }

    public void finish () {
        if (done) return;
        done = true;
        if (watch != 0) { desk.comp.windows.disconnect (watch); watch = 0; }
        ended ();
        destroy ();
    }
}

}
