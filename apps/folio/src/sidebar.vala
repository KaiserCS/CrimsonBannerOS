// SPDX-License-Identifier: GPL-3.0-or-later
// Beside the pages: the bookmarks, and what's been said on the document.
namespace Folio {

private class Shelf : Object {
    public Bookmark b;
    public Shelf (Bookmark b) { this.b = b; }
}

/// The document's bookmarks, as a tree. The person can add, rename and delete them.
public class BookmarkList : Gtk.Box {
    private Work work;
    private PageView view;
    private Gtk.Window window;
    private Gtk.TreeListModel tree;
    private ListStore top = new ListStore (typeof (Shelf));
    private Gtk.SingleSelection choice;
    private GenericArray<Bookmark>? showing = null;
    private Gtk.Widget none;
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Button rename;
    private Gtk.Button delete;

    public BookmarkList (Work work, PageView view, Gtk.Window window) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        this.work = work;
        this.view = view;
        this.window = window;
        tree = new Gtk.TreeListModel (top, false, false, (o) => {
            var b = ((Shelf) o).b;
            if (b.inside.length == 0) return null;
            var l = new ListStore (typeof (Shelf));
            foreach (var i in b.inside) l.append (new Shelf (i));
            return l;
        });
        choice = new Gtk.SingleSelection (tree);
        choice.autoselect = false;
        choice.can_unselect = true;
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var x = new Gtk.TreeExpander ();
            var l = new Gtk.Label ("");
            l.xalign = 0;
            l.ellipsize = Pango.EllipsizeMode.END;
            x.child = l;
            ((Gtk.ListItem) o).child = x;
        });
        f.bind.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var r = (Gtk.TreeListRow) i.item;
            var x = (Gtk.TreeExpander) i.child;
            x.list_row = r;
            var b = ((Shelf) r.item).b;
            ((Gtk.Label) x.child).label = b.title;
            x.tooltip_text = b.title;
        });
        var list = new Gtk.ListView (choice, f);
        list.single_click_activate = true;
        list.update_property (Gtk.AccessibleProperty.LABEL, "Bookmarks", -1);
        list.activate.connect ((n) => {
            choice.selected = n;
            var b = at (n);
            int i = b == null ? -1 : work.now.index_of (b.on);
            if (i >= 0) view.go (i, b.down);
        });
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = list;
        none = Crimson.muted ("No bookmarks. Add one to come back to a page, or to give readers a table of contents.");
        none.margin_start = none.margin_end = 14;
        none.margin_top = 14;
        none.vexpand = true;
        none.valign = Gtk.Align.START;
        append (none);
        append (scroll);
        var foot = Parts.row ({ Parts.small ("list-add-symbolic", "Bookmark this page (Ctrl+D)", () => add.begin ()),
            rename = Parts.small ("document-edit-symbolic", "Rename the bookmark", () => retitle.begin ()),
            delete = Parts.small ("user-trash-symbolic", "Delete the bookmark", () => take_out ()) }, 2);
        foot.margin_start = 8;
        foot.margin_top = foot.margin_bottom = 4;
        append (foot);
        choice.notify["selected"].connect (() => { rename.sensitive = delete.sensitive = at (choice.selected) != null; });
        work.changed.connect (() => fill ());
        fill ();
    }

    private Bookmark? at (uint n) {
        var r = (Gtk.TreeListRow?) tree.get_item (n);
        return r == null ? null : ((Shelf) r.item).b;
    }

    private void fill () {
        if (showing != work.now.bookmarks) {
            showing = work.now.bookmarks;
            Object[] all = {};
            foreach (var b in showing) all += new Shelf (b);
            top.splice (0, top.get_n_items (), all);
            // the chapters open, if there aren't many
            if (all.length < 12) for (int i = all.length - 1; i >= 0; i--) { var r = (Gtk.TreeListRow) tree.get_item (i); r.expanded = r.expandable; }
        }
        none.visible = showing.length == 0;
        scroll.visible = showing.length > 0;
        rename.sensitive = delete.sensitive = at (choice.selected) != null;
    }

    public async void add () {
        int page = view.current;
        var name = "Page %d".printf (page + 1);
        if (view.has_words) { var w = (yield view.words ()).replace ("\n", " ").strip (); if (w != "") name = w.char_count () > 80 ? w.substring (0, w.index_of_nth_char (80)) + "…" : w; }
        var t = yield Dialogs.words (window, "Bookmark page %d".printf (page + 1), "Name", name, "Add");
        if (t == null || page >= work.now.places.length) return;
        var b = copy (null);
        b.add (new Bookmark (t, work.now.places[page].id, 0));
        work.set_bookmarks (b, "bookmark");
    }

    /// The bookmarks once more, one of them found again in <same>.
    private GenericArray<Bookmark> copy (Bookmark? of, out Bookmark? same = null, out GenericArray<Bookmark>? within = null) {
        same = null;
        within = null;
        return again (work.now.bookmarks, of, ref same, ref within);
    }

    private static GenericArray<Bookmark> again (GenericArray<Bookmark> from, Bookmark? of, ref Bookmark? same, ref GenericArray<Bookmark>? within) {
        var to = new GenericArray<Bookmark> ();
        foreach (var b in from) {
            var c = new Bookmark (b.title, b.on, b.down);
            c.inside = again (b.inside, of, ref same, ref within);
            to.add (c);
            if (b == of) { same = c; within = to; }
        }
        return to;
    }

    private async void retitle () {
        var b = at (choice.selected);
        if (b == null) return;
        var t = yield Dialogs.words (window, "Rename the bookmark", "Name", b.title, "Rename");
        if (t == null) return;
        Bookmark? same;
        var all = copy (b, out same);
        if (same == null) return;
        same.title = t;
        work.set_bookmarks (all, "rename bookmark");
    }

    private void take_out () {
        var b = at (choice.selected);
        if (b == null) return;
        Bookmark? same;
        GenericArray<Bookmark>? within;
        var all = copy (b, out same, out within);
        if (same == null) return;
        within.remove (same);
        work.set_bookmarks (all, "delete bookmark");
    }
}

