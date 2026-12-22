// SPDX-License-Identifier: GPL-3.0-or-later
// What an extension is, apart from running it (extensions.vala): the standard WebExtensions manifest as Safari, Firefox
// and Chrome read it, the sites it may see, and what the person agreed to. No GTK here, so it's tested by itself
// (test/ext-test.vala).
namespace Online.Ext {

public errordomain ManifestError { UNREADABLE, NOT_SUPPORTED }

/// Which pages: "https://*.example.org/news/*", "<all_urls>".
public class Pattern : Object {
    /// "http", "https" or "*" for both. Nothing else can be asked for.
    public string scheme { get; private set; }
    /// The host in lower case, "" for any.
    public string site { get; private set; }
    public bool subdomains { get; private set; }
    public string path { get; private set; }

    /// Null when it isn't a pattern, or is for something other than web pages.
    public static Pattern? read (string text) {
        var p = new Pattern ();
        if (text == "<all_urls>") { p.scheme = "*"; p.site = ""; p.subdomains = true; p.path = "/*"; return p; }
        int at = text.index_of ("://");
        if (at < 0) return null;
        p.scheme = text.substring (0, at);
        if (p.scheme != "*" && p.scheme != "http" && p.scheme != "https") return null;
        var rest = text.substring (at + 3);
        int slash = rest.index_of_char ('/');
        if (slash < 0) return null;
        p.site = rest.substring (0, slash).down ();
        p.path = rest.substring (slash);
        if (p.site == "*") { p.site = ""; p.subdomains = true; }
        else if (p.site.has_prefix ("*.")) { p.site = p.site.substring (2); p.subdomains = true; }
        return p.site == "" && !p.subdomains || !(p.site == "" || is_host (p.site)) || !p.path.is_ascii () ? null : p;
    }

    public static bool is_host (string s) {
        if (s == "" || s.length > 253 || s.has_prefix (".") || s.has_suffix (".") || ".." in s) return false;
        for (int i = 0; i < s.length; i++) if (!s[i].isalnum () && s[i] != '-' && s[i] != '.') return false;
        return true;
    }

    public bool covers_site (string at) { return site == "" || at == site || subdomains && at.has_suffix ("." + site); }

    public bool matches (string url) {
        try {
            var u = Uri.parse (url, UriFlags.ENCODED);
            var s = u.get_scheme ();
            if (s != "http" && s != "https" || scheme != "*" && scheme != s) return false;
            if (!covers_site ((u.get_host () ?? "").down ())) return false;
            var where = u.get_path () == "" ? "/" : u.get_path ();
            if (u.get_query () != null) where += "?" + u.get_query ();
            return glob (path, where);
        } catch (Error e) { return false; }
    }

    /// `*` for anything, and nothing else special.
    public static bool glob (string pattern, string text) {
        var parts = pattern.split ("*");
        if (parts.length == 1) return pattern == text;
        if (!text.has_prefix (parts[0])) return false;
        int at = parts[0].length;
        for (int i = 1; i < parts.length - 1; i++) {
            int found = text.index_of (parts[i], at);
            if (found < 0) return false;
            at = found + parts[i].length;
        }
        var last = parts[parts.length - 1];
        return text.length - at >= last.length && text.has_suffix (last);
    }

    /// For WebKit's own lists: one per scheme. With `only` (a site the person allowed), no wider than that site; none
    /// when the pattern doesn't reach it.
    public string[] for_webkit (string? only) {
        string where;
        if (only != null) {
            if (!covers_site (only)) return {};
            where = only;
        } else where = place ();
        string[] list = {};
        foreach (unowned string s in new string[] { "http", "https" })
            if (scheme == "*" || scheme == s) list += s + "://" + where + path;
        return list;
    }

