// SPDX-License-Identifier: GPL-3.0-or-later
// What the desktop's other apps can do with the page: News follows its feed, People's Archive takes its article as a book, and Theater Mode
// shows its video on the big screen. Models can explain or translate it here (explain.vala). The key beside the address lights when the page names a feed. The rest is looked for
// once the key is pressed, and nothing is handed over before a choice is made.
namespace Online {

public class Feeding : Object {
    public string url;
    public string title;
    public Feeding (string url, string title) { this.url = url; this.title = title; }
}

public class Offers : Object {
    private unowned App app;
    private string folder;                  // books on their way to People's Archive
    private const string WORLD = "crimson-offers";
    /// This many letters are an article, or fewer when the page calls itself one.
    private const int LONG = 1500;
    private const int SHORT = 500;
    public const string NEWS = "crimson-news";
    public const string ARCHIVE = "crimson-archive";
    public const string THEATER = "crimson-theater";

    public Offers (App app, string cache) {
        this.app = app;
        folder = Path.build_filename (cache, "passed-on");
        clear_folder ();
    }

    private void clear_folder () {
        try {
            var d = Dir.open (folder);
            string? name;
            while ((name = d.read_name ()) != null) if (name.has_suffix (".epub")) FileUtils.unlink (Path.build_filename (folder, name));
        } catch (Error e) { }
    }

    public static bool installed (string program) { return Environment.find_program_in_path (program) != null; }
    public static bool any () { return installed (NEWS) || installed (ARCHIVE) || installed (THEATER) || Models.Helper.find () != null; }

    private async Json.Object ask (Tab t, string step) throws Error {
        var reader = (string) resources_lookup_data ("/org/redstaros/Online/reader.js", ResourceLookupFlags.NONE).get_data ();
        var script = (string) resources_lookup_data ("/org/redstaros/Online/offers.js", ResourceLookupFlags.NONE).get_data ();
        var args = new VariantDict ();
        args.insert_value ("step", new Variant.string (step));
        var got = yield t.view.call_async_javascript_function ("const read = () => JSON.parse(\n" + reader + "\n);\n" + script, -1, args.end (), WORLD, null, null);
        var p = new Json.Parser ();
        p.load_from_data (got.to_string ());
        if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) throw new IOError.FAILED ("The page couldn't be read.");
        return p.get_root ().dup_object ();
    }

    private static Feeding[] feeds_in (Json.Object o) {
        Feeding[] all = {};
        foreach (var n in o.get_array_member ("feeds").get_elements ()) all += new Feeding (n.get_object ().get_string_member ("url"), n.get_object ().get_string_member ("title"));
        return all;
    }

    /// Once a page has loaded: whether it names a feed.
    public async void glance (Tab t) {
        if (!t.can_offer || !installed (NEWS)) return;
        var url = t.view.uri;
        try {
            var o = yield ask (t, "feeds");
            if (t.gone || t.view.uri != url) return;
            t.has_feed = o.get_array_member ("feeds").get_length () > 0;
            if (t.window != null) ((BrowserWindow) t.window).update ();
        } catch (Error e) { }
    }

    public async void look (Tab t, out Feeding[] feeds, out bool article, out bool video, out bool words) throws Error {
        feeds = {};
        article = video = words = false;
        var o = yield ask (t, "look");
        if (installed (NEWS)) feeds = feeds_in (o);
        var letters = o.get_int_member ("article");
        article = installed (ARCHIVE) && (letters >= LONG || letters >= SHORT && o.get_boolean_member ("said"));
        words = letters > 0 && Models.Helper.find () != null;
        video = installed (THEATER) && o.get_boolean_member ("video");
    }

    public void follow (Feeding f) throws Error { start ({ NEWS, "--follow", f.url }); }

    public void to_theater (Tab t) throws Error {
        var url = t.address ();
        t.view.evaluate_javascript.begin ("document.querySelectorAll('video,audio').forEach(v => v.pause())", -1, WORLD, null);
        start ({ THEATER, "--site", url });
    }

    /// The article as a book, given to People's Archive, which copies it to its shelf.
    public async void to_archive (Tab t) throws Error {
        var url = t.view.uri;
        yield app.library.pictures_come (t);
        var o = yield ask (t, "article");
        var b = new ArticleBook ();
        b.url = t.address ();
        b.title = o.get_string_member ("title");
        b.author = o.get_string_member ("author");
        b.date = o.get_string_member ("date");
        b.language = o.get_string_member ("language");
        b.body = o.get_string_member ("body");
        b.site = o.get_string_member ("site");
        if (b.site == "") b.site = host (b.url);
        var urls = o.get_array_member ("urls");
        for (uint i = 0; i < urls.get_length (); i++) {
            if (t.gone || t.view.uri != url) throw new IOError.FAILED ("It went on to another page before the book was done.");
            uint8[]? data = null;
            var at = urls.get_string_element (i);
            if (at.has_prefix ("data:")) data = written_in (at);
            else {
                data = yield t.loaded (at);
                if (data != null) data.resize (data.length - 1);          // the 0 at the end
            }
            string kind = data != null ? Library.kind_of (data) : "";
            b.add_picture ((owned) data, kind);
        }
        var now = new DateTime.now_utc ();
        var book = b.make (now.format ("%Y-%m-%dT%H:%M:%SZ"), new DateTime.now_local ().format ("%-d %B %Y"));
        DirUtils.create_with_parents (folder, 0700);
        var file = Path.build_filename (folder, "%s.epub".printf (Uuid.string_random ()));
        FileUtils.set_contents_full (file, "", 0, FileSetContentsFlags.NONE, 0600);
        FileUtils.set_data (file, book.get_data ());
        start ({ ARCHIVE, file });
        Timeout.add_seconds (120, () => { FileUtils.unlink (file); return Source.REMOVE; });        // it has its own copy by then
    }

