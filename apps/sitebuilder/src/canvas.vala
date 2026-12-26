// SPDX-License-Identifier: GPL-3.0-or-later
// The page on the screen, typed on where it stands (data/edit.js), or tried as its readers will have it. It's shut in as Crimson Online
// shuts a signed site in: only what's in the site's folder, no scripts of its own, and nothing from or to a network.
namespace SiteBuilder {

public class Canvas : Gtk.Widget {
    private const string SCHEME = "crimson-draft";
    private const string WORLD = "builder";
    private const string POLICY = "default-src 'none'; img-src 'self'; media-src %s 'self' data:; style-src 'self'; form-action 'none'; base-uri 'none'";
    /// The narrowest the page is laid out at in a wide window, so that its columns show. A narrower place makes it smaller.
    private const int WIDE = 1020;

    /// Something was pressed or gone into: its part, entry and field. Part -1 is the title of the page.
    public signal void picked (int part, int entry, string key);
    /// Something was typed on the page.
    public signal void typed (int part, int entry, string key, string text);
    /// The writer left a place for words: it's to be drawn again as readers see it.
    public signal void left ();
    /// A key over the part was pressed: "up", "down", "add", "remove", "undo" or "redo".
    public signal void act (string what, int part);
    /// The banner was pressed.
    public signal void banner ();
    /// The page is on the screen and can be typed on.
    public signal void ready ();

    public WebKit.WebView view { get; private set; }
    /// Tried as readers have it, links and all; false: typed on.
    public bool trying { get; private set; default = false; }
    private string folder = "";
    private Site? site;
    private Page? page;
    private int part = -1;
    private int round = 0;
    private bool loaded = false;
    private bool reveal = false;

    private MediaDoor.Door door = new MediaDoor.Door ();

    private static bool served = false;
    // (the scheme is the whole program's, and so is what it answers with)
    private static weak Canvas? now;

    public Canvas () {
        now = this;
        if (!served) {
            WebKit.WebContext.get_default ().register_uri_scheme (SCHEME, (r) => { if (now != null) now.serve (r); });
            served = true;
        }
        var ucm = new WebKit.UserContentManager ();
        ucm.register_script_message_handler (WORLD, WORLD);
        ucm.script_message_received[WORLD].connect ((v) => hear (v.to_string ()));
        ucm.add_script (new WebKit.UserScript.for_world (Writer.data ("edit.js"), WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.END, WORLD, { SCHEME + "://edit/*" }, null));
        ucm.add_script (new WebKit.UserScript.for_world (Writer.data ("site-media.js"), WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.END, WORLD, { SCHEME + "://*/*" }, null));
        door.asked.connect ((site, path, by) => {
            var name = path.substring (1);
            if (Site.media_name (name)) foreach (var at in new string[] { Path.build_filename (folder, name), Path.build_filename (folder, Site.UNUSED, name) }) {
                try { MediaDoor.Door.give (by, new MappedFile (at, false).get_bytes (), type_of (name)); return; } catch (Error e) { }
            }
            MediaDoor.Door.refuse (by);
        });
        var s = new WebKit.Settings ();
        s.enable_javascript_markup = false;
        s.enable_developer_extras = false;
        // pages this plain need no graphics card, and drawn with one the page sometimes stood still after its place changed size
        s.hardware_acceleration_policy = WebKit.HardwareAccelerationPolicy.NEVER;
        s.enable_back_forward_navigation_gestures = false;
        view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", new WebKit.NetworkSession.ephemeral (), "user-content-manager", ucm, "settings", s);
        hexpand = vexpand = true;
        view.update_property (Gtk.AccessibleProperty.LABEL, "The page", -1);
        view.decide_policy.connect (decide);
        view.context_menu.connect (() => true);
        view.web_process_terminated.connect (() => { loaded = false; Idle.add (() => { open (); return Source.REMOVE; }); });
        view.set_parent (this);
    }

