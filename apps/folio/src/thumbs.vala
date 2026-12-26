// SPDX-License-Identifier: GPL-3.0-or-later
// The pages small: down the side, and all together to be put in order.
namespace Folio {

/// Small pictures of the pages, drawn one at a time when the page being read needs nothing.
public class Thumbs : Object {
    private const double LONG = 220;            // dots on a page's longer side
    private Work work;
    private PageView view;
    private int factor;
    private class Small : Object { public string key; public State state; public Cairo.ImageSurface bare; public double scale; public Gdk.Texture picture; }
    private HashTable<int, Small> made = new HashTable<int, Small> (direct_hash, direct_equal);
    private GenericArray<Thumb> waiting = new GenericArray<Thumb> ();
    private bool drawing = false;

    public Thumbs (Work work, PageView view) {
        this.work = work;
        this.view = view;
        factor = int.max (1, view.scale_factor);
        view.idle.connect (() => start ());
    }

    /// The page's picture if there's one; <now> is false when it's out of date and has to be asked for.
    public Gdk.Texture? picture_for (Place p, out bool now) {
        var s = made[p.id];
        now = false;
        if (s == null) return null;
        var look = new Look (work.now, p);
        if (s.key != key (p, look)) return s.picture;
        if (s.state != work.now) { finish (s, p, look); }
        now = true;
        return s.picture;
    }

    private static string key (Place p, Look look) { return "%d %d %d %s".printf (p.source.id, p.page, p.turn, look.key); }

    private void finish (Small s, Place p, Look look) {
        var i = new Cairo.ImageSurface (Cairo.Format.ARGB32, s.bare.get_width (), s.bare.get_height ());
        var cr = new Cairo.Context (i);
        cr.set_source_surface (s.bare, 0, 0);
        cr.paint ();
        cr.scale (s.scale, s.scale);
        turn_to (cr, p);
        look.draw (cr);
        s.picture = texture_of (i);
        s.state = work.now;
    }

    public void want (Thumb t) {
        for (uint i = 0; i < waiting.length; i++) if (waiting[i] == t) return;
        waiting.add (t);
        start ();
    }

    private void start () { if (!drawing && waiting.length > 0) { drawing = true; Idle.add (() => { go.begin (); return GLib.Source.REMOVE; }, Priority.LOW); } }

    private async void go () {
        while (waiting.length > 0 && !view.busy) {
            var t = waiting.steal_index (waiting.length - 1);       // the last to come into view is what's being looked at
            var p = t.place;
            if (p == null || !t.get_mapped ()) continue;
            var look = new Look (work.now, p);
            var k = key (p, look);
            if (made[p.id] == null || made[p.id].key != k) {
                double s = LONG * factor / double.max (p.w, p.h);
                try {
                    var small = new Small ();
                    small.bare = yield p.source.picture (p.page, s, 0, 0, int.max (1, (int) (p.w * s)), int.max (1, (int) (p.h * s)), p.turn, look.hide, look.ticks);
                    small.key = k;
                    small.scale = s;
                    finish (small, p, new Look (work.now, p));
                    if (made.length > 600) made.remove_all ();
                    made[p.id] = small;
                } catch (Error e) { debug ("no small picture: %s", e.message); continue; }
            }
            t.queue_draw ();
        }
        drawing = false;
    }
}

/// One small page, with its number under it when it stands in a list.
public class Thumb : Gtk.Widget {
    public Place? place { get; private set; }
    private Thumbs thumbs;
    private int side;

    public Thumb (Thumbs thumbs, int side) {
        this.thumbs = thumbs;
        this.side = side;
        halign = Gtk.Align.CENTER;
    }

    public void show_place (Place? p) { place = p; queue_resize (); queue_draw (); }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min_base = nat_base = -1;
        min = nat = o == Gtk.Orientation.HORIZONTAL ? side : (int) (side * 1.36);
    }

