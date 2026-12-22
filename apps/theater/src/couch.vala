// SPDX-License-Identifier: GPL-3.0-or-later
// The web from the couch, after Jolicloud's desktop: sites are keys on a wall, each opens over the whole screen with no
// browser round it, and stays open at the top of the wall while the person does something else. data/couch.js goes
// round a page with the arrows. WebKitGTK shows the pages; Crimson Online's ad blocker and settings (browser/src) apply
// here too, but cookies and sign-ins are Theater Mode's own, apart from the desk's, and no history is kept.
namespace Theater {

[CCode (cname = "g_object_run_dispose")]
private extern void run_dispose (Object o);

/// A site that's open.
public class OpenSite : Object {
    public WebKit.WebView view;
    public Site site;
    public Gdk.Texture? shot;           // the page as it was left
    public string? problem;
    public string name { owned get { return view.title != null && view.title != "" ? view.title : site.title; } }
    public string host { owned get { return site_host (view.uri ?? site.url); } }
}

public class Couch : Layers {
    private const string WORLD = "couch";
    public GenericArray<OpenSite> open_sites = new GenericArray<OpenSite> ();
    public OpenSite? current;
    public Online.Store online;
    public double page_size = 1.5;
    public string accent = "#C8102E";

    public signal void left ();                                     // back to the wall
    public signal void ask_options (string title, string? body, GenericArray<Option> options, int at);
    public signal void ask_text (string prompt, string start, bool secret, bool address, string done_word, TypedBox then);
    public signal void notice (string words);
    public signal void sites_changed ();
    /// A site's own picture came, for its key.
    public signal void pictured (string host);

    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.ProgressBar progress = new Gtk.ProgressBar ();
    private Gtk.Label where = new Gtk.Label ("");
    private uint where_hide;
    private WebKit.NetworkSession session;
    private WebKit.Settings settings;
    private Online.Filters filters;
    private string script;
    private bool typing;                // on a real keyboard, in a box on the page

    public Couch (bool sample) {
        add_css_class ("couch");
        child = stack;
        progress.add_css_class ("couch-progress");
        progress.valign = Gtk.Align.START;
        progress.can_target = false;
        progress.visible = false;
        add_overlay (progress);
        where.add_css_class ("couch-where");
        where.add_css_class ("pane");
        where.add_css_class ("solid");
        where.halign = Gtk.Align.CENTER;
        where.valign = Gtk.Align.START;
        where.can_target = false;
        where.visible = false;
        add_overlay (where);

        online = new Online.Store (Path.build_filename (Utility.config_dir (), "browser-data.json"));
        script = (string) resources_lookup_data_quiet ("/org/redstaros/Theater/couch.js");
        var cache = Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "theater");
        DirUtils.create_with_parents (cache, 0700);
        if (sample) session = new WebKit.NetworkSession.ephemeral ();
        else {
            session = new WebKit.NetworkSession (Path.build_filename (Environment.get_user_data_dir (), "redstaros", "theater"), cache);
            session.get_cookie_manager ().set_accept_policy (WebKit.CookieAcceptPolicy.NO_THIRD_PARTY);
        }
        session.set_itp_enabled (true);
        // nothing is saved from the couch: a file there is for the desk
        session.download_started.connect ((d) => {
            if (d in own_downloads) return;
            d.cancel ();
            notice ("Theater Mode doesn't save files. Open this page in Crimson Online to download it.");
        });
        settings = new WebKit.Settings ();
        settings.enable_smooth_scrolling = true;
        settings.media_playback_requires_user_gesture = false;
        Online.Playback.begin (settings);
        filters = new Online.Filters (cache);
        if (!sample) {
            filters.apply (online.settings ().block_trackers, online.settings ().allow_sites, null);
            // (the lists are asked for when a first site is opened, not for watching films)
        }
    }
    private bool filters_asked;

