// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Online's own runner for extensions in the standard format, until WebKitGTK has one that a browser can use. What
// ships with the system is in EXTENSIONS_DIR, one folder each. Cordon, the blocker, is on from the start (cordon.vala), and
// any other does nothing until the person adds it. In developer mode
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
/// Cordon, the blocker that comes with the system (blocker/). An own one's id can't be this.
internal const string BLOCKER = "blocker";
/// Where each has a folder for what it keeps, in ~/.local/share/redstaros. Theater Mode's Cordon has another: two programs
/// writing to one would undo each other's. (Not in a class: Vala would set it back as the class is first used.)
internal unowned string kept_in = "online-extensions";
private const string BACKGROUND = "_crimson_background.html";
private const string FRAME_DOOR = "_crimson_door";

public class Extension : Object {
    /// Its folder's name, which is its name for good.
    public string id { get; construct; }
    public string root { get; construct; }
    public Manifest? manifest;
    /// Why it can't be used, for the person; null when it can.
    public string? problem;
    public Choice choice;
    /// Its pages' address: new each time the browser starts, so a site can't tell who has it. Only one that keeps things in its
    /// pages' own storage has the same each time, as what's kept there goes by the address.
    public string house = Uuid.string_random ();
    /// Where those are kept, for such a one.
    public WebKit.NetworkSession? session;
    /// What it hasn't been told yet for certain: that it was added or is new, with the details.
    public string? untold;
    public string untold_more = "";
    public string base_uri { owned get { return SCHEME + "://" + house + "/"; } }
    public string world { owned get { return "crimson-" + id; } }
    public string badge = "";
    public string title = "";
    public WebKit.WebView? background;
    public int crashes;
    /// It crashed too often, and is left stopped.
    public bool given_up { get { return crashes > 3; } }
    /// Cordon, while blocking is off altogether: it's on, but nothing of it runs.
    public bool resting;
    /// All its own pages that are open, the background too.
    public GenericArray<WebKit.WebView> pages = new GenericArray<WebKit.WebView> ();
    public GenericArray<WebKit.UserContentFilter> filters = new GenericArray<WebKit.UserContentFilter> ();
    /// Counts each time its rules are to be made again, so that only the last making is used.
    public int filters_made;
    /// Scripts it added while running, for pages and from the person (scripting, userScripts).
    public GenericArray<Injection> added = new GenericArray<Injection> ();
    public GenericArray<Json.Object> menu = new GenericArray<Json.Object> ();
    /// Its one hidden page besides the background (offscreen).
    public WebKit.WebView? hidden;
    /// It changed what its button opens: "" for nothing.
    public string? popup_now;
    public string? popup { owned get { var p = popup_now ?? manifest.popup; return p == "" ? null : p; } }
    /// Its scripts in pages may use the session's storage too.
    public bool session_open;
    /// It's listening for requests.
    public bool watches;
    /// Its rules that send requests elsewhere or change their headers.
    public Turns turns = new Turns ();
    /// Its background has begun and may be about to: pages that open wait for it a moment (ext-requests.vala).
    public bool starting;
    /// The person said no to more, so it doesn't ask again until the browser starts afresh.
    public bool told_no;
    /// It changed what its panel shows, or that its button opens it.
    public string? panel_now;
    public bool panel_by_button;
    /// Its panel, while it's open.
    public unowned Gtk.Window? panel_window;
    /// Its pages use its background's window. Only then do they share a process with it (ext-windows.c).
    public bool joins { get { look_through (); return uses_window; } }
    private bool looked;
    private bool uses_window;
    private bool uses_storage;
    private void look_through () {
        if (looked) return;
        looked = true;
        uses_window = uses_storage = false;
        look_in (File.new_for_path (root), 0);
    }

    /// Before it starts: the address it had last, if it keeps things by it.
    public void move_in () {
        look_through ();
        if (!uses_storage || session != null) return;
        var dir = Path.build_filename (data_dir (id), "pages"), file = Path.build_filename (dir, "address");
        string at;
        try {
            if (FileUtils.get_contents (file, out at) && Uuid.string_is_valid (at)) house = at;
        } catch (Error e) {
            DirUtils.create_with_parents (dir, 0700);
            try { FileUtils.set_contents_full (file, house, -1, FileSetContentsFlags.CONSISTENT, 0600); } catch (Error f) { printerr ("online: extension %s: %s\n", id, f.message); }
        }
        // (cookies stay in memory. Without ITP, which would clear what isn't a site's it saw the person use)
        session = new WebKit.NetworkSession (dir, Path.build_filename (dir, "cache"));
    }
    public string? panel { owned get { var p = panel_now ?? manifest.panel; return p == "" ? null : p; } }
    private HashTable<string, Shelf> shelves = new HashTable<string, Shelf> (str_hash, str_equal);

    public Extension (string id, string root, Choice choice) {
        Object (id: id, root: root);
        this.choice = choice;
        read_again ();
    }

    /// The person's own, from a folder they chose: nobody has reviewed it.
    public bool own { get { return Choices.is_own (id); } }
    /// From the store and tried without faults, though nobody has read its code: it needs no developer mode. An experimental
    /// one does, like the person's own.
    public bool listed;

    public void read_again () {
        manifest = null;
        problem = null;
        filters.length = 0;
        filters_made++;
        looked = false;
        crashes = 0;
        rest ();
        try { manifest = new Manifest (root); manifest.also (choice.granted); title = manifest.name; read_added (); }
        catch (Error e) { problem = e.message; }
    }

