// SPDX-License-Identifier: GPL-3.0-or-later
// The pages as HTML, in the look of the homepage template (browser/templates/homepage), whose style sheet they use. The same writer
// makes the page that's typed on: there every place for words is marked, and the empty ones show what goes in them.
namespace SiteBuilder {

public class Writer : Object {
    private const string[] MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };
    private const string[] DAYS = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" };
    private const string STAR = "<svg class=\"star\" viewBox=\"0 0 48 48\" aria-hidden=\"true\"><path d=\"M24 2l5.2 15.9H46L32.4 27.7l5.2 15.9L24 33.8l-13.6 9.8 5.2-15.9L2 17.9h16.8z\"/></svg>\n";

    private Site site;
    private Page page;
    private bool edit;
    private StringBuilder b = new StringBuilder ();
    private string[] ids = {};

    public Writer (Site site, Page page, bool edit) {
        this.site = site;
        this.page = page;
        this.edit = edit;
        // a part's place on the page has a name of its own, for the links in the banner
        string[] taken = { "main" };
        for (int i = 0; i < page.parts.length; i++) {
            var stem = Site.slug (page.parts[i].name);
            var id = stem;
            for (int n = 2; id in taken; n++) id = "%s-%d".printf (stem, n);
            taken += id;
            ids += id;
        }
    }

    public static string data (string name) {
        try { return (string) resources_lookup_data ("/org/redstaros/sitebuilder/" + name, ResourceLookupFlags.NONE).get_data (); }
        catch (Error e) { error ("%s isn't in this program: %s", name, e.message); }
    }

    /// The template's style sheet in the site's two colours, and what the template has no part for.
    public static string style (Site s) {
        return data ("style.css").replace ("  --cloth: #c8102e;", "  --cloth: %s;".printf (s.cloth)).replace ("  --accent: #c8102e;", "  --accent: %s;".printf (s.accent)) + "\n" + data ("more.css");
    }

    // ── words ──

    public static string safe (string s) { return s.make_valid ().replace ("&", "&amp;").replace ("<", "&lt;").replace (">", "&gt;").replace ("\"", "&quot;"); }

    /// An address as a link may have it: a page or document of the site, another signed site, the web or a mailbox. "" for any other.
    public string address (string to) {
        var t = to.strip ();
        if (Site.page_name (t)) return site.page (t) != null ? t : "";
        if (Site.media_name (t)) return t;
        if (Regex.match_simple ("^(https?://|mailto:)[^\\s\"<>]+$", t, RegexCompileFlags.CASELESS)) return t;
        if (Regex.match_simple ("^crimson-site://[0-9a-f]{40}(/[^\\s\"<>]*)?$", t)) return t;
        return "";
    }

    private static Regex? marks = null;
    private string inline (string text) {
        try {
            if (marks == null) marks = new Regex ("\\*\\*(\\S(?:.*?\\S)?)\\*\\*|\\[([^\\[\\]]+)\\]\\(([^()\\s]+)\\)|(https?://[^\\s<>\"]*[^\\s<>\".,;:!?)'])");
            var o = new StringBuilder ();
            int at = 0;
            MatchInfo m;
            marks.match (text, 0, out m);
            while (m.matches ()) {
                int from, to;
                m.fetch_pos (0, out from, out to);
                o.append (safe (text.substring (at, from - at)));
                at = to;
                if ((m.fetch (1) ?? "") != "") o.append ("<b>" + inline (m.fetch (1)) + "</b>");
                else if ((m.fetch (2) ?? "") != "") {
                    var href = address (m.fetch (3));
                    if (href != "") o.append ("<a href=\"%s\">%s</a>".printf (safe (href), safe (m.fetch (2)))); else o.append (safe (m.fetch (2)));
                } else o.append ("<a href=\"%s\">%s</a>".printf (safe (m.fetch (4)), safe (m.fetch (4))));
                m.next ();
            }
            o.append (safe (text.substring (at)));
            return o.str;
        } catch (RegexError e) { return safe (text); }
    }

    /// Paragraphs, with an empty line between them. Lines that begin with "- " are a list.
    public string rich (string text) {
        var o = new StringBuilder ();
        string open = "";                       // what the lines are in: "p", "ul" or nothing
        foreach (var raw in text.replace ("\r", "").split ("\n")) {
            var line = raw.strip ();
            bool dot = line.has_prefix ("- ") || line.has_prefix ("• ");
            var wants = line == "" ? "" : dot ? "ul" : "p";
            if (wants != open) {
                if (open != "") o.append ("</%s>\n".printf (open));
                if (wants != "") o.append ("<%s>".printf (wants));
                open = wants;
            } else if (open == "p") o.append ("<br>");
            if (dot) o.append ("<li>" + inline (line.substring (line.index_of_char (' ') + 1).strip ()) + "</li>");
            else if (line != "") o.append (inline (line));
        }
        if (open != "") o.append ("</%s>\n".printf (open));
        return o.str;
    }

