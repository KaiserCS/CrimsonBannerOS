// SPDX-License-Identifier: GPL-3.0-or-later
// Start, as the C# shell had it (RedStarOS/Views/StartMenu.axaml): the search box across the top; on the left a rail
// with two tabs, Crimson Banner's own apps and the Linux programs installed on this computer, each with Home, All and
// its kinds of program, with how many in each; on the right what the rail picked. Home is the apps pinned to Start, as
// tiles, and the programs used lately. Typing searches everything at once: sums, our apps, Linux programs, Settings'
// pages, files and folders, and the web, in groups, the best match drawn as a card that Enter opens. A right click
// pins to Start or to the taskbar. At the foot: you (your account in Settings), Settings, and Power.
namespace Shell {

/// One line in Start's list: a program, a search result, or a group's heading.
public class StartItem : Object {
    public string key = "";             // Start's key for a program (Session.Apps.start_key), for pins and recent
    public string title = "";
    public string subtitle = "";
    public Session.App? app = null;
    public Session.Hit? hit = null;
    public bool header = false;
    public bool top = false;            // search's best match: Enter opens it
    public bool on_linux = false;          // on the Linux tab
    public string group = "";           // the kind of program, as the rail lists it
    public int score = 0;
}

public class StartMenu : Gtk.Widget {
    private const string HOME = "__home";
    private const string ALL = "__all";
    private const int MAX_PINS = 12;            // three rows of four
    /// Our own apps' kinds, in the rail's order.
    public const string[] GROUPS = { "Office", "Media", "Games", "Online", "Utilities", "System" };

    private unowned Desk desk;
    private Desktop.Callback close;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box rail = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Separator rule = new Gtk.Separator (Gtk.Orientation.VERTICAL);
    private Gtk.Box tabs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ToggleButton ours_tab = new Gtk.ToggleButton ();
    private Gtk.ToggleButton linux_tab = new Gtk.ToggleButton ();
    private Gtk.DrawingArea ours_star = new Gtk.DrawingArea ();
    private Gtk.ListBox cats = new Gtk.ListBox ();
    private Gtk.Box column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Label heading = new Gtk.Label ("");
    private Gtk.Box home = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.FlowBox pins = new Gtk.FlowBox ();
    private Gtk.Label pin_hint = new Gtk.Label ("Right-click any app and choose Pin to Start to keep it here.");
    private Gtk.Stack shown = new Gtk.Stack ();
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Label empty = new Gtk.Label ("");
    private Cover avatar = new Cover (36, 36, 18);
    private Gtk.Label user = new Gtk.Label ("");

    private Gtk.Box frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private StartItem[] items = {};
    private StartItem[] rows = {};
    private string category = HOME;
    private bool on_linux = false;
    private bool syncing = false;