    /// Which of these its scripts and pages mention. Mentioning isn't using, but it's near enough.
    private void look_in (File folder, int deep) {
        if (deep > 12 || uses_window && uses_storage) return;
        try {
            var all = folder.enumerate_children ("standard::name,standard::type,standard::size", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
            FileInfo? i;
            while ((i = all.next_file ()) != null) {
                var f = folder.get_child (i.get_name ());
                if (i.get_file_type () == FileType.DIRECTORY) { look_in (f, deep + 1); continue; }
                var name = i.get_name ();
                if (i.get_file_type () != FileType.REGULAR || i.get_size () > 20000000 || !(name.has_suffix (".js") || name.has_suffix (".mjs") || name.has_suffix (".html"))) continue;
                string text;
                FileUtils.get_contents (f.get_path (), out text);
                if ("getBackgroundPage(" in text) uses_window = true;
                if ("indexedDB" in text || "localStorage" in text) uses_storage = true;
            }
        } catch (Error e) { }
    }

    /// What only lasts while it runs.
    public void rest () {
        badge = "";
        menu.length = 0;
        hidden = null;
        popup_now = panel_now = null;
        panel_by_button = false;
        session_open = watches = starting = false;
    }

    /// The scripts it added, kept from one run to the next. The kinds of list `kept` holds: see Runner.KEPT.
    public void read_added () {
        added.length = 0;
        foreach (unowned string kind in new string[] { "scripts", "user" }) {
            if (!manifest.has (kind == "user" ? "userScripts" : "scripting")) continue;
            foreach (var c in kept (kind)) try { var one = Injection.read (c); one.from_person = kind == "user"; added.add (one); } catch (Error e) { printerr ("online: extension %s: a script it added: %s\n", id, e.message); }
        }
    }

    /// Scripts named so last as long as the background that added them (data/ext-shim.js). They're only kept in memory:
    /// Cordon's name the sites they're for, and a private window's sites are written nowhere.
    public const string PASSING = "registered-";
    public GenericArray<Json.Object> kept (string kind) {
        var list = new GenericArray<Json.Object> ();
        foreach (unowned string area in new string[] { "kept", "session-kept" }) {
            if (area == "session-kept" && kind != "scripts") continue;
            try { var some = Manifest.objects (shelf (area).read ({ kind }), kind); for (int i = 0; i < some.length; i++) list.add (some[i]); } catch (Error e) { }
        }
        return list;
    }

    /// The key for one of its commands as the person chose it, or its maker did; "" for none. The browser's own come first
    /// (Runner.key_for).
    public string wanted_key (Command c) {
        try {
            var o = shelf ("kept").read ({ "keys" });
            var chosen = o.has_member ("keys") ? Manifest.as_object (o.get_member ("keys")) : null;
            if (chosen != null && chosen.has_member (c.name)) return Shortcuts.read (Manifest.member_text (chosen, c.name) ?? "") ?? "";
        } catch (Error e) { }
        return c.key;
    }

    /// Null: its maker's again.
    public void choose_key (string command, string? key) throws Error {
        var o = shelf ("kept").read ({ "keys" });
        var chosen = (o.has_member ("keys") ? Manifest.as_object (o.get_member ("keys")) : null) ?? new Json.Object ();
        if (key != null) chosen.set_string_member (command, key); else if (chosen.has_member (command)) chosen.remove_member (command);
        var set = new Json.Object ();
        set.set_object_member ("keys", chosen);
        shelf ("kept").change (set, {}, false);
    }

    /// Which of the package's sets of rules are on.
    public string[] sets_on () {
        try {
            var o = shelf ("kept").read ({ "sets" });
            if (o.has_member ("sets")) return Manifest.texts (o, "sets");
        } catch (Error e) { }
        string[] list = {};
        for (int i = 0; i < manifest.rule_sets.length; i++) if (manifest.rule_sets[i].on) list += manifest.rule_sets[i].id;
        return list;
    }

    /// Added, usable, and what it asks for is what the person agreed to.
    public bool running { get { return problem == null && choice.on && !resting && choice.covers (manifest); } }
    public bool waiting { get { return problem == null && choice.on && !choice.covers (manifest); } }
    public string name { owned get { if (manifest != null) return manifest.name; return own ? Path.get_basename (root) : id; } }
    public string? icon_file () { return manifest != null && manifest.icon != null ? file_in (root, Uri.escape_string (manifest.icon, "/")) : null; }

    internal static string data_dir (string id) { return Path.build_filename (Environment.get_user_data_dir (), "redstaros", kept_in, id); }

    public Shelf shelf (string area) {
        if (!shelves.contains (area))
            shelves[area] = new Shelf (area.has_prefix ("session") ? null : Path.build_filename (data_dir (id), area + ".json"), !manifest.has ("unlimitedStorage") && !area.has_suffix ("kept") || area == "session");
        return shelves[area];
    }

    public void forget_data () {
        shelves.remove_all ();
        foreach (unowned string area in new string[] { "local", "sync", "kept" }) FileUtils.unlink (Path.build_filename (data_dir (id), area + ".json"));
        session = null;
        untold = null;
        house = Uuid.string_random ();
        delete_folder (Path.build_filename (data_dir (id), "pages"));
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

/// What a request came with.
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
    public string whole () {
        var n = new Json.Node (Json.NodeType.ARRAY);
        n.set_array (a);
        return Json.to_string (n, false);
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
    /// The places that haven't said yet: a page, or a frame's key.
    public GenericArray<string> asked = new GenericArray<string> ();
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
    public void without (string place) {
        uint i;
        if (!asked.find_with_equal_func (place, str_equal, out i)) return;
        asked.remove_index (i);
        if (asked.length == 0) settle ();
    }
    public bool asks (string place) { return asked.find_with_equal_func (place, str_equal); }
    public static string page (WebKit.WebView view) { return "%p".printf (view); }
}

/// The one way from an extension's scripts to the browser: made for one extension in one tab, or in one page of its own.
private class Door : Object {
    public weak Runner runner;
    public Extension ext;
    public weak Tab? tab;                   // null: one of its own pages
    public unowned WebKit.WebView? view;    // that page
    /// One of its pages in a frame of the page in `tab`. It shares that page's process, so it's trusted no further than a
    /// script in the page.
    public bool framed;
    /// That page has a window to itself, as it would have a tab in other browsers.
    public bool in_window;
    /// That page is in this tab.
    public weak Tab? host;
    private WebKit.UserContentManager ucm;
    public string name { owned get { return "crimson_" + ext.id; } }
    public string? world { owned get { return tab != null ? ext.world : null; } }

    public Door (Runner runner, Extension ext, WebKit.UserContentManager ucm, Tab? tab, WebKit.WebView? view) {
        this.runner = runner; this.ext = ext; this.ucm = ucm; this.tab = tab; this.view = view;
        Signal.connect_object (ucm, "script-message-with-reply-received::" + name, (Callback) got, this, 0);
        ucm.register_script_message_handler_with_reply (name, world);
    }

    /// Nothing listens for this one: a frame asks through `serve`.
    public Door.of_frame (Runner runner, Extension ext, Tab tab) { this.runner = runner; this.ext = ext; this.tab = tab; framed = true; }

    public WebKit.WebView where { get { return tab != null ? tab.view : view; } }

    public void shut () {
        ucm.unregister_script_message_handler (name, world);
        SignalHandler.disconnect_matched (ucm, SignalMatchType.DATA, 0, 0, null, null, this);
    }

    private static bool got (WebKit.UserContentManager ucm, JSC.Value value, WebKit.ScriptMessageReply reply, Door self) {
        self.runner.hear.begin (self, value.is_string () ? value.to_string () : "", new Answer (reply, value));
        return true;
    }
}

/// One sheet of an extension's over a page, stronger than the page's own.
internal class Coat : Object {
    public Extension ext;
    public string text;
    public string on;
    public WebKit.UserStyleSheet sheet;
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
    public GenericArray<WebKit.UserStyleSheet> sheets = new GenericArray<WebKit.UserStyleSheet> ();
    /// Requests that haven't ended, by address: "id type method" (ext-requests.vala).
    internal HashTable<string, string> requests = new HashTable<string, string> (str_hash, str_equal);
    /// Keys given to extensions' own pages in frames of this page, each for one extension.
    internal HashTable<string, string> frame_keys = new HashTable<string, string> (str_hash, str_equal);
    internal GenericArray<Door> doors = new GenericArray<Door> ();
    internal GenericArray<WebKit.UserContentFilter> filters = new GenericArray<WebKit.UserContentFilter> ();
    /// Rules of style extensions put over the page that's open and its frames, gone with it.
    internal GenericArray<Coat> coats = new GenericArray<Coat> ();
    /// Where the page's requests went, by the name of the place, while an extension watches them (cordon-sites.vala).
    internal HashTable<string, Asked> asked = new HashTable<string, Asked> (str_hash, str_equal);
    /// Something was changed in Cordon's panel that the page only follows once it's loaded again.
    internal bool stale;
    /// The address the tab, or a frame in it, was last let go to (tab.vala), until the page there asks for it.
    internal string going = "";
    /// The page on its way in a process of its own, which WebKit doesn't call the tab's yet, and its address (ext-requests.vala).
    internal uint64 coming;
    internal string coming_to = "";
    /// Numbers for the frames in the page, by address: WebKit doesn't tell them apart, so two at one address are one.
    private HashTable<string, int> frames = new HashTable<string, int> (str_hash, str_equal);
    private static int last = 0;
    public Seat () { number = ++last; }

    internal int frame_number (string url) {
        var at = url.split ("#")[0];
        if (!frames.contains (at)) frames[at] = (int) frames.length + 1;
        return frames[at];
    }

    internal string? frame_address (int number) {
        foreach (unowned string at in frames.get_keys ()) if (frames[at] == number) return at;
        return null;
    }

    /// Another page is there now.
    internal void clear_page () {
        for (int i = 0; i < coats.length; i++) ucm.remove_style_sheet (coats[i].sheet);
        coats.length = 0;
        frames.remove_all ();
        stale = false;
        coming = 0;
        frame_keys.remove_all ();
    }
}

public class Runner : Object {
    public GenericArray<Extension> all = new GenericArray<Extension> ();
    public Choices choices;
    /// The store's list.
    public Catalogue catalogue;
    /// Something to show has changed: which are on, a badge, a site.
    public signal void changed ();

    private unowned App app;
    private string shim;
    private WebKit.NetworkSession? session;         // their own pages': kept in memory, and none of the person's
    private WebKit.Settings settings = new WebKit.Settings ();
    private WebKit.UserContentFilterStore rule_store;
    private Ports ports = new Ports ();
    private Requests requests;
    private Frames frames = new Frames ();
    private Extras extras;
    private HashTable<string, Question> questions = new HashTable<string, Question> (str_hash, str_equal);

    public Runner (App app, string cache) {
        this.app = app;
        shim = (string) resources_lookup_data_or_die ("/org/redstaros/Online/ext-shim.js").get_data ();
        try { catalogue = new Catalogue ((string) resources_lookup_data_or_die ("/org/redstaros/Online/catalogue.json").get_data ()); }
        catch (Error e) { error ("the store's list: %s", e.message); }
        choices = new Choices (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "online-extensions.json"));
        settings.enable_developer_extras = true;
        // someone is writing one: what it says and what goes wrong in it, where they'll see it
        settings.enable_write_console_messages_to_stdout = Environment.get_variable ("REDSTAR_ONLINE_EXTENSIONS") != null;
        var rules = Path.build_filename (cache, "extension-rules");
        DirUtils.create_with_parents (rules, 0700);
        rule_store = new WebKit.UserContentFilterStore (rules);
        unowned var context = WebKit.WebContext.get_default ();
        context.get_security_manager ().register_uri_scheme_as_secure (SCHEME);
        context.get_security_manager ().register_uri_scheme_as_cors_enabled (SCHEME);       // its own modules, and what it opens to pages; `serve` turns others away
        context.register_uri_scheme (SCHEME, serve);
        requests = new Requests (app, this);
        extras = new Extras (app, this);
        frames.left.connect ((end) => {
            foreach (var q in questions.get_values ()) q.without (end.key);
            ports.forget (end.view, end);
        });
    }

    private static Bytes resources_lookup_data_or_die (string path) {
        try { return resources_lookup_data (path, ResourceLookupFlags.NONE); } catch (Error e) { error ("%s", e.message); }
    }

    /// REDSTAR_ONLINE_EXTENSIONS is another folder, for writing and testing them.
    internal static string shipped () { return Environment.get_variable ("REDSTAR_ONLINE_EXTENSIONS") ?? EXTENSIONS_DIR; }

    /// Cordon and no other, as chosen in `c`, for Theater Mode (apps/theater/src/cordon.vala).
    internal bool start_cordon (Choice c) {
        var x = new Extension (BLOCKER, Path.build_filename (shipped (), BLOCKER), c);
        if (!x.running) return false;
        all.add (x);
        wake (x, "startup");
        requests.look ();
        return true;
    }

    /// Finds what's on this computer and starts what's on.
    public void start () {
        var dir = shipped ();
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
        list_own ();
        bool first = !app.self_test && stand_in ();
        for (int i = 0; i < all.length; i++) if (all[i].running) wake (all[i], first && all[i].id == BLOCKER ? "installed" : "startup", first && all[i].id == BLOCKER ? "{\"reason\":\"install\"}" : "");
        requests.look ();
        carry_sites.begin ();
    }

    // ── Cordon, in place of WebKit's own blocker ──

    /// Cordon does the blocking in this kind of window. Where it doesn't, WebKit's own blocker (filters.c) does.
    public bool cordon_blocks (bool private_window) {
        var x = find (BLOCKER);
        return x != null && x.choice.everywhere && !x.given_up && shown_in (x, private_window);
    }

    /// Turns Cordon on for someone who has yet to choose, on every site and in private windows too, as the blocker before it
    /// was. True when it did. Once only: if they take it off, it stays off.
    internal bool stand_in () {
        var x = find (BLOCKER);
        if (x == null) return false;
        x.resting = !app.store.settings ().block_trackers;
        if (choices.blocker > 0 || x.problem != null) return false;
        var c = x.choice;
        bool fresh = !c.on;
        var before = c.agreed;
        if (fresh) {
            c.on = c.everywhere = c.in_private = true;
            c.agreed = x.manifest.asks ();
        }
        choices.blocker = 1;
        try { choices.save (); } catch (Error e) {      // (without the file, every start would undo what they choose)
            choices.blocker = 0;
            if (fresh) { c.on = c.everywhere = c.in_private = false; c.agreed = before; }
            printerr ("online: Cordon can't be turned on: %s\n", e.message);
            return false;
        }
        return fresh;
    }

    /// “Block Ads and Trackers” was turned on or off: Cordon stops or goes on, with all it keeps.
    public void rest_cordon () {
        var x = find (BLOCKER);
        bool rest = !app.store.settings ().block_trackers;
        if (x == null || x.resting == rest) return;
        if (rest && x.running) stop (x);
        x.resting = rest;
        x.crashes = 0;
        if (x.running) wake (x, "startup");
        settle_all ();
        carry_sites.begin ();
    }

    /// The sites where the person had blocking off before Cordon was the blocker, told to it once.
    internal async void carry_sites () {
        var x = find (BLOCKER);
        if (x == null || !x.running || choices.blocker != 1 || carrying) return;
        carrying = true;
        for (int i = 0; i < 120 && x.running; i++) {
            if (yield cordon_told (x, app.store.settings ().allow_sites ?? new string[0], true)) {
                choices.blocker = 2;
                try { choices.save (); } catch (Error e) { choices.blocker = 1; printerr ("online: %s\n", e.message); }
                break;
            }
            Timeout.add (500, carry_sites.callback);        // it's still starting
            yield;
        }
        carrying = false;
    }
    private bool carrying;

    /// Those from the store, and in developer mode the experimental ones and the rest.
    private void list_own () {
        var ids = choices.own ();
        for (int i = 0; i < ids.length; i++) {
            var c = choices.of (ids[i]);
            bool listed = catalogue.vouched (c.listing);
            if (!choices.developer && !listed || find (ids[i]) != null) continue;
            var x = new Extension (ids[i], c.folder, c);
            x.listed = listed;
            all.add (x);
        }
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
            for (int i = 0; i < all.length; i++) if (all[i].own && !all[i].listed && all[i].running) wake (all[i], "startup");
        } else for (int i = all.length - 1; i >= 0; i--) if (all[i].own && !all[i].listed) { stop (all[i]); all.remove_index (i); }
        settle_all ();
        app.store_changed ();
    }

    /// Reads the extension in `folder`. It's in no list and does nothing until `add`. `listing` is its name in the store.
    public Extension open_own (string folder, string? listing = null) throws Error {
        if (!choices.developer && !catalogue.vouched (listing)) throw new IOError.PERMISSION_DENIED ("Developer mode is off");
        var real = Posix.realpath (folder);
        if (real == null) throw new IOError.NOT_FOUND ("That folder can't be opened");
        var id = Choices.own_id (real);
        if (find (id) != null) throw new IOError.EXISTS ("%s is already here", find (id).name);
        if (!FileUtils.test (Path.build_filename (real, "manifest.json"), FileTest.EXISTS)) throw new IOError.NOT_FOUND ("There's no manifest.json in that folder");
        var choice = new Choice ();
        choice.folder = real;
        choice.listing = listing;
        var x = new Extension (id, real, choice);
        x.listed = catalogue.vouched (listing);
        if (x.problem != null) throw new IOError.FAILED ("%s", x.problem);
        return x;
    }

    private static string packages () { return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online-extensions", "packages"); }

    /// It came as a file, and its folder is the browser's own.
    public bool from_file (Extension x) { return Path.get_dirname (x.root) == packages (); }

    /// The one that's here already which this file is another version of, or says it is: nobody checks who made it.
    public Extension? already (string file) throws Error { return find (Choices.own_id (Path.build_filename (packages (), new Package (file).key ()))); }

    /// Reads another browser's extension (.xpi, .crx or .zip) and puts it in a folder here. `older` is the one it takes the
    /// place of, if it's a new version of one that's here: then it's done, and the new one waits if it asks for more.
    /// `listing` is its name in the store, for a file that's the one in the store's list or Mozilla's newer one (ext-shop.vala checks).
    public Extension open_package (string file, out Extension? older, string? listing = null) throws Error {
        older = null;
        if (!choices.developer && !catalogue.vouched (listing)) throw new IOError.PERMISSION_DENIED ("Developer mode is off");
        var from = new Package (file);
        var folder = Path.build_filename (packages (), from.key ()), fresh = folder + ".new", old = folder + ".old";
        delete_folder (fresh);
        delete_folder (old);
        try {
            from.unpack (fresh);
            new Manifest (fresh);           // one that can't be used doesn't take the place of one that can
            var here = find (Choices.own_id (folder));
            if (here != null) stop (here);
            if (FileUtils.test (folder, FileTest.EXISTS) && FileUtils.rename (folder, old) != 0 || FileUtils.rename (fresh, folder) != 0) {
                FileUtils.rename (old, folder);
                throw new FileError.FAILED ("its folder can't be made: %s", strerror (errno));
            }
            delete_folder (old);
            if (here != null) {
                here.choice.listing = listing;
                here.listed = catalogue.vouched (listing);
                choices.save ();
                reload (here);
                older = here;
                return here;
            }
            return open_own (folder, listing);
        } catch (Error e) { delete_folder (fresh); throw e; }
    }

    /// Does this newer version of `x` ask for nothing the person hasn't agreed to? Fails when it couldn't be used at all.
    public bool agreed_to (Extension x, string file) throws Error {
        var from = new Package (file);
        var folder = Path.build_filename (packages (), from.key ()) + ".look";
        delete_folder (folder);
        try {
            from.unpack (folder);
            var m = new Manifest (folder);
            m.also (x.choice.granted);
            return x.choice.covers (m);
        } finally { delete_folder (folder); }
    }

    /// The person thought better of it.
    public void leave_package (Extension x) { if (!all.find (x) && from_file (x)) delete_folder (x.root); }

    /// Reads one of the person's own again, after they've changed it. It starts afresh, and keeps its data. If it asks
    /// for more now, it waits.
    public void reload (Extension x) {
        if (!x.own || !all.find (x)) return;
        stop (x);
        // as in other browsers, a new version adds its scripts again
        try { x.shelf ("kept").change (null, { "scripts", "user" }, false); } catch (Error e) { }
        x.read_again ();
        if (x.running) wake (x, "installed", "{\"reason\":\"update\"}");
        settle_all ();
    }

    /// It asked to be started afresh.
    private void restart (Extension x) {
        if (!x.running) return;
        stop (x);
        wake (x, null);
        settle_all ();
    }

    private static bool good_id (string s) {
        for (int i = 0; i < s.length; i++) if (!s[i].islower () && !s[i].isdigit () && s[i] != '-') return false;
        return s != "" && s.length <= 64;
    }

    /// The one that came from the store under this name.
    public Extension? from_store (string listing) {
        for (int i = 0; i < all.length; i++) if (all[i].choice.listing == listing) return all[i];
        return null;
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
        if (x.own && !x.listed && !choices.developer) throw new IOError.PERMISSION_DENIED ("Developer mode is off");
        var before = x.choice.agreed;
        if (x.id == BLOCKER) { app.store.set_flag ("BlockTrackers", true); x.resting = false; choices.blocker = 1; }     // adding it is asking for it to block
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
        if (!update) x.told_no = false;
        wake (x, "installed", update ? "{\"reason\":\"update\"}" : "{\"reason\":\"install\"}");
        settle_all ();
        carry_sites.begin ();
    }

    /// Takes it off, with all it kept. The person's own leaves the list too. Their folder isn't touched.
    public void remove (Extension x) throws Error {
        x.choice.on = false;
        try { choices.save (); } catch (Error e) { x.choice.on = true; throw e; }
        stop (x);
        extras.saves.forget (x);
        x.choice.everywhere = x.choice.in_private = false;
        x.choice.agreed = {};
        x.choice.granted = {};
        x.choice.sites.length = 0;
        x.forget_data ();
        if (x.own) { all.remove (x); choices.forget (x.id); }
        else x.read_again ();
        if (x.own && from_file (x)) delete_folder (x.root);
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

    public void show_on_bar (Extension x, bool on) throws Error { x.choice.off_bar = !on; choices.save (); changed (); }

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
    private bool may_see (Extension x, Tab t) { return may_see_at (x, t, t.shown_uri); }
    internal bool may_see_at (Extension x, Tab t, string at) {
        return x.choice.may_see (x.manifest, at) || t.seat.lent[x.id] != null && t.seat.lent[x.id] == Choice.site_of (at) && at.has_prefix ("http");
    }

    /// The person opened it from the toolbar over `t`.
    public void opened_on (Extension x, Tab t) {
        lend (x, t);
        if (x.popup != null) return;
        if (x.panel != null && (x.panel_by_button || !x.manifest.has_action)) show_panel (x, x.panel_window == null);
        else tell (x, "clicked", "[" + object_text (tab_info (x, t)) + ",{\"modifiers\":[],\"button\":0}]");
    }

    /// What it would show beside the page, in a small window of its own.
    private void show_panel (Extension x, bool on) {
        if (x.panel_window != null) { var old = x.panel_window; if (on) old.present (); else old.close (); return; }
        if (!on || x.panel == null) return;
        var w = new PageWindow (app, x, x.panel, 380, 640);
        x.panel_window = w;
        w.close_request.connect (() => { x.panel_window = null; return false; });
        w.present ();
    }

    /// The person pressed a notification of `id`'s.
    public void notice_pressed (string id, string notice) {
        var x = find (id);
        if (x == null || !x.running) return;
        tell (x, "notifications.clicked", "[" + quoted (notice) + "]");
        tell (x, "notifications.closed", "[" + quoted (notice) + ",true]");
    }

    private static void lend (Extension x, Tab t) {
        if (x.manifest.has ("activeTab") && t.shown_uri.has_prefix ("http")) t.seat.lent[x.id] = Choice.site_of (t.shown_uri);
    }

    // ── tabs ──

    /// Gives a tab its scripts, doors and rules, as things are now. Pages already open keep what they had until they're
    /// loaded again, but a door that's shut is shut at once.
    public void settle (Seat seat, bool private_window) {
        var ucm = seat.ucm;
        ucm.remove_all_scripts ();
        for (int i = 0; i < seat.scripts.length; i++) ucm.add_script (seat.scripts[i]);
        ucm.remove_all_style_sheets ();
        for (int i = 0; i < seat.sheets.length; i++) ucm.add_style_sheet (seat.sheets[i]);
        // two blockers at once get in each other's way, and Cordon has the same lists
        app.filters.set_aside (ucm, cordon_blocks (private_window));
        // one that stays keeps its door: a page that's open has scripts holding on to it
        for (int i = seat.doors.length - 1; i >= 0; i--) {
            var d = seat.doors[i];
            if (all.find (d.ext) && shown_in (d.ext, private_window)) continue;
            d.shut ();
            if (seat.tab != null && seat.tab.view != null) frames.forget (seat.tab.view, d.ext);
            seat.doors.remove_index (i);
        }
        for (int i = 0; i < seat.filters.length; i++) ucm.remove_filter (seat.filters[i]);
        seat.filters.length = 0;
        for (int i = 0; i < all.length; i++) {
            var x = all[i];
            if (!shown_in (x, private_window)) { seat.lent.remove (x.id); continue; }
            bool there = false;
            for (int k = 0; k < seat.doors.length; k++) if (seat.doors[k].ext == x) there = true;
            if (!there) seat.doors.add (new Door (this, x, ucm, seat.tab, null));
            inject (x, ucm);
            for (int k = 0; k < seat.coats.length; k++) if (seat.coats[k].ext == x) ucm.add_style_sheet (seat.coats[k].sheet);
            for (int k = 0; k < x.filters.length; k++) { ucm.add_filter (x.filters[k]); seat.filters.add (x.filters[k]); }
        }
    }

    private void settle_all () {
        app.each_tab ((t) => settle (t.seat, t.in_private));
        requests.look ();
        changed ();
    }

    private void inject (Extension x, WebKit.UserContentManager ucm) {
        var scripts = new GenericArray<Injection> ();
        for (int i = 0; i < x.manifest.scripts.length; i++) scripts.add (x.manifest.scripts[i]);
        for (int i = 0; i < x.added.length; i++) scripts.add (x.added[i]);
        string[] reach = {};
        for (int i = 0; i < scripts.length; i++) foreach (var s in x.choice.narrowed (scripts[i].matches)) if (!(s in reach)) reach += s;
        // one that runs scripts later can only reach into frames where ours is there already
        if (x.manifest.has ("scripting")) foreach (var s in x.choice.narrowed (x.manifest.hosts)) if (!(s in reach)) reach += s;
        if (reach.length == 0) return;          // (an empty list would mean every page to WebKit)
        ucm.add_script (new WebKit.UserScript.for_world (shim_for (x, "content"), WebKit.UserContentInjectedFrames.ALL_FRAMES,
            WebKit.UserScriptInjectionTime.START, x.world, reach, null));
        for (int i = 0; i < scripts.length; i++) {
            var one = scripts[i];
            var on = x.choice.narrowed (one.matches);
            if (on.length == 0) continue;
            string[]? not = null;
            string[] list = {};
            for (int k = 0; k < one.excludes.length; k++) foreach (var s in one.excludes[k].for_webkit (null)) list += s;
            if (list.length > 0) not = list;
            var frames = one.all_frames ? WebKit.UserContentInjectedFrames.ALL_FRAMES : WebKit.UserContentInjectedFrames.TOP_FRAME;
            var when = one.at_start ? WebKit.UserScriptInjectionTime.START : WebKit.UserScriptInjectionTime.END;
            for (int k = 0; k < one.css.length; k++) {
                var text = homed (x, x.read (one.css[k]));
                if (text != null) ucm.add_style_sheet (new WebKit.UserStyleSheet.for_world (text, frames, WebKit.UserStyleLevel.AUTHOR, x.world, on, not));
                else missing (x, one.css[k]);
            }
            for (int k = 0; k < one.css_code.length; k++)
                ucm.add_style_sheet (new WebKit.UserStyleSheet.for_world (homed (x, one.css_code[k]), frames, WebKit.UserStyleLevel.AUTHOR, x.world, on, not));
            // a person's own scripts run in a world apart from the extension's, with no door to the browser
            for (int k = 0; k < one.code.length; k++)
                ucm.add_script (one.main_world ? new WebKit.UserScript (one.code[k], frames, when, on, not)
                    : new WebKit.UserScript.for_world (one.code[k], frames, when, one.from_person ? x.world + "-user" : x.world, on, not));
            for (int k = 0; k < one.js.length; k++) {
                var text = x.read (one.js[k]);
                if (text == null) missing (x, one.js[k]);
                else ucm.add_script (one.main_world ? new WebKit.UserScript (text, frames, when, on, not) : new WebKit.UserScript.for_world (with_imports (text), frames, when, x.world, on, not));
            }
        }
    }

    /// A style sheet that names the extension's own files, as Chrome and Firefox have it, with where they are here.
    private static string? homed (Extension x, string? css) {
        return css == null ? null : css.replace ("chrome-extension://__MSG_@@extension_id__/", x.base_uri).replace ("moz-extension://__MSG_@@extension_id__/", x.base_uri);
    }

    /// A script of its for a page, where import() goes by ours (data/ext-shim.js): a page's rules for scripts would stop WebKit's.
    private static string? with_imports (string? js) {
        if (js == null || !("import(" in js)) return js;
        try { return /(?<![.\w$@'"`])import\(/.replace (js, -1, 0, "__crimson_import("); } catch (RegexError e) { return js; }
    }

    private static void missing (Extension x, string file) { printerr ("online: extension %s: can't read %s\n", x.id, file); }

    /// The API with what this extension is told about itself.
    private string shim_for (Extension x, string kind, string? key = null) {
        var info = new Json.Object ();
        info.set_string_member ("id", x.id);
        info.set_string_member ("base", x.base_uri);
        info.set_string_member ("kind", kind);
        info.set_string_member ("language", language ());
        if (key != null) info.set_string_member ("key", key);
        if (x.manifest.gecko_id != "") info.set_string_member ("redirect", SignIn.home (x));
        info.set_boolean_member ("two", x.manifest.version_two);
        info.set_boolean_member ("chrome", x.manifest.for_chrome);
        info.set_boolean_member ("firefox", x.manifest.for_firefox);
        info.set_boolean_member ("requests", requests.possible);
        var may = new Json.Array ();
        for (int i = 0; i < x.manifest.permissions.length; i++) may.add_string_element (x.manifest.permissions[i]);
        info.set_array_member ("may", may);
        var lacks = new Json.Array ();
        for (int i = 0; i < x.manifest.lacks.length; i++) lacks.add_string_element (x.manifest.lacks[i]);
        info.set_array_member ("lacks", lacks);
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
        t.seat.clear_page ();
        requests.tell (t);                  // it may be in another process now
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
            else if (name == "created") tell (x, "tabs.created", "[" + object_text (tab_info (x, t)) + "]");
            else if (name == "moved") { if (x.manifest.has ("webNavigation") && may_see (x, t)) tell (x, "nav.moved", "[" + object_text (tab_info (x, t)) + "]"); }
            else tell (x, "tabs.removed", "[%s,{\"windowId\":%u,\"isWindowClosing\":false}]".printf (id, t.window_id));
        }
    }

    public void follow (Tab t, WebKit.WebResource resource, WebKit.URIRequest request) { requests.follow (t, resource, request); }

    // ── menus ──

    /// What extensions put in the menu over a page: one entry each, or a list under the extension's name.
    public void add_menu (Tab t, WebKit.ContextMenu menu, WebKit.HitTestResult hit) {
        bool first = true;
        for (int i = 0; i < all.length; i++) {
            var x = all[i];
            if (!shown_in (x, t.in_private) || x.menu.length == 0) continue;
            var items = entries (x, t, hit, null);
            if (items.length () == 0) continue;
            if (first) menu.append (new WebKit.ContextMenuItem.separator ());
            first = false;
            if (items.length () == 1) menu.append (items.data);
            else menu.append (new WebKit.ContextMenuItem.with_submenu (x.name, new WebKit.ContextMenu.with_items (items)));
        }
    }

    private List<WebKit.ContextMenuItem> entries (Extension x, Tab t, WebKit.HitTestResult hit, string? under) {
        var list = new List<WebKit.ContextMenuItem> ();
        for (int i = 0; i < x.menu.length && list.length () < 60; i++) {
            var o = x.menu[i];
            if (menu_id (o, "parentId") != under || !fits (o, t, hit) || o.has_member ("visible") && !Manifest.flag (o, "visible")) continue;
            var kind = Manifest.member_text (o, "type") ?? "normal";
            if (kind == "separator") { list.append (new WebKit.ContextMenuItem.separator ()); continue; }
            var title = shorten ((Manifest.member_text (o, "title") ?? x.name).replace ("%s", "the selection").replace ("&", ""), 80);
            var id = menu_id (o, "id");
            var inside = entries (x, t, hit, id);
            if (inside.length () > 0) { list.append (new WebKit.ContextMenuItem.with_submenu (title, new WebKit.ContextMenu.with_items (inside))); continue; }
            var name = "extension-" + x.id + "-" + i.to_string ();
            bool ticks = kind == "checkbox" || kind == "radio", on = Manifest.flag (o, "checked");
            var act = ticks ? new SimpleAction.stateful (name, null, new Variant.boolean (on)) : new SimpleAction (name, null);
            act.set_enabled (!o.has_member ("enabled") || Manifest.flag (o, "enabled"));
            var info = new Json.Object ();
            info.set_member ("menuItemId", o.dup_member ("id"));
            if (o.has_member ("parentId")) info.set_member ("parentMenuItemId", o.dup_member ("parentId"));
            if (hit.context_is_link ()) info.set_string_member ("linkUrl", hit.link_uri);
            if (hit.context_is_image ()) { info.set_string_member ("srcUrl", hit.image_uri); info.set_string_member ("mediaType", "image"); }
            if (hit.context_is_media ()) { info.set_string_member ("srcUrl", hit.media_uri); info.set_string_member ("mediaType", "video"); }
            info.set_boolean_member ("editable", hit.context_is_editable ());
            info.set_int_member ("frameId", 0);
            if (ticks) { info.set_boolean_member ("wasChecked", on); info.set_boolean_member ("checked", kind == "radio" || !on); }
            bool selected = hit.context_is_selection ();
            act.activate.connect (() => chosen.begin (x, t, info, selected));
            list.append (new WebKit.ContextMenuItem.from_gaction (act, title, null));
        }
        return list;
    }

    /// Text or a number, as the extension has it.
    private static string? menu_id (Json.Object o, string name) { return o.has_member (name) && !o.get_null_member (name) ? Json.to_string (o.get_member (name), false) : null; }

    private static bool fits (Json.Object o, Tab t, WebKit.HitTestResult hit) {
        var wanted = Manifest.texts (o, "contexts");
        if (wanted.length == 0) wanted = { "page" };
        bool plain = !hit.context_is_link () && !hit.context_is_image () && !hit.context_is_media () && !hit.context_is_editable () && !hit.context_is_selection ();
        if (!("all" in wanted || "page" in wanted && plain || "link" in wanted && hit.context_is_link () || "image" in wanted && hit.context_is_image ()
            || ("video" in wanted || "audio" in wanted) && hit.context_is_media () || "editable" in wanted && hit.context_is_editable () || "selection" in wanted && hit.context_is_selection ())) return false;
        return listed (o, "documentUrlPatterns", t.shown_uri) && listed (o, "targetUrlPatterns", hit.link_uri ?? hit.image_uri ?? hit.media_uri ?? "");
    }

    private static bool listed (Json.Object o, string name, string url) {
        var patterns = Manifest.texts (o, name);
        foreach (var s in patterns) { var p = Pattern.read (s); if (p != null && p.matches (url)) return true; }
        return patterns.length == 0;
    }

    private async void chosen (Extension x, Tab t, Json.Object info, bool selected) {
        if (t.gone || !shown_in (x, t.in_private)) return;
        // choosing it is as good as opening it from the toolbar
        lend (x, t);
        if (may_see (x, t)) {
            info.set_string_member ("pageUrl", t.shown_uri);
            if (selected) try { info.set_string_member ("selectionText", (yield t.view.evaluate_javascript ("String(getSelection())", -1, x.world, null)).to_string ()); } catch (Error e) { }
        } else foreach (unowned string name in new string[] { "linkUrl", "srcUrl" }) if (info.has_member (name) && !x.manifest.has ("activeTab")) info.remove_member (name);
        tell (x, "menus.clicked", "[" + object_text (info) + "," + object_text (tab_info (x, t)) + "]");
    }

    // ── its own pages ──

    /// A page of its own for the popup and the settings window. close_page () when it's done with.
    public WebKit.WebView open_page (Extension x, string path, string kind = "page", bool in_window = false) {
        if (x.session == null && session == null) {
            session = new WebKit.NetworkSession.ephemeral ();
            session.set_itp_enabled (true);
            app.downloads.follow (session);         // what it hands over to be saved
        }
        var ucm = new WebKit.UserContentManager ();
        ucm.add_script (new WebKit.UserScript (shim_for (x, kind), WebKit.UserContentInjectedFrames.ALL_FRAMES, WebKit.UserScriptInjectionTime.START, null, null));
        bool join = kind == "page" && x.background != null && x.joins;
        var view = join ? (WebKit.WebView) Object.new (typeof (WebKit.WebView), "related-view", x.background, "user-content-manager", ucm, "settings", settings_for (x))
            : (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", x.session ?? session, "user-content-manager", ucm, "settings", settings_for (x));
        view.set_cors_allowlist (x.choice.narrowed (x.manifest.hosts));
        // (it's asked for with the rest, before the extension is added)
        view.permission_request.connect ((v, req) => {
            var its = owner (v);
            if (req is ClipboardPermissionRequest && its != null && its.manifest.has ("clipboardRead")) req.allow (); else req.deny ();
            return true;
        });
        var door = new Door (this, x, ucm, null, view);
        door.in_window = in_window;
        view.set_data<Door> ("door", door);
        view.decide_policy.connect (keep_home);
        x.pages.add (view);
        if (join) {
            view.set_data<bool> ("joined", true);
            // the background's process went, and this with it: it comes back alone
            view.web_process_terminated.connect ((v, why) => { if (owner (v) != null) v.load_uri (v.uri); });
        }
        view.load_uri (x.base_uri + path);
        return view;
    }

    /// The page's door knows which tab it's in, so that it can be told.
    public void put_in_tab (WebKit.WebView view, Tab t) { view.get_data<Door> ("door").host = t; }

    public void close_page (Extension x, WebKit.WebView view) {
        WebKit.WebView last = view;            // the list may hold the only other hold on it
        if (!x.pages.remove (view)) return;
        last.get_data<Door> ("door").shut ();
        forget (last);
        // (one that shares its background's leaves that be)
        if (last.get_data<bool> ("joined")) last.try_close (); else last.terminate_web_process ();
    }

    /// Its pages stay its own: they go nowhere else, in a frame either. A link opens in a tab.
    private bool keep_home (WebKit.WebView view, WebKit.PolicyDecision d, WebKit.PolicyDecisionType type) {
        if (type == WebKit.PolicyDecisionType.RESPONSE) return false;
        var a = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ();
        var to = a.get_request ().uri;
        var x = owner (view);
        // (blob: is what it made itself, to be saved)
        if (x != null && type == WebKit.PolicyDecisionType.NAVIGATION_ACTION && (to.has_prefix (x.base_uri) || to.has_prefix ("blob:" + x.base_uri) || to == "about:blank" || to == "about:srcdoc")) return false;
        d.ignore ();
        if (x != null && to.has_prefix (x.base_uri)) app.show_extension_page (x, to.substring (x.base_uri.length));
        else if (x != null && a.is_user_gesture () && (to.has_prefix ("https://") || to.has_prefix ("http://"))) app.ordinary_window ().add_tab (to, true);
        return true;
    }

    /// Many look which browser they're in, to choose how they work. One made for another is told it's in that one, in its own
    /// pages only: told of Safari, some wait for an Apple program.
    private WebKit.Settings settings_for (Extension x) {
        if (!x.manifest.for_chrome && !x.manifest.for_firefox && !x.manifest.has ("clipboardRead")) return settings;
        var s = new WebKit.Settings ();
        s.enable_developer_extras = true;
        s.javascript_can_access_clipboard = x.manifest.has ("clipboardRead");
        s.enable_write_console_messages_to_stdout = settings.enable_write_console_messages_to_stdout;
        if (x.manifest.for_chrome || x.manifest.for_firefox) s.user_agent = x.manifest.for_firefox ? "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"
            : "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36";
        return s;
    }

    private Extension? owner (WebKit.WebView? view) {
        for (int i = 0; i < all.length; i++) if (view != null && all[i].pages.find (view)) return all[i];
        return null;
    }

    /// crimson-extension://: a file of the extension's own folder, to its own pages, and to web pages what it opened to them.
    private void serve (WebKit.URISchemeRequest req) {
        var view = req.get_web_view ();
        var x = owner (view);
        string? house = null, path = null;
        try { var u = Uri.parse (req.get_uri (), UriFlags.ENCODED); house = u.get_host (); path = u.get_path (); } catch (Error e) { }
        Tab? t = null;
        bool open = false;
        if (x == null) {
            app.each_tab ((one) => { if (one.view == view) t = one; });
            for (int i = 0; i < all.length; i++) if (all[i].house == house) x = all[i];
            if (t == null || x == null || path == null || !shown_in (x, t.in_private)) { req.finish_error (new FileError.NOENT ("Not found")); return; }
            if (path == "/" + FRAME_DOOR) { frame_asks.begin (x, t, req); return; }
            var name = Uri.unescape_string (path) ?? "";
            for (int i = 0; i < x.manifest.open_files.length; i++) if (x.manifest.open_files[i].gives (name, t.shown_uri)) open = true;
        }
        uint8[]? data = null;
        string type = "text/html";
        if (x != null && house == x.house && path != null) {
            if (path == "/" + BACKGROUND) { if (t == null) data = background_page (x).data; }
            else {
                var file = file_in (x.root, path);
                try { if (file != null) FileUtils.get_data (file, out data); } catch (Error e) { data = null; }
                if (file != null) type = type_of (file);
                if (type == "text/css" && data != null) { data += 0; var css = homed (x, ((string) data).make_valid ()); data = css.data; }
            }
        }
        // a page in a frame needs opening to. The pictures and scripts it's made of come the same way with nothing to tell
        // them by, so while there's such a frame, the page round it could show them too. There are no secrets in a package
        if (t != null && !open && (type == "text/html" || !framed_in (x, t))) data = null;
        if (data == null) { req.finish_error (new FileError.NOENT ("Not found")); return; }
        var once = "";
        if (t != null && type == "text/html") {
            var key = Uuid.string_random ();
            once = Uuid.string_random ();
            if (t.seat.frame_keys.length > 500) t.seat.frame_keys.remove_all ();        // a page that keeps asking
            t.seat.frame_keys[key] = x.id;
            data += 0;
            var page = "<!doctype html><script nonce=\"" + once + "\">" + shim_for (x, "frame", key).replace ("</", "<\\/") + "document.currentScript.remove()</script>" + ((string) data).make_valid ();
            data = page.data;
        }
        var reply = new WebKit.URISchemeResponse (new MemoryInputStream.from_data (data), data.length);
        reply.set_content_type (type);
        reply.set_status (200, null);
        var h = new Soup.MessageHeaders (Soup.MessageHeadersType.RESPONSE);
        var from = string.joinv (" ", x.choice.narrowed (x.manifest.hosts, true));
        var code = "'self'" + (once != "" ? " 'nonce-" + once + "'" : "") + (x.manifest.wasm ? " 'wasm-unsafe-eval'" : "") + (path == "/" + BACKGROUND ? worker_files (x) : "");
        h.append ("Content-Security-Policy", "default-src 'self'; script-src %s; object-src 'none'; base-uri 'self'; form-action 'self'; frame-src 'self'; worker-src 'self' blob:; ".printf (code)
            + "style-src 'self' 'unsafe-inline' %s; font-src 'self' data: %s; img-src 'self' data: blob: %s; media-src 'self' data: blob: %s; connect-src 'self' data: blob: %s".printf (from, from, from, from, from));
        h.append ("Content-Type", type);            // these headers replace the type set above
        h.append ("X-Content-Type-Options", "nosniff");
        if (open && type != "text/html") h.append ("Access-Control-Allow-Origin", "*");
        reply.set_http_headers ((owned) h);
        req.finish_with_response (reply);
    }

    private static bool framed_in (Extension x, Tab t) {
        foreach (unowned string id in t.seat.frame_keys.get_values ()) if (id == x.id) return true;
        return false;
    }

    /// A frame has no door of its own: one would be the page's as well. It asks at an address, with the key it was served with,
    /// which the page around it can't read. The answer's first letter says whether it went well.
    private async void frame_asks (Extension x, Tab t, WebKit.URISchemeRequest req) {
        string said;
        try {
            var body = req.get_http_body ();
            var all = new MemoryOutputStream.resizable ();
            if (body != null) yield all.splice_async (body, OutputStreamSpliceFlags.CLOSE_TARGET);
            all.close ();
            var bytes = all.steal_as_bytes ().get_data ();
            uint8[] text = bytes;
            text += 0;
            var p = new Json.Parser ();
            p.load_from_data (((string) text).make_valid ());
            var o = Manifest.as_object (p.get_root ());
            var key = o != null ? Manifest.member_text (o, "key") : null;
            if (key == null || t.seat.frame_keys[key] != x.id || !o.has_member ("args") || o.get_member ("args").get_node_type () != Json.NodeType.ARRAY) throw new IOError.PERMISSION_DENIED ("Not a request");
            var got = yield perform (new Door.of_frame (this, x, t), Manifest.member_text (o, "api") ?? "", new Args (o.get_array_member ("args")));
            said = "+" + (got ?? "");
        } catch (Error e) { said = "-" + e.message; }
        var reply = new WebKit.URISchemeResponse (new MemoryInputStream.from_data (said.data), said.length);
        reply.set_content_type ("text/plain");
        reply.set_status (200, null);
        req.finish_with_response (reply);
    }

    /// A service worker takes in other files as it runs (importScripts), and here that means running their text. So that no
    /// other text runs that way, the page's rules name each file it could be by its checksum.
    private static string worker_files (Extension x) {
        if (!x.manifest.worker || x.manifest.background_module || !("importScripts" in (x.read (x.manifest.background[0]) ?? ""))) return "";
        var list = new StringBuilder ();
        sum_files (x, x.root, "", list);
        return list.str;
    }

    private static void sum_files (Extension x, string folder, string at, StringBuilder list) {
        try {
            var d = Dir.open (folder);
            unowned string? n;
            while ((n = d.read_name ()) != null && list.len < 100000) {
                var path = Path.build_filename (folder, n);
                if (FileUtils.test (path, FileTest.IS_SYMLINK)) continue;
                if (FileUtils.test (path, FileTest.IS_DIR)) { sum_files (x, path, at + n + "/", list); continue; }
                var text = n.has_suffix (".js") ? x.read (at + n) : null;
                if (text == null) continue;
                var sum = new Checksum (ChecksumType.SHA256);
                sum.update (text.data, text.length);
                var bytes = new uint8[32];
                size_t size = 32;
                sum.get_digest (bytes, ref size);
                list.append (" 'sha256-").append (Base64.encode (bytes)).append ("'");
            }
        } catch (Error e) { }
    }

    private static string type_of (string file) {
        string[,] types = { { ".html", "text/html" }, { ".htm", "text/html" }, { ".js", "text/javascript" }, { ".mjs", "text/javascript" }, { ".jsm", "text/javascript" }, { ".css", "text/css" },
            { ".json", "application/json" }, { ".svg", "image/svg+xml" }, { ".png", "image/png" }, { ".jpg", "image/jpeg" }, { ".gif", "image/gif" },
            { ".webp", "image/webp" }, { ".woff2", "font/woff2" }, { ".woff", "font/woff" }, { ".ttf", "font/ttf" }, { ".wasm", "application/wasm" }, { ".mp4", "video/mp4" }, { ".webm", "video/webm" }, { ".mp3", "audio/mpeg" }, { ".ogg", "audio/ogg" } };
        for (int i = 0; i < types.length[0]; i++) if (file.down ().has_suffix (types[i, 0])) return types[i, 1];
        return "application/octet-stream";
    }

    private static string background_page (Extension x) {
        var h = new StringBuilder ("<!doctype html><meta charset=utf-8><body>");
        for (int i = 0; i < x.manifest.background.length; i++)
            h.append_printf ("<script%s src=\"/%s\"></script>", x.manifest.background_module ? " type=module" : "", html_escape (x.manifest.background[i]));
        return h.str;
    }

    /// Starts its background afresh, and tells it `first` once it's listening.
    private void wake (Extension x, string? first, string arg = "") {
        bool new_here = x.session == null;
        x.move_in ();
        if (new_here && x.session != null) app.downloads.follow (x.session);
        make_rules.begin (x);
        if (x.manifest.has ("idle")) extras.watch.begin ();
        x.watches = x.starting = false;
        if (x.hidden != null) { var old = x.hidden; x.hidden = null; close_page (x, old); }
        if (x.background != null) { var old = x.background; x.background = null; close_page (x, old); }
        if (x.manifest.background.length == 0 && x.manifest.background_page == null) return;
        var view = open_page (x, x.manifest.background_page ?? BACKGROUND, "background");
        x.background = view;
        x.starting = x.manifest.has ("webRequestBlocking");
        if (x.starting) view.load_changed.connect ((v, ev) => {
            var it = owner (v);
            if (ev != WebKit.LoadEvent.FINISHED || it == null || it.background != v || !it.starting) return;
            // what it asked for by then is still on its way here
            Timeout.add (500, () => {
                if (it.background == v && it.starting) { it.starting = false; requests.look (); }
                return Source.REMOVE;
            });
        });
        // one that starts again before it had time for what it was told hears it once more: many set themselves up then
        if (first != null) { x.untold = first; x.untold_more = arg; }
        if (x.untold != null) {
            ulong once = 0;
            string name = x.untold, more = x.untold_more;
            once = view.load_changed.connect ((v, ev) => {
                if (ev != WebKit.LoadEvent.FINISHED) return;
                v.disconnect (once);
                say.begin (v, null, name, "[" + more + "]");
                Timeout.add (2000, () => { var it = owner (v); if (it != null && it.background == v) it.untold = null; return Source.REMOVE; });
            });
        }
        view.web_process_terminated.connect ((v, why) => {
            var it = owner (v);
            if (it == null || it.background != v || why == WebKit.WebProcessTerminationReason.TERMINATED_BY_API) return;
            forget (v);
            it.crashes++;
            if (!it.given_up) { v.reload (); return; }
            printerr ("online: extension %s keeps crashing; left stopped\n", it.id);
            it.watches = it.starting = false;           // pages don't wait for it any more
            settle_all ();
        });
    }

    private void stop (Extension x) {
        // scripts it left in pages are cut off, even if it starts again
        var its = new GenericArray<Tab> ();
        app.each_tab ((t) => {
            for (int i = t.seat.doors.length - 1; i >= 0; i--) if (t.seat.doors[i].ext == x) { t.seat.doors[i].shut (); t.seat.doors.remove_index (i); }
            frames.forget (t.view, x);
            if (t.guest == x) its.add (t);
        });
        for (int i = 0; i < its.length; i++) its[i].leave ();
        x.background = null;
        while (x.pages.length > 0) close_page (x, x.pages[0]);
        x.rest ();
        x.title = x.name;
    }

    /// Its rules, from the package and those it added, made into what WebKit takes.
    private async void make_rules (Extension x) {
        int mine = ++x.filters_made;
        x.turns = new Turns ();
        if (!x.manifest.blocks) return;
        string[] names = {}, texts = {};
        var on = x.sets_on ();
        for (int i = 0; i < x.manifest.rule_sets.length; i++) {
            var set = x.manifest.rule_sets[i];
            if (!(set.id in on)) continue;
            var json = x.read (set.path);
            if (json == null) { missing (x, set.path); continue; }
            names += "%d".printf (i);
            texts += json;
        }
        foreach (unowned string kind in new string[] { "dynamic", "session" }) {
            var list = new Json.Array ();
            var rules = kind == "session" ? session_rules (x) : x.kept (kind);
            for (int i = 0; i < rules.length; i++) list.add_object_element (rules[i]);
            if (list.get_length () == 0) continue;
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (list);
            names += kind;
            texts += Json.to_string (n, false);
        }
        var made = new GenericArray<WebKit.UserContentFilter> ();
        var turns = new Turns ();
        string[] used = {}, lists = {};
        for (int i = 0; i < names.length; i++) {
            lists += "";
            try {
                int left_out;
                lists[i] = rules_as_filters (texts[i], out left_out, turns);
                if (left_out > 0) printerr ("online: extension %s: %d of its blocking rules can't be used here\n", x.id, left_out);
            } catch (Error e) { printerr ("online: extension %s: %s\n", x.id, e.message); }
        }
        // at once: WebKit takes its time over the rest
        x.turns = turns;
        requests.look ();
        for (int i = 0; i < names.length; i++) {
            if (lists[i] == "") continue;
            try {
                var rules = filters_to_webkit (lists[i], null, false, null);
                var name = "%s-%s-%s".printf (x.id, names[i], Checksum.compute_for_string (ChecksumType.SHA256, rules).substring (0, 16));
                WebKit.UserContentFilter? f = null;
                try { f = yield rule_store.load (name); } catch (Error e) { }       // compiled before
                if (f == null) f = yield rule_store.save (name, new Bytes (rules.data));
                made.add (f);
                used += name;
            } catch (Error e) { printerr ("online: extension %s: %s\n", x.id, e.message); }
            if (x.filters_made != mine) return;         // changed again meanwhile
        }
        x.filters = made;
        settle_all ();
        app.happened ("extension-rules");
        // what it changes as it runs would pile up
        foreach (var old in yield rule_store.fetch_identifiers (null))
            if ((old.has_prefix (x.id + "-dynamic-") || old.has_prefix (x.id + "-session-")) && !(old in used)) try { yield rule_store.remove (old, null); } catch (Error e) { }
    }

    private static GenericArray<Json.Object> session_rules (Extension x) {
        try { return Manifest.objects (x.shelf ("session-kept").read ({ "session" }), "session"); } catch (Error e) { return new GenericArray<Json.Object> (); }
    }

    // ── messages ──

    /// An event, to its background and its open pages.
    internal void tell (Extension x, string name, string args) {
        for (int i = 0; i < x.pages.length; i++) say.begin (x.pages[i], null, name, args);
    }

    /// Its scripts in a page and in the frames there.
    private void tell_tab (Extension x, Tab t, string name, string args) {
        say.begin (t.view, x.world, name, args);
        var inside = frames.at (x, t.view);
        for (int i = 0; i < inside.length; i++) {
            var o = new Json.Object ();
            o.set_string_member ("what", "tell");
            o.set_string_member ("name", name);
            o.set_string_member ("args", args);
            frames.send (inside[i], o);
        }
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

    /// What scripts in pages may ask for. The rest is for the extension's own pages.
    private const string[] FROM_PAGES = { "answer", "frame.open", "frame.next", "runtime.send", "runtime.options", "port.open", "port.post", "port.next", "port.close",
        "storage.get", "storage.set", "storage.remove", "storage.clear", "page.script" };

    private async string? perform (Door door, string name, Args a) throws Error {
        var x = door.ext;
        if (door.tab != null && !(name in FROM_PAGES)) throw new IOError.PERMISSION_DENIED ("Scripts in pages can't use %s", name);
        if (name.has_prefix ("storage.")) return storage (door, name, a);
        if (name.has_prefix ("cookies.")) return yield Cookies.act (x, app.session.get_cookie_manager (), name, a.object (0));
        if (name.has_prefix ("kept.")) return kept (x, name, a);
        if (name == "port.open") {
            var to = new GenericArray<WebKit.WebView> ();
            bool into = door.tab == null && a.node (1) != null;
            Tab? t = into ? tab_of (x, a.number (1)) : null;
            bool own = into && t.guest == x;
            var inside = new GenericArray<FrameEnd> ();
            if (into) {
                if (a.number (3) <= 0) to.add (t.view);
                if (a.number (3) != 0) inside = frames.at (x, t.view, a.number (3));
            } else for (int i = 0; i < x.pages.length; i++) if (x.pages[i] != door.view) to.add (x.pages[i]);
            return ports.open (x, door.where, to, inside, frames, into && !own ? x.world : null, a.text (0) ?? "", object_text (sender (door, a.object (2))));
        }
        if (name.has_prefix ("frame.")) {
            if (door.tab == null || door.framed) throw new IOError.PERMISSION_DENIED ("This is for scripts in a page's frames");
            if (name == "frame.next") return yield frames.next (x, door.where, a.text (0));
            var at = a.text (0) ?? "";
            return quoted (frames.open (x, door.where, at, door.tab.seat.frame_number (at)).key);
        }
        if (name == "program.open") {
            if (!x.manifest.has ("nativeMessaging")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for nativeMessaging");
            string path;
            var file = Program.find (Program.places (), a.text (0) ?? "", x.manifest.gecko_id, out path);
            return ports.open_program (x, door.where, new Program (file, path, x.manifest.gecko_id));
        }
        if (name.has_prefix ("alarms.")) return yield alarms (x, door, name.substring (7), a);
        if (Extras.has (name)) return yield extras.act (x, name, a);
        if (name.has_prefix ("port.")) return yield ports.act (x, door.where, name, a.text (0), a.text (1), a.json (2));
        switch (name) {
        case "answer":
            answered (door, a);
            return null;
        case "runtime.send": {
            var to = new GenericArray<WebKit.WebView> ();
            for (int i = 0; i < x.pages.length; i++) if (x.pages[i] != door.view) to.add (x.pages[i]);
            return yield ask (x, to, null, null, a.json (0), sender (door, a.object (1)));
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
            bool own = to != null && to.has_prefix (x.base_uri), front = o.get_boolean_member_with_default ("active", true);
            if (to != null && !own && !web (to)) throw new IOError.PERMISSION_DENIED ("Only web pages can be opened");
            var t = own ? app.show_extension_page (x, to.substring (x.base_uri.length), front) : app.ordinary_window ().add_tab (to ?? START_URL, front);
            if (o.has_member ("index")) t.move_to ((int) o.get_int_member_with_default ("index", 0));
            return object_text (tab_info (x, t));
        }
        case "tabs.update": {
            var t = tab_of (x, a.number (0));
            var o = a.object (1);
            var to = Manifest.member_text (o, "url");
            if (to != null && to.has_prefix (x.base_uri) && t.guest != x) {
                app.show_extension_page (x, to.substring (x.base_uri.length));
                to = null;
            }
            if (to != null && !web (to) && !to.has_prefix (x.base_uri)) throw new IOError.PERMISSION_DENIED ("Only web pages can be opened");
            if (to != null) t.load (to);
            if (o.get_boolean_member_with_default ("active", false)) t.come_forward ();
            if (o.has_member ("muted")) t.view.is_muted = o.get_boolean_member_with_default ("muted", false);
            return object_text (tab_info (x, t));
        }
        case "tabs.reload":
            tab_of (x, a.number (0)).reload ();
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
            // to the page and every frame, unless it says which
            if (a.number (3) <= 0) to.add (t.view);
            return yield ask (x, to, a.number (3) != 0 ? frames.at (x, t.view, a.number (3)) : null, t.guest == x ? null : x.world, a.json (1), sender (door, a.object (2)));
        }
        case "tabs.move": {
            var t = tab_of (x, a.number (0));
            t.move_to (a.number (1));
            return object_text (tab_info (x, t));
        }
        case "tabs.highlight": {
            Tab? found = null;
            var front = app.browsers.data;
            app.each_tab ((t) => { if (front != null && t.window_id == front.get_id () && t.place == a.number (0) && shown_in (x, t.in_private)) found = t; });
            if (found == null) throw new IOError.NOT_FOUND ("No tab at %d", a.number (0));
            found.come_forward ();
            return null;
        }
        case "tabs.duplicate": {
            var t = tab_of (x, a.number (0));
            return object_text (tab_info (x, t.again ()));
        }
        case "tabs.back":
            tab_of (x, a.number (0)).view.go_back ();
            return null;
        case "tabs.forward":
            tab_of (x, a.number (0)).view.go_forward ();
            return null;
        case "tabs.enlarge": {
            var t = tab_of (x, a.number (0));
            var to = a.object (1).get_double_member_with_default ("to", 1);
            t.zoom_by (to <= 0 ? 0 : to / t.view.zoom_level);
            return null;
        }
        case "panel.show":
            if (x.manifest.panel == null && x.panel_now == null) throw new IOError.NOT_FOUND ("It has no panel");
            show_panel (x, a.node (0) == null ? x.panel_window == null : a.yes (0));
            return null;
        case "panel.is":
            return x.panel_window != null ? "true" : "false";
        case "panel.set":
            x.panel_now = a.text (0);
            return null;
        case "panel.button":
            x.panel_by_button = a.yes (0);
            return null;
        case "tabs.zoom": {
            var b = new char[double.DTOSTR_BUF_SIZE];
            return tab_of (x, a.number (0)).view.zoom_level.to_str (b);
        }
        case "tabs.capture": {
            var t = tab_of (x, a.number (0));
            if (!(t.guest == x || may_see (x, t))) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
            return quoted (yield capture (t, a.object (1)));
        }
        case "nav.frames": {
            var t = tab_of (x, a.number (0));
            var list = new Json.Array ();
            bool sees = may_see (x, t);
            list.add_object_element (frame_info (0, sees || x.manifest.has ("tabs") ? t.shown_uri : ""));
            var there = frames.at (x, t.view);
            int[] told = {};
            for (int i = 0; i < there.length; i++) {
                if (there[i].number in told || !x.choice.may_see (x.manifest, there[i].url)) continue;
                told += there[i].number;
                list.add_object_element (frame_info (there[i].number, there[i].url));
            }
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (list);
            return Json.to_string (n, false);
        }
        case "page.window": {
            var w = new PageWindow (app, x, a.text (0) ?? "", a.number (1), a.number (2));
            w.present ();
            return null;
        }
        case "action.open":
            var w = app.browsers.data;
            if (w == null || !shown_in (x, w.private_window)) throw new IOError.NOT_FOUND ("No window to open it in");
            w.extensions.bring_up (x);
            return null;
        case "runtime.restart":
            Idle.add (() => { restart (x); return Source.REMOVE; });       // not from under the page that's asking
            return null;
        case "scripting.run":
        case "scripting.css":
            return yield script (x, name == "scripting.css", a);
        case "requests.watch":
            if (door.view != x.background || !x.manifest.has ("webRequest")) throw new IOError.PERMISSION_DENIED ("Only its background can watch requests");
            x.watches = true;
            x.starting = false;
            requests.look ();
            return null;
        case "tabs.current":
            return door.host != null ? object_text (tab_info (x, door.host)) : door.in_window ? object_text (window_info (door)) : null;
        case "menus.set":
            if (!x.manifest.has ("contextMenus") && !x.manifest.has ("menus")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for menus");
            x.menu = Manifest.objects (a.object (0), "all");
            return null;
        case "notify": {
            if (!x.manifest.has ("notifications")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for notifications");
            var n = new Notification (shorten (Manifest.member_text (a.object (0), "title") ?? x.name, 100));
            // whose it is, whatever it says
            n.set_body (shorten (Manifest.member_text (a.object (0), "message") ?? "", 400) + "\n" + x.name);
            n.set_default_action_and_target_value ("app.extension-notice", new Variant ("(ss)", x.id, a.text (1) ?? ""));
            app.send_notification ("extension-" + x.id + "-" + (a.text (1) ?? ""), n);
            return null;
        }
        case "notify.clear":
            app.withdraw_notification ("extension-" + x.id + "-" + (a.text (0) ?? ""));
            return null;
        case "hidden.open":
            if (!x.manifest.has ("offscreen")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for offscreen");
            if (x.hidden != null) throw new IOError.EXISTS ("Only a single offscreen document may be created.");
            x.hidden = open_page (x, a.text (0) ?? "");
            return null;
        case "hidden.close":
            if (x.hidden == null) throw new IOError.NOT_FOUND ("No current offscreen document.");
            var old = x.hidden;
            x.hidden = null;
            close_page (x, old);
            return null;
        case "hidden.is":
            return x.hidden != null ? "true" : "false";
        case "action.popup":
            x.popup_now = a.text (0) ?? "";
            changed ();
            return null;
        case "permissions.ask":
            return (yield give_more (x, a.object (0))) ? "true" : "false";
        case "permissions.drop":
            return drop (x, a.object (0)) ? "true" : "false";
        case "page.script":
            yield run_open (door, a.text (0) ?? "");
            return null;
        case "permissions.contains": {
            var o = a.object (0);
            foreach (var kind in Manifest.texts (o, "data_collection")) if (!x.manifest.sends_now (kind)) return "false";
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
            var data = new Json.Array ();
            foreach (var kind in x.manifest.sends) data.add_string_element (kind);
            for (int i = 0; i < x.manifest.sending.length; i++) data.add_string_element (x.manifest.sending[i]);
            o.set_array_member ("data_collection", data);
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

    /// Lists the browser keeps for an extension and acts on: scripts it added, the person's scripts, its blocking rules.
    private const string[,] KEPT = { { "scripts", "scripting" }, { "user", "userScripts" }, { "dynamic", "" }, { "session", "" }, { "sets", "" } };
    private const int MOST_RULES = 30000;

    private string? kept (Extension x, string name, Args a) throws Error {
        var kind = a.text (0) ?? "";
        bool may = false;
        for (int i = 0; i < KEPT.length[0]; i++) if (KEPT[i, 0] == kind) may = KEPT[i, 1] != "" ? x.manifest.has (KEPT[i, 1]) : x.manifest.blocks;
        if (!may) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for that");
        var shelf = x.shelf (kind == "session" ? "session-kept" : "kept");
        if (name == "kept.get") {
            if (kind == "sets") {
                var on = new Json.Array ();
                foreach (var id in x.sets_on ()) on.add_string_element (id);
                var n = new Json.Node (Json.NodeType.ARRAY);
                n.set_array (on);
                return Json.to_string (n, false);
            }
            var all = new Json.Array ();
            if (kind == "session") { var o = shelf.read ({ kind }); return o.has_member (kind) ? Json.to_string (o.get_member (kind), false) : "[]"; }
            var had = x.kept (kind);
            for (int i = 0; i < had.length; i++) all.add_object_element (had[i]);
            var node = new Json.Node (Json.NodeType.ARRAY);
            node.set_array (all);
            return Json.to_string (node, false);
        }
        var list = a.node (1);
        if (name != "kept.set" || list == null || list.get_node_type () != Json.NodeType.ARRAY) throw new IOError.INVALID_ARGUMENT ("Not a list");
        if (list.get_array ().get_length () > MOST_RULES) throw new IOError.NO_SPACE ("Too many");
        var set = new Json.Object ();
        set.set_member (kind, list.copy ());
        if (kind == "scripts" || kind == "user") foreach (var c in Manifest.objects (set, kind)) Injection.read (c);       // refuses what can't be read
        uint changes = 0;
        if (kind == "scripts") {
            var passing = new Json.Array ();
            var stay = new Json.Array ();
            foreach (var c in Manifest.objects (set, kind)) if ((Manifest.member_text (c, "id") ?? "").has_prefix (Extension.PASSING)) passing.add_object_element (c); else stay.add_object_element (c);
            set.set_array_member (kind, stay);
            var brief = new Json.Object ();
            brief.set_array_member (kind, passing);
            changes = x.shelf ("session-kept").change (brief, {}, false).get_size ();
        }
        if (shelf.change (set, {}, false).get_size () + changes == 0) return null;
        if (kind == "scripts" || kind == "user") { x.read_added (); settle_all (); } else make_rules.begin (x);
        return null;
    }

    /// The extension asks for more of what its manifest lists as optional. The person decides.
    private async bool give_more (Extension x, Json.Object o) throws Error {
        string[] more = {}, names = {}, places = {}, can = {};
        foreach (unowned string kind in new string[] { "permissions", "origins" })
            foreach (var p in Manifest.texts (o, kind)) {
                var place = Pattern.read (p);
                if (place != null ? holds (x, place) : x.manifest.has (p)) continue;
                if (place != null) {
                    bool asked = false;
                    for (int i = 0; i < x.manifest.hosts.length; i++) if (x.manifest.hosts[i].covers (place)) asked = true;
                    if (!asked && !x.manifest.may_ask (p)) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't list %s", p);
                    places += p;
                } else if (!x.manifest.may_ask (p)) { if (p in Manifest.KNOWN) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't list %s", p); return false; }
                else names += p;
                more += p;
            }
        foreach (var kind in Manifest.texts (o, "data_collection")) {
            if (x.manifest.sends_now (kind)) continue;
            if (!(kind in x.manifest.may_send)) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't list %s", kind);
            more += Manifest.SEND + kind;
            can += Manifest.send_words (kind);
        }
        if (more.length == 0) return true;
        if (x.told_no) return false;
        x.told_no = true;                       // one question at a time
        var words = new Manifest (x.root);
        string[] before = x.manifest.in_words ();
        string[] given = x.choice.granted;
        foreach (var m in more) given += m;
        words.also (given);
        foreach (var w in words.in_words ()) if (!(w in before)) can += w;
        foreach (var p in places) {
            var at = Pattern.read (p);
            can += at.site == "" ? "Do so on every site" : "Do so on " + at.site;
        }
        if (can.length == 0) can += string.joinv (", ", names);
        if ((yield Crimson.ask (app.active_window, "Let %s do more?".printf (x.name), "It asks to:\n• " + string.joinv ("\n• ", can), { "Don't Allow", "Allow" }, 0, 1)) != 1) return false;
        x.told_no = false;
        if (!x.running) return false;
        x.choice.granted = given;
        x.manifest.also (given);
        x.choice.agreed = x.manifest.asks ();           // else it asks for more than was agreed to, and stops
        foreach (var p in places) {
            var at = Pattern.read (p);
            if (at.site == "") x.choice.everywhere = true; else if (!x.choice.has_site (at.site)) x.choice.sites.add (at.site);
        }
        choices.save ();
        for (int i = 0; i < x.pages.length; i++) x.pages[i].set_cors_allowlist (x.choice.narrowed (x.manifest.hosts));
        settle_all ();
        tell (x, "permissions.added", "[" + object_text (o) + "]");
        return true;
    }

    /// The extension gives back what the person let it send. The rest it was given it keeps.
    private bool drop (Extension x, Json.Object o) throws Error {
        bool all = true;
        foreach (unowned string kind in new string[] { "permissions", "origins" }) if (Manifest.texts (o, kind).length > 0) all = false;
        foreach (var kind in Manifest.texts (o, "data_collection")) if (kind in x.manifest.sends) all = false; else let_send (x, kind, false);
        return all;
    }

    /// What the person lets it send out, of what it may ask to.
    public void let_send (Extension x, string kind, bool on) throws Error {
        if (!(kind in x.manifest.may_send) || x.manifest.sends_now (kind) == on) return;
        string[] left = {}, before = x.choice.granted;
        foreach (var g in before) if (g != Manifest.SEND + kind) left += g;
        if (on) left += Manifest.SEND + kind;
        x.choice.granted = left;
        try { choices.save (); } catch (Error e) { x.choice.granted = before; throw e; }
        if (on) x.manifest.sending.add (kind); else x.manifest.sending.remove (find_in (x.manifest.sending, kind));
        var list = new Json.Array ();
        list.add_string_element (kind);
        var o = new Json.Object ();
        o.set_array_member ("data_collection", list);
        tell (x, on ? "permissions.added" : "permissions.removed", "[" + object_text (o) + "]");
        changed ();
    }

    /// From one of its other pages, for its background, which keeps them.
    private async string? alarms (Extension x, Door door, string name, Args a) throws Error {
        if (!x.manifest.has ("alarms")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for alarms");
        if (name == "rang") {
            if (door.view != x.background) throw new IOError.PERMISSION_DENIED ("The background says so");
            for (int i = 0; i < x.pages.length; i++) if (x.pages[i] != x.background) say.begin (x.pages[i], null, "alarm", "[" + a.json (0) + "]");
            return null;
        }
        if (!(name in new string[] { "create", "clear", "clearAll", "get", "getAll" })) throw new IOError.NOT_SUPPORTED ("Crimson Online doesn't offer alarms.%s", name);
        if (x.background == null) throw new IOError.NOT_FOUND ("It has no background to keep them");
        var v = new VariantDict ();
        v.insert ("name", "s", name);
        v.insert ("args", "s", a.whole ());
        var got = yield x.background.call_async_javascript_function ("return __crimson.alarms(name, args)", -1, v.end (), null, null);
        return got.is_string () ? got.to_string () : null;
    }

    /// A script of its own that the page's rules turned away, run among the page's own if its manifest opens it to that page.
    private async void run_open (Door door, string path) throws Error {
        var x = door.ext;
        var t = door.tab;
        if (t == null || door.framed || !may_see (x, t)) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
        var name = Uri.unescape_string (path) ?? "";
        bool open = false;
        for (int i = 0; i < x.manifest.open_files.length; i++) if (x.manifest.open_files[i].gives (name, t.shown_uri)) open = true;
        var file = open ? file_in (x.root, path) : null;
        if (file == null || type_of (file) != "text/javascript") throw new FileError.NOENT ("Not found");
        string text;
        FileUtils.get_contents (file, out text);
        try { yield t.view.evaluate_javascript (only_on (t) + text, -1, null, x.base_uri + path.substring (1)); }
        catch (WebKit.JavascriptError.INVALID_RESULT e) { }         // it ran, and came to something that can't be sent
    }

    /// The page may have changed under a script meanwhile, or be about to: so it checks where it is as it starts.
    private static string only_on (Tab t) { return "if (location.hostname !== " + quoted (Choice.site_of (t.shown_uri)) + ") throw new Error('The page changed');\n"; }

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
        if (area != "local" && area != "sync" && (area != "session" || door.tab != null && !x.session_open)) throw new IOError.PERMISSION_DENIED ("No such storage here");
        if (name == "storage.open") { if (door.tab == null && area == "session") x.session_open = a.yes (1); return null; }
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
        if (area != "session" || x.session_open)
            app.each_tab ((t) => {
                if (!shown_in (x, t.in_private)) return;
                tell_tab (x, t, "storage", "[" + text + ",\"" + area + "\"]");
                tell_tab (x, t, "storage." + area, "[" + text + "]");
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
        o.set_boolean_member ("highlighted", t.in_front);
        o.set_boolean_member ("discarded", t.waiting_for != null);
        foreach (unowned string never in new string[] { "pinned", "hidden" }) o.set_boolean_member (never, false);
        o.set_boolean_member ("audible", t.view.is_playing_audio);
        var muted = new Json.Object ();
        muted.set_boolean_member ("muted", t.view.is_muted);
        o.set_object_member ("mutedInfo", muted);
        o.set_int_member ("width", t.view.get_width ());
        o.set_int_member ("height", t.view.get_height ());
        // where it is only with leave
        if (t.guest == x || t.guest == null && (x.manifest.has ("tabs") || may_see (x, t))) {
            o.set_string_member ("url", t.waiting_for ?? t.shown_uri);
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
                foreach (var w in want) { var p = Pattern.read (w); if (o.has_member ("url") && (p != null ? p.matches (o.get_string_member ("url")) : t.guest == x && Pattern.glob (w, o.get_string_member ("url")))) one = true; }
                if (!one) return;
            }
            list.add_object_element (o);
        });
        var n = new Json.Node (Json.NodeType.ARRAY);
        n.set_array (list);
        return Json.to_string (n, false);
    }

    /// A page of its own in a window, told as a tab: many go by which one they're in. -1 is how the others say "no real tab".
    private static Json.Object window_info (Door door) {
        var o = new Json.Object ();
        foreach (unowned string name in new string[] { "id", "windowId", "index" }) o.set_int_member (name, -1);
        o.set_boolean_member ("active", true);
        o.set_boolean_member ("incognito", false);
        o.set_string_member ("status", "complete");
        o.set_string_member ("url", door.view.uri ?? "");
        o.set_string_member ("title", door.view.title ?? "");
        return o;
    }

    /// Who's asking. `told` is what a script in a frame says of itself: which frame it's in can't be known here.
    private Json.Object sender (Door door, Json.Object told) {
        var o = new Json.Object ();
        o.set_string_member ("id", door.ext.id);
        if (door.framed) {
            o.set_object_member ("tab", tab_info (door.ext, door.tab));
            o.set_string_member ("url", door.ext.base_uri);
            o.set_string_member ("origin", door.ext.base_uri.substring (0, door.ext.base_uri.length - 1));
            o.set_int_member ("frameId", door.tab.seat.frame_number (door.ext.base_uri));
        } else if (door.tab != null) {
            o.set_object_member ("tab", tab_info (door.ext, door.tab));
            var frame = Manifest.member_text (told, "frame");
            o.set_int_member ("frameId", frame != null ? door.tab.seat.frame_number (frame) : 0);
            var at = frame ?? door.tab.shown_uri;
            if (frame != null ? door.ext.choice.may_see (door.ext.manifest, frame) : may_see (door.ext, door.tab)) {
                o.set_string_member ("url", at);
                int cut = at.index_of_char ('/', at.index_of ("://") + 3);
                o.set_string_member ("origin", cut > 0 ? at.substring (0, cut) : at);
            }
        } else if (door.view != null && door.view.uri != null) o.set_string_member ("url", door.view.uri);
        if (door.host != null) o.set_object_member ("tab", tab_info (door.ext, door.host));
        else if (door.in_window) o.set_object_member ("tab", window_info (door));
        if (door.tab == null) o.set_string_member ("origin", door.ext.base_uri.substring (0, door.ext.base_uri.length - 1));
        return o;
    }

    private async string? script (Extension x, bool css, Args a) throws Error {
        if (!x.manifest.has ("scripting")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for scripting");
        var t = tab_of (x, a.number (0));
        bool everywhere = a.text (6) == "all", person = css && a.yes (5);
        int frame = css && a.number (4) > 0 ? a.number (4) : 0;
        var at = frame > 0 ? t.seat.frame_address (frame) : t.shown_uri;
        if (at == null) throw new IOError.NOT_FOUND ("No frame with id %d", frame);
        if (frame > 0 ? !x.choice.may_see (x.manifest, at) : !may_see (x, t)) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
        string[] parts = {};
        if (a.text (1) != null) parts += a.text (1);
        else foreach (var f in a.texts (2) ?? new string[0]) {
            var text = x.read (f);
            if (text == null) throw new IOError.NOT_FOUND ("Can't read %s", f);
            parts += css || a.yes (4) ? text : with_imports (text);
        }
        if (css) for (int i = 0; i < parts.length; i++) parts[i] = homed (x, parts[i]);
        if (css && (frame > 0 || person)) {
            foreach (var part in parts) coat (x, t.seat, part, at, frame == 0, a.yes (3));
            if (everywhere) {
                var there = frames.at (x, t.view);
                for (int i = 0; i < there.length; i++) if (x.choice.may_see (x.manifest, there[i].url)) foreach (var part in parts) coat (x, t.seat, part, there[i].url, false, a.yes (3));
            }
            return null;
        }
        // which frames: the page itself, unless it says others
        bool top = true;
        var inside = new GenericArray<FrameEnd> ();
        if (everywhere) inside = frames.at (x, t.view);
        else if (a.node (6) != null && a.node (6).get_node_type () == Json.NodeType.ARRAY) {
            var which = a.node (6).get_array ();
            top = false;
            for (uint i = 0; i < which.get_length (); i++) {
                int n = new Args (which).number (i);
                if (n == 0) { top = true; continue; }
                var there = frames.at (x, t.view, n);
                if (there.length == 0 || !x.choice.may_see (x.manifest, there[0].url)) throw new IOError.NOT_FOUND ("No frame with id %d", n);
                for (int k = 0; k < there.length; k++) inside.add (there[k]);
            }
        }
        if (!css && a.yes (4) && inside.length > 0) {
            if (!everywhere) throw new IOError.NOT_SUPPORTED ("Among the page's own scripts, only in the page itself");
            inside.length = 0;
        }
        var results = new GenericArray<string> ();
        int waiting = 1;
        for (int i = 0; i < inside.length; i++) {
            if (!x.choice.may_see (x.manifest, inside[i].url)) continue;
            waiting++;
            var end = inside[i];
            run_inside.begin (x, end, css, parts, a, (o, r) => {
                try {
                    var said = run_inside.end (r);
                    results.add ("{\"frameId\":%d,\"result\":%s}".printf (end.number, said ?? "null"));
                } catch (Error e) { }                // it's gone, or it isn't there for this
                if (--waiting == 0) script.callback ();
            });
        }
        Error? wrong = null;
        if (top) try { results.insert (0, "{\"frameId\":0,\"result\":" + (yield run_top (x, t, css, parts, a)) + "}"); } catch (Error e) { wrong = e; }
        if (--waiting > 0) yield;
        if (wrong != null) throw wrong;
        if (css) return null;
        var list = new StringBuilder ("[");
        for (int i = 0; i < results.length; i++) list.append (i > 0 ? "," : "").append (results[i]);
        return list.append ("]").str;
    }

    /// In one frame: ours there does it (wait_in_frame, in data/ext-shim.js).
    private async string? run_inside (Extension x, FrameEnd end, bool css, string[] parts, Args a) throws Error {
        var o = new Json.Object ();
        o.set_string_member ("what", "run");
        o.set_boolean_member ("css", css);
        o.set_boolean_member ("off", css && a.yes (3));
        var list = new Json.Array ();
        foreach (var p in parts) list.add_string_element (p);
        o.set_array_member ("parts", list);
        if (!css && a.text (1) != null && !a.yes (5)) o.set_string_member ("args", a.text (3) ?? "[]");
        var q = new Question ();
        q.ext = x;
        var token = Uuid.string_random ();
        questions[token] = q;
        q.asked.add (end.key);
        o.set_string_member ("token", token);
        frames.send (end, o);
        if (!q.settled) { q.resume = run_inside.callback; yield; }
        questions.remove (token);
        if (!q.heard) throw new IOError.NOT_FOUND ("The frame is gone");
        if (q.failed != null) throw new IOError.FAILED ("%s", q.failed);
        return q.value;
    }

    /// In the page itself. What it came to, as JSON.
    private async string run_top (Extension x, Tab t, bool css, string[] parts, Args a) throws Error {
        var view = t.view;
        string? world = a.yes (4) ? null : x.world;             // among the page's own scripts, or in its own world
        var known = yield view.evaluate_javascript ("typeof __crimson", -1, x.world, null);
        if (known.to_string () != "object") yield view.evaluate_javascript (shim_for (x, "content"), -1, x.world, null);
        string result = "null";
        foreach (var part in parts) {
            if (t.gone || !may_see (x, t)) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
            var guard = only_on (t);
            var v = new VariantDict ();
            JSC.Value got;
            if (css) {
                v.insert ("text", "s", part);
                v.insert ("off", "s", a.yes (3) ? "yes" : "");         // (it takes no booleans)
                got = yield view.call_async_javascript_function (guard + "const put = globalThis.__crimsonSheets ||= new Map(), had = put.get(text); if (off || had) { if (off && had) { document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== had); put.delete(text); } return; } const s = new CSSStyleSheet(); s.replaceSync(text); put.set(text, s); document.adoptedStyleSheets = [...document.adoptedStyleSheets, s];", -1, v.end (), x.world, null);
            } else if (a.text (1) != null && !a.yes (5)) {
                v.insert ("args", "s", a.text (3) ?? "[]");
                got = yield view.call_async_javascript_function (guard + "return JSON.stringify(await (" + part + ")(...JSON.parse(args)))", -1, v.end (), world, null);
                result = got.is_string () ? got.to_string () : "null";
            } else {
                try { got = yield view.evaluate_javascript (guard + part, -1, world, null); }
                catch (WebKit.JavascriptError.INVALID_RESULT e) { result = "null"; continue; }          // it ran, and came to something that can't be sent
                result = got.is_undefined () ? "null" : got.to_json (0) ?? "null";
            }
        }
        return result;
    }

    private static Json.Object frame_info (int number, string url) {
        var o = new Json.Object ();
        o.set_int_member ("frameId", number);
        o.set_int_member ("parentFrameId", number == 0 ? -1 : 0);
        o.set_boolean_member ("errorOccurred", false);
        o.set_string_member ("url", url);
        return o;
    }

    /// The part of the page that's in view, as a data: address.
    private static async string capture (Tab t, Json.Object o) throws Error {
        var picture = yield t.view.get_snapshot (WebKit.SnapshotRegion.VISIBLE, WebKit.SnapshotOptions.NONE, null);
        var png = picture.save_to_png_bytes ();
        if (Manifest.member_text (o, "format") != "jpeg") return "data:image/png;base64," + Base64.encode (png.get_data ());
        uint8[] data;
        var quality = o.get_int_member_with_default ("quality", 92).clamp (0, 100).to_string ();
        new Gdk.Pixbuf.from_stream (new MemoryInputStream.from_bytes (png)).save_to_buffer (out data, "jpeg", "quality", quality);
        return "data:image/jpeg;base64," + Base64.encode (data);
    }

    // ── keys ──

    /// The key that works for a command now: none of the browser's own, nor one that an extension before it has. "" for none.
    public string key_for (Extension x, Command c) {
        var key = x.wanted_key (c);
        return key == "" || taken (key, x, c) != null ? "" : key;
    }

    /// Whose the key is already, for the person; null when it's free. With no command, the whole list counts.
    public string? taken (string key, Extension? x, Command? c, bool all_of_them = false) {
        if (app.has_key (Shortcuts.accelerator (key))) return "Crimson Online";
        for (int i = 0; i < all.length; i++) {
            if (!all[i].running) continue;
            for (int k = 0; k < all[i].manifest.commands.length; k++) {
                var other = all[i].manifest.commands[k];
                if (other == c && all[i] == x) { if (all_of_them) continue; return null; }
                if (all[i].wanted_key (other) == key) return all[i].name;
            }
        }
        return null;
    }

    /// A key was pressed in `w`. True when it was an extension's.
    public bool pressed (BrowserWindow w, Gdk.Event event) {
        for (int i = 0; i < all.length; i++) {
            var x = all[i];
            if (!shown_in (x, w.private_window)) continue;
            for (int k = 0; k < x.manifest.commands.length; k++) {
                var c = x.manifest.commands[k];
                var wanted = x.wanted_key (c);
                uint key = 0;
                Gdk.ModifierType mods = 0;
                if (wanted == "" || !Gtk.accelerator_parse (Shortcuts.accelerator (wanted), out key, out mods)) continue;
                if (((Gdk.KeyEvent) event).matches (key, mods) != Gdk.KeyMatch.EXACT || taken (wanted, x, c) != null) continue;
                does (w, x, c);
                return true;
            }
        }
        return false;
    }

    /// What its key does.
    public void does (BrowserWindow w, Extension x, Command c) {
        var t = w.current;
        if (t == null) return;
        if (c.opens) { w.extensions.bring_up (x); return; }
        lend (x, t);
        tell (x, "command", "[" + quoted (c.name) + "," + object_text (tab_info (x, t)) + "]");
    }

    /// Something of the kind happened that every extension with leave to know is told.
    internal void tell_those (string permission, string name, string args) {
        for (int i = 0; i < all.length; i++) if (all[i].running && all[i].manifest.has (permission)) tell (all[i], name, args);
    }

    internal void look_again () { changed (); }

    /// Puts `text` over what's at `on` in the tab, or takes it off. As the person's own style it reaches into every part of
    /// the page, and the page can't undo it.
    private static void coat (Extension x, Seat seat, string text, string on, bool top, bool off) {
        string where;
        try {
            // (its patterns have no ports)
            var u = Uri.parse (on, UriFlags.ENCODED);
            var host = u.get_host () ?? "";
            where = u.get_scheme () + "://" + (":" in host ? "[" + host + "]" : host) + (u.get_path () == "" ? "/" : u.get_path ()) + "*";
        } catch (Error e) { return; }
        for (int i = 0; i < seat.coats.length; i++) {
            var c = seat.coats[i];
            if (c.ext != x || c.text != text || c.on != where) continue;
            if (off) { seat.ucm.remove_style_sheet (c.sheet); seat.coats.remove_index (i); }
            return;
        }
        if (off) return;
        var fresh = new Coat ();
        fresh.ext = x;
        fresh.text = text;
        fresh.on = where;
        fresh.sheet = new WebKit.UserStyleSheet (text, top ? WebKit.UserContentInjectedFrames.TOP_FRAME : WebKit.UserContentInjectedFrames.ALL_FRAMES, WebKit.UserStyleLevel.USER, { where }, null);
        seat.coats.add (fresh);
        seat.ucm.add_style_sheet (fresh.sheet);
    }

    // ── asking and answering ──

    /// Puts a message to `to` and waits for the first that has an answer.
    private async string? ask (Extension x, GenericArray<WebKit.WebView> to, GenericArray<FrameEnd>? inside, string? world, string message, Json.Object from) throws Error {
        var q = new Question ();
        q.ext = x;
        var token = Uuid.string_random ();          // not to be guessed
        questions[token] = q;
        for (int i = 0; i < to.length; i++) q.asked.add (Question.page (to[i]));
        for (int i = 0; inside != null && i < inside.length; i++) q.asked.add (inside[i].key);
        bool any = q.asked.length > 0;
        for (int i = 0; inside != null && i < inside.length; i++) {
            var o = new Json.Object ();
            o.set_string_member ("what", "message");
            o.set_string_member ("text", message);
            o.set_string_member ("from", object_text (from));
            o.set_string_member ("token", token);
            frames.send (inside[i], o);
        }
        for (int i = 0; i < to.length; i++) put.begin (q, to[i], world, message, object_text (from), token);
        if (any && !q.settled) { q.resume = ask.callback; yield; }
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
        if (heard > 0) q.heard = true; else q.without (Question.page (view));
    }

    private void answered (Door door, Args a) {
        var q = questions[a.text (0) ?? ""];
        if (q == null || q.ext != door.ext || q.settled) return;
        var place = Question.page (door.where);
        if (a.text (4) != null) {
            if (frames.find (door.ext, door.where, a.text (4)) == null) return;
            place = a.text (4);
        }
        if (!q.asks (place)) return;
        if (a.text (3) == "deaf") { q.without (place); return; }         // nobody listens in that frame
        q.heard = true;
        if (a.yes (3)) { q.without (place); return; }
        if (a.yes (2)) q.failed = a.text (1) ?? "It failed"; else q.value = a.json (1);
        q.settle ();
    }

    /// `view` won't answer any more: it's closed, or at another page.
    public void forget (WebKit.WebView view) {
        foreach (var q in questions.get_values ()) q.without (Question.page (view));
        frames.forget (view);
        ports.forget (view);
    }
}

}
