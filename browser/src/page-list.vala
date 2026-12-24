// SPDX-License-Identifier: GPL-3.0-or-later
// What the browser can put in a page's box, in a list under it: saved passwords (passwords.vala), addresses (forms.vala). It's the
// browser's own, so a page can neither draw it nor cover it. The keyboard stays in the page until Down is pressed.
namespace Online {

public class PageList : Object {
    /// A row was chosen: its place, or the number of them for the one at the end.
    public signal void chosen (int i);
    public bool up { get { return pop != null && pop.visible; } }
    private weak Tab tab;
    private string label;
    private Gtk.Popover? pop;
    private Gtk.Label over = Crimson.muted ("");
    private Gtk.ListBox list = new Gtk.ListBox ();
    private uint turn;

    public PageList (Tab tab, string label) {
        this.tab = tab;
        this.label = label;
        over.xalign = 0;
        over.wrap = true;
        over.max_width_chars = 1;           // the list's width, not its own
        over.margin_start = over.margin_end = 12;
        over.margin_top = 6;
        over.margin_bottom = 4;
        list.selection_mode = Gtk.SelectionMode.NONE;
    }

    /// Where a page's script says a box is.
    public static Graphene.Rect box_in (Json.Object o) {
        return Graphene.Rect ().init ((float) number (o, "x"), (float) number (o, "y"), (float) number (o, "wide"), (float) number (o, "high"));
    }
    private static double number (Json.Object o, string name) {
        var n = o.get_member (name);
        var d = n != null && n.get_node_type () == Json.NodeType.VALUE ? n.get_double () : 0;
        return d.is_finite () ? d.clamp (-10000, 10000) : 0;
    }

    private void build (Tab t) {
        pop = new Gtk.Popover ();
        pop.autohide = false;                   // typing goes on
        pop.has_arrow = false;
        pop.position = Gtk.PositionType.BOTTOM;
        pop.halign = Gtk.Align.START;
        pop.add_css_class ("finds");
        pop.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        list.row_activated.connect ((r) => {
            int at = r.get_index ();
            pop.popdown ();
            chosen (at);
        });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            pop.popdown ();
            if (tab != null && !tab.gone) tab.view.grab_focus ();
            return true;
        });
        list.add_controller (keys);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        all.append (over);
        all.append (list);
        pop.child = all;
        pop.set_parent (t);
    }

    /// Under that box of the page. `above`: a line on top; `more`: the row at the end.
    public bool show_for (Graphene.Rect box, string? above, string icon, string[] names, string[] lines, string more) {
        var t = tab;
        if (t == null || t.gone) return false;
        if (pop == null) build (t);
        turn++;
        Graphene.Point at;
        double z = t.view.zoom_level;
        if (!t.view.compute_point (t, Graphene.Point () { x = (float) (box.origin.x * z), y = (float) (box.origin.y * z) }, out at)) return false;
        over.visible = above != null;
        over.label = above ?? "";
        Gtk.Widget? old;
        while ((old = list.get_first_child ()) != null) list.remove (old);
        for (int i = 0; i < names.length; i++) list.append (row (icon, names[i], lines[i]));
        list.append (row ("emblem-system-symbolic", more, null));
        list.width_request = ((int) box.size.width).clamp (240, 420);
        pop.pointing_to = Gdk.Rectangle () { x = (int) at.x, y = (int) at.y, width = int.max (1, (int) (box.size.width * z)), height = int.max (1, (int) (box.size.height * z)) };
        pop.popup ();
        return true;
    }

    private static Gtk.ListBoxRow row (string icon, string name, string? line) {
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        words.valign = Gtk.Align.CENTER;
        var top = new Gtk.Label (name);
        top.xalign = 0;
        top.ellipsize = Pango.EllipsizeMode.END;
        words.append (top);
        if (line != null) {
            var under = Crimson.muted (line);
            under.xalign = 0;
            under.wrap = false;
            under.ellipsize = Pango.EllipsizeMode.END;
            words.append (under);
        }
        var all = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        all.append (new Gtk.Image.from_icon_name (icon));
        all.append (words);
        var r = new Gtk.ListBoxRow ();
        r.child = all;
        r.update_property (Gtk.AccessibleProperty.LABEL, line != null ? name + ", " + line : name, -1);
        return r;
    }

    private bool has_keyboard () {
        var w = pop.get_root () as Gtk.Window;
        return w != null && w.focus_widget != null && (w.focus_widget == pop || w.focus_widget.is_ancestor (pop));
    }

    /// The page's box lost the keyboard, to the list itself perhaps: unless it's `now`, that's looked at first.
    public void put_away (bool now) {
        uint mine = ++turn;
        if (!up) return;
        if (now) { pop.popdown (); return; }
        Timeout.add (120, () => {
            if (mine == turn && pop != null && !has_keyboard ()) pop.popdown ();
            return Source.REMOVE;
        });
    }

    /// A key pressed in the page while the list is up. True when it was for the list.
    public bool key (uint key) {
        if (!up || has_keyboard ()) return false;
        if (key == Gdk.Key.Down) { list.get_row_at_index (0).grab_focus (); return true; }
        if (key == Gdk.Key.Escape) { pop.popdown (); return true; }
        return false;
    }

    /// The tab is closing.
    public void shut () {
        turn++;
        if (pop != null) { pop.unparent (); pop = null; }
    }

    /// For the self-test.
    public void choose (int i) { list.row_activated (list.get_row_at_index (i)); }
    public string above { get { return over.label; } }
}

}
