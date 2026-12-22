// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Online's own runner for extensions in the standard format, until WebKitGTK has one that a browser can use. What
// ships with the system is in EXTENSIONS_DIR, one folder each, and does nothing until the person adds it. In developer mode
// the person's own, from any folder, run too, inside the same walls.
//
// How they're kept apart:
//   • An extension's scripts in a page run in a world of their own (WebKit's), so the page can't see or change them, nor
//     can another extension's.
//   • Its own pages (background, popup, settings) have an address nothing else can open, no part in the person's cookies
//     or logins, and may only load code from the extension's folder and data from sites it was allowed.
//   • Its scripts hold no authority. All they ask for comes through a door (Door) that knows which extension and which
//     tab it belongs to, whatever the message says, and is checked against the manifest and the person's choices here.
//   • Every tab has its own doors, so one opened to a site never answers for another, and a private window has none
//     unless the person allowed that extension there.
namespace Online.Ext {

public const string SCHEME = "crimson-extension";
private const string EXTENSIONS_DIR = "/usr/share/crimson-online/extensions";
private const string BACKGROUND = "_crimson_background.html";

public class Extension : Object {
    /// Its folder's name, which is its name for good.
    public string id { get; construct; }
    public string root { get; construct; }
    public Manifest? manifest;
    /// Why it can't be used, for the person; null when it can.
    public string? problem;
    public Choice choice;
    /// Its pages' address: new each time the browser starts, so a site can't tell who has it.
    public string house = Uuid.string_random ();
    public string base_uri { owned get { return SCHEME + "://" + house + "/"; } }
    public string world { owned get { return "crimson-" + id; } }
    public string badge = "";
    public string title = "";
    public WebKit.WebView? background;
    public int crashes;
    /// All its own pages that are open, the background too.
    public GenericArray<WebKit.WebView> pages = new GenericArray<WebKit.WebView> ();
    public GenericArray<WebKit.UserContentFilter> filters = new GenericArray<WebKit.UserContentFilter> ();
    public bool filters_made;
    private HashTable<string, Shelf> shelves = new HashTable<string, Shelf> (str_hash, str_equal);

    public Extension (string id, string root, Choice choice) {
        Object (id: id, root: root);
        this.choice = choice;
        read_again ();
    }

    /// The person's own, from a folder they chose: nobody has reviewed it.
    public bool own { get { return Choices.is_own (id); } }

    public void read_again () {
        manifest = null;
        problem = null;
        filters.length = 0;
        filters_made = false;
        crashes = 0;
        badge = "";
        try { manifest = new Manifest (root); title = manifest.name; }
        catch (Error e) { problem = e.message; }
    }

    /// Added, usable, and what it asks for is what the person agreed to.
    public bool running { get { return problem == null && choice.on && choice.covers (manifest); } }
    public bool waiting { get { return problem == null && choice.on && !choice.covers (manifest); } }
    public string name { owned get { if (manifest != null) return manifest.name; return own ? Path.get_basename (root) : id; } }
    public string? icon_file () { return manifest != null && manifest.icon != null ? file_in (root, Uri.escape_string (manifest.icon, "/")) : null; }

    private static string data_dir (string id) { return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online-extensions", id); }

    public Shelf shelf (string area) {
        if (!shelves.contains (area))
            shelves[area] = new Shelf (area == "session" ? null : Path.build_filename (data_dir (id), area + ".json"), !manifest.has ("unlimitedStorage") || area == "session");
        return shelves[area];
    }

    public void forget_data () {
        shelves.remove_all ();
        foreach (unowned string area in new string[] { "local", "sync" }) FileUtils.unlink (Path.build_filename (data_dir (id), area + ".json"));
        DirUtils.remove (data_dir (id));
    }

    public string? read (string path) {
        var file = file_in (root, path);
        string text;
        try { if (file == null) return null; FileUtils.get_contents (file, out text); if (!text.validate ()) return null; }
        catch (Error e) { return null; }
        return text;
    }
}

/// What a message is answered with, once.
private class Answer : Object {
    private WebKit.ScriptMessageReply? reply;
    private JSC.Context context;
    public Answer (WebKit.ScriptMessageReply reply, JSC.Value from) { this.reply = reply; context = from.get_context (); }
    public void give (string? json) { reply.return_value (new JSC.Value.string (context, json ?? "")); reply = null; }
    public void refuse (string why) { reply.return_error_message (why); reply = null; }
}

/// A message an extension sent, while the places it went to think about it.
private class Question : Object {
    public Extension ext;
    public GenericArray<unowned WebKit.WebView> asked = new GenericArray<unowned WebKit.WebView> ();
    public bool heard;
    public string? value;
    public string? failed;
    public bool settled;
    public SourceFunc? resume;

    public void settle () {
        if (settled) return;
        settled = true;
        if (resume != null) Idle.add ((owned) resume);
    }

    /// One place has nothing to say, or isn't there any more.
    public void without (WebKit.WebView view) { if (asked.remove (view) && asked.length == 0) settle (); }
}

/// The one way from an extension's scripts to the browser: made for one extension in one tab, or in one page of its own.
private class Door : Object {
    public weak Runner runner;
    public Extension ext;
    public weak Tab? tab;                   // null: one of its own pages
    public unowned WebKit.WebView? view;    // that page
    private WebKit.UserContentManager ucm;
    public string name { owned get { return "crimson_" + ext.id; } }
    public string? world { owned get { return tab != null ? ext.world : null; } }

