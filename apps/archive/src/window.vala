// SPDX-License-Identifier: GPL-3.0-or-later
// People's Archive: a shelf of free books on this computer, and four sources to find more in (Project
// Gutenberg, Wikisource, the Marxists Internet Archive, ProleWiki's library), with any OPDS catalogue a person adds. The network is used
// only when they search or download; reading happens here, offline (the reading room, reader.vala).
namespace PeoplesArchive {

/// People's Archive's own settings (~/.config/peoples-archive/settings.json; the names the C# version wrote).
public class ArchiveSettings : Object {
    public string wikisource_language = "en";
    public double font_size = 19;
    public string tone = "paper";
    /// false: the screenshots' sample, nothing written.
    public bool keep = true;

    private static string file () { return Path.build_filename (Sources.config_folder (), "settings.json"); }

    public static ArchiveSettings load () {
        var s = new ArchiveSettings ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (file ());
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                var o = root.get_object ();
                var l = ShelfBook.str (o, "WikisourceLanguage");
                if (l.length > 0) s.wikisource_language = l;
                var f = ShelfBook.num (o, "FontSize");
                if (f >= 12 && f <= 34) s.font_size = f;
                var t = ShelfBook.str (o, "Tone");
                if (t == "paper" || t == "sepia" || t == "night") s.tone = t;
            }
        } catch (Error e) { }
        return s;
    }

    public void save () {
        if (!keep) return;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("WikisourceLanguage"); b.add_string_value (wikisource_language);
        b.set_member_name ("FontSize"); b.add_double_value (font_size);
        b.set_member_name ("Tone"); b.add_string_value (tone);
        b.end_object ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        try {
            DirUtils.create_with_parents (Sources.config_folder (), 0755);
            g.to_file (file ());
        } catch (Error e) { }
    }
}

public class ArchiveWindow : Gtk.ApplicationWindow {
    internal Library lib;
    internal ArchiveSettings settings;
    private GenericArray<Source> sources;
    private Net net = new Net ();
    private bool offline;
    private string page = "shelf";
    private string shelf_query = "";
    private int source_index;
    private string query = "";
    private Results? results;
    private GenericArray<Listing> shown = new GenericArray<Listing> ();
    private Cancellable? searching;
    private bool busy;
    private Gtk.Label reading_line = new Gtk.Label ("");
    private bool reading;               // a search is reading a source's lists
    private string message = "";
    private bool message_bad;
    private HashTable<string, double?> downloading = new HashTable<string, double?> (str_hash, str_equal);

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label folder_line = new Gtk.Label ("");
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.FlowBox? books_box;

    /// offline: the screenshots' sample shelf; nothing fetched or saved.
    public ArchiveWindow (Gtk.Application app, Library lib, bool offline = false) {
        Object (application: app, title: "People's Archive");
        set_default_size (1180, 800);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"
        this.lib = lib;
        this.offline = offline;
        settings = offline ? new ArchiveSettings () : ArchiveSettings.load ();
        settings.keep = !offline;
        ReaderWindow.add_tone_css ();
        if (!offline) lib.load ();
        load_sources ();

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 216;
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        brand.margin_start = 10;
        brand.margin_bottom = 18;
        brand.append (Crimson.kicker ("CRIMSON BANNER OS", true));
        var name = new Gtk.Label ("People's Archive");
        name.add_css_class ("display");
        name.xalign = 0;
        name.wrap = true;
        brand.append (name);
        side.append (brand);
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        foot.margin_start = 10;
        foot.margin_end = 4;
        foot.append (Crimson.kicker ("FREE BOOKS · READ OFFLINE"));
        folder_line.add_css_class ("caption");
        folder_line.add_css_class ("muted");
        folder_line.xalign = 0;
        folder_line.wrap = true;
        folder_line.wrap_mode = Pango.WrapMode.WORD_CHAR;
        folder_line.max_width_chars = 26;
        foot.append (folder_line);
        side.append (foot);

        string[] pages = { "shelf", "Shelf", "find", "Find books", "sources", "Sources" };
        for (int i = 0; i < pages.length; i += 2) {
            var id = pages[i];
            var b = Crimson.nav (pages[i + 1]);
            b.set_data<string> ("page", id);
            b.clicked.connect (() => show_page (id));
            nav.append (b);
        }

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        root.append (Crimson.deck_sheet (scroll, "beside"));
        child = root;

        // books dropped on the window join the shelf
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((value, x, y) => {
            var list = (Gdk.FileList) value.get_boxed ();
            foreach (var f in list.get_files ()) {
                var p = f.get_path ();
                if (p != null && Library.is_book (p)) add_file (p);
            }
            show_page ("shelf");
            return true;
        });
        ((Gtk.Widget) this).add_controller (drop);
        close_request.connect (() => { if (searching != null) searching.cancel (); return false; });

        show_page (lib.books.length == 0 ? "find" : "shelf");
    }

