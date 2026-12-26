// SPDX-License-Identifier: GPL-3.0-or-later
// Getting an extension from the store (redstar:extensions, drawn by pages.vala). The list is part of the browser. When the
// person asks for one its file is fetched, from addons.mozilla.org, without cookies, and it's used only if it's the very file
// that was tried here. Newer versions come straight from Mozilla: once a day it's asked about each, unless that's turned off.
namespace Online.Ext {

public class Shop : Object {
    private unowned App app;
    public Catalogue catalogue { get { return app.extensions.catalogue; } set { app.extensions.catalogue = value; } }
    /// What the store shows now.
    public GenericArray<Listing> shown { owned get { return catalogue.shown (app.extensions.choices.developer); } }
    /// Where Firefox asks for newer versions too. Any version of Firefox will do: several in the list say they need a later one
    /// than the runner passes for, and work.
    public string asks_at = "https://versioncheck.addons.mozilla.org/update/VersionCheck.php";
    private const string FOR_FIREFOX = "?reqVersion=2&appID=%7Bec8030f7-c20a-464f-9b0e-13a3a9e97384%7D&appVersion=*&id=";
    private const int64 DAY = 24 * 3600;
    private const int64 MOST_BYTES = 200 << 20;         // Mozilla takes none that's bigger
    private bool looking;
    private Soup.Session net = new Soup.Session ();
    private GenericSet<string> fetching = new GenericSet<string> (str_hash, str_equal);

    public Shop (App app) {
        this.app = app;
        net.user_agent = "CrimsonOnline (extensions)";
        net.timeout = 30;
        app.extensions.changed.connect (tell);
    }

    /// "" when it isn't here, "getting", "added", "update" when there's a newer version to say yes to, "waiting" when it asks for more.
    public string state_of (Listing l) {
        if (fetching.contains (l.id)) return "getting";
        var x = app.extensions.from_store (l.id);
        if (x == null) return "";
        if (x.waiting) return "waiting";
        return x.manifest == null || newer_of (x) != "" || compare_versions (l.version, x.manifest.version) > 0 ? "update" : "added";
    }

    /// The version at Mozilla that waits for the person; "" for none.
    public string newer_of (Extension x) {
        return x.choice.newer != "" && (x.manifest == null || compare_versions (x.choice.newer, x.manifest.version) > 0) ? x.choice.newer : "";
    }

    /// Every one that isn't just there to be added: {"name": "state"}.
    public string states () {
        var b = new Json.Builder ();
        b.begin_object ();
        var list = shown;
        for (int i = 0; i < list.length; i++) {
            var s = state_of (list[i]);
            if (s != "") b.set_member_name (list[i].id).add_string_value (s);
        }
        b.end_object ();
        return Json.to_string (b.get_root (), false);
    }

    /// The store's pages that are open show it.
    private void tell () { app.tell_own_pages (STORE_URL, "states(" + states () + ")"); }

    /// Its file, once it's known to be the right one.
    public async string fetch (Listing l) throws Error {
        var got = yield get_bytes (l.file, l.size);
        if (!l.is_this (got.data)) throw new IOError.INVALID_DATA ("The file isn't the one that was tried here, so it wasn't used.");
        return keep (got);
    }

    /// What's at `address`, and no more of it than shows that there's more than `most`.
    private async ByteArray get_bytes (string address, int64 most) throws Error {
        var ask = new Soup.Message ("GET", address);
        if (ask == null) throw new IOError.INVALID_ARGUMENT ("“%s” isn't an address.", address);
        var from = yield net.send_async (ask, Priority.DEFAULT, null);
        if (ask.status_code != 200) throw new IOError.FAILED ("Mozilla's server answered “%s”.", ask.reason_phrase ?? ask.status_code.to_string ());
        var got = new ByteArray ();
        while (got.len <= most) {
            var some = yield from.read_bytes_async (1 << 18, Priority.DEFAULT, null);
            if (some.get_size () == 0) break;
            got.append (some.get_data ());
        }
        return got;
    }