    public OpenSite open (Site site, WebKit.WebView? related = null) {
        foreach (var o in open_sites) if (related == null && same_page (o.site.url, site.url)) { bring (o); return o; }
        if (!filters_asked) { filters_asked = true; if (online.settings ().block_trackers) filters.update (false); }
        var ucm = new WebKit.UserContentManager ();
        filters.follow (ucm);
        // couch.js draws the ring: the page's own round the same thing would be a second one
        ucm.add_style_sheet (new WebKit.UserStyleSheet (":focus { outline: none !important; }", WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserStyleLevel.USER, null, null));
        ucm.add_script (new WebKit.UserScript.for_world (script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.END, WORLD, null, null));
        ucm.register_script_message_handler ("couch", WORLD);
        var o = new OpenSite ();
        o.site = site;
        if (related != null) o.view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "related-view", related, "user-content-manager", ucm);
        else o.view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", session, "user-content-manager", ucm, "settings", settings);
        ucm.script_message_received.connect ((v) => { if (current == o) typing = v.is_boolean () && v.to_boolean (); });
        follow (o);
        open_sites.insert (0, o);
        stack.add_child (o.view);
        bring (o);
        if (related == null) o.view.load_uri (site.url);
        sites_changed ();
        return o;
    }

    public void bring (OpenSite o) {
        current = o;
        typing = false;
        stack.visible_child = o.view;
        o.view.zoom_level = page_size * Look.factor;
        show_progress ();
        say_where (o);
        o.view.grab_focus ();
        Idle.add (() => { if (current == o) o.view.grab_focus (); return Source.REMOVE; });
    }

    public void close_site (OpenSite o) {
        open_sites.remove (o);
        if (current == o) current = null;
        stack.remove (o.view);
        // its handlers hold it and it holds them, so it's ended by hand: its page, and any sound, stop now
        Idle.add (() => { run_dispose (o.view); return Source.REMOVE; });
        sites_changed ();
    }

    /// The person goes back to the wall; the site stays as it is, its film stopped.
    public async void leave () {
        var o = current;
        current = null;
        typing = false;
        if (o != null) {
            run.begin (o, "couch.hush (false)");
            try { o.shot = yield o.view.get_snapshot (WebKit.SnapshotRegion.VISIBLE, WebKit.SnapshotOptions.NONE); } catch (Error e) { }
        }
        left ();
    }

    /// A film or a song begins: every site is quiet.
    public void hush () { foreach (var o in open_sites) run.begin (o, "couch.hush (true)"); }

    public void sized () { if (current != null) current.view.zoom_level = page_size * Look.factor; }

    // ── a page's own doings ──

    private void follow (OpenSite o) {
        var view = o.view;
        view.notify["estimated-load-progress"].connect (show_progress);
        view.notify["is-loading"].connect (show_progress);
        view.load_changed.connect ((e) => {
            if (e == WebKit.LoadEvent.COMMITTED) {
                typing = false;
                if (current == o) say_where (o);
            } else if (e == WebKit.LoadEvent.FINISHED) {
                run.begin (o, "couch.accent (%s)".printf (quoted (accent)));
                picture.begin (o);
            }
        });
        view.load_failed.connect ((e, uri, err) => {
            if (err.matches (WebKit.NetworkError.quark (), WebKit.NetworkError.CANCELLED) || err.matches (WebKit.PolicyError.quark (), WebKit.PolicyError.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE)) return true;
            show_problem (o, uri, "%s didn't open".printf (site_host (uri)), "%s. Check the network, then choose Load again in the options.".printf (err.message));
            return true;
        });
        view.load_failed_with_tls_errors.connect ((uri, cert, flags) => {
            show_problem (o, uri, "This connection isn't private",
                "%s couldn't prove who it is, so someone could be reading or changing what you send and receive. Theater Mode didn't open it.".printf (site_host (uri)));
            return true;
        });
        view.web_process_terminated.connect ((why) => {
            string detail;
            var at = view.uri ?? o.site.url;
            if (Online.Playback.crashed (settings, why, at, out detail)) view.load_uri (at);
            else show_problem (o, at, "This page stopped working", detail != "" ? detail : "Choose Load again in the options.");
        });
        view.decide_policy.connect ((d, type) => {
            if (type == WebKit.PolicyDecisionType.RESPONSE) {
                var r = (WebKit.ResponsePolicyDecision) d;
                if (!r.is_mime_type_supported () && r.is_main_frame_main_resource ()) { d.ignore (); notice ("This is a file, not a page. Open it in Crimson Online to download it."); return true; }
                return false;
            }
            var uri = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ().get_request ().get_uri ();
            var scheme = Uri.parse_scheme (uri) ?? "";
            if (scheme in new string[] { "https", "http", "about", "blob", "data" }) return false;
            d.ignore ();                // mailto:, other programs' links
            return true;
        });
        // a site can't use the camera, the microphone, the place or notifications from here
        view.permission_request.connect ((r) => { r.deny (); return true; });
        view.authenticate.connect ((r) => {
            r.cancel ();
            notice ("%s asks for a password in a way Theater Mode can't show. Open it in Crimson Online.".printf (r.get_host ()));
            return true;
        });
        view.run_file_chooser.connect ((r) => { r.cancel (); notice ("Files can't be sent from Theater Mode. Open this page in Crimson Online."); return true; });
        view.script_dialog.connect ((d) => dialog (o, d));
        // the window fills the screen already
        view.enter_fullscreen.connect (() => true);
        view.leave_fullscreen.connect (() => true);
        view.close.connect (() => { bool here = current == o; close_site (o); if (here) left (); });
        view.context_menu.connect (() => true);
        // (not connect (): Vala would hand WebKit a reference of its own to the new view, which nobody gives back)
        Signal.connect (view, "create", (Callback) popup, this);
    }

    /// target=_blank and window.open: a site of its own, over this one.
    private static unowned Gtk.Widget? popup (WebKit.WebView view, WebKit.NavigationAction action, Couch self) {
        // only for what the person pressed, as pages open advertisements by themselves
        if (!action.is_user_gesture ()) return null;
        var uri = action.get_request ().get_uri ();
        var o = self.open (new Site (site_host (uri) != "" ? site_host (uri) : "New page", uri), view);
        return o.view;
    }

    private bool dialog (OpenSite o, WebKit.ScriptDialog d) {
        if (current != o || d.get_dialog_type () == WebKit.ScriptDialogType.PROMPT) return current != o;
        d.ref ();
        bool answered = false;
        var options = new GenericArray<Option> ();
        bool asks = d.get_dialog_type () != WebKit.ScriptDialogType.ALERT;
        unowned var dialog = d;
        options.add (new Option ("OK", () => { answered = true; if (asks) dialog.confirm_set_confirmed (true); dialog.close (); dialog.unref (); }));
        if (asks) options.add (new Option ("Cancel", () => { answered = true; dialog.confirm_set_confirmed (false); dialog.close (); dialog.unref (); }));
        ask_options (o.host + " says", d.get_dialog_type () == WebKit.ScriptDialogType.BEFORE_UNLOAD_CONFIRM ? "Leave this page? What you've typed on it may be lost." : d.get_message (), options, 0);
        dismissed = () => { if (!answered) { answered = true; if (asks) dialog.confirm_set_confirmed (false); dialog.close (); dialog.unref (); } };
        return true;
    }
    private Done? dismissed;
    /// The list a page asked for went away without an answer.
    public void options_gone () { if (dismissed != null) { Done d = (owned) dismissed; dismissed = null; Idle.add (() => { d (); return Source.REMOVE; }); } }

    private void show_problem (OpenSite o, string uri, string title, string words) {
        o.view.load_alternate_html ("""<!DOCTYPE html><meta charset="utf-8"><title>%s</title><style>
            body { background: #131316; color: #fff; font: 22px "Noto Sans", sans-serif; display: grid; place-content: center; min-height: 100vh; margin: 0; }
            main { max-width: 34em; padding: 2em; } h1 { font-size: 1.6em; } p { color: #B4B6BB; line-height: 1.5; }</style>
            <main><h1>%s</h1><p>%s</p></main>""".printf (Markup.escape_text (title), Markup.escape_text (title), Markup.escape_text (words)), uri, null);
    }

    private void show_progress () {
        progress.visible = current != null && current.view.is_loading;
        if (current != null) progress.fraction = current.view.estimated_load_progress;
    }

    /// Which site this is, for a moment as it's arrived at: there's no address bar to show it.
    private void say_where (OpenSite o) {
        var uri = o.view.uri ?? o.site.url;
        where.label = o.host + (uri.has_prefix ("http://") ? "   Not encrypted" : "");
        where.visible = o.host != "";
        if (where_hide != 0) Source.remove (where_hide);
        where_hide = Timeout.add (4000, () => { where_hide = 0; where.visible = false; return Source.REMOVE; });
    }

    // ── the page's script ──

    public static string quoted (string text) {
        var n = new Json.Node (Json.NodeType.VALUE);
        n.set_string (text);
        return Json.to_string (n, false);
    }

    /// Calls couch.js in a page; the object it answers with, or null.
    public async Json.Object? run (OpenSite o, string js) {
        try {
            var v = yield o.view.evaluate_javascript ("window.couch ? %s : null".printf (js), -1, WORLD, null);
            if (v == null || !v.is_string ()) return null;
            var n = Json.from_string (v.to_string ());
            return n != null && n.get_node_type () == Json.NodeType.OBJECT ? n.get_object () : null;
        } catch (Error e) { return null; }
    }

    /// Whether the page has a real keyboard's keys: someone clicked into a box and is typing.
    public bool has_keys { get { return current != null && typing; } }

    public void act (Action a) {
        var o = current;
        if (o == null) return;
        switch (a) {
        case Action.UP: arrow.begin (o, "up"); break;
        case Action.DOWN: arrow.begin (o, "down"); break;
        case Action.LEFT: arrow.begin (o, "left"); break;
        case Action.RIGHT: arrow.begin (o, "right"); break;
        case Action.OK: press.begin (o); break;
        case Action.PLAY: run.begin (o, "couch.playPause ()"); break;
        case Action.PREVIOUS: run.begin (o, "couch.skip (-10)"); break;
        case Action.NEXT: run.begin (o, "couch.skip (10)"); break;
        case Action.BACK:
            // out of a film first, then back a page, then to the wall
            back.begin (o);
            break;
        case Action.HOME: leave.begin (); break;
        case Action.OPTIONS: options (o); break;
        case Action.SEARCH: address (); break;
        default: break;
        }
    }

    private async void arrow (OpenSite o, string way) {
        if (way == "left" || way == "right") {
            var w = yield run (o, "couch.watching ()");
            if (w != null && w.get_boolean_member_with_default ("watching", false)) { run.begin (o, way == "left" ? "couch.skip (-10)" : "couch.skip (10)"); return; }
        }
        run.begin (o, "couch.move (%s)".printf (quoted (way)));
    }

    private async void back (OpenSite o) {
        bool full = false;
        try {
            var v = yield o.view.evaluate_javascript ("document.fullscreenElement ? (document.exitFullscreen (), true) : false", -1, WORLD, null);
            full = v != null && v.is_boolean () && v.to_boolean ();
        } catch (Error e) { }
        if (full || current != o) return;
        if (o.view.can_go_back ()) o.view.go_back (); else leave.begin ();
    }

    private async void press (OpenSite o) {
        var w = yield run (o, "couch.watching ()");
        if (w != null && w.get_boolean_member_with_default ("watching", false)) { run.begin (o, "couch.playPause ()"); return; }
        var r = yield run (o, "couch.press ()");
        if (r == null || current != o) return;
        switch (r.get_string_member_with_default ("kind", "")) {
        case "text":
            bool secret = r.get_boolean_member_with_default ("secret", false);
            var name = r.get_string_member_with_default ("name", "");
            // the site's address as well, since a page can say it's anyone
            string prompt = "Typing on " + o.host;
            if (secret) prompt = "Password for " + o.host; else if (name != "") prompt = name + ", on " + o.host;
            var box = new TypedBox ((t) => { if (t != null) run.begin (o, "couch.fill (%s, true)".printf (quoted (t))); });
            ask_text (prompt, r.get_string_member_with_default ("text", ""), secret, false, "Enter", box);
            break;
        case "select":
            var options = new GenericArray<Option> ();
            int at = (int) r.get_int_member_with_default ("at", 0);
            var labels = r.get_array_member ("options");
            for (uint i = 0; i < uint.min (labels.get_length (), 500); i++) {
                uint n = i;
                options.add (new Option (labels.get_string_element (i), () => run.begin (o, "couch.choose (%u)".printf (n)), "", i == at));
            }
            ask_options (r.get_string_member_with_default ("name", "") != "" ? r.get_string_member ("name") : "Choose one", null, options, at);
            break;
        case "frame":
            var url = r.get_string_member_with_default ("url", "");
            if (web_address (url)) open (new Site (site_host (url), url));
            break;
        }
    }

    public void point (double dx, double dy) { if (current != null) run.begin (current, "couch.point (%d, %d)".printf ((int) dx, (int) dy)); }
    public void scroll (double dy) { if (current != null) run.begin (current, "couch.scroll (%d)".printf ((int) dy)); }

    public void address () {
        ask_text ("Go to", "", false, true, "Go", new TypedBox ((t) => {
            if (t == null) return;
            var url = Online.url_from_input (t, online.search_template ());
            if (url != null && web_address (url)) open (new Site (site_host (url), url));
        }));
    }

    public signal void wall_toggled (Site site);
    public signal bool on_wall (string url);

    private void options (OpenSite o) {
        var uri = o.view.uri ?? o.site.url;
        var list = new GenericArray<Option> ();
        list.add (new Option ("Back to the wall", () => leave.begin (), "It stays open"));
        if (o.view.can_go_forward ()) list.add (new Option ("Forward", () => o.view.go_forward ()));
        list.add (new Option ("Go to an address", address));
        if (web_address (uri)) {
            bool there = on_wall (uri);
            list.add (new Option (there ? "Take off the wall" : "Add to the wall", () => {
                wall_toggled (new Site (o.name, uri));
                notice (there ? "%s is off the wall.".printf (o.name) : "%s is on the wall.".printf (o.name));
            }));
        }
        list.add (new Option ("Text and picture size", () => sizes (o), "%d%%".printf ((int) (page_size * 100))));
        list.add (new Option ("Load again", () => o.view.reload ()));
        list.add (new Option ("Open in Crimson Online", () => {
            try { new Subprocess (SubprocessFlags.NONE, "redstar-online", uri); } catch (Error e) { notice ("Crimson Online isn't installed."); }
        }));
        list.add (new Option ("Close this site", () => { close_site (o); left (); }));
        ask_options (o.name, o.host + (uri.has_prefix ("https:") ? ", encrypted" : ", not encrypted"), list, 0);
    }

    public signal void size_chosen (double size);
    private void sizes (OpenSite o) {
        var list = new GenericArray<Option> ();
        int at = 0;
        foreach (var s in Choices.PAGE_SIZES) {
            bool on = (s - page_size).abs () < 0.01;
            if (on) at = (int) list.length;
            double size = s;
            list.add (new Option ("%d%%".printf ((int) (s * 100)), () => { page_size = size; sized (); size_chosen (size); }, "", on));
        }
        ask_options ("Text and picture size", null, list, at);
    }

    // ── the sites' pictures ──

    private GenericSet<WebKit.Download> own_downloads = new GenericSet<WebKit.Download> (direct_hash, direct_equal);

    public static string picture_file (string host) {
        return Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "theater", "keys", Checksum.compute_for_string (ChecksumType.MD5, host) + ".png");
    }

    /// Keeps the picture a site gives for a phone's home screen, for its key: only a site on the wall's, once.
    private async void picture (OpenSite o) {
        var uri = o.view.uri;
        if (uri == null || !on_wall_host (site_host (uri))) return;
        var file = picture_file (site_host (uri));
        if (FileUtils.test (file, FileTest.EXISTS)) return;
        var r = yield run (o, "couch.picture ()");
        if (r == null || r.get_null_member ("url")) return;
        var from = r.get_string_member_with_default ("url", "");
        if (!from.has_prefix ("https://")) return;
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        var part = file + ".part";
        FileUtils.unlink (part);
        var d = o.view.download_uri (from);
        own_downloads.add (d);
        d.allow_overwrite = true;
        bool failed = false;
        d.decide_destination.connect ((n) => { d.set_destination (part); return true; });
        d.received_data.connect (() => { if (d.get_received_data_length () > 1024 * 1024) d.cancel (); });
        d.failed.connect ((e) => { failed = true; });
        d.finished.connect (() => {
            own_downloads.remove (d);
            if (!failed && is_png (part) && FileUtils.rename (part, file) == 0) pictured (site_host (uri));
            else FileUtils.unlink (part);
        });
    }
    public signal bool on_wall_host (string host);

    private static bool is_png (string file) {
        try {
            var s = File.new_for_path (file).read ();
            var b = s.read_bytes (8);
            uint8[] mark = { 0x89, 'P', 'N', 'G', 13, 10, 26, 10 };
            return b.compare (new Bytes (mark)) == 0;
        } catch (Error e) { return false; }
    }
}

/// A Typed that can go through a signal.
public class TypedBox : Object {
    private Typed then;
    public TypedBox (owned Typed then) { this.then = (owned) then; }
    public void call (string? t) { then (t); }
}

private unowned uint8[] resources_lookup_data_quiet (string path) {
    try { return resources_lookup_data (path, ResourceLookupFlags.NONE).get_data (); }
    catch (Error e) { error ("theater: %s", e.message); }
}

}
