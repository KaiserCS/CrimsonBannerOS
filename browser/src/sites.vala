// SPDX-License-Identifier: GPL-3.0-or-later
// Signed sites (site-model.vala) in the browser: showing them, making them, giving them and taking them in.
namespace Online {

public class Sites : Object {
    public SiteStand stand { get; private set; }
    /// The hub that's shown: the one installed with the browser, or a newer one that was fetched. REDSTAR_ONLINE_HUB is another folder, for
    /// writing and testing it, and with that nothing is fetched.
    public HubFolder hub { get; private set; }
    private HubFolder installed;
    private HubNews? news;
    private unowned App app;
    /// How a tab is set while it shows a site: a second wall behind the policy below, which has no say over calling a server ahead of time.
    private WebKit.Settings shut;
    /// The same as `shut` and as WebKit's own, to change to for a moment (settle).
    private WebKit.Settings shut_too;
    private WebKit.Settings plain = new WebKit.Settings ();
    /// The window that's open to make one, for the self-test.
    public weak SiteMaker? maker;

    // Only what's in the site itself, and no scripts, forms or frames. Links to the web are followed when they're pressed (Tab.decide)
    private const string POLICY = "default-src 'none'; img-src 'self' data:; media-src 'self' data:; font-src 'self' data:; style-src 'self' 'unsafe-inline'; form-action 'none'; base-uri 'none'";

    private const string WORLD = "crimson-sites";
    /// Where the player gets sound and video, which it can't take from a site's own address.
    private MediaDoor.Door door = new MediaDoor.Door ();
    private string media_script;

    public Sites (App app, string data) {
        this.app = app;
        try { media_script = (string) resources_lookup_data ("/org/redstaros/Online/site-media.js", ResourceLookupFlags.NONE).get_data (); }
        catch (Error e) { error ("%s", e.message); }
        door.asked.connect ((site, path, by) => {
            var s = stand.find (site);
            var p = s != null && !s.withdrawn ? s.at (path) : null;
            if (p == null || !plays (p)) MediaDoor.Door.refuse (by); else film.begin (s, p, by);
        });
        var other = Environment.get_variable ("REDSTAR_ONLINE_HUB");
        hub = installed = new HubFolder (other ?? "/usr/share/crimson-online/hub");
        if (other == null && installed.here) news = new HubNews (Path.build_filename (data, "redstaros", "online-hub"));
        choose_hub ();
        stand = new SiteStand (Path.build_filename (data, "redstaros", "online-sites"));
        shut = walled ();
        shut_too = walled ();
        unowned var context = WebKit.WebContext.get_default ();
        context.get_security_manager ().register_uri_scheme_as_display_isolated (SITE_SCHEME);        // the web can't look for what's here
        context.register_uri_scheme (SITE_SCHEME, serve);
    }

    /// A new tab: what brings a site's sound and video to the player. Before the runner settles its scripts (extensions.vala).
    public void follow (Tab t) {
        t.seat.scripts.add (new WebKit.UserScript.for_world (media_script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.END, WORLD, { SITE_SCHEME + "://*/*" }, null));
    }

    private WebKit.Settings walled () {
        var s = new WebKit.Settings ();
        s.enable_developer_extras = app.web_settings.enable_developer_extras;
        s.enable_back_forward_navigation_gestures = app.web_settings.enable_back_forward_navigation_gestures;
        s.enable_smooth_scrolling = app.web_settings.enable_smooth_scrolling;
        s.enable_javascript_markup = false;
        var all = WebKitMore.FeatureList.all ();
        for (size_t i = 0; i < all.length; i++) if (all[i].identifier in new string[] { "LinkPreconnect", "LinkPreconnectEarlyHintsEnabled", "LinkDNSPrefetchEnabled", "LinkPrefetchEnabled" }) WebKitMore.set_feature (s, all[i], false);
        return s;
    }

    /// Sets a tab for the address it's going to.
    public void prepare (WebKit.WebView view, string to) {
        var right = is_site (to) ? shut : app.web_settings;
        shut.hardware_acceleration_policy = app.web_settings.hardware_acceleration_policy;       // (turned off after a crash, playback.vala)
        if (view.get_settings () != right) view.set_settings (right);
    }

