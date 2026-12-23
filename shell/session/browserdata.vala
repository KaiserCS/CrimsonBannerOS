// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → Crimson Online's site data (the C# shell's BrowserSiteData, ClearBrowserData and ForgetBrowserSite): the
// sites' permissions and zoom, and the history, in browser-data.json, which Crimson Online (browser/) keeps and reads
// again before it writes. Cookies and the cache are the browser's own: `redstar-online --clear-data=` clears them.
namespace Session.BrowserData {

    public string file () { return Paths.config_file ("browser-data.json"); }

    private Json.Object load (string path) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) return root.get_object ();
        } catch (Error e) { }
        return new Json.Object ();
    }

    private void store (string path, Json.Object o) throws Error {
        var root = new Json.Node (Json.NodeType.OBJECT);
        root.set_object (o);
        var g = new Json.Generator ();
        g.set_root (root);
        g.pretty = true;
        FileUtils.set_contents (path, g.to_data (null));
    }

    private Json.Object? member (Json.Object o, string name) {
        return o.has_member (name) && o.get_member (name).get_node_type () == Json.NodeType.OBJECT ? o.get_object_member (name) : null;
    }

    private string[] sorted (List<unowned string> keys) {
        var a = new GenericArray<string> ();
        foreach (var k in keys) a.add (k);
        a.sort (strcmp);
        return a.data;
    }

    /// The search engines Crimson Online has, in its order (browser/src/store.c).
    public const string[] ENGINES = { "DuckDuckGo", "Google", "Bing", "Brave", "Startpage", "Wikipedia" };

    /// Settings' names for the browser's own settings, and the browser's: all of them on or off but the last two.
    private const string[,] KEYS = {
        { "BrowserShowBookmarksBar", "ShowBookmarksBar" }, { "BrowserRestoreSession", "RestoreSession" },
        { "BrowserSaveHistory", "SaveHistory" }, { "BrowserBlockTrackers", "BlockTrackers" },
        { "BrowserSearchEngine", "SearchEngine" }, { "BrowserBlockedSites", "BlockedSites" }
    };

    public string[] keys () {
        string[] list = {};
        for (int i = 0; i < KEYS.length[0]; i++) list += KEYS[i, 0];
        return list;
    }

    private string? own_name (string key) {
        for (int i = 0; i < KEYS.length[0]; i++) if (KEYS[i, 0] == key) return KEYS[i, 1];
        return null;
    }

    private bool is_text (string key) { return key == "BrowserSearchEngine" || key == "BrowserBlockedSites"; }

    /// One of the browser's settings as Settings reads it, with the browser's own default when it isn't set.
    public string get_setting (string key, string? path = null) {
        var name = own_name (key);
        if (name == null) return "";
        var settings = member (load (path ?? file ()), "Settings");
        var n = settings != null ? settings.get_member (name) : null;
        bool value = n != null && n.get_node_type () == Json.NodeType.VALUE;
        if (is_text (key)) {
            var text = value && n.get_value_type () == typeof (string) ? n.get_string () : "";
            return key == "BrowserSearchEngine" && !(text in ENGINES) ? ENGINES[0] : text;
        }
        return value && n.get_value_type () == typeof (bool) && !n.get_boolean () ? "false" : "true";
    }

    /// Whether the browser's setting takes the value.
    public bool takes (string key, string value) {
        if (own_name (key) == null) return false;
        if (key == "BrowserSearchEngine") return value in ENGINES;
        return key == "BrowserBlockedSites" || value == "true" || value == "false";
    }

    /// Changes one, keeping everything else in the file; a file that can't be read is left alone.
    public void set_setting (string key, string value, string? path = null) throws Error {
        var p = path ?? file ();
        var o = new Json.Object ();
        if (FileUtils.test (p, FileTest.EXISTS)) {
            var parser = new Json.Parser ();
            parser.load_from_file (p);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new IOError.INVALID_DATA ("Crimson Online's settings can't be read");
            o = root.get_object ();
        } else DirUtils.create_with_parents (Path.get_dirname (p), 0700);
        if (member (o, "Settings") == null) o.set_object_member ("Settings", new Json.Object ());
        var settings = o.get_object_member ("Settings");
        if (is_text (key)) settings.set_string_member (own_name (key), value);
        else settings.set_boolean_member (own_name (key), value == "true");
        store (p, o);
    }

    /// "permission\t<host|permission>\ttrue", "zoom\t<host>\t125", permissions first, each by name.
    public string[] site_data (string? path = null) {
        string[] rows = {};
        var settings = member (load (path ?? file ()), "Settings");
        if (settings == null) return rows;
        var perms = member (settings, "SitePermissions");
        if (perms != null)
            foreach (var k in sorted (perms.get_members ()))
                rows += "permission\t%s\t%s".printf (k, perms.get_boolean_member_with_default (k, false) ? "true" : "false");
        var zoom = member (settings, "SiteZoom");
        if (zoom != null)
            foreach (var k in sorted (zoom.get_members ()))
                rows += "zoom\t%s\t%d".printf (k, (int) Math.round (zoom.get_double_member_with_default (k, 1) * 100));
        return rows;
    }

    /// Forgets one site's permission or zoom.
    public void forget (string kind, string site, string? path = null) throws Error {
        var p = path ?? file ();
        var o = load (p);
        var settings = member (o, "Settings");
        var list = settings != null ? member (settings, kind == "permission" ? "SitePermissions" : "SiteZoom") : null;
        if (list == null || !list.has_member (site)) return;
        list.remove_member (site);
        store (p, o);
    }

    /// Which tabs were open when, for the browser's dial (browser/src/dial-model.vala).
    private string dial_file () { return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online-dial.json"); }

    /// Takes the times since `cutoff` out of it, and the pages only they had: those leave an empty place, since the times say
    /// which page by its number.
    private void clear_dial (string? path, int64 cutoff) throws Error {
        if (path == null || !FileUtils.test (path, FileTest.EXISTS)) return;
        var o = load (path);
        var times = o.get_member ("Moments");
        var pages = o.get_member ("Pages");
        var kept = new Json.Array ();
        var used = new GenericSet<int64?> (int64_hash, int64_equal);
        if (cutoff > 0 && times != null && times.get_node_type () == Json.NodeType.ARRAY)
            foreach (var n in times.get_array ().get_elements ()) {
                var m = n.get_node_type () == Json.NodeType.ARRAY ? n.get_array () : null;
                if (m == null || m.get_length () == 0 || m.get_int_element (0) >= cutoff) continue;
                kept.add_element (n.copy ());
                for (uint i = 1; i < m.get_length (); i++) used.add (m.get_int_element (i));
            }
        if (kept.get_length () == 0 || pages == null || pages.get_node_type () != Json.NodeType.ARRAY) {
            if (FileUtils.unlink (path) != 0) throw new FileError.FAILED ("couldn't clear which tabs were open");
            return;
        }
        var left = new Json.Array ();
        int64 at = 0;
        foreach (var n in pages.get_array ().get_elements ()) {
            if (used.contains (at++)) left.add_element (n.copy ()); else left.add_null_element ();
        }
        o.set_array_member ("Moments", kept);
        o.set_array_member ("Pages", left);
        var root = new Json.Node (Json.NodeType.OBJECT);
        root.set_object (o);
        FileUtils.set_contents_full (path, Json.to_string (root, false), -1, FileSetContentsFlags.CONSISTENT, 0600);
    }

    /// Clears history (within the range: 0 the last hour, 1 a day, 2 a week, 3 all time) and the sites' settings; what
    /// was cleared, for the browser's own cookies and cache, is for the caller. The things cleared, in words.
    public string[] clear (string[] kinds, int range, int64 now, string? path = null, string? dial = null) throws Error {
        var p = path ?? file ();
        var o = load (p);
        string[] done = {};
        if ("history" in kinds && o.has_member ("History") && o.get_member ("History").get_node_type () == Json.NodeType.ARRAY) {
            int64 cutoff = range == 0 ? now - 3600 : range == 1 ? now - 86400 : range == 2 ? now - 7 * 86400 : 0;
            var kept = new Json.Array ();
            foreach (var n in o.get_array_member ("History").get_elements ()) {
                var h = n.get_node_type () == Json.NodeType.OBJECT ? n.get_object () : null;
                if (h != null && h.get_int_member_with_default ("Time", 0) < cutoff) kept.add_element (n.copy ());
            }
            o.set_array_member ("History", kept);
        }
        if ("history" in kinds) {
            clear_dial (dial ?? (path == null ? dial_file () : null), range == 3 ? 0 : range == 0 ? now - 3600 : now - (range == 1 ? 1 : 7) * 86400);
            done += "history";
        }
        if ("sites" in kinds) {
            var settings = member (o, "Settings");
            if (settings != null) {
                settings.set_object_member ("SitePermissions", new Json.Object ());
                settings.set_object_member ("SiteZoom", new Json.Object ());
            }
            done += "site permissions and zoom";
        }
        if (done.length > 0 && FileUtils.test (p, FileTest.EXISTS)) store (p, o);
        return done;
    }
}