    public Door (Runner runner, Extension ext, WebKit.UserContentManager ucm, Tab? tab, WebKit.WebView? view) {
        this.runner = runner; this.ext = ext; this.ucm = ucm; this.tab = tab; this.view = view;
        Signal.connect_object (ucm, "script-message-with-reply-received::" + name, (Callback) got, this, 0);
        ucm.register_script_message_handler_with_reply (name, world);
    }

    public void shut () {
        ucm.unregister_script_message_handler (name, world);
        SignalHandler.disconnect_matched (ucm, SignalMatchType.DATA, 0, 0, null, null, this);
    }

    private static bool got (WebKit.UserContentManager ucm, JSC.Value value, WebKit.ScriptMessageReply reply, Door self) {
        self.runner.hear.begin (self, value.is_string () ? value.to_string () : "", new Answer (reply, value));
        return true;
    }
}

/// A tab's place for extensions: its own scripts, doors and rules.
public class Seat : Object {
    public WebKit.UserContentManager ucm = new WebKit.UserContentManager ();
    public weak Tab? tab;
    public int number;
    /// Extensions opened from the toolbar on the page in the tab, by id: the site they may see until it's left.
    public HashTable<string, string> lent = new HashTable<string, string> (str_hash, str_equal);
    /// The browser's own scripts for pages (security keys): no extension's, and always there.
    public GenericArray<WebKit.UserScript> scripts = new GenericArray<WebKit.UserScript> ();
    internal GenericArray<Door> doors = new GenericArray<Door> ();
    internal GenericArray<WebKit.UserContentFilter> filters = new GenericArray<WebKit.UserContentFilter> ();
    private static int last = 0;
    public Seat () { number = ++last; }
}

public class Runner : Object {
    public GenericArray<Extension> all = new GenericArray<Extension> ();
    public Choices choices;
    /// Something to show has changed: which are on, a badge, a site.
    public signal void changed ();

    private unowned App app;
    private string shim;
    private WebKit.NetworkSession? session;         // their own pages': kept in memory, and none of the person's
    private WebKit.Settings settings = new WebKit.Settings ();
    private WebKit.UserContentFilterStore rule_store;
    private HashTable<string, Question> questions = new HashTable<string, Question> (str_hash, str_equal);

    public Runner (App app, string cache) {
        this.app = app;
        shim = (string) resources_lookup_data_or_die ("/org/redstaros/Online/ext-shim.js").get_data ();
        choices = new Choices (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "online-extensions.json"));
        settings.enable_developer_extras = true;
        // someone is writing one: what it says and what goes wrong in it, where they'll see it
        settings.enable_write_console_messages_to_stdout = Environment.get_variable ("REDSTAR_ONLINE_EXTENSIONS") != null;
        var rules = Path.build_filename (cache, "extension-rules");
        DirUtils.create_with_parents (rules, 0700);
        rule_store = new WebKit.UserContentFilterStore (rules);
        unowned var context = WebKit.WebContext.get_default ();
        context.get_security_manager ().register_uri_scheme_as_secure (SCHEME);
        context.get_security_manager ().register_uri_scheme_as_display_isolated (SCHEME);
        context.get_security_manager ().register_uri_scheme_as_cors_enabled (SCHEME);       // its own modules; `serve` turns others away
        context.register_uri_scheme (SCHEME, serve);
    }

    private static Bytes resources_lookup_data_or_die (string path) {
        try { return resources_lookup_data (path, ResourceLookupFlags.NONE); } catch (Error e) { error ("%s", e.message); }
    }

    /// Finds what's on this computer and starts what's on. REDSTAR_ONLINE_EXTENSIONS is another folder, for writing and
    /// testing them.
    public void start () {
        var dir = Environment.get_variable ("REDSTAR_ONLINE_EXTENSIONS") ?? EXTENSIONS_DIR;
        var names = new GenericArray<string> ();
        try {
            var d = Dir.open (dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) if (good_id (n) && FileUtils.test (Path.build_filename (dir, n, "manifest.json"), FileTest.EXISTS)
                && !Choices.is_own (n)) names.add (n);
        } catch (Error e) { }           // none here
        names.sort (strcmp);
        for (int i = 0; i < names.length; i++) {
            var x = new Extension (names[i], Path.build_filename (dir, names[i]), choices.of (names[i]));
            if (x.problem != null) printerr ("online: extension %s: %s\n", x.id, x.problem);
            all.add (x);
        }
        if (choices.developer) list_own ();
        for (int i = 0; i < all.length; i++) if (all[i].running) wake (all[i], "startup");
    }

    private void list_own () {
        var ids = choices.own ();
        for (int i = 0; i < ids.length; i++) if (find (ids[i]) == null) all.add (new Extension (ids[i], choices.of (ids[i]).folder, choices.of (ids[i])));
    }

    // ── developer mode: the person's own extensions ──

    /// Turned off, their own stop and leave the list. What was chosen for them, and what they kept, waits for it to come
    /// back on.
    public void set_developer (bool on) throws Error {
        if (choices.developer == on) return;
        choices.developer = on;
        try { choices.save (); } catch (Error e) { choices.developer = !on; throw e; }
        if (on) {
            list_own ();
            for (int i = 0; i < all.length; i++) if (all[i].own && all[i].running) wake (all[i], "startup");
        } else for (int i = all.length - 1; i >= 0; i--) if (all[i].own) { stop (all[i]); all.remove_index (i); }
        settle_all ();
    }