    /// Tells WebKit again, once a tab that has shown a site arrives anywhere. Back and Forward can change to a process that was put aside,
    /// which wasn't told of settings changed meanwhile: without this, pages after a site had no scripts, and a site lost its second wall.
    public void settle (WebKit.WebView view, string at) {
        prepare (view, at);
        var right = view.get_settings ();
        var other = right == shut ? shut_too : plain;
        other.hardware_acceleration_policy = right.hardware_acceleration_policy;
        view.set_settings (other);
        view.set_settings (right);
    }

    /// Who's who, as Messenger has it now.
    public Members members () { return new Members (Path.build_filename (Environment.get_user_data_dir (), "redstaros", "messenger")); }

    public static bool is_site (string? url) { return url != null && url.has_prefix (SITE_SCHEME + "://"); }
    /// The site a page is in; null when it isn't here.
    public SignedSite? of (string? url) { return is_site (url) ? stand.find (host (url)) : null; }

    // ── a newer hub ──

    private void choose_hub () {
        if (news == null) return;
        var kept = news.kept ();
        hub = kept.here && kept.made > installed.made ? kept : installed;
    }

    /// Looks for a newer hub if it's `seconds` since the last time, unless that's turned off in the settings.
    public async void look_for_hub (int64 seconds) {
        if (news == null || !app.store.settings ().check_hub || !news.due (seconds)) return;
        try { yield fetch_hub (); } catch (Error e) { message ("the hub: %s", e.message); }
    }
    private async bool fetch_hub () throws Error {
        if (!yield news.look (hub.made)) return false;
        choose_hub ();
        app.each_tab ((t) => { if (HubFolder.has (t.shown_uri) || t.shown_uri == START_URL) t.view.reload (); });
        return true;
    }

    /// The same because somebody asked, so it says what came of it.
    public async void ask_for_hub (Gtk.Window w) {
        if (news == null) return;
        try {
            if (yield fetch_hub ()) yield Crimson.tell (w, "The hub is up to date now", "There was a newer listing, and it's shown.");
            else yield Crimson.tell (w, "The hub is up to date", "There's no newer listing.");
        } catch (Error e) { yield Crimson.tell (w, "The hub couldn't be checked", e.message); }
    }
    /// Whether there's anything to look for: not with a hub of one's own.
    public bool hub_changes { get { return news != null; } }

    // ── showing ──

    private void serve (WebKit.URISchemeRequest req) {
        var s = of (req.get_uri ());
        string path = "";
        try { path = Uri.parse (req.get_uri (), UriFlags.ENCODED).get_path (); } catch (Error e) { }
        if (HubFolder.has (req.get_uri ())) {
            serve_hub (req, path);
            look_for_hub.begin (3600);
            return;
        }
        if (s == null) { answer (req, 404, "text/html", new Bytes (Pages.error (null, "This site isn't on this computer", "Open its file again, or ask whoever gave it to you.").data)); return; }
        if (s.withdrawn) { answer (req, 410, "text/html", new Bytes (Pages.error (null, "“%s” was taken down".printf (s.name), "Its publisher withdrew it on %s.".printf (s.day)).data)); return; }
        // (data/site-media.js asks; no site can have a file of that name)
        if (path == "/.player") { answer (req, 200, "text/plain", new Bytes (door.address ().data)); return; }
        var p = s.at (path);
        if (p == null) { answer (req, 404, "text/html", new Bytes (Pages.error (null, "There's no such page in “%s”".printf (s.name), "The link to it may be wrong.").data)); return; }
        if (s.slow (p)) { show_big.begin (req, s, p); return; }
        // a page that may hold a player may load from where it gets its files, and nowhere else
        var also = "";
        if (type_of (p.path) == "text/html") foreach (var q in s.parts) if (plays (q)) { also = door.address (); break; }
        try { answer (req, 200, type_of (p.path), s.read (p), also); }
        catch (Error e) { answer (req, 500, "text/html", new Bytes (Pages.error (null, "This page can't be shown", e.message).data)); }
    }

