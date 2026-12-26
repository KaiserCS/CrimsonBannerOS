// SPDX-License-Identifier: GPL-3.0-or-later
// Start: the search box across the top; on the left Recent, the programs used lately that aren't pinned and the files
// and folders opened lately, and "All apps"; on the right the pinned apps as tiles in named groups (src/tiles.vala),
// live ones saying what's new. Start is as big as you make it: drag the edges facing away from the taskbar (its top
// and right with the taskbar at the bottom), or the full-screen button beside the search box fills the screen beside
// the taskbar, the tiles in as many columns as fit. "All apps" swaps
// Recent and the tiles for every program: a rail of kinds with how many in each, the list from A to Z, and a switch
// between Crimson Banner's own apps, the Linux programs installed on this computer, or both. Typing searches
// everything at once: sums, our apps, Settings' pages, Linux programs, files and folders, and the web, in groups,
// ours always before the Linux programs, the best match drawn as a card that Enter opens. A right click pins to Start or to the taskbar. At the foot: you (your
// account in Settings), Settings, and Power. The keyboard: Down from the search box into the tiles, the arrows across
// them (Left past the first column into Recent); Esc clears the search, then goes back, then closes Start.
namespace Shell {

/// One line in Start's lists: a program, a search result or a recent file, or a group's heading.
public class StartItem : Object {
    public string key = "";             // Start's key for a program (Session.Apps.start_key), for pins and recent
    public string title = "";
    public string subtitle = "";
    public Session.App? app = null;
    public Session.Hit? hit = null;
    public bool header = false;
    public bool is_path { get { return hit != null && (hit.kind == "file" || hit.kind == "folder"); } }
    public bool top = false;            // search's best match: Enter opens it
    public bool on_linux = false;       // a Linux program, not one of ours
    public string group = "";           // the kind of program, as the rail lists it
    public int score = 0;
}

public class StartMenu : Gtk.Widget {
    private const string HOME = "__home";
    private const string ALL = "__all";
    private const int MAX_RECENT = 4;           // apps, and as many files
    private const int SIDE = 224;               // Recent's column
    private const int SIDE_GAP = 20;
    private const int EDGE = 8;                 // how near one of Start's free edges a drag resizes it
    /// Our own apps' kinds, in the rail's order.
    public const string[] GROUPS = { "Office", "Economics", "Education", "Media", "Games", "Online", "Utilities", "System" };

    private unowned Desk desk;
    private Desktop.Callback close;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Stack pages = new Gtk.Stack ();

    // Home
    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.ToggleButton show_recent = new Gtk.ToggleButton ();
    private Gtk.Label shortcut = new Gtk.Label ("Ctrl+K");
    private Gtk.Label recent_none = new Gtk.Label ("Apps and files you open will be here.");
    private Gtk.Box recent_well = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.ListBox recent = new Gtk.ListBox ();
    private Gtk.Box board_head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private TileBoard board;
    private Gtk.ToggleButton full = new Gtk.ToggleButton ();

    // Start's size: what you dragged it to (or full screen), within the screen it opened on
    private int screen_w = 1280;
    private int screen_h = 600;
    private int cur_w = 0;
    private int cur_h = 0;
    private int grab_x = 0;                     // while resizing: how far in from the edge across, and the one up or down
    private int grab_y = 0;
    private bool grab_v = false;                // dragged by its free top or bottom edge
    private bool grab_h = false;                // by its free left or right edge
    private double fixed_x = 0;                 // while resizing: the corner that stays, on Start's holder (the
                                                // holder's own far side, once it has grown)
    private double fixed_y = 0;
    private Gtk.Widget? holder = null;
    private int want_w = 0;                     // the size the pointer asks for, applied once a frame
    private int want_h = 0;
    private uint resize_tick = 0;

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
        board = new TileBoard (desk);
        board.app_of = (k) => { var it = by_key (k); return it != null ? it.app : null; };
        board.open.connect ((k) => { var it = by_key (k); if (it != null) launch (it); });
        board.edge.connect ((dir) => {
            if (dir == Gtk.DirectionType.UP) search.grab_focus ();
            else if (dir == Gtk.DirectionType.LEFT && side.visible) focus_recent (0);
        });
        set_size_request (750, 600);