    public override void dispose () {
        if (view.parent == this) view.unparent ();
        base.dispose ();
    }
    public override void measure (Gtk.Orientation o, int size, out int min, out int nat, out int min_line, out int nat_line) { view.measure (o, size, out min, out nat, out min_line, out nat_line); }
    public override void size_allocate (int w, int h, int baseline) {
        view.allocate (w, h, baseline, null);
        // under 640 it's a narrow window, and the page shows as it does in one
        double zoom = w >= 640 && w < WIDE ? (double) w / WIDE : 1;
        if (Math.fabs (view.zoom_level - zoom) > 0.01) Idle.add (() => { view.zoom_level = zoom; return Source.REMOVE; });
    }

    /// Another site, or none.
    public void show_site (Site? s, string folder) {
        site = s;
        this.folder = folder;
        page = null;
        trying = false;
        loaded = false;
    }

    /// Draws a page, with one of its parts picked (-1: none). `to`: brings that part into view.
    public void draw (Site s, Page p, int part, bool to = false) {
        bool other = site != s && !loaded || page == null;
        site = s;
        page = p;
        this.part = part;
        reveal |= to;
        if (other && !trying) open (); else if (loaded && !trying) put.begin ();
    }
    public void pick (int part, bool to) {
        this.part = part;
        if (loaded && !trying) run.begin ("builder.pick(%d, %s)".printf (part, to.to_string ()));
    }
    /// Puts the writer in a place on the page.
    public void write (int part, int entry, string key) {
        view.grab_focus ();
        run.begin ("builder.write(%d, %d, %s)".printf (part, entry, quoted (key)));
    }

    /// Shows the pages as they're written in the folder, or goes back to typing.
    public void try_it (bool on) {
        if (trying == on || page == null) return;
        trying = on;
        loaded = false;
        open ();
    }
    private void open () {
        if (page == null) return;
        loaded = false;
        view.load_uri (trying ? "%s://try/%s".printf (SCHEME, page.file) : SCHEME + "://edit/");
    }

    private async void put () {
        round++;
        var to = reveal;
        reveal = false;
        yield run ("builder.show(%s, %d, %d, %s)".printf (quoted (new Writer (site, page, true).body ()), round, part, to.to_string ()));
        ready ();
    }

    /// Words as a script has them.
    private static string quoted (string s) {
        var n = new Json.Node (Json.NodeType.VALUE);
        n.set_string (s);
        return Json.to_string (n, false);
    }
    /// Runs a line beside the page. What it gives, as text.
    public async string run (string script) {
        try { return (yield view.evaluate_javascript (script, -1, WORLD, null, null)).to_string (); }
        catch (Error e) { if (!trying) printerr ("sitebuilder: %s\n", e.message); return ""; }
    }

    private void hear (string words) {
        try {
            var p = new Json.Parser ();
            p.load_from_data (words);
            var o = p.get_root ().get_object ();
            var what = o.get_string_member ("what");
            if (what == "ready") { if (!trying && page != null) { loaded = true; put.begin (); } return; }
            // typed on a drawing that's been replaced since
            if (o.get_int_member ("round") != round) return;
            int at = (int) o.get_int_member_with_default ("part", -1), entry = (int) o.get_int_member_with_default ("entry", -1);
            var key = o.get_string_member_with_default ("key", "");
            switch (what) {
            case "pick": part = at; picked (at, entry, key); break;
            case "type": typed (at, entry, key, o.get_string_member ("text")); break;
            case "left": left (); break;
            case "banner": part = -1; banner (); break;
            default: act (what, at); break;
            }
        } catch (Error e) { printerr ("sitebuilder: %s\n", e.message); }
    }

    // ── what it's given ──

