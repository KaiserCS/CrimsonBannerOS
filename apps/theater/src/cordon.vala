// SPDX-License-Identifier: GPL-3.0-or-later
// Cordon in Theater Mode. It's the one that comes with Crimson Online (browser/blocker), run by the browser's own code for
// extensions (browser/src/extensions.vala and what it needs). That code knows a browser with tabs and windows, so what
// follows stands in for those here: a site that's open is a tab, there's one window, and what an extension could ask of the
// desk (downloads, windows, the history) is refused.
namespace Online {

public const string START_URL = "about:blank";

/// A site that's open, to Cordon.
public class Tab : Object {
    public unowned App app;
    public Ext.Seat seat = new Ext.Seat ();
    public WebKit.WebView view;
    public string shown_uri = "";
    public string? waiting_for { get { return null; } }  // Theater only registers sites with an open view.
    public bool gone;
    public Ext.Extension? guest { get { return null; } }        // (its own pages aren't shown here)
    public bool in_private { get { return false; } }
    public bool in_front { get { return app.current == this; } }
    public uint window_id { get { return app.window.get_id (); } }
    public int place { get { uint i; return app.tabs.find (this, out i) ? (int) i : 0; } }
    public Tab (App app) { this.app = app; seat.tab = this; }

    public void load (string url) { view.load_uri (url); }
    public void reload () { view.reload (); }
    public void shut () { app.unwanted (this); }
    public void leave () { }
    public void come_forward () { }                 // the person chooses what's on the screen
    public void move_to (int place) { }
    public void zoom_by (double factor) { }              // so is the size of its text
    public Tab again () { return this; }

    /// What the runner is told of a page, as the browser's tab does (browser/src/tab.vala).
    public void follow () {
        unowned var runner = app.extensions;
        view.load_changed.connect ((ev) => {
            if (ev == WebKit.LoadEvent.COMMITTED) { shown_uri = view.uri ?? ""; runner.went (this); }
            if (ev == WebKit.LoadEvent.COMMITTED || ev == WebKit.LoadEvent.FINISHED) runner.tab_event (this, "updated");
        });
        view.notify["uri"].connect (() => {         // it went on in the same page
            var to = view.uri ?? "";
            if (view.is_loading || to == shown_uri || Ext.Choice.site_of (to) != Ext.Choice.site_of (shown_uri)) return;
            shown_uri = to;
            runner.tab_event (this, "moved");
        });
        view.resource_load_started.connect ((resource, request) => runner.follow (this, resource, request));
    }
}

/// The one window.
public class BrowserWindow : Object {
    public unowned App app;
    public bool private_window { get { return false; } }
    public Tab? current { get { return app.current; } }
    public Ext.Tray extensions = new Ext.Tray ();
    public BrowserWindow (App app) { this.app = app; }
    public uint get_id () { return 1; }
    /// Theater Mode opens nothing by itself: this one is never shown.
    public Tab add_tab (string url, bool front) {
        var t = new Tab (app);
        t.view = new WebKit.WebView ();
        t.gone = true;
        return t;
    }
}

public class Downloads : Object { public void follow (WebKit.NetworkSession s) { s.download_started.connect ((d) => d.cancel ()); } }

/// The program, to the runner.
public class App : Object {
    public unowned Store store;
    public unowned Filters filters;
    public WebKit.NetworkSession session;
    public Downloads downloads = new Downloads ();
    public GenericArray<Tab> tabs = new GenericArray<Tab> ();
    public Tab? current;
    public BrowserWindow window;
    public List<BrowserWindow> browsers = new List<BrowserWindow> ();
    public Ext.Runner extensions;
    public Gtk.Window? active_window { get { return null; } }
    public bool self_test { get { return false; } }
    public signal void shutdown ();
    /// Cordon closed an advertisement's page.
    public signal void unwanted (Tab t);
    /// The page about to open is on its lists.
    public signal void refused (Tab t);

    public App (Store store, Filters filters, WebKit.NetworkSession session, string cache) {
        this.store = store;
        this.filters = filters;
        this.session = session;
        window = new BrowserWindow (this);
        browsers.append (window);
        extensions = new Ext.Runner (this, cache);
    }

    public delegate void Each (Tab t);
    public void each_tab (Each each) { for (int i = 0; i < tabs.length; i++) each (tabs[i]); }
    public BrowserWindow ordinary_window () { return window; }
    public Tab show_extension_page (Ext.Extension x, string path, bool front = true) {
        if (path.has_prefix ("document-blocked.html") && current != null) refused (current);
        return window.add_tab (path, front);
    }
    public void show_extension_settings (Ext.Extension x) { }
    public void store_changed () { }
    public void happened (string what) { }
    public bool has_key (string? key) { return true; }          // every key is Theater Mode's
    public void send_notification (string id, Notification n) { }
    public void withdraw_notification (string id) { }
}

namespace Ext {

public class Tray : Object { public void bring_up (Extension x) { } }

/// A window for an extension's own page, which there is none of here.
private class PageWindow : Gtk.Window {
    public PageWindow (App app, Extension x, string path, int width, int height) { }
    public override void show () { Idle.add (() => { destroy (); return Source.REMOVE; }); }
}

private class SignIn { public static string home (Extension x) { return ""; } }

/// Its own lists of keys, downloads and the like: Cordon has none.
private class Extras : Object {
    public Saves saves = new Saves ();
    public Extras (App app, Runner runner) { }
    public static bool has (string name) { return false; }
    public async string? act (Extension x, string name, Args a) throws Error { return null; }
    public async void watch () { }
}
private class Saves : Object { public void forget (Extension x) { } }

}
}

