// SPDX-License-Identifier: GPL-3.0-or-later
// What's found under the address while a person types: kept pages by any word in them, then bookmarks and pages visited by their
// names and addresses. All of it is on this computer, and nothing typed is sent anywhere. Enter still searches or opens what's typed, unless a row was
// chosen with the arrow keys.
namespace Online {

public class Finds : Gtk.Popover {
    public signal void chosen (string address);
    private unowned App app;
    private bool in_private;
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Widget under;
    private const int EACH = 4;

    private class Row : Gtk.ListBoxRow {
        public string address;
        public string said;
        public Row (string icon, string title, string line, string address) {
            this.address = address;
            said = title + ", " + line;
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            words.hexpand = true;
            foreach (unowned string s in new string[] { title, line }) {
                var l = s == title && words.get_first_child () == null ? new Gtk.Label (s) : Crimson.muted (s);
                l.xalign = 0;
                l.wrap = false;
                l.ellipsize = Pango.EllipsizeMode.END;
                words.append (l);
            }
            var all = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            all.append (new Gtk.Image.from_icon_name (icon));
            all.append (words);
            child = all;
            update_property (Gtk.AccessibleProperty.LABEL, said, -1);
        }
    }

    public Finds (App app, bool in_private, Gtk.Widget under) {
        this.app = app;
        this.in_private = in_private;
        this.under = under;
        autohide = false;
        can_focus = false;                  // typing goes on
        has_arrow = false;
        position = Gtk.PositionType.BOTTOM;
        add_css_class ("finds");
        list.selection_mode = Gtk.SelectionMode.SINGLE;
        list.row_activated.connect ((r) => { popdown (); chosen (((Row) r).address); });
        child = list;
        set_parent (under);
    }

    public void look (string text) {
        Gtk.Widget? old;
        while ((old = list.get_first_child ()) != null) list.remove (old);
        if (text.strip ().char_count () >= 2) fill (text);
        if (count_later != 0) { Source.remove (count_later); count_later = 0; }
        if (list.get_first_child () == null) { popdown (); return; }
        count_later = Timeout.add (900, () => { count_later = 0; tell_count (); return Source.REMOVE; });     // once the typing stops
        list.width_request = int.max (240, under.get_width () - 24);
        popup ();
    }

    private uint count_later;
    private void tell_count () {
        int n = 0;
        while (list.get_row_at_index (n) != null) n++;
        var w = under.get_root () as BrowserWindow;
        if (!visible || n == 0 || w == null) return;
        if (n == 1) w.say ("1 found. Press Down to choose it");
        else w.say ("%d found. Press Down to choose".printf (n));
    }

    private void fill (string text) {
        foreach (var f in app.library.shelf.search (text, EACH, true)) {
            string line = f.line;
            if (line == "") line = host (f.kept.url);
            list.append (new Row ("folder-documents-symbolic", f.kept.title, "Kept %s · %s".printf (f.kept.day, line), f.kept.file_uri));
        }
        string[] terms = {};
        foreach (var t in LibraryShelf.fold (text).split (" ")) if (t != "") terms += t;
        var known = new GenericSet<string> (str_hash, str_equal);
        var marks = app.store.bookmarks ();
        int n = 0;
        for (int i = marks.length - 1; i >= 0 && n < EACH; i--) if (has (marks[i], terms) && known.add (marks[i].url)) { add ("starred-symbolic", marks[i]); n++; }
        if (in_private) return;
        var seen = app.store.history (400);
        n = 0;
        for (int i = 0; i < seen.length && n < EACH; i++) if (has (seen[i], terms) && known.add (seen[i].url)) { add ("document-open-recent-symbolic", seen[i]); n++; }
    }

    private void add (string icon, Link l) { list.append (new Row (icon, l.title != "" ? l.title : l.url, l.url, l.url)); }

    private static bool has (Link l, string[] terms) {
        var all = LibraryShelf.fold (l.title + " " + l.url);
        foreach (var t in terms) if (!all.contains (t)) return false;
        return terms.length > 0;
    }

    /// Up and Down go through the rows, and past either end back to what was typed. True when the key was for here.
    public bool key (uint key) {
        if (!visible) return false;
        var at = list.get_selected_row ();
        if (key == Gdk.Key.Down || key == Gdk.Key.Up) {
            int n = 0;
            while (list.get_row_at_index (n) != null) n++;
            int to = at == null ? (key == Gdk.Key.Down ? 0 : n - 1) : at.get_index () + (key == Gdk.Key.Down ? 1 : -1);
            list.select_row (to >= 0 && to < n ? list.get_row_at_index (to) : null);
            return true;
        }
        if ((key == Gdk.Key.Return || key == Gdk.Key.KP_Enter) && at != null) { popdown (); chosen (((Row) at).address); return true; }
        return false;
    }

    /// The row chosen, as a screen reader should say it, or "".
    public string said { get { var r = list.get_selected_row () as Row; return r != null ? r.said : ""; } }

    /// For the self-test: what's in the rows.
    public string rows () {
        var out = new StringBuilder ();
        for (int i = 0; list.get_row_at_index (i) != null; i++) out.append (((Row) list.get_row_at_index (i)).said + "\n");
        return visible ? out.str : "";
    }
}

}
