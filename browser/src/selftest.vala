// SPDX-License-Identifier: GPL-3.0-or-later
// --self-test (browser/test/run-selftest.sh): the real browser put through its paces on pages of its own, with no
// network but its own server on this computer. REDSTAR_SELFTEST_SHOT=FILE draws the window to FILE, for CI to show.
namespace Online {

private class SelfTest : Object {
    private App app;
    private string dir;
    private int failed = 0;
    private string? wanted;
    private bool came;
    private SourceFunc? resume;
    private string step = "starting";

    public SelfTest (App app) {
        this.app = app;
        app.happened.connect ((what) => {
            if (what != wanted) return;
            wanted = null;
            came = true;
            if (resume != null) Idle.add ((owned) resume);
        });
    }

    private void check (bool ok, string what) {
        print ("%s %s\n", ok ? "PASS" : "FAIL", what);
        stdout.flush ();
        step = what;
        if (!ok) failed++;
    }

    /// Say what's coming before doing what brings it, then wait for it.
    private void expect (string what) { wanted = what; came = false; }
    private async void arrived () {
        if (came) return;
        resume = arrived.callback;
        yield;
        resume = null;
    }

    private async void pause (uint ms) { Timeout.add (ms, () => { pause.callback (); return Source.REMOVE; }); yield; }

    /// A title can arrive just after the load ends.
    private async bool titled (BrowserWindow w, string title) {
        for (int i = 0; i < 50 && (w.current == null || w.current.view.title != title); i++) yield pause (100);
        return w.current != null && w.current.view.title == title;
    }

    private async string ask (Tab t, string script) {
        try { return (yield t.view.evaluate_javascript (script, -1, null, null)).to_string (); }
        catch (Error e) { return e.message; }
    }

    private string uri (string name) { return File.new_for_path (Path.build_filename (dir, name)).get_uri (); }

    private string saved () {
        string text = "";
        try { FileUtils.get_contents (app.store.path (), out text); } catch (Error e) { }
        return text;
    }

    private void write_pages () throws Error {
        dir = DirUtils.make_tmp ("online-selftest-XXXXXX");
        FileUtils.set_contents (Path.build_filename (dir, "a.html"), "<!doctype html><title>Page A</title><div class=ad-box>advert</div>"
            + "<img id=blocked src=adimg.png><img id=ok src=ok.png><p>a needle in a haystack</p>"
            + "<a id=popup href=b.html target=_blank>B in a new tab</a>");
        FileUtils.set_contents (Path.build_filename (dir, "b.html"), "<!doctype html><title>Page B</title><p>second page</p>");
        var png = Base64.decode ("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==");
        FileUtils.set_data (Path.build_filename (dir, "adimg.png"), png);
        FileUtils.set_data (Path.build_filename (dir, "ok.png"), png);
        FileUtils.set_data (Path.build_filename (dir, "file.bin"), { 1, 2, 3, 32, 110, 111, 116, 32, 97, 32, 112, 97, 103, 101 });
    }

    private void ready () { app.happened ("filters"); }

    public async void run () {
        app.hold ();
        // GLib's timer, not a step's: a page that never loads ends the test too
        Timeout.add_seconds (90, () => {
            print ("FAIL timed out after: %s\n%d failed\n", step, failed + 1);
            stdout.flush ();
            Posix._exit (1);
            return Source.REMOVE;
        });
        try { write_pages (); yield steps (); }
        catch (Error e) { check (false, e.message); }
        print ("%d failed\n", failed);
        stdout.flush ();
        app.exit_status = failed > 0 ? 1 : 0;
        app.release ();
        app.act_quit ();
    }