    /// For a Content-Security-Policy: where an extension's own pages may fetch from.
    public string[] sources (string? only) {
        if (only != null && !covers_site (only)) return {};
        string[] list = {};
        foreach (unowned string s in new string[] { "http", "https" }) {
            if (scheme != "*" && scheme != s) continue;
            if (only != null) list += s + "://" + only + ":*";
            else if (site == "") list += s + ":";
            else {
                list += s + "://" + site + ":*";
                if (subdomains) list += s + "://*." + site + ":*";
            }
        }
        return list;
    }

    private string place () {
        if (site == "") return "*";
        return subdomains ? "*." + site : site;
    }

    public string to_text () { return scheme + "://" + place () + path; }
}

/// Scripts and styles that go into pages.
public class Injection : Object {
    public GenericArray<Pattern> matches = new GenericArray<Pattern> ();
    public GenericArray<Pattern> excludes = new GenericArray<Pattern> ();
    public GenericArray<string> js = new GenericArray<string> ();
    public GenericArray<string> css = new GenericArray<string> ();
    public bool all_frames;
    public bool at_start;
}

public class Manifest : Object {
    public string text { get; private set; }
    public string name { get; private set; }
    public string version { get; private set; }
    public string description { get; private set; default = ""; }
    public string? icon { get; private set; }
    public string? popup { get; private set; }
    public bool has_action { get; private set; }
    public string? options { get; private set; }
    public string? background_page { get; private set; }
    public bool background_module { get; private set; }
    public GenericArray<string> background = new GenericArray<string> ();
    public GenericArray<string> permissions = new GenericArray<string> ();
    public GenericArray<Pattern> hosts = new GenericArray<Pattern> ();
    public GenericArray<Injection> scripts = new GenericArray<Injection> ();
    public GenericArray<string> rules = new GenericArray<string> ();
    /// _locales' messages, by name in lower case, as {"message", "placeholders"}; null when there are none.
    public Json.Object? messages { get; private set; }

    /// What the runner gives an extension. One that asks for anything else isn't run: half-working would look like a fault.
    private const string[] KNOWN = { "storage", "unlimitedStorage", "tabs", "activeTab", "scripting", "alarms", "declarativeNetRequest" };

    /// The manifest of the extension in `root`.
    public Manifest (string root) throws Error {
        FileUtils.get_contents (Path.build_filename (root, "manifest.json"), out _text);
        var parser = new Json.Parser ();
        parser.load_from_data (_text);
        var o = as_object (parser.get_root ());
        if (o == null) throw new ManifestError.UNREADABLE ("its manifest isn't an object");
        int64 format = o.get_int_member_with_default ("manifest_version", 0);
        if (format != 3) throw new ManifestError.NOT_SUPPORTED ("it's written for version %s of the format, not 3", format.to_string ());
        read_messages (root, member_text (o, "default_locale"));
        name = local (member_text (o, "name") ?? "");
        version = member_text (o, "version") ?? "";
        description = local (member_text (o, "description") ?? "");
        if (name == "" || version == "") throw new ManifestError.UNREADABLE ("its manifest has no name or version");

        foreach (var p in texts (o, "permissions")) {
            if (!(p in KNOWN)) throw new ManifestError.NOT_SUPPORTED ("it needs \"%s\", which Crimson Online doesn't offer", p);
            permissions.add (p);
        }
        read_patterns (o, "host_permissions", hosts);
        read_background (o);
        read_scripts (o);

        var action = member_object (o, "action");
        has_action = action != null;
        if (action != null) popup = member_path (action, "default_popup");
        var ui = member_object (o, "options_ui");
        options = ui != null ? member_path (ui, "page") : member_path (o, "options_page");
        var icons = member_object (o, "icons");
        int best = 0;
        if (icons != null)
            foreach (var size in icons.get_members ()) {
                int n = int.parse (size);
                if (n > best && n <= 128) { best = n; icon = member_path (icons, size); }
            }
        var dnr = member_object (o, "declarative_net_request");
        if (dnr != null)
            foreach (var r in objects (dnr, "rule_resources"))
                if (r.get_boolean_member_with_default ("enabled", true)) rules.add (member_path (r, "path") ?? "");
        if (rules.length > 0 && !has ("declarativeNetRequest")) rules.length = 0;
    }

