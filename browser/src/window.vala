// SPDX-License-Identifier: GPL-3.0-or-later
// A browser window: one pane of the desktop's glass (DESIGN.md, "An app's window") with the toolbar and the rack of tabs
// and bookmarks on it, and the page on the sheet set into it.
namespace Online {

public class BrowserWindow : Gtk.ApplicationWindow {
    public unowned App app { get; private set; }
    public bool private_window { get; private set; }
    /// Whose sign-ins these are (rooms.vala); null in an ordinary window and in a private one.
    public Room? room { get; private set; }
    public bool ordinary { get { return !private_window && room == null; } }
    public WebKit.NetworkSession session { get; private set; }
    public Permissions permissions { get; private set; }
    public Gtk.Notebook tabs = new Gtk.Notebook ();
    public Gtk.Entry address { get { return tuner.address; } }
    public Rack rack = new Rack ();
    public TabMenu tab_menu;
    /// The rack's place beside the page. As wide as the rack, but for when that is open for the pointer.
    private Gtk.Box slot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.SizeGroup as_wide = new Gtk.SizeGroup (Gtk.SizeGroupMode.HORIZONTAL);
    public Gtk.SearchEntry find_entry = new Gtk.SearchEntry ();
    public Gtk.Box bookmarks = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    public Tab? current { get { return tabs.get_nth_page (tabs.get_current_page ()) as Tab; } }

    /// Under this wide the rack is folded whatever was chosen.
    private const int NARROW = 640;
    /// Under this wide a page's panel goes under it.
    private const int TIGHT = 900;
    private bool tight;
    private bool narrow;
    private Tuner tuner = new Tuner ();
    public Finds finds;
    public DialTabs dial_tabs;
    public OfferList offer_list;
    public Dial dial { get { return tuner.dial; } }
    private Gtk.Button new_tab;
    private Gtk.Label badge = Crimson.badge ("");
    private Gtk.Box toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Button back;
    private Gtk.Button forward;
    private Gtk.Button reload;
    private bool stops;                         // Reload is Stop while a page loads
    public Ext.Tray extensions;
    private Gtk.MenuButton downloads = new Gtk.MenuButton ();
    private Gtk.MenuButton menu = new Gtk.MenuButton ();
    private Gtk.ScrolledWindow bookmarks_bar = new Gtk.ScrolledWindow ();
    private Gtk.Box find_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Label find_count = Crimson.muted ("");
    /// Typing in the address bar: the page's address stays out of it.
    private bool editing;
    private bool closing;
    /// The addresses of closed tabs, for Ctrl+Shift+T.
    private GenericArray<string> closed = new GenericArray<string> ();

    private const ActionEntry[] ACTIONS = {
        { "new-tab", act_new_tab }, { "close-tab", act_close_tab }, { "reopen-tab", act_reopen_tab },
        { "focus-address", act_focus_address }, { "reload", act_reload }, { "reload-hard", act_reload_hard },
        { "back", act_back }, { "forward", act_forward }, { "home", act_home }, { "open", act_open, "s" }, { "nothing", act_nothing },
        { "find", act_find }, { "find-next", act_find_next }, { "find-prev", act_find_prev },
        { "zoom-in", act_zoom_in }, { "zoom-out", act_zoom_out }, { "zoom-reset", act_zoom_reset },
        { "print", act_print }, { "inspector", act_inspector }, { "reader", act_reader }, { "save-pdf", act_save_pdf },
        { "bookmark", act_bookmark }, { "pin", null, null, "false", act_pin }, { "store", act_store }, { "keep", act_keep }, { "library", act_library }, { "new-shelf", act_new_shelf }, { "open-shelf", act_open_shelf }, { "new-site", act_new_site }, { "open-site", act_open_site }, { "check-hub", act_check_hub }, { "dial", act_dial }, { "room", act_room, "s" }, { "new-room", act_new_room }, { "edit-room", act_edit_room }, { "remove-room", act_remove_room }, { "pass-on", act_pass_on }, { "explain", act_explain }, { "passwords", act_passwords }, { "import", act_import }, { "addresses", act_addresses }, { "next-tab", act_next_tab }, { "prev-tab", act_prev_tab },
        { "select-tab", act_select_tab, "i" }, { "preset", act_preset, "i" }, { "fold-tabs", act_fold_tabs },
        { "move-tab-back", act_move_back }, { "move-tab-on", act_move_on }, { "fullscreen", act_fullscreen }, { "downloads", act_downloads }, { "extensions", act_extensions },
        { "block-site", null, null, "true", act_block_site }
    };