    private async void steps () throws Error {
        expect ("filters");
        app.filters.use_only ("! self-test\n##.ad-box\n/adimg.png\n");
        app.filters.apply (true, null, ready);
        yield arrived ();
        check (true, "the blocker's rules compile in WebKit");

        var w = app.open_window (false);
        expect ("loaded");
        w.add_tab (uri ("a.html"), true);
        w.present ();
        yield arrived ();
        check (yield titled (w, "Page A"), "the page loads with its title");
        var seen = (yield ask (w.current, "getComputedStyle(document.querySelector('.ad-box')).display+'|'"
            + "+document.getElementById('blocked').naturalWidth+'|'+document.getElementById('ok').naturalWidth")).split ("|");
        check (seen.length == 3, "the test page's script ran");
        if (seen.length == 3) {
            check (seen[0] == "none", "an element-hiding rule hides the ad box");
            check (seen[1] == "0", "a network rule blocks the ad image");
            check (seen[2] != "0", "other images still load");
        }
        check (!w.lookup_action ("back").enabled, "Back is off with nowhere to go");

        expect ("loaded");
        w.address.text = uri ("b.html");
        w.address.activate ();
        yield arrived ();
        check (yield titled (w, "Page B"), "typing an address opens it");
        check (w.title.contains ("Page B"), "the window title follows the page");
        check (w.lookup_action ("back").enabled, "and Back is on");
        expect ("loaded");
        w.activate_action ("back", null);
        yield arrived ();
        check (yield titled (w, "Page A"), "Back returns to the previous page");

        w.activate_action ("bookmark", null);
        check (app.store.is_bookmarked (w.current.view.uri), "Ctrl+D bookmarks the page");
        check (saved ().contains ("a.html") && saved ().contains ("\"Bookmarks\""), "the bookmark is saved where the shell reads it");
        check (w.bookmarks.get_first_child () != null, "it appears with the bookmarks");
        app.store.flush ();
        bool visited = false;
        var h = app.store.history (5);
        for (int i = 0; i < h.length; i++) if (h[i].url.has_suffix ("b.html")) visited = true;
        check (visited, "visited pages are in the history");

        expect ("found");
        w.activate_action ("find", null);
        w.find_entry.text = "needle";
        yield arrived ();
        check (true, "Find in page finds text");
        w.find_close ();

        expect ("loaded");
        yield ask (w.current, "document.getElementById('popup').click()");
        yield arrived ();
        check (yield titled (w, "Page B"), "the new tab loads the link and comes to the front");
        check (w.tabs.get_n_pages () == 2 && w.rack.visible && !w.tabs.show_tabs, "a target=_blank link opens a new tab");
        yield ask (w.current, "document.body.insertAdjacentHTML('beforeend', '<div class=ad-box>advert</div>')");
        check ((yield ask (w.current, "getComputedStyle(document.querySelector('.ad-box')).display")) == "none", "the blocker works in it too");
        var popup = WeakRef (w.current.view);
        w.activate_action ("close-tab", null);
        check (w.tabs.get_n_pages () == 1, "Ctrl+W closes the tab");
        for (int i = 0; i < 20 && popup.get () != null; i++) yield pause (100);
        check (popup.get () == null, "and its page is let go of");
        expect ("loaded");
        w.activate_action ("reopen-tab", null);
        check (w.tabs.get_n_pages () == 2, "Ctrl+Shift+T brings it back");
        yield arrived ();
        yield titled (w, "Page B");

        w.activate_action ("move-tab-back", null);
        check (w.tabs.get_current_page () == 0 && w.rack.names () == "Page B|Page A", "Ctrl+Shift+Page Up moves the tab up the rack");
        w.activate_action ("move-tab-on", null);
        check (w.rack.names () == "Page A|Page B", "and Ctrl+Shift+Page Down back down");
        w.activate_action ("fold-tabs", null);
        check (w.rack.has_css_class ("folded") && saved ().contains ("\"FoldTabs\":true"), "F4 folds the rack in a wide window, and it's remembered");
        w.activate_action ("fold-tabs", null);
        check (!w.rack.has_css_class ("folded"), "and unfolds it");
        app.activate_action ("tabs-on-top", null);
        check (!w.rack.visible && w.tabs.show_tabs, "the tabs can go across the top instead");
        app.activate_action ("tabs-on-top", null);
        expect ("loaded");
        w.activate_action ("new-tab", null);
        yield arrived ();
        check ((yield ask (w.current, "document.querySelectorAll('.key').length+'|'+document.querySelector('.key .name').textContent")) == "1|Page A",
            "a new tab has the bookmark on a numbered key");
        expect ("loaded");
        w.activate_action ("preset", new Variant.int32 (1));
        yield arrived ();
        check (yield titled (w, "Page A"), "Alt+1 opens it");
        w.activate_action ("close-tab", null);
        w.tabs.set_current_page (1);

        // the tabs saved while the window is open; a private window leaves nothing behind
        var p = app.open_window (true);
        p.add_tab (uri ("ok.png"), true);
        p.present ();
        app.session_save ();
        var tabs = app.store.session ();
        check (tabs.length == 2 && tabs[0].has_suffix ("a.html") && tabs[1].has_suffix ("b.html"),
            "the open tabs are saved while the window is open, private ones left out");
        check (p.session.get_itp_enabled () && p.session.is_ephemeral, "a private window has WebKit's tracking prevention");
        p.permissions.remember ("private.example", "camera", true);
        check (p.permissions.known ("private.example", "camera") == 1, "a private window remembers a permission while it's open");
        check (w.permissions.known ("private.example", "camera") == -1 && !saved ().contains ("private.example"), "and doesn't save it");
        w.permissions.remember ("ordinary.example", "camera", true);
        check (w.permissions.known ("ordinary.example", "camera") == 1 && p.permissions.known ("ordinary.example", "camera") == -1,
            "an ordinary window's answers are saved, and a private one asks for itself");
        check (!p.lookup_action ("block-site").enabled, "a private window can't save a site to the blocker's list");
        var gone = WeakRef (p);
        p.close ();
        p = null;
        for (int i = 0; i < 20 && gone.get () != null; i++) yield pause (100);
        check (gone.get () == null, "a closed private window is let go of, with its session");

        var shot = Environment.get_variable ("REDSTAR_SELFTEST_SHOT");
        if (shot != null && shot != "") {
            yield pause (1500);
            print (Crimson.save_screenshot (w, shot) ? "(drawn to %s)\n" : "(couldn't draw %s)\n", shot);
        }

        expect ("download");
        w.current.view.download_uri (uri ("file.bin"));
        yield arrived ();
        check (FileUtils.test (Path.build_filename (Downloads.folder (), "file.bin"), FileTest.EXISTS), "a download is saved to Downloads");

        expect ("loaded");
        w.activate_action ("reader", null);
        yield arrived ();
        check (w.current.reader, "Reader view shows the article");
        var plain = yield ask (w.current, "(document.querySelector('script')===null)+'|'+document.body.innerText.includes('second page')");
        check (plain == "true|true",
            "it has the page's text and none of its scripts");

        yield extensions (w);

        expect ("pdf");
        var pdf = Path.build_filename (dir, "page.pdf");
        w.current.save_pdf (pdf);
        yield arrived ();
        uint8[] head;
        FileUtils.get_data (pdf, out head);
        check (head.length > 100 && head[0] == '%' && head[1] == 'P' && head[2] == 'D' && head[3] == 'F', "Save as PDF writes a PDF");
    }