    private void load_sources () {
        if (offline) {
            sources = new GenericArray<Source> ();
            sources.add (Sources.gutenberg (Environment.get_tmp_dir ()));
            sources.add (new WikisourceSource (settings.wikisource_language));
            sources.add (new MiaSource (Environment.get_tmp_dir ()));
            sources.add (new ProleWikiSource (Environment.get_tmp_dir ()));
        } else sources = Sources.all (settings.wikisource_language);
        if (source_index >= sources.length) source_index = 0;
    }

    // owned: the page is often shown again by its own name (refresh), and assigning it would free what was passed
    public void show_page (owned string id) {
        page = id;
        for (var c = nav.get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (c.get_data<string> ("page") == id) c.add_css_class ("on"); else c.remove_css_class ("on");
        }
        folder_line.label = "Books are kept in " + lib.folder;
        Gtk.Widget content;
        switch (id) {
        case "find": content = find_page (); break;
        case "sources": content = sources_page (); break;
        default: content = shelf_page (); break;
        }
        scroll.child = content;
    }

    private void refresh () {
        var v = scroll.vadjustment.value;
        show_page (page);
        Idle.add (() => { scroll.vadjustment.value = v; return GLib.Source.REMOVE; });
    }

    private void say (string text, bool bad = false) { message = text; message_bad = bad; }