    /// Reads the extension in `folder`. It's in no list and does nothing until `add`.
    public Extension open_own (string folder) throws Error {
        if (!choices.developer) throw new IOError.PERMISSION_DENIED ("Developer mode is off");
        var real = Posix.realpath (folder);
        if (real == null) throw new IOError.NOT_FOUND ("That folder can't be opened");
        var id = Choices.own_id (real);
        if (find (id) != null) throw new IOError.EXISTS ("%s is already here", find (id).name);
        if (!FileUtils.test (Path.build_filename (real, "manifest.json"), FileTest.EXISTS)) throw new IOError.NOT_FOUND ("There's no manifest.json in that folder");
        var choice = new Choice ();
        choice.folder = real;
        var x = new Extension (id, real, choice);
        if (x.problem != null) throw new IOError.FAILED ("%s", x.problem);
        return x;
    }

    /// Reads one of the person's own again, after they've changed it. It starts afresh, and keeps its data. If it asks
    /// for more now, it waits.
    public void reload (Extension x) {
        if (!x.own || !all.find (x)) return;
        stop (x);
        x.read_again ();
        if (x.running) wake (x, "installed", "{\"reason\":\"update\"}");
        settle_all ();
    }

    private static bool good_id (string s) {
        for (int i = 0; i < s.length; i++) if (!s[i].islower () && !s[i].isdigit () && s[i] != '-') return false;
        return s != "" && s.length <= 64;
    }

    public Extension? find (string id) {
        for (int i = 0; i < all.length; i++) if (all[i].id == id) return all[i];
        return null;
    }

    /// Runs in this kind of window.
    public bool shown_in (Extension x, bool private_window) { return x.running && (!private_window || x.choice.in_private); }

    // ── what the person chooses ──

    /// Adds it, agreeing to all it asks for now. It sees no site until one is allowed.
    public void add (Extension x) throws Error {
        bool update = x.waiting, fresh = find (x.id) == null;
        if (x.own && !choices.developer) throw new IOError.PERMISSION_DENIED ("Developer mode is off");
        var before = x.choice.agreed;
        x.choice.on = true;
        x.choice.agreed = x.manifest.asks ();
        if (fresh) choices.put (x.id, x.choice);
        try { choices.save (); } catch (Error e) {
            x.choice.on = update;
            x.choice.agreed = before;
            if (fresh) choices.forget (x.id);
            throw e;
        }
        if (fresh) all.add (x);
        wake (x, "installed", update ? "{\"reason\":\"update\"}" : "{\"reason\":\"install\"}");
        settle_all ();
    }

    /// Takes it off, with all it kept. The person's own leaves the list too. Their folder isn't touched.
    public void remove (Extension x) throws Error {
        x.choice.on = false;
        try { choices.save (); } catch (Error e) { x.choice.on = true; throw e; }
        stop (x);
        x.choice.everywhere = x.choice.in_private = false;
        x.choice.agreed = {};
        x.choice.sites.length = 0;
        x.forget_data ();
        if (x.own) { all.remove (x); choices.forget (x.id); }
        choices.save ();
        settle_all ();
    }

    public void allow_site (Extension x, string site, bool on) throws Error {
        if (!Pattern.is_host (site) || x.choice.has_site (site) == on) return;
        if (on) x.choice.sites.add (site); else x.choice.sites.remove (find_in (x.choice.sites, site));
        widened (x);
    }

    public void allow_everywhere (Extension x, bool on) throws Error { x.choice.everywhere = on; widened (x); }
    public void allow_private (Extension x, bool on) throws Error { x.choice.in_private = on; choices.save (); settle_all (); }

    private static unowned string find_in (GenericArray<string> list, string s) {
        uint i;
        list.find_with_equal_func (s, str_equal, out i);
        return list[i];
    }

    private void widened (Extension x) throws Error {
        // what's left of a page opened with the old choice mustn't go on answering
        app.each_tab ((t) => t.seat.lent.remove (x.id));
        if (x.running) wake (x, null);          // its pages' reach is fixed as they load
        settle_all ();
        choices.save ();
    }

    /// May `x` see the page in `t` now?
    private bool may_see (Extension x, Tab t) {
        var at = t.shown_uri;
        return x.choice.may_see (x.manifest, at) || t.seat.lent[x.id] != null && t.seat.lent[x.id] == Choice.site_of (at) && at.has_prefix ("http");
    }

    /// The person opened it from the toolbar over `t`.
    public void opened_on (Extension x, Tab t) {
        var at = t.shown_uri;
        if (x.manifest.has ("activeTab") && at.has_prefix ("http")) t.seat.lent[x.id] = Choice.site_of (at);
        if (x.manifest.popup == null) tell (x, "clicked", "[" + object_text (tab_info (x, t)) + "]");
    }

    // ── tabs ──

    /// Gives a tab its scripts, doors and rules, as things are now. Pages already open keep what they had until they're
    /// loaded again, but a door that's shut is shut at once.
    public void settle (Seat seat, bool private_window) {
        var ucm = seat.ucm;
        ucm.remove_all_scripts ();
        for (int i = 0; i < seat.scripts.length; i++) ucm.add_script (seat.scripts[i]);
        ucm.remove_all_style_sheets ();
        for (int i = 0; i < seat.doors.length; i++) seat.doors[i].shut ();
        seat.doors.length = 0;
        for (int i = 0; i < seat.filters.length; i++) ucm.remove_filter (seat.filters[i]);
        seat.filters.length = 0;
        for (int i = 0; i < all.length; i++) {
            var x = all[i];
            if (!shown_in (x, private_window)) { seat.lent.remove (x.id); continue; }
            seat.doors.add (new Door (this, x, ucm, seat.tab, null));
            inject (x, ucm);
            for (int k = 0; k < x.filters.length; k++) { ucm.add_filter (x.filters[k]); seat.filters.add (x.filters[k]); }
        }
    }