    // ── extensions: the two in browser/test/extensions, one that behaves and one that doesn't ──

    private Soup.Server server = new Soup.Server (null);

    /// Two sites on this computer: the same server by two names, so one can be allowed and the other not.
    private uint serve () throws Error {
        server.add_handler (null, (srv, msg, path) => {
            msg.set_status (200, null);
            var h = msg.get_response_headers ();
            h.append ("Access-Control-Allow-Origin", "*");          // it's the browser that has to say no, not the site
            string type = "text/html", body = "<!doctype html><title>Site " + path + "</title><p>words</p><img id=ok src=/ok.png><img id=unwanted src=/unwanted.png>";
            if (path == "/cookie") {
                type = "text/plain";
                body = "cookie:" + (msg.get_request_headers ().get_list ("Cookie") ?? "none");
            } else if (path == "/script.js") { type = "text/javascript"; body = "window.told = 1"; }
            else if (path.has_suffix (".png")) {
                uint8[] png = {};
                try { FileUtils.get_data (Path.build_filename (dir, "ok.png"), out png); } catch (Error e) { }
                msg.set_response ("image/png", Soup.MemoryUse.COPY, png);
                return;
            } else h.append ("Set-Cookie", "login=person; Path=/");
            asked_for += path + "\n";
            msg.set_response (type, Soup.MemoryUse.COPY, body.data);
        });
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
        return server.get_uris ().data.get_port ();
    }
    private string asked_for = "";

