// SPDX-License-Identifier: GPL-3.0-or-later
// Encyclopedia's window: the encyclopedias on this computer at the side, a search along the top, and the article, what
// a search found or one of the other pages on the sheet.
namespace Encyclopedia {

private const string CSS = """
.encyclopedia-brand { font-size: 21px; font-weight: bold; }
menubutton.pill > button { border-radius: 999px; }
.book-picture { border-radius: 5px; }
.found { padding: 9px 12px; border-radius: 8px; }
.found .title { font-size: 12.5pt; font-weight: 600; }
.found .words { font-family: "Noto Serif", serif; }
list.finds, list.finds > row { background: none; }
list.finds > row { padding: 0; border-radius: 8px; }
list.finds > row:hover { background-color: @hover; }
.encyclopedia-nav > *, .encyclopedia-contents > * { outline-offset: -2px; }
.finder { padding: 8px 12px; border-top: 1px solid @border; }
""";

public class EncyclopediaWindow : Gtk.ApplicationWindow {
    /// The window's width under which the places at the side give way to a key.
    private const int COMPACT = 860;

    private Library library;
    private Kiwix kiwix;
    private Book? book;
    internal ArticleView article = new ArticleView ();
    internal GetPage get_page;

    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box right = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box sheet;
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.Button menu = key ("open-menu-symbolic", "Encyclopedias and saved articles");
    private Gtk.Button back = key ("go-previous-symbolic", "Back");
    private Gtk.Button forward = key ("go-next-symbolic", "Forward");
    internal Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.MenuButton contents = new Gtk.MenuButton ();
    private Gtk.Box contents_list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Button save = key ("non-starred-symbolic", "Save this article");
    private Gtk.MenuButton letters = new Gtk.MenuButton ();
    private Gtk.Label letters_size = new Gtk.Label ("100%");
    private bool compact;
    private bool navigating;

    private Gtk.Box home = page_box ();
    private Gtk.Box saved_page = page_box ();
    private Gtk.ListBox by_name = finds ("Articles by name");
    private Gtk.ListBox by_text = finds ("Articles with these words in them");
    private Gtk.Label name_head = Crimson.kicker ("Articles");
    private Gtk.Label text_head = Crimson.kicker ("In the text");
    private Gtk.Label nothing = Crimson.muted ("");
    private Cancellable? searching;
    private Cancellable? choosing;
    private bool typing;            // the search box is being filled by us

    private Gtk.Box finder = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.SearchEntry find = new Gtk.SearchEntry ();
    private Gtk.Label find_count = Crimson.muted ("");
    private Gtk.Label note = new Gtk.Label ("");
    private Gtk.Revealer notes = new Gtk.Revealer ();
    private uint note_timer;