    /// A film that's shown for the first time: it's looked through beside the window, which can take some seconds.
    private async void show_big (WebKit.URISchemeRequest req, SignedSite s, SitePart p) {
        Bytes? got = null;
        var wrong = "";
        SourceFunc back = show_big.callback;
        new Thread<void> ("site", () => {
            try { got = s.read (p); } catch (Error e) { wrong = e.message; }
            Idle.add ((owned) back);
        });
        yield;
        if (got != null) answer (req, 200, type_of (p.path), got);
        else answer (req, 500, "text/html", new Bytes (Pages.error (null, "This page can't be shown", wrong).data));
    }

    /// Requests for films that are being looked through, by site and path: once is enough for all of them.
    private HashTable<string, GenericArray<Soup.ServerMessage>> waiting = new HashTable<string, GenericArray<Soup.ServerMessage>> (str_hash, str_equal);

    /// Sound or video for the player.
    private async void film (SignedSite s, SitePart p, Soup.ServerMessage by) {
        var name = s.address + "/" + p.path;
        if (waiting.contains (name)) { waiting[name].add (by); return; }
        Bytes? got = null;
        var all = new GenericArray<Soup.ServerMessage> ();
        all.add (by);
        if (s.slow (p)) {
            waiting[name] = all;
            SourceFunc back = film.callback;
            new Thread<void> ("film", () => {
                try { got = s.read (p); } catch (Error e) { }
                Idle.add ((owned) back);
            });
            yield;
            waiting.remove (name);
        } else try { got = s.read (p); } catch (Error e) { }
        foreach (var one in all) if (got != null) MediaDoor.Door.give (one, got, type_of (p.path)); else MediaDoor.Door.refuse (one);
    }

    private void serve_hub (WebKit.URISchemeRequest req, string path) {
        var file = hub.at (path);
        if (file == null) { answer (req, 404, "text/html", new Bytes (Pages.error (null, "There's no such page in the hub", "The link to it may be wrong.").data)); return; }
        Bytes data;
        try { data = new MappedFile (file, false).get_bytes (); }
        catch (Error e) { answer (req, 500, "text/html", new Bytes (Pages.error (null, "This page can't be shown", e.message).data)); return; }
        answer (req, 200, type_of (file), data);
    }

    private static void answer (WebKit.URISchemeRequest req, int status, string type, Bytes data, string also = "") {
        var reply = new WebKit.URISchemeResponse (new MemoryInputStream.from_bytes (data), (int64) data.length);
        reply.set_status (status, null);
        reply.set_content_type (type);
        var h = new Soup.MessageHeaders (Soup.MessageHeadersType.RESPONSE);
        h.append ("Content-Type", type);
        h.append ("Content-Security-Policy", also == "" ? POLICY : POLICY.replace ("media-src ", "media-src %s ".printf (also)));
        h.append ("X-Content-Type-Options", "nosniff");
        h.append ("Referrer-Policy", "no-referrer");
        h.append ("X-DNS-Prefetch-Control", "off");
        reply.set_http_headers ((owned) h);
        req.finish_with_response (reply);
    }

    private static bool plays (SitePart p) { return type_of (p.path).has_prefix ("audio/") || type_of (p.path).has_prefix ("video/"); }

    private static string type_of (string file) {
        string[,] types = { { ".html", "text/html" }, { ".htm", "text/html" }, { ".css", "text/css" }, { ".txt", "text/plain" }, { ".svg", "image/svg+xml" }, { ".png", "image/png" },
            { ".jpg", "image/jpeg" }, { ".jpeg", "image/jpeg" }, { ".gif", "image/gif" }, { ".webp", "image/webp" }, { ".avif", "image/avif" }, { ".ico", "image/x-icon" }, { ".woff2", "font/woff2" }, { ".woff", "font/woff" },
            { ".ttf", "font/ttf" }, { ".otf", "font/otf" }, { ".mp4", "video/mp4" }, { ".m4v", "video/mp4" }, { ".webm", "video/webm" }, { ".ogv", "video/ogg" },
            { ".mp3", "audio/mpeg" }, { ".ogg", "audio/ogg" }, { ".oga", "audio/ogg" }, { ".opus", "audio/ogg" }, { ".m4a", "audio/mp4" }, { ".flac", "audio/flac" }, { ".wav", "audio/wav" }, { ".vtt", "text/vtt" } };
        for (int i = 0; i < types.length[0]; i++) if (file.down ().has_suffix (types[i, 0])) return types[i, 1];
        return "application/octet-stream";
    }