    private void settle_all () {
        app.each_tab ((t) => settle (t.seat, t.in_private));
        changed ();
    }

    private void inject (Extension x, WebKit.UserContentManager ucm) {
        var m = x.manifest;
        string[] reach = {};
        for (int i = 0; i < m.scripts.length; i++) foreach (var s in x.choice.narrowed (m.scripts[i].matches)) reach += s;
        if (reach.length == 0) return;          // (an empty list would mean every page to WebKit)
        ucm.add_script (new WebKit.UserScript.for_world (shim_for (x, "content"), WebKit.UserContentInjectedFrames.ALL_FRAMES,
            WebKit.UserScriptInjectionTime.START, x.world, reach, null));
        for (int i = 0; i < m.scripts.length; i++) {
            var one = m.scripts[i];
            var on = x.choice.narrowed (one.matches);
            if (on.length == 0) continue;
            string[] not = {};
            for (int k = 0; k < one.excludes.length; k++) foreach (var s in one.excludes[k].for_webkit (null)) not += s;
            var frames = one.all_frames ? WebKit.UserContentInjectedFrames.ALL_FRAMES : WebKit.UserContentInjectedFrames.TOP_FRAME;
            for (int k = 0; k < one.css.length; k++) {
                var text = x.read (one.css[k]);
                if (text != null) ucm.add_style_sheet (new WebKit.UserStyleSheet.for_world (text, frames, WebKit.UserStyleLevel.AUTHOR, x.world, on, not.length > 0 ? not : null));
                else missing (x, one.css[k]);
            }
            for (int k = 0; k < one.js.length; k++) {
                var text = x.read (one.js[k]);
                if (text != null) ucm.add_script (new WebKit.UserScript.for_world (text, frames,
                    one.at_start ? WebKit.UserScriptInjectionTime.START : WebKit.UserScriptInjectionTime.END, x.world, on, not.length > 0 ? not : null));
                else missing (x, one.js[k]);
            }
        }
    }

    private static void missing (Extension x, string file) { printerr ("online: extension %s: can't read %s\n", x.id, file); }

    /// The API with what this extension is told about itself.
    private string shim_for (Extension x, string kind) {
        var info = new Json.Object ();
        info.set_string_member ("id", x.id);
        info.set_string_member ("base", x.base_uri);
        info.set_string_member ("kind", kind);
        info.set_string_member ("language", language ());
        try {
            var p = new Json.Parser ();
            p.load_from_data (x.manifest.text);
            info.set_member ("manifest", p.get_root ().copy ());
        } catch (Error e) { }
        if (x.manifest.messages != null) info.set_object_member ("messages", x.manifest.messages);
        return shim + "('crimson_" + x.id + "'," + object_text (info) + ");";
    }

    private static string language () {
        foreach (unowned string l in Intl.get_language_names ()) if (!("." in l) && !("@" in l) && l != "C") return l.replace ("_", "-");
        return "en";
    }

    /// The tab went to a page: what was lent for the last one is over, and it won't answer what it was asked.
    public void went (Tab t) {
        forget (t.view);
        var site = Choice.site_of (t.shown_uri);
        t.seat.lent.foreach_remove ((id, lent) => lent != site);
    }

    public void tab_event (Tab t, string name) {
        for (int i = 0; i < all.length; i++) {
            var x = all[i];
            if (!shown_in (x, t.in_private)) continue;
            var id = t.seat.number.to_string ();
            if (name == "updated")
                tell (x, "tabs.updated", "[%s,{\"status\":\"%s\"},%s]".printf (id, t.view.is_loading ? "loading" : "complete", object_text (tab_info (x, t))));
            else if (name == "activated") tell (x, "tabs.activated", "[{\"tabId\":%s,\"windowId\":%u}]".printf (id, t.window_id));
            else tell (x, "tabs.removed", "[%s,{\"windowId\":%u,\"isWindowClosing\":false}]".printf (id, t.window_id));
        }
    }

    // ── its own pages ──

    /// A page of its own for the popup and the settings window. close_page () when it's done with.
    public WebKit.WebView open_page (Extension x, string path, string kind = "page") {
        if (session == null) { session = new WebKit.NetworkSession.ephemeral (); session.set_itp_enabled (true); }
        var ucm = new WebKit.UserContentManager ();
        ucm.add_script (new WebKit.UserScript (shim_for (x, kind), WebKit.UserContentInjectedFrames.ALL_FRAMES, WebKit.UserScriptInjectionTime.START, null, null));
        var view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", session, "user-content-manager", ucm, "settings", settings);
        view.set_cors_allowlist (x.choice.narrowed (x.manifest.hosts));
        view.set_data<Door> ("door", new Door (this, x, ucm, null, view));
        view.decide_policy.connect (keep_home);
        x.pages.add (view);
        view.load_uri (x.base_uri + path);
        return view;
    }

