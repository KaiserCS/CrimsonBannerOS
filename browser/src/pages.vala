// SPDX-License-Identifier: GPL-3.0-or-later
// The pages Crimson Online writes itself: home, what went wrong, and the reader view.
namespace Online.Pages {

    private string style () {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        return """<style>:root{color-scheme:light dark;font-family:system-ui,sans-serif}
body{max-width:860px;margin:8vh auto;padding:0 24px}h1{font-weight:600;margin:0 0 6px}
.muted{opacity:.75}a:focus-visible{outline:2px solid ACCENT;outline-offset:2px}
a.btn{display:inline-block;margin-top:18px;
padding:8px 16px;border-radius:999px;background:ACCENT;color:white;text-decoration:none}code{word-break:break-all}</style>""".replace ("ACCENT", accent);
    }

    private string part (string name) {
        try { return (string) resources_lookup_data ("/org/redstaros/Online/" + name, ResourceLookupFlags.NONE).get_data (); }
        catch (Error e) { GLib.error ("%s", e.message); }
    }

    /// The home page's colours: a deck like an app's own (deck.css), in light, dark and high contrast.
    private string home_colours (bool contrast) {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        if (contrast) return ":root{color-scheme:dark;--accent:#ffd700;--fg:#fff;--muted:#fff;--rule:#fff;--key:#000;--raised:0 0 0 1px #fff;background:#000}";
        if (mode == Crimson.Mode.DARK) return @":root{color-scheme:dark;--accent:$accent;--fg:#fff;--muted:#a3a7ad;--rule:#ffffff1a;--floor:#111113;"
            + "--key:linear-gradient(#ffffff26,#ffffff08 55%,#0000001f),#26262a;--raised:inset 0 1px #ffffff33,0 0 0 1px #0009,0 2px #0000008c;background:linear-gradient(#1c1c1f,#09090a) fixed}";
        return @":root{color-scheme:light;--accent:$accent;--fg:#1a1a1e;--muted:#5c5f65;--rule:#0000001a;--floor:#e8e8ec;"
            + "--key:linear-gradient(#fff,#f1f1f4 55%,#e4e4e9);--raised:inset 0 1px #fff,0 0 0 1px #00000029,0 2px #00000024;background:linear-gradient(#f6f6f8,#dcdce2) fixed}";
    }

    /// The pane that lies on the deck: the desktop's glass, in the person's tint and opacity (Glass, in DESIGN.md).
    private string glass () {
        int r, g, b, opacity;
        Crimson.Theme.glass_from_settings (out r, out g, out b, out opacity);
        return ":root{--glass:" + Crimson.window_glass_colour (r, g, b, opacity) + "}";
    }

    private StringBuilder head (string title) {
        bool contrast = Crimson.Theme.high_contrast_from_settings ();
        var h = new StringBuilder ("<!doctype html><html lang=en><head><meta charset=utf-8><meta name=viewport content='width=device-width'><title>" + title + "</title><style>");
        h.append (home_colours (contrast));
        h.append (glass ());
        h.append (part ("home.css"));
        h.append (contrast ? "</style></head><body class=contrast>" : "</style></head><body>");
        h.append ("<h1>" + title + "</h1>");
        return h;
    }

    private const string DIAL = "</ol></nav><div class=now><a tabindex=-1></a><span class=muted></span></div><div class=dial><button aria-label=Previous>‹</button>"
        + "<input type=range min=0 max=%d value=0 aria-label='Flip through'><button aria-label=Next>›</button></div>";

    /// How many bookmarks have a number, and how many covers there are at most. The rest of the bookmarks are a list.
    private const int PRESETS = 9;
    private const int COVERS = 60;
    private const int VISITED = 8;

    /// A sleeve for a page. Nothing is fetched for it and no picture of the page is kept.
    private uint cover (StringBuilder h, Link l, int number, uint before) {
        var site = host (l.url);
        return sleeve (h, "li", l.title != "" ? l.title : l.url, l.url, site != "" ? site : l.url, " data-site=\"%s\"".printf (html_escape (site)), number, before);
    }

