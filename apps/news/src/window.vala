// SPDX-License-Identifier: GPL-3.0-or-later
// News: the articles from the feeds a person follows, newest first, and the article chosen, read here as text. The
// sidebar has the unread, everything, the saved and each feed; Manage feeds adds and removes them, moves the list to
// and from other readers (OPML), and says what leaves the computer. The network is used only to ask feeds for their
// articles: when a person adds a feed or presses Check now, and, if they leave it on, when News opens and every hour
// while it's open (fetch.vala).
namespace News {

public class NewsWindow : Gtk.ApplicationWindow {
    internal Store store;
    private Fetcher net = new Fetcher ();
    /// The screenshots' sample: nothing fetched or saved.
    private bool offline;
    private bool clock24;
    private string page = "unread";
    private string query = "";
    private Article? current;
    private ArticleView? reading;
    private GenericArray<Article> shown = new GenericArray<Article> ();
    private int limit = 300;
    private Cancellable? checking;
    private string progress = "";
    private bool adding;
    private string message = "";
    private bool message_bad;
    private uint hourly;
    private uint minutely;
    /// A check asked for while one runs (feeds imported meanwhile): another follows it.
    private bool again;
    private uint save_soon;
    /// While rows are chosen in code, not by the person.
    private bool picking;

    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box work_sheet;
    private Gtk.Box list_side = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Button home_button;
    private Gtk.Button back = new Gtk.Button.with_label ("Articles");
    private Gtk.Button menu = new Gtk.Button.from_icon_name ("open-menu-symbolic");
    private Gtk.Button focus_mode = new Gtk.Button.from_icon_name ("view-fullscreen-symbolic");
    private Gtk.Button previous = new Gtk.Button.from_icon_name ("go-up-symbolic");
    private Gtk.Button next_story = new Gtk.Button.from_icon_name ("go-down-symbolic");
    private Gtk.ProgressBar position = new Gtk.ProgressBar ();
    private Gtk.ScrolledWindow front = new Gtk.ScrolledWindow ();
    private Edition? edition;
    private Column? sheet;
    private bool compact;
    private bool single;
    private bool focused_reader;
    private bool navigating;
    private bool viewing;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private HashTable<string, Gtk.Label> counts = new HashTable<string, Gtk.Label> (str_hash, str_equal);
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Button check_button;
    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.Label list_title = new Gtk.Label ("");
    private Gtk.Label list_caption = new Gtk.Label ("");
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Button mark_all;
    private Gtk.Box notice = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.ScrolledWindow list_scroll = new Gtk.ScrolledWindow ();
    private Gtk.ScrolledWindow reader_scroll = new Gtk.ScrolledWindow ();
    private Gtk.ScrolledWindow feeds_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Entry? add_entry;

    private static Gtk.CssProvider? css;

