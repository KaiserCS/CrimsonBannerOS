// SPDX-License-Identifier: GPL-3.0-or-later
// The standard's rules for requests (declarativeNetRequest) that WebKit's content filter can't carry out: those that send a
// request elsewhere, make it secure or change the headers sent, and those that stop one by what the filter can't look at.
// ext-requests.vala asks here about each request, so no script of the extension's runs for it. What stops requests by address
// alone goes to the filter, which is faster (ext-model.vala). Without GTK, for the tests.
namespace Online.Ext {

/// One request, as rules look at it.
public class Asking : Object {
    public string url;
    /// The page it's for; the same as `url` for a page being opened.
    public string page;
    /// The standard's name for what it's for: "main_frame", "script" and so on.
    public string kind;
    public string method;
    public int tab = -1;
    /// Whether the extension asked for the places it goes to and comes from. Without that it can stop a request, not change it.
    public bool reaches = true;
    public string host { get; private set; }
    public string from { get; private set; }
    public Asking (string url, string page, string kind, string method = "get") {
        this.url = url;
        this.page = page;
        this.kind = kind;
        this.method = method.down ();
        host = host_of (url);
        from = host_of (page);
    }
    internal static string host_of (string url) {
        try { return (Uri.parse (url, UriFlags.ENCODED | UriFlags.PARSE_RELAXED).get_host () ?? "").down (); } catch (Error e) { return ""; }
    }
}

/// What comes of it.
public class Turned : Object {
    public bool stop;
    /// Another address, or "".
    public string to = "";
    public HashTable<string, string> set = new HashTable<string, string> (str_hash, str_equal);
    public GenericArray<string> gone = new GenericArray<string> ();
    /// Headers named so far, in small letters, as they were first written: some servers tell them apart.
    internal HashTable<string, string> spelt = new HashTable<string, string> (str_hash, str_equal);
}

private class Turn : Object {
    public string what;
    public int rank;
    public Json.Object action;
    public Json.Object when;
    public string[] kinds;
    public string[] not_kinds;
    public string[] from;
    public string[] not_from;
    public string[] to;
    public string[] not_to;
    public string[] methods;
    public string[] not_methods;
    public string? party;
    public string? address;
    public bool by_regex;
    public bool exact_case;
    private Regex? made;
    private bool tried;

    /// An address that takes too long to compare doesn't match: these are the extension's own words, run in the browser.
    public Regex? regex () {
        if (tried) return made;
        tried = true;
        try { made = new Regex ("(*LIMIT_MATCH=100000)" + (by_regex ? address : Turns.as_regex (address)), exact_case ? 0 : RegexCompileFlags.CASELESS); } catch (Error e) { }
        return made;
    }
}

public class Turns : Object {
    private const string[] CHANGING = { "redirect", "upgradeScheme", "modifyHeaders" };
    /// By the place they're about, so that thousands cost little, and the rest under "".
    private HashTable<string, GenericArray<Turn>> by_place = new HashTable<string, GenericArray<Turn>> (str_hash, str_equal);
    private bool any;
    /// There's something here to ask about, not only exceptions.
    public bool needed { get { return any; } }

    /// Whether this is a rule that belongs here, for one the filter didn't take.
    public static bool takes (Json.Object r) {
        var action = r.has_member ("action") ? Manifest.as_object (r.get_member ("action")) : null;
        var c = r.has_member ("condition") ? Manifest.as_object (r.get_member ("condition")) : null;
        if (action == null || c == null || c.has_member ("responseHeaders") || c.has_member ("excludedResponseHeaders")) return false;
        var what = Manifest.member_text (action, "type") ?? "";
        if (what == "redirect") return action.has_member ("redirect") && Manifest.as_object (action.get_member ("redirect")) != null;
        if (what == "modifyHeaders") return Manifest.objects (action, "requestHeaders").length > 0;
        return what in new string[] { "block", "allow", "allowAllRequests", "upgradeScheme" };
    }

