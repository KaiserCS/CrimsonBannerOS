// SPDX-License-Identifier: GPL-3.0-or-later
// Bringing bookmarks and passwords in from another browser, by way of the files it can write. import-model.vala reads them. The
// other browser's own folders are never looked in, nothing is fetched, and nothing comes in before the person has seen how much it is.
namespace Online.Import {

/// More than any browser writes, pictures of the sites included.
private const int64 MOST = 200 * 1024 * 1024;

public class ImportWindow : Gtk.Window {
    private unowned App app;
    private Gtk.Box page = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Box foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private File? file;
    private Haul? haul;
    private bool closed;
    /// What's in the window now, for the self-test.
    public string shown { get; private set; default = ""; }

    public ImportWindow (App app, Gtk.Window over) {
        Object (application: app, transient_for: over, title: "Bring In from Another Browser", default_width: 560, default_height: 560);
        this.app = app;
        page.valign = Gtk.Align.START;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = page;
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        all.margin_start = all.margin_end = 18;
        all.margin_top = all.margin_bottom = 16;
        all.append (scroll);
        all.append (foot);
        foot.halign = Gtk.Align.END;
        child = Crimson.glass_page (this, all, null, foot);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            close ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { closed = true; haul = null; return false; });
        ask_for_file ();
    }

    private void clear () {
        Gtk.Widget? old;
        while ((old = page.get_first_child ()) != null) page.remove (old);
        while ((old = foot.get_first_child ()) != null) foot.remove (old);
        shown = "";
    }