    public void close_page (Extension x, WebKit.WebView view) {
        if (!x.pages.remove (view)) return;
        view.get_data<Door> ("door").shut ();
        forget (view);
        view.terminate_web_process ();
    }

    /// Its pages stay its own: they go nowhere else, in a frame either. A link opens in a tab.
    private bool keep_home (WebKit.WebView view, WebKit.PolicyDecision d, WebKit.PolicyDecisionType type) {
        if (type == WebKit.PolicyDecisionType.RESPONSE) return false;
        var a = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ();
        var to = a.get_request ().uri;
        var x = owner (view);
        if (x != null && type == WebKit.PolicyDecisionType.NAVIGATION_ACTION && (to.has_prefix (x.base_uri) || to == "about:blank" || to == "about:srcdoc")) return false;
        d.ignore ();
        if (x != null && a.is_user_gesture () && (to.has_prefix ("https://") || to.has_prefix ("http://"))) app.ordinary_window ().add_tab (to, true);
        return true;
    }

    private Extension? owner (WebKit.WebView? view) {
        for (int i = 0; i < all.length; i++) if (view != null && all[i].pages.find (view)) return all[i];
        return null;
    }

    /// crimson-extension://: a file of the extension's own folder, to its own pages and nobody else.
    private void serve (WebKit.URISchemeRequest req) {
        var x = owner (req.get_web_view ());
        string? house = null, path = null;
        try { var u = Uri.parse (req.get_uri (), UriFlags.ENCODED); house = u.get_host (); path = u.get_path (); } catch (Error e) { }
        uint8[]? data = null;
        string type = "text/html";
        if (x != null && house == x.house && path != null) {
            if (path == "/" + BACKGROUND) data = background_page (x).data;
            else {
                var file = file_in (x.root, path);
                try { if (file != null) FileUtils.get_data (file, out data); } catch (Error e) { data = null; }
                if (file != null) type = type_of (file);
            }
        }
        if (data == null) { req.finish_error (new FileError.NOENT ("Not found")); return; }
        var reply = new WebKit.URISchemeResponse (new MemoryInputStream.from_data (data), data.length);
        reply.set_content_type (type);
        reply.set_status (200, null);
        var h = new Soup.MessageHeaders (Soup.MessageHeadersType.RESPONSE);
        var from = string.joinv (" ", x.choice.narrowed (x.manifest.hosts, true));
        h.append ("Content-Security-Policy", "default-src 'self'; script-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-src 'self'; "
            + "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: %s; media-src 'self' blob: %s; connect-src 'self' %s".printf (from, from, from));
        h.append ("Content-Type", type);            // these headers replace the type set above
        h.append ("X-Content-Type-Options", "nosniff");
        reply.set_http_headers ((owned) h);
        req.finish_with_response (reply);
    }

    private static string type_of (string file) {
        string[,] types = { { ".html", "text/html" }, { ".htm", "text/html" }, { ".js", "text/javascript" }, { ".mjs", "text/javascript" }, { ".css", "text/css" },
            { ".json", "application/json" }, { ".svg", "image/svg+xml" }, { ".png", "image/png" }, { ".jpg", "image/jpeg" }, { ".gif", "image/gif" },
            { ".webp", "image/webp" }, { ".woff2", "font/woff2" }, { ".woff", "font/woff" }, { ".ttf", "font/ttf" } };
        for (int i = 0; i < types.length[0]; i++) if (file.down ().has_suffix (types[i, 0])) return types[i, 1];
        return "application/octet-stream";
    }

    private static string background_page (Extension x) {
        var h = new StringBuilder ("<!doctype html><meta charset=utf-8>");
        for (int i = 0; i < x.manifest.background.length; i++)
            h.append_printf ("<script%s src=\"/%s\"></script>", x.manifest.background_module ? " type=module" : "", html_escape (x.manifest.background[i]));
        return h.str;
    }

    /// Starts its background afresh, and tells it `first` once it's listening.
    private void wake (Extension x, string? first, string arg = "") {
        make_rules.begin (x);
        if (x.background != null) { var old = x.background; x.background = null; close_page (x, old); }
        if (x.manifest.background.length == 0 && x.manifest.background_page == null) return;
        var view = open_page (x, x.manifest.background_page ?? BACKGROUND, "background");
        x.background = view;
        if (first != null) {
            ulong once = 0;
            var name = first;
            once = view.load_changed.connect ((v, ev) => {
                if (ev != WebKit.LoadEvent.FINISHED) return;
                v.disconnect (once);
                say.begin (v, null, name, "[" + arg + "]");
            });
        }
        view.web_process_terminated.connect ((v, why) => {
            var it = owner (v);
            if (it == null || it.background != v || why == WebKit.WebProcessTerminationReason.TERMINATED_BY_API) return;
            forget (v);
            if (++it.crashes <= 3) v.reload (); else printerr ("online: extension %s keeps crashing; left stopped\n", it.id);
        });
    }

    private void stop (Extension x) {
        x.background = null;
        while (x.pages.length > 0) close_page (x, x.pages[0]);
        x.badge = "";
        x.title = x.name;
    }