    public StartMenu (Desk desk, owned Desktop.Callback close) {
        this.desk = desk;
        frame.set_parent (this);
        this.close = (owned) close;
        add_css_class ("start-body");
        set_size_request (750, 600);

        // ── the search box ──
        search.placeholder_text = "Search apps, files, settings and the web";
        search.add_css_class ("start-search");
        search.search_changed.connect (refilter);
        search.activate.connect (() => { var first = first_item (); if (first != null) launch (first); });
        search.stop_search.connect (() => this.close ());
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Down) { focus_list (); return true; }
            return false;
        });
        search.add_controller (keys);
        frame.append (search);

        var body = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        body.vexpand = true;
        body.margin_top = 16;

        // ── the rail: the two tabs, then Home, All and the kinds ──
        rail.width_request = 254;
        rail.margin_end = 16;
        tabs.add_css_class ("start-tabs");
        tabs.homogeneous = true;
        ours_star.set_content_width (17);
        ours_star.set_content_height (17);
        ours_star.set_draw_func ((a, cr, w, h) => {
            // the red star itself: red on the plain tab, white on the red selected one
            if (ours_tab.active) cr.set_source_rgb (1, 1, 1);
            else cr.set_source_rgb (0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0);
            Icons.star (cr, (w - 17) / 2.0, (h - 17) / 2.0, 17);
            cr.fill ();
        });
        ours_tab.child = tab_face (ours_star, "Our apps");
        ours_tab.tooltip_text = "Crimson Banner's own apps";
        linux_tab.child = tab_face (Icons.distro_logo (18), "Linux apps");
        linux_tab.tooltip_text = "Linux apps installed on this computer";
        linux_tab.group = ours_tab;
        foreach (var t in new Gtk.ToggleButton[] { ours_tab, linux_tab }) { t.add_css_class ("section"); tabs.append (t); }
        ours_tab.toggled.connect (() => { ours_star.queue_draw (); if (!syncing && ours_tab.active) show_section (false); });
        linux_tab.toggled.connect (() => { if (!syncing && linux_tab.active) show_section (true); });
        tabs.margin_bottom = 12;
        rail.append (tabs);
        cats.add_css_class ("start-rail");
        cats.selection_mode = Gtk.SelectionMode.SINGLE;
        cats.row_selected.connect ((row) => {
            if (syncing || row == null) return;
            category = row.get_data<string> ("key");
            if (search.text != "") search.text = "";          // leaves search, and refilters
            else refilter ();
        });
        var rail_scroll = new Gtk.ScrolledWindow ();
        rail_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        rail_scroll.vexpand = true;
        rail_scroll.child = cats;
        rail.append (rail_scroll);
        body.append (rail);
        rule.add_css_class ("start-rule");
        body.append (rule);

        // ── the column: a heading, Home's tiles, the list ──
        column.hexpand = true;
        column.margin_start = 16;
        heading.xalign = 0;
        heading.add_css_class ("kicker");
        heading.margin_start = 10;
        heading.margin_top = 6;
        heading.margin_bottom = 12;
        column.append (heading);
        pins.selection_mode = Gtk.SelectionMode.NONE;
        pins.max_children_per_line = MAX_PINS;
        pins.min_children_per_line = 1;
        pins.row_spacing = 0;
        pins.column_spacing = 0;
        pins.homogeneous = true;
        pins.halign = Gtk.Align.START;
        home.append (pins);
        pin_hint.add_css_class ("caption");
        pin_hint.wrap = true;
        pin_hint.max_width_chars = 50;
        pin_hint.xalign = 0;
        pin_hint.margin_start = 10;
        pin_hint.margin_top = 2;
        pin_hint.margin_bottom = 8;
        home.append (pin_hint);
        home.margin_bottom = 6;
        column.append (home);

        list.add_css_class ("start-list");
        list.selection_mode = Gtk.SelectionMode.BROWSE;
        list.activate_on_single_click = true;
        list.row_activated.connect ((row) => {
            int i = row.get_index ();
            if (i >= 0 && i < rows.length && !rows[i].header) launch (rows[i]);
        });
        var list_keys = new Gtk.EventControllerKey ();
        list_keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Up) {
                var sel = list.get_selected_row ();
                if (sel == null || sel.get_index () <= first_index ()) { search.grab_focus (); return true; }
            }
            return false;
        });
        list.add_controller (list_keys);
        var menu_click = new Gtk.GestureClick ();
        menu_click.button = Gdk.BUTTON_SECONDARY;
        menu_click.pressed.connect ((n, x, y) => {
            var row = list.get_row_at_y ((int) y);
            if (row == null) return;
            int i = row.get_index ();
            if (i < 0 || i >= rows.length || rows[i].header || rows[i].app == null) return;
            menu_click.set_state (Gtk.EventSequenceState.CLAIMED);
            app_menu (rows[i], row);
        });
        list.add_controller (menu_click);
        var list_scroll = new Gtk.ScrolledWindow ();
        list_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        list_scroll.child = list;
        shown.add_named (list_scroll, "list");
        empty.add_css_class ("caption");
        empty.valign = Gtk.Align.CENTER;
        shown.add_named (empty, "empty");
        shown.vexpand = true;
        column.append (shown);
        body.append (column);
        frame.append (body);

        // ── the foot: you, Settings, Power ──
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.add_css_class ("start-foot");
        var account = new Gtk.Button ();
        account.add_css_class ("flat");
        account.add_css_class ("account");
        account.tooltip_text = "Your account: photo, password and account type";
        var me = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var face = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        face.add_css_class ("avatar");
        face.overflow = Gtk.Overflow.HIDDEN;
        face.set_size_request (36, 36);
        face.valign = Gtk.Align.CENTER;
        face.append (avatar);
        me.append (face);
        user.ellipsize = Pango.EllipsizeMode.END;
        user.max_width_chars = 28;
        me.append (user);
        account.child = me;
        account.clicked.connect (() => { this.close (); desk.open_settings ("Account"); });
        foot.append (account);
        var spacer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        spacer.hexpand = true;
        foot.append (spacer);
        var settings = new Gtk.Button ();
        settings.add_css_class ("flat");
        settings.add_css_class ("footer");
        settings.child = face_of ("emblem-system-symbolic", "Settings", false);
        settings.clicked.connect (() => { this.close (); desk.open_app ("settings"); });
        foot.append (settings);
        var power = new Gtk.MenuButton ();
        power.add_css_class ("flat");
        power.add_css_class ("footer");
        power.child = face_of ("system-shutdown-symbolic", "Power", true);
        power.direction = Gtk.ArrowType.UP;
        var power_pop = new Gtk.Popover ();
        power_pop.add_css_class ("menu");
        power_pop.has_arrow = false;
        var power_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        string[] acts = { "Lock", "lock", "Log off", "logoff", "Restart", "restart", "Shut down", "shutdown" };
        for (int i = 0; i < acts.length; i += 2) {
            var b = new Gtk.Button.with_label (acts[i]);
            b.add_css_class ("flat");
            ((Gtk.Label) b.child).xalign = 0;
            var what = acts[i + 1];
            b.clicked.connect (() => { power_pop.popdown (); this.close (); desk.session_action (what); });
            power_box.append (b);
        }
        power_pop.child = power_box;
        power.popover = power_pop;
        foot.append (power);
        frame.append (foot);

        on_linux = desk.settings.start_section == "linux";
        desk.apps.changed.connect (() => { if (get_mapped ()) { build (); refilter (); } });
    }

    /// At most the size fit () gave: a long name or path is cut short instead of widening Start.
    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        frame.measure (orientation, for_size, out minimum, out natural, out minimum_baseline, out natural_baseline);
        int w, h;
        get_size_request (out w, out h);
        int cap = orientation == Gtk.Orientation.HORIZONTAL ? w : h;
        if (cap > 0) natural = int.max (minimum, int.min (natural, cap));
        minimum_baseline = natural_baseline = -1;
    }

    public override void size_allocate (int width, int height, int baseline) {
        frame.allocate (width, height, baseline, null);
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void dispose () {
        frame.unparent ();
        base.dispose ();
    }

    private Gtk.Box tab_face (Gtk.Widget icon, string text) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 7);
        b.halign = Gtk.Align.CENTER;
        icon.valign = Gtk.Align.CENTER;
        b.append (icon);
        b.append (new Gtk.Label (text));
        return b;
    }

    private Gtk.Box face_of (string icon, string text, bool more) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var i = new Gtk.Image.from_icon_name (icon);
        i.pixel_size = 16;
        b.append (i);
        b.append (new Gtk.Label (text));
        if (more) {
            var c = new Gtk.Image.from_icon_name ("pan-up-symbolic");
            c.pixel_size = 12;
            b.append (c);
        }
        return b;
    }

    /// The screen it opens on (logical pixels, the taskbar left out): at most 750 × 600, and without the rail when
    /// it would leave the list too narrow.
    public void fit (int width, int height) {
        // the C# shell's 750 × 600 is the whole menu, its padding (20, 20, 20, 16) inside it
        int w = int.min (750, int.max (360, width)), h = int.min (600, int.max (380, height));
        set_size_request (w - 40, h - 36);
        bool with_rail = w >= 640;            // as the C# shell: the rail from 640 wide
        rail.visible = rule.visible = with_rail;
        column.margin_start = with_rail ? 16 : 0;
    }

    /// Start was opened: everything read again (programs may have been installed), Home, the keyboard in the search.
    public void opened () {
        build ();
        category = HOME;
        if (search.text != "") search.text = "";
        refilter ();
        desk.files.warm ();
        search.grab_focus ();
    }

    // ── the programs ──

    private bool child_account () { return desk.settings.account_type == "Child"; }

    private void build () {
        StartItem[] all = {};
        bool child = child_account ();
        foreach (var app in desk.apps.all ()) {
            bool ours = Session.Apps.is_ours (app);
            if (child && !ours) continue;
            var it = new StartItem ();
            it.app = app;
            it.key = Session.Apps.start_key (app);
            it.title = app.name;
            it.on_linux = !ours;
            it.group = ours ? Session.Apps.group_of (app.categories) : Session.Apps.linux_group (app.categories);
            it.subtitle = app.generic_name != "" && app.generic_name != app.name ? app.generic_name : it.group;
            all += it;
        }
        items = all;
        if (!has_linux ()) on_linux = false;

        var face = desk.settings.avatar_path;
        if (face != null && FileUtils.test (face, FileTest.EXISTS)) avatar.set_file (face);
        else avatar.set_resource ("/org/redstaros/shell/avatar.png");
        var name = Environment.get_real_name ();
        user.label = name != null && name != "" && name != "Unknown" ? name : Environment.get_user_name ();

        build_rail ();
    }

    private bool has_linux () {
        foreach (var it in items) if (it.on_linux) return true;
        return false;
    }

    private int count (bool lx, string? group) {
        int n = 0;
        foreach (var it in items) if (it.on_linux == lx && (group == null || it.group == group)) n++;
        return n;
    }

    private void build_rail () {
        syncing = true;
        tabs.visible = has_linux ();
        ours_tab.active = !on_linux;
        linux_tab.active = on_linux;
        ours_star.queue_draw ();
        Gtk.Widget? c;
        while ((c = cats.get_first_child ()) != null) cats.remove (c);
        cats.append (rail_row (HOME, "Home", -1));
        cats.append (rail_row (ALL, on_linux ? "All Linux apps" : "All our apps", count (on_linux, null)));
        if (!on_linux) {
            foreach (var g in GROUPS) { int n = count (false, g); if (n > 0) cats.append (rail_row (g, g, n)); }
        } else {
            string[] kinds = {};
            foreach (var it in items) if (it.on_linux && !(it.group in kinds)) kinds += it.group;
            // by name, "Other" last
            for (int i = 1; i < kinds.length; i++)
                for (int j = i; j > 0 && kind_before (kinds[j], kinds[j - 1]); j--) { var t = kinds[j]; kinds[j] = kinds[j - 1]; kinds[j - 1] = t; }
            foreach (var g in kinds) cats.append (rail_row (g, g, count (true, g)));
        }
        syncing = false;
    }

    private static bool kind_before (string a, string b) {
        if (a == "Other") return false;
        if (b == "Other") return true;
        return strcmp (a.casefold (), b.casefold ()) < 0;
    }

    private Gtk.ListBoxRow rail_row (string key, string label, int n) {
        var row = new Gtk.ListBoxRow ();
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var l = new Gtk.Label (label);
        l.xalign = 0;
        l.hexpand = true;
        l.ellipsize = Pango.EllipsizeMode.END;
        box.append (l);
        if (n >= 0) {
            var k = new Gtk.Label (n.to_string ());
            k.add_css_class ("caption");
            box.append (k);
        }
        row.child = box;
        row.set_data<string> ("key", key);
        return row;
    }

    private void show_section (bool lx) {
        on_linux = lx;
        desk.settings.set_string ("StartSection", lx ? "linux" : "redstar");
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        category = ALL;
        build_rail ();
        if (search.text != "") search.text = "";
        else refilter ();
    }

    private void highlight_category () {
        syncing = true;
        Gtk.ListBoxRow? want = null;
        for (int i = 0; cats.get_row_at_index (i) != null; i++) {
            var r = cats.get_row_at_index (i);
            if (r.get_data<string> ("key") == category) { want = r; break; }
        }
        if (want != null) cats.select_row (want);
        else cats.unselect_all ();
        syncing = false;
    }

    private StartItem? by_key (string key) {
        foreach (var it in items) if (it.key == key) return it;
        // a pin from the C# shell, kept by another key ("linux:Inkscape"): the program it names
        var app = desk.apps.find (key);
        if (app == null) return null;
        var k = Session.Apps.start_key (app);
        foreach (var it in items) if (it.key == k) return it;
        return null;
    }

    // ── what the list shows ──

    private StartItem header (string text) {
        var h = new StartItem ();
        h.header = true;
        h.title = text;
        return h;
    }

    private StartItem from_hit (Session.Hit h) {
        var it = new StartItem ();
        it.hit = h;
        it.title = h.title;
        it.subtitle = h.subtitle;
        it.key = "search:" + h.kind + ":" + h.target;
        return it;
    }

    private void refilter () {
        var q = search.text.strip ();
        StartItem[] show = {};
        string head;
        bool at_home = false;
        foreach (var it in items) it.top = false;

        if (q != "") {
            // a sum first, then the programs (the tab you're on first), then Settings, files and the web
            string answer;
            if (Session.Search.calculate (q, out answer))
                show += from_hit (new Session.Hit ("calc", "= " + answer, "Calculator · press Enter to copy", answer));
            var found = new GenericArray<StartItem> ();
            foreach (var it in items) {
                it.score = Session.Search.score (it.app, q);
                if (it.score > 0) found.add (it);
            }
            found.sort_with_data ((a, b) => a.score != b.score ? b.score - a.score : strcmp (a.title.casefold (), b.title.casefold ()));
            bool[] order = on_linux ? new bool[] { true, false } : new bool[] { false, true };
            foreach (var lx in order) {
                bool any = false;
                foreach (var it in found.data) if (it.on_linux == lx) {
                    if (!any) { show += header (lx ? "LINUX APPS" : "OUR APPS"); any = true; }
                    show += it;
                }
            }
            StartItem[] rest = {};
            if (found.length == 0 && !child_account ())
                rest += from_hit (new Session.Hit ("software", "Find “%s” in Software".printf (q), "Apps you can install", q));
            foreach (var h in Session.Search.settings (q)) rest += from_hit (h);
            foreach (var h in desk.files.find (q)) rest += from_hit (h);
            if (!child_account ()) rest += from_hit (Session.Search.web (q));
            if (rest.length > 0) {
                show += header ("FILES, SETTINGS AND THE WEB");
                foreach (var it in rest) show += it;
            }
            head = "SEARCH RESULTS";
            // the first result is what Enter opens: drawn as a card so that's visible
            foreach (var it in show) if (!it.header) { it.top = true; break; }
            syncing = true;
            cats.unselect_all ();
            syncing = false;
        } else if (category == HOME) {
            at_home = true;
            StartItem[] recent = {};
            foreach (var k in desk.settings.recent_apps) { var it = by_key (k); if (it != null && !(it in recent)) recent += it; }
            if (recent.length > 0) {
                show += header ("RECENT");
                foreach (var it in recent) show += it;
            }
            head = "PINNED";
            build_pins ();
            highlight_category ();
        } else {
            var picked = new GenericArray<StartItem> ();
            foreach (var it in items) if (it.on_linux == on_linux && (category == ALL || it.group == category)) picked.add (it);
            picked.sort_with_data ((a, b) => strcmp (a.title.casefold (), b.title.casefold ()));
            foreach (var it in picked.data) show += it;
            head = (category == ALL ? (on_linux ? "All Linux apps" : "All our apps") : category).up ();
            highlight_category ();
        }

        home.visible = at_home;
        heading.label = head;
        fill_list (show);
        int n = 0;
        foreach (var it in show) if (!it.header) n++;
        empty.label = q != "" ? "Nothing called “%s”.".printf (q) : "No apps here yet.";
        shown.visible_child_name = n == 0 && !at_home ? "empty" : "list";
    }

    private void fill_list (StartItem[] show) {
        rows = show;
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        foreach (var it in show) list.append (row_for (it));
        int first = first_index ();
        if (first >= 0 && search.text.strip () != "") list.select_row (list.get_row_at_index (first));
        else list.unselect_all ();
    }

    private int first_index () {
        for (int i = 0; i < rows.length; i++) if (!rows[i].header) return i;
        return -1;
    }

    private StartItem? first_item () {
        int i = first_index ();
        return i >= 0 ? rows[i] : null;
    }

    private void focus_list () {
        int i = first_index ();
        if (i < 0) return;
        var row = list.get_row_at_index (i);
        list.select_row (row);
        row.grab_focus ();
    }

    private Gtk.ListBoxRow row_for (StartItem it) {
        var row = new Gtk.ListBoxRow ();
        if (it.header) {
            var l = new Gtk.Label (it.title);
            l.xalign = 0;
            l.add_css_class ("kicker");
            l.add_css_class ("list-head");
            row.child = l;
            row.activatable = false;
            row.selectable = false;
            row.can_focus = false;
            row.add_css_class ("head-row");
            return row;
        }
        var card = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        card.add_css_class ("start-row");
        if (it.top) row.add_css_class ("tophit");
        var pic = icon_for (it, 36);
        pic.valign = Gtk.Align.CENTER;
        card.append (pic);
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        text.valign = Gtk.Align.CENTER;
        text.hexpand = true;
        var t = new Gtk.Label (it.title);
        t.xalign = 0;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.add_css_class ("row-title");
        text.append (t);
        var s = new Gtk.Label (it.subtitle);
        s.xalign = 0;
        s.ellipsize = Pango.EllipsizeMode.MIDDLE;
        s.add_css_class ("caption");
        text.append (s);
        card.append (text);
        if (it.top) {
            var cap = new Gtk.Label ("Enter");
            cap.add_css_class ("keycap");
            cap.valign = Gtk.Align.CENTER;
            card.append (cap);
        }
        row.child = card;
        if (it.hit != null && (it.hit.kind == "file" || it.hit.kind == "folder")) row.tooltip_text = it.hit.target;
        return row;
    }

    private Gtk.Widget icon_for (StartItem it, int size) {
        if (it.app != null) return Icons.app (it.app, size);
        string name;
        switch (it.hit.kind) {
            case "calc": name = "accessories-calculator-symbolic"; break;
            case "setting": name = "emblem-system-symbolic"; break;
            case "web": name = it.hit.title.has_prefix ("Open") ? "web-browser-symbolic" : "system-search-symbolic"; break;
            case "software": name = "system-software-install-symbolic"; break;
            case "folder": name = "folder"; break;
            default: name = ""; break;
        }
        Gtk.Image img;
        if (name == "") {
            bool uncertain;
            var type = ContentType.guess (it.hit.target, null, out uncertain);
            img = new Gtk.Image.from_gicon (ContentType.get_icon (type));
            img.pixel_size = size;
            return img;
        }
        img = new Gtk.Image.from_icon_name (name);
        if (!name.has_suffix ("-symbolic")) { img.pixel_size = size; return img; }
        // a line glyph on the plate our app pictures are drawn on
        img.pixel_size = size / 2;
        var plate = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        plate.add_css_class ("glyph-plate");
        plate.set_size_request (size, size);
        plate.hexpand = false;
        plate.halign = Gtk.Align.START;
        img.hexpand = true;
        img.halign = Gtk.Align.CENTER;
        plate.append (img);
        return plate;
    }

    /// Home's tiles: each pinned app as its picture over its name.
    private void build_pins () {
        Gtk.Widget? c;
        while ((c = pins.get_first_child ()) != null) pins.remove (c);
        int n = 0;
        foreach (var k in desk.settings.start_pins) {
            if (n >= MAX_PINS) break;
            var it = by_key (k);
            if (it == null) continue;
            n++;
            var tile = new Gtk.Button ();
            tile.add_css_class ("flat");
            tile.add_css_class ("pintile");
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 7);
            var pic = Icons.app (it.app, 36);
            pic.halign = Gtk.Align.CENTER;
            box.append (pic);
            var l = new Gtk.Label (it.title);
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            l.lines = 2;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.justify = Gtk.Justification.CENTER;
            l.max_width_chars = 11;
            l.width_chars = 11;
            l.add_css_class ("tile-name");
            box.append (l);
            tile.child = box;
            tile.tooltip_text = it.title;
            var item = it;
            tile.clicked.connect (() => launch (item));
            var click = new Gtk.GestureClick ();
            click.button = Gdk.BUTTON_SECONDARY;
            click.pressed.connect (() => { click.set_state (Gtk.EventSequenceState.CLAIMED); app_menu (item, tile); });
            tile.add_controller (click);
            pins.append (tile);
        }
        pins.visible = n > 0;
        pin_hint.visible = n == 0;
    }

    // ── doing ──

    private void launch (StartItem it) {
        if (it.header) return;
        close ();
        if (it.app != null) {
            desk.note_recent (it.key);
            Session.Apps.launch (it.app);
            return;
        }
        var h = it.hit;
        switch (h.kind) {
            case "calc": get_clipboard ().set_text (h.target); break;
            case "setting": desk.open_settings (h.target); break;
            case "web": desk.open_app ("online", { h.target }); break;
            case "software": desk.start_program ({ "crimson-software", "--search", h.target }); break;
            default: desk.open_path (h.target); break;
        }
    }

    /// The right button on a program: open it, pin it to Start or to the taskbar, or unpin it.
    private void app_menu (StartItem it, Gtk.Widget at) {
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (at);
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return Source.REMOVE; }));
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var open = new Gtk.Button.with_label ("Open");
        var start_pin = new Gtk.Button.with_label (desk.is_start_pinned (it.key) ? "Unpin from Start" : "Pin to Start");
        var bar_pin = new Gtk.Button.with_label (desk.is_taskbar_pinned (it.app.id) ? "Unpin from taskbar" : "Pin to taskbar");
        foreach (var b in new Gtk.Button[] { open, start_pin, bar_pin }) {
            b.add_css_class ("flat");
            ((Gtk.Label) b.child).xalign = 0;
            box.append (b);
        }
        open.clicked.connect (() => { pop.popdown (); launch (it); });
        start_pin.clicked.connect (() => {
            pop.popdown ();
            desk.toggle_start_pin (it.key);
            if (category == HOME && search.text == "") refilter ();
        });
        bar_pin.clicked.connect (() => { pop.popdown (); desk.toggle_taskbar_pin (it.app.id); });
        pop.child = box;
        pop.popup ();
    }
}

}