    public BrowserWindow (App app, bool private_window, Room? room = null) {
        Object (application: app, title: "Crimson Online", icon_name: "web-browser");
        this.app = app;
        this.private_window = private_window;
        this.room = room;
        set_default_size (1200, 820);
        Crimson.glass_window (this);
        add_css_class ("online-window");
        permissions = new Permissions (app.store, private_window);
        if (private_window) {
            add_css_class ("private");
            session = new WebKit.NetworkSession.ephemeral ();
            session.set_itp_enabled (true);         // off in a new session, private ones too
            app.downloads.follow (session);
        } else session = room != null ? app.rooms.session (room) : app.session;
        add_action_entries (ACTIONS, this);

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        build_toolbar ();
        page.append (toolbar);
        if (!Playback.media_ok ()) page.append (media_notice ());
        bookmarks_bar.set_policy (Gtk.PolicyType.EXTERNAL, Gtk.PolicyType.NEVER);
        bookmarks_bar.child = bookmarks;
        bookmarks_bar.add_css_class ("bookmarks-bar");
        Crimson.on_glass (bookmarks_bar);
        page.append (bookmarks_bar);
        build_find ();
        page.append (find_bar);
        tabs.scrollable = true;
        tabs.show_border = false;
        tabs.vexpand = true;
        Crimson.on_glass (tabs.get_first_child ());         // the row of tabs. The pages are sheets, with the theme's own colours
        tabs.switch_page.connect ((p, n) => {
            if (!closing) ((Tab) p).load_if_waiting ();
            ((Tab) p).draw_back (rack.drawn, rack.reach);
            Idle.add (() => {                       // the window can close first
                if (closing) return Source.REMOVE;
                update ();
                if (current != null) { rack.reveal (current); this.app.extensions.tab_event (current, "activated"); }
                return Source.REMOVE;
            });
            find_bar.visible = false;
        });
        tabs.page_added.connect (() => rack.follow (tabs));
        tabs.page_removed.connect (removed);
        tabs.page_reordered.connect ((p, n) => { rack.follow (tabs); if (!this.private_window) this.app.session_changed (); });
        tabs.hexpand = true;
        var work = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        work.append (slot);
        work.append (tabs);
        var over = new Gtk.Overlay ();
        over.child = work;
        rack.halign = Gtk.Align.START;
        over.add_overlay (rack);
        as_wide.add_widget (slot);
        as_wide.add_widget (rack);
        page.append (over);
        tab_menu = new TabMenu (this, page);
        rack.busy = () => tab_menu.up;
        rack.peeked.connect (lay_out);
        rack.slid.connect (() => { if (current != null) current.draw_back (rack.drawn, rack.reach); });
        var menu_key = new Gtk.EventControllerKey ();         // a tab across the top has the keyboard through the notebook
        menu_key.key_pressed.connect ((key, code, mods) => {
            if (current == null || !tabs.is_focus () || !TabMenu.asks (key, mods)) return false;
            current.ask_menu (current.head, -1, -1);
            return true;
        });
        tabs.add_controller (menu_key);
        child = page;

        // extensions' keys, before the page has them: some pages take every key there is
        var others = new Gtk.EventControllerKey ();
        others.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        others.key_pressed.connect ((c, key, code, mods) => {
            if ((mods & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) == 0 && (key < Gdk.Key.F1 || key > Gdk.Key.F12)) return false;
            var event = c.get_current_event ();
            return event != null && !closing && this.app.extensions.pressed (this, event);
        });
        ((Gtk.Widget) this).add_controller (others);

        notify["is-active"].connect (() => { if (is_active && !closing) this.app.activated (this); });
        notify["fullscreened"].connect (lay_out);
        close_request.connect (closing_down);
        rebuild_menu ();
        rebuild_bookmarks ();
    }

    // ── building it ──

    private static Gtk.Button nav_key (Crimson.KeyFace.Sign sign, string name, string key, string? action) {
        var b = Crimson.nav_key (sign, name, key);
        b.action_name = action;
        return b;
    }

    private void build_toolbar () {
        toolbar.add_css_class ("online-toolbar");
        Crimson.on_glass (toolbar);
        back = nav_key (Crimson.KeyFace.Sign.BACK, "Back", "Alt+Left", "win.back");
        forward = nav_key (Crimson.KeyFace.Sign.FORWARD, "Forward", "Alt+Right", "win.forward");
        reload = nav_key (Crimson.KeyFace.Sign.RELOAD, "Reload", "Ctrl+R", null);
        reload.clicked.connect (() => {
            var t = current;
            if (t == null) return;
            if (t.view.is_loading) t.view.stop_loading (); else t.view.reload ();
        });
        toolbar.append (new Crimson.NavPlate (back, forward));
        toolbar.append (reload);
        toolbar.append (nav_key (Crimson.KeyFace.Sign.HOME, "Home", "Alt+Home", "win.home"));
        badge.margin_start = 6;                     // in words too: colour alone wouldn't say it
        badge.ellipsize = Pango.EllipsizeMode.END;
        badge.max_width_chars = 14;
        badge.visible = !ordinary;
        toolbar.append (badge);
        if (private_window) badge.label = "PRIVATE"; else show_room ();

        address.placeholder_text = private_window ? "Search privately or type an address" : "Search the web or type an address";
        address.activate.connect (() => {
            finds.popdown ();
            var to = url_from_input (address.text, app.store.search_template ());
            if (to == null) return;
            editing = false;
            var t = current ?? add_tab (null, true);
            t.load (to);
            t.view.grab_focus ();
        });
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => {
            editing = true;
            Idle.add (() => { if (editing) address.select_region (0, -1); return Source.REMOVE; });
        });
        focus.leave.connect (() => { editing = false; finds.popdown (); if (!closing) show_address (); });
        address.add_controller (focus);
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((key, code, mods) => {
            if (finds.key (key)) {
                address.update_property (Gtk.AccessibleProperty.DESCRIPTION, finds.said, -1);
                return true;
            }
            if (key != Gdk.Key.Escape) return false;
            finds.popdown ();
            editing = false;
            show_address ();
            if (current != null) current.view.grab_focus ();
            return true;
        });
        address.add_controller (keys);
        finds = new Finds (app, private_window, tuner);
        address.changed.connect (() => { if (editing) finds.look (address.text); });
        finds.chosen.connect ((to) => {
            editing = false;
            var t = current ?? add_tab (null, true);
            t.load (to);
            t.view.grab_focus ();
        });
        build_dial ();
        offer_list = new OfferList (this);
        tuner.offers.popover = offer_list;
        toolbar.append (tuner);