    /// One sleeve, drawn from `seed` (the site's name), in another ink than the one before it. Gives back its ink.
    private uint sleeve (StringBuilder h, string item, string plain, string to, string seed, string more, int number, uint before) {
        uint look = str_hash (seed);
        uint ink = look % 5 != before ? look % 5 : (look + 1) % 5;
        unichar first = 0x2022;
        for (int i = 0; plain.get_next_char (ref i, out first);) if (first.isalnum ()) break;
        if (!first.isalnum ()) first = 0x2022;
        string url = html_escape (to), title = html_escape (plain), letter = first.toupper ().to_string ();
        h.append_printf ("<%s><a class='cover i%u s%u' href=\"%s\" title=\"%s\"%s", item, ink, look / 5 % 6, url, title, more);
        if (number > 0) h.append_printf (" data-key=%d aria-keyshortcuts=\"Alt+%d\"", number, number);
        h.append_printf (" draggable=false><span class=art></span><span class=letter aria-hidden=true>%s</span><span class=print><span>%s</span>", letter, title);
        if (number > 0) h.append_printf ("<b aria-hidden=true>%d</b>", number);
        h.append ("</span></a></li>");
        return ink;
    }

    /// The home page, which a new tab opens with: the bookmarks as covers to flip through, the first nine with a number
    /// (Alt and the number opens one from anywhere, the number alone from here), then, outside private windows, the pages
    /// visited last. The address bar is the search.
    public string start (Store store, bool private_window, int in_store) {
        var h = head ("Home");
        var marks = store.bookmarks ();
        int shown = int.min (marks.length, COVERS), covers = shown;
        var known = new GenericSet<string> (str_hash, str_equal);
        for (int i = 0; i < marks.length; i++) known.add (marks[i].url);
        var list = new StringBuilder ();
        uint ink = 9;
        for (int i = 0; i < shown; i++) ink = cover (list, marks[i], i < PRESETS ? i + 1 : 0, ink);
        if (!private_window) {
            var seen = store.history (VISITED);
            for (int i = 0; i < seen.length; i++) if (!known.contains (seen[i].url)) { ink = cover (list, seen[i], 0, ink); covers++; }
        }
        if (covers > 0) {
            h.append ("<nav aria-label='Bookmarks and pages visited lately'><ol class=flow>");
            h.append (list.str);
            h.append_printf (DIAL, covers - 1);
        }
        h.append ("<div class=shelf><section class='pane pins' aria-label=Pinned>");
        h.append (pins (store));
        h.append_printf ("</section><a class='pane store' href='%s'><span class=fan aria-hidden=true><i class='cover i2 s0'><b class=art></b></i><i class='cover i1 s3'><b class=art></b></i><i class='cover i0 s2'><b class=art></b></i></span>"
            + "<span><strong>Extension Store</strong><small>%d that work here</small></span></a></div>", STORE_URL, in_store);
        if (marks.length == 0) h.append ("<p class='note muted'>Your bookmarks go here. Press Ctrl+D on a page to add it.</p>");
        if (private_window) h.append ("<p class='note muted'>Private window. Pages, searches and permissions from here are forgotten when it closes. Files you download and pages you bookmark or pin are kept.</p>");
        if (marks.length > shown) {
            h.append ("<div class=more><h2>More bookmarks</h2>");
            for (int i = shown; i < marks.length; i++) {
                string url = html_escape (marks[i].url), title = html_escape (marks[i].title != "" ? marks[i].title : marks[i].url), site = html_escape (host (marks[i].url));
                h.append (@"<a class=row href=\"$url\" title=\"$url\"><span>$title</span><span class=muted>$site</span></a>");
            }
            h.append ("</div>");
        }
        h.append ("<script>");
        h.append (part ("home.js"));
        h.append ("</script></body></html>");
        return h.str;
    }