    /// Waits for a page's own script to have left something, for up to five seconds.
    private async string left_on (Tab t, string name) {
        for (int i = 0; i < 50; i++) {
            var got = yield ask (t, "document.documentElement.dataset." + name + " || ''");
            if (got != "") return got;
            yield pause (100);
        }
        return "";
    }

    private async void go (Tab t, string address) {
        expect ("loaded");
        t.load (address);
        yield arrived ();
    }

    private async void extensions (BrowserWindow w) throws Error {
        var runner = app.extensions;
        var notes = runner.find ("notes");
        var climber = runner.find ("climber");
        check (notes != null && climber != null && notes.problem == null && climber.problem == null, "the test extensions are found (REDSTAR_ONLINE_EXTENSIONS)");
        if (notes == null || climber == null) return;
        var here = "http://127.0.0.1:%u".printf (serve ()), there = here.replace ("127.0.0.1", "localhost");

        yield go (w.current, here + "/page");
        check ((yield ask (w.current, "typeof browser + document.documentElement.dataset.count")) == "undefinedundefined", "an extension that hasn't been added does nothing");
        expect ("extension-rules");
        runner.add (notes);
        yield arrived ();
        yield go (w.current, here + "/page");
        yield pause (400);
        check ((yield ask (w.current, "'' + document.documentElement.dataset.house")) == "undefined", "added, it's in no page until a site is allowed");
        check ((yield ask (w.current, "document.getElementById('unwanted').naturalWidth + '|' + (document.getElementById('ok').naturalWidth > 0)")) == "0|true", "its blocking rules work");

        runner.allow_site (notes, "127.0.0.1", true);
        yield go (w.current, here + "/page");
        check ((yield left_on (w.current, "count")) == "1", "on an allowed site its script reaches its background and storage");
        check ((yield left_on (w.current, "shared")) == "from the first file", "its files run in order, together");
        check ((yield left_on (w.current, "sender")) == "notes,/page,tab", "its background is told who sent a message");
        check ((yield left_on (w.current, "words")) == "/page was opened 1 times", "its words come from its messages");
        check ((yield left_on (w.current, "failed")) == "undefined:on purpose", "what goes wrong comes back, to a callback too");
        check ((yield ask (w.current, "getComputedStyle(document.body).backgroundColor")) == "rgb(1, 2, 3)", "its style is on the page");
        check (notes.badge == "1", "its button has a badge");
        check ((yield ask (w.current, "[typeof browser, typeof chrome, typeof __crimson, typeof secret, typeof shared, typeof webkit === 'undefined' || !webkit.messageHandlers || !webkit.messageHandlers.crimson_notes].join()"))
            == "undefined,undefined,undefined,undefined,undefined,true", "the page can't see it, its variables or its door");
        var probe = "new Promise(d=>{const u=document.documentElement.dataset.house,o=[];let n=3;const t=(k,g)=>{if(g)o.push(k);if(!--n)d(o.join()||'held')};"
            + "const i=new Image();i.onload=()=>t('picture',1);i.onerror=()=>t('picture',0);i.src=u+'icon.svg';"
            + "fetch(u+'manifest.json').then(r=>t('fetch',r.ok),()=>t('fetch',0));"
            + "const s=document.createElement('script');s.onload=()=>t('script',1);s.onerror=()=>t('script',0);s.src=u+'first.js';document.body.append(s);setTimeout(()=>d(o.join()||'held'),1500)})";
        var probed = yield w.current.view.call_async_javascript_function ("return await " + probe, -1, null, null, null);
        check (probed.to_string () == "held", "or open its files, even knowing their address");
        yield go (w.current, here + "/skipped");
        yield pause (300);
        check ((yield ask (w.current, "'' + document.documentElement.dataset.shared")) == "undefined", "a page its manifest leaves out is left alone");
        yield go (w.current, there + "/page");
        yield pause (300);
        check ((yield ask (w.current, "'' + document.documentElement.dataset.house")) == "undefined", "so is a site that wasn't allowed");

        // the popup: opened by the person, it may use the page in front until that's left
        yield go (w.current, here + "/page");
        yield left_on (w.current, "count");
        expect ("popup");
        w.extensions.button.popup ();
        w.extensions.show_popup (notes);
        yield arrived ();
        string said = "";
        for (int i = 0; i < 50 && !said.has_prefix ("yes"); i++) {
            yield pause (100);
            if (w.extensions.shown_page != null)
                said = (yield w.extensions.shown_page.evaluate_javascript ("document.body.dataset.done+'|'+document.getElementById('out').textContent", -1, null, null)).to_string ();
        }
        check (said == "yes|Site /page! · hello · install", "its popup runs a script in the page, and messages it");
        var closed = WeakRef (w.extensions.shown_page);
        w.extensions.button.popdown ();
        for (int i = 0; i < 20 && closed.get () != null; i++) yield pause (100);
        check (closed.get () == null && notes.pages.length == 1, "the popup is let go of when it closes");

        // a private window has none of it until that's allowed
        var p = app.open_window (true);
        p.present ();
        p.add_tab (here + "/page", true);
        for (int i = 0; i < 50 && p.current.view.title != "Site /page"; i++) yield pause (100);
        yield pause (400);
        check ((yield ask (p.current, "'' + document.documentElement.dataset.house")) == "undefined" && !p.extensions.visible, "a private window has no extensions");
        runner.allow_private (notes, true);
        p.current.view.reload ();
        check ((yield left_on (p.current, "count")) != "", "unless one is allowed there");
        runner.allow_private (notes, false);
        p.close ();
        p = null;

        // one that tries to get out
        runner.add (climber);
        runner.allow_site (climber, "127.0.0.1", true);
        var other = w.add_tab (there + "/page", false);
        for (int i = 0; i < 50 && other.view.title != "Site /page"; i++) yield pause (100);
        asked_for = "";
        yield go (w.current, here + "/climb");
        var o = Json.from_string ((yield left_on (w.current, "climber")) + " ").get_object ();
        string[] got_out = {};
        int tried = 0;
        foreach (var where in new Json.Object[] { o, o.get_object_member ("its background") })
            foreach (var name in where.get_members ()) {
                var n = where.get_member (name);
                if (n.get_value_type () != typeof (string) || name in new string[] { "its own site", "still at home" }) continue;
                tried++;
                if (n.get_string () != "held") got_out += name + " (" + n.get_string () + ")";
            }
        foreach (var g in got_out) printerr ("got out: %s\n", g);
        var back = o.get_object_member ("its background");
        check (tried >= 17 && got_out.length == 0 && back.get_int_member ("tried") > 0, "%d ways out of its walls are all shut".printf (tried));
        check (back.get_string_member ("its own site") == "cookie:none", "it can fetch from its site, without the person's cookies");
        check (back.get_string_member ("still at home") == "crimson-extension:" && !("told" in asked_for), "and can't take itself elsewhere");
        check (notes.shelf ("local").read (null).get_int_member ("count") < 50, "the other extension's data is as it was");
        other.shut ();

        // taken off, it answers nothing more, and what it kept is gone
        var kept = Path.build_filename (Environment.get_user_data_dir (), "redstaros", "online-extensions", "notes", "local.json");
        check (FileUtils.test (kept, FileTest.EXISTS), "what it keeps is in the person's own folder");
        runner.remove (notes);
        runner.remove (climber);
        check (!FileUtils.test (kept, FileTest.EXISTS) && notes.pages.length == 0, "removed, its data goes with it");
        yield go (w.current, here + "/page");
        yield pause (300);
        check ((yield ask (w.current, "'' + document.documentElement.dataset.house")) == "undefined" && !w.extensions.visible, "and it's in no page");
        yield own (w, runner, here);
        yield go (w.current, uri ("b.html"));
    }

