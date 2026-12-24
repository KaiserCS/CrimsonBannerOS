// SPDX-License-Identifier: GPL-3.0-or-later
// The rack: what's open as a column of keys down the left of the window, the one in front pressed in and lit, with the
// bookmarks under them. Folded, it's only the sites' pictures. BrowserWindow's notebook holds the pages and their
// order; this shows it. (Settings → Tabs Across the Top puts the notebook's own tabs back instead.)
namespace Online {

/// A tab's key in the rack.
public class RackKey : Gtk.Box {
    public unowned Tab tab { get; private set; }
    private Gtk.Button face;
    private Gtk.Box lamp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Label words = new Gtk.Label (null);
    private Gtk.Label letter = new Gtk.Label (null);
    private Gtk.Image picture = new Gtk.Image ();
    private Gtk.Button shut = new Gtk.Button.from_icon_name ("window-close-symbolic");
    private Gtk.Image quiet = quiet_picture ();
    private bool folded;
    /// One is being dragged: the rack stays as it is.
    public static bool dragging;

    /// Beside a muted tab's name.
    public static Gtk.Image quiet_picture () {
        var i = new Gtk.Image.from_icon_name ("audio-volume-muted-symbolic");
        i.pixel_size = 14;
        i.visible = false;
        i.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        return i;
    }

    public RackKey (Tab of) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);
        tab = of;
        add_css_class ("deck-tab");
        add_css_class ("rack-key");
        face = (Gtk.Button) Object.new (typeof (Gtk.Button), "accessible-role", Gtk.AccessibleRole.TAB);
        face.add_css_class ("flat");
        face.add_css_class ("tab-select");
        face.hexpand = true;
        lamp.add_css_class ("lamp");
        lamp.valign = Gtk.Align.CENTER;
        words.ellipsize = Pango.EllipsizeMode.END;
        words.width_chars = 6;
        words.max_width_chars = 6;
        words.xalign = 0;
        words.hexpand = true;
        picture.pixel_size = 18;
        var inside = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        inside.append (lamp);
        inside.append (words);
        inside.append (letter);
        inside.append (picture);
        face.child = inside;
        face.clicked.connect (() => tab.come_forward ());
        shut.add_css_class ("flat");
        shut.add_css_class ("tab-close");
        shut.valign = Gtk.Align.CENTER;
        shut.tooltip_text = "Close tab (Ctrl+W)";
        shut.clicked.connect (() => tab.shut ());
        append (face);
        append (quiet);
        append (shut);
        tab.menu_on (this);

        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.released.connect ((n, x, y) => tab.shut ());
        add_controller (middle);
        // dragged onto another key, a tab takes that one's place
        var drag = new Gtk.DragSource ();
        drag.actions = Gdk.DragAction.MOVE;
        drag.prepare.connect ((x, y) => new Gdk.ContentProvider.for_value (this));
        drag.drag_begin.connect ((d) => { dragging = true; drag_icon (d); });
        drag.drag_end.connect (() => { dragging = false; });
        face.add_controller (drag);
        var drop = new Gtk.DropTarget (typeof (RackKey), Gdk.DragAction.MOVE);
        drop.drop.connect ((value, x, y) => {
            var other = value.get_object () as RackKey;
            return other != null && other != this && tab.take_place (other.tab);
        });
        add_controller (drop);
        show_tab ();
    }

    private void drag_icon (Gdk.Drag d) { Gtk.DragIcon.set_from_paintable (d, new Gtk.WidgetPaintable (this).get_current_image (), 16, 16); }

    public void show_tab () {
        var name = tab.shown_title;
        words.label = name;
        if (tab.view.is_muted) name += " (muted)";
        face.tooltip_text = name;
        face.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        shut.update_property (Gtk.AccessibleProperty.LABEL, "Close " + name, -1);
        letter.label = name.get_char (0).toupper ().to_string ();
        var icon = tab.view.get_favicon ();
        if (icon != null) picture.set_from_paintable (icon);
        lay_out (icon != null);
    }

    private void lay_out (bool has_picture) {
        quiet.visible = !folded && tab.view.is_muted;
        lamp.visible = words.visible = shut.visible = !folded;
        picture.visible = folded && has_picture;
        letter.visible = folded && !has_picture;
        ((Gtk.Box) face.child).halign = folded ? Gtk.Align.CENTER : Gtk.Align.FILL;
    }

    public void show_as (bool front, bool fold) {
        if (front) add_css_class ("on"); else remove_css_class ("on");
        face.update_state (Gtk.AccessibleState.SELECTED, front, -1);
        if (folded == fold) return;
        folded = fold;
        if (fold) add_css_class ("folded"); else remove_css_class ("folded");
        lay_out (tab.view.get_favicon () != null);
    }
}

public class Rack : Gtk.Box {
    public Gtk.Box marks = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Label heading;
    private Gtk.Button fold;
    private Gtk.Box keys;
    private Gtk.ScrolledWindow keys_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box lower = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.ScrolledWindow marks_scroll = new Gtk.ScrolledWindow ();

    /// Folded, it may open over the page while the pointer rests on it. `peeking` says that it has.
    public bool can_peek { get { return may_peek; } set { may_peek = value; if (!value) { peeking = false; stop_waiting (); } } }
    private bool may_peek;
    public bool peeking { get; private set; }
    public signal void peeked ();
    /// Something of its own is open: it stays until that has closed.
    public delegate bool Busy ();
    public Busy? busy;
    private uint waiting;
    private const int REST = 220;            // ms: long enough to cross it on the way to something else
    private const int LOOK = 130;            // three times over: long enough to come back to it

