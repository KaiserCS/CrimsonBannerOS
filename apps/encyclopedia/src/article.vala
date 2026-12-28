// SPDX-License-Identifier: GPL-3.0-or-later
// The article on show. WebKitGTK draws it, from addresses of our own that are answered out of the ZIM file, and that's
// all it can reach: scripts are off, a policy sent with every page allows nothing but the file itself, and the web
// view's network goes to a proxy that isn't there. A link that leads out is handed to the window, which asks.
namespace Encyclopedia {

public class ArticleView : Gtk.Box {
    public const string SCHEME = "crimson-zim";
    /// default-src covers what isn't named, scripts and frames among them.
    private const string POLICY = "default-src 'none'; img-src crimson-zim: data:; style-src crimson-zim: 'unsafe-inline'; font-src crimson-zim: data:; base-uri 'none'; form-action 'none'";

    public WebKit.WebView web;
    public Book? book { get; private set; }
    public string address { get; private set; default = ""; }
    public string title { get; private set; default = ""; }

    public signal void opened ();                       // a new article is on show
    public signal void contents_read (GenericArray<Heading> list);
    public signal void outside (string uri);
    public signal void trouble (string text);

    private static HashTable<string, Book> books;       // by the file's id, which is the host of an address
    private static string sheet = "";
    private static string light_sheet = "";      // for pages that are turned dark whole
    private static bool dark = true;
    private static bool registered = false;
    private uint turn = 0;

    public ArticleView () {
        Object (orientation: Gtk.Orientation.VERTICAL);
    }

    construct {
        if (!registered) {
            registered = true;
            books = new HashTable<string, Book> (str_hash, str_equal);
            var context = WebKit.WebContext.get_default ();
            context.set_cache_model (WebKit.CacheModel.DOCUMENT_VIEWER);
            context.set_spell_checking_enabled (false);
            context.get_security_manager ().register_uri_scheme_as_display_isolated (SCHEME);
            context.register_uri_scheme (SCHEME, serve);
        }
        // nothing is kept, and there's no way out: port 9 on this computer throws away what it's given, if it's there at all
        var session = new WebKit.NetworkSession.ephemeral ();
        session.set_proxy_settings (WebKit.NetworkProxyMode.CUSTOM, new WebKit.NetworkProxySettings ("http://127.0.0.1:9", null));
        session.download_started.connect ((d) => d.cancel ());
        var settings = new WebKit.Settings ();
        settings.enable_javascript = false;
        settings.enable_javascript_markup = false;
        settings.enable_media = false;
        settings.enable_webgl = false;
        settings.enable_dns_prefetching = false;
        settings.enable_developer_extras = false;
        settings.enable_smooth_scrolling = Gtk.Settings.get_default ().gtk_enable_animations;
        web = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", session, "settings", settings);
        web.set_background_color ({ 0, 0, 0, 0 });
        web.hexpand = web.vexpand = true;
        append (web);
        web.decide_policy.connect (decide);
        web.permission_request.connect ((r) => { r.deny (); return true; });
        web.load_changed.connect ((e) => { if (e == WebKit.LoadEvent.COMMITTED) arrived (); });
        web.load_failed.connect ((e, uri, err) => {
            if (!err.matches (WebKit.NetworkError.quark (), WebKit.NetworkError.CANCELLED)
                && !err.matches (WebKit.PolicyError.quark (), WebKit.PolicyError.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE)) trouble (err.message);
            return true;
        });
        web.web_process_terminated.connect (() => trouble ("The part that draws articles stopped. Open the article again."));
        web.context_menu.connect ((menu, hit) => {
            menu.remove_all ();
            if (hit.context_is_selection ()) menu.append (new WebKit.ContextMenuItem.from_stock_action (WebKit.ContextMenuAction.COPY));
            menu.append (new WebKit.ContextMenuItem.from_stock_action (WebKit.ContextMenuAction.SELECT_ALL));
            menu.append (new WebKit.ContextMenuItem.from_stock_action (WebKit.ContextMenuAction.GO_BACK));
            menu.append (new WebKit.ContextMenuItem.from_stock_action (WebKit.ContextMenuAction.GO_FORWARD));
            return false;
        });
    }