    private void serve (WebKit.URISchemeRequest r) {
        string host = "", path = "";
        try {
            var u = Uri.parse (r.get_uri (), UriFlags.NONE);
            host = u.get_host ();
            path = u.get_path ();
        } catch (Error e) { }
        var name = path.has_prefix ("/") ? path.substring (1) : path;
        if (host == "edit" && name == "") {
            answer (r, "text/html", ("<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>The page</title>"
                + "<link rel=\"stylesheet\" href=\"style.css\"><link rel=\"stylesheet\" href=\"edit.css\"><body></body></html>").data);
        } else if (host == "edit" && name.has_prefix ("style.css")) answer (r, "text/css", Writer.style (site).data);
        else if (host == "edit" && name == "edit.css") answer (r, "text/css", Writer.data ("edit.css").data);
        else if (name == "stitch.svg") answer (r, "image/svg+xml", Writer.data ("stitch.svg").data);
        else if (name == ".player") answer (r, "text/plain", door.address ().data);
        else if (Site.media_name (name) || (host == "try" && (Site.page_name (name) || name == "style.css"))) {
            // (one that was just put back may still be waiting beside the site)
            foreach (var at in new string[] { Path.build_filename (folder, name), Path.build_filename (folder, Site.UNUSED, name) }) {
                try {
                    var from = File.new_for_path (at).read ();
                    give (r, type_of (name), from, from.query_info (FileAttribute.STANDARD_SIZE).get_size ());
                    return;
                } catch (Error e) { }
            }
            r.finish_error (new FileError.NOENT ("It isn't there"));
        } else r.finish_error (new FileError.NOENT ("It isn't there"));
    }
    private static string type_of (string name) {
        string[,] types = { { ".html", "text/html" }, { ".css", "text/css" }, { ".png", "image/png" }, { ".jpg", "image/jpeg" }, { ".webm", "video/webm" }, { ".ogg", "audio/ogg" }, { ".vtt", "text/vtt" } };
        for (int i = 0; i < types.length[0]; i++) if (name.has_suffix (types[i, 0])) return types[i, 1];
        return "application/octet-stream";
    }
    private void answer (WebKit.URISchemeRequest r, string type, uint8[] data) { give (r, type, new MemoryInputStream.from_data (data), data.length); }
    private void give (WebKit.URISchemeRequest r, string type, InputStream from, int64 size) {
        var reply = new WebKit.URISchemeResponse (from, size);
        reply.set_content_type (type);
        var h = new Soup.MessageHeaders (Soup.MessageHeadersType.RESPONSE);
        h.append ("Content-Type", type);
        h.append ("Content-Security-Policy", POLICY.printf (door.address ()));
        h.append ("X-Content-Type-Options", "nosniff");
        h.append ("Cache-Control", "no-store");
        reply.set_http_headers ((owned) h);
        r.finish_with_response (reply);
    }

    /// Only the pages themselves are gone to. A paper or the web is only named: opening them is for the finished site.
    private bool decide (WebKit.PolicyDecision d, WebKit.PolicyDecisionType type) {
        if (type == WebKit.PolicyDecisionType.RESPONSE) return false;
        var to = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ().get_request ().get_uri ();
        bool pressed = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ().get_navigation_type () == WebKit.NavigationType.LINK_CLICKED;
        if (type == WebKit.PolicyDecisionType.NAVIGATION_ACTION && (to == SCHEME + "://edit/" || (trying && to.has_prefix (SCHEME + "://try/") && !("/files/" in to)))) return false;
        d.ignore ();
        if (pressed && trying) elsewhere (to.has_prefix (SCHEME + "://try/") ? to.substring ((SCHEME + "://try/").length) : to);
        return true;
    }
    /// A link that leaves the pages was tried.
    public signal void elsewhere (string to);
    /// The page that's being tried; null while typing.
    public string? tried { owned get {
        if (!trying || view.uri == null) return null;
        var f = view.uri.substring ((SCHEME + "://try/").length);
        return f.index_of_char ('#') >= 0 ? f.substring (0, f.index_of_char ('#')) : f;
    } }
    /// The two colours changed: the style sheet is fetched again.
    public void recolour () {
        if (loaded && !trying) run.begin ("document.querySelector('link').href = 'style.css?' + Math.random()");
    }
}

}
