// SPDX-License-Identifier: GPL-3.0-or-later
// --self-test (browser/test/run-selftest.sh): the real browser put through its paces on pages of its own, with no
// network. REDSTAR_SELFTEST_SHOT=FILE draws the window to FILE, for CI to show.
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

        expect ("pdf");
        var pdf = Path.build_filename (dir, "page.pdf");
        w.current.save_pdf (pdf);
        yield arrived ();
        uint8[] head;
        FileUtils.get_data (pdf, out head);
        check (head.length > 100 && head[0] == '%' && head[1] == 'P' && head[2] == 'D' && head[3] == 'F', "Save as PDF writes a PDF");
    }
}

}