    // ── days ──

    public static bool day (string iso, out Date d) {
        d = Date ();
        int y = 0, m = 0, n = 0;
        if (!Regex.match_simple ("^\\d{4}-\\d\\d-\\d\\d$", iso, RegexCompileFlags.DOLLAR_ENDONLY) || iso.scanf ("%d-%d-%d", out y, out m, out n) != 3) return false;
        if (y < 1 || m < 1 || m > 12 || n < 1 || !Date.valid_dmy ((DateDay) n, (DateMonth) m, (DateYear) y)) return false;
        d.set_dmy ((DateDay) n, m, (DateYear) y);
        return true;
    }
    public static string month (Date d) { return MONTHS[d.get_month () - 1]; }
    public static string weekday (Date d) { return DAYS[d.get_weekday () - 1]; }
    /// 14 January 2027
    public static string long_day (Date d) { return "%d %s %d".printf (d.get_day (), month (d), d.get_year ()); }

    // ── a place for words ──

    /// The words of one field in a tag of their own; nothing when there are none, unless the page is being typed on.
    private string slot (string tag, string look, int entry, Field f, Values v) {
        var words = v[f.key].strip ();
        if (words == "" && !edit) return "";
        if (tag == "span" && !edit) return safe (words);
        var o = new StringBuilder ("<" + tag);
        if (look != "") o.append (" class=\"%s\"".printf (look));
        if (edit) {
            o.append (" data-entry=\"%d\" data-key=\"%s\" data-label=\"%s\" data-hint=\"%s\"".printf (entry, f.key, safe (f.label), safe (f.hint)));
            if (f.ask == Ask.TEXT) o.append (" data-raw=\"%s\"".printf (safe (v[f.key]).replace ("\n", "&#10;")));
        }
        o.append (">");
        o.append (f.ask == Ask.TEXT ? rich (words) : safe (words));
        o.append ("</%s>".printf (tag));
        return o.str;
    }
    private string time (string iso, string look) {
        Date d;
        if (!day (iso, out d)) return "";
        return "<time datetime=\"%s\">%s</time>".printf (iso, safe (look == "short" ? "%s %d %s".printf (weekday (d).substring (0, 3), d.get_day (), month (d).substring (0, 3)) : "%d %s".printf (d.get_day (), month (d))));
    }

    // ── the page ──

    public string document () {
        var title = page.front ? site.name : page.title + " - " + site.name;
        return "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n<meta name=\"color-scheme\" content=\"light dark\">\n"
            + "<title>%s</title>\n<link rel=\"stylesheet\" href=\"style.css\">\n</head>\n<body>\n%s</body>\n</html>\n".printf (safe (title), body ());
    }

    public string body () {
        b.truncate (0);
        b.append ("<a class=\"skip\" href=\"#main\">Skip to the page</a>\n\n<header class=\"banner\">\n");
        if (site.star) b.append ("  " + STAR);
        b.append (page.front ? "  <h1>%s</h1>\n".printf (safe (site.name)) : "  <p class=\"name\">%s</p>\n".printf (safe (site.name)));
        menu ();
        b.append ("</header>\n\n");
        bool columns = false;
        for (int i = 0; i < page.parts.length; i++) if (shown (i) && page.parts[i].place != "") columns = true;
        b.append ("<main id=\"main\"%s>\n".printf (columns || page.front ? "" : " class=\"reading\""));
        if (!page.front) b.append ("<h1 class=\"title\"%s>%s</h1>\n".printf (edit ? " data-entry=\"-1\" data-key=\"page-title\" data-label=\"Title of the page\" data-hint=\"Title of the page\"" : "", safe (page.title)));
        for (int i = 0; i < page.parts.length; i++) {
            if (page.parts[i].place == "") { part (i); continue; }
            // the parts in columns that follow one another share a pair of them, the left one read first
            int end = i;
            while (end < page.parts.length && page.parts[end].place != "") end++;
            bool any = false;
            for (int j = i; j < end; j++) any |= shown (j);
            if (any) {
                b.append ("<div class=\"columns\">\n");
                foreach (var side in new string[] { "left", "right" }) {
                    b.append ("<div>\n");
                    for (int j = i; j < end; j++) if (page.parts[j].place == side) part (j);
                    b.append ("</div>\n");
                }
                b.append ("</div>\n");
            }
            i = end - 1;
        }
        b.append ("</main>\n");
        return b.str;
    }

    private bool shown (int i) { return edit || !page.parts[i].blank; }

