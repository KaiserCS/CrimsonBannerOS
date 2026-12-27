// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Online: Crimson Banner OS's web browser, WebKitGTK in windows of our own. Bookmarks, history and settings are
// shared with the desktop (store.h). It has no telemetry; what it asks the network for by itself is the ad blocker's
// lists (filters.h).
//   redstar-online [--private] [--new-window] [URL…]
//   redstar-online --clear-data=cookies,cache     clears them and stops (Settings → Crimson Online)
//   redstar-online --make-site=FOLDER [--site-name=NAME] [--site-about=WORDS]     opens Make a Site on a folder of pages, or New
//                                               Edition for a folder a site was made from (Site Builder does; nothing is signed by itself)
//   redstar-online --self-test                    selftest.vala
//   redstar-online --version
namespace Online {

public const string START_URL = "redstar:start";
public const string STORE_URL = "redstar:extensions";
public const string LIBRARY_URL = "redstar:library";

/// A page the browser writes itself: home, the store and the Library.
public bool own_page (string url) { return url == START_URL || url.has_prefix (SHELF_URL) || url.split ("#")[0] in new string[] { STORE_URL, LIBRARY_URL }; }

public class App : Gtk.Application {
    public Store store;
    public WebKit.NetworkSession session;
    public WebKit.Settings web_settings;
    public Downloads downloads;
    public Rooms rooms;
    public Filters filters;
    public Ext.Runner extensions;
    public Ext.Shop shop;
    public Covers covers;
    public Library library;
    public Shelves shelves;
    public Sites sites;
    public Offers offers;
    public DialRecord dial;
    /// Security keys, for sites (passkeys.vala).
    public Keys.Desk keys;
    public Passwords.PasswordDesk passwords;
    public Forms.FormDesk forms;
    public bool self_test;
    public bool dark;
    public int exit_status = 0;
    /// The window used last comes first.
    public List<BrowserWindow> browsers = new List<BrowserWindow> ();
    /// For the self-test: a page loaded, words found, a file saved.
    public signal void happened (string what);

    private string? filters_applied;        // what the blocker was last set up with
    private uint menus_pending;
    private uint session_pending;
    private FileMonitor? look;
    private string look_was = "";
    private Gtk.CssProvider private_glass = new Gtk.CssProvider ();
    private const int[] VIOLET = { 92, 48, 122 };

    private const ActionEntry[] ACTIONS = {
        { "new-window", act_new_window }, { "new-private-window", act_new_private },
        { "clear-history", act_clear_history }, { "quit", act_quit },
        { "block-ads", null, null, "true", act_block_ads }, { "show-bookmarks-bar", null, null, "true", act_show_bar },
        { "cover-pictures", null, null, "true", act_covers }, { "keep-bookmarks", null, null, "true", act_keep_bookmarks }, { "keep-videos", null, null, "true", act_keep_videos }, { "save-passwords", null, null, "true", act_save_passwords }, { "save-addresses", null, null, "true", act_save_addresses }, { "check-hub", null, null, "true", act_check_hub }, { "fold-tabs", null, null, "false", act_fold }, { "peek-tabs", null, null, "false", act_peek }, { "tabs-on-top", null, null, "false", act_on_top },
        { "save-history", null, null, "true", act_save_history }, { "restore-session", null, null, "true", act_restore },
        { "search-engine", null, "s", "'DuckDuckGo'", act_engine }, { "extension-notice", act_notice, "(ss)" }
    };

    public App (bool self_test) {
        Object (application_id: "org.redstaros.Online",
                flags: ApplicationFlags.HANDLES_COMMAND_LINE | (self_test ? ApplicationFlags.NON_UNIQUE : 0));
        this.self_test = self_test;
    }

    // ── starting ──

    protected override void startup () {
        base.startup ();
        follow_look ();
        Crimson.glass_pills ();
        load_css ();
        store = new Store (config_file ("browser-data.json"));

        var data = Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online");
        var cache = Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "online");
        if (Environment.get_variable ("REDSTAR_ONLINE_PLAIN") != null)
            printerr ("online: REDSTAR_ONLINE_PLAIN=%s — some of the usual setup left out\n", Environment.get_variable ("REDSTAR_ONLINE_PLAIN"));
        session = make_session (data, cache);
        downloads = new Downloads (this, Environment.get_user_data_dir ());
        downloads.follow (session);
        downloads.added.connect (() => {
            foreach (var w in browsers) w.show_downloads (!self_test && w == browsers.data);
        });
        downloads.completed.connect ((file) => {
            notify_done ("Download finished", file);
            foreach (var w in browsers) w.say ("Downloaded " + file);
            happened ("download");
        });
        downloads.stopped.connect (() => happened ("download stopped"));
        rooms = new Rooms (this, Environment.get_user_data_dir (), Environment.get_user_cache_dir ());
        tint_windows ();
        downloads.bring_back ();

