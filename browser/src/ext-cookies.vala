// SPDX-License-Identifier: GPL-3.0-or-later
// Cookies, for an extension that asked for them and was allowed (the `cookies` permission). A cookie can be what keeps the
// person signed in, so an extension sees only those of sites its manifest names and the person let it on, and only in the
// ordinary windows' jar: a private window's or a room's is never offered.
namespace Online.Ext {

private class Cookies : Object {
    /// May `x` have the cookies of `domain`? With sites chosen one by one, those the chosen site would be sent.
    private static bool may (Extension x, string domain) {
        var at = domain.has_prefix (".") ? domain.substring (1) : domain;
        bool asked = false;
        for (int i = 0; i < x.manifest.hosts.length; i++) {
            var p = x.manifest.hosts[i];
            if (p.covers_site (at) || domain != at && p.site.has_suffix (domain)) asked = true;
        }
        if (!asked) return false;
        if (x.choice.everywhere) return true;
        for (int i = 0; i < x.choice.sites.length; i++) if (goes (domain, x.choice.sites[i])) return true;
        return false;
    }

    /// cookies.all, cookies.set and cookies.remove.
    public static async string? act (Extension x, WebKit.CookieManager jar, string name, Json.Object o) throws Error {
        if (!x.manifest.has ("cookies")) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for cookies");
        if (name == "cookies.set") return yield put (x, jar, o);
        var found = yield matching (x, jar, o);
        if (name == "cookies.all") {
            var list = new Json.Array ();
            for (int i = 0; i < found.length; i++) list.add_object_element (told (found[i]));
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (list);
            return Json.to_string (n, false);
        }
        if (Manifest.member_text (o, "url") == null || Manifest.member_text (o, "name") == null) throw new IOError.INVALID_ARGUMENT ("A cookie's address and name are needed");
        if (found.length == 0) return "null";
        yield jar.delete_cookie (found[0], null);
        return "{\"url\":%s,\"name\":%s,\"storeId\":\"0\"}".printf (quoted (Manifest.member_text (o, "url")), quoted (found[0].get_name ()));
    }

    /// The fullest path first, as they're sent.
    private static async GenericArray<Soup.Cookie> matching (Extension x, WebKit.CookieManager jar, Json.Object o) throws Error {
        var url = Manifest.member_text (o, "url"), name = Manifest.member_text (o, "name"), domain = Manifest.member_text (o, "domain"), path = Manifest.member_text (o, "path");
        Uri? at = url != null ? Uri.parse (url, UriFlags.ENCODED) : null;
        var list = new GenericArray<Soup.Cookie> ();
        foreach (unowned var c in yield ((WebKitMore.CookieJar) jar).get_all_cookies (null)) {
            var of = c.get_domain ();
            if (!may (x, of) || name != null && c.get_name () != name || path != null && c.get_path () != path) continue;
            if (at != null && !(goes (of, (at.get_host () ?? "").down ()) && under (at.get_path (), c.get_path ()) && (!c.get_secure () || at.get_scheme () == "https"))) continue;
            if (domain != null) {
                var want = domain.has_prefix (".") ? domain.substring (1) : domain, have = of.has_prefix (".") ? of.substring (1) : of;
                if (have != want && !have.has_suffix ("." + want)) continue;
            }
            if (o.has_member ("secure") && Manifest.flag (o, "secure") != c.get_secure ()) continue;
            if (o.has_member ("session") && Manifest.flag (o, "session") != (c.get_expires () == null)) continue;
            list.add (c.copy ());
        }
        list.sort_with_data ((a, b) => b.get_path ().length - a.get_path ().length);
        return list;
    }

    private static async string? put (Extension x, WebKit.CookieManager jar, Json.Object o) throws Error {
        var url = Manifest.member_text (o, "url");
        if (url == null) throw new IOError.INVALID_ARGUMENT ("A cookie's address is needed");
        var at = Uri.parse (url, UriFlags.ENCODED);
        var host = (at.get_host () ?? "").down ();
        if (at.get_scheme () != "https" && at.get_scheme () != "http" || !Pattern.is_host (host)) throw new IOError.INVALID_ARGUMENT ("Not a web address");
        var domain = Manifest.member_text (o, "domain");
        if (domain != null && domain != "") {
            domain = "." + (domain.has_prefix (".") ? domain.substring (1) : domain).down ();
            // a site sets its own and its parent's, never one for all of .org
            if (!goes (domain, host) || domain.substring (1) != host && Soup.tld_domain_is_public_suffix (domain.substring (1))) throw new IOError.PERMISSION_DENIED ("Not that site's cookie to set");
        } else domain = host;
        if (!may (x, domain)) throw new IOError.PERMISSION_DENIED ("It isn't allowed on this site");
        var name = Manifest.member_text (o, "name") ?? "", value = Manifest.member_text (o, "value") ?? "";
        foreach (unowned string s in new string[] { name, value, Manifest.member_text (o, "path") ?? "/" })
            for (int i = 0; i < s.length; i++) if (((uint8) s[i]) < 32 || s[i] == ';' || s[i] == 127) throw new IOError.INVALID_ARGUMENT ("Not something a cookie can hold");
        var c = new Soup.Cookie (name, value, domain, Manifest.member_text (o, "path") ?? "/", -1);
        c.set_secure (Manifest.flag (o, "secure"));
        c.set_http_only (Manifest.flag (o, "httpOnly"));
        var same = Manifest.member_text (o, "sameSite");
        c.set_same_site_policy (same == "strict" ? Soup.SameSitePolicy.STRICT : same == "no_restriction" ? Soup.SameSitePolicy.NONE : Soup.SameSitePolicy.LAX);
        if (o.has_member ("expirationDate") && !o.get_null_member ("expirationDate")) c.set_expires (new DateTime.from_unix_utc ((int64) o.get_double_member_with_default ("expirationDate", 0)));
        yield jar.add_cookie (c, null);
        return object_text (told (c));
    }

    /// A cookie for `domain` is sent to `host`.
    private static bool goes (string domain, string host) { return domain == host || domain.has_prefix (".") && (host.has_suffix (domain) || host == domain.substring (1)); }

    private static bool under (string at, string path) {
        var where = at == "" ? "/" : at;
        return where == path || where.has_prefix (path) && (path.has_suffix ("/") || where[path.length] == '/');
    }

    private static Json.Object told (Soup.Cookie c) {
        var o = new Json.Object ();
        o.set_string_member ("name", c.get_name ());
        o.set_string_member ("value", c.get_value ());
        o.set_string_member ("domain", c.get_domain ());
        o.set_boolean_member ("hostOnly", !c.get_domain ().has_prefix ("."));
        o.set_string_member ("path", c.get_path ());
        o.set_boolean_member ("secure", c.get_secure ());
        o.set_boolean_member ("httpOnly", c.get_http_only ());
        var same = c.get_same_site_policy ();
        o.set_string_member ("sameSite", same == Soup.SameSitePolicy.STRICT ? "strict" : same == Soup.SameSitePolicy.LAX ? "lax" : "no_restriction");
        o.set_boolean_member ("session", c.get_expires () == null);
        if (c.get_expires () != null) o.set_int_member ("expirationDate", c.get_expires ().to_unix ());
        o.set_string_member ("storeId", "0");
        return o;
    }
}

}