    private async void make_rules (Extension x) {
        if (x.filters_made || x.manifest.rules.length == 0) return;
        x.filters_made = true;
        for (int i = 0; i < x.manifest.rules.length; i++) {
            try {
                var json = x.read (x.manifest.rules[i]);
                if (json == null) { missing (x, x.manifest.rules[i]); continue; }
                int left_out;
                var made = filters_to_webkit (rules_as_filters (json, out left_out), null, false, null);
                if (left_out > 0) printerr ("online: extension %s: %d of its blocking rules can't be used here\n", x.id, left_out);
                var name = "%s-%d-%s".printf (x.id, i, Checksum.compute_for_string (ChecksumType.SHA256, made).substring (0, 16));
                WebKit.UserContentFilter? f = null;
                try { f = yield rule_store.load (name); } catch (Error e) { }       // compiled before
                if (f == null) f = yield rule_store.save (name, new Bytes (made.data));
                x.filters.add (f);
            } catch (Error e) { printerr ("online: extension %s: %s\n", x.id, e.message); }
        }
        settle_all ();
        app.happened ("extension-rules");
    }

    // ── messages ──

    /// An event, to its background and its open pages.
    private void tell (Extension x, string name, string args) {
        for (int i = 0; i < x.pages.length; i++) say.begin (x.pages[i], null, name, args);
    }

    private async void say (WebKit.WebView view, string? world, string name, string args) {
        var v = new VariantDict ();
        v.insert ("name", "s", name);
        v.insert ("args", "s", args);
        try { yield view.call_async_javascript_function ("return typeof __crimson === 'object' && __crimson.tell(name, args)", -1, v.end (), world, null); }
        catch (Error e) { }                     // gone, or on its way to another page
    }

    /// Everything an extension asks for comes in here.
    internal async void hear (Door door, string text, Answer answer) {
        try {
            var p = new Json.Parser ();
            p.load_from_data (text);
            var o = Manifest.as_object (p.get_root ());
            var name = o != null ? Manifest.member_text (o, "api") : null;
            if (name == null || !o.has_member ("args") || o.get_member ("args").get_node_type () != Json.NodeType.ARRAY) throw new IOError.INVALID_ARGUMENT ("Not a request");
            // the doors of one that was taken off, or of a tab that's closed, are shut; this is for what was on its way
            if (!door.ext.running || door.tab != null && (door.tab.gone || !shown_in (door.ext, door.tab.in_private))) throw new IOError.CLOSED ("This extension is off");
            answer.give (yield perform (door, name, new Args (o.get_array_member ("args"))));
        } catch (Error e) { answer.refuse (e.message); }
    }

    private class Args : Object {
        private Json.Array a;
        public Args (Json.Array a) { this.a = a; }
        public Json.Node? node (uint i) { return i < a.get_length () && !a.get_element (i).is_null () ? a.get_element (i) : null; }
        public string? text (uint i) { var n = node (i); return n != null && n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : null; }
        public int number (uint i) { var n = node (i); return n != null && n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () != typeof (string) ? (int) n.get_int () : -1; }
        public bool yes (uint i) { var n = node (i); return n != null && n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (bool) && n.get_boolean (); }
        public Json.Object object (uint i) { return Manifest.as_object (node (i)) ?? new Json.Object (); }
        public string[]? texts (uint i) {
            var n = node (i);
            if (n == null || n.get_node_type () != Json.NodeType.ARRAY) return null;
            var o = new Json.Object ();
            o.set_member ("it", n.copy ());
            return Manifest.texts (o, "it");
        }
        public string json (uint i) { var n = node (i); return n != null ? Json.to_string (n, false) : "null"; }
    }

    /// What scripts in pages may ask for. The rest is for the extension's own pages.
    private const string[] FROM_PAGES = { "answer", "runtime.send", "runtime.options", "storage.get", "storage.set", "storage.remove", "storage.clear" };

    private async string? perform (Door door, string name, Args a) throws Error {
        var x = door.ext;
        if (door.tab != null && !(name in FROM_PAGES)) throw new IOError.PERMISSION_DENIED ("Scripts in pages can't use %s", name);
        if (name.has_prefix ("storage.")) return storage (door, name, a);
        switch (name) {
        case "answer":
            answered (door, a);
            return null;
        case "runtime.send": {
            var to = new GenericArray<WebKit.WebView> ();
            for (int i = 0; i < x.pages.length; i++) if (x.pages[i] != door.view) to.add (x.pages[i]);
            return yield ask (x, to, null, a.json (0), sender (door));
        }
        case "runtime.options":
            if (x.manifest.options == null) throw new IOError.NOT_FOUND ("It has no settings page");
            app.show_extension_settings (x);
            return null;
        case "tabs.query":
            return list_tabs (x, a.object (0));
        case "tabs.get":
            return object_text (tab_info (x, tab_of (x, a.number (0))));
        case "tabs.create": {
            var o = a.object (0);
            var to = Manifest.member_text (o, "url");
            if (to != null && to.has_prefix (x.base_uri)) { app.show_extension_page (x, to.substring (x.base_uri.length)); return null; }
            if (to != null && !web (to)) throw new IOError.PERMISSION_DENIED ("Only web pages can be opened");
            var t = app.ordinary_window ().add_tab (to ?? START_URL, o.get_boolean_member_with_default ("active", true));
            return object_text (tab_info (x, t));
        }
        case "tabs.update": {
            var t = tab_of (x, a.number (0));
            var o = a.object (1);
            var to = Manifest.member_text (o, "url");
            if (to != null && !web (to)) throw new IOError.PERMISSION_DENIED ("Only web pages can be opened");
            if (to != null) t.load (to);
            if (o.get_boolean_member_with_default ("active", false)) t.come_forward ();
            return object_text (tab_info (x, t));
        }
        case "tabs.reload":
            tab_of (x, a.number (0)).view.reload ();
            return null;
        case "tabs.remove": {
            var n = a.node (0);
            if (n != null && n.get_node_type () == Json.NodeType.ARRAY)
                for (uint i = 0; i < n.get_array ().get_length (); i++) tab_of (x, new Args (n.get_array ()).number (i)).shut ();
            return null;
        }
        case "tabs.send": {
            var t = tab_of (x, a.number (0));
            var to = new GenericArray<WebKit.WebView> ();
            to.add (t.view);
            return yield ask (x, to, x.world, a.json (1), sender (door));
        }
        case "scripting.run":
        case "scripting.css":
            return yield script (x, name == "scripting.css", a);
        case "permissions.contains": {
            var o = a.object (0);
            foreach (var p in Manifest.texts (o, "permissions")) if (!x.manifest.has (p)) return "false";
            foreach (var t in Manifest.texts (o, "origins")) {
                var p = Pattern.read (t);
                if (p == null || !holds (x, p)) return "false";
            }
            return "true";
        }
        case "permissions.all": {
            var o = new Json.Object ();
            var list = new Json.Array ();
            for (int i = 0; i < x.manifest.permissions.length; i++) list.add_string_element (x.manifest.permissions[i]);
            o.set_array_member ("permissions", list);
            var places = new Json.Array ();
            foreach (var s in x.choice.narrowed (x.manifest.sites ())) places.add_string_element (s);
            o.set_array_member ("origins", places);
            return object_text (o);
        }
        case "action.badge":
            x.badge = shorten (a.text (0) ?? "", 4);
            changed ();
            return null;
        case "action.title":
            var t = a.text (0) ?? "";
            x.title = t != "" ? shorten (t, 60) : x.manifest.name;
            changed ();
            return null;
        }
        throw new IOError.NOT_SUPPORTED ("Crimson Online doesn't offer %s", name);
    }

