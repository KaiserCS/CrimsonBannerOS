// SPDX-License-Identifier: GPL-3.0-or-later
// Getting an extension from the store (redstar:extensions, drawn by pages.vala). The list is part of the browser. Only when the
// person asks for one is its file fetched, from addons.mozilla.org, without cookies, and it's used only if it's the very file
// that was tried here.
namespace Online.Ext {

public class Shop : Object {
    private unowned App app;
    public Catalogue catalogue { get { return app.extensions.catalogue; } set { app.extensions.catalogue = value; } }
    /// What the store shows now.
    public GenericArray<Listing> shown { owned get { return catalogue.shown (app.extensions.choices.developer); } }
    private Soup.Session net = new Soup.Session ();
    private GenericSet<string> fetching = new GenericSet<string> (str_hash, str_equal);

    public Shop (App app) {
        this.app = app;
        net.user_agent = "CrimsonOnline (extensions)";
        net.timeout = 30;
        app.extensions.changed.connect (tell);
    }

    /// "" when it isn't here, "getting", "added", "update" when the list has another version, "waiting" when it asks for more.
    public string state_of (Listing l) {
        if (fetching.contains (l.id)) return "getting";
        var x = app.extensions.from_store (l.id);
        if (x == null) return "";
        if (x.waiting) return "waiting";
        return x.manifest == null || x.manifest.version != l.version ? "update" : "added";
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
        var ask = new Soup.Message ("GET", l.file);
        var from = yield net.send_async (ask, Priority.DEFAULT, null);
        if (ask.status_code != 200) throw new IOError.FAILED ("Mozilla's server answered “%s”.", ask.reason_phrase ?? ask.status_code.to_string ());
        var got = new ByteArray ();
        while (got.len <= l.size) {
            var some = yield from.read_bytes_async (1 << 18, Priority.DEFAULT, null);
            if (some.get_size () == 0) break;
            got.append (some.get_data ());
        }
        if (!l.is_this (got.data)) throw new IOError.INVALID_DATA ("The file isn't the one that was tried here, so it wasn't used.");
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
            if ((yield bring_in (w, r, x)) && older == null) yield ask_where (w, r, x);
        } catch (Error e) {
            yield Crimson.tell (w, "%s couldn't be added".printf (l.name), e.message);
        } finally {
            if (file != null) FileUtils.unlink (file);
            fetching.remove (l.id);
            tell ();
        }
    }
}

}
