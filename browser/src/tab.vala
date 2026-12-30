// SPDX-License-Identifier: GPL-3.0-or-later
// One tab: the page on its sheet, and the label in the row of tabs. What it finds out about its page goes to the
// window (BrowserWindow.update) and to the store.
namespace Online {

public class Tab : Gtk.Box {
    public WebKit.WebView view { get; private set; }
    /// The tab's key: the site's picture, the title and the close button.
    public Gtk.Box head { get; private set; }
    public Gtk.Box sheet { get; private set; }
    private Slide sheet_slide;
    private Slide page_slide;
    /// Its key in the rack (rack.vala).
    public RackKey key { get; private set; }
    public string shown_title { get { return title.label; } }
    /// Showing the reader view of `reader_of`.
    public bool reader { get; private set; }
    /// The page shown has started to arrive, so its address and connection are its own.
    public bool arrived;
    /// Kept here because the view forgets it when its process is gone.
    public string? uri { get; private set; }
    /// Closed, or its window is: what was still on its way (a question, a script's answer) leaves it alone.
    public bool gone = false;
    /// The extension whose own page this is, when it's one.
    public Ext.Extension? guest { get; private set; }
    /// What extensions have in this tab (extensions.vala).
    public Ext.Seat seat = new Ext.Seat ();
    /// The site in the tab, when it's one that what's saved may go back to: encrypted, or on this very computer. Else "".
    public string trusted_site () {
        if (gone || reader || copy != null) return "";
        string host, origin = Keys.origin_of (shown_uri, out host);
        return Keys.may_ask (origin, host) && (encrypted || origin.has_prefix ("http:")) ? origin : "";
    }
    /// The addresses to fill in here (forms.vala).
    public Forms.FormSeat forms { get; private set; }
    /// Saved passwords here (passwords.vala).
    public Passwords.PasswordSeat passwords { get; private set; }
    /// The address of the page that's really there. The view's own is already the next one's while that's on its way.
    public string shown_uri { get; private set; default = ""; }
    public bool in_private { get { return win.private_window; } }
    public bool in_front { get { return win.current == this; } }
    public int place { get { return win.tabs.page_num (this); } }
    public Gtk.Window window { get { return win; } }
    /// The page kept in the Library that's shown here, when it is one.
    public Kept? copy { get; private set; }
    /// The signed site this page is in, when it's in one.
    public SignedSite? site { get; private set; }
    private bool had_site;
    /// A copy is being made of the page.
    public bool keeping;
    /// The page names a feed (offers.vala).
    public bool has_feed;
    /// An ordinary window's web page, or a copy from the Library, can go to another app.
    public bool can_offer { get { return can_keep || (!gone && !in_private && copy != null && arrived); } }
    public bool can_keep {
        get {
            if (gone || in_private || copy != null || trouble == view.uri || !arrived || !shown_uri.has_prefix ("http")) return false;
            var main = view.get_main_resource ();
            var kind = main != null && main.response != null ? main.response.mime_type ?? "" : "";
            return kind == "" || kind.has_prefix ("text/") || kind.contains ("html") || kind.contains ("xml");
        }
    }
    /// Times in a row this page asked for a security key and was turned down: it isn't let go on for ever.
    public int key_refusals = 0;
    /// A model on this computer beside the page (explain.vala), once it's asked for.
    public ExplainPanel? panel { get; private set; }
    private Gtk.Box beside = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    /// There's a page with words in it here. Nothing of it is kept, so a private window's can be explained too.
    public bool can_explain { get { return !gone && arrived && (copy != null || trouble != view.uri && shown_uri.has_prefix ("http")); } }
    /// The page came over a connection whose certificate is good.
    public bool encrypted {
        get {
            unowned TlsCertificate cert;
            TlsCertificateFlags flags;
            return view.get_tls_info (out cert, out flags) && flags == 0;
        }
    }
    public uint window_id { get { return win.get_id (); } }

