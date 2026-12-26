// SPDX-License-Identifier: GPL-3.0-or-later
// The rack: what's open as a column of keys down the left of the window, the one in front pressed in and lit, with the
// bookmarks under them. Folded, it's only the sites' pictures, and their names beside them while it's open for the
// pointer. BrowserWindow's notebook holds the pages and their
// order; this shows it. (Settings → Tabs Across the Top puts the notebook's own tabs back instead.)
namespace Online {

/// A tab's key in the rack.
public class RackKey : Crimson.KeyBox {
    public unowned Tab tab { get; private set; }
    private Gtk.Button face;
    private Gtk.Box lamp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Label words = new Gtk.Label (null);
    private Gtk.Label letter = new Gtk.Label (null);
    private Gtk.Image picture = new Gtk.Image ();
    private Gtk.Button shut = new Gtk.Button.from_icon_name ("window-close-symbolic");
    private Gtk.Image quiet = quiet_picture ();
    private string said = "";
    private bool folded;
    private bool peeking;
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
        base (12);
        tab = of;
        add_css_class ("deck-tab");
        add_css_class ("rack-key");
        face = (Gtk.Button) Object.new (typeof (Gtk.Button), "accessible-role", Gtk.AccessibleRole.TAB);
        face.add_css_class ("flat");
        face.add_css_class ("tab-select");
        face.hexpand = true;
        face.has_tooltip = true;
        face.query_tooltip.connect ((x, y, by_key, tip) => {
            if (words.visible && !words.get_layout ().is_ellipsized ()) return false;        // it's there to read
            tip.set_text (said);
            return true;
        });
        lamp.add_css_class ("lamp");
        lamp.valign = Gtk.Align.CENTER;
        words.ellipsize = Pango.EllipsizeMode.END;
        words.width_chars = 6;
        words.max_width_chars = 6;
        words.add_css_class ("tab-words");
        words.xalign = 0;
        words.hexpand = true;
        picture.pixel_size = 18;
        letter.width_request = 18;             // as wide as a picture
        var inside = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        inside.append (lamp);
        inside.append (letter);
        inside.append (picture);
        inside.append (words);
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
        said = name;
        face.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        shut.update_property (Gtk.AccessibleProperty.LABEL, "Close " + name, -1);
        letter.label = name.get_char (0).toupper ().to_string ();
        var icon = tab.view.get_favicon ();
        if (icon != null) picture.set_from_paintable (icon);
        lay_out (icon != null);
    }

    private void lay_out (bool has_picture) {
        quiet.visible = !folded && tab.view.is_muted;
        lamp.visible = !folded && !peeking;
        words.visible = shut.visible = !folded;
        picture.visible = !lamp.visible && has_picture;
        letter.visible = !lamp.visible && !has_picture;
        ((Gtk.Box) face.child).halign = folded ? Gtk.Align.CENTER : Gtk.Align.FILL;
    }

    public void show_as (bool front, bool fold, bool peek) {
        if (front) add_css_class ("on"); else remove_css_class ("on");
        face.update_state (Gtk.AccessibleState.SELECTED, front, -1);
        if (folded == fold && peeking == peek) return;
        folded = fold;
        peeking = peek;
        if (fold) add_css_class ("folded"); else remove_css_class ("folded");
        lay_out (tab.view.get_favicon () != null);
    }
}

public class Rack : Gtk.Box {
    public Gtk.Box marks = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Label heading;
    private Gtk.Button fold;
    private Gtk.Button add;
    private Gtk.Label fold_words = new Gtk.Label ("Keep Open");
    private Gtk.Label add_words = new Gtk.Label ("New Tab");
    private Gtk.Box keys;
    private Gtk.ScrolledWindow keys_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box lower = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.ScrolledWindow marks_scroll = new Gtk.ScrolledWindow ();

    /// Folded, it may open while the pointer rests on it, with the page's sheet drawn back (slide.vala). `peeking` says
    /// that it has, until it's shut again.
    public bool can_peek { get { return may_peek; } set { may_peek = value; if (!value) { stop_waiting (); stay_shut (); } } }
    private bool may_peek;
    public bool peeking { get; private set; }
    public signal void peeked ();
    /// The sheet's edge has moved: it's `drawn` back so far, out of `reach`.
    public signal void slid ();
    public int drawn { get; private set; }
    public int reach { get; private set; }
    /// As wide as it was folded.
    public int shut_width { get; private set; }
    private bool opening;
    private double part;            // 0 shut, 1 open
    private uint tick;
    private const int WAY = 170;            // ms, from shut to open
    /// Something of its own is open: it stays until that has closed.
    public delegate bool Busy ();
    public Busy? busy;
    private uint waiting;
    private const int REST = 220;            // ms: long enough to cross it on the way to something else
    private const int LOOK = 130;            // three times over: long enough to come back to it