        // ── the search box ──
        search.placeholder_text = "Search apps, files, settings and the web";
        search.update_property (Gtk.AccessibleProperty.LABEL, search.placeholder_text, -1);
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
        search.hexpand = true;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        top.margin_top = 17;
        top.margin_start = top.margin_end = 20;
        var field = new Gtk.Overlay ();
        field.hexpand = true;
        field.child = search;
        shortcut.add_css_class ("keycap");
        shortcut.halign = Gtk.Align.END;
        shortcut.valign = Gtk.Align.CENTER;
        shortcut.margin_end = 12;
        shortcut.can_target = false;
        field.add_overlay (shortcut);
        search.changed.connect (() => { shortcut.visible = wide && search.text == ""; });
        top.append (field);

        show_recent.icon_name = "sidebar-show-symbolic";
        show_recent.add_css_class ("quiet");
        show_recent.add_css_class ("start-full");
        show_recent.valign = Gtk.Align.CENTER;
        show_recent.update_property (Gtk.AccessibleProperty.LABEL, "Recent sidebar", -1);
        show_recent.toggled.connect (() => {
            if (syncing) return;
            desk.settings.set_bool ("StartShowRecent", show_recent.active);
            try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
            size_to (cur_w, cur_h);
        });
        top.append (show_recent);
        full.add_css_class ("quiet");
        full.add_css_class ("start-full");
        full.valign = Gtk.Align.CENTER;
        full.icon_name = "view-fullscreen-symbolic";
        full.tooltip_text = "Fill the screen";
        full.update_property (Gtk.AccessibleProperty.LABEL, "Full screen Start", -1);
        full.toggled.connect (() => {
            full.icon_name = full.active ? "view-restore-symbolic" : "view-fullscreen-symbolic";
            full.tooltip_text = full.active ? "Back to a menu" : "Fill the screen";
            if (syncing) return;
            desk.settings.set_bool ("StartFullScreen", full.active);
            try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
            fit (screen_w, screen_h);
        });
        top.append (full);
        frame.append (top);
        resizing ();
        // Esc wherever the keyboard is: back a step
        var esc = new Gtk.EventControllerKey ();
        esc.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.k && (mods & Gtk.accelerator_get_default_mod_mask ()) == Gdk.ModifierType.CONTROL_MASK) {
                search.grab_focus ();
                search.select_region (0, -1);
                return true;
            }
            if (val != Gdk.Key.Escape) return false;
            back ();
            return true;
        });
        frame.add_controller (esc);

        pages.vexpand = true;
        pages.margin_top = 14;
        pages.margin_start = pages.margin_end = 20;
        pages.add_named (build_home (), "home");
        pages.add_named (build_list (), "list");
        frame.append (pages);
        frame.append (build_foot ());

        section = desk.settings.start_section;
        if (section != "linux" && section != "both") section = "redstar";
        desk.apps.changed.connect (() => { if (get_mapped ()) { build (); refilter (); } });
    }

    // ── Home: Recent on the left, the tiles ──

    private Gtk.Widget build_home () {
        var home = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        side.set_size_request (SIDE, -1);
        side.hexpand = false;
        side.add_css_class ("recent-side");
        side.margin_end = SIDE_GAP;
        var heading = tab_face (new Gtk.Image.from_icon_name ("document-open-recent-symbolic"), "Recent");
        heading.halign = Gtk.Align.FILL;
        heading.add_css_class ("recent-title");
        side.append (heading);
        // with nothing yet, a sunk well with a faint clock-and-page, so the column reads as a place things will go
        recent_none.add_css_class ("caption");
        recent_none.wrap = true;
        recent_none.justify = Gtk.Justification.CENTER;
        recent_none.max_width_chars = 1;
        recent_none.hexpand = true;
        var none_pic = new Gtk.Image.from_icon_name ("document-open-recent-symbolic");
        none_pic.pixel_size = 32;
        none_pic.add_css_class ("recent-pic");
        recent_well.add_css_class ("recent-well");
        recent_well.valign = Gtk.Align.START;
        recent_well.append (none_pic);
        recent_well.append (recent_none);
        side.append (recent_well);
        // Keep pinned paths, applications and files in one keyboard traversal.
        recent.add_css_class ("start-list");
        recent.selection_mode = Gtk.SelectionMode.BROWSE;
        recent.valign = Gtk.Align.START;
        wire (recent);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = recent;
        side.append (scroll);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            var row = recent.get_focus_child () as Gtk.ListBoxRow;
            if (val == Gdk.Key.Up && row != null && row.get_index () == 0) return search.grab_focus ();
            if (val == Gdk.Key.Right) return board.focus_first ();
            return false;
        });
        recent.add_controller (keys);
        var all = all_button ();
        all.add_css_class ("recent-all");
        all.margin_top = 4;
        side.append (all);
        home.append (side);

        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        right.hexpand = true;
        // without room for Recent: "All apps" above the tiles
        var pinned = new Gtk.Label ("Pinned");
        pinned.xalign = 0;
        pinned.hexpand = true;
        pinned.add_css_class ("start-head");
        board_head.append (pinned);
        board_head.append (all_button ());
        board_head.margin_bottom = 6;
        right.append (board_head);
        right.append (board);
        home.append (right);
        return home;
    }

    private Gtk.Button all_button () {
        var all = new Gtk.Button ();
        all.add_css_class ("deck-key");
        all.add_css_class ("quiet");
        all.add_css_class ("start-more");
        all.hexpand = false;
        var face = tab_face (new Gtk.Image.from_icon_name ("view-grid-symbolic"), "All apps");
        face.halign = Gtk.Align.FILL;
        var chevron = new Gtk.Image.from_icon_name ("go-next-symbolic");
        chevron.pixel_size = 12;
        chevron.hexpand = true;
        chevron.halign = Gtk.Align.END;
        face.append (chevron);
        all.child = face;
        all.tooltip_text = "Every app on this computer, by kind";
        all.clicked.connect (() => go (ALL));
        return all;
    }

    // ── resizing: drag an edge facing away from the taskbar (the top or the right, with it at the bottom) ──

    /// The screen's edge the taskbar is on: Start is resized by the edges facing away from it (TaskbarEdge).
    public Session.TaskbarEdge edge { get; set; default = Session.TaskbarEdge.BOTTOM; }

    /// Whether (x, y) is near Start's free edge up or down (v) and across (h).
    private void near_edges (double x, double y, out bool v, out bool h) {
        v = !full.active && (edge.start_grows_up () ? y < EDGE : y > get_height () - EDGE);
        h = !full.active && (edge.start_grows_left () ? x < EDGE : x > get_width () - EDGE);
    }

    private void resizing () {
        var hover = new Gtk.EventControllerMotion ();
        hover.motion.connect ((x, y) => {
            bool v, h;
            near_edges (x, y, out v, out h);
            string ns = edge.start_grows_up () ? "n" : "s", ew = edge.start_grows_left () ? "w" : "e";
            set_cursor_from_name (v && h ? ns + ew + "-resize" : v ? ns + "-resize" : h ? ew + "-resize" : null);
        });
        hover.leave.connect (() => set_cursor_from_name (null));
        add_controller (hover);
        var drag = new Gtk.GestureDrag ();
        drag.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        drag.drag_begin.connect ((x, y) => {
            near_edges (x, y, out grab_v, out grab_h);
            if (!grab_v && !grab_h) { drag.set_state (Gtk.EventSequenceState.DENIED); return; }
            drag.set_state (Gtk.EventSequenceState.CLAIMED);
            bool up = edge.start_grows_up (), left = edge.start_grows_left ();
            grab_x = left ? (int) x : get_width () - (int) x;
            grab_y = up ? (int) y : get_height () - (int) y;
            // an edge whose growth would move the popup (its top, or its left): the popup held at its largest that
            // way while it moves (see the taskbar's holder)
            bool hold_v = grab_v && up, hold_h = grab_h && left;
            holder = ((hold_v || hold_h) && (get_native () is Gtk.Popover)) ? get_parent () : null;
            if (holder != null) holder.set_size_request (hold_h ? screen_w : -1, hold_v ? screen_h : -1);
            // the corner that stays put: the one opposite the edges it's resized by
            on_holder (left ? get_width () : 0, up ? get_height () : 0, out fixed_x, out fixed_y);
        });
        drag.drag_update.connect ((dx, dy) => {
            double sx, sy, hx, hy;
            drag.get_start_point (out sx, out sy);
            // Measured on the holder, which doesn't move: Start's own top does as it grows, and the pointer's place
            // on it lags the size by a frame or two, so measured there each step undid the last (Start jumped up
            // and down under a still pointer).
            on_holder (sx + dx, sy + dy, out hx, out hy);
            bool up = edge.start_grows_up (), left = edge.start_grows_left ();
            // once the holder has grown, Start sits against its far side
            double fx = left && holder != null ? holder.get_width () : fixed_x;
            double fy = up && holder != null ? holder.get_height () : fixed_y;
            want_w = grab_h ? (int) (left ? fx - hx : hx - fx) + grab_x : cur_w;
            want_h = grab_v ? (int) (up ? fy - hy : hy - fy) + grab_y : cur_h;
            // at most once a frame
            if (resize_tick == 0) resize_tick = add_tick_callback (() => {
                resize_tick = 0;
                size_to (want_w, want_h);
                return Source.REMOVE;
            });
        });
        drag.drag_end.connect (() => {
            if (!grab_v && !grab_h) return;
            if (resize_tick != 0) { remove_tick_callback (resize_tick); resize_tick = 0; size_to (want_w, want_h); }
            desk.settings.set_int ("StartWidth", cur_w);
            desk.settings.set_int ("StartHeight", cur_h);
            try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
            grab_v = grab_h = false;
            if (holder != null) { holder.set_size_request (-1, -1); holder = null; }
        });
        add_controller (drag);
    }

    /// A point of Start's on the widget that holds it (itself where none does, as in the screenshot).
    private void on_holder (double x, double y, out double hx, out double hy) {
        hx = x;
        hy = y;
        var top = holder ?? get_native () as Gtk.Widget;
        Graphene.Point p = Graphene.Point ();
        if (top != null && compute_point (top, Graphene.Point () { x = (float) x, y = (float) y }, out p)) {
            hx = p.x;
            hy = p.y;
        }
    }

    // ── All apps (the rail, the switch, the list), and search's results in the same list ──

    private Gtk.Widget build_list () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var back_button = new Gtk.Button ();
        back_button.add_css_class ("deck-key");
        back_button.add_css_class ("quiet");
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
        tabs.add_css_class ("deck-seg");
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
        // under a glossy dome's highlight, as the deck's avatars are (look.vala, .avatar-gloss)
        var domed = new Gtk.Overlay ();
        domed.child = avatar;
        var gloss = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gloss.add_css_class ("avatar-gloss");
        gloss.can_target = false;
        domed.add_overlay (gloss);
        face.append (domed);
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
        settings.add_css_class ("deck-key");
        settings.add_css_class ("quiet");
        settings.add_css_class ("footer");
        settings.child = face_of ("emblem-system-symbolic", "Settings", false);
        settings.clicked.connect (() => { this.close (); desk.open_app ("settings"); });
        foot.append (settings);
        var seam = new Gtk.Separator (Gtk.Orientation.VERTICAL);
        seam.add_css_class ("start-rule");
        seam.margin_start = seam.margin_end = 4;
        foot.append (seam);
        var power = new Gtk.MenuButton ();
        power.add_css_class ("pill");
        power.add_css_class ("quiet");
        power.add_css_class ("footer");
        power.child = face_of ("system-shutdown-symbolic", "Power", true);
        power.direction = Gtk.ArrowType.UP;
        var power_pop = new Gtk.Popover ();
        power_pop.add_css_class ("menu");
        power_pop.has_arrow = false;
        var power_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        // Sleep as on Windows, only as the session: in a window on another desktop the computer isn't ours to stop
        string[] acts = { "Lock", "lock" };
        // Switch user with Crimson Banner's login screen, to let someone else sign in while this stays signed in
        if (Desk.can_switch_user ()) { acts += "Switch user"; acts += "switchuser"; }
        acts += "Log off"; acts += "logoff";
        if (Session.ShellSettings.is_session ()) { acts += "Sleep"; acts += "sleep"; }
        foreach (var a in new string[] { "Restart", "restart", "Shut down", "shutdown" }) acts += a;
        for (int i = 0; i < acts.length; i += 2) {
            var b = new Gtk.Button.with_label (acts[i]);
            b.add_css_class ("flat");
            ((Gtk.Label) b.child).xalign = 0;
            var what = acts[i + 1];
            b.clicked.connect (() => {
                power_pop.popdown ();
                this.close ();
                if (what == "sleep") desk.suspend ();
                else if (what == "switchuser") desk.switch_user ();
                else desk.session_action (what);
            });
            power_box.append (b);
        }
        power_pop.child = power_box;
        power.popover = power_pop;
        foot.append (power);
        return foot;
    }

    /// Right click or the menu key opens actions for programs, files and folders.
    public static bool menu_key (uint key, Gdk.ModifierType mods) {
        return key == Gdk.Key.Menu || (key == Gdk.Key.F10 && (mods & Gdk.ModifierType.SHIFT_MASK) != 0);
    }

    private void wire (Gtk.ListBox lb) {
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            if (!menu_key (key, mods)) return false;
            var row = lb.get_focus_child () as Gtk.ListBoxRow;
            if (row == null || !row.has_focus) return false;
            var it = row.get_data<StartItem> ("item");
            if (it == null || (it.app == null && !it.is_path)) return false;
            item_menu (it, row);
            return true;
        });
        lb.add_controller (keys);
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
            if (it == null || (it.app == null && !it.is_path)) return;
            menu_click.set_state (Gtk.EventSequenceState.CLAIMED);
            item_menu (it, row);
        });
        lb.add_controller (menu_click);
        on_hold (lb, (x, y) => {
            var row = lb.get_row_at_y ((int) y);
            var it = row != null ? row.get_data<StartItem> ("item") : null;
            if (it != null && (it.app != null || it.is_path)) item_menu (it, row);
        });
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

    /// The screen it opens on (logical pixels, the taskbar left out): Start fills it in full screen, else it's the size
    /// you last dragged it to (884 × 600 at first on a screen 1200 wide or more, 750 × 600 below), within the screen.
    public void fit (int width, int height) {
        screen_w = int.max (360, width);
        screen_h = int.max (380, height);
        syncing = true;
        show_recent.active = desk.settings.get_bool ("StartShowRecent", true);
        full.active = desk.settings.get_bool ("StartFullScreen", false);
        syncing = false;
        full.visible = !desk.tablet.on;         // it fills the screen in tablet mode whatever was chosen
        if (full.active || desk.tablet.on) { size_to (screen_w, screen_h); return; }
        size_to (desk.settings.get_int ("StartWidth", screen_w >= 1200 ? 884 : 750), desk.settings.get_int ("StartHeight", 600));
    }

    private void size_to (int w, int h) {
        cur_w = int.min (screen_w, int.max (360, w));
        cur_h = int.min (screen_h, int.max (380, h));
        set_size_request (cur_w, cur_h);
        wide = cur_w >= 640;                  // as the C# shell: the rail from 640 wide
        shortcut.visible = wide && search.text == "";
        search.placeholder_text = cur_w < 500 ? "Search" : "Search apps, files, settings and the web";
        if (cur_w < 440) add_css_class ("compact");
        else remove_css_class ("compact");
        show_recent.visible = cur_w >= 600;
        show_recent.tooltip_text = show_recent.active ? "Hide Recent" : "Show Recent";
        side.visible = show_recent.visible && show_recent.active;
        board_head.visible = !side.visible;
        board.unit = desk.tablet.on || (full.active && cur_w >= 1400) ? 52 : 44;
        board.relayout (board_width ());
        show_rail ();
    }

    /// The room the tiles have: Start less its margins and Recent's column.
    private int board_width () {
        int w = cur_w - 40;
        if (side.visible) w -= SIDE + SIDE_GAP;
        return w;
    }

    /// Start was opened: everything read again (programs may have been installed), Home, the keyboard in the search.
    public void opened () {
        build ();
        category = HOME;
        // Never fade in from a previous search when Start reopens.
        pages.transition_type = Gtk.StackTransitionType.NONE;
        if (search.text != "") search.text = "";
        refilter ();
        pages.transition_duration = 120;
        if (!desk.settings.reduce_motion) pages.transition_type = Gtk.StackTransitionType.CROSSFADE;
        desk.files.warm ();
        search.grab_focus ();
        board.refresh (board_width ());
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
        show_recent.sensitive = q == "" && category == HOME;
        foreach (var it in items) it.top = false;
        show_rail ();

        if (q == "" && category == HOME) {
            fill_home ();
            pages.visible_child_name = "home";
            return;
        }

        StartItem[] show = {};
        if (q != "") {
            // a sum first, then our apps and Settings' pages, then the Linux programs, then files and the web: what
            // we make comes before anything else that matches, whichever part All apps shows
            string answer;
            if (Session.Search.calculate (q, out answer))
                show += from_hit (new Session.Hit ("calc", "= " + answer, "Calculator · press Enter to copy", answer));
            var found = new GenericArray<StartItem> ();
            foreach (var it in items) {
                it.score = Session.Search.score (it.app, q);
                if (it.score > 0) found.add (it);
            }
            found.sort_with_data ((a, b) => Session.Search.order (a.app, a.score, b.app, b.score));
            var data = found.data;
            bool any = false;
            foreach (var it in data) if (!it.on_linux) {
                if (!any) { show += header ("Our apps"); any = true; }
                show += it;
            }
            var settings_hits = Session.Search.settings (q);
            if (settings_hits.length > 0) {
                show += header ("Settings");
                foreach (var h in settings_hits) show += from_hit (h);
            }
            any = false;
            foreach (var it in data) if (it.on_linux) {
                if (!any) { show += header ("Linux apps"); any = true; }
                show += it;
            }
            StartItem[] rest = {};
            if (found.length == 0 && !child_account ())
                rest += from_hit (new Session.Hit ("software", "Find “%s” in Software".printf (q), "Apps you can install", q));
            foreach (var h in desk.files.find (q)) rest += from_hit (h);
            if (!child_account ()) rest += from_hit (Session.Search.web (q));
            if (rest.length > 0) {
                show += header ("Files and the web");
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

    /// Home: the programs used lately that aren't pinned, the files opened lately (the tiles fill themselves).
    private void fill_home () {
        var tiles = desk.start_tiles ();
        StartItem[] entries = {};
        var pins = desk.settings.get_strv ("StartPinnedFiles");
        foreach (var path in pins) {
            if (!Path.is_absolute (path) || !FileUtils.test (path, FileTest.EXISTS)) continue;
            var kind = FileUtils.test (path, FileTest.IS_DIR) ? "folder" : "file";
            entries += from_hit (new Session.Hit (kind, Path.get_basename (path), "Pinned", path));
        }
        int apps = 0;
        foreach (var k in desk.settings.recent_apps) {
            if (apps >= MAX_RECENT) break;
            var it = by_key (k);
            if (it == null || tiles.has (it.key) || tiles.has (k) || it in entries) continue;
            entries += it;
            apps++;
        }
        int files = 0;
        var now = new DateTime.now_utc ().to_unix ();
        foreach (var f in recent_files_list (MAX_RECENT + pins.length)) {
            if (f.path in pins) continue;
            entries += from_hit (new Session.Hit (f.folder ? "folder" : "file", f.name,
                                                  Session.Recent.ago (f.when, now), f.path));
            if (++files == MAX_RECENT) break;
        }
        Gtk.Widget? child;
        while ((child = recent.get_first_child ()) != null) recent.remove (child);
        foreach (var it in entries) recent.append (row_for (it, true));
        recent.unselect_all ();
        recent_well.visible = entries.length == 0;
    }

    /// GTK's list of files opened lately (every program adds to it): the newest that are still there.
    public static Session.RecentFile[] recent_files_list (int max) {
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
            if (r.length >= max) break;
            if (!FileUtils.test (f.path, FileTest.EXISTS)) continue;
            f.folder = FileUtils.test (f.path, FileTest.IS_DIR);
            r += f;
        }
        return r;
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

    /// Down from the search box: the first tile on Home (or Recent, without tiles), else the list.
    private void focus_first () {
        if (pages.visible_child_name == "home") {
            if (!board.focus_first () && side.visible) focus_recent (0);
            return;
        }
        int i = first_index ();
        if (i < 0) return;
        var row = list.get_row_at_index (i);
        list.select_row (row);
        row.grab_focus ();
    }

    private bool focus_recent (int index) {
        var row = recent.get_row_at_index (index) ?? recent.get_last_child () as Gtk.ListBoxRow;
        if (row == null) return false;
        recent.select_row (row);
        return row.grab_focus ();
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
        var pic = icon_for (it, small ? 32 : 36);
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
        if (it.subtitle != "") text.append (s);
        card.append (text);
        if (it.top) {
            var cap = new Gtk.Label ("Enter");
            cap.add_css_class ("keycap");
            cap.valign = Gtk.Align.CENTER;
            card.append (cap);
        }
        row.child = card;
        if (it.is_path) row.tooltip_text = it.hit.target;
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

    private void add_to_desktop (Session.App app) {
        var folder = Environment.get_user_special_dir (UserDirectory.DESKTOP) ?? Path.build_filename (Environment.get_home_dir (), "Desktop");
        try {
            DirUtils.create_with_parents (folder, 0755);
            // already there (by its file's name): nothing to add
            if (FileUtils.test (Path.build_filename (folder, Path.get_basename (app.path)), FileTest.EXISTS)) return;
            var to = Session.FileOps.copy_into (app.path, folder);
            // marked as one to run, as file managers ask of a .desktop file on the desktop
            FileUtils.chmod (to, 0755);
        } catch (Error e) { desk.say ("Desktop", "Desktop", "“%s” couldn't be added to the desktop: %s".printf (app.name, e.message)); }
    }

    /// The same menu for a right click and Shift+F10, in Recent and search results.
    private void item_menu (StartItem it, Gtk.ListBoxRow at) {
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (at);
        // Keep a file's full-path tooltip from obscuring its menu.
        if (it.is_path) at.has_tooltip = false;
        pop.closed.connect (() => Idle.add (() => {
            if (it.is_path) at.has_tooltip = true;
            pop.unparent ();
            return Source.REMOVE;
        }));
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var open = new Gtk.Button.with_label ("Open");
        open.clicked.connect (() => { pop.popdown (); launch (it); });
        box.append (open);
        if (it.is_path) {
            var path = it.hit.target;
            bool pinned = path in desk.settings.get_strv ("StartPinnedFiles");
            var pin = new Gtk.Button.with_label (pinned ? "Unpin from Recent" : "Pin to Recent");
            pin.clicked.connect (() => {
                int index = at.get_index ();
                pop.popdown ();
                var before = desk.settings.get_strv ("StartPinnedFiles");
                desk.settings.set_strv ("StartPinnedFiles", Session.Recent.toggle_pin (before, path));
                try { desk.settings.save (); }
                catch (Error e) {
                    desk.settings.set_strv ("StartPinnedFiles", before);
                    desk.say ("Start", "Start", "Could not save Recent: " + e.message);
                    return;
                }
                if (pages.visible_child_name == "home") Idle.add (() => {
                    fill_home ();
                    if (!focus_recent (pinned ? index : 0)) search.grab_focus ();
                    return Source.REMOVE;
                });
            });
            box.append (pin);
        } else {
            var start_pin = new Gtk.Button.with_label (desk.is_start_pinned (it.key) ? "Unpin from Start" : "Pin to Start");
            var bar_pin = new Gtk.Button.with_label (desk.is_taskbar_pinned (it.app.id) ? "Unpin from taskbar" : "Pin to taskbar");
            var on_desktop = new Gtk.Button.with_label ("Add to desktop");
            box.append (start_pin);
            box.append (bar_pin);
            box.append (on_desktop);
            start_pin.clicked.connect (() => {
                pop.popdown ();
                desk.toggle_start_pin (it.key);
                if (category == HOME && search.text == "") { refilter (); board.refresh (board_width ()); }
            });
            bar_pin.clicked.connect (() => { pop.popdown (); desk.toggle_taskbar_pin (it.app.id); });
            on_desktop.clicked.connect (() => { pop.popdown (); add_to_desktop (it.app); });
        }
        for (var b = box.get_first_child (); b != null; b = b.get_next_sibling ()) {
            b.add_css_class ("flat");
            ((Gtk.Label) ((Gtk.Button) b).child).xalign = 0;
        }
        pop.child = box;
        pop.popup ();
    }
}

}