    public EncyclopediaWindow (Gtk.Application app, Library library, Kiwix kiwix) {
        Object (application: app, title: "Encyclopedia");
        this.library = library;
        this.kiwix = kiwix;
        set_default_size (1180, 800);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"
        var css = new Gtk.CssProvider ();
        css.load_from_string (CSS);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
        library.look ();

        build_side ();
        build_bar ();
        get_page = new GetPage (library, kiwix);
        get_page.read.connect ((b) => open_book (b));
        get_page.changed.connect ((added) => {
            if (book != null && !has (book)) { book = null; shut (); }
            if (added != null && book == null) for (int i = 0; i < library.books.length; i++) if (library.books[i].file == added) { open_book (library.books[i]); return; }
            fill_nav ();
        });
        var with_finder = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        with_finder.append (article);
        with_finder.append (build_finder ());
        stack.hhomogeneous = stack.vhomogeneous = false;
        stack.add_named (with_finder, "article");
        stack.add_named (scrolled (results_page ()), "results");
        stack.add_named (scrolled (home), "home");
        stack.add_named (scrolled (saved_page), "saved");
        stack.add_named (scrolled (get_page), "get");
        stack.add_named (scrolled (about_page ()), "about");
        note.wrap = true;
        note.xalign = 0;
        var card = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        card.add_css_class ("toast");
        card.append (note);
        notes.child = card;
        notes.halign = Gtk.Align.CENTER;
        notes.valign = Gtk.Align.END;
        notes.margin_bottom = 18; notes.margin_start = 18; notes.margin_end = 18;
        notes.can_target = false;
        var over = new Gtk.Overlay ();
        over.child = stack;
        over.add_overlay (notes);
        sheet = Crimson.deck_sheet (over, "under-bar beside");
        right.append (bar);
        right.append (sheet);
        right.hexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        root.append (side);
        root.append (right);
        // the window may go narrower than the arrangement on screen needs, so the next one can take over
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        spread.child = root;
        child = spread;

        dress ();
        Crimson.Theme.follower.accent_changed.connect (dress);
        article.web.zoom_level = library.text_size;
        article.opened.connect (arrived);
        article.contents_read.connect (fill_contents);
        article.trouble.connect (say);
        article.outside.connect ((uri) => leave.begin (uri));
        article.web.notify["title"].connect (show_state);
        stack.notify["visible-child-name"].connect (show_state);
        shortcuts ();
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact != (w < COMPACT)) Idle.add (() => { compact = w < COMPACT; navigating = false; lay_out (); return Source.REMOVE; });
            });
        });
        close_request.connect (() => { on_close.begin (); return get_page.busy; });

        // files dropped on the window join the list
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((value, x, y) => {
            foreach (var f in ((Gdk.FileList) value.get_boxed ()).get_files ()) if (f.get_path () != null) get_page.add_file.begin (f.get_path ());
            return true;
        });
        ((Gtk.Widget) this).add_controller (drop);

        lay_out ();
        Book? first = null;
        for (int i = 0; i < library.books.length; i++) if (library.books[i].file == library.open_book) first = library.books[i];
        if (first == null && library.books.length > 0) first = library.books[0];
        if (first != null) open_book (first); else { shut (); show_page ("get"); }
    }

    // ── its parts ──

    private static Gtk.Button key (string icon, string does) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("pill");
        b.valign = Gtk.Align.CENTER;
        b.tooltip_text = does;
        b.update_property (Gtk.AccessibleProperty.LABEL, does, -1);
        return b;
    }

    private static Gtk.Box page_box () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        b.margin_start = 24; b.margin_end = 24; b.margin_top = 20; b.margin_bottom = 32;
        return b;
    }

    private static Gtk.Widget scrolled (Gtk.Widget w) {
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.vexpand = true;
        s.child = w;
        return s;
    }

    private static Gtk.ListBox finds (string what) {
        var l = new Gtk.ListBox ();
        l.add_css_class ("finds");
        l.selection_mode = Gtk.SelectionMode.NONE;
        l.update_property (Gtk.AccessibleProperty.LABEL, what, -1);
        return l;
    }

    private static void empty (Gtk.Widget w) {
        Gtk.Widget? c;
        while ((c = w.get_first_child ()) != null) { if (w is Gtk.ListBox) ((Gtk.ListBox) w).remove (c); else ((Gtk.Box) w).remove (c); }
    }

    private void build_side () {
        side.width_request = 226;
        side.hexpand = false;
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Label ("Encyclopedia");
        brand.add_css_class ("encyclopedia-brand");
        brand.xalign = 0;
        brand.margin_start = 12; brand.margin_bottom = 14;
        side.append (brand);
        nav.add_css_class ("encyclopedia-nav");
        var s = (Gtk.ScrolledWindow) scrolled (nav);
        side.append (s);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        foot.margin_start = 12; foot.margin_top = 8;
        foot.append (Crimson.kicker ("Read without the network"));
        side.append (foot);
        Crimson.on_glass (side);
    }

    private void build_bar () {
        bar.margin_start = 14; bar.margin_end = 14; bar.margin_top = 10; bar.margin_bottom = 10;
        Crimson.on_glass (bar);
        menu.clicked.connect (() => { navigating = !navigating; lay_out (); });
        back.clicked.connect (go_back);
        forward.clicked.connect (() => { show_page ("article"); article.web.go_forward (); });
        search.hexpand = true;
        search.width_chars = 8;
        search.max_width_chars = 60;
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search this encyclopedia", -1);
        search.search_delay = 120;
        search.search_changed.connect (() => { if (!typing) look_for (); });
        search.activate.connect (() => { if (stack.visible_child_name == "results") open_first (); else look_for (); });
        search.stop_search.connect (() => { if (stack.visible_child_name == "results") go_back (); });
        var down = new Gtk.EventControllerKey ();
        down.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Down || stack.visible_child_name != "results") return false;
            var first = by_name.get_row_at_index (0) ?? by_text.get_row_at_index (0);
            return first != null && first.grab_focus ();
        });
        search.add_controller (down);

        contents_list.add_css_class ("encyclopedia-contents");
        contents.icon_name = "view-list-symbolic";
        contents.add_css_class ("pill");
        contents.valign = Gtk.Align.CENTER;
        contents.tooltip_text = "Contents of this article";
        contents.update_property (Gtk.AccessibleProperty.LABEL, "Contents of this article", -1);
        var c = new Gtk.ScrolledWindow ();
        c.hscrollbar_policy = Gtk.PolicyType.NEVER;
        c.propagate_natural_height = true;
        c.propagate_natural_width = true;
        c.max_content_height = 460;
        c.child = contents_list;
        var p = new Gtk.Popover ();
        p.child = c;
        contents.popover = p;
        save.clicked.connect (save_or_drop);

        letters.label = "Aa";
        letters.add_css_class ("pill");
        letters.valign = Gtk.Align.CENTER;
        letters.tooltip_text = "Size of the text";
        letters.update_property (Gtk.AccessibleProperty.LABEL, "Size of the text", -1);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var less = key ("zoom-out-symbolic", "Smaller"), more = key ("zoom-in-symbolic", "Larger");
        less.clicked.connect (() => size_text (-1));
        more.clicked.connect (() => size_text (1));
        letters_size.width_chars = 5;
        row.append (less); row.append (letters_size); row.append (more);
        var q = new Gtk.Popover ();
        q.child = row;
        letters.popover = q;

        foreach (var w in new Gtk.Widget[] { menu, back, forward, search, contents, save, letters }) bar.append (w);
    }

    private Gtk.Widget results_page () {
        var b = page_box ();
        b.spacing = 10;
        by_name.row_activated.connect ((r) => open_found (r));
        by_text.row_activated.connect ((r) => open_found (r));
        text_head.margin_top = 10;
        foreach (var w in new Gtk.Widget[] { nothing, name_head, by_name, text_head, by_text }) b.append (w);
        return b;
    }

    private Gtk.Widget about_page () {
        var b = page_box ();
        b.append (Crimson.display ("About Encyclopedia"));
        string[] parts = {
            "Where it comes from", "The articles are written by the volunteers of Wikipedia and its sister projects, run by the Wikimedia Foundation, a non-profit. The Kiwix project, a non-profit in Switzerland, packs whole copies into single files that anyone may keep and pass on.",
            "Licence", "The text is under Creative Commons Attribution-ShareAlike, as the foot of each article says. Pictures may have terms of their own.",
            "How current it is", "A copy is as old as its date in the list. Get a newer edition from time to time, and check what matters elsewhere: anyone can edit Wikipedia, and it can be wrong.",
            "What leaves this computer", "Nothing while you read or search. Encyclopedia goes online only when you ask for the list of encyclopedias or download one. Articles can't run programs or fetch anything from the web. What you look up isn't recorded; only the articles you save are, on this computer."
        };
        for (int i = 0; i < parts.length; i += 2) {
            var p = Crimson.panel ();
            p.append (Crimson.kicker (parts[i]));
            var l = new Gtk.Label (parts[i + 1]);
            l.xalign = 0;
            l.wrap = true;
            l.max_width_chars = 90;
            p.append (l);
            b.append (p);
        }
        return b;
    }

    private Gtk.Widget build_finder () {
        finder.add_css_class ("finder");
        finder.visible = false;
        find.hexpand = true;
        find.placeholder_text = "Find in this article";
        find.update_property (Gtk.AccessibleProperty.LABEL, "Find in this article", -1);
        var up = key ("go-up-symbolic", "The one before"), down = key ("go-down-symbolic", "The next one"), close = Crimson.pill ("Close");
        var finds = article.web.get_find_controller ();
        uint32 how = WebKit.FindOptions.CASE_INSENSITIVE | WebKit.FindOptions.WRAP_AROUND;
        find.search_changed.connect (() => {
            find_count.label = "";
            if (find.text == "") finds.search_finish (); else finds.search (find.text, how, 1000);
        });
        find.activate.connect (() => finds.search_next ());
        find.next_match.connect (() => finds.search_next ());
        find.previous_match.connect (() => finds.search_previous ());
        find.stop_search.connect (stop_finding);
        finds.found_text.connect ((n) => {
            // WebKit marks what it found in yellow whatever the page's colours:
            // the letters need an outline to be read on it at night.
            article.outline_letters (true);
            if (n == 1) find_count.label = "1 place";
            else if (n >= 1000) find_count.label = "Over 1,000 places";
            else find_count.label = "%u places".printf (n);
        });
        finds.failed_to_find_text.connect (() => find_count.label = "Not found");
        up.clicked.connect (() => finds.search_previous ());
        down.clicked.connect (() => finds.search_next ());
        close.clicked.connect (stop_finding);
        foreach (var w in new Gtk.Widget[] { find, find_count, up, down, close }) finder.append (w);
        return finder;
    }

    private void stop_finding () {
        finder.visible = false;
        article.web.get_find_controller ().search_finish ();
        article.outline_letters (false);
        article.web.grab_focus ();
    }

    private delegate void Act ();
    private void shortcuts () {
        var c = new Gtk.ShortcutController ();
        c.scope = Gtk.ShortcutScope.GLOBAL;
        // before the article, which keeps Alt and an arrow to itself
        c.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        shortcut (c, "<Control>l|<Control>k", () => { if (compact && navigating) { navigating = false; lay_out (); } search.grab_focus (); search.select_region (0, -1); });
        shortcut (c, "<Control>f", () => { if (stack.visible_child_name == "article") { finder.visible = true; find.grab_focus (); find.select_region (0, -1); } else search.grab_focus (); });
        shortcut (c, "<Control>d", () => { if (save.sensitive) save_or_drop (); });
        shortcut (c, "<Alt>Left", go_back);
        shortcut (c, "<Alt>Right", () => { if (forward.sensitive) forward.clicked (); });
        shortcut (c, "<Alt>Home", () => { if (book != null) show_page ("home"); });
        shortcut (c, "<Control>plus|<Control>equal|<Control>KP_Add", () => size_text (1));
        shortcut (c, "<Control>minus|<Control>KP_Subtract", () => size_text (-1));
        shortcut (c, "<Control>0", () => size_text (0));
        ((Gtk.Widget) this).add_controller (c);
    }
    private static void shortcut (Gtk.ShortcutController c, string trigger, owned Act act) {
        c.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (trigger), new Gtk.CallbackAction (() => { act (); return true; })));
    }

    /// The article's colours, from the theme's.
    private void dress () {
        Crimson.Mode mode;
        string accent, soft, text, light_text;
        Crimson.Theme.from_settings (out mode, out accent);
        bool night = !light_asked && mode == Crimson.Mode.DARK;
        accent = Crimson.Theme.accent;
        Crimson.Theme.accent_colours (night ? Crimson.Mode.DARK : Crimson.Mode.LIGHT, accent, out soft, out text);
        Crimson.Theme.accent_colours (Crimson.Mode.LIGHT, accent, out soft, out light_text);
        ArticleView.style (night, text, light_text, accent, Crimson.Theme.high_contrast_from_settings ());
        if (article.book != null) article.web.reload ();
    }
    public static bool light_asked = false;     // --light

    private void lay_out () {
        side.visible = !compact || navigating;
        side.hexpand = compact;
        right.visible = !compact || !navigating;
        menu.visible = compact;
        // the key that brings the articles back sits on the side while it covers them
        if (compact && navigating) { if (menu.parent != side) { bar.remove (menu); menu.halign = Gtk.Align.START; menu.margin_bottom = 10; side.prepend (menu); } }
        else if (menu.parent == side) { side.remove (menu); menu.margin_bottom = 0; bar.prepend (menu); }
        forward.visible = letters.visible = !compact;
        Crimson.sheet_place (sheet, compact ? "under-bar" : "under-bar beside");
    }

    private void fill_nav () {
        empty (nav);
        for (int i = 0; i < library.books.length; i++) {
            var b = library.books[i];
            var name = new Gtk.Label (b.title);
            name.xalign = 0;
            name.hexpand = true;
            name.ellipsize = Pango.EllipsizeMode.END;
            var date = new Gtk.Label (b.month_text);
            date.add_css_class ("caption");
            date.xalign = 0;
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            words.append (name);
            if (b.month_text != "") words.append (date);
            nav.append (place (GetPage.picture_of (b, 24), words, b.title + ", " + GetPage.facts (b), book == b && !(stack.visible_child_name in new string[] { "saved", "get", "about" }), () => open_book (b)));
        }
        if (library.books.length > 0) {
            var line = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
            line.margin_top = line.margin_bottom = 8; line.margin_start = line.margin_end = 10;
            nav.append (line);
        }
        string[] pages = { "saved", "Saved articles", "starred-symbolic", "get", "Get and manage", "folder-download-symbolic", "about", "About", "help-about-symbolic" };
        for (int i = 0; i < pages.length; i += 3) {
            var id = pages[i];
            nav.append (place (new Gtk.Image.from_icon_name (pages[i + 2]), new Gtk.Label (pages[i + 1]), null, stack.visible_child_name == id, () => show_page (id)));
        }
    }

    private Gtk.Button place (Gtk.Widget picture, Gtk.Widget words, string? tip, bool on, owned Act act) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (picture);
        row.append (words);
        var b = new Gtk.Button ();
        b.add_css_class ("nav");
        b.child = row;
        b.tooltip_text = tip;
        if (on) b.add_css_class ("on");
        b.clicked.connect (() => { navigating = false; act (); lay_out (); });
        return b;
    }

    // ── going about ──

    private bool has (Book b) { for (int i = 0; i < library.books.length; i++) if (library.books[i] == b) return true; return false; }

    private void shut () {
        trail = {};
        search.placeholder_text = "Search";
        search.sensitive = false;
        show_state ();
    }

    public void open_book (Book b) {
        bool another = book != b;
        if (another) {
            book = b;
            library.open_book = b.file;
            try { library.save (); } catch (Error e) { warning ("%s", e.message); }
            fill_home ();
        }
        search.sensitive = true;
        search.placeholder_text = "Search " + b.title;
        show_page ("home");
        if (another) { trail = {}; show_state (); }
    }

    /// A file given to the app (from the file manager): onto the list, and open.
    public async void open_file (string file) {
        yield get_page.add_file (file);
        for (int i = 0; i < library.books.length; i++) if (library.books[i].file == file) open_book (library.books[i]);
    }

    public void show_page (string id) {
        if (id == "saved") fill_saved ();
        remember (id);
        stack.visible_child_name = id;
        if (id == "home") {
            typing = true;
            search.text = "";
            typing = false;
        }
        fill_nav ();
        show_state ();
    }

    /// A page that Back returns to. An article is a place in WebKit's own
    /// history, and `first` is how long that was where its reading began: links
    /// followed since then are undone one by one, then comes the page before.
    private class Step {
        public string page;
        public WebKit.BackForwardListItem? item;
        public uint first;
    }
    private Step[] trail = {};
    private uint first = 0;

    private void remember (string next) {
        var now = stack.visible_child_name;
        if (book == null || now == next || now == null) return;
        if (trail.length >= 50) trail = trail[1:trail.length];
        trail += new Step () { page = now, item = now == "article" ? article.web.get_back_forward_list ().get_current_item () : null, first = first };
    }

    private bool followed_links () {
        return article.web.get_back_forward_list ().get_back_list ().length () > first;
    }

    private void show_state () {
        bool on_article = stack.visible_child_name == "article";
        back.sensitive = trail.length > 0 || on_article && followed_links () || book != null && stack.visible_child_name != "home";
        forward.sensitive = on_article && article.web.can_go_forward ();
        contents.sensitive = on_article && contents_list.get_first_child () != null;
        save.sensitive = on_article && article.book != null;
        bool kept = on_article && article.book != null && library.saved_at (article.book, article.address) >= 0;
        save.icon_name = kept ? "starred-symbolic" : "non-starred-symbolic";
        var does = kept ? "Take out of saved articles" : "Save this article";
        save.tooltip_text = does;
        save.update_property (Gtk.AccessibleProperty.LABEL, does, -1);
        title = on_article && article.title != "" ? article.title + " · Encyclopedia" : "Encyclopedia";
    }

    private void go_back () {
        if (!back.sensitive) return;
        if (stack.visible_child_name == "article" && followed_links ()) { article.web.go_back (); return; }
        if (trail.length == 0) { show_page ("home"); trail = {}; show_state (); return; }
        var to = trail[trail.length - 1];
        var rest = trail[0:trail.length - 1];
        show_page (to.page);
        trail = rest;
        if (to.page == "article") {
            first = to.first;
            if (to.item != null && to.item != article.web.get_back_forward_list ().get_current_item ()) article.web.go_to_back_forward_list_item (to.item);
            article.web.grab_focus ();
        }
        show_state ();
    }

    public void open_article (Book b, string address) {
        book = b;
        show_page ("article");
        var past = article.web.get_back_forward_list ();
        first = past.get_back_list ().length () + (past.get_current_item () != null ? 1 : 0);
        article.show_article (b, address);
        article.web.grab_focus ();
    }

    private void arrived () {
        empty (contents_list);
        if (finder.visible) stop_finding ();
        if (stack.visible_child_name != "article") show_page ("article");
        show_state ();
    }

    private void fill_contents (GenericArray<Heading> list) {
        empty (contents_list);
        for (int i = 0; i < list.length; i++) {
            var h = list[i];
            var l = new Gtk.Label (h.text);
            l.xalign = 0;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 44;
            l.margin_start = (h.level - 2) * 16;
            var b = new Gtk.Button ();
            b.add_css_class ("flat");
            b.child = l;
            b.clicked.connect (() => { contents.popdown (); article.go_to (h); article.web.grab_focus (); });
            contents_list.append (b);
        }
        show_state ();
    }

    private void say (string text) {
        note.label = text;
        notes.reveal_child = true;
        note.update_property (Gtk.AccessibleProperty.LABEL, text, -1);
        if (note_timer != 0) Source.remove (note_timer);
        note_timer = Timeout.add_seconds (5, () => { note_timer = 0; notes.reveal_child = false; return Source.REMOVE; });
    }

    /// A link to the web: only when the person says so.
    private async void leave (string uri) {
        var host = "";
        try { host = Uri.parse (uri, UriFlags.PARSE_RELAXED).get_host () ?? ""; } catch (UriError e) { }
        var shown = Html.shortened (uri, 200);
        int answer = yield Crimson.ask (this, "Open this page on the web?", "It isn't in the encyclopedia. Your browser would open %s\n\n%s".printf (host, shown), { "Open", "Cancel" }, 1, 0);
        if (answer != 0) return;
        try { yield new Gtk.UriLauncher (uri).launch (this, null); }
        catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) say ("The page couldn't be opened: %s".printf (e.message)); }
    }

    private void size_text (int step) {
        library.text_size = step == 0 ? 1.0 : (Math.round (library.text_size * 10 + step) / 10).clamp (0.7, 2.5);
        article.web.zoom_level = library.text_size;
        letters_size.label = "%d%%".printf ((int) Math.round (library.text_size * 100));
        try { library.save (); } catch (Error e) { warning ("%s", e.message); }
    }

    private async void on_close () {
        if (searching != null) searching.cancel ();
        if (choosing != null) choosing.cancel ();
        if (!get_page.busy) { get_page.stop (); return; }
        int answer = yield Crimson.ask (this, "Stop the download?", "What has arrived is kept, and the download can be carried on next time.", { "Stop and close", "Cancel" }, 1, 0);
        if (answer != 0) return;
        get_page.stop ();
        destroy ();
    }

    // ── an encyclopedia's own page ──

    private void fill_home () {
        empty (home);
        if (book == null) return;
        var b = book;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        head.append (Crimson.display (b.title));
        if (b.summary != "") head.append (Crimson.muted (b.summary));
        home.append (head);
        string[] names = {}, figures = {};
        if (b.articles > 0) { names += "Articles"; figures += "%'lld".printf (b.articles); }
        if (b.month_text != "") { names += "Edition"; figures += b.date.substring (0, 7); }
        names += "Size"; figures += Kiwix.size_text (b.zim.size);
        home.append (Crimson.lcd (names, figures));
        if (b.flavour == "mini") home.append (Crimson.muted ("This edition has the introduction of each article only."));
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var any = Crimson.pill ("A random article", true);
        any.clicked.connect (() => open_any.begin ());
        keys.append (any);
        if (b.zim.main_page () != null) {
            var main = Crimson.pill ("Its front page");
            main.clicked.connect (() => { var e = b.zim.main_page (); if (e != null) open_article (b, b.zim.address (e)); });
            keys.append (main);
        }
        home.append (keys);
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var k = Crimson.kicker ("Opened by chance");
        k.hexpand = true;
        k.valign = Gtk.Align.CENTER;
        line.append (k);
        var others = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
        others.add_css_class ("flat");
        others.tooltip_text = "Others";
        others.update_property (Gtk.AccessibleProperty.LABEL, "Other articles by chance", -1);
        line.append (others);
        home.append (line);
        var list = finds ("Articles by chance");
        list.row_activated.connect ((r) => open_found (r));
        home.append (list);
        others.clicked.connect (() => by_chance.begin (b, list));
        by_chance.begin (b, list);
    }

    private async void by_chance (Book b, Gtk.ListBox list) {
        if (choosing != null) choosing.cancel ();
        var mine = choosing = new Cancellable ();
        GenericArray<Found>? got = null;
        SourceFunc done = by_chance.callback;
        new Thread<void> ("chance", () => {
            try { got = b.by_chance (5, mine); } catch (ZimError e) { }
            Idle.add ((owned) done);
        });
        yield;
        if (mine.is_cancelled () || got == null) return;
        empty (list);
        for (int i = 0; i < got.length; i++) list.append (found_row (got[i]));
    }

    private async void open_any () {
        var b = book;
        Entry? e = null;
        SourceFunc done = open_any.callback;
        new Thread<void> ("chance", () => { e = b.zim.any_page (); Idle.add ((owned) done); });
        yield;
        if (b == book && e != null) open_article (b, b.zim.address (e));
    }

    // ── searching ──

    private Gtk.ListBoxRow found_row (Found f) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        box.add_css_class ("found");
        var t = new Gtk.Label (f.title);
        t.add_css_class ("title");
        t.xalign = 0;
        t.wrap = true;
        t.wrap_mode = Pango.WrapMode.WORD_CHAR;
        box.append (t);
        if (f.other_name != "") {
            var o = Crimson.muted ("Also “%s”".printf (f.other_name));
            o.add_css_class ("caption");
            box.append (o);
        }
        if (f.words != "") {
            var w = Crimson.muted ("");
            w.add_css_class ("words");
            w.wrap_mode = Pango.WrapMode.WORD_CHAR;
            w.set_markup (Markup.escape_text (f.words).replace ("&#x1;", "<b>").replace ("&#x2;", "</b>").replace ("\x01", "<b>").replace ("\x02", "</b>"));
            box.append (w);
        }
        var r = new Gtk.ListBoxRow ();
        r.child = box;
        r.set_data<Found> ("found", f);
        return r;
    }

    private void open_found (Gtk.ListBoxRow r) {
        var f = r.get_data<Found> ("found");
        if (book != null) open_article (book, f.address);
    }

    private void open_first () {
        var r = by_name.get_row_at_index (0) ?? by_text.get_row_at_index (0);
        if (r != null) open_found (r); else enter_waits = true;
    }
    private bool enter_waits;       // Enter was pressed before anything was found

    public void look_for () {
        if (searching != null) searching.cancel ();
        enter_waits = false;
        var typed = Book.tidy (search.text);
        if (book == null) return;
        if (typed == "") { if (stack.visible_child_name == "results") go_back (); return; }
        run_search.begin (book, typed);
    }

    private async void run_search (Book b, string typed) {
        var mine = searching = new Cancellable ();
        GenericArray<Found>? names = null, texts = null;
        string? wrong = null;
        SourceFunc done = run_search.callback;
        new Thread<void> ("search", () => {
            try { names = b.by_name (typed, 14, mine); } catch (ZimError e) { wrong = e.message; }
            Idle.add ((owned) done);
        });
        yield;
        if (mine.is_cancelled ()) return;
        empty (by_name);
        empty (by_text);
        text_head.visible = by_text.visible = false;
        for (int i = 0; names != null && i < names.length; i++) by_name.append (found_row (names[i]));
        name_head.visible = by_name.visible = names != null && names.length > 0;
        nothing.label = wrong ?? "Looking in the articles…";
        nothing.visible = !name_head.visible;
        if (stack.visible_child_name != "results") show_page ("results");
        ((Gtk.ScrolledWindow) stack.visible_child).vadjustment.value = 0;
        if (enter_waits && name_head.visible) { open_first (); return; }
        if (wrong != null) return;
        done = run_search.callback;
        new Thread<void> ("search", () => {
            try { texts = b.by_text (typed, 12, mine); } catch (ZimError e) { wrong = e.message; }
            Idle.add ((owned) done);
        });
        yield;
        if (mine.is_cancelled ()) return;
        for (int i = 0; texts != null && i < texts.length; i++) by_text.append (found_row (texts[i]));
        text_head.visible = by_text.visible = texts != null && texts.length > 0;
        nothing.label = wrong ?? "Nothing in %s has “%s”. Try fewer words, or another way of writing it.".printf (b.title, typed);
        nothing.visible = !name_head.visible && !text_head.visible;
        if (enter_waits) open_first ();
        found ();
    }
    internal signal void found ();

    // ── saved articles ──

    private void save_or_drop () {
        var b = article.book;
        if (b == null) return;
        int i = library.saved_at (b, article.address);
        try {
            if (i >= 0) library.drop_article (i); else library.keep_article (b, article.address, article.title);
            say (i >= 0 ? "Taken out of saved articles" : "Saved. It's under Saved articles");
        } catch (Error e) { say ("Your saved articles couldn't be written: %s".printf (e.message)); }
        show_state ();
    }

    private void fill_saved () {
        empty (saved_page);
        saved_page.append (Crimson.display ("Saved articles"));
        if (library.saved.length == 0) {
            saved_page.append (Crimson.empty_state ("starred-symbolic", "Nothing saved yet", "Press the star above an article to find it again here."));
            return;
        }
        var list = finds ("Saved articles");
        for (int i = 0; i < library.saved.length; i++) {
            var s = library.saved[i];
            var b = library.named (s.book);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            var t = new Gtk.Label (s.title);
            t.add_css_class ("title");
            t.xalign = 0;
            t.wrap = true;
            words.append (t);
            var from = Crimson.muted (b != null ? b.title : "Its encyclopedia isn't on this computer now");
            from.add_css_class ("caption");
            words.append (from);
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.add_css_class ("found");
            row.append (words);
            var drop = new Gtk.Button.from_icon_name ("window-close-symbolic");
            drop.add_css_class ("flat");
            drop.valign = Gtk.Align.CENTER;
            drop.tooltip_text = "Take out";
            drop.update_property (Gtk.AccessibleProperty.LABEL, "Take out " + s.title, -1);
            drop.clicked.connect (() => {
                for (int k = 0; k < library.saved.length; k++) if (library.saved[k] == s) {
                    try { library.drop_article (k); } catch (Error e) { say (e.message); }
                    break;
                }
                fill_saved ();
            });
            row.append (drop);
            var r = new Gtk.ListBoxRow ();
            r.child = row;
            r.activatable = b != null;
            r.set_data<Saved> ("saved", s);
            list.append (r);
        }
        list.row_activated.connect ((r) => {
            var s = r.get_data<Saved> ("saved");
            var b = library.named (s.book);
            if (b != null) { if (book != b) open_book (b); open_article (b, s.address); }
        });
        saved_page.append (list);
    }
}

}