/// Every mark in the order of the pages, with what's said about it.
public class CommentList : Gtk.Box {
    private Work work;
    private PageView view;
    private ListStore list = new ListStore (typeof (Mark));
    private Gtk.SingleSelection choice;
    private Gtk.Widget none;
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private bool setting = false;

    public CommentList (Work work, PageView view) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        this.work = work;
        this.view = view;
        choice = new Gtk.SingleSelection (list);
        choice.autoselect = false;
        choice.can_unselect = true;
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            b.margin_top = b.margin_bottom = 6;
            var head = new Gtk.Label ("");
            head.add_css_class ("caption");
            head.xalign = 0;
            head.ellipsize = Pango.EllipsizeMode.END;
            b.append (head);
            var said = Parts.plain ("");
            said.lines = 6;
            said.ellipsize = Pango.EllipsizeMode.END;
            b.append (said);
            var after = Crimson.muted ("");
            after.margin_start = 10;
            after.wrap_mode = Pango.WrapMode.WORD_CHAR;
            b.append (after);
            i.child = b;
        });
        f.bind.connect ((o) => {
            var i = (Gtk.ListItem) o;
            var m = (Mark) i.item;
            var head = (Gtk.Label) i.child.get_first_child ();
            var said = (Gtk.Label) head.get_next_sibling ();
            var after = (Gtk.Label) said.get_next_sibling ();
            head.label = "%s · page %d%s".printf (m.kind.words (), work.now.index_of (m.on) + 1, m.who == "" ? "" : " · " + m.who);
            said.label = m.text;
            said.visible = m.text != "";
            var r = new StringBuilder ();
            foreach (var x in replies (work.now, m.id)) { if (r.len > 0) r.append ("\n"); r.append ((x.who == "" ? "" : x.who + ": ") + x.text); }
            after.label = r.str;
            after.visible = r.len > 0;
            i.accessible_label = "%s. %s".printf (head.label, m.text);
        });
        var l = new Gtk.ListView (choice, f);
        l.single_click_activate = false;
        l.update_property (Gtk.AccessibleProperty.LABEL, "Comments", -1);
        l.activate.connect ((n) => { var m = (Mark) list.get_item (n); view.show_mark (m.id); Idle.add (() => { view.open_mark (m); return GLib.Source.REMOVE; }); });
        choice.notify["selected"].connect (() => { if (setting) return; var m = (Mark?) choice.selected_item; if (m != null) view.show_mark (m.id); });
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = l;
        none = Crimson.muted ("No comments yet. Choose words and highlight them, or put a note on a page.");
        none.margin_start = none.margin_end = 14;
        none.margin_top = 14;
        none.vexpand = true;
        none.valign = Gtk.Align.START;
        append (none);
        append (scroll);
        work.changed.connect (() => fill ());
        view.moved.connect (() => follow ());
        map.connect (() => fill ());
        fill ();
    }

    /// What answers a mark, and what answers that, oldest first.
    public static GenericArray<Mark> replies (State s, string id, int depth = 0) {
        var r = new GenericArray<Mark> ();
        if (depth > 20) return r;
        foreach (var m in s.marks) if (m.reply_to == id && id != "") { r.add (m); foreach (var d in replies (s, m.id, depth + 1)) r.add (d); }
        return r;
    }

    private void fill () {
        if (!get_mapped ()) return;
        setting = true;
        var order = new HashTable<int, int> (direct_hash, direct_equal);
        for (int i = 0; i < work.now.places.length; i++) order[work.now.places[i].id] = i;
        var all = new GenericArray<Mark> ();
        foreach (var m in work.now.marks) if (m.kind != Kind.REPLY && m.kind != Kind.TICK && m.kind != Kind.CROSS && order.contains (m.on)) all.add (m);
        all.sort_with_data ((a, b) => {
            int d = order[a.on] - order[b.on];
            return d != 0 ? d : a.box.y < b.box.y ? -1 : a.box.y > b.box.y ? 1 : 0;
        });
        Object[] o = {};
        foreach (var m in all) o += m;
        list.splice (0, list.get_n_items (), o);
        none.visible = o.length == 0;
        scroll.visible = o.length > 0;
        setting = false;
        follow ();
    }

    private void follow () {
        if (setting) return;
        setting = true;
        uint at = Gtk.INVALID_LIST_POSITION;
        if (view.chosen.length == 1) for (uint i = 0; i < list.get_n_items (); i++) if (((Mark) list.get_item (i)).id == view.chosen[0]) at = i;
        if (choice.selected != at) choice.selected = at;
        setting = false;
    }
}

}
