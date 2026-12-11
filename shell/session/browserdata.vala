// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → Crimson Online's site data (the C# shell's BrowserSiteData, ClearBrowserData and ForgetBrowserSite): the
// sites' permissions and zoom, and the history, in browser-data.json, which Crimson Online (browser/) keeps and reads
// again before it writes. Cookies and the cache are the browser's own: `crimson-online --clear-data=` clears them.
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

    /// Clears history (within the range: 0 the last hour, 1 a day, 2 a week, 3 all time) and the sites' settings; what
    /// was cleared, for the browser's own cookies and cache, is for the caller. The things cleared, in words.
    public string[] clear (string[] kinds, int range, int64 now, string? path = null) throws Error {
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
            done += "history";
        } else if ("history" in kinds) done += "history";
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