    public bool has (string permission) {
        for (int i = 0; i < permissions.length; i++) if (permissions[i] == permission) return true;
        return false;
    }

    /// Every site it asks to see, for its own pages and its scripts in others'.
    public GenericArray<Pattern> sites () {
        var all = new GenericArray<Pattern> ();
        for (int i = 0; i < hosts.length; i++) all.add (hosts[i]);
        for (int i = 0; i < scripts.length; i++)
            for (int k = 0; k < scripts[i].matches.length; k++) all.add (scripts[i].matches[k]);
        return all;
    }

    /// All it asks for, sorted: what the person agrees to, and what a new version's is compared with.
    public string[] asks () {
        var list = new GenericArray<string> ();
        for (int i = 0; i < permissions.length; i++) list.add (permissions[i]);
        var places = sites ();
        for (int i = 0; i < places.length; i++) list.add (places[i].to_text ());
        list.sort (strcmp);
        string[] once = {};
        for (int i = 0; i < list.length; i++) if (i == 0 || list[i] != list[i - 1]) once += list[i];
        return once;
    }

    /// What it can do, in plain words, the weightiest first.
    public string[] in_words () {
        string[] list = {};
        var places = sites ();
        bool every = false;
        var names = new GenericArray<string> ();
        for (int i = 0; i < places.length; i++) {
            if (places[i].site == "") every = true;
            else if (!names.find_with_equal_func (places[i].site, str_equal)) names.add (places[i].site);
        }
        if (every) list += "Read and change pages on any site you allow";
        else if (names.length > 0) {
            var some = new StringBuilder ();
            for (int i = 0; i < names.length && i < 3; i++) some.append (i > 0 ? ", " : "").append (names[i]);
            if (names.length > 3) some.append (" and %d more".printf (names.length - 3));
            list += "Read and change pages on " + some.str;
        }
        if (has ("tabs")) list += "See the addresses and titles of your open tabs";
        if (has ("activeTab")) list += "Read and change the page in front when you open it";
        if (rules.length > 0) list += "Stop pages on any site from loading some things";
        if (has ("storage") || has ("unlimitedStorage")) list += "Keep its own settings and data on this computer";
        if (list.length == 0) list += "Nothing on your pages";
        return list;
    }

    // ── reading it ──

    public static Json.Object? as_object (Json.Node? n) { return n != null && n.get_node_type () == Json.NodeType.OBJECT ? n.get_object () : null; }

    public static string? member_text (Json.Object o, string name) {
        var n = o.has_member (name) ? o.get_member (name) : null;
        return n != null && n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : null;
    }

    private static Json.Object? member_object (Json.Object o, string name) { return o.has_member (name) ? as_object (o.get_member (name)) : null; }

    /// A file of its own, from its root.
    private static string? member_path (Json.Object o, string name) {
        var p = member_text (o, name);
        while (p != null && p.has_prefix ("/")) p = p.substring (1);
        return p == "" ? null : p;
    }

    public static string[] texts (Json.Object o, string name) {
        string[] list = {};
        var n = o.has_member (name) ? o.get_member (name) : null;
        if (n == null || n.get_node_type () != Json.NodeType.ARRAY) return list;
        var a = n.get_array ();
        for (uint i = 0; i < a.get_length (); i++) {
            var e = a.get_element (i);
            if (e.get_node_type () == Json.NodeType.VALUE && e.get_value_type () == typeof (string)) list += e.get_string ();
        }
        return list;
    }

