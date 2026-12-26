// SPDX-License-Identifier: GPL-3.0-or-later
// Making shelves (shelf-model.vala), giving them as a file, and taking in those that others give.
namespace Online {

public class Shelves : Object {
    public ShelfRack rack { get; private set; }
    private unowned App app;
    private Bytes? pretend;                 // the self-test's key
    /// The editor that's open, for the self-test.
    public weak ShelfEditor? editor;

    public Shelves (App app, string data) {
        this.app = app;
        rack = new ShelfRack (Path.build_filename (data, "redstaros", "online-shelves"));
    }

    private void changed () {
        app.rebuild_menus ();
        app.tell_own_pages (START_URL, "location.reload()");
    }

    // ── the key to sign with: one for each person, in the desktop's keyring ──

    private static Secret.Schema schema () { return new Secret.Schema ("org.redstaros.Online.Signing", Secret.SchemaFlags.NONE, "for", Secret.SchemaAttributeType.STRING); }

    private async Bytes signing_key () throws Error {
        if (app.self_test) {
            if (pretend == null) pretend = Keys.Soft.make ();
            return pretend;
        }
        var about = new HashTable<string, string> (str_hash, str_equal);
        about["for"] = "shelves";
        // one that's there but locked must never be written over
        foreach (var r in yield Secret.password_searchv (schema (), about, Secret.SearchFlags.ALL | Secret.SearchFlags.UNLOCK | Secret.SearchFlags.LOAD_SECRETS, null)) {
            var secret = yield r.retrieve_secret (null);
            if (secret == null || secret.get_text () == null) throw new IOError.PERMISSION_DENIED ("the keyring is locked");
            return new Bytes (Base64.decode (secret.get_text ()));
        }
        var key = Keys.Soft.make ();
        if (key == null) throw new IOError.FAILED ("no key could be made");
        yield Secret.password_storev (schema (), about, Secret.COLLECTION_DEFAULT, "What Crimson Online signs shelves with", Base64.encode (key.get_data ()), null);
        return key;
    }

    // ── making and giving ──

    public void edit (BrowserWindow w, PageShelf? s) { new ShelfEditor (app, w, s).present (); }

    internal void save (ShelfEditor e, PageShelf s) throws Error {
        rack.save (s);
        changed ();
        app.tell_own_pages (s.address, "location.reload()");
        app.happened ("shelf-saved");
    }

    /// As text to give away; null when the person thinks better of it.
    public async string? sealed (Gtk.Window w, PageShelf s) throws Error {
        Bytes? key = null;
        try { key = yield signing_key (); }
        catch (Error e) {
            printerr ("online: the keyring: %s\n", e.message);
            if ((yield Crimson.ask (w, "Give “%s” without a signature?".printf (s.name), "The key to sign with is kept in the desktop's keyring, and it didn't open. Without a signature, nobody can tell whether the shelf was changed on the way.",
                { "Cancel", "Give It Unsigned" }, 0, 1, false)) != 1) return null;
        }
        return s.to_file (key);
    }

    public async void give (Gtk.Window w, PageShelf s) {
        try {
            var words = yield sealed (w, s);
            if (words == null) return;
            var d = new Gtk.FileDialog ();
            d.title = "Give a Shelf";
            d.initial_name = LibraryShelf.file_name (s.name) + ".cbshelf";
            File? f = null;
            try { f = yield d.save (w, null); } catch (Error e) { return; }     // cancelled
            yield f.replace_contents_async (words.data, null, false, FileCreateFlags.REPLACE_DESTINATION, null, null);
            yield Crimson.tell (w, "“%s” is ready to give".printf (s.name), "Send the file “%s” any way you like. It has the addresses, your notes and the name you signed with, and nothing else.%s".printf (f.get_basename (),
                " Whoever gets it can compare your sign, %s, with you.".printf (PageShelf.from_file (words).sign)));
        } catch (Error e) { yield Crimson.tell (w, "The shelf wasn't saved as a file", e.message); }
    }

    // ── taking one in ──

