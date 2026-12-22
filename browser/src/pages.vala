// SPDX-License-Identifier: GPL-3.0-or-later
// The pages Crimson Online writes itself: a new tab, what went wrong, and the reader view.
namespace Online.Pages {

    private string style () {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        return """<style>:root{color-scheme:light dark;font-family:system-ui,sans-serif}
body{max-width:860px;margin:8vh auto;padding:0 24px}h1{font-weight:600;margin:0 0 6px}
.muted{opacity:.75}form{display:flex;margin:28px 0}input{flex:1;font-size:18px;padding:12px 16px;border-radius:24px;
border:1px solid #8886;background:Canvas;color:CanvasText}input:focus-visible,a:focus-visible{outline:2px solid ACCENT;outline-offset:2px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(180px,1fr));gap:10px;margin-top:14px}
.grid a{display:block;padding:12px 14px;border-radius:10px;background:#8881;color:inherit;text-decoration:none;
overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.grid a:hover{background:#8883}
h2{font-size:15px;font-weight:600;margin-top:28px}.star{color:#c8102e}a.btn{display:inline-block;margin-top:18px;
padding:8px 16px;border-radius:999px;background:ACCENT;color:white;text-decoration:none}code{word-break:break-all}</style>""".replace ("ACCENT", accent);
    }

    private void links (StringBuilder h, string heading, GenericArray<unowned Link> list, int max, bool newest_last) {
        if (list.length == 0) return;
        h.append ("<h2>" + heading + "</h2><div class=grid>");
        for (int n = 0; n < list.length && n < max; n++) {
            unowned Link l = list[newest_last ? list.length - 1 - n : n];
            string url = html_escape (l.url), title = html_escape (l.title);
            h.append (@"<a href=\"$url\" title=\"$url\">$title</a>");
        }
        h.append ("</div>");
    }

    /// A new tab: the search field, the bookmarks and, outside private windows, the pages visited last.
    public string start (Store store, bool private_window) {
        var h = new StringBuilder ("<!doctype html><html><head><meta charset=utf-8><title>New tab</title>");
        h.append (style ());
        h.append ("</head><body><h1><span class=star>★</span> Crimson Online</h1>");
        if (private_window) h.append ("<p class=muted>Private window: nothing you do here is remembered when it closes.</p>");
        h.append ("<form id=f><input id=q aria-label=\"Search the web or type an address\" placeholder=\"Search the web or type an address\" autofocus></form>");
        h.append ("<script>document.getElementById('f').onsubmit=function(e){e.preventDefault();var v=document.getElementById('q').value.trim();");
        h.append ("if(v)location.href=\"" + store.search_template ().escape () + "\".replace('{0}',encodeURIComponent(v));};</script>");
        links (h, "Bookmarks", store.bookmarks (), 24, true);
        if (!private_window) links (h, "Recently visited", store.history (8), 8, false);
        h.append ("</body></html>");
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