        new_tab = nav_key (Crimson.KeyFace.Sign.PLUS, "New tab", "Ctrl+T", "win.new-tab");
        toolbar.append (new_tab);
        menu.notify["active"].connect (() => { if (menu.active) look_at_site.begin (); });
        extensions = new Ext.Tray (this);
        toolbar.append (extensions);
        Crimson.nav_menu (downloads, Crimson.KeyFace.Sign.DOWNLOAD, "Downloads", "Ctrl+J");
        downloads.popover = app.downloads.popover ();
        downloads.visible = app.downloads.count > 0;
        toolbar.append (downloads);
        Crimson.nav_menu (menu, Crimson.KeyFace.Sign.MENU, "Menu");
        menu.primary = true;                        // F10 opens it
        toolbar.append (menu);
    }

    // ── turning back the dial (dial.vala) ──

    private void build_dial () {
        dial.record = app.dial;
        dial_tabs = new DialTabs (dial, tuner);
        if (!ordinary) { dial.visible = false; return; }          // a private window's tabs aren't remembered, and a room has its own
        dial.wanted.connect (turn_back);
        app.dial.shifted.connect (dial_shifted);
        dial.turned.connect (() => { show_moment (); say (dial.chosen < 0 ? dial_tabs.words : dial.said ()); });      // Orca doesn't read a dial's value by itself
        dial.left.connect (() => leave_dial (true));
        dial.enter_list.connect (dial_tabs.focus_list);
        dial.open_all.connect (reopen_all);
        dial_tabs.left.connect (() => leave_dial (true));
        dial_tabs.back_to_dial.connect (() => dial.grab_focus ());
        dial_tabs.open_all.connect (reopen_all);
        dial_tabs.open_one.connect ((url, behind) => {
            if (behind) { add_tab (url, false); show_moment (); return; }
            leave_dial (false);
            Tab? there = null;
            app.each_tab ((t) => { if (t.in_ordinary && t.to_reopen () == url && (there == null || t.get_root () == this)) there = t; });
            if (there == null) { add_tab (url, true); return; }
            there.come_forward ();
            ((Gtk.Window) there.get_root ()).present ();
        });
        tuner.unmap.connect (() => leave_dial (false));
        notify["focus-widget"].connect (() => {
            if (!dial.on) return;
            Idle.add (() => {               // it's between two of the panel's own parts for a moment
                var f = closing ? null : get_focus ();
                if (dial.on && f != null && f != dial && !f.is_ancestor (dial_tabs)) leave_dial (false);
                return Source.REMOVE;
            });
        });
    }

    private void turn_back () {
        if (dial.on || !ordinary || fullscreened) return;
        finds.popdown ();
        app.dial_note ();
        app.dial.refresh (App.time_now ());
        tuner.show_dial (true);
        dial.come_on (App.time_now (), App.desktop_has ("Clock24h"));
        dial.grab_focus ();
    }

    private void dial_shifted () { leave_dial (true); }

    private void show_moment () {
        tuner.show_time ();
        var open = new GenericSet<string> (str_hash, str_equal);
        app.each_tab ((t) => { if (t.in_ordinary) open.add (t.to_reopen ()); });
        dial_tabs.show_moment (open, app.store.settings ().save_history);
    }

    private void leave_dial (bool to_page) {
        if (!dial.on) return;
        dial.go_off ();
        dial_tabs.popdown ();
        tuner.show_dial (false);
        if (to_page && current != null) current.view.grab_focus ();
    }

    /// As they were, in a window of their own: the tabs open now stay as they are.
    private void reopen_all () {
        if (dial.chosen < 0) return;
        var pages = app.dial.moments[dial.chosen].pages;
        leave_dial (false);
        var w = app.open_window (false);
        for (int i = 0; i < pages.length; i++) w.add_tab (pages[i].url, i == 0);
        w.present ();
    }