    /// The banner's links: the site's pages, and under the one being read its own headings.
    private void menu () {
        var links = new StringBuilder ();
        int others = 0;
        for (int i = 0; i < site.pages.length; i++) if (!site.pages[i].front && site.pages[i].in_menu) others++;
        bool all = others > 0 || !page.front;
        if (all) for (int i = 0; i < site.pages.length; i++) {
            var p = site.pages[i];
            if (!p.in_menu && p != page && !p.front) continue;
            links.append ("    <a href=\"%s\"%s>%s</a>\n".printf (p.file, p == page ? " aria-current=\"page\"" : "", safe (p.front ? "Homepage" : p.title)));
            if (p == page) links.append (headings ("under"));
        } else links.append (headings (""));
        if (links.len > 0) b.append ("  <nav aria-label=\"%s\">\n%s  </nav>\n".printf (all ? "Site" : "On this page", links.str));
    }
    private string headings (string look) {
        var o = new StringBuilder ();
        for (int i = 0; i < page.parts.length; i++) {
            var p = page.parts[i];
            if (!shown (i) || p.values["title"].strip () == "" || p.kind.id == "event") continue;
            o.append ("    <a%s href=\"#%s\">%s</a>\n".printf (look != "" ? " class=\"%s\"".printf (look) : "", ids[i], safe (p.name)));
        }
        return o.str;
    }

    private void part (int i) {
        if (!shown (i)) return;
        var p = page.parts[i];
        var v = p.values;
        var k = p.kind;
        var here = edit ? " data-part=\"%d\" data-name=\"%s\"".printf (i, safe (k.name)) : "";
        if (k.id == "event") { event (p, ids[i], here); return; }
        if (k.id == "picture") { picture (p, ids[i], here); return; }
        if (k.id == "sound" || k.id == "video") { recording (p, ids[i], here); return; }
        b.append ("<section id=\"%s\"%s%s>\n".printf (ids[i], k.id == "dates" ? " class=\"well\"" : "", here));
        b.append (slot ("h2", "", -1, k.field ("title", false), v));
        if (k.id == "words") b.append (slot ("div", "prose", -1, k.field ("words", false), v));
        string[,] rounds = { { "dates", "<dl>", "</dl>" }, { "papers", "<ul class=\"papers\">", "</ul>" }, { "steps", "<ol class=\"steps\">", "</ol>" },
            { "ask", "<dl class=\"ask\">", "</dl>" }, { "sites", "<ul class=\"sites\">", "</ul>" } };
        string close = "";
        for (int r = 0; r < rounds.length[0]; r++) if (rounds[r, 0] == k.id) { b.append (rounds[r, 1]); close = rounds[r, 2]; }
        for (int e = 0; e < p.entries.length; e++) if (edit || !p.entries[e].blank) entry (p, e);
        b.append (close + "\n");
        if (k.id == "ask") b.append (slot ("div", "quiet", -1, k.field ("words", false), v));
        b.append ("</section>\n\n");
    }

    private void entry (Part p, int e) {
        var v = p.entries[e];
        var k = p.kind;
        var here = edit ? " data-in=\"%d\"".printf (e) : "";
        Field title = k.field ("title", true), words = k.field ("words", true), note = k.field ("note", true);
        switch (k.id) {
        case "notices":
            // (typed on, they're all open)
            b.append ("<details%s%s>\n<summary>%s %s</summary>\n".printf (edit || v["open"] != "" ? " open" : "", here, slot ("span", "", e, title, v), time (v["date"], "")));
            b.append (slot ("div", "", e, words, v));
            b.append ("</details>\n");
            break;
        case "dates":
            var t = time (v["date"], "short");
            b.append ("<dt%s>%s</dt> <dd%s>%s</dd>\n".printf (here, t == "" && edit ? "<span class=\"no-day\">Choose a day</span>" : t, here, slot ("span", "", e, words, v)));
            break;
        case "decisions":
            b.append ("<article%s>\n%s%s</article>\n".printf (here, slot ("h3", "", e, title, v), slot ("div", "", e, words, v)));
            break;
        case "steps":
            b.append ("<li%s>%s %s</li>\n".printf (here, slot ("b", "", e, title, v), slot ("div", "", e, words, v)));
            break;
        case "papers":
            var to = address (v["link"]);
            if (to == "" && !edit && v["title"].strip () == "") break;
            var inside = "%s %s".printf (slot ("span", "", e, title, v), slot ("small", "", e, note, v));
            if (to != "") b.append ("<li%s><a href=\"%s\">%s</a></li>\n".printf (here, safe (to), inside)); else b.append ("<li%s><span class=\"no-link\">%s</span></li>\n".printf (here, inside));
            break;
        case "ask":
            b.append ("<div%s>%s %s</div>\n".printf (here, slot ("dt", "", e, title, v), slot ("dd", "", e, k.field ("who", true), v)));
            break;
        case "sites":
            var go = address (v["link"]);
            var name = v["title"].strip () != "" || edit ? slot ("span", "", e, title, v) : safe (go);
            b.append ("<li%s>%s%s%s</li>\n".printf (here, go != "" ? "<a href=\"%s\">%s</a>".printf (safe (go), name) : "<b>" + name + "</b>", v["note"].strip () != "" ? ", " : " ", slot ("span", "", e, note, v)));
            break;
        }
    }