    /// The bytes in "data:image/png;base64,…"; null for one written another way.
    private static uint8[]? written_in (string url) {
        int comma = url.index_of_char (',');
        if (comma < 0 || !url.substring (0, comma).down ().has_suffix (";base64")) return null;
        var data = Base64.decode (Uri.unescape_string (url.substring (comma + 1)) ?? "");
        return data.length > 0 ? data : null;
    }

    private void start (string[] command) throws Error {
        var l = new SubprocessLauncher (SubprocessFlags.NONE);
        // lets the app's window come forward: the person has just asked for it here
        var about = new DesktopAppInfo (command[0] + ".desktop");
        var token = about != null ? Gdk.Display.get_default ().get_app_launch_context ().get_startup_notify_id (about, new List<File> ()) : null;
        if (token != null) { l.setenv ("XDG_ACTIVATION_TOKEN", token, true); l.setenv ("DESKTOP_STARTUP_ID", token, true); }
        l.spawnv (command);
    }
}

/// The list under the key.
public class OfferList : Gtk.Popover {
    private unowned BrowserWindow win;
    private Gtk.Box box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private int turn;

    public OfferList (BrowserWindow win) {
        this.win = win;
        add_css_class ("offers");
        child = box;
        notify["visible"].connect (() => { if (visible) fill.begin (); else turn++; });
    }

    private void clear () { Gtk.Widget? w; while ((w = box.get_first_child ()) != null) box.remove (w); }

    private void words (string text) {
        clear ();
        var l = Crimson.muted (text);
        l.wrap = true;
        l.max_width_chars = 36;
        l.xalign = 0;
        l.add_css_class ("offers-words");
        box.append (l);
        win.say (text);
    }

    private async void fill () {
        int now = ++turn;
        var t = win.current;
        if (t == null || !t.can_offer) { words ("This page can't be passed on."); return; }
        clear ();
        box.append (Crimson.muted ("Looking at the page…"));
        Feeding[] feeds;
        bool article, video, text;
        string? why = null;
        try { yield win.app.offers.look (t, out feeds, out article, out video, out text); }
        catch (Error e) { why = e.message; feeds = {}; article = video = text = false; }
        if (now != turn || t.gone) return;
        if (why != null) { words (why); win.app.happened ("offers"); return; }
        clear ();
        foreach (var f in feeds) {
            var feed = f;
            row ("application-rss+xml-symbolic", "Follow in News", f.title != "" ? f.title : host (f.url), () => { attempt (() => win.app.offers.follow (feed)); });
        }
        if (article) row ("document-send-symbolic", "Add to People's Archive", "The article, to read as a book", () => { book.begin (t); });
        if (video) row ("video-display-symbolic", "Play in Theater Mode", "This page, over the whole screen", () => { attempt (() => win.app.offers.to_theater (t)); });
        if (text) row ("accessories-dictionary-symbolic", "Explain or Translate", "With a model on this computer", () => { popdown (); t.explain (); });
        if (box.get_first_child () == null) words ("There's no feed, long article or video here for the other apps.");
        else box.get_first_child ().grab_focus ();
        win.app.happened ("offers");
    }

    private delegate void Chosen ();
    private delegate void Deed () throws Error;

    private void row (string icon, string title, string line, owned Chosen then) {
        var both = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        var name = new Gtk.Label (title), under = Crimson.muted (line);
        foreach (var l in new Gtk.Label[] { name, under }) {
            l.xalign = 0;
            l.wrap = false;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 34;
            both.append (l);
        }
        var all = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        all.append (new Gtk.Image.from_icon_name (icon));
        all.append (both);
        var b = new Gtk.Button ();
        b.add_css_class ("flat");
        b.child = all;
        b.tooltip_text = line;
        b.update_property (Gtk.AccessibleProperty.LABEL, title + ", " + line, -1);
        b.clicked.connect (() => then ());
        box.append (b);
    }

    private void attempt (Deed deed) {
        try { deed (); popdown (); }
        catch (Error e) { words ("It couldn't be started: " + e.message); }
        win.app.happened ("passed on");
    }

    private async void book (Tab t) {
        words ("Making a book of it…");
        int now = turn;
        string? why = null;
        try { yield win.app.offers.to_archive (t); } catch (Error e) { why = e.message; }
        win.app.happened ("passed on");
        if (now != turn) { if (why != null) printerr ("online: a book of a page: %s\n", why); return; }
        if (why == null) popdown (); else words ("The book couldn't be made. " + why);
    }

    /// For the self-test: the rows' words, and pressing one.
    public string rows () {
        var all = new StringBuilder ();
        for (var w = box.get_first_child (); w != null; w = w.get_next_sibling ())
            if (w is Gtk.Label) all.append (((Gtk.Label) w).label + "\n");
            else {
                var both = w.get_first_child ().get_last_child ();
                all.append (((Gtk.Label) both.get_first_child ()).label + ": " + ((Gtk.Label) both.get_last_child ()).label + "\n");
            }
        return all.str;
    }
    public void press (string title) {
        for (var w = box.get_first_child (); w != null; w = w.get_next_sibling ()) {
            if (!(w is Gtk.Button)) continue;
            if (((Gtk.Label) w.get_first_child ().get_last_child ().get_first_child ()).label == title) { ((Gtk.Button) w).clicked (); return; }
        }
    }
}

}