    private Gtk.Widget media_notice () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("media-notice");
        Crimson.on_glass (bar);
        var words = new Gtk.Label (Playback.MEDIA_HINT);
        words.wrap = true;
        words.selectable = true;
        words.xalign = 0;
        words.hexpand = true;
        var shut = Crimson.icon_key ("window-close-symbolic", "Dismiss");
        shut.add_css_class ("mini");
        shut.clicked.connect ((b) => { b.get_parent ().visible = false; });
        bar.append (words);
        bar.append (shut);
        return bar;
    }

    private void build_find () {
        find_bar.add_css_class ("find-bar");
        Crimson.on_glass (find_bar);
        find_bar.halign = Gtk.Align.CENTER;
        find_bar.visible = false;
        find_entry.width_request = 160;
        find_entry.max_width_chars = 32;
        find_entry.placeholder_text = "Find in this page";
        find_entry.update_property (Gtk.AccessibleProperty.LABEL, "Find in this page", -1);
        find_entry.search_changed.connect (find_changed);
        find_entry.activate.connect (() => step (true));
        find_entry.stop_search.connect (find_close);
        find_bar.append (find_entry);
        var steps = new Crimson.KeyTray ();
        steps.add_css_class ("small");
        steps.append (Crimson.icon_key ("go-up-symbolic", "Previous match", "Ctrl+Shift+G"));
        steps.append (Crimson.icon_key ("go-down-symbolic", "Next match", "Ctrl+G"));
        ((Gtk.Button) steps.get_first_child ()).action_name = "win.find-prev";
        ((Gtk.Button) steps.get_last_child ()).action_name = "win.find-next";
        find_count.width_chars = 11;
        find_count.add_css_class ("find-count");
        find_count.visible = false;                 // no gap in the tray before there's anything to count
        find_count.notify["label"].connect (() => { find_count.visible = find_count.label != ""; });
        steps.append (find_count);
        var shut = Crimson.icon_key ("window-close-symbolic", "Close", "Esc");
        shut.clicked.connect (find_close);
        steps.append (shut);
        find_bar.append (steps);
        find_bar.notify["visible"].connect (() => {
            if (find_bar.visible) return;
            for (int i = 0; i < tabs.get_n_pages (); i++) ((Tab) tabs.get_nth_page (i)).view.get_find_controller ().search_finish ();
        });
    }

    // ── the controls follow the tab in front ──

    public void update () {
        var t = current;
        bool loading = t != null && t.view.is_loading;
        ((SimpleAction) lookup_action ("back")).set_enabled (t != null && t.view.can_go_back ());
        ((SimpleAction) lookup_action ("forward")).set_enabled (t != null && t.view.can_go_forward ());
        if (stops != loading) {
            stops = loading;
            ((Crimson.KeyFace) reload.child).show_sign (loading ? Crimson.KeyFace.Sign.STOP : Crimson.KeyFace.Sign.RELOAD);
            Crimson.label_key (reload, loading ? "Stop" : "Reload", loading ? null : "Ctrl+R");
        }
        tuner.show_load (loading, loading ? t.view.estimated_load_progress : 0, t == null || t.address () == "");
        show_address ();
        show_star ();
        show_security ();
        extensions.show_state ();
        update_title ();
        var site = (SimpleAction) lookup_action ("block-site");
        var name = host (t != null ? t.view.uri : null);
        // not from a private window: the choice is saved with the site's name
        site.set_enabled (name != "" && !private_window && app.store.settings ().block_trackers);
        site.set_state (name == "" || app.store.site_blocking (name));
        var pin = (SimpleAction) lookup_action ("pin");
        pin.set_enabled (current != null && current.address () != "");
        pin.set_state (current != null && app.store.is_pinned (current.address ()));
        lay_out ();
    }

    private void show_address () { if (!editing) address.text = current != null ? current.address () : ""; }

    private void show_star () {
        bool on = current != null && app.store.is_bookmarked (current.address ());
        tuner.show_star (on);
        var kept = current != null && current.address () != "" ? app.library.shelf.of (current.address ()) : null;
        bool can = current != null && current.can_keep;
        bool offer = current != null && current.can_offer && Offers.any ();
        tuner.show_offers (offer, offer && current.has_feed);
        ((SimpleAction) lookup_action ("pass-on")).set_enabled (offer);
        ((SimpleAction) lookup_action ("explain")).set_enabled (current != null && current.can_explain);
        tuner.show_kept (kept != null ? kept.day : null, can, current != null && current.keeping);
        ((SimpleAction) lookup_action ("keep")).set_enabled (can && !current.keeping);
        ((SimpleAction) lookup_action ("bookmark")).set_enabled (current != null && current.address () != "");
    }

    private void show_security () {
        string icon = "system-search-symbolic";       // the field searches too
        string? tip = null;
        // nothing is known about a connection until the page starts to arrive
        var at = current != null && current.arrived ? current.view.uri ?? "" : "";
        if (current != null && current.copy != null) {
            icon = "folder-documents-symbolic";
            tip = "Your copy, from the Library";
        } else if (current != null && current.guest != null) {
            icon = "application-x-addon-symbolic";
            tip = "A page of the extension %s".printf (current.guest.name);
        } else if (current != null && current.site != null) {
            icon = "folder-documents-symbolic";
            tip = "A signed site, from the file on this computer. " + app.sites.hand (current.site);
        } else if (HubFolder.has (at)) {
            icon = "folder-documents-symbolic";
            tip = "The intranet's hub, signed by the committee and kept on this computer";
        } else if (at.has_prefix ("https://")) {
            bool good = current.encrypted;
            icon = good ? "channel-secure-symbolic" : "channel-insecure-symbolic";
            tip = good ? "Secure connection" : "This site's certificate has a problem";
        } else if (at.has_prefix ("http://")) {
            icon = "channel-insecure-symbolic";
            tip = "Not secure: the connection isn't encrypted";
        }
        tuner.show_security (icon, tip);
    }

    public void update_title () {
        var name = current != null ? current.view.title ?? "" : "";
        // (not all in one: Vala frees a text twice when one choice is inside another)
        var whose = private_window ? "Private" : "";
        if (room != null) whose = room.name;
        if (whose != "") whose += " — ";
        title = (name != "" ? name + " — " : "") + whose + "Crimson Online";
    }

    /// The room's name and its colour, now and when they're changed.
    public void show_room () {
        if (room == null) return;
        foreach (unowned string c in RoomList.COLOURS) remove_css_class (Rooms.style (c));
        add_css_class (Rooms.style (room.colour));
        badge.label = room.name.up ();
        badge.width_chars = int.min (badge.label.char_count (), 10);        // (or a short name is cut too)
        badge.tooltip_text = "The room “%s”. It has its own sign-ins.".printf (room.name);
        update_title ();
    }

    /// Full screen (F11, or a page's video) is the page alone.
    private void lay_out () {
        bool bare = fullscreened;
        toolbar.visible = !bare;
        unowned var s = app.store.settings ();
        bool top = s.tabs_on_top, marks = s.show_bookmarks_bar && bookmarks.get_first_child () != null;
        new_tab.visible = top;
        bookmarks_bar.visible = !bare && top && marks;
        tabs.show_tabs = !bare && top && tabs.get_n_pages () > 1;
        rack.visible = slot.visible = !bare && !top;
        bool folded = narrow || s.fold_tabs;
        rack.can_peek = folded && s.peek_tabs && rack.visible;
        if (rack.peeking != (slot.width_request >= 0)) {
            // the page keeps its place and its width; only its sheet's edge moves
            if (rack.peeking) { slot.width_request = rack.shut_width; as_wide.remove_widget (rack); }
            else { slot.width_request = -1; as_wide.add_widget (rack); }
        }
        // a new tab's page has the bookmarks on it already
        for (int i = 0; i < tabs.get_n_pages (); i++) {
            var t = (Tab) tabs.get_nth_page (i);
            if (t == current) t.head.add_css_class ("on"); else t.head.remove_css_class ("on");
        }
        rack.show_as (current, folded && !rack.peeking, !narrow, marks && current != null && current.address () != "");
        for (int i = 0; i < tabs.get_n_pages (); i++) {
            var t = (Tab) tabs.get_nth_page (i);
            Crimson.sheet_place (t.sheet, bare ? "bare" : top ? "under-bar" : "under-bar beside");
            t.stack (tight);
        }
        extensions.show_most (narrow ? 0 : tight ? 2 : 5);          // the address needs the room more
    }

    protected override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        if (closing || narrow == (width < NARROW) && tight == (width < TIGHT)) return;
        narrow = width < NARROW;
        tight = width < TIGHT;
        Idle.add (() => { if (!closing) lay_out (); return Source.REMOVE; });       // not while it's being laid out
    }

    // ── tabs ──

    /// Append in saved order. Only restored background web pages wait for selection.
    public void restore_tabs (string[] urls) {
        foreach (unowned string url in urls) insert_tab (url, current == null, true);
    }

    /// With `of`, one of that extension's own pages, and `path` is which.
    public Tab add_tab (string? to, bool front, WebKit.WebView? from = null, Ext.Extension? of = null, string path = "") {
        return insert_tab (to, front, false, from, of, path);
    }

    private Tab insert_tab (string? to, bool front, bool restoring, WebKit.WebView? from = null, Ext.Extension? of = null, string path = "") {
        var t = new Tab (this, from, of, path);
        if (front) leave_dial (false);
        int at = tabs.insert_page (t, t.head, !restoring && (from != null || !front) ? tabs.get_current_page () + 1 : -1);
        tabs.set_tab_reorderable (t, true);
        if (restoring && !front && to != null && (to.has_prefix ("https://") || to.has_prefix ("http://")))
            t.wait_for_selection (to);
        app.extensions.tab_event (t, "created");
        if (front) tabs.set_current_page (at);
        if (to != null && t.waiting_for == null) t.load (to);
        if (front) { if (of == null && (to == null || to == START_URL)) address.grab_focus (); else t.view.grab_focus (); }
        update ();
        return t;
    }

    public void bring (Tab t) {
        tabs.set_current_page (tabs.page_num (t));
        t.view.grab_focus ();
    }

    public bool move_tab (Tab t, Tab place) {
        int to = tabs.page_num (place);
        if (to < 0 || tabs.page_num (t) < 0) return false;
        tabs.reorder_child (t, to);
        return true;
    }

    public void close_tab (Tab t) {
        int i = tabs.page_num (t);
        if (i >= 0) tabs.remove_page (i);
    }

    /// The same page again, beside it.
    public Tab add_tab_after (Tab t) {
        return add_tab_beside (t, t.to_reopen ());
    }

    public Tab add_tab_beside (Tab t, string to) {
        var n = add_tab (to, true);
        tabs.reorder_child (n, tabs.page_num (t) + 1);
        return n;
    }

    /// Every tab from the place `first` on but `keep`, which comes forward if the one in front goes.
    public void close_others (Tab keep, int first) {
        if (tabs.page_num (current) >= first) bring (keep);
        for (int i = tabs.get_n_pages () - 1; i >= first; i--) if (tabs.get_nth_page (i) != keep) tabs.remove_page (i);
    }

    private void removed (Gtk.Widget page, uint n) {
        if (closing) return;
        var t = (Tab) page;
        t.let_go ();
        app.extensions.tab_event (t, "removed");
        rack.follow (tabs);
        if (!private_window && t.address () != "") closed.add (t.to_reopen ());
        if (tabs.get_n_pages () == 0) { close (); return; }
        update ();
        if (!private_window) app.session_changed ();
    }

    private bool closing_down () {
        app.window_closing (this);
        closing = true;
        extensions.shut ();
        finds.unparent ();
        dial_tabs.unparent ();
        tab_menu.shut ();
        rack.busy = null;
        for (int i = 0; i < tabs.get_n_pages (); i++) {
            ((Tab) tabs.get_nth_page (i)).let_go ();
        }
        return false;
    }

    // ── bookmarks and the menu ──

    private const int MOST_MARKS = 60;

    public void rebuild_bookmarks () {
        Gtk.Widget? old;
        while ((old = bookmarks.get_first_child ()) != null) bookmarks.remove (old);
        while ((old = rack.marks.get_first_child ()) != null) rack.marks.remove (old);
        var list = app.store.bookmarks ();
        // another browser can bring in thousands: the rest are on the home page, and found by typing
        for (int i = 0; i < int.min (list.length, MOST_MARKS); i++) {
            bookmarks.append (bookmark (list[i].title, list[i].url, false));
            rack.marks.append (bookmark (list[i].title, list[i].url, true));
        }
        lay_out ();
        show_star ();
    }

    private Gtk.Button bookmark (string title, string to, bool in_rack) {
        var words = new Gtk.Label (title != "" ? title : to);
        words.xalign = in_rack ? 0 : 0.5f;
        // a long one is cut short; the bar scrolls sooner than squeezing them all to nothing
        if (in_rack) {
            words.ellipsize = Pango.EllipsizeMode.END;
            words.max_width_chars = 6;          // it has the rack's width
        } else if (words.label.char_count () > 22) {
            words.ellipsize = Pango.EllipsizeMode.END;
            words.width_chars = 22;
            words.max_width_chars = 22;
        }
        var b = new Gtk.Button ();
        if (in_rack) {                      // a place, as in a sidebar
            b.add_css_class ("flat");
            b.child = words;
        } else {
            Crimson.key_round (b, words);
            b.add_css_class ("quiet");
            b.update_property (Gtk.AccessibleProperty.LABEL, words.label, -1);
        }
        b.tooltip_text = to;
        b.action_name = "win.open";
        b.action_target = new Variant.string (to);
        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.released.connect ((g, n, x, y) => add_tab (g.get_widget ().tooltip_text, false));
        b.add_controller (middle);
        return b;
    }

    private static void open_item (Menu m, Link l) {
        // short, so one long title doesn't make the whole menu as wide as itself
        var it = new MenuItem (menu_label (l.title, l.url, 48), null);
        it.set_action_and_target_value ("win.open", new Variant.string (l.url));
        m.append_item (it);
    }

    /// A fresh menu; false while the old one is open, since emptying a menu GTK is showing leaves it pointing at entries
    /// that are gone.
    public bool rebuild_menu () {
        if (menu.popover != null && menu.popover.visible) return false;
        var m = new Menu ();
        var windows = new Menu ();
        windows.append ("New Tab", "win.new-tab");
        windows.append ("New Window", "app.new-window");
        windows.append ("New Private Window", "app.new-private-window");
        windows.append_submenu ("Rooms", app.rooms.menu (this));
        m.append_section (null, windows);

        var places = new Menu ();
        var marks = new Menu ();
        var list = app.store.bookmarks ();
        for (int i = list.length - 1; i >= 0 && list.length - i <= 30; i--) open_item (marks, list[i]);
        if (list.length == 0) marks.append ("No bookmarks yet (Ctrl+D adds one)", "win.nothing");
        places.append_submenu ("Bookmarks", marks);
        if (!private_window) {
            var visits = new Menu ();
            var recent = new Menu ();
            var seen = app.store.history (15);
            for (int i = 0; i < seen.length; i++) open_item (recent, seen[i]);
            if (seen.length == 0) recent.append ("Nothing yet", "win.nothing");
            var clear = new Menu ();
            if (ordinary) clear.append ("Turn Back the Dial", "win.dial");
            clear.append ("Clear History", "app.clear-history");
            visits.append_section (null, recent);
            visits.append_section (null, clear);
            places.append_submenu ("History", visits);
        }
        places.append ("Library", "win.library");
        var shelves = new Menu ();
        var made = new Menu ();
        var racked = app.shelves.rack.all ();
        for (int i = 0; i < int.min (racked.length, 20); i++) {
            var it = new MenuItem (menu_label (racked[i].name, "", 48), null);
            it.set_action_and_target_value ("win.open", new Variant.string (racked[i].address));
            made.append_item (it);
        }
        var more = new Menu ();
        more.append ("Make a Shelf…", "win.new-shelf");
        more.append ("Open a Shelf File…", "win.open-shelf");
        shelves.append_section (null, made);
        shelves.append_section (null, more);
        places.append_submenu ("Shelves", shelves);
        var sites = new Menu ();
        var held = new Menu ();
        if (app.sites.hub.here) {
            var hub = new MenuItem ("Intranet Hub", null);
            hub.set_action_and_target_value ("win.open", new Variant.string (HubFolder.URI));
            sites.append_item (hub);
            if (app.sites.hub_changes) sites.append ("Check the Hub for Changes", "win.check-hub");
        }
        var stood = app.sites.stand.all ();
        for (int i = 0; i < int.min (stood.length, 20); i++) {
            var it = new MenuItem (menu_label (stood[i].name, "", 48), null);
            it.set_action_and_target_value ("win.open", new Variant.string (stood[i].uri));
            held.append_item (it);
        }
        var new_ones = new Menu ();
        new_ones.append ("Make a Site…", "win.new-site");
        new_ones.append ("Open a Site File…", "win.open-site");
        sites.append_section (null, held);
        sites.append_section (null, new_ones);
        places.append_submenu ("Signed Sites", sites);
        places.append ("Passwords", "win.passwords");
        places.append ("Addresses", "win.addresses");
        places.append ("Bring In from Another Browser…", "win.import");
        m.append_section (null, places);

        var page = new Menu ();
        page.append ("Keep in the Library", "win.keep");
        if (!private_window && Offers.any ()) page.append ("Pass On to Another App…", "win.pass-on");
        if (Models.Helper.find () != null) page.append ("Explain or Translate…", "win.explain");
        page.append ("Pin to Home", "win.pin");
        page.append ("Find in Page…", "win.find");
        var zoom = new Menu ();
        zoom.append ("Zoom In", "win.zoom-in");
        zoom.append ("Zoom Out", "win.zoom-out");
        zoom.append ("Actual Size", "win.zoom-reset");
        page.append_submenu ("Zoom", zoom);
        page.append ("Reader View", "win.reader");
        page.append ("Save as PDF…", "win.save-pdf");
        page.append ("Print…", "win.print");
        m.append_section (null, page);

        var choices = new Menu ();
        choices.append ("Block Ads and Trackers", "app.block-ads");
        choices.append ("Block on This Site", "win.block-site");
        var engines = new Menu ();
        foreach (unowned string name in Store.engines ()) {
            var it = new MenuItem (name, null);
            it.set_action_and_target_value ("app.search-engine", new Variant.string (name));
            engines.append_item (it);
        }
        choices.append_submenu ("Search Engine", engines);
        var prefs = new Menu ();
        prefs.append ("Pictures on Covers", "app.cover-pictures");
        prefs.append ("Keep Bookmarked Pages", "app.keep-bookmarks");
        prefs.append ("Keep Videos with Pages", "app.keep-videos");
        prefs.append ("Offer to Save Passwords", "app.save-passwords");
        prefs.append ("Offer to Save Addresses", "app.save-addresses");
        if (app.sites.hub_changes) prefs.append ("Check the Hub Daily", "app.check-hub");
        prefs.append ("Fold the Tabs", "app.fold-tabs");
        prefs.append ("Open Folded Tabs on Hover", "app.peek-tabs");
        prefs.append ("Tabs Across the Top", "app.tabs-on-top");
        prefs.append ("Show Bookmarks", "app.show-bookmarks-bar");
        prefs.append ("Remember History", "app.save-history");
        prefs.append ("Reopen Tabs at Start", "app.restore-session");
        choices.append_submenu ("Settings", prefs);
        m.append_section (null, choices);

        var tools = new Menu ();
        tools.append ("Extension Store", "win.store");
        tools.append ("Extensions…", "win.extensions");
        tools.append ("Developer Tools", "win.inspector");
        m.append_section (null, tools);
        menu.menu_model = m;
        return true;
    }

    public void show_downloads (bool open) {
        downloads.visible = true;
        if (open) downloads.popup ();
    }

    // ── find in page ──

    private void find_changed () {
        if (current == null) return;
        var fc = current.view.get_find_controller ();
        if (find_entry.text == "") { fc.search_finish (); find_count.label = ""; return; }
        uint32 how = WebKit.FindOptions.CASE_INSENSITIVE | WebKit.FindOptions.WRAP_AROUND;
        fc.count_matches (find_entry.text, how, 1000);
        fc.search (find_entry.text, how, 1000);
    }

    /// For a screen reader: what changed somewhere else than where the keyboard is.
    public void say (string what) { if (is_active) announce (what, Gtk.AccessibleAnnouncementPriority.MEDIUM); }

    public void find_counted (Tab t, uint n) {
        if (t != current) return;
        if (n == 0) find_count.label = "Not found";
        else if (n == 1) find_count.label = "1 match";
        else find_count.label = "%u matches".printf (n);
        say (find_count.label);
        app.happened (n > 0 ? "found" : "not-found");
    }

    private void step (bool next) {
        if (current == null) return;
        var fc = current.view.get_find_controller ();
        if (next) fc.search_next (); else fc.search_previous ();
    }

    public void find_close () {
        find_bar.visible = false;
        if (current != null) current.view.grab_focus ();
    }

    // ── actions ──

    /// Home in the tab that's in front: Back returns to the page.
    private void act_home () {
        var t = current;
        if (t == null) { add_tab (START_URL, true); return; }
        editing = false;
        t.load (START_URL);
        t.view.grab_focus ();                       // the arrow keys flip through it
    }
    private void act_new_tab () { add_tab (START_URL, true); }
    private void act_close_tab () { if (current != null) close_tab (current); }
    private void act_reopen_tab () {
        if (closed.length == 0) return;
        var last = closed[closed.length - 1];
        closed.remove_index (closed.length - 1);
        add_tab (last, true);
    }
    private void act_focus_address () { leave_dial (false); address.grab_focus (); }
    private void act_reload () { if (current != null) current.view.reload (); }
    private void act_reload_hard () { if (current != null) current.view.reload_bypass_cache (); }
    private void act_back () { if (current != null) current.view.go_back (); }
    private void act_forward () { if (current != null) current.view.go_forward (); }
    private void act_open (SimpleAction a, Variant? to) {
        if (current != null) current.load (to.get_string ()); else add_tab (to.get_string (), true);
    }
    private void act_nothing () { }
    private void act_find () {
        find_bar.visible = true;
        find_entry.grab_focus ();
        if (find_entry.text != "") find_changed ();
    }
    private void act_find_next () { step (true); }
    private void act_find_prev () { step (false); }
    private void act_zoom_in () { if (current != null) current.zoom_by (1.1); }
    private void act_zoom_out () { if (current != null) current.zoom_by (1 / 1.1); }
    private void act_zoom_reset () { if (current != null) current.zoom_by (0); }
    private void act_print () { if (current != null) current.print_page.begin (); }
    private void act_inspector () { if (current != null) current.view.get_inspector ().show (); }
    private void act_reader () { if (current != null) current.toggle_reader.begin (); }
    private void act_save_pdf () { save_pdf.begin (); }
    private async void save_pdf () {
        var t = current;
        if (t == null) return;
        var d = new Gtk.FileDialog ();
        d.title = "Save as PDF";
        var name = t.view.title != null && t.view.title != "" ? t.view.title : "Page";
        d.initial_name = (name + ".pdf").delimit ("/\\:*?\"<>|", '-');
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS);
        if (docs != null) d.initial_folder = File.new_for_path (docs);
        try {
            var f = yield d.save (this, null);
            if (f != null && f.get_path () != null && !t.gone) t.save_pdf (f.get_path ());
        } catch (Error e) { }       // cancelled
    }
    private void act_bookmark () { if (current != null) bookmark_tab (current); }
    public void bookmark_tab (Tab t) {
        if (t.address () == "") return;
        if (app.store.toggle_bookmark (t.address (), t.view.title)) {
            say ("Bookmarked");
            bool keep = app.store.settings ().keep_bookmarks;
            if (!t.finish_saving (keep)) {
                app.covers.look.begin (t);
                if (keep) app.library.keep.begin (t, false);
            }
        } else say ("Bookmark removed");
        app.bookmarks_changed ();
    }
    private void act_pin (SimpleAction a, Variant? on) { if (current != null) pin_tab (current); }
    public void pin_tab (Tab t) {
        var at = t.address ();
        if (at == "") return;
        if (app.store.toggle_pin (at, t.view.title) && !t.finish_saving (false)) app.covers.look.begin (t);
        app.covers.tidy (at);
        app.pins_changed ();
    }
    private void act_store () { if (current != null) current.load (STORE_URL); else add_tab (STORE_URL, true); }
    private void act_keep () { if (current != null) app.library.keep.begin (current, true); }
    private void act_pass_on () { leave_dial (false); if (tuner.offers.get_mapped ()) tuner.offers.popup (); }
    private void act_explain () { if (current != null) current.explain (); }
    private void act_dial () { if (dial.on) leave_dial (true); else turn_back (); }
    private void act_room (SimpleAction a, Variant? id) {
        var r = app.rooms.list.find (id.get_string ());
        if (r != null) app.rooms.open (r);
    }
    private void act_new_room () { app.rooms.edit (this, null); }
    private void act_edit_room () { if (room != null) app.rooms.edit (this, room); }
    private void act_remove_room () { if (room != null) app.rooms.remove.begin (this, room); }
    private void act_library () { show_own (LIBRARY_URL); }
    /// One of the browser's own pages, in this tab.
    public void show_own (string page) { if (current != null) current.load (page); else add_tab (page, true); }
    private void act_new_shelf () { app.shelves.edit (this, null); }
    private void act_open_shelf () { app.shelves.choose.begin (this); }
    private void act_check_hub () { app.sites.ask_for_hub.begin (this); }
    private void act_new_site () { app.sites.make (this, null); }
    private void act_open_site () { app.sites.choose.begin (this); }
    private void act_passwords () { app.passwords.show_all (this); }
    private void act_addresses () { app.forms.show_all (this); }
    private void act_import () { new Import.ImportWindow (app, this).present (); }
    private void turn (int by) {
        int n = tabs.get_n_pages ();
        if (n > 1) tabs.set_current_page ((tabs.get_current_page () + n + by) % n);
    }
    private void act_next_tab () { turn (1); }
    private void act_prev_tab () { turn (-1); }
    private void act_select_tab (SimpleAction a, Variant? which) {
        int i = which.get_int32 (), n = tabs.get_n_pages ();
        tabs.set_current_page (i >= 9 || i > n ? n - 1 : i - 1);        // Ctrl+9: the last tab
    }
    private void act_preset (SimpleAction a, Variant? which) {
        var list = app.store.bookmarks ();
        int i = which.get_int32 () - 1;
        if (i < 0 || i >= list.length) return;
        if (current != null) { current.load (list[i].url); current.view.grab_focus (); } else add_tab (list[i].url, true);
    }
    private void act_fold_tabs () { app.activate_action ("fold-tabs", null); }
    private void move_by (int by) {
        int to = tabs.get_current_page () + by;
        if (current != null && to >= 0 && to < tabs.get_n_pages ()) tabs.reorder_child (current, to);
    }
    private void act_move_back () { move_by (-1); }
    private void act_move_on () { move_by (1); }
    private void act_fullscreen () { if (fullscreened) unfullscreen (); else fullscreen (); }
    private void act_downloads () { show_downloads (true); }
    private void act_extensions () { app.show_extensions (this); }
    private void act_block_site (SimpleAction a, Variant? on) {
        if (current == null) return;
        var site = host (current.view.uri);
        if (site == "") return;
        app.set_blocking (site, on.get_boolean ());
        a.set_state (on);
        app.apply_filters ();
        follow_site.begin (current, site, on.get_boolean ());
    }

    /// The page is loaded again once Cordon knows too.
    private async void follow_site (Tab t, string site, bool on) {
        if (app.extensions.cordon_blocks (private_window) && !(yield Ext.cordon_told (app.extensions.find (Ext.BLOCKER), { site }, !on)))
            yield Crimson.tell (this, "Cordon didn't do that", "It may still be starting. Try again in a moment.");
        if (!t.gone) t.view.reload ();
    }

    /// Cordon has a list of its own, which its settings can change: the menu shows what's so there.
    private async void look_at_site () {
        var t = current;
        if (t == null || private_window || !app.extensions.cordon_blocks (false) || host (t.view.uri) == "") return;
        bool? off = yield Ext.cordon_off_on (app.extensions.find (Ext.BLOCKER), t.view.uri);
        if (off != null && current == t) ((SimpleAction) lookup_action ("block-site")).set_state (off == false);
    }
}

}