    private static GenericArray<Json.Object> objects (Json.Object o, string name) {
        var list = new GenericArray<Json.Object> ();
        var n = o.has_member (name) ? o.get_member (name) : null;
        if (n == null || n.get_node_type () != Json.NodeType.ARRAY) return list;
        for (uint i = 0; i < n.get_array ().get_length (); i++) {
            var e = as_object (n.get_array ().get_element (i));
            if (e != null) list.add (e);
        }
        return list;
    }

    private static void read_patterns (Json.Object o, string name, GenericArray<Pattern> into) throws ManifestError {
        foreach (var t in texts (o, name)) {
            var p = Pattern.read (t);
            if (p != null) into.add (p);
            else if (!t.has_prefix ("file:") && !t.has_prefix ("ftp:")) throw new ManifestError.NOT_SUPPORTED ("\"%s\" isn't a site it can ask for", t);
        }
    }

    private void read_background (Json.Object o) {
        var b = member_object (o, "background");
        if (b == null) return;
        background_page = member_path (b, "page");
        background_module = member_text (b, "type") == "module";
        foreach (var s in texts (b, "scripts")) background.add (s);
        // a service worker runs as an ordinary background script here
        var worker = member_path (b, "service_worker");
        if (background.length == 0 && worker != null) background.add (worker);
    }

    private void read_scripts (Json.Object o) throws ManifestError {
        foreach (var c in objects (o, "content_scripts")) {
            if (member_text (c, "world") == "MAIN") throw new ManifestError.NOT_SUPPORTED ("it puts scripts among the page's own");
            var one = new Injection ();
            read_patterns (c, "matches", one.matches);
            read_patterns (c, "exclude_matches", one.excludes);
            foreach (var s in texts (c, "js")) one.js.add (s);
            foreach (var s in texts (c, "css")) one.css.add (s);
            one.all_frames = c.get_boolean_member_with_default ("all_frames", false);
            one.at_start = member_text (c, "run_at") == "document_start";
            scripts.add (one);
        }
    }

    private void read_messages (string root, string? fallback) {
        if (fallback == null) return;
        var found = new Json.Object ();
        // the fallback's first, then the person's language over it
        string[] order = { fallback };
        foreach (unowned string l in Intl.get_language_names ()) if (!("." in l) && !("@" in l) && l != "C") { order += l; break; }
        foreach (var l in order) {
            if ("/" in l || ".." in l) continue;
            try {
                var p = new Json.Parser ();
                p.load_from_file (Path.build_filename (root, "_locales", l, "messages.json"));
                var o = as_object (p.get_root ());
                if (o != null) foreach (var key in o.get_members ()) found.set_member (key.down (), o.dup_member (key));
            } catch (Error e) { }
        }
        if (found.get_size () > 0) messages = found;
    }

    /// "__MSG_name__" in the person's language.
    private string local (string s) {
        if (messages == null || !s.has_prefix ("__MSG_") || !s.has_suffix ("__") || s.length < 9) return s;
        var m = member_object (messages, s.substring (6, s.length - 8).down ());
        return m != null ? member_text (m, "message") ?? s : s;
    }
}

/// What the person chose for one extension: ~/.config/redstaros/online-extensions.json.
public class Choice : Object {
    public bool on;
    /// On every site it asks for, not only those in `sites`.
    public bool everywhere;
    public bool in_private;
    /// The person's own extension: the folder they chose. Null for one that came with the system.
    public string? folder;
    /// What was agreed to when it was added. A version that asks for more waits until that's agreed to as well.
    public string[] agreed = {};
    public GenericArray<string> sites = new GenericArray<string> ();

    public bool has_site (string site) { return sites.find_with_equal_func (site, str_equal); }

    public bool covers (Manifest m) {
        foreach (var a in m.asks ()) if (!(a in agreed)) return false;
        return true;
    }

    /// May it see `url`, which its manifest has to ask for as well?
    public bool may_see (Manifest m, string url) {
        var places = m.sites ();
        for (int i = 0; i < places.length; i++) if (places[i].matches (url)) return everywhere || has_site (site_of (url));
        return false;
    }

