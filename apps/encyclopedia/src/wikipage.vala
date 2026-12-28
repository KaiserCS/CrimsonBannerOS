// SPDX-License-Identifier: GPL-3.0-or-later
// One page of a MediaWiki site as its server sends it: which page it is, its text, where its links go, and the page
// that's put into a copy (prolewiki.vala). Plain scanning, as in page.vala.
namespace Encyclopedia {

public class WikiPage : Object {
    /// "Vladimir_Lenin", "Library:Wage_labour_and_capital": as addresses have it. "" when this isn't such a page.
    public string name = "";
    public int part = 0;                // the wiki's number for what kind of page it is: 0 article, 14 category…
    public string heading = "";
    public string content = "";         // its text, without what belongs to the website around it
    public string[] links = {};         // the names of the pages it leads to
    public string[] more = {};          // where a category's list goes on, as the page has the address
    public string[] pictures = {};      // as the page has their addresses

    public WikiPage (string html) {
        name = value (html, "wgPageName");
        part = int.parse (value (html, "wgNamespaceNumber"));
        int top = html.index_of ("id=\"mw-content-text\"");
        if (top < 0) { name = ""; return; }
        int h = html.index_of ("id=\"firstHeading\"");
        if (h > 0) {
            int open = html.index_of_char ('>', h), close = html.index_of ("</h1", h);
            if (open > 0 && close > open) heading = Html.plain (Html.cut (html, open + 1, close));
        }
        if (heading == "") heading = name.replace ("_", " ");

        int end = html.index_of ("</main>", top);
        var all = Html.cut (html, top, end < 0 ? html.length : end);
        string[] l = {}, m = {};
        each_tag (all, "a", (tag) => {
            var to = Html.attribute (tag, "href");
            var n = name_of (to);
            if (n != "") l += n;
            else if (to.has_prefix ("/w/index.php?title=") && (to.contains ("&pagefrom=") || to.contains ("&subcatfrom="))) m += to.split ("#")[0];
        });
        links = l;
        more = m;

        int start = all.index_of ("mw-parser-output");
        if (start < 0) return;
        start = all.index_of_char ('>', start) + 1;
        if (start == 0) return;
        // the server's own notes on how it made the page follow the text
        int stop = all.length;
        foreach (var after in new string[] { "NewPP limit report", "class=\"printfooter", "id=\"catlinks\"" }) {
            int x = all.index_of (after, start);
            if (x < 0) continue;
            stop = Html.cut (all, 0, x).last_index_of_char ('<');
            break;
        }
        if (stop < start) return;
        content = Html.cut (all, start, stop);
        foreach (var t in new string[] { "script", "iframe", "video", "audio", "object", "form" }) content = Html.without (content, t);
        content = without_class (content, "span", "mw-editsection");
        content = without_class (content, "span", "citizen-section-indicator");
        string[] p = {};
        each_tag (content, "img", (tag) => { var src = Html.attribute (tag, "src"); if (src != "") p += src; });
        pictures = p;
    }

    /// A setting the page carries for its scripts.
    private static string value (string html, string key) {
        int at = html.index_of ("\"%s\":".printf (key));
        if (at < 0) return "";
        at += key.length + 3;
        int end = at;
        if (html[at] == '"') {
            for (end = at + 1; html[end] != 0 && html[end] != '"'; end++) if (html[end] == '\\' && html[end + 1] != 0) end++;
            if (html[end] == 0) return "";
            try {
                var p = new Json.Parser ();
                p.load_from_data ("[" + Html.cut (html, at, end + 1) + "]");
                return p.get_root ().get_array ().get_string_element (0);
            } catch (Error e) { return ""; }
        }
        while (html[end] == '-' || html[end].isdigit ()) end++;
        return Html.cut (html, at, end);
    }

    private delegate void Tag (string tag);

    private static void each_tag (string s, string name, Tag f) {
        int i = 0;
        while ((i = s.index_of ("<" + name, i)) >= 0) {
            int end = s.index_of_char ('>', i);
            if (end < 0) return;
            if (Html.tag_is (s, i, name)) f (Html.cut (s, i, end + 1));
            i = end;
        }
    }