    private static string shorten (string s, int max) { return s.char_count () > max ? s.substring (0, s.index_of_nth_char (max)) : s; }
    private static bool web (string url) { return url.has_prefix ("https://") || url.has_prefix ("http://"); }

    private static bool holds (Extension x, Pattern p) {
        var places = x.manifest.sites ();
        for (int i = 0; i < places.length; i++) {
            if (p.site == "" ? places[i].site != "" : !places[i].covers_site (p.site)) continue;
            if (x.choice.everywhere || p.site != "" && !p.subdomains && x.choice.has_site (p.site)) return true;
        }
        return false;
    }

    private string? storage (Door door, string name, Args a) throws Error {
        var x = door.ext;
        var area = a.text (0) ?? "";
        if (!x.manifest.has ("storage")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for storage");
        if (area != "local" && area != "sync" && (area != "session" || door.tab != null)) throw new IOError.PERMISSION_DENIED ("No such storage here");
        var shelf = x.shelf (area);
        if (name == "storage.get") return object_text (shelf.read (a.texts (1)));
        Json.Object changes;
        if (name == "storage.set") changes = shelf.change (a.object (1), {}, false);
        else if (name == "storage.remove") changes = shelf.change (null, a.texts (1) ?? new string[0], false);
        else if (name == "storage.clear") changes = shelf.change (null, {}, true);
        else throw new IOError.NOT_SUPPORTED ("Crimson Online doesn't offer %s", name);
        if (changes.get_size () == 0) return null;
        var text = object_text (changes);
        tell (x, "storage", "[" + text + ",\"" + area + "\"]");
        tell (x, "storage." + area, "[" + text + "]");
        if (area != "session")
            app.each_tab ((t) => {
                if (!shown_in (x, t.in_private)) return;
                say.begin (t.view, x.world, "storage", "[" + text + ",\"" + area + "\"]");
                say.begin (t.view, x.world, "storage." + area, "[" + text + "]");
            });
        return null;
    }

    // ── tabs, as an extension may know them ──

    private Tab tab_of (Extension x, int number) throws Error {
        Tab? found = null;
        if (number < 0) { var w = app.browsers.data; if (w != null && shown_in (x, w.private_window)) found = w.current; }
        else app.each_tab ((t) => { if (t.seat.number == number && shown_in (x, t.in_private)) found = t; });
        if (found == null) throw new IOError.NOT_FOUND ("No tab with id %d", number);
        return found;
    }

    private Json.Object tab_info (Extension x, Tab t) {
        var o = new Json.Object ();
        o.set_int_member ("id", t.seat.number);
        o.set_int_member ("index", t.place);
        o.set_int_member ("windowId", t.window_id);
        o.set_boolean_member ("active", t.in_front);
        o.set_boolean_member ("incognito", t.in_private);
        o.set_string_member ("status", t.view.is_loading ? "loading" : "complete");
        // where it is only with leave
        if (x.manifest.has ("tabs") || may_see (x, t)) {
            o.set_string_member ("url", t.shown_uri);
            o.set_string_member ("title", t.view.title ?? "");
        }
        return o;
    }

    private string list_tabs (Extension x, Json.Object q) {
        var list = new Json.Array ();
        var front = app.browsers.data;
        var want = Manifest.texts (q, "url");
        if (Manifest.member_text (q, "url") != null) want = { Manifest.member_text (q, "url") };
        app.each_tab ((t) => {
            if (!shown_in (x, t.in_private)) return;
            if (q.has_member ("active") && q.get_boolean_member_with_default ("active", true) != t.in_front) return;
            if ((q.get_boolean_member_with_default ("currentWindow", false) || q.get_boolean_member_with_default ("lastFocusedWindow", false))
                && (front == null || t.window_id != front.get_id ())) return;
            var o = tab_info (x, t);
            if (want.length > 0) {
                bool one = false;
                foreach (var w in want) { var p = Pattern.read (w); if (p != null && o.has_member ("url") && p.matches (o.get_string_member ("url"))) one = true; }
                if (!one) return;
            }
            list.add_object_element (o);
        });
        var n = new Json.Node (Json.NodeType.ARRAY);
        n.set_array (list);
        return Json.to_string (n, false);
    }

    private Json.Object sender (Door door) {
        var o = new Json.Object ();
        o.set_string_member ("id", door.ext.id);
        if (door.tab != null) {
            o.set_object_member ("tab", tab_info (door.ext, door.tab));
            if (may_see (door.ext, door.tab)) o.set_string_member ("url", door.tab.shown_uri);
        } else if (door.view != null && door.view.uri != null) o.set_string_member ("url", door.view.uri);
        return o;
    }

    private async string? script (Extension x, bool css, Args a) throws Error {
        if (!x.manifest.has ("scripting")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for scripting");
        var t = tab_of (x, a.number (0));
        if (!may_see (x, t)) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
        string[] parts = {};
        if (a.text (1) != null) parts += a.text (1);
        else foreach (var f in a.texts (2) ?? new string[0]) {
            var text = x.read (f);
            if (text == null) throw new IOError.NOT_FOUND ("Can't read %s", f);
            parts += text;
        }
        var view = t.view;
        var known = yield view.evaluate_javascript ("typeof __crimson", -1, x.world, null);
        if (known.to_string () != "object") yield view.evaluate_javascript (shim_for (x, "content"), -1, x.world, null);
        string result = "null";
        foreach (var part in parts) {
            // the page may have changed under it meanwhile, or be about to: so the script checks where it is as it starts
            if (t.gone || !may_see (x, t)) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
            var guard = "if (location.hostname !== '" + Choice.site_of (t.shown_uri) + "') throw new Error('The page changed');\n";
            var v = new VariantDict ();
            JSC.Value got;
            if (css) {
                v.insert ("text", "s", part);
                got = yield view.call_async_javascript_function (guard + "const s = new CSSStyleSheet(); s.replaceSync(text); document.adoptedStyleSheets = [...document.adoptedStyleSheets, s];", -1, v.end (), x.world, null);
            } else if (a.text (1) != null) {
                v.insert ("args", "s", a.text (3) ?? "[]");
                got = yield view.call_async_javascript_function (guard + "return JSON.stringify(await (" + part + ")(...JSON.parse(args)))", -1, v.end (), x.world, null);
                result = got.is_string () ? got.to_string () : "null";
            } else {
                got = yield view.evaluate_javascript (guard + part, -1, x.world, null);
                result = got.is_undefined () ? "null" : got.to_json (0) ?? "null";
            }
        }
        return css ? null : "[{\"frameId\":0,\"result\":" + result + "}]";
    }

    // ── asking and answering ──

    /// Puts a message to `to` and waits for the first that has an answer.
    private async string? ask (Extension x, GenericArray<WebKit.WebView> to, string? world, string message, Json.Object from) throws Error {
        var q = new Question ();
        q.ext = x;
        var token = Uuid.string_random ();          // not to be guessed
        questions[token] = q;
        for (int i = 0; i < to.length; i++) q.asked.add (to[i]);
        for (int i = 0; i < to.length; i++) put.begin (q, to[i], world, message, object_text (from), token);
        if (to.length > 0 && !q.settled) { q.resume = ask.callback; yield; }
        questions.remove (token);
        if (!q.heard) throw new IOError.NOT_FOUND ("Could not establish connection. Receiving end does not exist.");
        if (q.failed != null) throw new IOError.FAILED ("%s", q.failed);
        return q.value;
    }

    private async void put (Question q, WebKit.WebView view, string? world, string message, string from, string token) {
        // a page that's still opening isn't listening yet
        if (world == null && view.is_loading) {
            ulong h = 0;
            SourceFunc go = put.callback;
            h = view.notify["is-loading"].connect (() => { if (go != null) Idle.add ((owned) go); });
            yield;
            view.disconnect (h);
            if (q.settled) return;
        }
        var v = new VariantDict ();
        v.insert ("message", "s", message);
        v.insert ("from", "s", from);
        v.insert ("token", "s", token);
        int heard = 0;
        try {
            var got = yield view.call_async_javascript_function ("return typeof __crimson === 'object' ? __crimson.hear(message, from, token) : 0", -1, v.end (), world, null);
            heard = got.to_int32 ();
        } catch (Error e) { }
        if (heard > 0) q.heard = true; else q.without (view);
    }

    private void answered (Door door, Args a) {
        var q = questions[a.text (0) ?? ""];
        if (q == null || q.ext != door.ext || q.settled) return;
        var view = door.tab != null ? door.tab.view : door.view;
        if (!q.asked.find (view)) return;
        q.heard = true;
        if (a.yes (3)) { q.without (view); return; }
        if (a.yes (2)) q.failed = a.text (1) ?? "It failed"; else q.value = a.json (1);
        q.settle ();
    }

    /// `view` won't answer any more: it's closed, or at another page.
    public void forget (WebKit.WebView view) {
        foreach (var q in questions.get_values ()) q.without (view);
    }
}

}