    private unowned BrowserWindow win;
    private unowned App app;
    private Gtk.Image icon = new Gtk.Image.from_icon_name ("web-browser-symbolic");
    private Gtk.Label title = new Gtk.Label ("New tab");
    private Gtk.Label link = new Gtk.Label (null);
    private bool recorded;              // this load's visit is in the history
    private bool entering_reader;
    private bool leaving;               // for an address the person or the browser chose, not the page
    private string? trouble;            // the address that couldn't be opened, or that the site says is gone
    private string? asked;              // the address this load began with
    private HashTable<string, WebKit.WebResource> parts = new HashTable<string, WebKit.WebResource> (str_hash, str_equal);
    private Gtk.Box notice = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Label notice_words = new Gtk.Label (null);
    private Gtk.Image quiet = RackKey.quiet_picture ();
    private Gtk.Button notice_key = Crimson.pill ("");
    private string notice_to = "";
    private string? reader_of;

    // (the window isn't called "win" here: a signal handler that uses a parameter keeps the whole tab alive for good)
    public Tab (BrowserWindow owner, WebKit.WebView? related, Ext.Extension? of = null, string path = "") {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        win = owner;
        guest = of;
        app = win.app;
        seat.tab = this;
        app.filters.follow (seat.ucm);
        app.keys.follow (this);
        passwords = app.passwords.follow (this);
        forms = app.forms.follow (this);
        app.sites.follow (this);
        app.extensions.settle (seat, win.private_window);
        // (one a page opened would share the other tab's, and its extensions' messages would seem to come from there)
        if (guest != null) {
            view = app.extensions.open_page (guest, path);
            app.extensions.put_in_tab (view, this);
        } else if (related != null)
            view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "related-view", related, "user-content-manager", seat.ucm);
        else
            view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", win.session,
                "user-content-manager", seat.ucm, "settings", app.web_settings);
        view.hexpand = true;
        view.vexpand = true;

        var over = new Gtk.Overlay ();
        over.child = view;
        link.ellipsize = Pango.EllipsizeMode.MIDDLE;
        link.max_width_chars = 90;
        link.halign = Gtk.Align.START;
        link.valign = Gtk.Align.END;
        link.add_css_class ("link-status");
        link.can_target = false;
        link.visible = false;
        over.add_overlay (link);
        notice.add_css_class ("copy-notice");
        notice.visible = false;
        notice_words.xalign = 0;
        notice_words.hexpand = true;
        notice_words.wrap = true;
        notice_key.add_css_class ("mini");
        notice_key.clicked.connect (() => {
            if (site != null) app.sites.about.begin (win, site);
            else { load (notice_to); view.grab_focus (); }
        });
        notice.append (new Gtk.Image.from_icon_name ("folder-documents-symbolic"));
        notice.append (notice_words);
        notice.append (notice_key);
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        page.append (notice);
        page.append (passwords.bar);
        page.append (forms.bar);
        beside.append (over);
        page.append (beside);
        page_slide = new Slide (page, true);
        sheet = Crimson.deck_sheet (page_slide, "under-bar");
        sheet_slide = new Slide (sheet, false);
        append (sheet_slide);

        head = new Crimson.KeyBox ();
        head.spacing = 6;
        icon.pixel_size = 16;
        title.ellipsize = Pango.EllipsizeMode.END;
        title.width_chars = 14;
        title.max_width_chars = 22;
        title.hexpand = true;
        title.xalign = 0;
        var close = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close.add_css_class ("flat");
        close.add_css_class ("tab-close");
        close.tooltip_text = "Close tab (Ctrl+W)";
        close.update_property (Gtk.AccessibleProperty.LABEL, "Close tab", -1);
        close.clicked.connect (shut);
        head.append (icon);
        head.append (title);
        head.append (quiet);
        head.append (close);
        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.released.connect ((n, x, y) => shut ());
        head.add_controller (middle);
        menu_on (head);
        view.notify["is-muted"].connect (() => { quiet.visible = view.is_muted; key.show_tab (); });