        web_settings = new WebKit.Settings ();
        if (!plain ("settings")) {
            web_settings.enable_developer_extras = true;
            web_settings.enable_back_forward_navigation_gestures = true;
            web_settings.enable_smooth_scrolling = true;
        }
        if (self_test) web_settings.javascript_can_open_windows_automatically = true;
        Playback.begin (web_settings);
        WebKit.WebContext.get_default ().register_uri_scheme ("redstar", (req) => {
            var from = req.get_web_view ().get_root () as BrowserWindow;
            // one not in a window yet can't be told apart: nothing visited is shown to it
            var html = req.get_path () == "extensions" ? Pages.shop (shop, extensions)
                : req.get_path () == "library" ? Pages.library (library.shelf)
                : req.get_path ().has_prefix ("shelf/") ? Pages.shelf (shelves, covers, req.get_path ().substring (6))
                : Pages.start (store, covers, shelves.rack, from == null || from.private_window, from != null ? from.room : null, shop.shown.length, library.shelf.pages ().length, sites.hub);
            req.finish (new MemoryInputStream.from_data (html.data), html.length, "text/html");
        });

        filters = new Filters (cache);
        covers = new Covers (this, cache);
        library = new Library (this, Environment.get_user_data_dir ());
        library.open ();
        shelves = new Shelves (this, Environment.get_user_data_dir ());
        sites = new Sites (this, Environment.get_user_data_dir ());
        offers = new Offers (this, cache);
        dial = new DialRecord (Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online-dial.json"));
        dial.refresh (time_now ());
        extensions = new Ext.Runner (this, cache);
        shop = new Ext.Shop (this);
        keys = new Keys.Desk (this);
        passwords = new Passwords.PasswordDesk (this);
        forms = new Forms.FormDesk (this, Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online-addresses.json"));
        if (!plain ("extensions")) extensions.start ();
        add_action_entries (ACTIONS, this);
        set_keys ();
        sync_actions ();
        extensions.changed.connect (tend_filters);
        if (!self_test && !plain ("filters")) apply_filters ();
        if (!self_test) sites.look_for_hub.begin (24 * 3600);
        if (!self_test) shop.keep_looking ();
    }

    /// Where sites keep what's theirs, for the ordinary windows or for a room.
    public WebKit.NetworkSession make_session (string data, string cache) {
        foreach (unowned string folder in new string[] { data, cache }) {
            DirUtils.create_with_parents (folder, 0700);
            FileUtils.chmod (folder, 0700);         // what's in them signs the person in
        }
        var s = plain ("session") ? WebKit.NetworkSession.get_default () : new WebKit.NetworkSession (data, cache);
        if (!plain ("itp")) s.set_itp_enabled (true);                 // WebKit's tracking prevention
        if (!plain ("cookies")) s.get_cookie_manager ().set_accept_policy (WebKit.CookieAcceptPolicy.NO_THIRD_PARTY);
        // WebKit forgets every sign-in at the end otherwise
        if (!plain ("session")) s.get_cookie_manager ().set_persistent_storage (Path.build_filename (data, "cookies.sqlite"), WebKit.CookiePersistentStorage.SQLITE);
        if (!plain ("favicons")) s.get_website_data_manager ().set_favicons_enabled (true);
        return s;
    }

    private static string config_file (string name) { return Path.build_filename (Environment.get_user_config_dir (), "redstaros", name); }

    /// REDSTAR_ONLINE_PLAIN leaves out some of our WebKit setup, to find which part a problem comes from (WebKit's own
    /// MiniBrowser uses none of it): "all", or a comma list of session (WebKit's default data folders), itp, cookies,
    /// favicons, filters, extensions, settings.
    private static bool plain (string what) {
        var p = Environment.get_variable ("REDSTAR_ONLINE_PLAIN");
        return p != null && (p == "all" || what in p.split (","));
    }

    private void load_css () {
        // both above the glass's own sheet (theme.vala, load_glass)
        var css = new Gtk.CssProvider ();
        css.load_from_resource ("/org/redstaros/Online/online.css");
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 11);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), private_glass, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 12);
    }

    /// Settings → Appearance: light or dark, the accent and high contrast, now and as they change (the glass follows by
    /// itself, theme.vala); and the pointer's size.
    private void follow_look () {
        apply_look ();
        try {
            // (the shell writes a new file and renames it over the old one: the event's file is then the name that's gone)
            var settings = File.new_for_path (config_file ("settings.json"));
            look = settings.monitor_file (FileMonitorFlags.WATCH_MOVES);
            look.changed.connect ((file, other, event) => { if (event != FileMonitorEvent.DELETED && settings.query_exists ()) apply_look (); });
        } catch (Error e) { }       // it then changes the next time the browser starts
    }

    /// A private window's pane is violet whatever tint the person has, so it's never mistaken for an ordinary one, and a room's
    /// is in the room's colour. They're made as every app's window is, at the person's opacity.
    private void tint_windows () {
        int r, g, b, opacity;
        Crimson.Theme.glass_from_settings (out r, out g, out b, out opacity);
        private_glass.load_from_string ("window.online-window.private.glass-look:not(.high-contrast) { background-color: %s; }"
            .printf (Crimson.window_glass_colour (VIOLET[0], VIOLET[1], VIOLET[2], opacity)));
        if (rooms != null) rooms.tint (opacity);
    }

    private void apply_look () {
        tint_windows ();
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        var now = "%d %s %s".printf (mode, accent, Crimson.Theme.high_contrast_from_settings ().to_string ());
        if (now == look_was) return;
        look_was = now;
        dark = mode == Crimson.Mode.DARK;
        Crimson.Theme.apply ();
        // the pointer at the desktop's size, not whatever another desktop's settings say
        int size = int.parse (Environment.get_variable ("XCURSOR_SIZE") ?? "0");
        if (size <= 0) size = large_pointer () ? 48 : 24;
        Gtk.Settings.get_default ().gtk_cursor_theme_size = size;
    }

    private static bool large_pointer () { return desktop_has ("LargeCursor"); }
    /// A switch in the desktop's settings.
    public static bool desktop_has (string name) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (config_file ("settings.json"));
            var o = p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT ? p.get_root ().get_object () : null;
            return o != null && o.get_boolean_member_with_default (name, false);
        } catch (Error e) { return false; }
    }

    /// One of the browser's own keys, as GTK writes them.
    public bool has_key (string accelerator) {
        uint key, other;
        Gdk.ModifierType mods, others;
        if (!Gtk.accelerator_parse (accelerator, out key, out mods)) return true;
        foreach (var action in list_action_descriptions ())
            foreach (var a in get_accels_for_action (action)) if (Gtk.accelerator_parse (a, out other, out others) && other == key && others == mods) return true;
        return false;
    }

    private void set_keys () {
        string[,] keys = {
            { "win.new-tab", "<Control>t" }, { "win.close-tab", "<Control>w <Control>F4" }, { "win.reopen-tab", "<Control><Shift>t" },
            { "win.focus-address", "<Control>l <Alt>d F6" }, { "win.reload", "<Control>r F5" },
            { "win.reload-hard", "<Control><Shift>r <Shift>F5" }, { "win.back", "<Alt>Left Back" }, { "win.forward", "<Alt>Right Forward" }, { "win.home", "<Alt>Home HomePage" },
            { "win.find", "<Control>f" }, { "win.find-next", "<Control>g" }, { "win.find-prev", "<Control><Shift>g" },
            { "win.zoom-in", "<Control>plus <Control>equal <Control>KP_Add" }, { "win.zoom-out", "<Control>minus <Control>KP_Subtract" },
            { "win.zoom-reset", "<Control>0 <Control>KP_0" }, { "win.print", "<Control>p" }, { "win.reader", "F9 <Control><Alt>r" },
            { "win.save-pdf", "<Control>s" }, { "win.inspector", "F12 <Control><Shift>i" }, { "win.bookmark", "<Control>d" }, { "win.pin", "<Control><Shift>d" },
            { "win.keep", "<Control><Shift>s" }, { "win.library", "<Control><Shift>l" }, { "win.dial", "<Control><Shift>h" }, { "win.pass-on", "<Control><Shift>o" }, { "win.explain", "<Control><Shift>e" },
            { "win.next-tab", "<Control>Tab <Control>Page_Down" }, { "win.prev-tab", "<Control><Shift>Tab <Control>Page_Up" },
            { "win.move-tab-back", "<Control><Shift>Page_Up" }, { "win.move-tab-on", "<Control><Shift>Page_Down" },
            { "win.fold-tabs", "F4" }, { "win.fullscreen", "F11" }, { "win.downloads", "<Control>j" }, { "app.new-window", "<Control>n" },
            { "app.new-private-window", "<Control><Shift>n <Control><Shift>p" }, { "app.quit", "<Control>q" }
        };
        for (int i = 0; i < keys.length[0]; i++) set_accels_for_action (keys[i, 0], keys[i, 1].split (" "));
        for (int n = 1; n <= 9; n++) {
            set_accels_for_action ("win.select-tab(%d)".printf (n), { "<Control>%d".printf (n) });
            set_accels_for_action ("win.preset(%d)".printf (n), { "<Alt>%d".printf (n) });
        }
    }

    protected override int command_line (ApplicationCommandLine cl) {
        bool private_window = false, new_window = false, cleared = false;
        string[] urls = {};
        string make_site = "", site_name = "", site_about = "";
        var args = cl.get_arguments ();
        for (int i = 1; i < args.length; i++) {
            if (args[i].has_prefix ("--clear-data=")) { clear_data.begin (args[i].substring (13).split (",")); cleared = true; }
            else if (args[i] == "--private") private_window = true;
            else if (args[i] == "--new-window") new_window = true;
            else if (args[i].has_prefix ("--make-site=")) make_site = cl.create_file_for_arg (args[i].substring (12)).get_path () ?? "";
            else if (args[i].has_prefix ("--site-name=")) site_name = args[i].substring (12);
            else if (args[i].has_prefix ("--site-about=")) site_about = args[i].substring (13);
            else if (args[i].has_prefix ("-")) continue;
            else {
                // a file next to the caller, or what the address bar would make of it
                var f = cl.create_file_for_arg (args[i]);
                var u = f.query_exists () ? f.get_uri () : url_from_input (args[i], store.search_template ());
                if (u != null) urls += u;
            }
        }
        if (self_test) { new SelfTest (this).run.begin (); return 0; }
        if (cleared && urls.length == 0 && !private_window && !new_window) return 0;       // no window for that

        var w = new_window ? null : last_window (private_window);
        if (w == null) {
            // the first ordinary window brings the tabs back, with an address to open too: the ones saved from now on
            // would replace them
            bool first = !private_window && last_window (false) == null;
            w = open_window (private_window);
            if (first && store.settings ().restore_session) {
                bool front = true;
                foreach (var u in store.session ()) { w.add_tab (u, front); front = false; }
            }
            if (urls.length == 0 && w.current == null) w.add_tab (START_URL, true);
        }
        foreach (var u in urls) {
            // a shelf somebody gave
            if (u.has_prefix ("file:") && (u.has_suffix (".cbshelf") || u.has_suffix (".crimsonshelf"))) {
                if (w.current == null) w.add_tab (START_URL, true);
                shelves.receive.begin (w, File.new_for_uri (u));
            } else if (u.has_prefix ("file:") && (u.has_suffix (".cbsite") || u.has_suffix (".crimsonsite"))) {
                if (w.current == null) w.add_tab (START_URL, true);
                sites.receive.begin (w, File.new_for_uri (u));
            } else w.add_tab (u, true);
        }
        w.present ();
        if (make_site != "") sites.make_from (w, make_site, site_name, site_about);
        return 0;
    }

    // ── windows ──

    public BrowserWindow open_window (bool private_window, Room? room = null) {
        var w = new BrowserWindow (this, private_window, room);
        browsers.prepend (w);
        return w;
    }

    /// The ordinary window used last, or a new one.
    public BrowserWindow ordinary_window () {
        var w = last_window (false);
        if (w == null) { w = open_window (false); w.present (); }
        return w;
    }

    public delegate void TabFunc (Tab t);
    public void each_tab (TabFunc f) {
        foreach (var w in browsers.copy ())
            for (int i = 0; i < w.tabs.get_n_pages (); i++) f ((Tab) w.tabs.get_nth_page (i));
    }

    private BrowserWindow? last_window (bool private_window) {
        foreach (var w in browsers) if (w.private_window == private_window && w.room == null) return w;
        return null;
    }

    /// A window came forward: it's the last used, and the desktop may have changed something meanwhile (Settings, an
    /// import). Only then is anything rebuilt: doing it at every change of focus disturbed the menus.
    public void activated (BrowserWindow w) {
        browsers.remove (w);
        browsers.prepend (w);
        if (store.refresh ()) {
            bookmarks_changed ();
            extensions.rest_cordon ();
            tend_filters ();
        }
        w.update ();
    }

    public void window_closing (BrowserWindow w) {
        if (w.room != null) rooms.note ();
        else if (!w.private_window) {
            if (session_pending != 0 && !quitting) dial_note ();      // as they were before it went
            int ordinary = 0;
            foreach (var other in browsers) if (other.ordinary) ordinary++;
            if (ordinary == 1) {                    // the last one: its tabs come back next time
                if (!self_test) session_save ();
                store.flush ();
            } else session_changed ();
        }
        browsers.remove (w);
    }

    public void bookmarks_changed () {
        foreach (var w in browsers) w.rebuild_bookmarks ();
        rebuild_menus ();
    }

    public void pins_changed () {
        tell_own_pages (START_URL, "pins(" + in_script (Pages.pins (store, covers)) + ")");
        foreach (var w in browsers) w.update ();
    }

    /// A page went into the Library, or out of it, or is on its way.
    public void kept_changed () { foreach (var w in browsers) w.update (); }

    /// Text as a script has it.
    private static string in_script (string s) {
        var n = new Json.Node (Json.NodeType.VALUE);
        n.set_string (s);
        return Json.to_string (n, false);
    }

    /// Runs `script` in the tabs that show this page of the browser's own.
    public void tell_own_pages (string page, string script) {
        foreach (var w in browsers) for (int i = 0; i < w.tabs.get_n_pages (); i++) {
            var t = (Tab) w.tabs.get_nth_page (i);
            if (own_page (t.shown_uri) && t.shown_uri.has_prefix (page)) t.view.evaluate_javascript.begin (script, -1, null, null);
        }
    }

    /// Developer mode was turned on or off, and the store has more in it or less.
    public void store_changed () {
        foreach (unowned string page in new string[] { START_URL, STORE_URL }) tell_own_pages (page, "location.reload()");
    }

    /// What a key on one of the browser's own pages asks for. Only those pages are listened to (tab.vala).
    public void own_page_asks (BrowserWindow w, string what) {
        int at = what.index_of_char ('?');
        var with = at < 0 ? null : Uri.unescape_string (what.substring (at + 1));
        if (with == null) return;
        switch (what.substring (0, at)) {
        case "redstar:pin":
            string? title = null;
            foreach (unowned Link l in store.bookmarks ()) if (l.url == with) title = l.title;
            if (title == null) foreach (unowned Link l in store.history (50)) if (l.url == with) { title = l.title; break; }
            store.toggle_pin (with, title);
            pins_changed ();
            break;
        case "redstar:get":
            var l = shop.catalogue.find (with);
            if (l != null) shop.bring.begin (w, l);
            break;
        case "redstar:open":
            var k = library.shelf.find (with);
            if (k != null && w.current != null) { w.current.load (k.file_uri); w.current.view.grab_focus (); }
            break;
        case "redstar:hub":
            if (w.current != null) { w.current.load (HubFolder.URI + with); w.current.view.grab_focus (); }
            break;
        case "redstar:drop":
            drop.begin (w, with);
            break;
        case "redstar:find":
            var ids = new StringBuilder ();
            foreach (var f in library.shelf.search (with, int.MAX, false)) ids.append ((ids.len > 0 ? "," : "") + in_script (f.kept.id));
            tell_own_pages (LIBRARY_URL, "found(" + in_script (with.strip ()) + ",[" + ids.str + "])");
            break;
        case "redstar:shelve": shelves.edit (w, null); break;
        case "redstar:edit-shelf": case "redstar:give-shelf": case "redstar:drop-shelf":
            var s = shelves.rack.find (with);
            if (s == null) break;
            if (what.has_prefix ("redstar:drop")) shelves.drop.begin (w, s);
            else if (s.mine && what.has_prefix ("redstar:edit")) shelves.edit (w, s);
            else if (s.mine) shelves.give.begin (w, s);
            break;
        case "redstar:manage":
            show_extensions (w);
            break;
        }
    }

    private async void drop (BrowserWindow w, string id) {
        var k = library.shelf.find (id);
        if (k == null) return;
        if (!self_test && (yield Crimson.ask (w, "Remove “%s” from the Library?".printf (k.title), "The copy kept on %s is deleted for good.".printf (k.day), { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        library.remove (k);
        tell_own_pages (LIBRARY_URL, "location.reload()");
        kept_changed ();
    }

    /// Where the person is, or in a tab that shows it already.
    public void open_store () {
        var w = ordinary_window ();
        for (int i = 0; i < w.tabs.get_n_pages (); i++) {
            var t = (Tab) w.tabs.get_nth_page (i);
            if (t.shown_uri.has_prefix (STORE_URL)) { w.bring (t); w.present (); return; }
        }
        w.add_tab (STORE_URL, true);
        w.present ();
    }

    /// Fresh menus, when nothing is using the old ones: after the click that asked for it, and later where one is open.
    public void rebuild_menus () {
        sync_actions ();
        if (menus_pending == 0) menus_pending = Idle.add (rebuild_menus_now);
    }

    private bool rebuild_menus_now () {
        menus_pending = 0;
        bool later = false;
        foreach (var w in browsers) if (!w.rebuild_menu ()) later = true;
        if (later) menus_pending = Timeout.add (400, rebuild_menus_now);
        sync_actions ();
        return Source.REMOVE;
    }

    // ── the tabs to bring back next time: kept as they change, so a crash or a power cut doesn't lose them ──

    public void session_changed () {
        if (self_test || session_pending != 0) return;
        session_pending = Timeout.add_seconds (2, () => { session_pending = 0; session_save (); return Source.REMOVE; });
    }

    /// The ordinary windows' tabs, the window used longest ago first; none with "Reopen Tabs at Start" off.
    public void session_save () {
        if (session_pending != 0) { Source.remove (session_pending); session_pending = 0; }
        rooms.note ();
        if (last_window (false) == null) return;    // the last one saved its own as it closed
        if (!quitting) dial_note ();
        string[] urls = {};
        if (store.settings ().restore_session)
            for (unowned var l = browsers.last (); l != null; l = l.prev) {
                if (!l.data.ordinary) continue;
                for (int i = 0; i < l.data.tabs.get_n_pages (); i++) {
                    var at = ((Tab) l.data.tabs.get_nth_page (i)).to_reopen ();
                    if (at != "") urls += at;
                }
            }
        if (string.joinv ("\n", urls) != string.joinv ("\n", store.session ())) store.set_session (urls);
    }

    private bool quitting;
    public static int64 time_now () { return get_real_time () / 1000000; }

    /// For the dial: what's open now, in the ordinary windows.
    public void dial_note () {
        if (!store.settings ().save_history) return;
        string[] urls = {}, titles = {};
        for (unowned var l = browsers.last (); l != null; l = l.prev) {
            if (!l.data.ordinary) continue;
            for (int i = 0; i < l.data.tabs.get_n_pages (); i++) {
                var t = (Tab) l.data.tabs.get_nth_page (i);
                if (t.to_reopen () == "") continue;
                urls += t.to_reopen ();
                titles += t.view.title ?? "";
            }
        }
        dial.note (time_now (), urls, titles);
    }

    // ── extensions' own windows (extension-pages.vala) ──

    private Ext.Manager? manager;
    public void show_extensions (Gtk.Window? over) {
        if (manager == null) {
            manager = new Ext.Manager (this);
            manager.close_request.connect (() => { manager = null; return false; });
        }
        manager.transient_for = over;
        manager.present ();
    }
    public void show_extension_settings (Ext.Extension x) {
        if (x.manifest.options_in_tab) { show_extension_page (x, x.manifest.options); ordinary_window ().present (); }
        else new Ext.PageWindow (this, x, x.manifest.options).present ();
    }
    /// One of its own pages, in a tab. Not in a private window or a room: what it keeps is the same everywhere.
    public Tab show_extension_page (Ext.Extension x, string path, bool front = true) { return ordinary_window ().add_tab (null, front, null, x, path); }

    // ── the blocker, and what's cleared ──

    // Cordon does it (cordon.vala). WebKit's own blocker (filters.c) stands by for the windows where Cordon doesn't work, and
    // while there are none its lists are neither loaded nor fetched.

    private bool filters_needed { get { return store.settings ().block_trackers && !(extensions.cordon_blocks (false) && extensions.cordon_blocks (true)); } }

    private string filters_key () {
        unowned var s = store.settings ();
        if (!filters_needed) return "";
        return s.block_trackers.to_string () + "\n" + (s.allow_sites != null ? string.joinv ("\n", s.allow_sites) : "");
    }

    public void apply_filters () {
        filters_applied = filters_key ();
        filters.apply (filters_needed, store.settings ().allow_sites, null);
        if (!self_test) filters.update (false);
    }

    /// Blocking on or off on a site, in the browser's own list. Cordon has another, which whoever calls this tells as well.
    /// On, it's on there whichever part of the name it was off for, as in Cordon.
    public void set_blocking (string host, bool on) {
        store.set_site_blocking (host, on);
        for (int i = host.index_of_char ('.'); on && i >= 0; i = host.index_of_char ('.', i + 1))
            if (!store.site_blocking (host.substring (i + 1))) store.set_site_blocking (host.substring (i + 1), true);
    }

    /// What may block has changed: Cordon was taken off or allowed elsewhere, or the desktop's Settings changed something.
    private void tend_filters () {
        set_state ("block-ads", store.settings ().block_trackers);
        if (filters_applied != null && filters_key () != filters_applied) apply_filters ();
    }

    /// Site data and the cache, for all time or that of the last `ago` microseconds (Settings → Crimson Online).
    public async void clear_data (string[] what, int64 ago = 0, bool rooms_too = true) {
        WebKit.WebsiteDataTypes types = 0;
        if ("cookies" in what)
            types |= WebKit.WebsiteDataTypes.COOKIES | WebKit.WebsiteDataTypes.LOCAL_STORAGE | WebKit.WebsiteDataTypes.INDEXEDDB_DATABASES
                | WebKit.WebsiteDataTypes.SERVICE_WORKER_REGISTRATIONS | WebKit.WebsiteDataTypes.SESSION_STORAGE | WebKit.WebsiteDataTypes.HSTS_CACHE
                | WebKit.WebsiteDataTypes.DOM_CACHE | WebKit.WebsiteDataTypes.ITP;
        if ("cache" in what) types |= WebKit.WebsiteDataTypes.MEMORY_CACHE | WebKit.WebsiteDataTypes.DISK_CACHE;
        if (types == 0) return;
        hold ();                // until it's done, even with no window open
        try { yield session.get_website_data_manager ().clear (types, ago, null); }
        catch (Error e) { printerr ("online: couldn't clear browsing data: %s\n", e.message); }
        if (rooms_too) yield rooms.clear (types);
        release ();
    }

    public void print_to_file (WebKit.PrintOperation op, string path) {
        op.ref ();                      // it finishes after this returns
        op.finished.connect ((o) => {
            notify_done ("Saved as PDF", Path.get_basename (path));
            happened ("pdf");
            Idle.add (() => { o.unref (); return Source.REMOVE; });
        });
        op.failed.connect ((err) => { Error e = err; printerr ("online: couldn't save %s as PDF: %s\n", path, e.message); });
        op.print ();
    }

    private void notify_done (string what, string file) {
        if (self_test) return;
        var n = new Notification (what);
        n.set_body (file);
        send_notification (null, n);
    }

    // ── actions ──

    private void act_new_window () { var w = open_window (false); w.add_tab (START_URL, true); w.present (); }
    private void act_new_private () { var w = open_window (true); w.add_tab (START_URL, true); w.present (); }
    private void act_clear_history () { store.clear_history (); dial.clear (); covers.tidy (); rebuild_menus (); }
    /// One page out of the history, and everything that's kept because it's in there.
    public void forget_page (string url) { store.forget_visit (url); dial.forget (url); covers.tidy (); rebuild_menus (); }
    /// What the pages took in to be faster, the rooms' too.
    public async void clear_cache () { yield clear_data ({ "cache" }); }
    protected override void shutdown () {
        downloads.leave ();
        library.films.leave ();
        dial.save ();
        base.shutdown ();
    }

    public void act_quit () {
        if (session_pending != 0) dial_note ();
        quitting = true;            // they close one by one: what's left isn't what was open
        foreach (var w in browsers.copy ()) w.close ();
    }

    private void sync_actions () {
        unowned var s = store.settings ();
        set_state ("block-ads", s.block_trackers);
        set_state ("show-bookmarks-bar", s.show_bookmarks_bar);
        set_state ("cover-pictures", s.cover_pictures);
        set_state ("keep-bookmarks", s.keep_bookmarks);
        set_state ("keep-videos", s.keep_videos);
        set_state ("save-passwords", s.save_passwords);
        set_state ("save-addresses", s.save_addresses);
        set_state ("check-hub", s.check_hub);
        set_state ("fold-tabs", s.fold_tabs);
        set_state ("peek-tabs", s.peek_tabs);
        set_state ("tabs-on-top", s.tabs_on_top);
        set_state ("save-history", s.save_history);
        set_state ("restore-session", s.restore_session);
        set_state ("search-engine", s.search_engine);
    }
    private void set_state (string action, Variant state) { ((SimpleAction) lookup_action (action)).set_state (state); }

    private void turn (SimpleAction a, string setting, Variant? on) { store.set_flag (setting, on.get_boolean ()); a.set_state (on); }
    private void act_block_ads (SimpleAction a, Variant? on) {
        turn (a, "BlockTrackers", on);
        extensions.rest_cordon ();
        apply_filters ();
        foreach (var w in browsers) w.update ();
    }
    private void act_show_bar (SimpleAction a, Variant? on) { turn (a, "ShowBookmarksBar", on); foreach (var w in browsers) w.rebuild_bookmarks (); }
    private void act_covers (SimpleAction a, Variant? on) {
        turn (a, "CoverPictures", on);
        covers.tidy ();
        foreach (var w in browsers) for (int i = 0; i < w.tabs.get_n_pages (); i++) {
            var t = (Tab) w.tabs.get_nth_page (i);
            if (t.shown_uri == START_URL) t.view.reload ();
        }
    }
    private void act_keep_bookmarks (SimpleAction a, Variant? on) { turn (a, "KeepBookmarks", on); }
    private void act_keep_videos (SimpleAction a, Variant? on) { turn (a, "KeepVideos", on); }
    private void act_save_passwords (SimpleAction a, Variant? on) { turn (a, "SavePasswords", on); }
    private void act_save_addresses (SimpleAction a, Variant? on) { turn (a, "SaveAddresses", on); }
    private void act_check_hub (SimpleAction a, Variant? on) { turn (a, "CheckHub", on); if (on.get_boolean ()) sites.look_for_hub.begin (3600); }
    private void act_fold (SimpleAction a, Variant? on) { turn (a, "FoldTabs", on); foreach (var w in browsers) w.update (); }
    private void act_peek (SimpleAction a, Variant? on) { turn (a, "PeekTabs", on); foreach (var w in browsers) w.update (); }
    private void act_on_top (SimpleAction a, Variant? on) { turn (a, "TabsOnTop", on); foreach (var w in browsers) w.update (); }
    private void act_save_history (SimpleAction a, Variant? on) { turn (a, "SaveHistory", on); }
    private void act_restore (SimpleAction a, Variant? on) { turn (a, "RestoreSession", on); }
    /// A notification of an extension's was pressed: whose, and which.
    private void act_notice (SimpleAction a, Variant? of) { extensions.notice_pressed (of.get_child_value (0).get_string (), of.get_child_value (1).get_string ()); }
    private void act_engine (SimpleAction a, Variant? name) { store.set_engine (name.get_string ()); a.set_state (name); }
}

int main (string[] args) {
    if ("--version" in args) { print ("redstar-online %s\n", VERSION); return 0; }
    Posix.signal (Posix.Signal.PIPE, Posix.SIG_IGN);
    // Started by the desktop: our messages, and those of WebKit's page processes (they inherit these), go to its log
    // file. A file, never a pipe: a pipe whose reader has gone kills the next writer with SIGPIPE.
    var log = Environment.get_variable ("REDSTAR_ONLINE_LOG");
    if (log != null && log != "") {
        int fd = Posix.open (log, Posix.O_WRONLY | Posix.O_CREAT | Posix.O_APPEND, 0600);
        if (fd >= 0) {
            Posix.dup2 (fd, Posix.STDOUT_FILENO);
            Posix.dup2 (fd, Posix.STDERR_FILENO);
            if (fd > Posix.STDERR_FILENO) Posix.close (fd);
        }
    }
    Environment.set_application_name ("Crimson Online");
    var app = new App ("--self-test" in args);
    int status = app.run (args);
    return app.self_test ? app.exit_status : status;
}

}