    /// Whether an address asks for something to save, not to show.
    public bool to_save (string url) {
        if (HubFolder.has (url)) {
            var file = hub.at (path_of (url));
            return file != null && type_of (file) == "application/octet-stream";
        }
        var s = of (url);
        var p = s != null ? s.at (path_of (url)) : null;
        return p != null && type_of (p.path) == "application/octet-stream";
    }
    private static string path_of (string url) { try { return Uri.parse (url, UriFlags.ENCODED).get_path (); } catch (Error e) { return ""; } }

    public async void save_part (Gtk.Window w, string url) {
        var s = of (url);
        var p = s != null ? s.at (path_of (url)) : null;
        var file = HubFolder.has (url) ? hub.at (path_of (url)) : null;
        if (p == null && file == null) return;
        var d = new Gtk.FileDialog ();
        d.title = "Save a File from “%s”".printf (s != null ? s.name : "Intranet Hub");
        d.initial_name = Path.get_basename (p != null ? p.path : file);
        File f;
        try { f = yield d.save (w, null); } catch (Error e) { return; }     // cancelled
        try {
            var data = p != null ? s.read (p) : new MappedFile (file, false).get_bytes ();
            yield f.replace_contents_bytes_async (data, null, false, FileCreateFlags.REPLACE_DESTINATION, null, null);
        } catch (Error e) { yield Crimson.tell (w, "The file wasn't saved", e.message); }
    }

    // ── whose it is ──

    /// Who signed it, as far as that can be told.
    public string hand (SignedSite s) {
        var m = members ();
        if (s.key == m.key) return "Signed by you.";
        var known = m.known (s.key);
        if (known != null) return "Signed by %s, who is in the members' directory.".printf (known);
        var by = s.by != "" ? "somebody who goes by “%s”".printf (s.by) : "somebody who gave no name";
        if (s.by != "" && m.taken (s.by, s.key)) return "Signed by %s, but not with the key the members' directory has for that name.".printf (by);
        return "Signed by %s, who isn't in the members' directory here.".printf (by);
    }
    /// What to compare, for one whose name nobody vouches for.
    private string ask_them (SignedSite s) {
        var m = members ();
        return s.key == m.key || m.known (s.key) != null ? "" : " Ask them, by some other way than the file came, whether their fingerprint in Messenger is %s.".printf (s.words);
    }
    private static string holds (SignedSite s) {
        if (s.withdrawn) return "Its publisher took it down, and it's empty.";
        return "%s, %s.".printf (s.parts.length == 1 ? "1 file" : "%d files".printf (s.parts.length), format_size (s.size));
    }

    public async void about (BrowserWindow w, SignedSite s) {
        // (with another Messenger key than it was signed with, it would be another site)
        bool own = stand.folder_of (s) != null && s.key == members ().key;
        string[] keys = { "Close", "Remove…" };
        if (own) keys += "New Edition…";
        keys += "Give…";
        var words = "%s%s%s\n\nEdition of %s. %s".printf (s.about != "" ? s.about + "\n\n" : "", hand (s), ask_them (s), s.day, holds (s));
        if (ask_them (s) == "") words += "\n\nFingerprint: " + s.words;
        int answer = yield Crimson.ask (w, s.name, words, keys, 0, keys.length - 1, false);
        if (answer <= 0) return;
        if (keys[answer] == "Give…") yield give (w, s);
        else if (keys[answer] == "Remove…") yield drop (w, s);
        else make (w, s);
    }

    // ── making and giving ──

    public void make (BrowserWindow w, SignedSite? old) {
        var me = members ();
        if (me.key == "") {
            Crimson.tell.begin (w, "Set up Messenger first", "A site is signed with your Messenger key, so that readers can tell it's yours. Open Messenger, give it your name, and come back.");
            return;
        }
        new SiteMaker (app, w, old, me).present ();
    }