    /// The article's style sheet in these colours.
    public static void style (bool night, string link, string light_link, string accent, bool strong) {
        dark = night;
        sheet = sheet_in (night, link, accent, strong);
        light_sheet = night ? sheet_in (false, light_link, accent, strong) : sheet;
    }

    private static string sheet_in (bool night, string link, string accent, bool strong) {
        string css = "";
        try { css = (string) resources_lookup_data ("/org/redstaros/Encyclopedia/article.css", ResourceLookupFlags.NONE).get_data (); } catch (Error e) { warning ("%s", e.message); }
        string[] c = night ? new string[] { "#ECECEF", "#A2A6AD", "rgba(255,255,255,0.15)", "#161618", "rgba(255,255,255,0.055)" }
            : new string[] { "#1A1A1E", "#5F6268", "rgba(0,0,0,0.14)", "#F1F1F4", "rgba(0,0,0,0.04)" };
        if (strong) { c[1] = c[0] = night ? "#FFFFFF" : "#000000"; c[2] = c[0]; c[4] = "transparent"; }
        string[] names = { "FG", "MUTED", "RULE", "SHEET", "WELL" };
        try {
            for (int i = 0; i < names.length; i++) css = new Regex ("\\b" + names[i] + "\\b").replace_literal (css, -1, 0, c[i]);
            css = new Regex ("\\bLINK\\b").replace_literal (css, -1, 0, link);
            css = new Regex ("\\bACCENT\\b").replace_literal (css, -1, 0, accent);
        } catch (RegexError e) { }
        return css;
    }

    private WebKit.UserStyleSheet? outline;
    public void outline_letters (bool on) {
        var sheets = web.user_content_manager;
        if (on && dark && outline == null) {
            outline = new WebKit.UserStyleSheet ("body a { color: #FFF !important; } body * { text-shadow: 0 0 2px #000, 0 0 2px #000, 0 0 3px #000, 0 0 4px #000 !important; }",
                WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserStyleLevel.USER, null, null);
            sheets.add_style_sheet (outline);
        } else if (!on && outline != null) {
            sheets.remove_style_sheet (outline);
            outline = null;
        }
    }

    // ── addresses ──

    public static string uri_of (Book b, string address, string fragment = "") {
        var u = "%s://%s/%s".printf (SCHEME, b.zim.id, Uri.escape_string (address, "/", false));
        return fragment != "" ? u + "#" + Uri.escape_string (fragment, null, false) : u;
    }

    private static Book? read_uri (string uri, out string address, out string fragment) {
        address = fragment = "";
        var start = SCHEME + "://";
        if (!uri.has_prefix (start)) return null;
        var rest = uri.substring (start.length);
        int hash = rest.index_of_char ('#');
        if (hash >= 0) { fragment = Uri.unescape_string (rest.substring (hash + 1)) ?? ""; rest = rest.substring (0, hash); }
        int ask = rest.index_of_char ('?');
        if (ask >= 0) rest = rest.substring (0, ask);
        int slash = rest.index_of_char ('/');
        if (slash < 0) return null;
        address = Uri.unescape_string (rest.substring (slash + 1)) ?? "";
        return books[rest.substring (0, slash)];
    }

    /// Shows an article, or another name for one.
    public void show_article (Book b, string address, string fragment = "") {
        books[b.zim.id] = b;
        try {
            var e = b.zim.find (address);
            if (e == null) { trouble ("That article isn't in this edition of %s.".printf (b.title)); return; }
            web.load_uri (uri_of (b, b.zim.address (b.zim.resolve (e)), fragment));
        } catch (ZimError e) { trouble (e.message); }
    }

    public void go_to (Heading h) { if (book != null) web.load_uri (uri_of (book, address, h.id)); }