        view.notify["title"].connect (named);
        view.notify["uri"].connect (named);
        view.notify["uri"].connect (state_changed);
        view.notify["is-loading"].connect (state_changed);
        view.notify["estimated-load-progress"].connect (state_changed);
        view.notify["favicon"].connect (() => {
            var picture = view.get_favicon ();
            if (picture != null) icon.set_from_paintable (picture); else icon.icon_name = "web-browser-symbolic";
            key.show_tab ();
        });
        view.load_changed.connect (load_changed);
        mend_for_keys ();
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => { Idle.add (() => { show_to_reader (); return Source.REMOVE; }); });
        view.add_controller (focus);
        var pressed = new Gtk.EventControllerKey ();
        pressed.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        pressed.key_pressed.connect ((k, c, m) => passwords.key (k) || forms.key (k));
        view.add_controller (pressed);
        view.load_failed.connect (load_failed);
        view.load_failed_with_tls_errors.connect ((failing, cert, flags) => {
            trouble = failing;
            show_error (failing, "This connection isn't private",
                "The site's certificate couldn't be verified, so someone could be reading or changing what you send and receive. "
                + "Crimson Online didn't open it.");
            return true;
        });
        view.web_process_terminated.connect ((why) => {
            if (gone) return;
            var at = view.uri ?? uri;
            string detail;
            if (Playback.crashed (app.web_settings, why, at, out detail)) {
                if (at == null) return;
                recorded = true;
                view.load_uri (at);
            } else show_error (at, "This page stopped working", detail);
        });
        view.mouse_target_changed.connect ((hit, mods) => {
            bool on = hit.context_is_link ();
            if (on) link.label = hit.get_link_uri ();
            link.visible = on;
        });
        view.context_menu.connect ((menu, hit) => { SearchMenu.add (this, win, menu); app.rooms.add_menu (this, win, menu, hit); app.extensions.add_menu (this, menu, hit); return false; });
        view.resource_load_started.connect ((resource, request) => {
            app.extensions.follow (this, resource, request);
            if (!win.private_window && parts.size () < 4000 && resource.uri.has_prefix ("http")) parts[resource.uri.split ("#")[0]] = resource;
        });
        view.close.connect (shut);
        view.print.connect ((op) => {
            // Not until the page has its answer: WebKit's own process crashes when it's asked for the pages while it's still
            // in window.print (). One behind another tab isn't printed: the prompt would be over the wrong page.
            Idle.add (() => { if (!gone && in_front) print_page.begin (); return Source.REMOVE; });
            return true;
        });
        key = new RackKey (this);
        view.get_find_controller ().counted_matches.connect ((n) => win.find_counted (this, n));
        if (guest != null) return;          // where it may go and what it may do is settled in open_page
        // (not connect (): Vala would hand WebKit a reference of its own to the new view, which nobody gives back)
        Signal.connect (view, "create", (Callback) open_popup, this);
        view.decide_policy.connect (decide);
        view.permission_request.connect ((req) => {
            win.permissions.ask.begin (req, host (view.uri), win, app.self_test);
            return true;
        });
    }

    /// target=_blank and window.open: a new tab next to this one.
    private static unowned Gtk.Widget open_popup (WebKit.WebView view, WebKit.NavigationAction action, Tab self) {
        return self.win.add_tab (null, true, view).view;
    }

    public bool for_private { get { return win.private_window; } }
    public bool in_ordinary { get { return win.ordinary; } }
    public void shut () { win.close_tab (this); }
    /// Its menu, by a right click, the Menu key or Shift+F10 on `w`. (Here, not in TabMenu: a handler given the tab would keep it.)
    public void menu_on (Gtk.Widget w) {
        var second = new Gtk.GestureClick ();
        second.button = Gdk.BUTTON_SECONDARY;
        second.pressed.connect ((g, n, x, y) => {
            g.set_state (Gtk.EventSequenceState.CLAIMED);
            ask_menu (g.get_widget (), x, y);
        });
        w.add_controller (second);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((c, key, code, mods) => {
            if (!TabMenu.asks (key, mods)) return false;
            ask_menu (c.get_widget (), -1, -1);
            return true;
        });
        w.add_controller (keys);
    }
    public void ask_menu (Gtk.Widget from, double x, double y) { win.tab_menu.open (this, from, x, y); }
    /// To this place in its window; -1 for the end.
    public void move_to (int at) { win.tabs.reorder_child (this, at); }
    /// Its extension is stopping. The window stays, even with nothing else in it.
    public void leave () {
        if (win.tabs.get_n_pages () == 1) win.add_tab (START_URL, true);
        shut ();
    }
    /// It's closed, or its window is.
    public void let_go () {
        gone = true;
        app.extensions.forget (view);
        app.keys.left (this);
        passwords.shut ();
        forms.shut ();
        if (panel != null) panel.shut ();
        if (guest != null) app.extensions.close_page (guest, view);
    }
    public void come_forward () { win.bring (this); }
    /// `other` moves to where this one is. False when it's another window's.
    public bool take_place (Tab other) { return win.move_tab (other, this); }

    // A restored address is available for saving, copying and reopening, but
    // is not a loaded page or a trusted origin until WebKit commits it.
    public string? waiting_for { get; private set; }

    public void wait_for_selection (string address) {
        waiting_for = address;
        named ();
    }

    public void load_if_waiting () {
        var address = waiting_for;
        if (!gone && address != null) load (address);
    }

    public void reload () {
        if (waiting_for != null) load_if_waiting ();
        else view.reload ();
    }

    // Bookmarked or pinned before its page was here: the address it was saved under, until the page gives it a title.
    private string? saved_early;
    private bool copy_early;

    /// Loads a waiting page that was just bookmarked or pinned, to finish that once it's here (`copy`: for the Library
    /// too). False when there's nothing to wait for.
    public bool finish_saving (bool copy) {
        if (waiting_for == null && (saved_early == null || !view.is_loading)) return false;
        var address = waiting_for ?? saved_early;
        load_if_waiting ();
        saved_early = address;
        if (copy) copy_early = true;
        return true;
    }

    private void name_saved () {
        if (saved_early == null || view.title == null || view.title == "") return;
        var address = saved_early;
        saved_early = null;
        if (!app.store.name_saved (address, view.title)) return;
        app.bookmarks_changed ();
        app.pins_changed ();
    }

    private void forget_saving () {
        saved_early = null;
        copy_early = false;
    }

    public void load (string address) {
        waiting_for = null;
        forget_saving ();
        if (guest != null && !address.has_prefix (guest.base_uri)) {        // a page of the web gets a tab of its own in this one's place
            var t = win.add_tab (address, in_front);
            t.move_to (place);
            shut ();
            return;
        }
        recorded = false;
        leaving = true;
        view.load_uri (address);
    }

    /// WebKit keeps a text box of its own in the view, to learn what keys mean there. Tab would go into it after a page's last link,
    /// and not come out.
    private void mend_for_keys () {
        for (var w = view.get_first_child (); w != null; w = w.get_next_sibling ())
            if (w is Gtk.TextView) {
                w.focusable = w.can_focus = false;
                w.update_state (Gtk.AccessibleState.HIDDEN, true, -1);
            }
    }

    private Gtk.Accessible? shown_to_reader;
    /// A page that arrives while its view hasn't had the keyboard yet isn't in what a screen reader is told of (GTK drops WebKit's
    /// link to it). Putting the link in again, once the view has it, mends that.
    private void show_to_reader () {
        if (gone) return;
        var page = view.get_first_accessible_child ();
        if (page == null || page is Gtk.Widget || page == shown_to_reader) return;
        shown_to_reader = page;
        page.set_accessible_parent (null, null);
        page.set_accessible_parent (view, view.get_first_child ());
    }

    /// The page's address, "" for a new tab.
    public string address () {
        if (copy != null) return copy.url;
        if (guest != null) return "";
        var u = waiting_for ?? view.uri ?? uri ?? "";
        return own_page (u) || u == "about:blank" ? "" : u;
    }

    /// What opens this again as it is: the copy, when it's one from the Library.
    public string to_reopen () {
        if (copy != null) return copy.file_uri;
        return address ();
    }

    /// A picture, style sheet or font of this page's as it arrived, with a 0 after it; null for what isn't here.
    public async uint8[]? loaded (string address) {
        var r = parts[address];
        if (r == null) return null;
        try {
            var got = yield r.get_data (null);
            if (got.length == 0) return null;
            var all = new uint8[got.length + 1];
            Memory.copy (all, got, got.length);
            return all;
        } catch (Error e) { return null; }
    }

    /// A line over the page: that it's a copy, or that there is one of a page that's gone.
    private void show_notice () {
        copy = app.library.shelf.opened (view.uri);
        var kept = copy == null && trouble != null && trouble == view.uri ? app.library.shelf.of (trouble) ?? app.library.shelf.of (asked) : null;
        site = app.sites.of (view.uri);
        notice.visible = copy != null || kept != null || site != null;
        if (site != null) {
            notice_words.label = "“%s”, edition of %s. %s".printf (site.name, site.day, app.sites.hand (site));
            Crimson.reword_key (notice_key, "About This Site…");
        } else if (copy != null) {
            notice_words.label = "Your copy, kept on %s. Its scripts are off.".printf (copy.day);
            Crimson.reword_key (notice_key, "Open the Live Page");
            notice_to = copy.url;
        } else if (kept != null) {
            notice_words.label = "You kept a copy of this page on %s.".printf (kept.day);
            Crimson.reword_key (notice_key, "Open Your Copy");
            notice_to = kept.file_uri;
        }
    }
    /// For the self-test.
    public string noticed { get { return notice.visible ? notice_words.label : ""; } }
    public void press_notice () { notice_key.clicked (); }

    public void show_error (string? at, string heading, string detail) {
        leaving = true;
        forget_saving ();                   // an error's title isn't the page's
        view.load_alternate_html (Pages.error (at, heading, detail), at ?? "about:blank", null);
    }

    private void named () {
        var u = view.uri;
        // a page can change its own address without a load, on its own site only
        if (u != null && !view.is_loading && Ext.Choice.site_of (u) == Ext.Choice.site_of (shown_uri) && u != shown_uri) {
            shown_uri = u;
            app.extensions.tab_event (this, "moved");
            if (panel != null) panel.shut ();
        }
        if (u != null && u != uri) {
            uri = u;
            if (!win.private_window) app.session_changed ();
        }
        bool has_title = view.title != null && view.title != "";
        if (has_title) title.label = view.title;
        else if (address () != "") title.label = address ();
        else if (guest != null) title.label = guest.name;
        else title.label = "New tab";
        head.tooltip_text = title.label;
        key.show_tab ();
        if (!win.private_window && guest == null && has_title) {
            app.store.update_title (u, view.title);
            app.dial.name (to_reopen (), view.title);
            if (!view.is_loading) name_saved ();            // the title can come after the page
        }
        if (win.current == this) win.update_title ();
    }

    private void state_changed () {
        icon.opacity = view.is_loading ? 0.45 : 1.0;
        if (win.current == this) win.update ();
    }

    private void load_changed (WebKit.LoadEvent ev) {
        if (ev == WebKit.LoadEvent.STARTED) {
            if (arrived) forget_saving ();          // on to another page
            recorded = arrived = has_feed = false;
            asked = view.uri;
            parts.remove_all ();
        }
        if (ev == WebKit.LoadEvent.COMMITTED) {
            arrived = true;
            leaving = false;
            shown_uri = view.uri ?? "";
            had_site |= Sites.is_site (shown_uri);
            if (had_site) app.sites.settle (view, shown_uri);
            show_notice ();
            app.extensions.went (this);
            app.keys.left (this);
            passwords.went ();
            forms.went ();
            if (panel != null) panel.shut ();
            key_refusals = 0;
            if (entering_reader) entering_reader = false; else reader = false;
            var site = host (view.uri);
            view.zoom_level = site != "" && guest == null ? app.store.zoom (site) : 1.0;
        }
        if (ev == WebKit.LoadEvent.FINISHED) {
            arrived = true;             // (one that became a download leaves the page before it)
            if (!win.private_window && !recorded && copy == null && address () != "") {
                app.store.record_visit (view.uri, view.title, app.self_test);
                recorded = true;
            }
            if (copy_early && saved_early != null && app.store.is_bookmarked (saved_early)) app.library.keep.begin (this, false);
            copy_early = false;
            name_saved ();
            if (guest == null) { app.covers.look.begin (this); app.offers.glance.begin (this); }
            app.happened ("loaded");
        }
        if (ev == WebKit.LoadEvent.COMMITTED || ev == WebKit.LoadEvent.FINISHED) app.extensions.tab_event (this, "updated");
        if (win.current == this) win.update ();
    }

    private bool load_failed (WebKit.LoadEvent ev, string failing, Error err) {
        leaving = false;
        if (err.matches (WebKit.NetworkError.quark (), WebKit.NetworkError.CANCELLED)
            || err.matches (WebKit.PolicyError.quark (), WebKit.PolicyError.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE)
            || err.matches (WebKit.MediaError.quark (), MEDIA_ERROR_WILL_HANDLE_LOAD)) return false;     // stopped, or a download now
        trouble = failing;
        show_error (failing, "This page didn't load", err.message);
        return true;
    }

    private bool decide (WebKit.PolicyDecision d, WebKit.PolicyDecisionType type) {
        if (type == WebKit.PolicyDecisionType.NAVIGATION_ACTION) {
            var a = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ();
            var to = a.get_request ().uri;
            // a key on one of the browser's own pages. Nobody else's page is heard, and none of ours is without a press
            if (to.has_prefix ("redstar:") && !own_page (to)) {
                d.ignore ();
                // (looking for words in the Library changes nothing)
                if (own_page (shown_uri) && (a.is_user_gesture () || app.self_test || to.has_prefix ("redstar:find?"))) app.own_page_asks (win, to);
                return true;
            }
            // a signed site can't send anyone anywhere by itself, nor tell the web it's being read
            var held = site != null ? site.uri : HubFolder.has (shown_uri) ? HubFolder.URI : null;
            if (held != null && !leaving && !a.is_user_gesture () && !a.is_redirect () && a.get_navigation_type () == WebKit.NavigationType.OTHER && !to.has_prefix (held)) {
                d.ignore ();
                return true;
            }
            if (Sites.is_site (to) && app.sites.to_save (to)) {
                d.ignore ();
                if (a.is_user_gesture ()) app.sites.save_part.begin (win, to);
                return true;
            }
            // a site's file, from the hub's listing: the hub stays, and it goes with the other downloads
            if (held == HubFolder.URI && to.has_prefix ("https://") && to.has_suffix (".crimsonsite")) {
                d.ignore ();
                if (a.is_user_gesture ()) view.download_uri (to);
                return true;
            }
            if (Sites.is_site (to) || held != null) app.sites.prepare (view, to);
            if (site_blocked (app.store.settings ().blocked_sites, to)) {
                d.ignore ();
                show_error (to, "This site is blocked", "It's on the list of blocked sites in Crimson Online's settings.");
                return true;
            }
            // middle click or Ctrl+click on a link: a new tab in the background
            if (a.get_navigation_type () == WebKit.NavigationType.LINK_CLICKED
                && (a.get_mouse_button () == 2 || (a.get_modifiers () & Gdk.ModifierType.CONTROL_MASK) != 0)) {
                d.ignore ();
                win.add_tab (to, false);
                return true;
            }
            seat.going = to.split ("#")[0];
        } else if (type == WebKit.PolicyDecisionType.RESPONSE) {
            var r = (WebKit.ResponsePolicyDecision) d;
            if (r.is_main_frame_main_resource ()) {
                var code = r.response.status_code;
                // (0: the browser's own words in place of the page)
                if (code == 404 || code == 410 || code == 451 || code >= 500) trouble = r.response.uri; else if (code != 0) trouble = null;
            }
            if (r.is_main_frame_main_resource () && !r.is_mime_type_supported ()) { d.download (); return true; }
        }
        return false;
    }

    /// The same page in another tab, just after it.
    public Tab again () { return win.add_tab_after (this); }

    public void zoom_by (double factor) {
        double z = factor == 0 ? 1.0 : (view.zoom_level * factor).clamp (0.3, 5.0);
        view.zoom_level = z;
        var site = host (view.uri);
        if (site != "" && guest == null && !win.private_window) app.store.set_zoom (site, z);
    }

    // ── explaining and translating ──

    public void explain () {
        if (!can_explain) return;
        if (panel == null) { panel = new ExplainPanel (this); beside.append (panel); panel.stack (beside.homogeneous); }
        panel.open.begin ();
    }

    /// Draws the sheet back from its left edge, for the rack; what's on it stays where it is.
    public void draw_back (int by, int room) { sheet_slide.put (by, room); page_slide.put (by, room); }

    /// Whether the panel goes under the page, in a window too narrow for the two side by side.
    public void stack (bool on) {
        beside.orientation = on ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        beside.homogeneous = on;
        if (panel != null) panel.stack (on);
        if (on) beside.add_css_class ("under"); else beside.remove_css_class ("under");
    }

    // ── the reader view ──

    /// The article on its own, or back to the page.
    public async void toggle_reader () {
        if (reader && reader_of != null) { load (reader_of); return; }
        string? heading = null, body = null;
        try {
            var script = (string) resources_lookup_data ("/org/redstaros/Online/reader.js", ResourceLookupFlags.NONE).get_data ();
            var found = yield view.evaluate_javascript (script, -1, null, null);
            if (gone) return;
            var p = new Json.Parser ();
            p.load_from_data (found.to_string ());
            var o = p.get_root ().get_object ();
            heading = o.get_string_member ("title");
            body = o.get_string_member ("html");
        } catch (Error e) { printerr ("online: reader view: %s\n", e.message); return; }
        if (gone || view.uri == null) return;
        reader_of = view.uri;
        reader = true;
        entering_reader = true;
        // the page's own address stays (and its links and pictures resolve against it); no scripts came along
        view.load_alternate_html (Pages.reader (host (reader_of), heading, body, app.dark), reader_of, reader_of);
    }

    // ── a PDF: the page printed to a file ──

    public void save_pdf (string path) {
        var op = new WebKit.PrintOperation (view);
        try { op.set_print_settings (WebPages.to_file (path)); }
        catch (Error e) { printerr ("online: %s\n", e.message); return; }
        app.print_to_file (op, path);
    }

    private bool printing;

    /// The print prompt for this page. One at a time: a page can ask for it as often as it likes.
    public async void print_page () {
        if (printing || gone) return;
        printing = true;
        try { yield Crimson.print_pages (win, new WebPages (view, shown_title)); }
        catch (Error e) { printerr ("online: %s\n", e.message); }
        printing = false;
    }
}

}