    private void event (Part p, string id, string here) {
        var v = p.values;
        var k = p.kind;
        b.append ("<section class=\"next\" id=\"%s\"%s>\n".printf (id, here));
        Date d;
        if (day (v["date"], out d)) b.append ("<time class=\"leaf\" datetime=\"%s\"><span class=\"month\">%s %d</span> <span class=\"day\">%d</span> <span class=\"weekday\">%s</span></time>\n".printf (v["date"], month (d), d.get_year (), d.get_day (), weekday (d)));
        else if (edit) b.append ("<span class=\"leaf\"><span class=\"month\">Month</span> <span class=\"day\">?</span> <span class=\"weekday\">Choose a day</span></span>\n");
        b.append ("<div>\n" + slot ("h2", "", -1, k.field ("title", false), v) + slot ("p", "where", -1, k.field ("where", false), v) + slot ("div", "", -1, k.field ("words", false), v));
        var to = address (v["link"]);
        var words = v["key"].strip () != "" || edit ? slot ("span", "", -1, k.field ("key", false), v) : "Read more";
        if (to != "") b.append ("<p><a class=\"key\" href=\"%s\">%s</a></p>\n".printf (safe (to), words));
        else if (edit) b.append ("<p><span class=\"key no-link\">%s</span></p>\n".printf (words));
        b.append ("</div>\n</section>\n\n");
    }

    private void picture (Part p, string id, string here) {
        var v = p.values;
        b.append ("<figure id=\"%s\"%s>\n".printf (id, here));
        if (Site.media_name (v["picture"])) {
            int w, h;
            var size = v["size"].scanf ("%dx%d", out w, out h) == 2 && w > 0 && h > 0 ? " width=\"%d\" height=\"%d\"".printf (w, h) : "";
            b.append ("<img src=\"%s\"%s alt=\"%s\">\n".printf (v["picture"], size, v["plain"] != "" ? "" : safe (v["alt"].strip ())));
        } else b.append ("<div class=\"no-picture\">Choose a picture</div>\n");
        b.append (slot ("figcaption", "", -1, p.kind.field ("words", false), v));
        b.append ("</figure>\n\n");
    }

    /// Sound or video, with the player's own keys, and what's said in it under them. It never starts by itself.
    private void recording (Part p, string id, string here) {
        var v = p.values;
        bool film = p.kind.id == "video";
        var file = v["file"];
        b.append ("<section class=\"recording\" id=\"%s\"%s>\n".printf (id, here));
        b.append (slot ("h2", "", -1, p.kind.field ("title", false), v));
        var name = film && v["alt"].strip () != "" ? v["alt"].strip () : p.name;
        // (typed on, the page keeps the player it has while its file stays the same: edit.js)
        var same = edit ? " data-file=\"%s\"".printf (safe (file + " " + v["captions"])) : "";
        if (!Site.media_name (file)) b.append ("<div class=\"no-picture\">%s</div>\n".printf (film ? "Choose a video" : "Choose a recording"));
        else if (!film) b.append ("<audio controls preload=\"metadata\" src=\"%s\" aria-label=\"%s\"%s></audio>\n".printf (file, safe (name), same));
        else {
            int w, h;
            var size = v["size"].scanf ("%dx%d", out w, out h) == 2 && w > 0 && h > 0 ? " width=\"%d\" height=\"%d\"".printf (w, h) : "";
            var track = Site.media_name (v["captions"]) ? "<track kind=\"captions\" src=\"%s\" srclang=\"en\" label=\"Captions\" default>".printf (v["captions"]) : "";
            b.append ("<video controls preload=\"metadata\" src=\"%s\"%s aria-label=\"%s\"%s>%s</video>\n".printf (file, size, safe (name), same, track));
        }
        var said = slot ("div", "", -1, p.kind.field ("words", false), v);
        if (said != "" && (v["plain"] == "" || v["words"].strip () != "")) b.append ("<details%s>\n<summary>What's said</summary>\n%s</details>\n".printf (edit ? " open" : "", said));
        b.append ("</section>\n\n");
    }
}

}