    /// The inside of the home page's pane of pinned sites. home.js puts a new one there when they change.
    public string pins (Store store) {
        var h = new StringBuilder ("<h2>Pinned</h2>");
        var list = store.pins ();
        if (list.length == 0) {
            h.append ("<p>Pin the sites you use most. Press Pin under a cover, or Ctrl+Shift+D on any page.</p>");
            return h.str;
        }
        h.append ("<ul>");
        uint ink = 9;
        for (int i = 0; i < list.length; i++) {
            var name = list[i].title != "" ? list[i].title : list[i].url;
            ink = sleeve (h, "li", name, list[i].url, host (list[i].url) != "" ? host (list[i].url) : list[i].url, "", 0, ink);
            // (inside the item the sleeve opened)
            h.truncate (h.len - "</li>".length);
            h.append_printf ("<a class=off href=\"redstar:pin?%s\" title=Unpin aria-label=\"Unpin %s\">×</a></li>", Uri.escape_string (list[i].url, "", false), html_escape (name));
        }
        h.append ("</ul>");
        return h.str;
    }

    /// The store: every extension on the list as a cover, free software first, and what the one in front is (shop.js).
    public string shop (Ext.Catalogue c, string states) {
        var h = head ("Extension Store");
        h.append ("<nav aria-label=Extensions><ol class=flow>");
        uint ink = 9;
        foreach (bool free in new bool[] { true, false }) for (int i = 0; i < c.all.length; i++) {
            var x = c.all[i];
            if (x.free != free) continue;
            var more = new StringBuilder ();
            string[,] facts = { { "id", x.id }, { "site", x.about }, { "by", x.by }, { "kind", x.kind }, { "licence", x.licence }, { "version", x.version }, { "size", format_size (x.size) }, { "page", x.page } };
            for (int k = 0; k < facts.length[0]; k++) more.append_printf (" data-%s=\"%s\"", facts[k, 0], html_escape (facts[k, 1]));
            ink = sleeve (h, "li", x.name, "#about", x.id, more.str, 0, ink);
        }
        h.append_printf (DIAL, c.all.length - 1);
        h.append ("<div class=shelf><section class='pane about' aria-label='The one in front' aria-live=polite><dl></dl><p class=keys><a class='key main' role=button></a><a class=key target=_blank>About it at Mozilla</a></p>"
            + "<p>Each ran here without faults. Nobody has reviewed their code.</p></section><section class='pane find' aria-label=Find><h2>Find</h2><input type=search placeholder='Name or use' aria-label='Name or use'>"
            + "<select aria-label=Kind><option value=''>Every kind</option>");
        foreach (var k in c.kinds ()) h.append (@"<option>$k</option>");
        h.append ("</select><label><input type=checkbox> Free software only</label><p class=count role=status></p><a class=key href='redstar:manage?all'>Your Extensions…</a></section></div><script>");
        h.append (part ("home.js"));
        h.append (part ("shop.js"));
        h.append ("states(" + states + ");</script></body></html>");
        return h.str;
    }

    public string error (string? url, string title, string detail) {
        string u = html_escape (url), t = html_escape (title), d = html_escape (detail);
        return @"<!doctype html><html><head><meta charset=utf-8><title>$t</title>" + style ()
            + @"</head><body><h1>$t</h1><p class=muted>$d</p><p><code>$u</code></p><a class=btn href=\"$u\">Try again</a></body></html>";
    }

    /// An article on its own; body is reader.js's, with no scripts in it.
    public string reader (string host, string title, string body, bool dark) {
        string t = html_escape (title), h = html_escape (host);
        string back = dark ? "#1b1b1f" : "#fbfbf8", ink = dark ? "#e4e4e8" : "#222", link = dark ? "#8ab4ff" : "#1a56c4";
        return @"<!doctype html><meta charset=utf-8><title>$t</title><style>"
            + @"body{background:$back;color:$ink;font:19px/1.7 Georgia,'Noto Serif',serif;margin:0}"
            + "main{max-width:720px;margin:0 auto;padding:48px 24px 96px}h1{font:700 32px/1.25 system-ui,sans-serif;margin:0 0 24px}"
            + @"img{max-width:100%;height:auto;border-radius:6px}a{color:$link}pre,code{font-size:15px;white-space:pre-wrap}"
            + "blockquote{border-left:3px solid #8884;margin-left:0;padding-left:16px;opacity:.8}table{border-collapse:collapse}"
            + "td,th{border:1px solid #8884;padding:4px 8px}</style>"
            + @"<main><p style=\"font:13px system-ui;opacity:.7\">$h · Reader view</p><h1>$t</h1>" + body + "</main>";
    }
}
