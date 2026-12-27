// SPDX-License-Identifier: GPL-3.0-or-later
// The web from the couch, after Jolicloud's desktop: sites are keys on a wall, each opens over the whole screen with no
// browser round it, and stays open at the top of the wall while the person does something else. data/couch.js goes
// round a page with the arrows. WebKitGTK shows the pages; Crimson Online's ad blocker and settings (browser/src) apply
// here too, Cordon with them (cordon.vala), but cookies and sign-ins are Theater Mode's own, apart from the desk's, and no history is kept.
namespace Theater {

[CCode (cname = "g_object_run_dispose")]
private extern void run_dispose (Object o);

/// A site that's open.
public class OpenSite : Object {
    public WebKit.WebView view;
    public Site site;
    internal Online.Tab? tab;           // to Cordon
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
    public signal void ask_text (Asked asked);
    public signal void address_wanted (TypedBox then);
    public signal void notice (string words);
    public signal void sites_changed ();
    /// A page on the wall says where its own pictures are, for its key.
    public signal void pictured (string host, string[] urls);

    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.ProgressBar progress = new Gtk.ProgressBar ();
    private Gtk.Label where = new Gtk.Label ("");
    private uint where_hide;
    private WebKit.NetworkSession session;
    private WebKit.Settings settings;
    private Online.Filters filters;
    private Cordon? cordon;
    private bool cordon_wanted;
    private string cache;
    private string script;
    /// The page's own focus is in a box, where a real keyboard's letters go.
    public bool in_box { get; private set; }
    /// A list or the keyboard is over the page.
    public bool covered;
    private string early = "";          // typed on a real keyboard before ours is up
    private bool raising;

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
        cache = Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "theater");
        DirUtils.create_with_parents (cache, 0700);
        if (sample) session = new WebKit.NetworkSession.ephemeral ();
        else {
            session = new WebKit.NetworkSession (Path.build_filename (Environment.get_user_data_dir (), "redstaros", "theater"), cache);
            session.get_cookie_manager ().set_accept_policy (WebKit.CookieAcceptPolicy.NO_THIRD_PARTY);
        }
        session.set_itp_enabled (true);
        // nothing is saved from the couch: a file there is for the desk
        session.download_started.connect ((d) => {
            d.cancel ();
            notice ("Theater Mode doesn't save files. Open this page in Crimson Online to download it.");
        });
        settings = new WebKit.Settings ();
        settings.enable_smooth_scrolling = true;
        settings.media_playback_requires_user_gesture = false;
        Online.Playback.begin (settings);
        filters = new Online.Filters (cache);
        // (both are only got ready, and ask for their lists, when a first site is opened, not for watching films)
        cordon_wanted = !sample && Cordon.wanted (online);
        if (!sample && !cordon_wanted) filters.apply (online.settings ().block_trackers, online.settings ().allow_sites, null);
    }
    private bool blocker_asked;

    private void start_blocker () {
        if (blocker_asked) return;
        blocker_asked = true;
        if (cordon_wanted) cordon = Cordon.begin (online, filters, session, cache);
        if (cordon != null) {
            cordon.app.extensions.changed.connect (() => { if (!cordon.blocks) use_filters (); });
            cordon.app.unwanted.connect ((t) => { foreach (var o in open_sites) if (o.tab == t) { bool here = current == o; close_site (o); if (here) left (); return; } });
            cordon.app.refused.connect ((t) => {
                foreach (var o in open_sites) if (o.tab == t) show_problem (o, o.view.uri ?? o.site.url, "Cordon didn't open this page",
                    "It's on a list of advertising, tracking or harmful sites. If you trust it, choose Open in Crimson Online in the options, where it can be let through.");
            });
        } else if (cordon_wanted) use_filters (); else if (online.settings ().block_trackers) filters.update (false);
    }

    /// WebKit's own blocker, when Cordon can't start or keeps crashing.
    private void use_filters () {
        if (!cordon_wanted) return;
        cordon_wanted = false;
        filters.apply (true, online.settings ().allow_sites, null);
        filters.update (false);
    }

    public OpenSite open (Site site, WebKit.WebView? related = null) {
        foreach (var o in open_sites) if (related == null && same_page (o.site.url, site.url)) { bring (o); return o; }
        start_blocker ();
        var seat = cordon != null ? cordon.seat () : null;
        var ucm = seat != null ? seat.seat.ucm : new WebKit.UserContentManager ();
        filters.follow (ucm);
        // couch.js draws the ring: the page's own round the same thing would be a second one
        var ring = new WebKit.UserStyleSheet (":focus { outline: none !important; }", WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserStyleLevel.USER, null, null);
        var rounds = new WebKit.UserScript.for_world (script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.END, WORLD, null, null);
        if (seat != null) {             // Cordon's go in with these, and again whenever its own change
            seat.seat.sheets.add (ring);
            seat.seat.scripts.add (rounds);
            cordon.app.extensions.settle (seat.seat, false);
        } else { ucm.add_style_sheet (ring); ucm.add_script (rounds); }
        ucm.register_script_message_handler ("couch", WORLD);
        var o = new OpenSite ();
        o.site = site;
        // a site that was opened may be heard: WebKit's own rule plays silent films but refuses a song that isn't
        // begun in the very moment of a press, and most sites fetch theirs first
        var policies = (WebKit.WebsitePolicies) Object.new (typeof (WebKit.WebsitePolicies), "autoplay", WebKit.AutoplayPolicy.ALLOW);
        if (related != null) o.view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "related-view", related, "user-content-manager", ucm, "website-policies", policies);
        else o.view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", session, "user-content-manager", ucm, "settings", settings, "website-policies", policies);
        ucm.script_message_received.connect ((v) => {
            if (v.is_string () && v.to_string () == "type") {
                if (current == o && !covered) raise.begin (o, false);
            } else if (v.is_string ()) {        // the page is there, though its pictures may still be coming
                run.begin (o, "couch.accent (%s)".printf (quoted (accent)));
                run.begin (o, "couch.cursor (%s)".printf (cursor.to_string ()));
            } else if (current == o) in_box = v.is_boolean () && v.to_boolean ();
        });
        if (seat != null) { o.tab = seat; cordon.opened (seat, o.view); }
        follow (o);
        open_sites.insert (0, o);
        stack.add_child (o.view);
        bring (o);
        if (related == null) o.view.load_uri (site.url);
        sites_changed ();
        return o;
    }

    public void bring (OpenSite o) {
        let_go ();
        current = o;
        if (cordon != null) cordon.front (o.tab);
        in_box = false;
        stack.visible_child = o.view;
        o.view.zoom_level = page_size * Look.factor;
        show_progress ();
        say_where (o);
        show_cursor ();
        o.view.grab_focus ();
        Idle.add (() => { if (current == o) o.view.grab_focus (); return Source.REMOVE; });
    }

    public void close_site (OpenSite o) {
        open_sites.remove (o);
        if (o.tab != null) cordon.closed (o.tab);
        if (current == o) current = null;
        stack.remove (o.view);
        // its handlers hold it and it holds them, so it's ended by hand: its page, and any sound, stop now
        Idle.add (() => { run_dispose (o.view); return Source.REMOVE; });
        sites_changed ();
    }

    /// The person goes back to the wall; the site stays as it is, its film stopped.
    public async void leave () {
        var o = current;
        let_go ();
        current = null;
        in_box = false;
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
                in_box = false;
                if (current == o) say_where (o);
            } else if (e == WebKit.LoadEvent.FINISHED) {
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
            if (scheme in new string[] { "https", "http", "about", "blob", "data" }) {
                if (o.tab != null && type == WebKit.PolicyDecisionType.NAVIGATION_ACTION) o.tab.seat.going = uri.split ("#")[0];
                return false;
            }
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

    public void act (Action a) {
        var o = current;
        if (o == null) return;
        switch (a) {
        case Action.UP: case Action.DOWN: case Action.LEFT: case Action.RIGHT:
            if (cursor) step (a, 60);           // a gamepad's pad, which repeats by itself
            else arrow.begin (o, a == Action.UP ? "up" : a == Action.DOWN ? "down" : a == Action.LEFT ? "left" : "right");
            break;
        case Action.OK: press.begin (o); break;
        case Action.PLAY: run.begin (o, "couch.playPause ()"); break;
        case Action.PREVIOUS: run.begin (o, "couch.skip (-10)"); break;
        case Action.NEXT: run.begin (o, "couch.skip (10)"); break;
        case Action.BACK:
            // out of a film first, then back a page, then to the wall
            back.begin (o);
            break;
        case Action.HOME: leave.begin (); break;
        case Action.OPTIONS: options.begin (o); break;
        case Action.SEARCH: address (); break;
        default: break;
        }
    }

    // ── the cursor ──

    /// The arrows move a cursor, rather than go from link to link.
    public bool cursor = true;
    public signal void steer_chosen (bool cursor);
    private Action[] held = {};
    private bool skips;                 // left and right go through the film that fills the page
    private uint steering;
    private int64 held_since;
    private double owed_x;              // not sent yet: the page is still busy with the last
    private double owed_y;
    private bool sending;

    public void show_cursor () { if (current != null) run.begin (current, "couch.cursor (%s)".printf (cursor.to_string ())); }

    /// An arrow of a keyboard or a remote went down or came up.
    public void hold (Action a, bool down) {
        if (a == Action.NONE) return;
        if (!down) {
            Action[] still = {};
            foreach (var h in held) if (h != a) still += h;
            held = still;
            return;
        }
        if (current == null || a in held) return;       // (a keyboard repeats what's held)
        if (held.length == 0) held_since = 0;
        held += a;
        step (a, 14);
        if (steering == 0) steering = add_tick_callback (steer);
    }
    public void let_go () { held = {}; owed_x = owed_y = 0; }

    /// Slowly at first, so a tap lands on a word, then across the screen in about a second.
    private bool steer (Gtk.Widget w, Gdk.FrameClock clock) {
        if (held.length == 0 || current == null) { steering = 0; return Source.REMOVE; }
        int64 now = clock.get_frame_time ();
        if (held_since == 0) { held_since = steered = now; return Source.CONTINUE; }
        double t = (now - held_since) / 1000000.0, frame = double.min (0.1, (now - steered) / 1000000.0);
        steered = now;
        if (t < 0.12) return Source.CONTINUE;           // a tap is one step
        double ramp = double.min (1, t / 0.9);
        foreach (var a in held) if (!(skips && (a == Action.LEFT || a == Action.RIGHT))) move_by (a, (240 + 1360 * ramp * ramp) * frame);
        return Source.CONTINUE;
    }
    private int64 steered;

    /// One press of an arrow; over a film that fills the page, left and right go through it instead.
    private void step (Action a, double far) {
        var o = current;
        if (a == Action.UP || a == Action.DOWN) { move_by (a, far); return; }
        run.begin (o, "couch.watching ()", (obj, res) => {
            var r = run.end (res);
            if (current != o) return;
            skips = r != null && r.get_boolean_member_with_default ("watching", false);
            if (skips) run.begin (o, a == Action.LEFT ? "couch.skip (-10)" : "couch.skip (10)"); else move_by (a, far);
        });
    }

    /// In units of the screen, whatever size the page is shown at.
    private void move_by (Action a, double far) {
        point (a == Action.LEFT ? -far : a == Action.RIGHT ? far : 0, a == Action.UP ? -far : a == Action.DOWN ? far : 0);
    }

    public void point (double dx, double dy) {
        if (current == null) return;
        double k = Look.factor / current.view.zoom_level;
        owed_x += dx * k;
        owed_y += dy * k;
        if (!sending) send.begin (current);
    }
    private async void send (OpenSite o) {
        sending = true;
        while (current == o && (owed_x != 0 || owed_y != 0)) {
            var js = "couch.point (%d, %d)".printf ((int) Math.round (owed_x * 100), (int) Math.round (owed_y * 100));
            owed_x = owed_y = 0;
            yield run (o, js);
        }
        sending = false;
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
        case "pressed":
            // a film it began fills the screen; it can take a moment to begin
            for (int i = 0; i < 8 && current == o && !covered; i++) {
                Timeout.add (250, press.callback);
                yield;
                r = yield run (o, "couch.fillScreen (false)");
                if (r != null && r.get_boolean_member_with_default ("filled", false)) break;
            }
            break;
        case "text":
            type_in (o, r);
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

    // ── typing ──

    /// A real keyboard's letter, for the box the page's focus is in. The first brings the on-screen keyboard up, so
    /// typing is the same whichever is used.
    public void write (string letter) {
        early += letter;
        if (current != null) raise.begin (current, true);
    }

    /// The keyboard for a box that was clicked, or that the page put its focus in when something was pressed.
    private async void raise (OpenSite o, bool focused) {
        if (raising) return;
        raising = true;
        var r = yield run (o, "couch.box (%s)".printf (focused.to_string ()));
        raising = false;
        if (r != null && current == o && !covered) type_in (o, r);
        early = "";
    }

    private void type_in (OpenSite o, Json.Object r) {
        bool secret = r.get_boolean_member_with_default ("secret", false), next = r.get_boolean_member_with_default ("next", false);
        var name = r.get_string_member_with_default ("name", "");
        // the site's address as well, since a page can say it's anyone
        string prompt = "Typing on " + o.host;
        if (secret) prompt = "Password for " + o.host; else if (name != "") prompt = name + ", on " + o.host;
        bool many = r.get_boolean_member_with_default ("many", false);
        var a = new Asked (prompt, next ? "Next" : many ? "Done" : "Enter", (t) => { if (t != null) fill.begin (o, t, next); });
        a.start = r.get_string_member_with_default ("text", "");
        a.hint = r.get_string_member_with_default ("hint", "");
        a.secret = secret;
        a.many = r.get_boolean_member_with_default ("lines", false);
        var keys = r.get_string_member_with_default ("keys", "");
        a.kind = keys == "address" ? Kind.ADDRESS : keys == "email" ? Kind.EMAIL : keys == "number" ? Kind.NUMBER : Kind.WORDS;
        a.early = early;
        ask_text (a);
    }

    private async void fill (OpenSite o, string text, bool next) {
        var r = yield run (o, "couch.fill (%s, %s)".printf (quoted (text), (!next).to_string ()));
        if (r == null || current != o) return;
        if (!r.get_boolean_member_with_default ("taken", true)) { notice ("The page didn't take that. Press the box to try again."); return; }
        if (!next || covered) return;
        r = yield run (o, "couch.after ()");
        if (r != null && current == o && !covered) type_in (o, r);
    }

    public void scroll (double dy) { if (current != null) run.begin (current, "couch.scroll (%d)".printf ((int) dy)); }

    public void address () {
        address_wanted (new TypedBox ((t) => {
            if (t == null) return;
            var url = Online.url_from_input (t, online.search_template ());
            if (url != null && web_address (url)) open (new Site (site_host (url), url));
        }));
    }

    public signal void wall_toggled (Site site);
    public signal bool on_wall (string url);

    private async void options (OpenSite o) {
        var f = yield run (o, "couch.watching ()");
        if (current != o || covered) return;
        bool has_film = f != null && f.get_boolean_member_with_default ("waiting", false);
        var uri = o.view.uri ?? o.site.url;
        var list = new GenericArray<Option> ();
        list.add (new Option ("Back to the wall", () => leave.begin (), "It stays open"));
        if (o.view.can_go_forward ()) list.add (new Option ("Forward", () => o.view.go_forward ()));
        if (has_film) list.add (new Option ("Fill the screen with the video", () => run.begin (o, "couch.fillScreen (true)")));
        list.add (new Option ("Go to an address", address));
        if (web_address (uri)) {
            bool there = on_wall (uri);
            list.add (new Option (there ? "Take off the wall" : "Add to the wall", () => {
                wall_toggled (new Site (o.name, uri));
                notice (there ? "%s is off the wall.".printf (o.name) : "%s is on the wall.".printf (o.name));
            }));
        }
        list.add (new Option (cursor ? "Arrows from link to link" : "Move a cursor", () => steer_chosen (!cursor)));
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

    /// What an open page names itself with, once it has run.
    private async void picture (OpenSite o) {
        var host = site_host (o.view.uri ?? "");
        if (host == "" || !on_wall_host (host)) return;
        var r = yield run (o, "couch.pictures ()");
        if (r == null || !r.has_member ("urls")) return;
        string[] urls = {};
        foreach (var n in r.get_array_member ("urls").get_elements ()) urls += n.get_string ();
        if (urls.length > 0) pictured (host, urls);
    }
    public signal bool on_wall_host (string host);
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
