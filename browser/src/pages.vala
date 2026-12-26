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
    public const int VISITED = 8;

    /// A sleeve for a page, made of what it said of itself when it was last opened (covers.vala), if it's known.
    private uint cover (StringBuilder h, Link l, Covers covers, int number, uint before) {
        var site = host (l.url);
        var look = covers.of (l.url);
        if (look != null && look.over == null) look.over = site;
        if (look != null && look.paper != null) look.paper = deep (look.paper, 0.17);
        var line = look != null && look.about != "" ? (site != "" ? site + " · " : "") + look.about : site;
        return sleeve (h, "li", l.title != "" ? l.title : l.url, l.url, site != "" ? site : l.url, " data-site=\"%s\"".printf (html_escape (line)), number, before, look);
    }

    /// `colour`, dark enough for white words (4.5:1).
    private string deep (string colour, double most) {
        var c = Gdk.RGBA ();
        c.parse (colour);
        double r = c.red, g = c.green, b = c.blue;
        while (Crimson.Theme.luminance (r, g, b) > most) { r *= 0.95; g *= 0.95; b *= 0.95; }
        return "#%02x%02x%02x".printf ((int) (r * 255 + 0.5), (int) (g * 255 + 0.5), (int) (b * 255 + 0.5));
    }

    /// One sleeve, drawn from `seed` (the site's name), in another ink than the one before it. Gives back its ink.
    private uint sleeve (StringBuilder h, string item, string plain, string to, string seed, string more, int number, uint before, Look? l = null) {
        uint look = str_hash (seed);
        uint ink = look % 5 != before ? look % 5 : (look + 1) % 5;
        unichar first = 0x2022;
        for (int i = 0; plain.get_next_char (ref i, out first);) if (first.isalnum ()) break;
        if (!first.isalnum ()) first = 0x2022;
        string url = html_escape (to), title = html_escape (plain), letter = first.toupper ().to_string ();
        h.append_printf ("<%s><a class='cover i%u s%u%s%s' href=\"%s\" title=\"%s\"%s", item, ink, look / 5 % 6, l != null && l.picture != null ? " pictured" : "", l != null && l.icon != null ? " iconed" : "", url, title, more);
        if (number > 0) h.append_printf (" data-key=%d aria-keyshortcuts=\"Alt+%d\"", number, number);
        if (l != null && l.paper != null) h.append_printf (" style='--paper:%s;--ink:#fff;--shape:%s'", l.paper, l.shape ?? "#ffffff40");
        h.append (" draggable=false>");
        if (l != null && l.picture != null) h.append_printf ("<img class=picture alt='' src='%s'>", l.picture); else h.append ("<span class=art></span>");
        if (l != null && l.icon != null) h.append_printf ("<img class='icon%s' alt='' src='%s'>", l.plate ? " plate" : "", l.icon);
        else if (l == null || l.picture == null) h.append_printf ("<span class=letter aria-hidden=true>%s</span>", letter);
        h.append ("<span class=print><span>");
        if (l != null && l.over != null) h.append_printf ("<small>%s</small>", html_escape (l.over));
        h.append_printf ("<strong>%s</strong>", title);
        if (l != null && l.under != null) h.append_printf ("<small>%s</small>", html_escape (l.under));
        h.append ("</span>");
        if (number > 0) h.append_printf ("<b aria-hidden=true>%d</b>", number);
        h.append ("</span></a></li>");
        return ink;
    }

    /// The home page, which a new tab opens with: the bookmarks as covers to flip through, the first nine with a number
    /// (Alt and the number opens one from anywhere, the number alone from here), then, outside private windows, the pages
    /// visited last. The address bar is the search.
    public string start (Store store, Covers covers, ShelfRack rack, bool private_window, Room? room, int in_store, int in_library, HubFolder hub) {
        var h = head ("Home");
        var marks = store.bookmarks ();
        int shown = int.min (marks.length, COVERS), count = shown;
        var known = new GenericSet<string> (str_hash, str_equal);
        for (int i = 0; i < marks.length; i++) known.add (marks[i].url);
        var list = new StringBuilder ();
        uint ink = 9;
        for (int i = 0; i < shown; i++) ink = cover (list, marks[i], covers, i < PRESETS ? i + 1 : 0, ink);
        if (!private_window) {
            var seen = store.history (VISITED);
            for (int i = 0; i < seen.length; i++) if (!known.contains (seen[i].url)) { ink = cover (list, seen[i], covers, 0, ink); count++; }
        }
        if (count > 0) {
            h.append ("<nav aria-label='Bookmarks and pages visited lately'><ol class=flow>");
            h.append (list.str);
            h.append_printf (DIAL, count - 1);
        }
        string held = "Pages you keep go here";
        if (in_library > 0) held = in_library == 1 ? "1 page kept" : @"$in_library pages kept";
        h.append ("<div class=shelf><section class='pane pins' aria-label=Pinned>");
        h.append (pins (store, covers));
        h.append_printf ("</section><div class=ways><a class='pane store' href='%s'><span class='fan books' aria-hidden=true><i class='cover i3 s0'></i><i class='cover i0 s0'></i><i class='cover i1 s0'></i><i class='cover i2 s0'></i></span>"
            + "<span><strong>Library</strong><small>%s</small></span></a><a class='pane store' href='%s'><span class=fan aria-hidden=true><i class='cover i2 s0'><b class=art></b></i><i class='cover i1 s3'><b class=art></b></i><i class='cover i0 s2'><b class=art></b></i></span>"
            + "<span><strong>Extension Store</strong><small>%d that work here</small></span></a></div></div>", LIBRARY_URL, held, STORE_URL, in_store);
        if (hub.here) hub_row (h, hub);
        foreach (var s in rack.all ()) shelf_row (h, s, covers);
        if (marks.length == 0) h.append ("<p class='note muted'>Your bookmarks go here. Press Ctrl+D on a page to add it.</p>");
        if (private_window) h.append ("<p class='note muted'>Private window. Pages, searches and permissions from here are forgotten when it closes. Files you download and pages you bookmark or pin are kept.</p>");
        if (room != null) h.append_printf ("<p class='note muted'>The room %s. You're signed in to sites here apart from every other window.</p>", html_escape (room.name));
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

    /// The intranet's hub on the home page: its banner, and one for each part of its listing, dyed when there are sites in it. (A page of
    /// the browser's own can't link to a site's address, so these are keys.)
    private void hub_row (StringBuilder h, HubFolder hub) {
        h.append ("<div class=shelf><nav class='pane hub' aria-label='Intranet Hub'><a class=lead href='redstar:hub?'><span class=flag aria-hidden=true>★</span>"
            + "<span><strong>Intranet Hub</strong><small>Sponsored by the Workers Party of America</small></span></a><ul>");
        foreach (var p in hub.parts ()) {
            if (p.id == "") {
                h.append_printf ("<li><div class=flag><strong>%s</strong><small>To be decided</small></div></li>", html_escape (p.name));
                continue;
            }
            string held = "None yet";
            if (p.sites > 0) held = p.sites == 1 ? "1 site" : @"$(p.sites) sites";
            h.append_printf ("<li><a class='flag%s' href='redstar:hub?sites.html%%23%s'><strong>%s</strong><small>%s</small></a></li>", p.sites > 0 ? " dyed" : "",
                Uri.escape_string (p.id), html_escape (p.name), held);
        }
        h.append ("</ul></nav></div>");
    }

    /// A shelf on the home page: its name, whose it is, and the first pages on it.
    private void shelf_row (StringBuilder h, PageShelf s, Covers covers) {
        const int FIRST = 8;
        var name = html_escape (s.name);
        h.append_printf ("<div class=shelf><section class='pane pins' aria-label=\"Shelf: %s\"><h2><a href='%s'>%s</a><small>%s · %s</small></h2><ul>", name, s.address, name,
            s.mine ? "Yours" : html_escape (s.by != "" ? "From " + s.by : "From somebody else"), s.pages.length == 1 ? "1 page" : "%d pages".printf (s.pages.length));
        uint ink = 9;
        for (int i = 0; i < int.min (s.pages.length, FIRST); i++) ink = sleeve (h, "li", s.pages[i].title != "" ? s.pages[i].title : s.pages[i].url, s.pages[i].url, host (s.pages[i].url), "", 0, ink, small (covers, s.pages[i].url));
        h.append ("</ul></section></div>");
    }

    /// For a little cover: the icon and the name.
    private Look? small (Covers covers, string url) {
        var look = covers.of (url);
        if (look == null) return null;
        if (look.paper != null) look.paper = deep (look.paper, 0.17);
        look.over = null;
        if (look.icon != null) look.picture = null;
        return look;
    }

    /// A shelf: its pages as covers, with the note on the one in front (shelf.js).
    public string shelf (Shelves shelves, Covers covers, string place) {
        var s = shelves.rack.find (place);
        if (s == null) return head ("Shelf").str + "<p class='note muted'>This shelf isn't here any more.</p></body></html>";
        var h = head (html_escape (s.name));
        h.append ("<nav aria-label='On the shelf'><ol class=flow data-first>");
        uint ink = 9;
        foreach (var p in s.pages) {
            var look = covers.of (p.url);
            if (look != null && look.over == null) look.over = host (p.url);
            if (look != null && look.paper != null) look.paper = deep (look.paper, 0.17);
            ink = sleeve (h, "li", p.title != "" ? p.title : p.url, p.url, host (p.url), " data-site=\"%s\" data-note=\"%s\"".printf (html_escape (host (p.url)), html_escape (p.note)), 0, ink, look);
        }
        h.append_printf (DIAL, s.pages.length - 1);
        h.append ("<div class=shelf><section class='pane about' aria-label='The one in front' aria-live=polite><p class=words></p><p class=keys><a class='key main'>Open</a></p></section><section class='pane find' aria-label='This shelf'>");
        if (s.about != "") h.append_printf ("<p>%s</p>", html_escape (s.about));
        h.append_printf ("<p>%s</p><p class=keys>", s.mine ? "Yours, last changed on %s.".printf (s.day) : html_escape (shelves.hand (s)));
        if (s.mine) h.append_printf ("<a class=key role=button href='redstar:give-shelf?%s'>Give…</a><a class=key role=button href='redstar:edit-shelf?%s'>Edit…</a>", s.place, s.place);
        h.append_printf ("<a class=key role=button href='redstar:drop-shelf?%s'>Remove…</a></p></section></div><script>", s.place);
        h.append (part ("home.js"));
        h.append (part ("shelf.js"));
        h.append ("</script></body></html>");
        return h.str;
    }

    /// The inside of the home page's pane of pinned sites. home.js puts a new one there when they change.
    public string pins (Store store, Covers covers) {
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
            var look = small (covers, list[i].url);
            ink = sleeve (h, "li", name, list[i].url, host (list[i].url) != "" ? host (list[i].url) : list[i].url, "", 0, ink, look);
            // (inside the item the sleeve opened)
            h.truncate (h.len - "</li>".length);
            h.append_printf ("<a class=off href=\"redstar:pin?%s\" title=Unpin aria-label=\"Unpin %s\">×</a></li>", Uri.escape_string (list[i].url, "", false), html_escape (name));
        }
        h.append ("</ul>");
        return h.str;
    }

    /// Its picture as the browser has it, or as the extension brought it once it's here.
    private string? extension_icon (Ext.Listing l, Ext.Extension? here) {
        uint8[] bytes;
        string name = l.icon;
        try {
            if (name != "") bytes = resources_lookup_data ("/org/redstaros/Online/icons/" + name, ResourceLookupFlags.NONE).get_data ();
            else {
                name = here != null ? here.icon_file () : null;
                if (name == null) return null;
                FileUtils.get_data (name, out bytes);
            }
        } catch (Error e) { return null; }
        return "data:image/" + (name.down ().has_suffix (".svg") ? "svg+xml" : "png") + ";base64," + Base64.encode (bytes);
    }

    /// 11670957 as "11.7M users".
    private string many (int64 n) {
        if (n >= 1000000) return "%.1fM users".printf (n / 1e6);
        return n >= 1000 ? "%dK users".printf ((int) (n / 1000)) : "%d users".printf ((int) n);
    }

    /// The store: every extension on the list as a cover, free software first, and what the one in front is (shop.js).
    public string shop (Ext.Shop shop, Ext.Runner runner) {
        var c = shop.catalogue;
        var h = head ("Extension Store");
        h.append ("<nav aria-label=Extensions><ol class=flow>");
        uint ink = 9;
        var list = shop.shown;
        bool developer = runner.choices.developer;
        string[] kinds = {};
        for (int i = 0; i < list.length; i++) {
            var x = list[i];
            if (!(x.kind in kinds)) kinds += x.kind;
            var more = new StringBuilder ();
            string[,] facts = { { "id", x.id }, { "site", x.about }, { "by", x.by }, { "kind", x.kind }, { "fault", x.fault }, { "licence", x.licence }, { "version", x.version }, { "size", format_size (x.size) }, { "page", x.page } };
            for (int k = 0; k < facts.length[0]; k++) more.append_printf (" data-%s=\"%s\"", facts[k, 0], html_escape (facts[k, 1]));
            var look = new Look ();
            look.paper = deep (x.paper, 0.06);
            look.shape = x.shape;
            look.icon = extension_icon (x, runner.from_store (x.id));
            look.over = x.experimental ? "Experimental" : x.kind;
            look.under = "★ %.1f · %s".printf (x.rating, many (x.users));
            ink = sleeve (h, "li", x.name, "#about", x.id, more.str, 0, ink, look);
        }
        h.append_printf (DIAL, list.length - 1);
        h.append ("<div class=shelf><section class='pane about' aria-label='The one in front' aria-live=polite><dl></dl><p class=keys><a class='key main' role=button></a><a class=key target=_blank>About it at Mozilla</a></p>"
            + "<p>" + (developer ? "Those marked experimental have known faults. The others" : "Each") + " ran here without faults. Nobody has reviewed their code. Ratings and users: Mozilla, " + html_escape (c.figures) + ".</p></section><section class='pane find' aria-label=Find><h2>Find</h2><input type=search placeholder='Name or use' aria-label='Name or use'>"
            + "<select aria-label=Kind><option value=''>Every kind</option>");
        foreach (var k in kinds) h.append (@"<option>$k</option>");
        h.append ("</select><label><input type=checkbox> Free software only</label>" + (developer ? "<label><input type=checkbox class=trial> Experimental only</label>" : "") + "<p class=count role=status></p><a class=key href='redstar:manage?all'>Your Extensions…</a></section></div><script>");
        h.append (part ("home.js"));
        h.append (part ("shop.js"));
        h.append ("states(" + shop.states () + ");</script></body></html>");
        return h.str;
    }

    /// The Library: the pages kept last as covers, made of how each looked, the rest as a list, and finding any by a word in it (library.js).
    public string library (LibraryShelf shelf) {
        const int FRONT = 60;
        var h = head ("Library");
        var all = shelf.pages ();
        if (all.length == 0) {
            h.append ("<p class='note muted'>Nothing kept yet. Press Ctrl+Shift+S on a page, or the folder beside the star, and it stays here with its pictures, even after the site has gone.</p></body></html>");
            return h.str;
        }
        h.append ("<nav aria-label='Kept pages'><ol class=flow>");
        uint ink = 9;
        int shown = int.min (all.length, FRONT);
        for (int i = 0; i < shown; i++) {
            var k = all[i];
            var look = new Look ();
            string picture, icon;
            shelf.pictures (k, out picture, out icon);
            if (Look.is_picture (picture)) look.picture = picture;
            if (Look.is_picture (icon)) look.icon = icon;
            look.plate = true;
            look.over = host (k.url);
            look.under = k.day;
            var more = new StringBuilder ();
            string[,] facts = { { "id", k.id }, { "site", k.about != "" ? k.about : k.url }, { "from", host (k.url) }, { "kept", k.day }, { "size", format_size (k.size) }, { "url", k.url } };
            for (int n = 0; n < facts.length[0]; n++) more.append_printf (" data-%s=\"%s\"", facts[n, 0], html_escape (facts[n, 1]));
            ink = sleeve (h, "li", k.title, "redstar:open?" + k.id, host (k.url), more.str, 0, ink, look);
        }
        h.append_printf (DIAL, shown - 1);
        h.append ("<div class=shelf><section class='pane about' aria-label='The one in front' aria-live=polite><dl></dl><p class=keys><a class='key main'>Open</a><a class=key>Live Page</a><a class=key role=button>Remove…</a></p></section>"
            + "<section class='pane find' aria-label=Find><h2>Find</h2><input type=search placeholder='Any word in a page' aria-label='Any word in a page'><p class=count role=status></p><a class=key role=button href='redstar:shelve?new'>Make a Shelf…</a></section></div>");
        if (all.length > shown) {
            h.append ("<div class=more><h2>Kept before</h2>");
            for (int i = shown; i < all.length; i++)
                h.append_printf ("<a class=row href=\"redstar:open?%s\" data-id=%s title=\"%s\"><span>%s</span><span class=muted>%s · %s</span></a>", all[i].id, all[i].id, html_escape (all[i].url), html_escape (all[i].title), html_escape (host (all[i].url)), all[i].day);
            h.append ("</div>");
        }
        h.append ("<script>");
        h.append (part ("home.js"));
        h.append (part ("library.js"));
        h.append ("</script></body></html>");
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