namespace Theater {

/// Whether Cordon blocks in Theater Mode, and starting it. It follows Crimson Online: on for whoever hasn't chosen, off for
/// one who took it off there, or who has it on some sites only. WebKit's own blocker (browser/src/filters.c) works then.
public class Cordon : Object {
    private const string FOLDER = "theater-extensions";
    public Online.App app;

    /// What was chosen in Crimson Online, for the whole of the web; null for no Cordon here.
    private static Online.Ext.Choice? chosen () {
        var desk = new Online.Ext.Choices (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "online-extensions.json"));
        if (desk.damaged) return null;
        var there = desk.of (Online.Ext.BLOCKER);
        if (there.on ? !there.everywhere : desk.blocker > 0) return null;
        var c = new Online.Ext.Choice ();
        c.on = c.everywhere = true;
        try { c.agreed = there.on ? there.agreed : new Online.Ext.Manifest (root ()).asks (); } catch (Error e) { return null; }
        return c;
    }
    private static string root () { return Path.build_filename (Online.Ext.Runner.shipped (), Online.Ext.BLOCKER); }

    public static bool wanted (Online.Store store) {
        return store.settings ().block_trackers && FileUtils.test (Path.build_filename (root (), "manifest.json"), FileTest.EXISTS) && chosen () != null;
    }

    /// Null when it can't start.
    public static Cordon? begin (Online.Store store, Online.Filters filters, WebKit.NetworkSession session, string cache) {
        var c = chosen ();
        if (c == null) return null;
        Online.Ext.kept_in = FOLDER;
        take_over ();
        var it = new Cordon ();
        it.app = new Online.App (store, filters, session, cache);
        it.app.extensions.choices = new Online.Ext.Choices (null);
        it.app.extensions.choices.blocker = 1;          // it's told where blocking is off, by the browser's own list too
        if (!it.app.extensions.start_cordon (c)) return null;
        it.app.extensions.carry_sites.begin ();
        return it;
    }

    public bool blocks { get { return app.extensions.cordon_blocks (false); } }

    /// Its lists, filters and settings as they are in Crimson Online now, if they've changed there since last time. It has a
    /// copy, as both may be open at once.
    private static void take_over () {
        var here = Online.Ext.Extension.data_dir (Online.Ext.BLOCKER);
        var desk = File.new_build_filename (Environment.get_user_data_dir (), "redstaros", "online-extensions", Online.Ext.BLOCKER, "local.json");
        var mark = Path.build_filename (here, "taken");
        string last = "";
        try {
            var i = desk.query_info ("time::modified,time::modified-usec,standard::size", FileQueryInfoFlags.NONE);
            var now = "%s.%u %s".printf (i.get_attribute_uint64 ("time::modified").to_string (), i.get_attribute_uint32 ("time::modified-usec"), i.get_size ().to_string ());
            if (FileUtils.test (mark, FileTest.EXISTS)) FileUtils.get_contents (mark, out last);
            if (last == now) return;
            DirUtils.create_with_parents (here, 0700);
            Online.Ext.delete_folder (Path.build_filename (here, "pages"));         // what it had made of the old ones
            desk.copy (File.new_for_path (Path.build_filename (here, "local.json")), FileCopyFlags.OVERWRITE);
            FileUtils.set_contents_full (mark, now, -1, FileSetContentsFlags.CONSISTENT, 0600);
        } catch (IOError.NOT_FOUND e) {         // Crimson Online hasn't been opened yet
        } catch (Error e) { printerr ("theater: Cordon's settings: %s\n", e.message); }
    }

    /// A site that's about to have its view.
    public Online.Tab seat () { return new Online.Tab (app); }

    public void opened (Online.Tab t, WebKit.WebView view) {
        t.view = view;
        app.tabs.add (t);
        t.follow ();
        app.extensions.tab_event (t, "created");
    }

    public void front (Online.Tab? t) {
        app.current = t;
        if (t != null) app.extensions.tab_event (t, "activated");
    }

    public void closed (Online.Tab t) {
        if (t.gone) return;
        app.extensions.tab_event (t, "removed");
        t.gone = true;
        if (app.current == t) app.current = null;
        app.extensions.forget (t.view);
        app.tabs.remove (t);
    }
}

}