    private Gtk.Box page_box (string kicker, string title, string about) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        col.margin_start = 22; col.margin_top = 18; col.margin_end = 28; col.margin_bottom = 32;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        head.append (Crimson.kicker (kicker, true));
        head.append (Crimson.display (title));
        head.append (muted (about));
        col.append (head);
        if (message.length > 0) {
            var t = plain (message, true);
            if (message_bad) t.add_css_class ("error");
            col.append (in_panel (t));
            message = "";
        }
        return col;
    }

    internal static Gtk.Label muted (string text) {
        var l = Crimson.muted (text);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 110;
        return l;
    }

    internal static Gtk.Label plain (string text, bool strong = false) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.xalign = 0;
        l.halign = Gtk.Align.START;
        l.max_width_chars = 100;
        if (strong) l.add_css_class ("h2");
        return l;
    }

    internal static Gtk.Box in_panel (Gtk.Widget w) {
        var p = Crimson.panel ();
        p.append (w);
        return p;
    }

    private static Gtk.Box row (int spacing = 8) { return new Gtk.Box (Gtk.Orientation.HORIZONTAL, spacing); }

    // ───────── the shelf ─────────

    private Gtk.Widget shelf_page () {
        var col = page_box ("THE SHELF · ON THIS COMPUTER", "Your books",
            "Books you've downloaded, and any EPUB or text file you add. They're read here, without the network.");
        int reading = 0;
        for (int i = 0; i < lib.books.length; i++) if (lib.books[i].progress > 0 && lib.books[i].progress < 0.995) reading++;
        col.append (Crimson.lcd ({ "BOOKS", "READING", "SOURCES" },
            { "%03d".printf (lib.books.length), "%02d".printf (reading), "%02d".printf (sources.length) }));

        var bar = row (10);
        var search = new Gtk.SearchEntry ();
        search.text = shelf_query;
        search.placeholder_text = "Search your shelf: title, author or source";
        search.width_request = 380;
        search.search_changed.connect (() => {
            shelf_query = search.text;
            fill_books ();
        });
        bar.append (search);
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        bar.append (gap);
        var add = Crimson.pill ("Add a book…");
        add.tooltip_text = "An EPUB or a text file from this computer";
        add.clicked.connect (choose_file);
        bar.append (add);
        col.append (bar);

        if (lib.books.length == 0) {
            var empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
            empty.append (Crimson.kicker ("NOTHING HERE YET", true));
            empty.append (muted ("Find a book in Project Gutenberg, Wikisource, the Marxists Internet Archive or ProleWiki, or drop an EPUB on this window."));
            var go = Crimson.pill ("Find books", true);
            go.halign = Gtk.Align.START;
            go.clicked.connect (() => show_page ("find"));
            empty.append (go);
            col.append (in_panel (empty));
        }
        books_box = new Gtk.FlowBox ();
        books_box.selection_mode = Gtk.SelectionMode.NONE;
        books_box.homogeneous = false;
        books_box.column_spacing = 22;
        books_box.row_spacing = 26;
        books_box.max_children_per_line = 20;
        books_box.halign = Gtk.Align.START;
        books_box.valign = Gtk.Align.START;
        fill_books ();
        col.append (books_box);
        return col;
    }

    private void fill_books () {
        if (books_box == null) return;
        Gtk.Widget? c;
        while ((c = books_box.get_first_child ()) != null) books_box.remove (c);
        var list = lib.search (shelf_query);
        for (int i = 0; i < list.length; i++) books_box.append (card (list[i]));
        if (list.length == 0 && lib.books.length > 0) books_box.append (muted ("Nothing on your shelf matches “%s”.".printf (shelf_query)));
    }

    private Gtk.Widget card (ShelfBook b) {
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        card.width_request = 190;
        var open = new Gtk.Button ();
        open.add_css_class ("flat");
        open.add_css_class ("cover-button");
        open.child = cover (b, 190, 262);
        open.tooltip_text = "Read " + b.title;
        open.clicked.connect (() => read (b));
        card.append (open);
        var t = new Gtk.Label (b.title);
        t.add_css_class ("h2");
        t.wrap = true;
        t.lines = 2;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.max_width_chars = 1;      // as wide as the card, no wider
        t.xalign = 0;
        card.append (t);
        if (b.author.length > 0) {
            var a = Crimson.muted (b.author);
            a.add_css_class ("caption");
            a.ellipsize = Pango.EllipsizeMode.END;
            a.max_width_chars = 1;
            a.xalign = 0;
            card.append (a);
        }
        if (b.progress > 0) {
            var p = new Gtk.ProgressBar ();
            p.fraction = b.progress;
            p.tooltip_text = "%d%% read".printf ((int) (b.progress * 100));
            card.append (p);
        }
        var r = row (6);
        var badge = Crimson.badge (short_name (b.source));
        badge.valign = Gtk.Align.CENTER;
        r.append (badge);
        var remove = new Gtk.Button.with_label ("Remove");
        remove.add_css_class ("flat");
        remove.add_css_class ("caption");
        bool sure = false;
        remove.clicked.connect (() => {
            if (!sure) { sure = true; remove.label = "Remove for good?"; remove.add_css_class ("danger"); return; }
            lib.remove (b);
            say ("Removed %s.".printf (b.title));
            refresh ();
        });
        r.append (remove);
        card.append (r);
        return card;
    }

    private static string short_name (string source) {
        switch (source) {
        case "Project Gutenberg": return "Gutenberg";
        case "Marxists Internet Archive": return "MIA";
        case "Wikisource": case "ProleWiki": return source;
        case "This computer": return "Added";
        default: return Book.trim (source, 16);
        }
    }

    /// A book's cover: its own picture, or one drawn from its title in the deck's colours.
    private Gtk.Widget cover (ShelfBook b, int w, int h) {
        try {
            var book = Book.open (lib.path_of (b));
            if (book.cover_path != null) {
                var bytes = book.read_bytes (book.cover_path);
                if (bytes != null) {
                    var tex = Gdk.Texture.from_bytes (bytes);
                    var pic = new Gtk.Picture.for_paintable (tex);
                    pic.content_fit = Gtk.ContentFit.COVER;
                    pic.set_size_request (w, h);
                    pic.add_css_class ("book-cover");
                    pic.overflow = Gtk.Overflow.HIDDEN;
                    return pic;
                }
            }
        } catch (Error e) { }
        return drawn_cover (b.title, b.author, w, h);
    }

    internal static Gtk.Widget drawn_cover (string title, string author, int w, int h) {
        uint hash = 17;
        for (int i = 0; i < title.length; i++) hash = hash * 31 + (uchar) title[i];
        double[] top;
        switch (hash % 3) {
        case 0: top = new double[] { 0x2A / 255.0, 0x2A / 255.0, 0x2F / 255.0 }; break;
        case 1: top = new double[] { 0x3A / 255.0, 0x10 / 255.0, 0x16 / 255.0 }; break;
        default: top = new double[] { 0x23 / 255.0, 0x2A / 255.0, 0x2E / 255.0 }; break;
        }
        var area = new Gtk.DrawingArea ();
        area.set_size_request (w, h);
        area.set_draw_func ((a, cr, width, height) => {
            // the page: a soft gradient to near-black, round at the corners
            double r = 6;
            cr.new_sub_path ();
            cr.arc (width - r, r, r, -Math.PI / 2, 0);
            cr.arc (width - r, height - r, r, 0, Math.PI / 2);
            cr.arc (r, height - r, r, Math.PI / 2, Math.PI);
            cr.arc (r, r, r, Math.PI, 3 * Math.PI / 2);
            cr.close_path ();
            var g = new Cairo.Pattern.linear (0, 0, 0, height);
            g.add_color_stop_rgb (0, top[0], top[1], top[2]);
            g.add_color_stop_rgb (1, 0x0C / 255.0, 0x0C / 255.0, 0x0E / 255.0);
            cr.set_source (g);
            cr.fill ();
            // the brand's red rule, then the title in a book face and the author under it
            cr.set_source_rgb (0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0);
            cr.rectangle (16, 22, 36, 4);
            cr.fill ();
            var layout = a.create_pango_layout (title);
            layout.set_font_description (Pango.FontDescription.from_string ("Noto Serif, DejaVu Serif, serif Bold 14"));
            layout.set_width ((width - 32) * Pango.SCALE);
            layout.set_wrap (Pango.WrapMode.WORD_CHAR);
            layout.set_height (-6);
            layout.set_ellipsize (Pango.EllipsizeMode.END);
            cr.set_source_rgb (1, 1, 1);
            cr.move_to (16, 36);
            Pango.cairo_show_layout (cr, layout);
            int lw, lh;
            layout.get_pixel_size (out lw, out lh);
            if (author.length > 0) {
                var al = a.create_pango_layout (author);
                al.set_font_description (Pango.FontDescription.from_string ("Noto Sans, sans 9"));
                al.set_width ((width - 32) * Pango.SCALE);
                al.set_wrap (Pango.WrapMode.WORD_CHAR);
                al.set_height (-3);
                al.set_ellipsize (Pango.EllipsizeMode.END);
                cr.set_source_rgb (0xC4 / 255.0, 0xC4 / 255.0, 0xCC / 255.0);
                cr.move_to (16, 36 + lh + 8);
                Pango.cairo_show_layout (cr, al);
            }
        });
        return area;
    }

    internal void read (ShelfBook b) {
        try {
            var r = new ReaderWindow (application, lib, b, settings);
            r.present ();
        } catch (Error e) {
            say ("%s couldn't be opened: %s".printf (b.title, e.message), true);
            refresh ();
        }
    }

    /// A book file given to the app (from the file manager): onto the shelf, and open.
    public void open_file (string file) {
        var b = add_file (file);
        show_page ("shelf");
        if (b != null) read (b);
    }

    private ShelfBook? add_file (string file) {
        if (!FileUtils.test (file, FileTest.IS_REGULAR)) { say ("There's no file %s.".printf (file), true); return null; }
        try {
            var from = Book.open (file).source;
            if (!from.has_prefix ("https://") && !from.has_prefix ("http://")) from = "";
            var had = lib.from_url (from);
            if (had != null) { say ("%s is on the shelf already. Remove it first to add the page as it is now.".printf (had.title)); return had; }
            var b = lib.add (file, from != "" ? "The web" : "This computer", from, "");
            say ("Added %s to the shelf.".printf (b.title));
            return b;
        } catch (Error e) {
            say ("%s couldn't be added: it isn't an EPUB or text file People's Archive can read (%s).".printf (Path.get_basename (file), e.message), true);
            return null;
        }
    }

    private void choose_file () {
        var d = new Gtk.FileDialog ();
        d.title = "Add a book to the shelf";
        var f = new Gtk.FileFilter ();
        f.name = "Books (EPUB, text)";
        f.add_suffix ("epub");
        f.add_suffix ("txt");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        d.open.begin (this, null, (o, res) => {
            try {
                var file = d.open.end (res);
                if (file != null && file.get_path () != null) { add_file (file.get_path ()); show_page ("shelf"); }
            } catch (Error e) { }   // dismissed
        });
    }

    // ───────── finding books ─────────

    private Gtk.Widget find_page () {
        var src = sources[source_index.clamp (0, sources.length - 1)];
        var col = page_box ("FIND BOOKS · FREE TO READ", "Find books",
            "Search a source, and download what you'd like to read. People's Archive goes online only when you search or download.");
        var pills = new Gtk.FlowBox ();
        pills.selection_mode = Gtk.SelectionMode.NONE;
        pills.column_spacing = 8;
        pills.row_spacing = 8;
        // as wide as the page: one that starts at its own width takes that of a single button, and hides the others
        pills.max_children_per_line = 12;
        for (int i = 0; i < sources.length; i++) {
            int k = i;
            var p = Crimson.pill_choice (sources[i].name, i == source_index);
            p.halign = Gtk.Align.START;
            p.clicked.connect (() => {
                if (source_index == k) return;
                source_index = k; results = null; shown = new GenericArray<Listing> ();
                if (searching != null) searching.cancel ();
                searching = null;
                busy = false;
                refresh ();
            });
            pills.append (p);
        }
        col.append (pills);

        var about = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        about.append (Crimson.kicker (src.name.up (), true));
        about.append (muted (src.about));
        var terms = plain ("Terms: %s   ·   Run by %s".printf (src.licence, src.run_by));
        terms.add_css_class ("caption");
        terms.max_width_chars = 150;
        about.append (terms);
        var bar = row (8);
        bar.margin_top = 6;
        var box = new Gtk.Entry ();
        box.text = query;
        box.placeholder_text = (src is WikisourceSource) ? "A title, an author or a phrase"
            : (src is ProleWikiSource) ? "A title, a writer, a subject or a text's address" : "A title or an author";
        box.width_request = 420;
        var go = Crimson.pill (busy ? "Searching…" : "Search", true);
        go.sensitive = !busy;
        go.clicked.connect (() => { query = box.text.strip (); search.begin (src, null); });
        box.activate.connect (() => { query = box.text.strip (); search.begin (src, null); });
        bar.append (box);
        bar.append (go);
        if (!(src is WikisourceSource)) {
            var browse = Crimson.pill ("Browse");
            browse.sensitive = !busy;
            browse.clicked.connect (() => { query = ""; search.begin (src, null); });
            bar.append (browse);
        }
        about.append (bar);
        col.append (in_panel (about));

        if (busy && reading) {
            // the label is changed where it stands, so what's being typed isn't disturbed
            var line = row (12);
            var spin = new Gtk.Spinner ();
            spin.spinning = true;
            line.append (spin);
            if (reading_line.parent != null) reading_line.unparent ();
            line.append (reading_line);
            var stop = Crimson.pill ("Stop");
            stop.clicked.connect (() => {
                if (searching != null) searching.cancel ();
                searching = null;
                busy = false;
                say ("Stopped. The lists read so far are kept.");
                refresh ();
            });
            line.append (stop);
            col.append (line);
        }
        if (results != null && results.note != null) col.append (muted (results.note));
        if (shown.length > 0) {
            var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            bool shelves = shown[0].shelf != null;
            var head = "%d %s".printf (shown.length, shelves ? (shown.length == 1 ? "LIST" : "LISTS") : shown.length == 1 ? "BOOK" : "BOOKS");
            if (query.length > 0) head += " FOR “%s”".printf (query.up ());
            list.append (Crimson.kicker (head));
            for (int i = 0; i < shown.length; i++) {
                if (i > 0) list.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
                list.append (listing_row (src, shown[i]));
            }
            if (results != null && results.next != null) {
                var more = Crimson.pill (busy ? "Loading…" : "More");
                more.sensitive = !busy;
                more.halign = Gtk.Align.START;
                more.margin_top = 12;
                var next = results.next;
                more.clicked.connect (() => search.begin (src, next));
                list.append (more);
            }
            col.append (in_panel (list));
        } else if (busy && !reading) {
            var s = new Gtk.Spinner ();
            s.spinning = true;
            s.halign = Gtk.Align.START;
            col.append (s);
        } else if (results != null && results.note == null && !busy)
            col.append (muted ("Nothing found. Try fewer or other words, or another source."));
        return col;
    }

    private Gtk.Widget listing_row (Source src, Listing l) {
        var r = row (12);
        r.margin_top = 10; r.margin_bottom = 10;
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        text.hexpand = true;
        var t = plain (l.title, true);
        text.append (t);
        if (l.author.length > 0) text.append (plain (l.author));
        if (l.summary.length > 0) {
            var s = muted (l.summary);
            s.add_css_class ("caption");
            s.lines = 2;
            s.ellipsize = Pango.EllipsizeMode.END;
            text.append (s);
        }
        r.append (text);
        var actions = row (6);
        actions.valign = Gtk.Align.START;
        var have = lib.from_url (l.page);
        if (have == null && l.download != null) have = lib.from_url (l.download);
        if (l.shelf != null) {
            var open = Crimson.pill ("Open", true);
            open.tooltip_text = "The texts in " + l.title;
            open.clicked.connect (() => { query = l.shelf; search.begin (src, null); });
            actions.append (open);
        } else if (have != null) {
            var read_b = Crimson.pill ("Read", true);
            var book = have;
            read_b.clicked.connect (() => read (book));
            actions.append (read_b);
        } else if (downloading.contains (l.page)) {
            var p = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
            p.width_request = 120;
            p.valign = Gtk.Align.CENTER;
            var bar = new Gtk.ProgressBar ();
            double f = downloading.get (l.page) ?? 0;
            if (f <= 0) bar.pulse (); else bar.fraction = f;
            p.append (bar);
            var w = Crimson.muted ("Downloading…");
            w.add_css_class ("caption");
            w.xalign = 0;
            p.append (w);
            actions.append (p);
        } else {
            var dl = Crimson.pill ("Download", true);
            dl.clicked.connect (() => download.begin (src, l));
            actions.append (dl);
        }
        if (l.page.has_prefix ("http")) {
            var pg = Crimson.pill ("Its page");
            pg.tooltip_text = l.page;
            pg.clicked.connect (() => new Gtk.UriLauncher (l.page).launch.begin (this, null));
            actions.append (pg);
        }
        r.append (actions);
        return r;
    }

    private async void search (Source src, string? next) {
        if (offline) return;
        if (searching != null) searching.cancel ();
        var c = new Cancellable ();
        searching = c;
        busy = true;
        reading = false;
        if (next == null) { shown = new GenericArray<Listing> (); results = null; }
        refresh ();
        var watch = src.reading.connect ((done, of) => {
            if (searching != c) return;
            reading_line.label = "Reading %s's lists: %d of %d".printf (src.name, done, of);
            if (reading) return;
            reading = true;
            refresh ();
        });
        try {
            var r = yield src.search (net, query, next, c);
            if (c.is_cancelled ()) return;
            results = r;
            for (int i = 0; i < r.books.length; i++) {
                bool seen = false;
                for (int k = 0; k < shown.length && !seen; k++) seen = shown[k].page == r.books[i].page;
                if (!seen) shown.add (r.books[i]);
            }
        } catch (Error e) {
            if (c.is_cancelled ()) return;
            results = null;
            say ("%s couldn't be reached or read: %s".printf (src.name, e.message), true);
        }
        finally { src.disconnect (watch); }
        if (searching == c) { busy = false; searching = null; }
        if (page == "find") refresh ();
    }

    private async void download (Source src, Listing l) {
        if (offline || downloading.contains (l.page)) return;
        downloading.insert (l.page, 0);
        refresh ();
        var tmp = Path.build_filename (Environment.get_tmp_dir (), "peoples-archive-" + Uuid.string_random ());
        int last_step = -1;
        try {
            yield src.fetch_book (net, l, tmp, (p) => {
                downloading.insert (l.page, p);
                int step = (int) (p * 20);              // the page is drawn again every 5%
                if (step == last_step) return;
                last_step = step;
                if (page == "find") refresh ();
            }, null);
            var b = lib.add (tmp, src.name, l.page, l.licence, l.title, l.author);
            say ("%s is on your shelf.".printf (b.title));
        } catch (Error e) {
            say ("%s couldn't be downloaded: %s".printf (l.title, e.message), true);
        }
        downloading.remove (l.page);
        FileUtils.remove (tmp);
        refresh ();
    }

    // ───────── sources ─────────

    private Gtk.Widget sources_page () {
        var col = page_box ("SOURCES · WHERE BOOKS COME FROM", "Sources",
            "Every source here offers books free to read, and says what you may share. People's Archive asks one only when you search or download, says who's asking, and fetches one book at a time.");
        for (int i = 0; i < sources.length; i++) {
            var s = sources[i];
            var p = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var head = row (8);
            var k = Crimson.kicker (s.name.up (), true);
            k.hexpand = true;
            head.append (k);
            var custom = s as OpdsSource;
            if (custom != null && custom.custom) {
                var rm = new Gtk.Button.with_label ("Remove");
                rm.add_css_class ("flat");
                var start = custom.start;
                rm.clicked.connect (() => {
                    var list = Sources.load_catalogues ();
                    for (int j = list.length - 1; j >= 0; j--) if (list[j].url == start) list.remove_index (j);
                    try { Sources.save_catalogues (list); } catch (Error e) { say ("The catalogues couldn't be saved: " + e.message, true); }
                    load_sources ();
                    source_index = 0;
                    refresh ();
                });
                head.append (rm);
            }
            p.append (head);
            p.append (muted (s.about));
            var terms = plain ("Terms: " + s.licence);
            terms.add_css_class ("caption");
            p.append (terms);
            var by = plain ("Run by: " + s.run_by);
            by.add_css_class ("caption");
            p.append (by);
            var ws = s as WikisourceSource;
            if (ws != null) {
                string[] langs = { "en", "fr", "de", "es", "it", "pt", "ru", "pl", "zh", "ar", "la" };
                string[] names = { "English", "Français", "Deutsch", "Español", "Italiano", "Português", "Русский", "Polski", "中文", "العربية", "Latina" };
                var lang = new Gtk.DropDown.from_strings (names);
                uint at = 0;
                for (uint j = 0; j < langs.length; j++) if (langs[j] == ws.language) at = j;
                lang.selected = at;
                lang.notify["selected"].connect (() => {
                    var chosen = langs[lang.selected];
                    if (chosen == settings.wikisource_language) return;
                    settings.wikisource_language = chosen;
                    settings.save ();
                    load_sources ();
                    Idle.add (() => { refresh (); return GLib.Source.REMOVE; });
                });
                var r = row (10);
                var l = new Gtk.Label ("Wikisource in");
                l.valign = Gtk.Align.CENTER;
                r.append (l);
                r.append (lang);
                p.append (r);
            }
            col.append (in_panel (p));
        }

        var add = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        add.append (Crimson.kicker ("ADD AN OPDS CATALOGUE", true));
        add.append (muted ("Many libraries and publishers offer a catalogue for reading apps (OPDS). Give its address; if it asks you to sign in (Standard Ebooks' does, for its patrons), your user name or email too."));
        var name = new Gtk.Entry ();
        name.placeholder_text = "Its name";
        name.width_request = 220;
        var url = new Gtk.Entry ();
        url.placeholder_text = "https://…/opds";
        url.width_request = 360;
        var user = new Gtk.Entry ();
        user.placeholder_text = "User name or email (if it asks)";
        user.width_request = 240;
        var go = Crimson.pill ("Add", true);
        go.clicked.connect (() => {
            var u = url.text.strip ();
            string? host = null, scheme = null;
            try { var parsed = Uri.parse (u, UriFlags.NONE); host = parsed.get_host (); scheme = parsed.get_scheme (); } catch (Error e) { }
            if (host == null || host.length == 0 || (scheme != "https" && scheme != "http")) {
                say ("Give the catalogue's full web address, starting https://.", true);
                refresh ();
                return;
            }
            var list = Sources.load_catalogues ();
            for (int j = list.length - 1; j >= 0; j--) if (list[j].url == u) list.remove_index (j);
            list.add (new SavedCatalogue (name.text.strip ().length == 0 ? host : name.text.strip (), u, user.text.strip ()));
            try {
                Sources.save_catalogues (list);
                say ("Added. It's in Find books.");
            } catch (Error e) { say ("The catalogue couldn't be saved: " + e.message, true); }
            load_sources ();
            refresh ();
        });
        var fields = new Gtk.FlowBox ();
        fields.selection_mode = Gtk.SelectionMode.NONE;
        fields.column_spacing = 8;
        fields.row_spacing = 8;
        fields.max_children_per_line = 4;
        fields.halign = Gtk.Align.START;
        fields.append (name); fields.append (url); fields.append (user); fields.append (go);
        add.append (fields);
        col.append (in_panel (add));
        return col;
    }

    /// For the screenshots: a page with sample results, nothing fetched or saved.
    public void sample (string id) {
        if (id == "find") {
            source_index = 0;
            query = "manifesto";
            results = new Results ();
            shown = new GenericArray<Listing> ();
            string[] rows = {
                "The Communist Manifesto", "Karl Marx, Friedrich Engels", "The 1888 English translation by Samuel Moore, edited by Engels.", "https://www.gutenberg.org/ebooks/61",
                "Pride and Prejudice", "Jane Austen", "", "https://www.gutenberg.org/ebooks/1342",
                "The Iron Heel", "Jack London", "A novel of the struggle between the oligarchy and the working class.", "https://www.gutenberg.org/ebooks/1164"
            };
            for (int i = 0; i < rows.length; i += 4) {
                var l = new Listing ();
                l.title = rows[i]; l.author = rows[i + 1]; l.summary = rows[i + 2]; l.page = rows[i + 3]; l.source = "Project Gutenberg";
                shown.add (l);
            }
        }
        if (id == "prolewiki") {
            source_index = 3;
            query = "karl marx";
            results = new Results ();
            results.next = "rest";
            results.note = "Looked in 2 of the library's 152 lists so far. More looks in the others, which takes a few minutes the first time.";
            shown = new GenericArray<Listing> ();
            string[] rows = {
                "On the Jewish question", "Karl Marx", "1843 · Book · Marx examines the issue of religious identity and political emancipation.", "https://en.prolewiki.org/wiki/Library:On_the_Jewish_question",
                "Manifesto of the Communist Party", "Karl Marx and Friedrich Engels", "1848-02 · Manifesto", "https://en.prolewiki.org/wiki/Library:Manifesto_of_the_Communist_Party",
                "Wage labour and capital", "Karl Marx", "1849 · Pamphlet", "https://en.prolewiki.org/wiki/Library:Wage_labour_and_capital"
            };
            for (int i = 0; i < rows.length; i += 4) {
                var l = new Listing ();
                l.title = rows[i]; l.author = rows[i + 1]; l.summary = rows[i + 2]; l.page = rows[i + 3]; l.source = "ProleWiki";
                shown.add (l);
            }
            show_page ("find");
            return;
        }
        show_page (id);
    }
}

}