    public async void choose (BrowserWindow w) {
        var d = new Gtk.FileDialog ();
        d.title = "Open a Shelf";
        var kinds = new GLib.ListStore (typeof (Gtk.FileFilter));
        var kind = new Gtk.FileFilter ();
        kind.name = "Shelves (.cbshelf)";
        kind.add_suffix ("cbshelf");
        kind.add_suffix ("crimsonshelf");      // before .cbshelf
        kinds.append (kind);
        d.filters = kinds;
        try { yield receive (w, yield d.open (w, null)); } catch (Error e) { }      // cancelled
    }

    /// Who it's from, as far as that can be told.
    public string hand (PageShelf s) {
        var by = s.by != "" ? "“%s”".printf (s.by) : "somebody who gave no name";
        if (s.key == "") return "It says it's from %s, but it isn't signed, so anyone could have made or changed it.".printf (by);
        var other = rack.same_hand (s);
        if (other != null && other.by == s.by) return "Signed by %s, the same hand as “%s”. Their sign is %s.".printf (by, other.name, s.sign);
        if (other != null) return "Signed by %s, the same hand as “%s”, which was signed “%s”. Their sign is %s.".printf (by, other.name, other.by, s.sign);
        foreach (var o in rack.all ()) if (s.by != "" && o.by == s.by && !o.mine && o.key != s.key)
            return "Signed by %s, but not by the hand that signed “%s” with the same name. Ask them whether their sign is %s.".printf (by, o.name, s.sign);
        return "Signed by %s, whose hand is new here. Ask them whether their sign is %s.".printf (by, s.sign);
    }

