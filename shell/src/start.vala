// SPDX-License-Identifier: GPL-3.0-or-later
// Start: the search box across the top, and under it Home: the apps pinned to Start, as a grid of tiles, then Recent,
// the programs used lately that aren't pinned beside the files and folders opened lately. "All apps" swaps Home for
// every program: a rail of kinds with how many in each, the list from A to Z, and a switch between Crimson Banner's own
// apps, the Linux programs installed on this computer, or both. Typing searches everything at once: sums, our apps,
// Linux programs, Settings' pages, files and folders, and the web, in groups, the best match drawn as a card that
// Enter opens. A right click pins to Start or to the taskbar. At the foot: you (your account in Settings), Settings,
// and Power. The keyboard: Down from the search box into the tiles, the arrows across them and on into Recent; Esc
// clears the search, then goes back to Home, then closes Start.
namespace Shell {

/// One line in Start's lists: a program, a search result or a recent file, or a group's heading.
public class StartItem : Object {
    public string key = "";             // Start's key for a program (Session.Apps.start_key), for pins and recent
    public string title = "";
    public string subtitle = "";
    public Session.App? app = null;
    public Session.Hit? hit = null;
    public bool header = false;
    public bool top = false;            // search's best match: Enter opens it
    public bool on_linux = false;       // a Linux program, not one of ours
    public string group = "";           // the kind of program, as the rail lists it
    public int score = 0;
}

public class StartMenu : Gtk.Widget {
    private const string HOME = "__home";
    private const string ALL = "__all";
    private const int MAX_PINS = 12;            // two rows of six
    private const int MAX_RECENT = 4;           // apps, and as many files
    /// Our own apps' kinds, in the rail's order.
    public const string[] GROUPS = { "Office", "Media", "Games", "Online", "Utilities", "System" };

    private unowned Desk desk;
    private Desktop.Callback close;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Stack pages = new Gtk.Stack ();

    // Home
    private Gtk.Grid pins = new Gtk.Grid ();
    private Gtk.Button[] tiles = {};
    private int pin_cols = 6;
    private Gtk.Label pin_hint = new Gtk.Label ("Right-click any app and choose Pin to Start to keep it here.");
    private Gtk.Label recent_head = new Gtk.Label ("Recent");
    private Gtk.Box recent = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
    private Gtk.ListBox recent_apps = new Gtk.ListBox ();
    private Gtk.ListBox recent_files = new Gtk.ListBox ();

    // All apps, and search's results
    private Gtk.Box list_head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Label list_title = new Gtk.Label ("");
    private Gtk.Box rail = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Separator rule = new Gtk.Separator (Gtk.Orientation.VERTICAL);
    private Gtk.Box tabs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ToggleButton ours_tab = new Gtk.ToggleButton ();
    private Gtk.ToggleButton linux_tab = new Gtk.ToggleButton ();
    private Gtk.ToggleButton both_tab = new Gtk.ToggleButton ();
    private Gtk.DrawingArea ours_star = new Gtk.DrawingArea ();
    private Gtk.ListBox cats = new Gtk.ListBox ();
    private Gtk.Box column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Stack shown = new Gtk.Stack ();
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Label empty = new Gtk.Label ("");

    private Cover avatar = new Cover (36, 36, 18);
    private Gtk.Label user = new Gtk.Label ("");

    private Gtk.Box frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private StartItem[] items = {};
    private StartItem[] rows = {};
    private string category = HOME;
    private string section = "redstar";         // All apps shows: "redstar" (ours), "linux" or "both"
    private bool wide = true;                   // room for the rail
    private bool syncing = false;