    public static string site_of (string url) {
        try { return (Uri.parse (url, UriFlags.ENCODED).get_host () ?? "").down (); } catch (Error e) { return ""; }
    }

    /// `patterns` narrowed to the sites the person allowed, as WebKit takes them.
    public string[] narrowed (GenericArray<Pattern> patterns, bool as_sources = false) {
        string[] list = {};
        for (int i = 0; i < patterns.length; i++) {
            if (everywhere) { foreach (var s in as_sources ? patterns[i].sources (null) : patterns[i].for_webkit (null)) list += s; continue; }
            for (int k = 0; k < sites.length; k++)
                foreach (var s in as_sources ? patterns[i].sources (sites[k]) : patterns[i].for_webkit (sites[k])) list += s;
        }
        return list;
    }
}

public class Choices : Object {
    private string path;
    private HashTable<string, Choice> all = new HashTable<string, Choice> (str_hash, str_equal);
    /// The file is there but can't be read: it's left alone, nothing is on, and nothing is saved over it.
    public bool damaged { get; private set; }
    /// Developer mode: the person's own extensions may be loaded and run.
    public bool developer;

    public Choices (string path) {
        this.path = path;
        if (!FileUtils.test (path, FileTest.EXISTS)) return;
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var o = Manifest.as_object (p.get_root ());
            if (o == null || o.get_int_member_with_default ("Format", 0) != 1) { damaged = true; return; }
            developer = o.get_boolean_member_with_default ("Developer", false);
            var list = Manifest.as_object (o.get_member ("Extensions"));
            if (list == null) return;
            foreach (var id in list.get_members ()) {
                var e = Manifest.as_object (list.get_member (id));
                if (e == null) continue;
                var c = new Choice ();
                c.on = e.get_boolean_member_with_default ("On", false);
                c.everywhere = e.get_boolean_member_with_default ("Everywhere", false);
                c.in_private = e.get_boolean_member_with_default ("Private", false);
                c.agreed = Manifest.texts (e, "Agreed");
                if (is_own (id)) c.folder = Manifest.member_text (e, "Folder");
                foreach (var s in Manifest.texts (e, "Sites")) if (Pattern.is_host (s)) c.sites.add (s);
                all[id] = c;
            }
        } catch (Error e) { damaged = true; }
    }

    public Choice of (string id) {
        if (!all.contains (id)) all[id] = new Choice ();
        return all[id];
    }

    /// Names given to the person's own start so, and the system's can't: neither passes for the other.
    public static bool is_own (string id) { return id.has_prefix ("own-"); }

    /// The same folder has the same name every time, so what it keeps is found again.
    public static string own_id (string folder) { return "own-" + Checksum.compute_for_string (ChecksumType.SHA256, folder).substring (0, 16); }

    public GenericArray<string> own () {
        var ids = new GenericArray<string> ();
        foreach (unowned string id in all.get_keys ()) if (is_own (id) && all[id].folder != null) ids.add (id);
        ids.sort (strcmp);
        return ids;
    }

    public void put (string id, Choice c) { all[id] = c; }
    public void forget (string id) { all.remove (id); }

    public void save () throws Error {
        if (damaged) throw new FileError.INVAL ("%s can't be read, so it was left as it is", path);
        var b = new Json.Builder ();
        b.begin_object ().set_member_name ("Format").add_int_value (1).set_member_name ("Developer").add_boolean_value (developer).set_member_name ("Extensions").begin_object ();
        var ids = all.get_keys ();
        ids.sort (strcmp);
        foreach (unowned string id in ids) {
            var c = all[id];
            b.set_member_name (id).begin_object ();
            if (c.folder != null) b.set_member_name ("Folder").add_string_value (c.folder);
            b.set_member_name ("On").add_boolean_value (c.on);
            b.set_member_name ("Everywhere").add_boolean_value (c.everywhere);
            b.set_member_name ("Private").add_boolean_value (c.in_private);
            b.set_member_name ("Sites").begin_array ();
            for (int i = 0; i < c.sites.length; i++) b.add_string_value (c.sites[i]);
            b.end_array ().set_member_name ("Agreed").begin_array ();
            foreach (var a in c.agreed) b.add_string_value (a);
            b.end_array ().end_object ();
        }
        b.end_object ().end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.root = b.get_root ();
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        FileUtils.set_contents_full (path, g.to_data (null) + "\n", -1, FileSetContentsFlags.CONSISTENT, 0600);
    }
}

