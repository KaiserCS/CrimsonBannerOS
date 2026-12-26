// SPDX-License-Identifier: GPL-3.0-or-later
// What's done to an article's HTML before it's shown, and what's read out of it: its headings, its first words and
// its plain text. Plain scanning, not a parser: WebKit does the parsing, in a process of its own.
namespace Encyclopedia {

public class Heading : Object {
    public int level;
    public string id;
    public string text;
}

namespace Html {
    /// The article ready to show: its scripts taken out, dark or light chosen, and our style sheet after its own.
    public string adapt (string html, bool night, string css, string light_css) {
        var s = without (html, "script");
        // Wikipedia's pages have dark colours of their own, chosen by a class; the front page of a selection gets ours
        bool knows = s.contains ("page-list-home");
        foreach (var now in new string[] { "os", "day", "night" }) {
            var mark = "skin-theme-clientpref-" + now;
            int at = s.index_of (mark);
            if (at < 0 || at > 6000) continue;
            s = s.splice (at, at + mark.length, "skin-theme-clientpref-" + (night ? "night" : "day"));
            knows = true;
            break;
        }
        // other pages are drawn in light colours and turned dark whole, their pictures turned back
        bool turned = night && !knows;
        var more = turned ? "html { background: #E9E9EB !important; filter: invert(1) hue-rotate(180deg); } img, video, svg image { filter: invert(1) hue-rotate(180deg); }" : "";
        var sheet = "<meta name=\"color-scheme\" content=\"%s\"><style>%s%s</style>".printf (night && knows ? "dark" : "light", turned ? light_css : css, more);
        int head = find (s, "</head>", 0);
        if (head < 0) return sheet + s;
        return s.substring (0, head) + sheet + s.substring (head);
    }

    /// `needle` (in lower case) in s from a place on, whatever its case.
    private int find (string s, string needle, int from) {
        int n = needle.length, end = s.length - n;
        for (int i = from; i <= end; i++) {
            if (s[i] != needle[0]) continue;
            int k = 1;
            while (k < n && s[i + k].tolower () == needle[k]) k++;
            if (k == n) return i;
        }
        return -1;
    }

    /// A piece of s. (Vala's own slice () measures the whole string every time, and articles are long.)
    private string cut (string s, int from, int to) { unowned string rest = s.offset (from); return rest.substring (0, to - from); }

    /// Whether the tag that opens at i is called name (in lower case).
    private bool tag_is (string s, int i, string name) {
        int k = 0;
        while (k < name.length) { if (s[i + 1 + k].tolower () != name[k]) return false; k++; }
        return !s[i + 1 + k].isalnum ();
    }

    /// s with every <name>…</name> left out.
    public string without (string s, string name) {
        var b = new StringBuilder.sized (s.length + 1);
        int i = 0, from = 0;
        while ((i = s.index_of_char ('<', i)) >= 0) {
            if (!tag_is (s, i, name)) { i++; continue; }
            b.append_len (s.offset (from), i - from);
            int end = find (s, "</" + name, i);
            if (end < 0) { from = s.length; break; }
            end = s.index_of_char ('>', end);
            from = i = end < 0 ? s.length : end + 1;
        }
        b.append (s.offset (from));
        return b.str;
    }

    /// The headings a person can go to: those with an id, of the second to the fourth level.
    public GenericArray<Heading> headings (string html) {
        var list = new GenericArray<Heading> ();
        int i = 0;
        while ((i = html.index_of ("<h", i)) >= 0) {
            char l = html[i + 2];
            if (l < '2' || l > '4' || html[i + 3].isalnum ()) { i += 2; continue; }
            int open = html.index_of_char ('>', i);
            int close = open < 0 ? -1 : html.index_of ("</h%c".printf (l), open);
            if (close < 0) break;
            var tag = cut (html, i, open + 1);
            var inner = cut (html, open + 1, close);
            var id = attribute (tag, "id");
            // some editions put it on a span inside
            if (id == "" && inner.contains ("mw-headline")) id = attribute (inner, "id");
            var text = plain (inner);
            if (id != "" && text != "") list.add (new Heading () { level = l - '0', id = id, text = text });
            i = close;
        }
        return list;
    }