    /// In a file, for the runner to open.
    private static string keep (ByteArray got) throws Error {
        FileIOStream io;
        var f = File.new_tmp ("crimson-online-XXXXXX.xpi", out io);
        io.close ();
        try { FileUtils.set_data (f.get_path (), got.data); } catch (Error e) { FileUtils.unlink (f.get_path ()); throw e; }
        return f.get_path ();
    }

    /// Fetches it, asks what it may do, and adds it. Or a new version of it, which keeps what the person chose.
    public async void bring (Gtk.Window w, Listing l) {
        var r = app.extensions;
        if (fetching.contains (l.id) || l.experimental && !r.choices.developer) return;
        var here = r.from_store (l.id);
        if (here != null && here.waiting) { yield bring_in (w, r, here); return; }
        if (here != null) {
            if (yield renew (w, here)) return;
            // Mozilla has nothing newer: the list may, with updates off or for one that isn't there any more
            if (r.find (here.id) != here || here.manifest != null && compare_versions (l.version, here.manifest.version) <= 0) return;
        }
        Extension? added = null;
        fetching.add (l.id);
        tell ();
        string? file = null;
        try {
            file = yield fetch (l);
            here = r.already (file);
            // one the person opened themselves, or that says it's this one
            if (here != null && here.choice.listing == null && (yield Crimson.ask (w, "Replace %s?".printf (here.name),
                "You already have version %s, from a file. The store's takes over its settings, its data and the sites you allowed.".printf (here.manifest != null ? here.manifest.version : "?"),
                { "Cancel", "Replace" }, 0, 1, true)) != 1) return;
            Extension? older;
            var x = r.open_package (file, out older, l.id);
            FileUtils.unlink (file);
            file = null;
            if (older != null && !x.waiting) return;
            if ((yield bring_in (w, r, x)) && older == null) {
                added = x;
                yield ask_where (w, r, x);
            }
        } catch (Error e) {
            yield Crimson.tell (w, "%s couldn't be added".printf (l.name), e.message);
        } finally {
            if (file != null) FileUtils.unlink (file);
            fetching.remove (l.id);
            tell ();
        }
        // the one tried here may have a fault that's fixed by now
        if (added != null && r.choices.updates) try { yield freshen (added, yield newest (added)); } catch (Error e) { message ("%s: %s", l.name, e.message); }
    }

    // ── newer versions, from Mozilla ──

    /// The name Mozilla knows it by; "" for one that's updated some other way: with the system, by its maker, or by the person,
    /// whose own folders and unsigned files are left as they are.
    private string known_as (Extension x) {
        if (!x.own || !app.extensions.from_file (x)) return "";
        if (x.choice.listing != null) {
            var l = catalogue.find (x.choice.listing);
            if (l != null) return l.guid;
        } else if (x.manifest == null || !x.manifest.signed || x.manifest.updates_elsewhere) return "";
        return x.manifest != null ? x.manifest.gecko_id : "";
    }

    /// Mozilla keeps it up to date.
    public bool follows (Extension x) { return known_as (x) != ""; }

    private async Update? newest (Extension x) throws Error {
        var id = known_as (x);
        if (id == "") return null;
        var got = yield get_bytes (asks_at + FOR_FIREFOX + Uri.escape_string (id, "", false), 1 << 20);
        got.append ({ 0 });
        unowned string words = (string) got.data;
        if (!words.validate ()) throw new IOError.INVALID_DATA ("Mozilla's answer can't be read.");
        return Update.read (words, id, x.manifest != null ? x.manifest.version : "", catalogue.from);
    }