    /// `filtered`: the filter stops what this names, so only an exception or a page being opened is of use here.
    public void add (Json.Object r, bool filtered) {
        if (!takes (r)) return;
        var t = new Turn ();
        t.action = Manifest.as_object (r.get_member ("action"));
        t.when = Manifest.as_object (r.get_member ("condition"));
        t.what = Manifest.member_text (t.action, "type");
        t.rank = (int) r.get_int_member_with_default ("priority", 1);
        t.kinds = Manifest.texts (t.when, "resourceTypes");
        t.not_kinds = Manifest.texts (t.when, "excludedResourceTypes");
        if (filtered && t.what == "block") {
            if (!("main_frame" in t.kinds)) return;
            t.kinds = { "main_frame" };         // the filter never stops a page being opened
        }
        t.from = places (t.when, "initiatorDomains", "domains");
        t.not_from = places (t.when, "excludedInitiatorDomains", "excludedDomains");
        t.to = places (t.when, "requestDomains");
        t.not_to = places (t.when, "excludedRequestDomains");
        t.methods = Manifest.texts (t.when, "requestMethods");
        t.not_methods = Manifest.texts (t.when, "excludedRequestMethods");
        t.party = Manifest.member_text (t.when, "domainType");
        t.exact_case = t.when.get_boolean_member_with_default ("isUrlFilterCaseSensitive", false);
        t.address = Manifest.member_text (t.when, "urlFilter");
        var regex = Manifest.member_text (t.when, "regexFilter");
        if (regex != null) { t.address = regex; t.by_regex = true; }
        if (t.what != "allow" && t.what != "allowAllRequests") any = true;
        if (t.to.length > 0) foreach (unowned string d in t.to) put (d, t);
        else put (t.by_regex || t.address == null ? "" : place_in (t.address), t);
    }

    private void put (string place, Turn t) {
        var l = by_place[place];
        if (l == null) by_place[place] = l = new GenericArray<Turn> ();
        l.add (t);
    }

    private static string[] places (Json.Object c, string name, string older = "") {
        string[] all = {};
        foreach (var d in Manifest.texts (c, c.has_member (name) || older == "" ? name : older)) all += d.down ();
        return all;
    }

    /// The place an address filter is anchored to, or "": ||example.org^ and ||example.org/ads name one.
    private static string place_in (string filter) {
        if (!filter.has_prefix ("||")) return "";
        int end = 2;
        while (end < filter.length && (filter[end].isalnum () || filter[end] == '-' || filter[end] == '.')) end++;
        // ||exam would also be the start of example.org
        if (end == filter.length || !(filter[end] == '^' || filter[end] == '/' || filter[end] == ':')) return "";
        return filter.substring (2, end - 2).down ();
    }

    internal static string as_regex (string filter) {
        var s = new StringBuilder ();
        var body = filter;
        if (body.has_prefix ("||")) { s.append ("^[a-z][a-z0-9+.-]*://(?:[^/?#]*\\.)?"); body = body.substring (2); }
        else if (body.has_prefix ("|")) { s.append ("^"); body = body.substring (1); }
        bool ends = body.has_suffix ("|");
        if (ends) body = body.substring (0, body.length - 1);
        unichar c;
        for (int i = 0; body.get_next_char (ref i, out c);) {
            if (c == '*') s.append (".*");
            else if (c == '^') s.append ("(?:[^0-9a-zA-Z_.%-]|$)");
            else s.append (Regex.escape_string (c.to_string ()));
        }
        if (ends) s.append ("$");
        return s.str;
    }

    private static bool under (string host, string[] places) {
        foreach (unowned string p in places) if (host == p || host.has_suffix ("." + p)) return true;
        return false;
    }

    private static bool same_site (string a, string b) {
        if (a == b) return true;
        // (the part that's bought: close enough without the public list, which the model doesn't have)
        var x = a.split ("."), y = b.split (".");
        if (x.length < 2 || y.length < 2) return false;
        int n = x[x.length - 1].length == 2 && x[x.length - 2].length <= 3 && x.length > 2 ? 3 : 2;
        if (x.length < n || y.length < n) return false;
        for (int i = 1; i <= n; i++) if (x[x.length - i] != y[y.length - i]) return false;
        return true;
    }