/// An extension's own data: one object in one file (or only in memory), and what changed in it.
public class Shelf : Object {
    private const int64 LIMIT = 10 * 1024 * 1024;
    private string? path;
    private bool limited;
    private Json.Object data = new Json.Object ();
    private bool damaged;

    public Shelf (string? path, bool limited) {
        this.path = path;
        this.limited = limited;
        if (path == null || !FileUtils.test (path, FileTest.EXISTS)) return;
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var o = Manifest.as_object (p.get_root ());
            if (o != null) data = o; else damaged = true;
        } catch (Error e) { damaged = true; }
    }

    /// `keys`, or everything when null.
    public Json.Object read (string[]? keys) throws Error {
        usable ();
        var o = new Json.Object ();
        foreach (var k in data.get_members ()) if (keys == null || k in keys) o.set_member (k, data.dup_member (k));
        return o;
    }

    /// Puts `set` in and takes `remove` out (everything when `clear`); gives {key: {oldValue, newValue}}. What can't be
    /// saved isn't kept either.
    public Json.Object change (Json.Object? set, string[] remove, bool clear) throws Error {
        usable ();
        var next = new Json.Object ();
        var changes = new Json.Object ();
        foreach (var k in data.get_members ()) {
            if (!clear && !(k in remove)) { next.set_member (k, data.dup_member (k)); continue; }
            var c = new Json.Object ();
            c.set_member ("oldValue", data.dup_member (k));
            changes.set_object_member (k, c);
        }
        if (set != null)
            foreach (var k in set.get_members ()) {
                var had = data.has_member (k) ? data.get_member (k) : null;
                next.set_member (k, set.dup_member (k));
                if (had != null && had.equal (set.get_member (k))) continue;
                var c = new Json.Object ();
                if (had != null) c.set_member ("oldValue", had.copy ());
                c.set_member ("newValue", set.dup_member (k));
                changes.set_object_member (k, c);
            }
        var text = object_text (next);
        if (limited && text.length > LIMIT) throw new FileError.NOSPC ("There's no room left for this extension's data (10 MB)");
        if (path != null) {
            DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            FileUtils.set_contents_full (path, text, -1, FileSetContentsFlags.CONSISTENT, 0600);
        }
        data = next;
        return changes;
    }

    private void usable () throws Error {
        if (damaged) throw new FileError.INVAL ("This extension's saved data can't be read, so it was left as it is");
    }
}

public string object_text (Json.Object o) {
    var n = new Json.Node (Json.NodeType.OBJECT);
    n.set_object (o);
    return Json.to_string (n, false);
}

/// A file of an extension's, by the address its pages use; null for one outside its folder, by any road.
public string? file_in (string root, string asked) {
    var plain = Uri.unescape_string (asked);
    if (plain == null || !plain.validate ()) return null;
    while (plain.has_prefix ("/")) plain = plain.substring (1);
    if (plain == "") return null;
    var real = Posix.realpath (Path.build_filename (root, plain));
    var real_root = Posix.realpath (root);
    if (real == null || real_root == null || !real.has_prefix (real_root + "/")) return null;
    return FileUtils.test (real, FileTest.IS_REGULAR) ? real : null;
}

// ── blocking rules ──