    /// The same for a folder another program made (Site Builder): a new edition, if a site of this person's is made from it already.
    /// The window asks as ever, and nothing is signed until they press its button.
    public void make_from (BrowserWindow w, string folder, string name, string about) {
        SignedSite? old = null;
        var key = members ().key;
        for (int i = 0; i < stand.all ().length; i++) {
            var s = stand.all ()[i];
            if (s.key == key && stand.folder_of (s) == folder) old = s;
        }
        // (one that was open is about another folder)
        if (maker != null) maker.close ();
        maker = null;
        make (w, old);
        if (maker == null) return;
        maker.look_in (folder);
        maker.write (name.strip () != "" || old == null ? name : old.name, about.strip () != "" || old == null ? about : old.about);
    }

    internal async SignedSite publish (SignedSite s, string folder, Members me) throws Error {
        var done = yield stand.publish (s, folder, me);
        app.rebuild_menus ();
        return done;
    }

    public async void give (Gtk.Window w, SignedSite s) {
        var d = new Gtk.FileDialog ();
        d.title = "Give a Site";
        d.initial_name = LibraryShelf.file_name (s.name) + ".cbsite";
        File f;
        try { f = yield d.save (w, null); } catch (Error e) { return; }     // cancelled
        try {
            yield File.new_for_path (stand.file_of (s)).copy_async (f, FileCopyFlags.OVERWRITE | FileCopyFlags.TARGET_DEFAULT_PERMS, Priority.DEFAULT, null, null);
            yield Crimson.tell (w, "“%s” is ready to give".printf (s.name), "Send the file “%s” any way you like. Anybody who has it can read it and pass it on.".printf (f.get_basename ()));
        } catch (Error e) { yield Crimson.tell (w, "The site wasn't saved as a file", e.message); }
    }

    // ── taking one in ──

    public async void choose (BrowserWindow w) {
        var d = new Gtk.FileDialog ();
        d.title = "Open a Site";
        var kinds = new GLib.ListStore (typeof (Gtk.FileFilter));
        var kind = new Gtk.FileFilter ();
        kind.name = "Signed sites (.cbsite)";
        kind.add_suffix ("cbsite");
        kind.add_suffix ("crimsonsite");      // before .cbsite, and the hub's
        kinds.append (kind);
        d.filters = kinds;
        try { yield receive (w, yield d.open (w, null)); } catch (Error e) { }      // cancelled
    }

    public async SignedSite? receive (BrowserWindow w, File f) {
        try {
            var path = f.get_path ();
            if (path == null) throw new SiteTrouble.UNREADABLE ("Save it on this computer first.");
            var s = SignedSite.open (path);
            var before = stand.find (s.address);
            if (before == null || before.made < s.made) {
                var words = "%s%s\n\nEdition of %s. %s%s".printf (hand (s), ask_them (s), s.day, holds (s), before != null ? " It takes the place of the one of %s.".printf (before.day) : "");
                if (!app.self_test && (yield Crimson.ask (w, "Keep the site “%s”?".printf (s.name), words, { "Cancel", "Keep It" }, 0, 1, false)) != 1) return null;
            }
            // (what's kept is read again, in case the file changed while the question was up)
            var sign = s.address;
            w.set_cursor_from_name ("progress");
            try { s = yield stand.take (path); } finally { w.set_cursor (null); }
            if (s.address != sign) { stand.remove (s); throw new SiteTrouble.FORGED ("The file changed while it was being opened."); }
            app.rebuild_menus ();
            w.add_tab (s.uri, true);
            return s;
        } catch (Error e) {
            if (app.self_test) printerr ("online: a site: %s\n", e.message);
            else yield Crimson.tell (w, "That site can't be opened", e.message);
            return null;
        }
    }