    private static bool fits (Turn t, Asking q) {
        if (t.kinds.length > 0 ? !(q.kind in t.kinds) : q.kind == "main_frame" && t.what != "allowAllRequests") return false;
        if (q.kind in t.not_kinds) return false;
        if (t.methods.length > 0 && !(q.method in t.methods) || q.method in t.not_methods) return false;
        if (t.to.length > 0 && !under (q.host, t.to) || under (q.host, t.not_to)) return false;
        if (t.from.length > 0 && (q.kind == "main_frame" || !under (q.from, t.from)) || q.kind != "main_frame" && under (q.from, t.not_from)) return false;
        if (t.party != null && (t.party == "firstParty") != same_site (q.host, q.from)) return false;
        if (t.when.has_member ("tabIds") && !holds (t.when, "tabIds", q.tab) || t.when.has_member ("excludedTabIds") && holds (t.when, "excludedTabIds", q.tab)) return false;
        if (t.address == null || t.address == "") return true;
        var r = t.regex ();
        try { return r != null && r.match_full (q.url); } catch (Error e) { return false; }
    }

    private static bool holds (Json.Object c, string name, int tab) {
        var n = c.get_member (name);
        if (n.get_node_type () != Json.NodeType.ARRAY) return false;
        var a = n.get_array ();
        for (uint i = 0; i < a.get_length (); i++) if (a.get_element (i).get_node_type () == Json.NodeType.VALUE && a.get_element (i).get_int () == tab) return true;
        return false;
    }

    private GenericArray<Turn> matching (Asking q) {
        var found = new GenericArray<Turn> ();
        var place = q.host;
        while (true) {
            var l = by_place[place];
            if (l != null) for (int i = 0; i < l.length; i++) if (!found.find (l[i]) && fits (l[i], q)) found.add (l[i]);
            if (place == "") break;
            int dot = place.index_of_char ('.');
            place = dot < 0 ? "" : place.substring (dot + 1);
        }
        return found;
    }

    /// What the rules make of a request. `own`: the address of the extension's own files.
    public Turned look (Asking q, string own) {
        var a = new Turned ();
        if (!any) return a;
        var found = matching (q);
        if (found.length == 0) return a;
        // the highest rank decides; of equals, an exception comes first, then stopping, securing and sending elsewhere
        string[] order = { "allow", "allowAllRequests", "block", "upgradeScheme", "redirect" };
        int spared = 0;
        Turn? first = null;
        if (q.kind != "main_frame") {
            var whole = matching (new Asking (q.page, q.page, "main_frame"));
            for (int i = 0; i < whole.length; i++) if (whole[i].what == "allowAllRequests") spared = int.max (spared, whole[i].rank);
        }
        for (int i = 0; i < found.length; i++) {
            var t = found[i];
            if (t.what == "modifyHeaders" || !q.reaches && t.what == "redirect" || t.what == "upgradeScheme" && !q.url.has_prefix ("http://")) continue;
            if (first == null || t.rank > first.rank || t.rank == first.rank && at (order, t.what) < at (order, first.what)) first = t;
        }
        if (first != null && first.rank > spared) {
            switch (first.what) {
            case "allow": case "allowAllRequests": spared = first.rank; break;
            case "block": a.stop = true; return a;
            case "upgradeScheme": a.to = "https" + q.url.substring (4); break;
            case "redirect": a.to = elsewhere (first, q.url, own) ?? ""; if (a.to == q.url) a.to = ""; break;
            }
        }
        if (!q.reaches) return a;
        found.sort ((x, y) => y.rank - x.rank);
        for (int i = 0; i < found.length; i++) if (found[i].what == "modifyHeaders" && found[i].rank > spared) change (found[i], a);
        return a;
    }

    private static int at (string[] list, string name) {
        for (int i = 0; i < list.length; i++) if (list[i] == name) return i;
        return list.length;
    }

    /// Headers sent. The rule of the highest rank to name one decides about it, and others may only add.
    private static void change (Turn t, Turned a) {
        foreach (var h in Manifest.objects (t.action, "requestHeaders")) {
            var given = Manifest.member_text (h, "header") ?? "", name = given.down (), value = Manifest.member_text (h, "value") ?? "", how = Manifest.member_text (h, "operation");
            if (!is_header (name) || "\n" in value || "\r" in value) continue;
            var known = a.spelt[name];
            if (known != null && !a.set.contains (known)) continue;         // taken out
            if (known != null && how == "append") a.set[known] = a.set[known] + ", " + value;
            if (known != null || !(how in new string[] { "remove", "set", "append" })) continue;
            a.spelt[name] = given;
            if (how == "remove") a.gone.add (given); else a.set[given] = value;
        }
    }