    public override void snapshot (Gtk.Snapshot snap) {
        if (place == null) return;
        double w = get_width (), h = get_height (), s = double.min ((w - 8) / place.w, (h - 8) / place.h);
        double pw = place.w * s, ph = place.h * s;
        var r = Graphene.Rect ().init ((float) Math.round ((w - pw) / 2), (float) Math.round ((h - ph) / 2), (float) Math.round (pw), (float) Math.round (ph));
        var edge = Gsk.RoundedRect ().init_from_rect (r, 0);
        snap.append_outset_shadow (edge, Gdk.RGBA () { alpha = 0.6f }, 0, 0, 1, 0);
        snap.append_outset_shadow (edge, Gdk.RGBA () { alpha = 0.4f }, 0, 1, 0, 4);
        snap.append_color (Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 1 }, r);
        bool now;
        var t = thumbs.picture_for (place, out now);
        if (t != null) snap.append_scaled_texture (t, Gsk.ScalingFilter.TRILINEAR, r);
        if (!now) thumbs.want (this);
    }
}

/// The pages down the side; the one being read is marked.
public class PageList : Gtk.Box {
    private Work work;
    private PageView view;
    private ListStore list = new ListStore (typeof (Place));
    private Gtk.SingleSelection choice;
    private Gtk.ListView pages;
    private bool following = false;

    public PageList (Work work, PageView view, Thumbs thumbs) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        this.work = work;
        this.view = view;
        choice = new Gtk.SingleSelection (list);
        choice.autoselect = false;
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            b.append (new Thumb (thumbs, 112));
            var n = new Gtk.Label ("");
            n.add_css_class ("caption");
            b.append (n);
            b.margin_top = b.margin_bottom = 4;
            i.child = b;
        });
        f.bind.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var t = (Thumb) i.child.get_first_child ();
            t.show_place ((Place) i.item);
            ((Gtk.Label) t.get_next_sibling ()).label = "%u".printf (i.position + 1);
            i.accessible_label = "Page %u".printf (i.position + 1);
        });
        pages = new Gtk.ListView (choice, f);
        pages.update_property (Gtk.AccessibleProperty.LABEL, "Pages", -1);
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.vexpand = true;
        s.child = pages;
        append (s);
        choice.selection_changed.connect (() => { if (!following && choice.selected != Gtk.INVALID_LIST_POSITION && choice.selected != view.current) view.go ((int) choice.selected); });
        work.changed.connect (() => fill ());
        view.moved.connect (() => follow ());
        fill ();
    }

    private void fill () {
        following = true;
        Object[] all = {};
        foreach (var p in work.now.places) all += p;
        bool same = list.get_n_items () == all.length;
        for (uint i = 0; same && i < all.length; i++) same = list.get_item (i) == all[i];
        if (!same) list.splice (0, list.get_n_items (), all);
        else for (var c = pages.get_first_child (); c != null; c = c.get_next_sibling ()) redraw (c);
        following = false;
        follow ();
    }

    internal static void redraw (Gtk.Widget w) {
        if (w is Thumb) { w.queue_draw (); return; }
        for (var c = w.get_first_child (); c != null; c = c.get_next_sibling ()) redraw (c);
    }

    private void follow () {
        if (following || list.get_n_items () == 0) return;
        uint at = view.current;
        if (choice.selected == at) return;
        following = true;
        choice.selected = at;
        if (get_mapped ()) pages.scroll_to (at, Gtk.ListScrollFlags.NONE, null);
        following = false;
    }
}

/// All the pages, to choose, drag into order, turn and take out.
public class PageTable : Gtk.Box {
    private Work work;
    private ListStore list = new ListStore (typeof (Place));
    private Gtk.MultiSelection choice;
    private Gtk.GridView grid;
    public signal void picked ();
    public signal void open (int page);

    public PageTable (Work work, Thumbs thumbs) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        this.work = work;
        choice = new Gtk.MultiSelection (list);
        choice.selection_changed.connect (() => picked ());
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            b.margin_start = b.margin_end = 6;
            b.margin_top = b.margin_bottom = 8;
            b.append (new Thumb (thumbs, 150));
            var n = new Gtk.Label ("");
            n.add_css_class ("caption");
            b.append (n);
            i.child = b;