    private static string refused (Ext.Runner r, string folder) { try { r.open_own (folder); return ""; } catch (Error e) { return e.message; } }

    /// Developer mode: an extension of the person's own, written here, changed and taken off.
    private async void own (BrowserWindow w, Ext.Runner runner, string here) throws Error {
        var folder = Path.build_filename (dir, "mine");
        DirUtils.create_with_parents (folder, 0700);
        var manifest = Path.build_filename (folder, "manifest.json"), script = Path.build_filename (folder, "a.js");
        var plain = "{\"manifest_version\":3,\"name\":\"Mine\",\"version\":\"1\",\"content_scripts\":[{\"matches\":[\"http://127.0.0.1/*\"],\"js\":[\"a.js\"]}]}";
        FileUtils.set_contents (script, "document.documentElement.dataset.mine = 'first';");
        check (refused (runner, folder) == "Developer mode is off", "with developer mode off, nobody's own extension loads");
        runner.set_developer (true);
        check ("no manifest.json" in refused (runner, folder), "a folder without one says so");
        FileUtils.set_contents (manifest, "{ broken");
        check (refused (runner, folder) != "", "so does a broken one");
        FileUtils.set_contents (manifest, plain);
        var x = runner.open_own (folder);
        check (runner.find (x.id) == null, "looking at one doesn't add it");
        runner.add (x);
        runner.allow_site (x, "127.0.0.1", true);
        yield go (w.current, here + "/page");
        check ((yield left_on (w.current, "mine")) == "first", "the person's own runs, on the site they allowed");
        check (refused (runner, folder) == "Mine is already here", "once each");
        FileUtils.set_contents (script, "document.documentElement.dataset.mine = 'second';");
        runner.reload (x);
        yield go (w.current, here + "/page");
        check ((yield left_on (w.current, "mine")) == "second", "Reload reads the folder again");
        FileUtils.set_contents (manifest, plain.replace ("\"content_scripts\"", "\"permissions\":[\"tabs\"],\"content_scripts\""));
        runner.reload (x);
        check (x.waiting && !x.running, "if it asks for more then, it waits to be agreed to");
        runner.add (x);
        check (x.running && x.choice.has_site ("127.0.0.1"), "and goes on from there");

        runner.set_developer (false);
        check (runner.find (x.id) == null && saved_choices ().contains (folder), "developer mode off, it leaves the list and is remembered");
        yield go (w.current, here + "/page");
        yield pause (300);
        check ((yield ask (w.current, "'' + document.documentElement.dataset.mine")) == "undefined", "and is in no page");
        runner.set_developer (true);
        var back = runner.find (x.id);
        yield go (w.current, here + "/page");
        check (back != null && back.running && (yield left_on (w.current, "mine")) == "second", "back on, it carries on");
        runner.remove (back);
        check (runner.find (x.id) == null && !saved_choices ().contains (folder) && FileUtils.test (script, FileTest.EXISTS), "removed, it's forgotten and the folder is left alone");
        runner.set_developer (false);
    }

    private static string saved_choices () {
        string text = "";
        try { FileUtils.get_contents (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "online-extensions.json"), out text); } catch (Error e) { }
        return text;
    }
}

}
