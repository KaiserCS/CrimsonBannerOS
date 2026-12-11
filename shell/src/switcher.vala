// SPDX-License-Identifier: GPL-3.0-or-later
// Alt+Tab (RedStarOS/Views/WindowSwitcher.cs): the windows of the desktop in use, most recently used first, as tiles
// in the middle of the screen, each a picture of its window under its title. Hold Alt and press Tab (Shift+Tab, or
// the arrows) to move, let go of Alt to switch, Esc to cancel; a click on a tile switches too. redstar-comp gives the
// shell every key while it's open ("key switcher-…") and places it as a panel without an anchor: in the middle, above
// the windows. A quick Alt+Tab switches without showing it at all, so it doesn't flash.
namespace Shell {

public class Switcher : Gtk.Window {
    public const string TITLE = "Crimson Banner window switcher";
    private const int SHOW_AFTER = 120;           // ms: Alt held this long, the tiles show
    private const int PER_LINE = 5;

    private unowned Desk desk;
    private Session.Win[] wins;
    private Gtk.Widget[] tiles = {};
    private int at;
    private uint show_later = 0;

    /// The window a tile was clicked on (the switcher closes and switches).
    public signal void picked (Session.Win w);

    public Switcher (Desk desk, Session.Win[] wins, int at) {
        Object (application: desk, title: TITLE, decorated: false, resizable: false);
        this.desk = desk;
        this.wins = wins;
        this.at = at;
        add_css_class ("crimson-switcher");

        var flow = new Gtk.FlowBox ();
        flow.selection_mode = Gtk.SelectionMode.NONE;
        flow.homogeneous = true;
        flow.max_children_per_line = int.min (PER_LINE, int.max (1, wins.length));
        flow.min_children_per_line = int.min (PER_LINE, int.max (1, wins.length));
        flow.row_spacing = 0;
        flow.column_spacing = 0;
        flow.can_focus = false;
        for (int i = 0; i < wins.length; i++) {
            var w = wins[i];
            // its title with its icon, over a picture of it (WindowPicture: the icon until redstar-comp's picture
            // comes, then kept up to date), as Task View and Snap Assist show them
            var tile = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            tile.add_css_class ("switch-tile");
            tile.valign = Gtk.Align.CENTER;
            var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            head.append (desk.window_icon (w, 16));
            var l = new Gtk.Label (w.title != "" ? w.title : w.app_id);
            l.xalign = 0;
            l.hexpand = true;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 18;
            l.width_chars = 18;
            head.append (l);
            tile.append (head);
            tile.append (new WindowPicture (desk, w, 176, 110, desk.window_icon (w, 52)));
            if (w.minimized) tile.add_css_class ("minimized");
            int n = i;
            var click = new Gtk.GestureClick ();
            click.pressed.connect (() => { this.at = n; picked (wins[n]); });
            tile.add_controller (click);
            flow.append (tile);
            tiles += tile;
        }
        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        frame.add_css_class ("switch-frame");
        frame.append (flow);
        child = frame;
        highlight ();
    }

    /// Shown a moment later, unless Alt was let go already (then it's closed before anyone sees it).
    public void open () {
        if (desk.comp.connected) desk.comp.role ("panel", TITLE, 0);
        show_later = Timeout.add (SHOW_AFTER, () => { show_later = 0; present (); return Source.REMOVE; });
    }

    public void move (int by) {
        at = Session.Switching.step (at, by, wins.length);
        highlight ();
    }

    public Session.Win? chosen () { return at >= 0 && at < wins.length ? wins[at] : null; }

    public void finish () {
        if (show_later != 0) { Source.remove (show_later); show_later = 0; }
        destroy ();
    }

    private void highlight () {
        for (int i = 0; i < tiles.length; i++) {
            if (i == at) tiles[i].add_css_class ("chosen");
            else tiles[i].remove_css_class ("chosen");
        }
    }
}

}