    /// The page an address on the wiki names, or "": elsewhere, or with a question after it.
    public static string name_of (string address) {
        if (!address.has_prefix ("/wiki/") || address.contains ("?")) return "";
        var n = Uri.unescape_string (address.split ("#")[0].substring (6)) ?? "";
        n = n.replace (" ", "_");
        foreach (var c in new string[] { "|", "<", ">", "\n", "\t", "\r" }) if (n.contains (c)) return "";     // no name has these
        return n.validate () ? n : "";
    }

    /// A name as MediaWiki writes it in an address.
    public static string escape (string name) { return Uri.escape_string (name, "/:,()!*@$;~", false); }

    private static bool has_class (string tag, string name) { return name in Html.attribute (tag, "class").split (" "); }

    /// s without the elements of a class, whatever is in them.
    public static string without_class (string s, string name, string of) {
        var b = new StringBuilder.sized (s.length + 1);
        int i = 0, from = 0;
        while ((i = s.index_of ("<" + name, i)) >= 0) {
            int end = s.index_of_char ('>', i);
            if (end < 0) break;
            if (!Html.tag_is (s, i, name) || !has_class (Html.cut (s, i, end + 1), of)) { i = end; continue; }
            b.append_len (s.offset (from), i - from);
            int depth = 1, k = end + 1;
            while (depth > 0) {
                k = s.index_of_char ('<', k);
                if (k < 0) return b.str;        // never closed
                if (Html.tag_is (s, k, name)) depth++;
                else if (s[k + 1] == '/' && Html.tag_is (s, k + 1, name)) depth--;
                k++;
            }
            i = s.index_of_char ('>', k);
            if (i < 0) return b.str;
            from = ++i;
        }
        b.append (s.offset (from));
        return b.str;
    }

    /// What a copy has under a name (the page's own name, or ""), and where it keeps a picture ("": it has none).
    public delegate string Lookup (string name);

    /// The text with its links pointing into the copy, or to the website for pages the copy hasn't.
    public static string linked (string content, string name, string site, Lookup page, Lookup picture) {
        var up = "";
        for (int i = 0; i < name.length; i++) if (name[i] == '/') up += "../";
        if (up == "") up = "./";
        var b = new StringBuilder.sized (content.length + 1);
        int i = 0, from = 0;
        bool bare = false;          // inside a link that was left out
        while ((i = content.index_of_char ('<', i)) >= 0) {
            bool a = Html.tag_is (content, i, "a"), close = content[i + 1] == '/' && Html.tag_is (content, i + 1, "a"), img = Html.tag_is (content, i, "img");
            if (!a && !close && !img) { i++; continue; }
            int end = content.index_of_char ('>', i);
            if (end < 0) break;
            b.append_len (content.offset (from), i - from);
            var tag = Html.cut (content, i, end + 1);
            i = from = end + 1;
            if (close) {
                if (!bare) b.append ("</a>");
                bare = false;
                continue;
            }
            if (img) {
                var at = picture (Html.attribute (tag, "src"));
                if (at != "") b.append ("<img src=\"%s%s\"%s>".printf (up, escape (at), kept (tag, { "alt", "width", "height", "class", "style" })));
                continue;
            }
            var to = Html.attribute (tag, "href");
            var target = name_of (to);
            var there = target != "" ? page (target) : "";
            int hash = to.index_of_char ('#');
            if (there != "") to = up + escape (there) + (hash > 0 ? to.substring (hash) : "");
            else if (to.contains ("redlink=1") || has_class (tag, "mw-file-description") || has_class (tag, "image")) to = "";
            else if (to.has_prefix ("//")) to = "https:" + to;
            else if (to.has_prefix ("/")) to = site + to;
            bare = to == "" && Html.attribute (tag, "id") == "";
            if (bare) continue;
            b.append ("<a%s%s>".printf (to != "" ? " href=\"" + Markup.escape_text (to) + "\"" : "", kept (tag, { "id", "class", "title" })));
        }
        b.append (content.offset (from));
        return b.str;
    }

    private static string kept (string tag, string[] names) {
        var s = "";
        foreach (var n in names) {
            var v = Html.attribute (tag, n);
            if (v != "" || n == "alt") s += " %s=\"%s\"".printf (n, Markup.escape_text (v));
        }
        return s;
    }
}

}
