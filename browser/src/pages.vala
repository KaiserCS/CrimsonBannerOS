// SPDX-License-Identifier: GPL-3.0-or-later
// The pages Crimson Online writes itself: a new tab, what went wrong, and the reader view.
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

    /// The new tab's front panel: a deck like an app's own (deck.css), in light, dark and high contrast.
    private string panel_style () {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        string colours, key, tray, scheme = mode == Crimson.Mode.DARK ? "dark" : "light";
        if (Crimson.Theme.high_contrast_from_settings ()) {
            scheme = "dark";
            accent = "#FFD700";
            colours = "--fg:#fff;--muted:#fff;--rule:#fff;background:#000";
            key = "background:#000;border:1px solid #fff";
            tray = "border:1px solid #fff";
        } else if (mode == Crimson.Mode.DARK) {
            colours = "--fg:#fff;--muted:#a3a7ad;--rule:#ffffff1a;background:linear-gradient(#1c1c1f,#09090a) fixed";
            key = "background:linear-gradient(#ffffff26,#ffffff08 55%,#0000001f),#26262a;box-shadow:inset 0 1px #ffffff33,0 0 0 1px #0009,0 3px #0000008c,0 6px 10px #0006";
            tray = "background:#00000057;box-shadow:inset 0 2px 6px #0009,0 1px #ffffff17";
        } else {
            colours = "--fg:#1a1a1e;--muted:#5c5f65;--rule:#0000001a;background:linear-gradient(#f6f6f8,#e8e8ec) fixed";
            key = "background:linear-gradient(#fff,#f1f1f4 55%,#e4e4e9);box-shadow:inset 0 1px #fff,0 0 0 1px #00000029,0 3px #00000024,0 5px 9px #0000001f";
            tray = "background:#0000000d;box-shadow:inset 0 2px 5px #00000024,0 1px #fff";
        }
        return "<style>html{color-scheme:" + scheme + "}body{" + colours + ";color:var(--fg);font:15px/1.45 system-ui,sans-serif;margin:0;padding:40px clamp(16px,5vw,56px)}"
            + "main{max-width:860px;margin:auto}header{display:flex;flex-wrap:wrap;gap:4px 20px;justify-content:space-between;align-items:baseline;margin-bottom:22px}"
            + "h1{font-size:26px;font-weight:600;margin:0}h2{font-size:16px;font-weight:600;margin:30px 0 4px}p{max-width:560px}.muted{color:var(--muted)}a{color:inherit;text-decoration:none}"
            + "a:focus-visible{outline:2px solid " + accent + ";outline-offset:2px}"
            + ".tray{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(180px,100%),1fr));gap:14px;padding:16px;border-radius:20px;" + tray + "}"
            + ".key{display:flex;flex-direction:column;justify-content:space-between;height:84px;padding:14px 16px;border-radius:14px;min-width:0;" + key + "}"
            + ".key:active{transform:translateY(2px)}.key b{font-weight:300;font-size:30px;line-height:1}.key span,.row span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}"
            + ".key .name{font-size:16px;font-weight:600;display:block}.key .muted{font-size:13px;display:block}"
            + ".row{display:flex;justify-content:space-between;gap:20px;padding:11px 4px;border-bottom:1px solid var(--rule)}.row:hover{text-decoration:underline}"
            + ".row .muted{flex:none;max-width:45%}@media(prefers-reduced-motion:reduce){.key:active{transform:none}}</style>";
    }

    private void row (StringBuilder h, Link l) {
        string url = html_escape (l.url), title = html_escape (l.title != "" ? l.title : l.url), site = html_escape (host (l.url));
        h.append (@"<a class=row href=\"$url\" title=\"$url\"><span>$title</span><span class=muted>$site</span></a>");
    }

    /// How many bookmarks have a key with a number.
    private const int PRESETS = 9;

    /// A new tab: the first bookmarks as numbered keys (Alt and the number opens one from anywhere, the number alone
    /// from here), the rest of them, and outside private windows the pages visited last. The address bar is the search.
    public string start (Store store, bool private_window) {
        var h = new StringBuilder ("<!doctype html><html lang=en><head><meta charset=utf-8><title>New tab</title>");
        h.append (panel_style ());
        h.append ("</head><body><main><header><h1>Presets</h1>");
        var marks = store.bookmarks ();
        if (marks.length == 0) h.append ("</header><p class=muted>Your bookmarks go here. Press Ctrl+D on a page to add it.</p>");
        else {
            h.append ("<span class=muted>Alt and a number opens one</span></header><nav class=tray aria-label=Presets>");
            for (int i = 0; i < marks.length && i < PRESETS; i++) {
                string url = html_escape (marks[i].url), title = html_escape (marks[i].title != "" ? marks[i].title : marks[i].url);
                string site = html_escape (host (marks[i].url)), n = (i + 1).to_string ();
                h.append (@"<a class=key href=\"$url\" title=\"$url\" aria-keyshortcuts=\"Alt+$n\"><b aria-hidden=true>$n</b><span><span class=name>$title</span><span class=muted>$site</span></span></a>");
            }
            h.append ("</nav>");
        }
        if (private_window) h.append ("<p class=muted>Private window. Pages, searches and permissions from here are forgotten when it closes. Files you download and pages you bookmark are kept.</p>");
        else {
            var seen = store.history (6);
            if (seen.length > 0) h.append ("<h2>Visited lately</h2>");
            for (int i = 0; i < seen.length; i++) row (h, seen[i]);
        }
        if (marks.length > PRESETS) h.append ("<h2>More bookmarks</h2>");
        for (int i = PRESETS; i < marks.length; i++) row (h, marks[i]);
        h.append ("</main><script>addEventListener('keydown',function(e){if(e.ctrlKey||e.altKey||e.metaKey||!/^[1-9]$/.test(e.key))return;");
        h.append ("var k=document.querySelectorAll('.key')[e.key-1];if(k)k.click()})</script></body></html>");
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