            var drag = new Gtk.DragSource ();
            drag.actions = Gdk.DragAction.MOVE;
            drag.prepare.connect ((x, y) => {
                if (!choice.is_selected (i.position)) choice.select_item (i.position, true);
                return new Gdk.ContentProvider.for_value ("folio-pages");
            });
            drag.drag_begin.connect ((d) => drag.set_icon (new Gtk.WidgetPaintable (b.get_first_child ()), 40, 40));
            b.add_controller (drag);
            var drop = new Gtk.DropTarget (typeof (string), Gdk.DragAction.MOVE);
            drop.motion.connect ((x, y) => {
                bool after = x > b.get_width () / 2;
                b.remove_css_class (after ? "drop-before" : "drop-after");
                b.add_css_class (after ? "drop-after" : "drop-before");
                return Gdk.DragAction.MOVE;
            });
            drop.leave.connect (() => { b.remove_css_class ("drop-before"); b.remove_css_class ("drop-after"); });
            drop.drop.connect ((v, x, y) => {
                b.remove_css_class ("drop-before");
                b.remove_css_class ("drop-after");
                if (v.get_string () != "folio-pages") return false;
                int to = (int) i.position + (x > b.get_width () / 2 ? 1 : 0);
                var at = chosen ();
                Idle.add (() => { choose (work.move_pages (at, to)); return GLib.Source.REMOVE; });
                return true;
            });
            b.add_controller (drop);
        });
        f.bind.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var t = (Thumb) i.child.get_first_child ();
            t.show_place ((Place) i.item);
            ((Gtk.Label) t.get_next_sibling ()).label = "%u".printf (i.position + 1);
            i.accessible_label = "Page %u".printf (i.position + 1);
        });
        grid = new Gtk.GridView (choice, f);
        grid.max_columns = 12;
        grid.enable_rubberband = true;
        grid.add_css_class ("page-table");
        grid.update_property (Gtk.AccessibleProperty.LABEL, "All pages", -1);
        grid.activate.connect ((n) => open ((int) n));
        var s = new Gtk.ScrolledWindow ();
        s.vexpand = true;
        s.child = grid;
        append (s);
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => {
            var at = chosen ();
            if (at.length == 0) return false;
            if (k == Gdk.Key.Delete) { remove_chosen (); return true; }
            // Alt and the arrows carry the pages along
            if ((m & Gdk.ModifierType.ALT_MASK) == 0) return false;
            if (k == Gdk.Key.Left && at[0] > 0) { choose (work.move_pages (at, at[0] - 1)); return true; }
            if (k == Gdk.Key.Right && at[at.length - 1] + 1 < work.now.places.length) { choose (work.move_pages (at, at[at.length - 1] + 2)); return true; }
            return false;
        });
        grid.add_controller (keys);
        work.changed.connect (() => fill ());
        fill ();
    }

    public signal void none_left ();

    public void remove_chosen () {
        var at = chosen ();
        if (at.length > 0 && !work.remove_pages (at)) none_left ();
    }

    private void fill () {
        Object[] all = {};
        foreach (var p in work.now.places) all += p;
        // only the part that differs, so what's chosen elsewhere stays chosen
        uint n = list.get_n_items (), a = 0, z = 0;
        while (a < n && a < all.length && list.get_item (a) == all[a]) a++;
        while (z < n - a && z < all.length - a && list.get_item (n - 1 - z) == all[all.length - 1 - z]) z++;
        if (a < n || a < all.length) list.splice (a, n - a - z, all[a:all.length - z]);
        PageList.redraw (grid);
        picked ();
    }

    public int[] chosen () {
        int[] r = {};
        for (uint i = 0; i < list.get_n_items (); i++) if (choice.is_selected (i)) r += (int) i;
        return r;
    }

    public void choose (int[] at) {
        choice.unselect_all ();
        foreach (var i in at) choice.select_item (i, false);
        if (at.length > 0) grid.scroll_to (at[0], Gtk.ListScrollFlags.FOCUS, null);
    }

    /// Takes the keys, with this page chosen.
    public void start_at (int page) {
        grid.grab_focus ();
        choose ({ page });
    }

    public void choose_all () { choice.select_all (); }
}

}