    /// Opens it in a moment, if the pointer is still here then.
    private void entered () {
        if (!may_peek || peeking || waiting != 0) return;
        waiting = Timeout.add (REST, () => {
            waiting = 0;
            if (under_pointer ()) { show_peek (true); watch (); }
            return Source.REMOVE;
        });
    }
    /// Folds it once the pointer has been off it for a moment. Looked at, not waited for: GTK doesn't say that it left after a drag.
    private void watch () {
        int off = 0;
        waiting = Timeout.add (LOOK, () => {
            if (peeking && (RackKey.dragging || busy != null && busy () || under_pointer ())) { off = 0; return Source.CONTINUE; }
            if (peeking && ++off < 3) return Source.CONTINUE;
            waiting = 0;
            show_peek (false);
            return Source.REMOVE;
        });
    }
    private bool under_pointer () {
        unowned var native = get_native ();
        var mouse = get_display ().get_default_seat ().get_pointer ();
        if (native == null || mouse == null) return false;
        double x, y, left, top;
        if (mouse.get_surface_at_position (out x, out y) != native.get_surface ()) return false;         // it has left the window
        native.get_surface_transform (out left, out top);
        Graphene.Rect at;
        return compute_bounds (native, out at) && at.contains_point ({ (float) (x - left), (float) (y - top) });
    }
    private void stop_waiting () { if (waiting != 0) { Source.remove (waiting); waiting = 0; } }
    /// (Public for the self-test, which has no pointer.)
    public void show_peek (bool open) {
        if (open == peeking || open && !may_peek) return;
        peeking = open;
        peeked ();
    }
    public override void dispose () { stop_waiting (); base.dispose (); }

    public Rack () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        add_css_class ("rack");
        Crimson.on_glass (this);
        hexpand = false;            // as wide as online.css says, whatever is in it
        heading = title ("Tabs");
        heading.hexpand = true;
        fold = BrowserWindow.tool ("sidebar-show-symbolic", "Fold the tabs", "F4", "win.fold-tabs");
        top.append (heading);
        top.append (fold);
        top.append (BrowserWindow.tool ("tab-new-symbolic", "New tab", "Ctrl+T", "win.new-tab"));
        append (top);
        var pointer = new Gtk.EventControllerMotion ();
        pointer.enter.connect (() => entered ());
        pointer.motion.connect (() => entered ());          // (nor that it came back, after a drag)
        add_controller (pointer);

        keys = (Gtk.Box) Object.new (typeof (Gtk.Box), "orientation", Gtk.Orientation.VERTICAL, "spacing", 7,
            "accessible-role", Gtk.AccessibleRole.TAB_LIST);
        keys.add_css_class ("rack-keys");
        keys.update_property (Gtk.AccessibleProperty.LABEL, "Tabs", -1);
        keys_scroll.child = keys;
        keys_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        keys_scroll.propagate_natural_height = true;
        append (keys_scroll);

        lower.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        lower.append (title ("Bookmarks"));
        marks_scroll.child = marks;
        marks_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        marks_scroll.propagate_natural_height = true;
        marks_scroll.vexpand = true;
        lower.append (marks_scroll);
        append (lower);
    }

    private static Gtk.Label title (string words) {
        var l = new Gtk.Label (words);
        l.xalign = 0;
        l.add_css_class ("rack-title");
        return l;
    }

    /// The keys in the notebook's order; ones already here stay, with their focus.
    public void follow (Gtk.Notebook tabs) {
        for (var k = keys.get_first_child (); k != null;) {
            var next = k.get_next_sibling ();
            if (tabs.page_num (((RackKey) k).tab) < 0) keys.remove (k);
            k = next;
        }
        Gtk.Widget? before = null;
        for (int i = 0; i < tabs.get_n_pages (); i++) {
            var key = ((Tab) tabs.get_nth_page (i)).key;
            if (key.get_parent () == null) keys.append (key);
            keys.reorder_child_after (key, before);
            before = key;
        }
    }

    public void show_as (Tab? front, bool folded, bool can_fold, bool bookmarks) {
        for (var k = keys.get_first_child (); k != null; k = k.get_next_sibling ()) ((RackKey) k).show_as (((RackKey) k).tab == front, folded);
        if (folded) add_css_class ("folded"); else remove_css_class ("folded");
        if (peeking) add_css_class ("over"); else remove_css_class ("over");
        // as high as it was, so that no other tab comes under the pointer
        if (peeking != (top.height_request >= 0)) top.height_request = peeking ? top.get_height () : -1;
        top.orientation = folded ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        heading.visible = !folded;
        top.halign = folded ? Gtk.Align.CENTER : Gtk.Align.FILL;
        fold.visible = can_fold;
        fold.tooltip_text = peeking ? "Keep the tabs open (F4)" : folded ? "Unfold the tabs (F4)" : "Fold the tabs (F4)";
        fold.update_property (Gtk.AccessibleProperty.LABEL, peeking ? "Keep the tabs open" : folded ? "Unfold the tabs" : "Fold the tabs", -1);
        lower.visible = bookmarks && !folded;
    }

    /// The keys' titles from the top down, for the self-test.
    public string names () {
        string[] all = {};
        for (var k = keys.get_first_child (); k != null; k = k.get_next_sibling ()) all += ((RackKey) k).tab.shown_title;
        return string.joinv ("|", all);
    }

    /// Scrolls the key of the tab that came forward into sight.
    public void reveal (Tab front) {
        Graphene.Rect at;
        if (!front.key.compute_bounds (keys, out at)) return;
        keys_scroll.vadjustment.clamp_page (at.origin.y, at.origin.y + at.size.height);
    }
}

}