    internal static bool is_header (string s) {
        for (int i = 0; i < s.length; i++) if (!s[i].isalnum () && s[i] != '-' && s[i] != '_') return false;
        return s != "";
    }

    /// Where a rule sends it, or null when that's nowhere it may.
    private static string? elsewhere (Turn t, string url, string own) {
        var r = Manifest.as_object (t.action.get_member ("redirect"));
        var to = Manifest.member_text (r, "url"), file = Manifest.member_text (r, "extensionPath"), pattern = Manifest.member_text (r, "regexSubstitution");
        if (file != null) return file.has_prefix ("/") ? own + file.substring (1) : null;
        if (pattern != null) {
            MatchInfo m = null;
            var regex = t.regex ();
            if (!t.by_regex || regex == null) return null;
            try { regex.match_full (url, -1, 0, 0, out m); } catch (Error e) { return null; }
            if (m == null || !m.matches ()) return null;
            int from, end;
            if (!m.fetch_pos (0, out from, out end)) return null;
            var s = new StringBuilder (url.substring (0, from));
            for (int i = 0; i < pattern.length; i++) {
                if (pattern[i] == '\\' && i + 1 < pattern.length) {
                    i++;
                    if (pattern[i].isdigit ()) s.append (m.fetch (pattern[i].digit_value ()) ?? ""); else s.append_c (pattern[i]);
                } else s.append_c (pattern[i]);
            }
            s.append (url.substring (end));
            to = s.str;
        }
        var parts = r.has_member ("transform") ? Manifest.as_object (r.get_member ("transform")) : null;
        if (parts != null) to = transformed (url, parts);
        return to != null && (to.has_prefix ("https://") || to.has_prefix ("http://") || to.has_prefix ("data:")) ? to : null;
    }

    private static string? transformed (string url, Json.Object t) {
        Uri u;
        try { u = Uri.parse (url, UriFlags.ENCODED | UriFlags.PARSE_RELAXED); } catch (Error e) { return null; }
        var scheme = Manifest.member_text (t, "scheme") ?? u.get_scheme (), host = Manifest.member_text (t, "host") ?? u.get_host ();
        var path = Manifest.member_text (t, "path") ?? u.get_path (), query = u.get_query () ?? "", fragment = u.get_fragment () ?? "";
        var port = u.get_port () > 0 ? u.get_port ().to_string () : "";
        if (t.has_member ("port")) port = Manifest.member_text (t, "port") ?? "";
        if (t.has_member ("fragment")) fragment = (Manifest.member_text (t, "fragment") ?? "").replace ("#", "");
        if (t.has_member ("query")) { query = Manifest.member_text (t, "query") ?? ""; if (query.has_prefix ("?")) query = query.substring (1); }
        var q = t.has_member ("queryTransform") ? Manifest.as_object (t.get_member ("queryTransform")) : null;
        if (q != null) query = query_transformed (query, q);
        var s = new StringBuilder (scheme + "://" + host);
        if (port != "") s.append (":" + port);
        s.append (path.has_prefix ("/") ? path : "/" + path);
        if (query != "") s.append ("?" + query);
        if (fragment != "") s.append ("#" + fragment);
        return s.str;
    }

    private static string query_transformed (string query, Json.Object q) {
        var gone = Manifest.texts (q, "removeParams");
        var news = Manifest.objects (q, "addOrReplaceParams");
        bool[] done = new bool[news.length];
        string[] kept = {};
        if (query != "") foreach (var one in query.split ("&")) {
            var key = Uri.unescape_string (one.split ("=")[0].replace ("+", " ")) ?? one.split ("=")[0];
            if (key in gone) continue;
            for (int i = 0; i < news.length; i++) if (!done[i] && Manifest.member_text (news[i], "key") == key) { one = pair (news[i]); done[i] = true; break; }
            kept += one;
        }
        for (int i = 0; i < news.length; i++) if (!done[i] && !Manifest.flag (news[i], "replaceOnly")) kept += pair (news[i]);
        return string.joinv ("&", kept);
    }

    private static string pair (Json.Object p) {
        return Uri.escape_string (Manifest.member_text (p, "key") ?? "", null, false) + "=" + Uri.escape_string (Manifest.member_text (p, "value") ?? "", null, false);
    }
}

}