    private void say (string heading, string[] lines) {
        clear ();
        var big = Crimson.display (heading);
        big.xalign = 0;
        big.wrap = true;
        page.append (big);
        foreach (unowned string l in lines) {
            var words = new Gtk.Label (l);
            words.xalign = 0;
            words.wrap = true;
            page.append (words);
        }
        shown = heading + "\n" + string.joinv ("\n", lines);
        announce (shown, Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    private Gtk.Button key (string name, bool main) {
        var b = Crimson.pill (name, main);
        foot.append (b);
        if (main) b.grab_focus ();
        return b;
    }

    // ── which file ──

    private void ask_for_file () {
        clear ();
        file = null;
        haul = null;
        var words = new Gtk.Label ("Every browser can save its bookmarks and its passwords as files. Save them there, then choose them here, one at a time.");
        words.xalign = 0;
        words.wrap = true;
        page.append (words);
        if (Environment.find_program_in_path ("crimson-settings") != null) {
            var here = Crimson.pill ("Another Browser on This Computer…");
            here.halign = Gtk.Align.START;
            here.tooltip_text = "Settings brings in its bookmarks and history, without a file";
            here.clicked.connect (() => {
                try { new Subprocess (SubprocessFlags.NONE, "crimson-settings", "crimson-settings:" + Uri.escape_string ("Crimson Online", null, true)); close (); }
                catch (Error e) { printerr ("online: Settings: %s\n", e.message); }
            });
            page.append (here);
        }
        how ("Firefox", "in Manage Bookmarks, choose Import and Backup, then Export Bookmarks to HTML.", "on the Passwords page, choose Export Passwords from the menu at the top right.");
        how ("Chrome", "in Bookmark Manager, choose Export Bookmarks from the menu at the top right.", "in Google Password Manager, choose Settings, then Export Passwords.");
        how ("Safari", "In the File menu, choose Export Browsing Data to File. Open the .zip file it makes: the bookmarks and the passwords are in it.", null);
        how ("Password managers", null, "Bitwarden, KeePassXC and others can export a CSV file.");
        var cancel = key ("Cancel", false);
        cancel.clicked.connect (close);
        key ("Choose a File…", true).clicked.connect (() => choose.begin ());
    }

    private void how (string name, string? marks, string? passwords) {
        var p = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        p.append (Crimson.kicker (name));
        string[] lines = {};
        if (marks != null) lines += passwords == null ? marks : "Bookmarks: " + marks;
        if (passwords != null) lines += marks == null ? passwords : "Passwords: " + passwords;
        foreach (unowned string line in lines) {
            var l = Crimson.muted (line);
            l.xalign = 0;
            l.wrap = true;
            p.append (l);
        }
        page.append (p);
    }

    private async void choose () {
        var d = new Gtk.FileDialog ();
        d.title = "Choose the Other Browser's File";
        var kinds = new GLib.ListStore (typeof (Gtk.FileFilter));
        var kind = new Gtk.FileFilter ();
        kind.name = "Bookmarks and passwords (.html, .csv)";
        foreach (unowned string end in new string[] { "html", "htm", "csv" }) kind.add_suffix (end);
        kinds.append (kind);
        d.filters = kinds;
        File? f = null;
        try { f = yield d.open (this, null); } catch (Error e) { return; }     // cancelled
        if (f != null) yield open (f);
    }

    // ── what's in it ──

    public async void open (File f) {
        file = f;
        try {
            var info = yield f.query_info_async (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
            if (info.get_size () > MOST) throw new Trouble.UNKNOWN ("It's too big to be a file of bookmarks or passwords.");
            uint8[] data;
            yield f.load_contents_async (null, out data, null);
            haul = read ((string) data);
            if (closed) return;
            if (haul.passwords) yield show_passwords (); else show_marks ();
        } catch (Trouble e) { failed (e.message); }
        catch (Error e) { failed ("The file can't be read: %s".printf (e.message)); }
        app.happened ("import-read");
    }

    private void failed (string why) {
        if (closed) return;
        haul = null;
        say ("Nothing can come in from that file", { why });
        key ("Close", false).clicked.connect (close);
        key ("Choose Another…", true).clicked.connect (ask_for_file);
    }

    private static string count (int n, string one, string many) { return n == 1 ? "1 " + one : "%d %s".printf (n, many); }

    private void show_marks () {
        int here = 0;
        var known = new GenericSet<string> (str_hash, str_equal);
        foreach (unowned Link l in app.store.bookmarks ()) known.add (l.url);
        foreach (var m in haul.marks) if (known.contains (m.url)) here++;
        summary (haul.count - here, here, "bookmark", "bookmarks", "Left out, because they aren't web pages: %d.", {});
    }

    private async void show_passwords () throws Error {
        var known = yield have ();
        int here = 0;
        foreach (var l in haul.logins) if (known.contains (l.site + "\n" + l.user)) here++;
        if (!closed) summary (haul.count - here, here, "password", "passwords", "Left out, because they aren't for a web site or are empty: %d.",
            { "They're kept in the desktop's keyring, encrypted." });
    }

    /// The sites and names that have one saved. The keyring's own error, when there's none or it stays locked.
    private async GenericSet<string> have () throws Error {
        var all = new GenericSet<string> (str_hash, str_equal);
        GenericArray<Passwords.Login> known;
        try { known = yield app.passwords.vault.find (null, true); }
        catch (Error e) {
            printerr ("online: the keyring: %s\n", e.message);
            throw new Trouble.UNKNOWN ("Passwords are kept in the desktop's keyring, and it isn't answering. Installing gnome-keyring adds one.");
        }
        foreach (var l in known) {
            if (l.password == null) throw new Trouble.UNKNOWN ("Passwords are kept in the desktop's keyring, and it's still locked.");
            all.add (l.site + "\n" + l.user);
        }
        return all;
    }

    private void summary (int fresh, int here, string one, string many, string left_out, string[] more) {
        string[] lines = {};
        if (here > 0) lines += (here == 1 ? "1 is here already, and stays as it is." : "%d are here already, and stay as they are.".printf (here));
        if (haul.left_out > 0) lines += left_out.printf (haul.left_out);
        if (fresh > 0) foreach (unowned string l in more) lines += l;
        say (fresh > 0 ? count (fresh, one, many) + " to bring in" : "There are no new %s in that file".printf (many), lines);
        if (fresh == 0) {
            end_keys ();
            return;
        }
        key ("Cancel", false).clicked.connect (close);
        key ("Bring In", true).clicked.connect (() => bring_in.begin ());
    }

    // ── bringing it in ──

    public async void bring_in () {
        if (haul == null) return;
        foot.sensitive = false;
        if (haul.passwords) yield take_passwords (); else take_marks ();
        foot.sensitive = true;
        app.happened ("import-done");
    }

    private void take_marks () {
        string[] urls = {}, titles = {};
        foreach (var m in haul.marks) { urls += m.url; titles += m.title; }
        int n = (int) app.store.add_bookmarks (urls, titles);
        app.bookmarks_changed ();
        say (count (n, "bookmark came in", "bookmarks came in"), { "They're after the ones you had, on the home page and in the menu." });
        end_keys ();
    }

    private async void take_passwords () {
        int n = 0;
        string? trouble = null;
        try {
            var known = yield have ();
            foreach (var l in haul.logins) {
                if (known.contains (l.site + "\n" + l.user)) continue;
                yield app.passwords.vault.save (l.site, l.user, l.password);
                n++;
            }
        } catch (Trouble e) { trouble = e.message; }
        catch (Error e) {
            printerr ("online: the keyring: %s\n", e.message);
            trouble = "The keyring didn't open, or stopped answering. Choosing the file again brings in the rest.";
        }
        app.passwords.changed ();
        if (closed) return;
        if (trouble != null) {
            say (count (n, "password came in, and then it stopped", "passwords came in, and then it stopped"), { trouble });
            end_keys ();
            return;
        }
        say (count (n, "password came in", "passwords came in"), {});
        end_keys ();
    }

    /// The last keys. A file of passwords can be opened by anyone who finds it, so it's offered to be deleted.
    private void end_keys () {
        bool risky = haul != null && haul.passwords && haul.count > 0;
        haul = null;
        if (risky) {
            var words = new Gtk.Label ("The file “%s” still has all these passwords in it, without encryption. Anyone who opens it can read them.".printf (file.get_basename ()));
            words.xalign = 0;
            words.wrap = true;
            words.wrap_mode = Pango.WrapMode.WORD_CHAR;
            page.append (words);
            shown += "\n" + words.label;
            announce (words.label, Gtk.AccessibleAnnouncementPriority.MEDIUM);
        }
        key ("Choose Another…", false).clicked.connect (ask_for_file);
        if (risky) {
            var keep = key ("Keep the File", false);
            keep.clicked.connect (close);
            key ("Delete the File", true).clicked.connect (() => drop_file.begin ());
            keep.grab_focus ();             // a second Return, meant for Bring In, deletes nothing
        } else key ("Done", true).clicked.connect (close);
    }

    /// Really deleted: in the wastebasket it would be as easy to read.
    public async void drop_file () {
        try {
            yield file.delete_async ();
            say ("The file is deleted", { "If you saved a copy somewhere else, or it came out of a .zip file, delete that too." });
        } catch (Error e) { say ("The file wasn't deleted", { e.message }); }
        key ("Choose Another…", false).clicked.connect (ask_for_file);
        key ("Done", true).clicked.connect (close);
        app.happened ("import-dropped");
    }
}

}