    public async void drop (BrowserWindow w, SignedSite s) {
        if (!app.self_test && (yield Crimson.ask (w, "Remove “%s” from this computer?".printf (s.name),
            stand.folder_of (s) != null ? "Your folder of pages stays, and so do the copies you gave. A site made from the folder again is a new one, with another address." : "You'd need its file again to bring it back.",
            { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        try { stand.remove (s); } catch (Error e) { yield Crimson.tell (w, "Not all of it was removed", e.message); }
        app.each_tab ((t) => { if (t.shown_uri.has_prefix (s.uri)) t.load (START_URL); });
        app.rebuild_menus ();
    }
}

/// Choosing the folder a site is made from, and what it's called.
public class SiteMaker : Gtk.Window {
    private unowned App app;
    private SignedSite site;
    private Members me;
    private string? folder;
    private bool busy;
    private Gtk.Entry name_box = new Gtk.Entry ();
    private Gtk.Entry about_box = new Gtk.Entry ();
    private Gtk.Label found = Crimson.muted ("");
    private Gtk.Button done = Crimson.pill ("Sign and Save", true);

    public SiteMaker (App app, BrowserWindow over, SignedSite? old, Members me) {
        Object (application: app, transient_for: over, title: old == null ? "Make a Site" : "A New Edition", default_width: 560, default_height: 480);
        this.app = app;
        this.me = me;
        app.sites.maker = this;
        site = new SignedSite ();
        if (old != null) {
            site.id = old.id;
            name_box.text = old.name;
            about_box.text = old.about;
        }

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        var pick = Crimson.pill ("Choose a Folder…");
        pick.halign = Gtk.Align.START;
        pick.clicked.connect (() => choose.begin ());
        found.xalign = 0;
        found.wrap = true;
        page.append (Crimson.kicker ("The folder of pages"));
        page.append (pick);
        page.append (found);
        page.append (field (name_box, "Name of the site"));
        page.append (field (about_box, "What it's about"));
        var signed = Crimson.muted ("Signed as %s, with your Messenger key. Your fingerprint is %s.".printf (me.name != "" ? me.name : "yourself", SignedSite.words_of (me.key)));
        var open = Crimson.muted ("Anybody who gets the file can read all of it. Photos can say where they were taken.");
        foreach (var l in new Gtk.Label[] { signed, open }) { l.xalign = 0; l.wrap = true; page.append (l); }

        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = page;
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (close);
        done.clicked.connect (() => keep.begin ());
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
        close_request.connect (() => busy);
        look_in (old != null ? app.sites.stand.folder_of (old) : null);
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

    private async void choose () {
        var d = new Gtk.FileDialog ();
        d.title = "Choose the Folder of Pages";
        try { look_in ((yield d.select_folder (this, null)).get_path ()); } catch (Error e) { }     // cancelled
    }

    /// What would go into the site, before anything is signed.
    public void look_in (string? path) {
        folder = null;
        if (path == null) found.label = "Its front page is index.html. Everything in the folder goes into the site.";
        else try {
            int left_out;
            int64 size;
            int n = SignedSite.gather (path, out left_out, out size).length;
            folder = path;
            found.label = "%s: %s, %s.%s".printf (Path.get_basename (path), n == 1 ? "1 file" : "%d files".printf (n), format_size (size),
                left_out > 0 ? " Left out: %d hidden, linked or script %s, or with a name that isn't allowed.".printf (left_out, left_out == 1 ? "file" : "files") : "");
            if (name_box.text == "") name_box.text = Path.get_basename (path);
        } catch (Error e) { found.label = e.message; }
        check ();
    }

    private void check () { done.sensitive = folder != null && name_box.text.strip () != ""; }

    /// Signs it and takes it in. That's a while for a folder of films, and the window stays until it's done.
    public async void keep () {
        site.name = name_box.text.strip ();
        site.about = about_box.text.strip ();
        var before = found.label;
        found.label = "Signing and saving…";
        busy = true;
        child.sensitive = false;
        SignedSite? s = null;
        Error? wrong = null;
        try { s = yield app.sites.publish (site, folder, me); } catch (Error e) { wrong = e; }
        busy = false;
        child.sensitive = true;
        found.label = before;
        if (s != null) {
            var w = transient_for as BrowserWindow;
            close ();
            if (w != null) w.show_own (s.uri);
        } else Crimson.tell.begin (this, "The site wasn't made", wrong.message);
    }

    /// For the self-test.
    public void write (string name, string about) { name_box.text = name; about_box.text = about; }
    public string says { get { return found.label; } }
    public string named { owned get { return name_box.text + "|" + about_box.text; } }
}

}