    /// Puts it in the place of the one here, which keeps its data and what the person chose. When they didn't ask for it, one that
    /// wants more than they agreed to, or can't be used, isn't put in: the one here goes on, and the new one waits for them.
    private async bool take (Extension x, Update u, bool asked) throws Error {
        var r = app.extensions;
        var name = x.choice.listing ?? x.id;
        if (fetching.contains (name)) return false;
        fetching.add (name);
        tell ();
        string? file = null;
        try {
            var got = yield get_bytes (u.file, MOST_BYTES);
            if (Checksum.compute_for_data (ChecksumType.SHA256, got.data) != u.sha256) throw new IOError.INVALID_DATA ("The file isn't the one Mozilla named, so it wasn't used.");
            if (r.find (x.id) != x) return false;           // removed meanwhile
            file = keep (got);
            if (r.already (file) != x) throw new IOError.INVALID_DATA ("The file Mozilla named is another extension's, so it wasn't used.");
            if (!asked) {
                bool fits = false;
                try { fits = r.agreed_to (x, file); } catch (Error e) { message ("%s %s: %s", x.name, u.version, e.message); }
                if (!fits) {
                    x.choice.newer = u.version;
                    r.choices.save ();
                    return false;
                }
            }
            Extension? older;
            r.open_package (file, out older, x.choice.listing);
            return true;
        } finally {
            if (file != null) FileUtils.unlink (file);
            fetching.remove (name);
            r.look_again ();
        }
    }

    /// The newest of it, if there is one and it needs nothing from the person. True when it was put in.
    private async bool freshen (Extension x, Update? u) throws Error {
        if (u == null || u.version == x.choice.newer || app.extensions.find (x.id) != x) return false;
        return yield take (x, u, false);
    }

    /// The person asked for the newest of this one. False when Mozilla has nothing newer.
    public async bool renew (Gtk.Window w, Extension x) {
        try {
            var u = yield newest (x);
            if (u == null) return false;
            if ((yield take (x, u, true)) && x.waiting) yield bring_in (w, app.extensions, x);
        } catch (Error e) { yield Crimson.tell (w, "%s couldn't be updated".printf (x.name), e.message); }
        return true;
    }

    /// Asks about every one that Mozilla keeps, and puts in what's newer. How many were. Fails when Mozilla can't be reached.
    public async int look () throws Error {
        if (looking) return 0;
        looking = true;
        var r = app.extensions;
        int done = 0;
        bool answered = false;
        try {
            var all = new GenericArray<Extension> ();
            for (int i = 0; i < r.all.length; i++) if (follows (r.all[i])) all.add (r.all[i]);
            for (int i = 0; i < all.length; i++) {
                if (r.find (all[i].id) != all[i]) continue;
                Update? u = null;
                try { u = yield newest (all[i]); } catch (Error e) {
                    if (!answered) throw e;
                    message ("%s: %s", all[i].name, e.message);
                    continue;
                }
                answered = true;
                try { if (yield freshen (all[i], u)) done++; } catch (Error e) { message ("%s: %s", all[i].name, e.message); }
            }
            if (answered) {
                r.choices.checked = get_real_time () / 1000000;
                r.choices.save ();
            }
        } finally { looking = false; }
        return done;
    }

    /// Now and then while the browser is open, if it's a day since the last time.
    public void keep_looking () {
        look_if_due.begin ();
        Timeout.add_seconds (3600, () => { look_if_due.begin (); return Source.CONTINUE; });
    }
    private async void look_if_due () {
        var c = app.extensions.choices;
        int64 gone = get_real_time () / 1000000 - c.checked;
        if (!c.updates || c.damaged || gone >= 0 && gone < DAY) return;       // (a clock put back doesn't stop it)
        try { yield look (); } catch (Error e) { message ("newer extensions: %s", e.message); }
    }

    public void set_updates (bool on) throws Error {
        var c = app.extensions.choices;
        c.updates = on;
        try { c.save (); } catch (Error e) { c.updates = !on; throw e; }
        if (on) look_if_due.begin ();
    }

    /// The same because somebody asked, so it says what came of it.
    public async void ask_now (Gtk.Window w) {
        if (looking) { yield Crimson.tell (w, "Already looking", "Newer versions are on their way."); return; }
        try {
            int n = yield look ();
            var r = app.extensions;
            int wait = 0;
            for (int i = 0; i < r.all.length; i++) if (newer_of (r.all[i]) != "") wait++;
            var came = "%d extensions were updated".printf (n);
            if (n == 0) came = "Nothing was updated";
            if (n == 1) came = "1 extension was updated";
            yield Crimson.tell (w, came,
                wait > 0 ? "A newer version that waits for you is marked in the list." : "They're the newest that Mozilla has.");
        } catch (Error e) { yield Crimson.tell (w, "Mozilla couldn't be asked", e.message); }
    }
}

}