    public StartMenu (Desk desk, owned Desktop.Callback close) {
        this.desk = desk;
        frame.set_parent (this);
        this.close = (owned) close;
        add_css_class ("start-body");
        set_size_request (710, 564);

        // ── the search box ──
        search.placeholder_text = "Search apps, files, settings and the web";
        search.add_css_class ("start-search");
        search.search_changed.connect (refilter);
        search.activate.connect (() => {
            if (search.text.strip () == "") return;
            var first = first_item ();
            if (first != null) launch (first);
        });
        search.stop_search.connect (back);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Down) { focus_first (); return true; }
            return false;
        });
        search.add_controller (keys);
        frame.append (search);
        // Esc wherever the keyboard is: back a step
        var esc = new Gtk.EventControllerKey ();
        esc.key_pressed.connect ((val, code, mods) => {
            if (val != Gdk.Key.Escape) return false;
            back ();
            return true;
        });
        frame.add_controller (esc);

        pages.vexpand = true;
        pages.margin_top = 18;
        // Home scrolls rather than growing: Start is never taller than fit () allows, whatever is pinned
        var home_scroll = new Gtk.ScrolledWindow ();
        home_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        home_scroll.child = build_home ();
        pages.add_named (home_scroll, "home");
        pages.add_named (build_list (), "list");
        frame.append (pages);
        frame.append (build_foot ());

        section = desk.settings.start_section;
        if (section != "linux" && section != "both") section = "redstar";
        desk.apps.changed.connect (() => { if (get_mapped ()) { build (); refilter (); } });
    }

    // ── Home: the pinned tiles, then Recent ──

    private Gtk.Widget build_home () {
        var home = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        var pinned = new Gtk.Label ("Pinned");
        pinned.xalign = 0;
        pinned.hexpand = true;
        pinned.add_css_class ("start-head");
        head.append (pinned);
        var all = new Gtk.Button ();
        all.add_css_class ("flat");
        all.add_css_class ("start-more");
        var all_face = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        all_face.append (new Gtk.Label ("All apps"));
        var chevron = new Gtk.Image.from_icon_name ("go-next-symbolic");
        chevron.pixel_size = 12;
        all_face.append (chevron);
        all.child = all_face;
        all.tooltip_text = "Every app on this computer, by kind";
        all.clicked.connect (() => go (ALL));
        head.append (all);
        head.margin_bottom = 4;
        home.append (head);

        pins.column_homogeneous = true;
        pins.row_spacing = 2;
        pins.column_spacing = 2;
        var pin_keys = new Gtk.EventControllerKey ();
        pin_keys.key_pressed.connect ((val, code, mods) => pins_key (val));
        pins.add_controller (pin_keys);
        home.append (pins);
        pin_hint.add_css_class ("caption");
        pin_hint.wrap = true;
        pin_hint.xalign = 0;
        pin_hint.margin_start = 4;
        pin_hint.margin_top = 2;
        pin_hint.margin_bottom = 8;
        home.append (pin_hint);

        recent_head.xalign = 0;
        recent_head.add_css_class ("start-head");
        recent_head.margin_top = 12;
        recent_head.margin_bottom = 6;
        home.append (recent_head);
        recent.homogeneous = true;
        foreach (var lb in new Gtk.ListBox[] { recent_apps, recent_files }) {
            lb.add_css_class ("start-list");
            lb.selection_mode = Gtk.SelectionMode.BROWSE;
            lb.valign = Gtk.Align.START;
            wire (lb);
            recent.append (lb);
        }
        var apps_keys = new Gtk.EventControllerKey ();
        apps_keys.key_pressed.connect ((val, code, mods) => recent_key (recent_apps, recent_files, val, Gdk.Key.Right));
        recent_apps.add_controller (apps_keys);
        var files_keys = new Gtk.EventControllerKey ();
        files_keys.key_pressed.connect ((val, code, mods) => recent_key (recent_files, recent_apps, val, Gdk.Key.Left));
        recent_files.add_controller (files_keys);
        home.append (recent);
        return home;
    }

    // ── All apps (the rail, the switch, the list), and search's results in the same list ──

    private Gtk.Widget build_list () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var back_button = new Gtk.Button ();
        back_button.add_css_class ("flat");
        back_button.add_css_class ("start-more");
        var back_face = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        var chevron = new Gtk.Image.from_icon_name ("go-previous-symbolic");
        chevron.pixel_size = 12;
        back_face.append (chevron);
        back_face.append (new Gtk.Label ("Home"));
        back_button.child = back_face;
        back_button.tooltip_text = "Back to your pinned and recent apps (Esc)";
        back_button.clicked.connect (() => go (HOME));
        list_head.append (back_button);
        list_title.xalign = 0;
        list_title.hexpand = true;
        list_title.ellipsize = Pango.EllipsizeMode.END;
        list_title.add_css_class ("start-title");
        list_title.margin_start = 6;
        list_head.append (list_title);

        tabs.add_css_class ("start-tabs");
        tabs.homogeneous = true;
        tabs.valign = Gtk.Align.CENTER;
        ours_star.set_content_width (15);
        ours_star.set_content_height (15);
        ours_star.set_draw_func ((a, cr, w, h) => {
            // the red star itself: red on the plain tab, white on the red selected one
            if (ours_tab.active) cr.set_source_rgb (1, 1, 1);
            else cr.set_source_rgb (0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0);
            Icons.star (cr, (w - 15) / 2.0, (h - 15) / 2.0, 15);
            cr.fill ();
        });
        ours_tab.child = tab_face (ours_star, "Ours");
        ours_tab.tooltip_text = "Crimson Banner's own apps";
        linux_tab.child = tab_face (Icons.distro_logo (16), "Linux");
        linux_tab.tooltip_text = "Linux apps installed on this computer";
        both_tab.child = new Gtk.Label ("Both");
        both_tab.tooltip_text = "Our apps and Linux apps together";
        linux_tab.group = ours_tab;
        both_tab.group = ours_tab;
        string[] modes = { "redstar", "linux", "both" };
        var buttons = new Gtk.ToggleButton[] { ours_tab, linux_tab, both_tab };
        for (int i = 0; i < 3; i++) {
            var t = buttons[i];
            var mode = modes[i];
            t.add_css_class ("section");
            tabs.append (t);
            t.toggled.connect (() => {
                if (t == ours_tab) ours_star.queue_draw ();
                if (!syncing && t.active) show_section (mode);
            });
        }
        list_head.append (tabs);
        list_head.margin_bottom = 12;
        page.append (list_head);

        var body = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        body.vexpand = true;
        rail.width_request = 190;
        rail.margin_end = 16;
        cats.add_css_class ("start-rail");
        cats.selection_mode = Gtk.SelectionMode.SINGLE;
        cats.row_selected.connect ((row) => {
            if (syncing || row == null) return;
            category = row.get_data<string> ("key");
            refilter ();
        });
        var rail_scroll = new Gtk.ScrolledWindow ();
        rail_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        rail_scroll.vexpand = true;
        rail_scroll.child = cats;
        rail.append (rail_scroll);
        body.append (rail);
        rule.add_css_class ("start-rule");
        body.append (rule);

        column.hexpand = true;
        column.margin_start = 16;
        list.add_css_class ("start-list");
        list.selection_mode = Gtk.SelectionMode.BROWSE;
        wire (list);
        var list_keys = new Gtk.EventControllerKey ();
        list_keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Up) {
                var sel = list.get_selected_row ();
                if (sel == null || sel.get_index () <= first_index ()) { search.grab_focus (); return true; }
            }
            return false;
        });
        list.add_controller (list_keys);
        var list_scroll = new Gtk.ScrolledWindow ();
        list_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        list_scroll.child = list;
        shown.add_named (list_scroll, "list");
        empty.add_css_class ("caption");
        empty.valign = Gtk.Align.CENTER;
        empty.wrap = true;
        shown.add_named (empty, "empty");
        shown.vexpand = true;
        column.append (shown);
        body.append (column);
        page.append (body);
        return page;
    }

    // ── the foot: you, Settings, Power ──

    private Gtk.Widget build_foot () {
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
        return foot;
    }

    /// A list's rows open what they show; a program's right button gives its menu.
    private void wire (Gtk.ListBox lb) {
        lb.activate_on_single_click = true;
        lb.row_activated.connect ((row) => {
            var it = row.get_data<StartItem> ("item");
            if (it != null) launch (it);
        });
        var menu_click = new Gtk.GestureClick ();
        menu_click.button = Gdk.BUTTON_SECONDARY;
        menu_click.pressed.connect ((n, x, y) => {
            var row = lb.get_row_at_y ((int) y);
            if (row == null) return;
            var it = row.get_data<StartItem> ("item");
            if (it == null || it.app == null) return;
            menu_click.set_state (Gtk.EventSequenceState.CLAIMED);
            app_menu (it, row);
        });
        lb.add_controller (menu_click);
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

    /// The screen it opens on (logical pixels, the taskbar left out): at most 750 × 600; the rail only when it leaves
    /// the list room, and as many tiles to a row as fit, three to six.
    public void fit (int width, int height) {
        // the C# shell's 750 × 600 is the whole menu, its padding (20, 20, 20, 16) inside it
        int w = int.min (750, int.max (360, width)), h = int.min (600, int.max (380, height));
        set_size_request (w - 40, h - 36);
        wide = w >= 640;                      // as the C# shell: the rail from 640 wide
        pin_cols = Session.Recent.tile_columns (w - 40);
        show_rail ();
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

    /// Esc, or the back button: out of the search, then back to Home, then Start closes.
    private void back () {
        if (search.text != "") { search.text = ""; search.grab_focus (); return; }
        if (category != HOME) { go (HOME); return; }
        close ();
    }

    private void go (string where) {
        category = where;
        if (search.text != "") search.text = "";          // leaves search, and refilters
        else refilter ();
        search.grab_focus ();
    }

    private void show_rail () {
        rail.visible = rule.visible = wide && search.text.strip () == "";
        column.margin_start = rail.visible ? 16 : 0;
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
        if (!has_linux ()) section = "redstar";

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

    /// In the part All apps shows.
    private bool shows (StartItem it) {
        return section == "both" || it.on_linux == (section == "linux");
    }

    private int count (string? group) {
        int n = 0;
        foreach (var it in items) if (shows (it) && (group == null || it.group == group)) n++;
        return n;
    }

    private void build_rail () {
        syncing = true;
        tabs.visible = has_linux ();
        ours_tab.active = section == "redstar";
        linux_tab.active = section == "linux";
        both_tab.active = section == "both";
        ours_star.queue_draw ();
        Gtk.Widget? c;
        while ((c = cats.get_first_child ()) != null) cats.remove (c);
        cats.append (rail_row (ALL, "All", count (null)));
        if (section == "redstar") {
            foreach (var g in GROUPS) { int n = count (g); if (n > 0) cats.append (rail_row (g, g, n)); }
        } else {
            string[] kinds = {};
            foreach (var it in items) if (shows (it) && !(it.group in kinds)) kinds += it.group;
            // by name, "Other" last
            for (int i = 1; i < kinds.length; i++)
                for (int j = i; j > 0 && kind_before (kinds[j], kinds[j - 1]); j--) { var t = kinds[j]; kinds[j] = kinds[j - 1]; kinds[j - 1] = t; }
            foreach (var g in kinds) cats.append (rail_row (g, g, count (g)));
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

    private void show_section (string mode) {
        section = mode;
        desk.settings.set_string ("StartSection", mode);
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

    // ── what the lists show ──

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
        foreach (var it in items) it.top = false;
        show_rail ();

        if (q == "" && category == HOME) {
            fill_home ();
            pages.visible_child_name = "home";
            return;
        }

        StartItem[] show = {};
        if (q != "") {
            // a sum first, then the programs (the part All apps shows first), then Settings, files and the web
            string answer;
            if (Session.Search.calculate (q, out answer))
                show += from_hit (new Session.Hit ("calc", "= " + answer, "Calculator · press Enter to copy", answer));
            var found = new GenericArray<StartItem> ();
            foreach (var it in items) {
                it.score = Session.Search.score (it.app, q);
                if (it.score > 0) found.add (it);
            }
            found.sort_with_data ((a, b) => a.score != b.score ? b.score - a.score : strcmp (a.title.casefold (), b.title.casefold ()));
            bool[] order = section == "linux" ? new bool[] { true, false } : new bool[] { false, true };
            var data = found.data;
            foreach (var lx in order) {
                bool any = false;
                foreach (var it in data) if (it.on_linux == lx) {
                    if (!any) { show += header (lx ? "Linux apps" : "Our apps"); any = true; }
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
                show += header ("Files, settings and the web");
                foreach (var it in rest) show += it;
            }
            // the first result is what Enter opens: drawn as a card so that's visible
            foreach (var it in show) if (!it.header) { it.top = true; break; }
            list_head.visible = false;
        } else {
            var picked = new GenericArray<StartItem> ();
            foreach (var it in items) if (shows (it) && (category == ALL || it.group == category)) picked.add (it);
            picked.sort_with_data ((a, b) => strcmp (a.title.casefold (), b.title.casefold ()));
            // A to Z, a letter heading where the first letter changes
            string letter = "";
            var data = picked.data;
            foreach (var it in data) {
                var first = Session.Recent.letter_of (it.title);
                if (first != letter) { show += header (first); letter = first; }
                show += it;
            }
            list_title.label = category == ALL ? "All apps" : category;
            list_head.visible = true;
            highlight_category ();
        }

        fill_list (show);
        int n = 0;
        foreach (var it in show) if (!it.header) n++;
        empty.label = q != "" ? "Nothing called “%s”.".printf (q) : "No apps here yet.";
        shown.visible_child_name = n == 0 ? "empty" : "list";
        pages.visible_child_name = "list";
    }

    /// Home: the pinned tiles, the programs used lately that aren't pinned, the files opened lately.
    private void fill_home () {
        StartItem[] pinned = build_pins ();
        StartItem[] apps = {};
        foreach (var k in desk.settings.recent_apps) {
            if (apps.length >= MAX_RECENT) break;
            var it = by_key (k);
            if (it != null && !(it in pinned) && !(it in apps)) apps += it;
        }
        StartItem[] files = {};
        foreach (var f in recent_files_now ()) {
            var it = from_hit (new Session.Hit (f.folder ? "folder" : "file", f.name,
                                                Session.Recent.ago (f.when, new DateTime.now_utc ().to_unix ()), f.path));
            files += it;
        }
        fill_small (recent_apps, apps);
        fill_small (recent_files, files);
        recent_apps.visible = apps.length > 0 || files.length > 0;
        recent_files.visible = recent_apps.visible;
        recent_head.visible = recent_apps.visible;
    }

    /// GTK's list of files opened lately (every program adds to it): the newest that are still there.
    private Session.RecentFile[] recent_files_now () {
        Session.RecentFile[] all = {};
        foreach (var info in Gtk.RecentManager.get_default ().get_items ()) {
            var uri = info.get_uri ();
            if (!uri.has_prefix ("file://")) continue;
            var when = info.get_modified ();
            var visited = info.get_visited ();
            if (visited != null && (when == null || visited.compare (when) > 0)) when = visited;
            string path;
            try { path = Filename.from_uri (uri); } catch (Error e) { continue; }
            all += new Session.RecentFile (path, info.get_display_name () ?? "", when != null ? when.to_unix () : 0);
        }
        Session.RecentFile[] r = {};
        foreach (var f in Session.Recent.newest (all)) {
            if (r.length >= MAX_RECENT) break;
            if (!FileUtils.test (f.path, FileTest.EXISTS)) continue;
            f.folder = FileUtils.test (f.path, FileTest.IS_DIR);
            r += f;
        }
        return r;
    }

    private void fill_small (Gtk.ListBox lb, StartItem[] show) {
        Gtk.Widget? c;
        while ((c = lb.get_first_child ()) != null) lb.remove (c);
        foreach (var it in show) lb.append (row_for (it, true));
        lb.unselect_all ();
    }

    private void fill_list (StartItem[] show) {
        rows = show;
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        foreach (var it in show) list.append (row_for (it, false));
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

    // ── the keyboard ──

    /// Down from the search box: the first tile on Home (or Recent, without pins), else the list.
    private void focus_first () {
        if (pages.visible_child_name == "home") {
            if (tiles.length > 0) tiles[0].grab_focus ();
            else focus_recent (recent_apps, 0);
            return;
        }
        int i = first_index ();
        if (i < 0) return;
        var row = list.get_row_at_index (i);
        list.select_row (row);
        row.grab_focus ();
    }

    private bool focus_recent (Gtk.ListBox lb, int index) {
        var other = lb == recent_apps ? recent_files : recent_apps;
        if (lb.get_row_at_index (0) == null) lb = other;
        if (lb.get_row_at_index (0) == null) return false;
        var row = lb.get_row_at_index (index) ?? lb.get_last_child () as Gtk.ListBoxRow;
        if (row == null) return false;
        lb.select_row (row);
        row.grab_focus ();
        return true;
    }

    /// The arrows across the tiles: up from the top row to the search box, down from the last into Recent.
    private bool pins_key (uint val) {
        int i = -1;
        for (int k = 0; k < tiles.length; k++) if (tiles[k].has_focus) { i = k; break; }
        if (i < 0) return false;
        int c = pin_cols, n = tiles.length;
        switch (val) {
            case Gdk.Key.Left:
                if (i % c > 0) tiles[i - 1].grab_focus ();
                return true;
            case Gdk.Key.Right:
                if (i + 1 < n && (i + 1) % c != 0) tiles[i + 1].grab_focus ();
                return true;
            case Gdk.Key.Up:
                if (i - c >= 0) tiles[i - c].grab_focus ();
                else search.grab_focus ();
                return true;
            case Gdk.Key.Down:
                if (i + c < n) tiles[i + c].grab_focus ();
                else if (i / c < (n - 1) / c) tiles[n - 1].grab_focus ();
                else focus_recent (i % c < c / 2 ? recent_apps : recent_files, 0);
                return true;
        }
        return false;
    }

    /// In Recent: up from the top to the tiles, across to the other column.
    private bool recent_key (Gtk.ListBox lb, Gtk.ListBox other, uint val, uint across) {
        var row = lb.get_focus_child () as Gtk.ListBoxRow;
        int i = row != null ? row.get_index () : 0;
        if (val == Gdk.Key.Up && i == 0) {
            if (tiles.length > 0) tiles[int.min (tiles.length - 1, ((tiles.length - 1) / pin_cols) * pin_cols)].grab_focus ();
            else search.grab_focus ();
            return true;
        }
        if (val == across && other.visible && other.get_row_at_index (0) != null) {
            focus_recent (other, i);
            return true;
        }
        return false;
    }

    private Gtk.ListBoxRow row_for (StartItem it, bool small) {
        var row = new Gtk.ListBoxRow ();
        if (it.header) {
            var l = new Gtk.Label (it.title);
            l.xalign = 0;
            l.add_css_class ("list-head");
            row.child = l;
            row.activatable = false;
            row.selectable = false;
            row.can_focus = false;
            row.add_css_class ("head-row");
            return row;
        }
        row.set_data<StartItem> ("item", it);
        var card = new Gtk.Box (Gtk.Orientation.HORIZONTAL, small ? 12 : 14);
        card.add_css_class ("start-row");
        if (small) card.add_css_class ("small");
        if (it.top) row.add_css_class ("tophit");
        var pic = icon_for (it, small ? 28 : 36);
        pic.valign = Gtk.Align.CENTER;
        card.append (pic);
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, small ? 0 : 2);
        text.valign = Gtk.Align.CENTER;
        text.hexpand = true;
        var t = new Gtk.Label (it.title);
        t.xalign = 0;
        t.ellipsize = small && it.hit != null ? Pango.EllipsizeMode.MIDDLE : Pango.EllipsizeMode.END;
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

    /// Home's tiles: each pinned app as its picture over its name, pin_cols to a row, at most two rows. A grid, so
    /// Start is as tall as the rows it shows (a flow box asked for a row per tile, and pushed Start off the screen).
    private StartItem[] build_pins () {
        Gtk.Widget? c;
        while ((c = pins.get_first_child ()) != null) pins.remove (c);
        tiles = {};
        StartItem[] pinned = {};
        int max = int.min (MAX_PINS, pin_cols * 2);
        foreach (var k in desk.settings.start_pins) {
            if (pinned.length >= max) break;
            var it = by_key (k);
            if (it == null || it in pinned) continue;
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
            l.width_chars = 1;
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
            int n = pinned.length;
            pins.attach (tile, n % pin_cols, n / pin_cols, 1, 1);
            tiles += tile;
            pinned += it;
        }
        // empty cells keep the columns the same width when the last row is short
        for (int n = pinned.length; n > 0 && n < pin_cols; n++) {
            var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            pins.attach (gap, n, 0, 1, 1);
        }
        pins.visible = pinned.length > 0;
        pin_hint.visible = pinned.length == 0;
        return pinned;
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
            default:
                // into GTK's recently-used list, which Home's Recent reads
                Gtk.RecentManager.get_default ().add_item (File.new_for_path (h.target).get_uri ());
                desk.open_path (h.target);
                break;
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