    /// An encyclopedia that was removed: its file is let go.
    public static void forget (Book b) { if (books != null) books.remove (b.zim.id); }

    // ── answering WebKit ──

    private static void serve (WebKit.URISchemeRequest request) {
        string address, fragment;
        var b = read_uri (request.get_uri (), out address, out fragment);
        if (b == null) { answer (request, 404, "text/plain", new Bytes ("Not found".data)); return; }
        // off the main thread: a picture may be in a part that has to be unpacked first
        new Thread<void> ("zim", () => {
            uint code = 200;
            var kind = "text/plain";
            Bytes bytes;
            try {
                var e = b.zim.find (address);
                if (e == null) throw new ZimError.NOT_FOUND ("Not found");
                e = b.zim.resolve (e);
                kind = e.mime;
                if (e.is_page) {
                    bytes = new Bytes (Html.adapt (b.zim.text (e), dark, sheet, light_sheet).data);
                    kind = "text/html; charset=utf-8";
                } else bytes = b.zim.contents (e);
            } catch (ZimError e) {
                code = (e is ZimError.NOT_FOUND) ? 404 : 500;
                kind = "text/plain";
                bytes = new Bytes (e.message.data);
            }
            Idle.add (() => { answer (request, code, kind, bytes); return Source.REMOVE; });
        });
    }

    private static void answer (WebKit.URISchemeRequest request, uint code, string kind, Bytes bytes) {
        var r = new WebKit.URISchemeResponse (new MemoryInputStream.from_bytes (bytes), bytes.length);
        r.set_status (code, null);
        r.set_content_type (kind);
        var h = new Soup.MessageHeaders (Soup.MessageHeadersType.RESPONSE);
        h.append ("Content-Security-Policy", POLICY);
        h.append ("Content-Type", kind);        // with nosniff, a style sheet is used only when its headers say what it is
        h.append ("X-Content-Type-Options", "nosniff");
        r.set_http_headers ((owned) h);
        request.finish_with_response (r);
    }

    private bool decide (WebKit.PolicyDecision d, WebKit.PolicyDecisionType type) {
        if (type == WebKit.PolicyDecisionType.RESPONSE) return false;
        var action = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ();
        var uri = action.get_request ().get_uri ();
        string to, fragment;
        var b = read_uri (uri, out to, out fragment);
        if (b == null) {
            d.ignore ();
            if (action.is_user_gesture () && (uri.has_prefix ("https://") || uri.has_prefix ("http://"))) outside (uri);
            return true;
        }
        if (to == address && b == book && type == WebKit.PolicyDecisionType.NAVIGATION_ACTION) return false;       // a place in the same article
        try {
            var e = b.zim.find (to);
            if (e == null) {
                d.ignore ();
                trouble ("“%s” isn't in this encyclopedia.".printf (to.replace ("_", " ")));
                return true;
            }
            var real = b.zim.resolve (e);
            // links in the page count from its own address, so another name's is changed for it; so is a new window's
            if (e.redirect || type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION) {
                d.ignore ();
                var u = uri_of (b, b.zim.address (real), fragment);
                Idle.add (() => { web.load_uri (u); return Source.REMOVE; });
                return true;
            }
        } catch (ZimError e) { d.ignore (); trouble (e.message); return true; }
        return false;
    }

    private void arrived () {
        string to, fragment;
        var b = read_uri (web.uri ?? "", out to, out fragment);
        if (b == null) return;
        book = b;
        address = to;
        title = to.replace ("_", " ");
        try { var e = b.zim.find (to); if (e != null) title = e.title; } catch (ZimError e) { }
        opened ();
        uint now = ++turn;
        new Thread<void> ("contents", () => {
            var list = new GenericArray<Heading> ();
            try { var e = b.zim.find (to); if (e != null && e.is_page) list = Html.headings (b.zim.text (e)); } catch (ZimError e) { }
            Idle.add (() => { if (now == turn) contents_read (list); return Source.REMOVE; });
        });
    }
}

}