    public NewsWindow (Gtk.Application app, Store store, bool offline = false) {
        Object (application: app, title: "News");
        set_default_size (1240, 820);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"
        this.store = store;
        this.offline = offline;
        clock24 = Words.clock_24h ();
        add_css ();

        // ── the sidebar ──
        side.width_request = 220;
        side.hexpand = false;       // the labels inside expand within it, not it within the window
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Label ("News");
        brand.add_css_class ("masthead");
        side.append (brand);
        var nav_scroll = new Gtk.ScrolledWindow ();
        nav_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        nav_scroll.vexpand = true;
        nav_scroll.child = nav;
        side.append (nav_scroll);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        foot.margin_start = 10; foot.margin_end = 4; foot.margin_top = 10;
        status.add_css_class ("caption");
        status.xalign = 0;
        status.wrap = true;
        status.max_width_chars = 26;
        var add = Crimson.pill ("Add feed");
        add.clicked.connect (() => {
            show_page ("feeds");
            if (add_entry != null) add_entry.grab_focus ();
        });
        foot.append (add);
        foot.append (status);
        check_button = Crimson.pill ("Check now");
        check_button.halign = Gtk.Align.FILL;
        check_button.tooltip_text = "Ask every feed for new articles (Ctrl+R)";
        check_button.clicked.connect (() => check_now.begin ());
        foot.append (check_button);
        side.append (foot);

        // ── the articles: the list, and the one being read ──
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        head.margin_start = 18; head.margin_end = 14; head.margin_top = 18; head.margin_bottom = 10;
        list_title.add_css_class ("h1");
        list_title.xalign = 0;
        list_title.ellipsize = Pango.EllipsizeMode.END;
        head.append (list_title);
        list_caption.add_css_class ("caption");
        list_caption.xalign = 0;
        list_caption.wrap = true;
        list_caption.max_width_chars = 40;
        head.append (list_caption);
        var tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        tools.margin_top = 8;
        search.placeholder_text = "Search these articles";
        search.hexpand = true;
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search these articles", -1);
        search.search_changed.connect (() => { if (page == "front" || page == "feeds") return; query = search.text; limit = 300; fill_list (); });
        tools.append (search);
        mark_all = new Gtk.Button.with_label ("Mark all as read");
        mark_all.add_css_class ("flat");
        mark_all.tooltip_text = "Every article listed here";
        mark_all.clicked.connect (() => {
            Feed? only;
            var kind = shown_kind (out only);
            store.mark_all_read (kind, only);
            for (var r = list.get_first_child (); r != null; r = r.get_next_sibling ()) restyle (r as Gtk.ListBoxRow);
            if (reading != null) show_reader (current);
            changed ();
        });
        tools.append (mark_all);
        head.append (tools);

        list.selection_mode = Gtk.SelectionMode.SINGLE;
        list.add_css_class ("article-list");
        list.update_property (Gtk.AccessibleProperty.LABEL, "Articles", -1);
        list.row_selected.connect ((row) => {
            if (picking || row == null) return;
            var a = row.get_data<Article> ("article");
            if (a != null) open (a);
        });
        list.row_activated.connect ((row) => {
            var more = row.get_data<string> ("more");
            if (row.get_data<Article> ("article") != null && single) { viewing = true; layout_pages (); }
            if (more != null) { limit += 300; fill_list (); }
        });
        list_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        list_scroll.vexpand = true;
        list_scroll.child = list;

        list_side.width_request = 330;
        list_side.append (head);
        list_side.append (notice);
        list_side.append (list_scroll);

        reader_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        reader_scroll.hexpand = true;
        reader_scroll.add_css_class ("reader-scroll");
        reader_scroll.width_request = 340;
        var paned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
        paned.add_css_class ("news-split");
        paned.wide_handle = false;
        paned.start_child = list_side;
        paned.end_child = reader_scroll;
        paned.resize_start_child = false;
        paned.shrink_start_child = false;
        paned.shrink_end_child = false;
        paned.position = 400;
        // Let the window shrink past the combined pane minima so the
        // single-pane layout can take over. Keep both panes resizable.
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        spread.child = paned;
        stack.add_named (spread, "articles");

        feeds_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        stack.add_named (feeds_scroll, "feeds");
        stack.hexpand = true;

        front.hscrollbar_policy = Gtk.PolicyType.NEVER;
        stack.add_named (front, "front");
        stack.hhomogeneous = false;
        stack.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        bar.add_css_class ("reading-bar");
        menu.tooltip_text = "Show or hide sections";
        menu.clicked.connect (() => { navigating = !navigating; layout_pages (); });
        bar.append (menu);
        back.clicked.connect (() => { viewing = false; focused_reader = false; layout_pages (); list.grab_focus (); });
        bar.append (back);
        home_button = new Gtk.Button.with_label ("‹  Front Page");
        home_button.add_css_class ("flat");
        home_button.clicked.connect (() => show_page ("front"));
        bar.append (home_button);
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        bar.append (gap);
        previous.tooltip_text = "Previous article (Alt+↑)";
        next_story.tooltip_text = "Next article (Alt+↓)";
        previous.clicked.connect (() => step (-1));
        next_story.clicked.connect (() => step (1));
        bar.append (previous);
        bar.append (next_story);
        focus_mode.clicked.connect (() => { focused_reader = !focused_reader; layout_pages (); });
        bar.append (focus_mode);
        Crimson.on_glass (bar);
        right.append (bar);
        var work = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        work.append (position);
        work.append (stack);
        work_sheet = Crimson.deck_sheet (work, "beside");
        right.append (work_sheet);
        root.append (right);
        child = root;
        reader_scroll.vadjustment.changed.connect (update_progress);
        reader_scroll.vadjustment.value_changed.connect (update_progress);
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact == (w < 1100) && single == (w < 850)) return;
                compact = w < 1100;
                single = w < 850;
                navigating = false;
                layout_pages ();
            });
        });

        keys ();
        close_request.connect (() => {
            if (checking != null) checking.cancel ();
            if (hourly != 0) { GLib.Source.remove (hourly); hourly = 0; }
            if (minutely != 0) { GLib.Source.remove (minutely); minutely = 0; }
            save_now ();
            return false;
        });
        minutely = Timeout.add_seconds (60, () => { show_status (); return GLib.Source.CONTINUE; });

        if (store.problem != null) say (store.problem, true);
        build_nav ();
        show_page (store.feeds.length == 0 ? "feeds" : "front");
        show_status ();
        if (!offline) {
            schedule ();
            var now = new DateTime.now_utc ().to_unix ();
            if (store.check_automatically && store.feeds.length > 0 && now - store.checked > 30 * 60)
                Idle.add (() => { check_now.begin (); return GLib.Source.REMOVE; });
        }
    }

    private void update_progress () {
        var adj = reader_scroll.vadjustment;
        double span = adj.upper - adj.page_size;
        position.opacity = span > 1 && reader_scroll.get_mapped () ? 1 : 0;
        position.fraction = span > 1 ? (adj.value / span).clamp (0, 1) : 0;
    }

    private void layout_pages () {
        bool articles = page != "front" && page != "feeds";
        side.visible = !focused_reader && (!compact || navigating);
        bar.visible = compact || (articles && reading != null);
        work_sheet.visible = !(compact && navigating);
        Crimson.sheet_place (work_sheet, (bar.visible ? "under-bar" : "") + (side.visible ? " beside" : ""));
        position.visible = articles && reading != null;
        menu.visible = compact && !focused_reader;
        back.visible = single && viewing && articles && !focused_reader && !navigating;
        home_button.visible = !navigating && !focused_reader && !back.visible && articles;
        list_side.visible = !focused_reader && (!single || !viewing);
        reader_scroll.visible = focused_reader || !single || viewing;
        bool active = articles && reading != null && reader_scroll.visible && !navigating;
        focus_mode.visible = previous.visible = next_story.visible = active;
        focus_mode.icon_name = focused_reader ? "view-restore-symbolic" : "view-fullscreen-symbolic";
        focus_mode.tooltip_text = focused_reader ? "Leave reading mode (Esc)" : "Reading mode";
        var row = list.get_selected_row ();
        previous.sensitive = row != null && row.get_index () > 0;
        next_story.sensitive = row == null ? shown.length > 0 : row.get_index () + 1 < shown.length;
        if (edition != null) edition.compact (single);
        update_progress ();
    }

    private void front_page () {
        edition = new Edition (store, clock24, single);
        edition.browse.connect (() => show_page ("all"));
        edition.choose.connect ((a) => {
            search.text = query = "";
            current = null;
            show_page ("all");
            uint index;
            if (shown.find (a, out index) && index >= limit) {
                limit = (int) index + 1;
                fill_list ();
            }
            var row = row_of (a);
            if (row == null) return;
            list.select_row (row);
            if (list_side.visible) row.grab_focus ();
        });
        if (message.length > 0) {
            var note = Crimson.muted (message);
            if (message_bad) note.add_css_class ("error");
            edition.prepend (note);
            message = "";
        }
        front.child = new Column (edition, 1110);
    }

    private static void add_css () {
        if (css != null) return;
        css = new Gtk.CssProvider ();
        css.load_from_string ("""
            .article-list, .article-list > row:not(:selected):not(:hover) { background-color: transparent; }
            .article-list > row { border-radius: 6px; margin: 0 8px; }
            .masthead {
                background-image: linear-gradient(#ca1b39, #930f26);
                box-shadow: inset 0 1px rgba(255,255,255,0.36), 0 2px 3px rgba(0,0,0,0.24);
                color: white; font: bold 38px "Noto Serif"; border-radius: 5px;
                padding: 4px 0 7px; margin-bottom: 14px; border-bottom: 3px double #ffd9da;
            }
            button.nav .count { border-radius: 14px; padding: 1px 6px; color: @fg;
                background-image: linear-gradient(@hover, @panel); box-shadow: inset 0 1px @border, 0 1px 2px rgba(0,0,0,0.2); }
            button.nav .count.error { color: @accent_text; }
            .monogram { min-width: 23px; min-height: 23px; font: bold 14px "Noto Serif";
                border-radius: 4px; background: @panel; border: 1px solid @border; }
            .edition { margin: 12px 32px 32px; }
            .edition-head { border-bottom: 4px double @fg; }
            .nameplate { font: bold 42px "Noto Serif"; letter-spacing: -1px; }
            .dateline, .source { color: @accent_text; font-size: 13px; font-weight: bold; }
            .bookmark { color: @accent_text; }
            .unread-dot { color: @accent_text; font-size: 10px; }
            button.story {
                background: transparent; border: none; border-radius: 0; box-shadow: none; color: @fg;
                padding: 18px 6px; font-weight: normal;
            }
            button.story:hover { background: @panel; }
            button.story:active { background: @hover; }
            button.story:focus-visible { outline: 2px solid @accent_text; outline-offset: -2px; }
            .headline, .reader-title, .section-title { font: bold 22px "Noto Serif"; }
            .reader-title { font-size: 28px; }
            .lead .headline { font-size: 34px; letter-spacing: -0.7px; }
            .abstract { font-size: 15px; color: mix(@fg, @backdrop_top, 0.19); }
            .lead .abstract { font: 18px "Noto Serif"; }
            .pair { border-top: 1px solid @border; border-bottom: 1px solid @fg; }
            .pair.horizontal > button + button { border-left: 1px solid @border; padding-left: 22px; }
            .pair.horizontal > button:first-child { padding-right: 22px; }
            .pair.vertical > button + button { border-top: 1px solid @border; }
            .more { padding: 12px 4px 6px; }
            .section-title { font-size: 19px; }
            button.story.brief { border-top: 1px solid @border; padding: 12px 6px; }
            .brief .headline { font-size: 17px; }
            .reading-bar { padding: 5px 12px; border-bottom: 1px solid @border; }
            .article-list > row:not(:selected) { border-bottom: 1px solid @rule; }
            .article-list > row:selected { box-shadow: inset 3px 0 @accent_text; }
            .article-title { font: 17px "Noto Serif"; }
            .article-title.unread { font-weight: bold; }
            .page-paper { background: #faf7ee; }
            .page-sepia { background: #eee0c5; }
            .page-dark { background: #202023; }
            .page-paper, .page-sepia { color: #302920; }
            .page-dark { color: #f3eee5; }
            .reader-scroll.custom .reader-sheet > label, .reader-scroll.custom textview.reading,
            .reader-scroll.custom .reader-sheet expander label, .reader-scroll.custom textview.reading text,
            .reader-scroll.custom .empty-state label { color: inherit; }
            .reader-scroll.custom .article-actions > button,
            .reader-scroll.custom .article-actions > menubutton > button {
                background: #36363c; color: white; border: 1px solid #85858b;
            }
            .reader-scroll.custom .article-actions > button:hover,
            .reader-scroll.custom .article-actions > menubutton > button:hover { background: #52525b; }
            .reader-scroll.custom .article-actions > button.on { background: #a10e29; }
            .high-contrast .masthead, .high-contrast .page-paper, .high-contrast .page-sepia,
            .high-contrast .page-dark { background: black; color: white; }
            .high-contrast .source, .high-contrast .unread-dot, .high-contrast .dateline { color: #ffd700; }
            textview.reading, textview.reading text { background-color: transparent; }
            button.nav .count { font-size: 12px; }
            paned.news-split > separator { min-width: 1px; padding: 0; margin: 0; border: none; box-shadow: none; background: none; background-color: @border; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
    }

    // ───────── the sidebar ─────────

    private Gtk.Button nav_item (string id, string label, string? tip = null) {
        var b = new Gtk.Button ();
        b.add_css_class ("nav");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (id.has_prefix ("feed:")) {
            var initial = new Gtk.Label (label == "" ? "?" : label.get_char ().toupper ().to_string ());
            initial.add_css_class ("monogram");
            row.append (initial);
        } else {
            string icon = id == "front" ? "go-home-symbolic" : id == "unread" ? "mail-unread-symbolic" :
                          id == "all" ? "view-list-symbolic" : id == "saved" ? "user-bookmarks-symbolic" : "preferences-system-symbolic";
            row.append (new Gtk.Image.from_icon_name (icon));
        }
        var l = new Gtk.Label (label);
        if (id.has_prefix ("feed:")) {
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            l.lines = 2;
            l.max_width_chars = 1;
        }
        l.xalign = 0;
        l.hexpand = true;
        l.ellipsize = Pango.EllipsizeMode.END;
        row.append (l);
        var n = new Gtk.Label ("");
        n.add_css_class ("caption");
        n.add_css_class ("count");
        row.append (n);
        b.child = row;
        b.set_data<string> ("page", id);
        b.set_data<string> ("name", label);
        if (tip != null) b.tooltip_text = tip;
        b.clicked.connect (() => show_page (id));
        counts.insert (id, n);
        nav.append (b);
        return b;
    }

    /// The sidebar again, after feeds came or went.
    private void build_nav () {
        Gtk.Widget? c;
        while ((c = nav.get_first_child ()) != null) nav.remove (c);
        counts.remove_all ();
        nav_item ("front", "Front Page");
        nav_item ("unread", "Unread");
        nav_item ("all", "All articles");
        nav_item ("saved", "Saved", "Articles you saved, kept until you take them out");
        nav_item ("feeds", "Manage feeds", "Add and remove feeds, and how News checks them");
        if (store.feeds.length > 0) {
            var k = Crimson.kicker ("FOLLOWING");
            k.margin_start = 12; k.margin_top = 16; k.margin_bottom = 4;
            nav.append (k);
            var sorted = new GenericArray<Feed> ();
            foreach (var f in store.feeds) sorted.add (f);
            sorted.sort ((a, b) => strcmp (a.name.casefold (), b.name.casefold ()));
            foreach (var f in sorted) nav_item ("feed:" + f.url, f.name, "%s\n%s".printf (f.name, f.problem.length > 0 ? f.problem : f.url));
        }
        show_counts ();
        mark_page ();
    }

    /// The figures beside each place, and what a screen reader says of it.
    private void show_counts () {
        counts.foreach ((id, label) => {
            string text = "";
            string spoken = "";
            if (id == "unread") { int n = store.unread (); text = n > 0 ? n.to_string () : ""; spoken = Words.plural (n, "article", "articles"); }
            else if (id == "all") { int n = store.count (); text = n > 0 ? n.to_string () : ""; spoken = Words.plural (n, "article", "articles"); }
            else if (id == "saved") { int n = store.saved (); text = n > 0 ? n.to_string () : ""; spoken = Words.plural (n, "article", "articles"); }
            else if (id.has_prefix ("feed:")) {
                var f = store.find (id.substring (5));
                if (f != null) {
                    int n = f.unread ();
                    if (f.problem.length > 0) text = "!";
                    else if (n > 0) text = n.to_string ();
                    spoken = f.problem.length > 0 ? "couldn't be checked" : Words.plural (n, "unread article", "unread articles");
                }
            }
            label.label = text;
            label.visible = text != "";
            if (text == "!") label.add_css_class ("error"); else label.remove_css_class ("error");
            var button = label.get_ancestor (typeof (Gtk.Button));
            if (button != null && spoken.length > 0)
                button.update_property (Gtk.AccessibleProperty.LABEL, "%s, %s".printf (button.get_data<string> ("name"), spoken), -1);
        });
    }

    private void mark_page () {
        for (var c = nav.get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (c.get_data<string> ("page") == page) c.add_css_class ("on"); else c.remove_css_class ("on");
        }
    }

    private void show_status () {
        check_button.sensitive = !offline && checking == null && store.feeds.length > 0;
        if (checking != null) { status.label = progress; return; }
        if (offline && store.feeds.length == 0) { status.label = "Nothing is fetched in the sample."; return; }
        var now = new DateTime.now_utc ().to_unix ();
        string s = store.checked > 0 ? "Checked " + Words.ago (store.checked, now) + "." : "Not checked yet.";
        int trouble = 0;
        foreach (var f in store.feeds) if (f.problem.length > 0) trouble++;
        if (trouble > 0) s += trouble == 1 ? " One feed couldn't be checked." : " %d feeds couldn't be checked.".printf (trouble);
        status.label = s;
    }

    // ───────── pages ─────────

    // owned: the page is often shown again by its own name
    public void show_page (owned string id) {
        page = id;
        navigating = focused_reader = viewing = false;
        if (id == "front" || id == "feeds") {
            reading = null;
            sheet = null;
            reader_scroll.child = null;
        }
        layout_pages ();
        mark_page ();
        if (id == "front") {
            stack.visible_child_name = "front";
            front_page ();
            return;
        }
        if (id == "feeds") {
            stack.visible_child_name = "feeds";
            feeds_scroll.child = feeds_page ();
            // nothing followed yet: straight to the address
            if (store.feeds.length == 0 && add_entry != null && !offline) Idle.add (() => { if (add_entry != null) add_entry.grab_focus (); return GLib.Source.REMOVE; });
            return;
        }
        stack.visible_child_name = "articles";
        limit = 300;
        fill_list ();
        if (current != null && shown.find (current)) {
            if (reading == null) show_reader (current);
        } else show_reader (null);
        layout_pages ();
    }

    private Shown shown_kind (out Feed? only) {
        only = null;
        if (page == "all") return Shown.ALL;
        if (page == "saved") return Shown.SAVED;
        if (page.has_prefix ("feed:")) { only = store.find (page.substring (5)); return Shown.FEED; }
        return Shown.UNREAD;
    }

    /// The list for the page, newest first; the one being read stays chosen.
    private void fill_list () {
        Feed? only;
        var kind = shown_kind (out only);
        if (kind == Shown.FEED && only == null) { page = "all"; kind = Shown.ALL; mark_page (); }
        shown = store.list (kind, only, query);
        show_caption ();
        mark_all.sensitive = false;
        foreach (var a in shown) if (!a.read) { mark_all.sensitive = true; break; }
        show_notice ();

        picking = true;
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        var today = new DateTime.now_local ();
        Gtk.ListBoxRow? chosen = null;
        for (int i = 0; i < shown.length && i < limit; i++) {
            var row = article_row (shown[i], today, kind != Shown.FEED);
            list.append (row);
            if (shown[i] == current) chosen = row;
        }
        if (shown.length > limit) {
            var more = new Gtk.ListBoxRow ();
            var l = new Gtk.Label ("Show %d more".printf (int.min (300, shown.length - limit)));
            l.add_css_class ("caption");
            l.margin_top = 12; l.margin_bottom = 12;
            more.child = l;
            more.selectable = false;
            more.set_data<string> ("more", "yes");
            list.append (more);
        }
        list.set_placeholder (empty_list (kind));
        if (chosen != null) list.select_row (chosen); else list.unselect_all ();
        picking = false;
        layout_pages ();
    }

    /// The list's title and the line under it, as things stand.
    private void show_caption () {
        Feed? only;
        var kind = shown_kind (out only);
        var now = new DateTime.now_utc ().to_unix ();
        switch (kind) {
        case Shown.ALL:
            list_title.label = "All articles";
            list_caption.label = "%s from %s, %d unread.".printf (Words.plural (store.count (), "article", "articles"), Words.plural (store.feeds.length, "feed", "feeds"), store.unread ());
            break;
        case Shown.SAVED:
            list_title.label = "Saved";
            list_caption.label = "Kept until you take them out, even after their feeds let them go.";
            break;
        case Shown.FEED:
            list_title.label = only.name;
            if (only.problem.length > 0) list_caption.label = only.problem;
            else if (only.checked > 0) list_caption.label = "%s, %d unread. Checked %s.".printf (Words.plural (only.articles.length, "article", "articles"), only.unread (), Words.ago (only.checked, now));
            else list_caption.label = "Not checked yet.";
            break;
        default:
            list_title.label = "Unread";
            int n = store.unread ();
            list_caption.label = n == 0 ? "Nothing new." : "%s you haven't opened.".printf (Words.plural (n, "article", "articles"));
            break;
        }
        list_title.tooltip_text = list_title.label;
    }

    private Gtk.Widget empty_list (Shown kind) {
        Gtk.Box e;
        if (query.strip ().length > 0) e = Crimson.empty_state ("edit-find-symbolic", "Nothing matches “%s”".printf (query.strip ()), "Try other words, or look in All articles.");
        else if (store.feeds.length == 0) e = Crimson.empty_state ("application-rss+xml-symbolic", "No feeds yet", "Add a site or its feed in Manage feeds, and its articles come here.");
        else if (kind == Shown.UNREAD) e = Crimson.empty_state ("object-select-symbolic", "You're all caught up", store.check_automatically ? "New articles come here when News checks your feeds, every hour while it's open." : "Press Check now to ask your feeds for new articles.");
        else if (kind == Shown.SAVED) e = Crimson.empty_state ("starred-symbolic", "Nothing saved", "Press Save on an article to keep it here, even after its feed lets it go.");
        else e = Crimson.empty_state ("application-rss+xml-symbolic", "No articles", "This feed has nothing in it at the moment.");
        if (query.strip () == "" && kind == Shown.UNREAD) {
            e.remove (e.get_first_child ());
            e.prepend (Edition.vignette (true));
        }
        e.margin_top = 40; e.margin_start = 12; e.margin_end = 12;
        return e;
    }

    private Gtk.ListBoxRow article_row (Article a, DateTime today, bool with_feed) {
        var row = new Gtk.ListBoxRow ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        box.margin_start = 10; box.margin_end = 10; box.margin_top = 9; box.margin_bottom = 9;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var from = new Gtk.Label (with_feed && a.feed != null ? a.feed.name : (a.author.length > 0 ? a.author : ""));
        from.add_css_class ("source");
        from.xalign = 0;
        from.hexpand = true;
        from.ellipsize = Pango.EllipsizeMode.END;
        from.max_width_chars = 1;
        top.append (from);
        var saved = new Gtk.Image.from_icon_name ("user-bookmarks-symbolic");
        saved.tooltip_text = "Saved";
        saved.add_css_class ("bookmark");
        row.set_data<Gtk.Image> ("saved", saved);
        top.append (saved);
        var when = new Gtk.Label (Words.short_when (a.when, today, clock24));
        when.add_css_class ("caption");
        top.append (when);
        box.append (top);
        var dot = Edition.line_dot ();
        row.set_data<Gtk.Label> ("dot", dot);
        top.prepend (dot);
        var title = new Gtk.Label (a.title);
        title.add_css_class ("article-title");
        title.xalign = 0;
        title.wrap = true;
        title.wrap_mode = Pango.WrapMode.WORD_CHAR;
        title.lines = 3;
        title.ellipsize = Pango.EllipsizeMode.END;
        title.max_width_chars = 1;
        title.hexpand = true;
        box.append (title);
        if (a.summary.length > 0 && a.summary != a.title) {
            var sum = new Gtk.Label (a.summary);
            sum.add_css_class ("caption");
            sum.xalign = 0;
            sum.wrap = true;
            sum.lines = 2;
            sum.ellipsize = Pango.EllipsizeMode.END;
            sum.max_width_chars = 1;
            box.append (sum);
        }
        row.child = box;
        row.set_data<Article> ("article", a);
        row.set_data<Gtk.Label> ("title", title);
        restyle (row);
        return row;
    }

    /// A row as its article is now: bold while unread; what a screen reader says of it.
    private void restyle (Gtk.ListBoxRow? row) {
        if (row == null) return;
        var a = row.get_data<Article> ("article");
        var title = row.get_data<Gtk.Label> ("title");
        if (a == null || title == null) return;
        row.get_data<Gtk.Label> ("dot").visible = !a.read;
        if (a.read) title.remove_css_class ("unread"); else title.add_css_class ("unread");
        var words = new GenericArray<string> ();
        words.add (a.title);
        if (a.feed != null) words.add (a.feed.name);
        if (a.when > 0) words.add (Words.short_when (a.when, new DateTime.now_local (), clock24));
        if (!a.read) words.add ("unread");
        if (a.saved) words.add ("saved");
        row.update_property (Gtk.AccessibleProperty.LABEL, Feeds.join (words, ", "), -1);
        row.get_data<Gtk.Image> ("saved").visible = a.saved;
    }

    private Gtk.ListBoxRow? row_of (Article a) {
        for (var c = list.get_first_child (); c != null; c = c.get_next_sibling ()) {
            var r = c as Gtk.ListBoxRow;
            if (r != null && r.get_data<Article> ("article") == a) return r;
        }
        return null;
    }

    private void open (Article a) {
        current = a;
        if (!a.read) {
            a.read = true;
            restyle (row_of (a));
            changed ();
        }
        viewing = true;
        show_reader (a);
        layout_pages ();
    }

    private void show_reader (Article? a) {
        if (a == null) {
            reading = null;
            sheet = null;
            var e = Crimson.empty_state ("text-x-generic-symbolic", "Nothing open", shown.length > 0 ? "Choose an article to read it here." : "Articles you choose are read here.");
            reader_scroll.child = e;
            return;
        }
        reading = new ArticleView (a, store, clock24);
        reading.changed.connect (() => { restyle (row_of (a)); changed (); });
        reading.appearance.connect (apply_paper);
        sheet = new Column (reading, store.measure);
        reader_scroll.child = sheet;
        apply_paper ();
        reader_scroll.vadjustment.value = 0;
    }

    private void apply_paper () {
        if (sheet != null) {
            sheet.max_width = store.measure;
            sheet.queue_resize ();
        }
        foreach (var name in new string[] { "paper", "sepia", "dark" })
            reader_scroll.remove_css_class ("page-" + name);
        if (store.paper == "system") reader_scroll.remove_css_class ("custom");
        else {
            reader_scroll.add_css_class ("custom");
            reader_scroll.add_css_class ("page-" + store.paper);
        }
    }

    /// Something read, saved or resized: the counts again, and the file soon.
    private void changed () {
        show_counts ();
        if (page != "feeds" && page != "front") {
            show_caption ();
            mark_all.sensitive = false;
            foreach (var a in shown) if (!a.read) { mark_all.sensitive = true; break; }
        }
        if (save_soon != 0) GLib.Source.remove (save_soon);
        save_soon = Timeout.add (800, () => { save_soon = 0; save_now (); return GLib.Source.REMOVE; });
    }

    private void save_now () {
        if (save_soon != 0) { GLib.Source.remove (save_soon); save_soon = 0; }
        if (offline) return;
        try { store.save (); }
        catch (Error e) { say ("Your feeds couldn't be saved (%s). They're as they were when last saved.".printf (e.message), true); show_notice (); }
    }

    private void say (string text, bool bad = false) { message = text; message_bad = bad; }

    /// A message above the list (articles) or at the top of the page (feeds), shown once.
    private void show_notice () {
        Gtk.Widget? c;
        while ((c = notice.get_first_child ()) != null) notice.remove (c);
        if (message.length == 0 || page == "feeds" || page == "front") return;
        var p = Crimson.panel ();
        p.margin_start = 14; p.margin_end = 14; p.margin_bottom = 8;
        var t = Crimson.muted (message);
        t.max_width_chars = 40;
        if (message_bad) t.add_css_class ("error");
        p.append (t);
        notice.append (p);
        message = "";
    }

    // ───────── checking ─────────

    private void schedule () {
        if (hourly != 0) { GLib.Source.remove (hourly); hourly = 0; }
        if (!store.check_automatically) return;
        hourly = Timeout.add_seconds (3600, () => { check_now.begin (); return GLib.Source.CONTINUE; });
    }

    public async void check_now () {
        if (checking != null) { again = true; return; }
        if (offline || store.feeds.length == 0) return;
        var c = new Cancellable ();
        checking = c;
        check_button.sensitive = false;
        check_button.label = "Checking…";
        progress = "Checking…";
        show_status ();
        int added = yield check_all (store, net, c, (done, total, f) => {
            progress = "Checking %d of %d: %s…".printf (done + 1, total, f.name);
            status.label = progress;
        });
        checking = null;
        check_button.label = "↻  Check now";
        if (c.is_cancelled ()) return;
        save_now ();
        var was = page;
        build_nav ();
        if (was == "front") front_page ();
        else if (was == "feeds") feeds_scroll.child = feeds_page ();
        else {
            fill_list ();
            if (added > 0 && was != "unread") say ("%s came in.".printf (Words.plural (added, "new article", "new articles")));
            show_notice ();
        }
        show_status ();
        if (again) { again = false; check_now.begin (); }
    }

    // ───────── managing feeds ─────────

    private Gtk.Widget feeds_page () {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        col.margin_start = 26; col.margin_top = 18; col.margin_end = 30; col.margin_bottom = 32;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var heading = new Gtk.Label (store.feeds.length == 0 ? "Follow your first site" : "Manage feeds");
        heading.xalign = 0;
        heading.wrap = true;
        heading.add_css_class ("reader-title");
        head.append (heading);
        var about = Crimson.muted ("Sites publish feeds for reading apps (RSS and Atom). News asks each site for its own: no account, and no service in between.");
        about.max_width_chars = 100;
        head.append (about);
        col.append (head);
        if (message.length > 0) {
            var t = Crimson.muted (message);
            t.max_width_chars = 100;
            if (message_bad) t.add_css_class ("error");
            var p = Crimson.panel ();
            p.append (t);
            col.append (p);
            message = "";
        }
        if (store.feeds.length == 0) col.append (Edition.vignette (true));
        else col.append (Crimson.lcd ({ "FEEDS", "UNREAD", "SAVED" },
            { "%02d".printf (store.feeds.length), "%03d".printf (store.unread ()), "%03d".printf (store.saved ()) }));

        // add one
        var add = Crimson.panel ();
        add.append (Crimson.kicker ("ADD A FEED", true));
        var how = Crimson.muted ("A site's address is enough when its pages name their feed, as most do. Otherwise give the feed's own address.");
        how.max_width_chars = 100;
        add.append (how);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        add_entry = new Gtk.Entry ();
        add_entry.placeholder_text = "example.org, or https://example.org/feed.xml";
        add_entry.hexpand = true;
        add_entry.sensitive = !adding;
        add_entry.update_property (Gtk.AccessibleProperty.LABEL, "The address of a site or a feed", -1);
        var go = Crimson.pill (adding ? "Adding…" : "Add", true);
        go.sensitive = !adding && !offline;
        var entry = add_entry;
        go.clicked.connect (() => add_feed.begin (entry.text));
        entry.activate.connect (() => { if (!adding && !offline) add_feed.begin (entry.text); });
        row.append (entry);
        row.append (go);
        add.append (row);
        col.append (add);

        // the feeds followed
        if (store.feeds.length > 0) {
            var p = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
            var k = Crimson.kicker ("FOLLOWING · %d".printf (store.feeds.length));
            k.margin_bottom = 6;
            p.append (k);
            var sorted = new GenericArray<Feed> ();
            foreach (var f in store.feeds) sorted.add (f);
            sorted.sort ((a, b) => strcmp (a.name.casefold (), b.name.casefold ()));
            for (int i = 0; i < sorted.length; i++) {
                if (i > 0) p.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
                p.append (feed_row (sorted[i]));
            }
            col.append (p);
        }

        // checking, and what leaves the computer
        var when = Crimson.panel ();
        when.append (Crimson.kicker ("CHECKING", true));
        var sw_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var sw_label = new Gtk.Label ("Check my feeds when News opens, and every hour while it's open");
        sw_label.xalign = 0;
        sw_label.wrap = true;
        sw_label.hexpand = true;
        sw_row.append (sw_label);
        var sw = new Gtk.Switch ();
        sw.active = store.check_automatically;
        sw.valign = Gtk.Align.CENTER;
        sw.update_property (Gtk.AccessibleProperty.LABEL, sw_label.label, -1);
        sw.notify["active"].connect (() => {
            if (store.check_automatically == sw.active) return;
            store.check_automatically = sw.active;
            if (!offline) schedule ();
            changed ();
        });
        sw_row.append (sw);
        when.append (sw_row);
        var off = Crimson.muted ("When it's off, News checks only when you press Check now. Nothing is checked while News is closed.");
        off.add_css_class ("caption");
        off.max_width_chars = 100;
        when.append (off);
        var leaves = Crimson.kicker ("WHAT LEAVES THIS COMPUTER");
        leaves.margin_top = 10;
        when.append (leaves);
        var what = Crimson.muted ("Only a request to each feed's own site for its articles, saying it comes from News, with what the site sent last time so it can answer that nothing changed. No account, no cookies, nothing about you. Articles are read here as text: pictures, and the sites' pages, aren't loaded, so a site can't tell when you read. Open on the site does that, in your browser, when you ask.");
        what.max_width_chars = 100;
        when.append (what);
        col.append (when);

        // to and from other readers
        var move = Crimson.panel ();
        move.append (Crimson.kicker ("ANOTHER READER", true));
        var lists = Crimson.muted ("Feeds move between reading apps as a list (OPML). Import one to follow its feeds here, or export yours.");
        lists.max_width_chars = 100;
        move.append (lists);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var import = Crimson.pill ("Import a list…");
        import.sensitive = !offline;
        import.clicked.connect (import_list);
        buttons.append (import);
        var export = Crimson.pill ("Export the list…");
        export.sensitive = !offline && store.feeds.length > 0;
        export.clicked.connect (export_list);
        buttons.append (export);
        move.append (buttons);
        if (store.file != null) {
            var where = Crimson.muted ("Your feeds and articles are kept in %s.".printf (store.file));
            where.add_css_class ("caption");
            where.max_width_chars = 100;
            where.selectable = true;
            where.margin_top = 4;
            move.append (where);
        }
        col.append (move);
        return col;
    }

    private Gtk.Widget feed_row (Feed f) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        r.margin_top = 10; r.margin_bottom = 10;
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        text.hexpand = true;
        var name = new Gtk.Label (f.name);
        name.add_css_class ("h2");
        name.xalign = 0;
        name.wrap = true;
        text.append (name);
        var url = Crimson.muted (f.url);
        url.add_css_class ("caption");
        url.selectable = true;
        url.wrap_mode = Pango.WrapMode.CHAR;
        url.max_width_chars = 90;
        text.append (url);
        var now = new DateTime.now_utc ().to_unix ();
        string state;
        if (f.problem.length > 0) state = f.problem;
        else if (f.checked > 0) state = "%s, %d unread. Checked %s.".printf (Words.plural (f.articles.length, "article", "articles"), f.unread (), Words.ago (f.checked, now));
        else state = "Not checked yet.";
        var s = Crimson.muted (state);
        s.add_css_class ("caption");
        s.max_width_chars = 90;
        if (f.problem.length > 0) s.add_css_class ("error");
        text.append (s);
        r.append (text);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        actions.valign = Gtk.Align.START;
        var read = Crimson.pill ("Read");
        read.clicked.connect (() => show_page ("feed:" + f.url));
        actions.append (read);
        var remove = new Gtk.Button.with_label ("Remove");
        remove.add_css_class ("flat");
        remove.tooltip_text = "Stop following it; its saved articles go too";
        bool sure = false;
        remove.clicked.connect (() => {
            if (!sure) { sure = true; remove.label = "Remove for good?"; remove.add_css_class ("danger"); return; }
            if (current != null && current.feed == f) { current = null; reading = null; sheet = null; }
            store.remove (f);
            say ("You no longer follow %s.".printf (f.name));
            changed ();
            save_now ();
            build_nav ();
            show_page ("feeds");
        });
        actions.append (remove);
        r.append (actions);
        return r;
    }

    /// From another program: shown on the Feeds page, as if it had been typed there.
    public void follow (string address) {
        if (adding) { say ("Wait for the feed being added, then try %s again.".printf (Feeds.host_of (address)), true); show_page ("feeds"); return; }
        add_feed.begin (address);
    }

    private async void add_feed (string typed) {
        if (offline || adding) return;
        if (typed.strip ().length == 0) { say ("Give the address of a site or a feed first.", true); show_page ("feeds"); return; }
        adding = true;
        show_page ("feeds");
        try {
            var fresh = yield net.find (typed);
            if (store.find (fresh.url) != null) say ("You already follow %s.".printf (store.find (fresh.url).name));
            else {
                var f = store.add (fresh, new DateTime.now_utc ().to_unix ());
                save_now ();
                build_nav ();
                say ("You follow %s now: %s, %d unread.".printf (f.name, Words.plural (f.articles.length, "article", "articles"), f.unread ()));
            }
        } catch (Error e) {
            say (e.message, true);
        }
        adding = false;
        show_status ();
        if (page == "feeds") {
            show_page ("feeds");
            if (add_entry != null) add_entry.grab_focus ();
        }
    }

    private void import_list () {
        var d = new Gtk.FileDialog ();
        d.title = "Import a list of feeds";
        var filter = new Gtk.FileFilter ();
        filter.name = "Lists of feeds (OPML)";
        filter.add_suffix ("opml");
        filter.add_suffix ("xml");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        d.filters = filters;
        d.open.begin (this, null, (o, res) => {
            File file;
            try { file = d.open.end (res); } catch (Error e) { return; }     // dismissed
            try {
                uint8[] data;
                file.load_contents (null, out data, null);
                var listed = Feeds.parse_opml (Feeds.as_text (data));
                int added = 0;
                foreach (var l in listed) {
                    if (store.find (l.url) != null) continue;
                    var f = new Feed ();
                    f.url = l.url;
                    f.title = l.title;
                    store.feeds.add (f);
                    added++;
                }
                if (listed.length == 0) say ("%s has no feeds in it that News can follow.".printf (file.get_basename ()), true);
                else if (added == 0) say ("You already follow every feed in %s.".printf (file.get_basename ()));
                else say ("%s from %s. Checking them now…".printf (Words.plural (added, "feed added", "feeds added"), file.get_basename ()));
                save_now ();
                build_nav ();
                show_page ("feeds");
                if (added > 0) check_now.begin ();
            } catch (Error e) {
                say ("%s couldn't be read (%s).".printf (file.get_basename (), e.message), true);
                show_page ("feeds");
            }
        });
    }

    private void export_list () {
        var d = new Gtk.FileDialog ();
        d.title = "Export the list of feeds";
        d.initial_name = "News feeds.opml";
        d.save.begin (this, null, (o, res) => {
            File file;
            try { file = d.save.end (res); } catch (Error e) { return; }     // dismissed
            try {
                var text = Feeds.make_opml (store.feeds);
                file.replace_contents (text.data, null, false, FileCreateFlags.REPLACE_DESTINATION, null);
                say ("The list of %s is in %s.".printf (Words.plural (store.feeds.length, "feed", "feeds"), file.get_parse_name ()));
            } catch (Error e) {
                say ("The list couldn't be written (%s).".printf (e.message), true);
            }
            show_page ("feeds");
        });
    }

    // ───────── keys ─────────

    private void key (Gtk.ShortcutController c, string trigger, owned Gtk.ShortcutFunc f) {
        c.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (trigger), new Gtk.CallbackAction ((owned) f)));
    }

    private void keys () {
        var c = new Gtk.ShortcutController ();
        // before the focused control: none of these keys means anything to a field or a list
        c.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        key (c, "Escape", (w, a) => {
            if (!focused_reader && !navigating && !(single && viewing)) return false;
            if (focused_reader) focused_reader = false;
            else if (navigating) navigating = false;
            else viewing = false;
            layout_pages ();
            return true;
        });
        key (c, "<Control>r|F5", (w, a) => { check_now.begin (); return true; });
        key (c, "<Control>f", (w, a) => {
            if (page == "front" || page == "feeds") show_page ("all");
            focused_reader = navigating = viewing = false;
            layout_pages ();
            search.grab_focus ();
            return true;
        });
        key (c, "<Control>d", (w, a) => { if (reading != null) reading.toggle_saved (); return reading != null; });
        key (c, "<Control>u", (w, a) => { if (reading != null) reading.toggle_read (); return reading != null; });
        key (c, "<Control>o", (w, a) => { if (reading != null) reading.open_on_site (); return reading != null; });
        key (c, "<Control>plus|<Control>equal|<Control>KP_Add", (w, a) => { if (reading != null) reading.resize (1); return reading != null; });
        key (c, "<Control>minus|<Control>KP_Subtract", (w, a) => { if (reading != null) reading.resize (-1); return reading != null; });
        key (c, "<Control>0", (w, a) => { if (reading != null) reading.resize (0); return reading != null; });
        key (c, "<Alt>Down", (w, a) => { step (1); return true; });
        key (c, "<Alt>Up", (w, a) => { step (-1); return true; });
        ((Gtk.Widget) this).add_controller (c);
    }

    /// The next or previous article, from anywhere in the window.
    private void step (int by) {
        if (page == "feeds" || page == "front" || navigating) return;
        var row = list.get_selected_row ();
        int i = row != null ? row.get_index () + by : (by > 0 ? 0 : -1);
        if (i >= limit && i < shown.length) {
            limit += 300;
            fill_list ();
        }
        var next = i >= 0 ? list.get_row_at_index (i) : null;
        if (next == null || next.get_data<Article> ("article") == null) return;
        list.select_row (next);
        if (list_side.visible) next.grab_focus ();
    }

    // ───────── samples ─────────

    /// For the screenshots: a page of the sample, with the newest article open.
    public void sample (string id) {
        if (id == "feeds" || id == "empty") { show_page ("feeds"); return; }
        show_page (id);
        if (id == "front") return;
        var first = list.get_row_at_index (0);
        if (first != null && first.get_data<Article> ("article") != null) list.select_row (first);
    }
}

}