    /// Opens it in a moment, if the pointer is still here then.
    private void entered () {
        if (!may_peek || opening || waiting != 0) return;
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
            if (opening && (RackKey.dragging || busy != null && busy () || under_pointer ())) { off = 0; return Source.CONTINUE; }
            if (opening && ++off < 3) return Source.CONTINUE;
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
        if (open == opening || open && !may_peek) return;
        opening = open;
        if (open && !peeking) {
            shut_width = (int) bounds ().size.width;
            peeking = true;
            peeked ();
            int wide;
            measure (Gtk.Orientation.HORIZONTAL, -1, null, out wide, null, null);
            reach = int.max (0, wide - shut_width);
        }
        if (!Gtk.Settings.get_default ().gtk_enable_animations || !get_mapped ()) { arrive (open ? 1 : 0); return; }
        if (tick != 0) return;              // on its way: it turns round
        int64 last = 0;
        tick = add_tick_callback ((w, clock) => {
            int64 now = clock.get_frame_time ();
            double step = last == 0 ? 0 : (now - last) / (WAY * 1000.0);
            last = now;
            part = (part + (opening ? step : -step)).clamp (0, 1);
            if (part != (opening ? 1 : 0)) { move (); return Source.CONTINUE; }
            tick = 0;
            arrive (part);
            return Source.REMOVE;
        });
    }
    private void move () {
        drawn = (int) Math.round (reach * part * part * (3 - 2 * part));
        slid ();
        queue_draw ();
    }
    private void arrive (double at) {
        part = at;
        if (at == 0) reach = 0;
        move ();
        if (at == 0 && peeking) { peeking = false; peeked (); }
    }
    /// Shut at once, by who is laying the window out.
    private void stay_shut () {
        if (!peeking) return;
        if (tick != 0) { remove_tick_callback (tick); tick = 0; }
        opening = peeking = false;
        part = reach = 0;
        move ();
    }
    /// With its padding, which get_width () leaves out.
    private Graphene.Rect bounds () {
        Graphene.Rect all;
        if (!compute_bounds (this, out all)) all = Graphene.Rect.zero ();
        return all;
    }
    /// Only as far as the sheet's edge.
    protected override void snapshot (Gtk.Snapshot s) {
        if (!peeking) { base.snapshot (s); return; }
        var all = bounds ();
        all.size.width = shut_width + drawn;
        s.push_clip (all);
        base.snapshot (s);
        s.pop ();
    }
    public override void dispose () { stop_waiting (); base.dispose (); }

    public Rack () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        add_css_class ("rack");
        Crimson.on_glass (this);
        hexpand = false;            // as wide as online.css says, whatever is in it
        heading = title ("Tabs");
        heading.hexpand = true;
        fold = tool ("sidebar-show-symbolic", "win.fold-tabs", fold_words);
        top.append (heading);
        top.append (fold);
        add = tool ("list-add-symbolic", "win.new-tab", add_words);
        Crimson.label_key (add, "New tab", "Ctrl+T");
        top.append (add);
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

    /// A key with its name beside its picture, for when the rack is open for the pointer.
    private static Gtk.Button tool (string icon, string action, Gtk.Label words) {
        var inside = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        inside.halign = Gtk.Align.CENTER;
        inside.append (new Gtk.Image.from_icon_name (icon));
        inside.append (words);
        words.add_css_class ("key-words");
        words.visible = false;
        var key = new Gtk.Button ();
        Crimson.key_round (key, inside);
        key.add_css_class ("rack-tool");
        key.valign = Gtk.Align.CENTER;
        key.action_name = action;
        return key;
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
        for (var k = keys.get_first_child (); k != null; k = k.get_next_sibling ()) ((RackKey) k).show_as (((RackKey) k).tab == front, folded, peeking);
        if (folded) add_css_class ("folded"); else remove_css_class ("folded");
        if (peeking) add_css_class ("over"); else remove_css_class ("over");
        // open for the pointer, every key stays where it was and has its name beside it
        bool column = folded || peeking;
        top.orientation = column ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        heading.visible = !column;
        top.halign = folded ? Gtk.Align.CENTER : Gtk.Align.FILL;
        foreach (var words in new Gtk.Label[] { fold_words, add_words }) {
            words.visible = peeking;
            words.get_parent ().halign = peeking ? Gtk.Align.START : Gtk.Align.CENTER;
        }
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