/// The standard's blocking rules (declarativeNetRequest) as the ad blocker's own language, which adblock.c turns into
/// WebKit's. Blocking and exceptions come across; what redirects or changes headers doesn't, and is counted.
public string rules_as_filters (string json, out int left_out) throws Error {
    left_out = 0;
    var parser = new Json.Parser ();
    parser.load_from_data (json);
    var root = parser.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.ARRAY) throw new ManifestError.UNREADABLE ("its rules aren't a list");
    var text = new StringBuilder ();
    var list = root.get_array ();
    for (uint i = 0; i < list.get_length (); i++) {
        var r = Manifest.as_object (list.get_element (i));
        var lines = r != null ? rule_lines (r) : null;
        if (lines == null) left_out++; else text.append (lines);
    }
    return text.str;
}

private string? rule_lines (Json.Object r) {
    var action = r.has_member ("action") ? Manifest.as_object (r.get_member ("action")) : null;
    var c = r.has_member ("condition") ? Manifest.as_object (r.get_member ("condition")) : null;
    if (action == null || c == null || c.has_member ("regexFilter")) return null;
    var what = Manifest.member_text (action, "type");
    if (what != "block" && what != "allow") return null;
    // what this can't say would make the rule reach further than it was meant to
    foreach (unowned string no in new string[] { "requestMethods", "excludedRequestMethods", "tabIds", "excludedTabIds", "excludedRequestDomains", "responseHeaders", "excludedResponseHeaders" })
        if (c.has_member (no)) return null;

    string[] patterns = {};
    var url = Manifest.member_text (c, "urlFilter");
    var places = Manifest.texts (c, "requestDomains");
    if (url != null) {
        if (places.length > 0 || url == "" || "#" in url || "$" in url || "\n" in url || " " in url || url.has_prefix ("@") || url.has_prefix ("!") || url.has_prefix ("[")) return null;
        patterns += url.has_suffix ("|") ? url : url + "*";
    } else foreach (var d in places) if (Pattern.is_host (d.down ())) patterns += "||" + d.down () + "^";
    if (patterns.length == 0) return null;

    string options = "";
    if (c.get_boolean_member_with_default ("isUrlFilterCaseSensitive", false)) options += ",match-case";
    var kind = Manifest.member_text (c, "domainType");
    if (kind == "thirdParty") options += ",third-party"; else if (kind == "firstParty") options += ",first-party";
    string[] from = {};
    foreach (var d in Manifest.texts (c, "initiatorDomains")) from += d.down ();
    foreach (var d in Manifest.texts (c, "excludedInitiatorDomains")) from += "~" + d.down ();
    foreach (var d in from) if (!Pattern.is_host (d.has_prefix ("~") ? d.substring (1) : d)) return null;
    if (from.length > 0) options += ",domain=" + string.joinv ("|", from);

    // the standard's names; with none given it means everything but the page itself
    string[] names = { "stylesheet", "script", "image", "font", "media", "xmlhttprequest", "ping", "websocket", "object", "other" };
    var wanted = Manifest.texts (c, "resourceTypes");
    var not = Manifest.texts (c, "excludedResourceTypes");
    string[] kinds = {};
    foreach (unowned string n in names) if ((wanted.length == 0 || n in wanted) && !(n in not)) kinds += n;
    bool frames = (wanted.length == 0 || "sub_frame" in wanted) && !("sub_frame" in not);
    if (kinds.length == 0 && !frames) return null;
    var lines = new StringBuilder ();
    foreach (var p in patterns) {
        var start = (what == "allow" ? "@@" : "") + p + "$";
        if (kinds.length > 0) lines.append (start + string.joinv (",", kinds) + options + "\n");
        // WebKit has one kind for pages and frames: only another site's, so going to a site is never stopped
        if (frames && kind != "firstParty") lines.append (start + "subdocument" + (kind == null ? ",third-party" : "") + options + "\n");
    }
    return lines.str;
}

}