    public async PageShelf? receive (BrowserWindow w, File f) {
        try {
            var info = yield f.query_info_async (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
            if (info.get_size () > 8 * 1024 * 1024) throw new ShelfTrouble.UNREADABLE ("It's too big to be a shelf.");
            uint8[] data;
            yield f.load_contents_async (null, out data, null);
            var words = ((string) data).make_valid ();
            var s = PageShelf.from_file (words);
            s.place = ShelfRack.place_for (s);
            var many = s.pages.length == 1 ? "1 page" : "%d pages".printf (s.pages.length);
            if (!app.self_test && (yield Crimson.ask (w, "Keep the shelf “%s”?".printf (s.name), "%s, with notes. %s%s".printf (many, hand (s),
                rack.find (s.place) != null ? " It takes the place of the one you had." : ""), { "Cancel", "Keep It" }, 0, 1, false)) != 1) return null;
            s = rack.take (words);
            changed ();
            w.add_tab (s.address, true);
            return s;
        } catch (Error e) {
            if (app.self_test) printerr ("online: a shelf: %s\n", e.message);
            else yield Crimson.tell (w, "That shelf can't be opened", e.message);
            return null;
        }
    }

    public async void drop (BrowserWindow w, PageShelf s) {
        if (!app.self_test && (yield Crimson.ask (w, "Remove the shelf “%s”?".printf (s.name), s.mine ? "Its notes are deleted for good. Those you gave it to keep theirs." : "You'd need its file again to bring it back.",
            { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        rack.remove (s);
        for (int i = 0; i < w.tabs.get_n_pages (); i++) {
            var t = (Tab) w.tabs.get_nth_page (i);
            if (t.shown_uri == s.address) t.load (START_URL);
        }
        changed ();
    }
}

/// Choosing the pages, and writing the notes.
public class ShelfEditor : Gtk.Window {
    private unowned App app;
    private PageShelf shelf;
    private Gtk.Entry name_box = new Gtk.Entry ();
    private Gtk.Entry by_box = new Gtk.Entry ();
    private Gtk.Entry about_box = new Gtk.Entry ();
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.SearchEntry look = new Gtk.SearchEntry ();
    private Gtk.ListBox finds = new Gtk.ListBox ();
    private GenericArray<ShelfPage> chosen = new GenericArray<ShelfPage> ();
    private GenericArray<ShelfPage> found = new GenericArray<ShelfPage> ();
    private Gtk.Button done = Crimson.pill ("Save", true);

    public ShelfEditor (App app, BrowserWindow over, PageShelf? old) {
        Object (application: app, transient_for: over, title: old == null ? "Make a Shelf" : "Edit a Shelf", default_width: 620, default_height: 720);
        this.app = app;
        app.shelves.editor = this;
        shelf = old ?? new PageShelf ();
        foreach (var p in shelf.pages) chosen.add (new ShelfPage (p.url, p.title, p.note));
        name_box.text = shelf.name;
        about_box.text = shelf.about;
        by_box.text = shelf.by;
        // the name they signed the last one with
        if (old == null) foreach (var s in app.shelves.rack.all ()) if (s.mine) { by_box.text = s.by; break; }

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        page.append (field (name_box, "Name of the shelf"));
        page.append (field (about_box, "What it's about"));
        page.append (field (by_box, "Signed as"));
        page.append (Crimson.kicker ("On the shelf"));
        page.append (list);
        page.append (Crimson.kicker ("Add a page"));
        look.placeholder_text = "Search the Library and your bookmarks";
        look.update_property (Gtk.AccessibleProperty.LABEL, "Search the Library and your bookmarks", -1);
        look.search_changed.connect (search);
        look.activate.connect (enter);
        page.append (look);
        finds.selection_mode = Gtk.SelectionMode.NONE;
        finds.row_activated.connect ((r) => add_found (r.get_index ()));
        var none = Crimson.muted ("Nothing to add. Keep a page with Ctrl+Shift+S, or bookmark it, and it's offered here.");
        none.margin_top = none.margin_bottom = 12;
        finds.set_placeholder (none);
        page.append (finds);

        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = page;
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (close);
        done.clicked.connect (() => keep ());
        name_box.changed.connect (check);
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.halign = Gtk.Align.END;
        foot.append (cancel);
        foot.append (done);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        all.margin_start = all.margin_end = 18;
        all.margin_top = all.margin_bottom = 16;
        all.append (scroll);
        all.append (foot);
        add_css_class ("passwords");
        child = Crimson.glass_page (this, all, null, foot);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            close ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        show_chosen ();
        search ();
    }

    private static Gtk.Box field (Gtk.Entry e, string name) {
        var l = new Gtk.Label (name);
        l.xalign = 0;
        l.mnemonic_widget = e;
        e.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (l);
        b.append (e);
        return b;
    }

    private void check () { done.sensitive = name_box.text.strip () != "" && chosen.length > 0; }

    private void show_chosen () {
        Gtk.Widget? old;
        while ((old = list.get_first_child ()) != null) list.remove (old);
        if (chosen.length == 0) list.append (Crimson.muted ("Nothing yet. Choose some below."));
        for (int i = 0; i < chosen.length; i++) list.append (row (chosen[i], i));
        check ();
    }

    private Gtk.Widget row (ShelfPage p, int at) {
        var title = new Gtk.Label (p.title != "" ? p.title : p.url);
        title.xalign = 0;
        title.hexpand = true;
        title.ellipsize = Pango.EllipsizeMode.END;
        title.tooltip_text = p.url;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        top.append (title);
        var up = tool ("go-up-symbolic", "Move up", title.label);
        up.sensitive = at > 0;
        up.clicked.connect (() => move (at, at - 1));
        var down = tool ("go-down-symbolic", "Move down", title.label);
        down.sensitive = at < chosen.length - 1;
        down.clicked.connect (() => move (at, at + 1));
        var off = tool ("list-remove-symbolic", "Take off", title.label);
        off.clicked.connect (() => { chosen.remove_index (at); show_chosen (); search (); });
        top.append (up);
        top.append (down);
        top.append (off);
        var note = new Gtk.Entry ();
        note.text = p.note;
        note.placeholder_text = "Why it's here";
        note.update_property (Gtk.AccessibleProperty.LABEL, "Note on " + title.label, -1);
        note.changed.connect (() => { p.note = note.text; });
        var both = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        both.append (top);
        both.append (note);
        return both;
    }

    private static Gtk.Button tool (string icon, string word, string name) {
        var b = Crimson.icon_key (icon, word);
        b.add_css_class ("mini");
        b.update_property (Gtk.AccessibleProperty.LABEL, word + ": " + name, -1);
        return b;
    }

    private void move (int from, int to) {
        var p = chosen[from];
        chosen.remove_index (from);
        chosen.insert (to, p);
        show_chosen ();
        // the keyboard goes along with it
        var w = list.get_first_child ();
        for (int i = 0; i < to && w != null; i++) w = w.get_next_sibling ();
        if (w != null) w.child_focus (Gtk.DirectionType.TAB_FORWARD);
    }

    /// The Library's, then the bookmarks', without those that are there already.
    private void search () {
        const int ROWS = 12;
        var words = look.text.strip ();
        var taken = new GenericSet<string> (str_hash, str_equal);
        foreach (var p in chosen) taken.add (p.url);
        found = new GenericArray<ShelfPage> ();
        if (words != "") foreach (var f in app.library.shelf.search (words, 40, false)) offer (f.kept.url, f.kept.title, taken, ROWS);
        else foreach (var k in app.library.shelf.pages ()) offer (k.url, k.title, taken, ROWS);
        var marks = app.store.bookmarks ();
        var terms = LibraryShelf.fold (words).split (" ");
        for (int i = marks.length - 1; i >= 0 && found.length < ROWS; i--) {
            var all = LibraryShelf.fold (marks[i].title + " " + marks[i].url);
            bool every = true;
            foreach (var t in terms) if (!all.contains (t)) every = false;
            if (every) offer (marks[i].url, marks[i].title, taken, ROWS);
        }
        Gtk.Widget? old;
        while ((old = finds.get_row_at_index (0)) != null) finds.remove (old);
        foreach (var p in found) {
            var title = new Gtk.Label (p.title != "" ? p.title : p.url);
            var where = Crimson.muted (host (p.url));
            var both = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            both.hexpand = true;
            foreach (var l in new Gtk.Label[] { title, where }) {
                l.xalign = 0;
                l.wrap = false;
                l.ellipsize = Pango.EllipsizeMode.END;
                both.append (l);
            }
            var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            b.append (both);
            b.append (new Gtk.Image.from_icon_name ("list-add-symbolic"));
            var r = new Gtk.ListBoxRow ();
            r.child = b;
            r.update_property (Gtk.AccessibleProperty.LABEL, "Add %s, %s".printf (title.label, where.label), -1);
            finds.append (r);
        }
    }
    private void offer (string url, string title, GenericSet<string> taken, int most) {
        if (found.length < most && PageShelf.fits (url) && !taken.contains (url)) { taken.add (url); found.add (new ShelfPage (url, title)); }
    }

    /// The box waits a moment before it searches: what's found may still be for the words before.
    private void enter () {
        if (look.text.strip () == "") return;
        search ();
        add_found (0);
    }

    private void add_found (int i) {
        if (i < 0 || i >= found.length || chosen.length >= PageShelf.MOST) return;
        chosen.add (found[i]);
        announce ("Added " + found[i].title, Gtk.AccessibleAnnouncementPriority.MEDIUM);
        look.text = "";
        show_chosen ();
        search ();
        // on to why it's here
        var last = list.get_last_child ();
        if (last != null) last.get_last_child ().grab_focus ();
    }

    public void keep () {
        shelf.name = name_box.text.strip ();
        shelf.by = by_box.text.strip ();
        shelf.about = about_box.text.strip ();
        shelf.pages = chosen;
        try {
            app.shelves.save (this, shelf);
            var w = transient_for as BrowserWindow;
            close ();
            if (w != null) w.show_own (shelf.address);
        } catch (Error e) { Crimson.tell.begin (this, "The shelf wasn't saved", e.message); }
    }

    /// For the self-test.
    public void write (string name, string by, string words) {
        name_box.text = name;
        by_box.text = by;
        look.text = words;
    }
    /// As Enter does, straight after typing. What it added.
    public string pick (string note) {
        int had = chosen.length;
        look.activate ();
        if (chosen.length == had) return "";
        chosen[had].note = note;
        return chosen[had].url;
    }
    public void swap () { move (1, 0); }
}

}