    private string attribute (string tag, string name) {
        int at = tag.index_of (" " + name + "=\"");
        if (at < 0) return "";
        at += name.length + 3;
        int end = tag.index_of_char ('"', at);
        return end < 0 ? "" : decode (tag.slice (at, end));
    }

    /// The words of a piece of HTML: no tags, one space between words.
    public string plain (string html) {
        var b = new StringBuilder ();
        bool space = false;
        int i = 0, n = html.length;
        while (i < n) {
            char c = html[i];
            if (c == '<') {
                int end;
                if (html.offset (i).has_prefix ("<!--")) {
                    end = html.index_of ("-->", i);
                    end = end < 0 ? n : end + 3;
                } else {
                    end = html.index_of_char ('>', i);
                    end = end < 0 ? n : end + 1;
                    // a new block is a new word; <b>, <i>, <a> and <span> aren't
                    foreach (var t in new string[] { "p", "/p", "br", "li", "/li", "td", "/td", "th", "/th", "tr", "div", "/div", "h1", "h2", "/h2", "h3", "/h3", "h4", "/h4", "dd", "dt" })
                        if (tag_is (html, i, t)) { space = true; break; }
                }
                i = end;
                continue;
            }
            if (c.isspace ()) { space = true; i++; continue; }
            if (space && b.len > 0) b.append_c (' ');
            space = false;
            int from = i;
            while (i < n && html[i] != '<' && !html[i].isspace ()) i++;
            b.append (decode (cut (html, from, i)));
        }
        return b.str;
    }

    /// An article's running text, without its tables, notes and styles.
    public string reading (string html) {
        var s = html;
        int body = find (s, "<body", 0);
        if (body > 0) s = s.substring (body);
        // its notes, categories and licence come after the text
        foreach (var end in new string[] { "class=\"mw-references-wrap", "id=\"catlinks\"", "class=\"zim-footer" }) {
            int at = s.index_of (end);
            if (at > 0) s = s.substring (0, s.substring (0, at).last_index_of_char ('<'));
        }
        foreach (var t in new string[] { "script", "style", "header", "table", "sup", "figure", "footer" }) s = without (s, t);
        return plain (s);
    }

    /// The first real paragraph, cut at a word.
    public string beginning (string html, int most) {
        int i = 0;
        int body = find (html, "<body", 0);
        if (body > 0) i = body;
        while ((i = html.index_of ("<p", i)) >= 0) {
            if (html[i + 2] != '>' && html[i + 2] != ' ') { i += 2; continue; }
            int end = html.index_of ("</p", i);
            if (end < 0) break;
            var p = cut (html, i, end);
            foreach (var t in new string[] { "style", "sup" }) p = without (p, t);
            var t = plain (p);
            if (t.char_count () >= 40) return shortened (t, most);
            i = end;
        }
        return "";
    }

    public string shortened (string t, int most) {
        if (t.char_count () <= most) return t;
        var head = t.substring (0, t.index_of_nth_char (most));
        int space = head.last_index_of_char (' ');
        return (space > head.length / 2 ? head.substring (0, space) : head) + "…";
    }

    public string decode (string s) {
        if (!s.contains ("&")) return s;
        var b = new StringBuilder ();
        int i = 0;
        while (i < s.length) {
            int end = s[i] == '&' ? s.index_of_char (';', i) : -1;
            if (end < 0 || end - i > 10) { b.append_c (s[i++]); continue; }
            var name = s.slice (i + 1, end);
            unichar c = 0;
            switch (name) {
            case "amp": c = '&'; break;
            case "lt": c = '<'; break;
            case "gt": c = '>'; break;
            case "quot": c = '"'; break;
            case "apos": c = '\''; break;
            case "nbsp": c = ' '; break;
            case "ndash": c = '–'; break;
            case "mdash": c = '—'; break;
            default:
                if (name.has_prefix ("#x") || name.has_prefix ("#X")) c = (unichar) uint64.parse (name.substring (2), 16);
                else if (name.has_prefix ("#")) c = (unichar) uint64.parse (name.substring (1));
                if (!c.validate () || c.iscntrl ()) c = 0;
                if (c == 0xa0) c = ' ';
                break;
            }
            if (c == 0) { b.append_c (s[i++]); continue; }
            b.append_unichar (c);
            i = end + 1;
        }
        return b.str;
    }
}

}
