// SPDX-License-Identifier: GPL-3.0-or-later
// What Software fetches: our catalogue (checked against the project's key before it's used or kept), AppImageHub's
// list (kept a day), and pictures (icons and screenshots, kept in ~/.cache/redstaros/software-pictures). Nothing is
// sent but the request itself; the user agent says only "CrimsonBanner-Software" and the version.
namespace Software {

public string cache_dir () { return Path.build_filename (Environment.get_user_cache_dir (), "redstaros"); }

private Soup.Session? session_;

public Soup.Session session () {
    if (session_ == null) {
        session_ = new Soup.Session ();
        session_.user_agent = "CrimsonBanner-Software/" + Config.VERSION;
        session_.timeout = 20;
    }
    return session_;
}

/// A page's bytes, or an error saying what went wrong (an HTTP failure included).
public async Bytes fetch (string url, Cancellable? cancel = null) throws Error {
    var msg = new Soup.Message ("GET", url);
    var bytes = yield session ().send_and_read_async (msg, Priority.DEFAULT, cancel);
    if (msg.status_code < 200 || msg.status_code >= 300)
        throw new IOError.FAILED ("%u %s", msg.status_code, msg.reason_phrase ?? "");
    return bytes;
}

public string bytes_text (Bytes b) {
    unowned uint8[] data = b.get_data ();
    var s = new StringBuilder.sized (data.length + 1);
    s.append_len ((string) data, data.length);
    return s.str;
}

/// The catalogue, and a note on it (or null): fetched now when it can be and its signature checks out (then kept),
/// else the one kept last time (checked again: it's only a file in your home folder), else the one this build came
/// with. keyring: the project's public key; when there's none, the build can't check, and says so.
public async GenericArray<Item> load_catalog (bool fetch_now, string keyring, string bundled, out string? note) {
    note = null;
    var cached = Path.build_filename (cache_dir (), "catalog.json");
    bool keyed = FileUtils.test (keyring, FileTest.IS_REGULAR);
    if (fetch_now) {
        try {
            var data = yield fetch (catalog_url ());
            Bytes? sig = null;
            try { sig = yield fetch (catalog_url () + ".sig"); } catch (Error e) { }
            string? bad = null;
            if (keyed) bad = sig == null ? "it isn't signed" : yield verify_signature (data.get_data (), sig.get_data (), keyring);
            if (bad != null) note = "The latest list wasn't used: " + bad + ".";
            else {
                var items = parse_catalog (bytes_text (data));         // only kept when it reads
                DirUtils.create_with_parents (cache_dir (), 0700);
                FileUtils.set_data (cached, data.get_data ());
                if (sig != null) FileUtils.set_data (cached + ".sig", sig.get_data ()); else FileUtils.remove (cached + ".sig");
                if (!keyed) note = "This build has no project key, so the list couldn't be checked.";
                return items;
            }
        } catch (Error e) {
            note = "Couldn't fetch the latest list (%s); showing the last one.".printf (e.message);
        }
    }
    try {
        uint8[] data;
        FileUtils.get_data (cached, out data);
        bool ok = !keyed;
        if (keyed && FileUtils.test (cached + ".sig", FileTest.EXISTS)) {
            uint8[] sig;
            FileUtils.get_data (cached + ".sig", out sig);
            ok = (yield verify_signature (data, sig, keyring)) == null;
        }
        if (ok) {
            var b = new StringBuilder.sized (data.length + 1);
            b.append_len ((string) data, data.length);
            return parse_catalog (b.str);
        }
    } catch (Error e) { }            // none kept, or damaged: the one this build came with
    try {
        string text;
        FileUtils.get_contents (bundled, out text);
        return parse_catalog (text);
    } catch (Error e) { }
    if (note == null) note = "The list of Crimson Banner software isn't available.";
    return new GenericArray<Item> ();
}

/// AppImageHub's programs: its list fetched when asked or when the one kept is over a day old, else the one kept.
public async GenericArray<Item> load_appimagehub (bool fetch_now, out string? note) {
    note = null;
    var cached = Path.build_filename (cache_dir (), "appimagehub.json");
    bool stale = true;
    try {
        var info = File.new_for_path (cached).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
        stale = new DateTime.now_utc ().difference (info.get_modification_date_time ()) > TimeSpan.DAY;
    } catch (Error e) { }
    string? text = null;
    if (fetch_now || stale) {
        try {
            text = bytes_text (yield fetch (APPIMAGEHUB_FEED));
            parse_appimagehub (text);                     // only kept when it reads
            DirUtils.create_with_parents (cache_dir (), 0700);
            FileUtils.set_contents (cached, text);
        } catch (Error e) {
            text = null;
            note = "Couldn't fetch AppImageHub's list (%s)%s".printf (e.message, FileUtils.test (cached, FileTest.EXISTS) ? "; showing the last one." : ".");
        }
    }
    try {
        if (text == null) FileUtils.get_contents (cached, out text);
        return parse_appimagehub (text);
    } catch (Error e) { return new GenericArray<Item> (); }
}

// ── the AUR ──

/// The AUR's packages matching the words (at least two letters), the best 60 with their licences and dependencies.
public async GenericArray<Item> aur_search (string words, Cancellable? cancel) throws Error {
    var found = parse_aur (bytes_text (yield fetch (aur_search_url (words), cancel)));
    rank_aur (found, words);
    string[] names = {};
    for (int i = 0; i < found.length && i < 60; i++) names += found[i].name;
    if (names.length == 0) return found;
    var info = parse_aur (bytes_text (yield fetch (aur_info_url (names), cancel)));
    rank_aur (info, words);
    return info;
}

/// One package's full record from the AUR (licence, dependencies), or null.
public async Item? aur_info (string name, Cancellable? cancel) {
    try {
        var list = parse_aur (bytes_text (yield fetch (aur_info_url ({ name }), cancel)));
        return list.length > 0 ? list[0] : null;
    } catch (Error e) { return null; }
}

/// A build script to read before anything is built: whose it is, why it's there, and the script.
public class Script : Object {
    public string name = "";
    public string why = "";
    public string text = "";
}

/// The PKGBUILD of a package on the AUR, or null when it has none (a name another package provides).
public async string? aur_pkgbuild (string name, Cancellable? cancel) {
    if (!aur_name_ok (name)) return null;
    try {
        var t = bytes_text (yield fetch (aur_pkgbuild_url (name), cancel));
        return t.contains ("pkgname") ? t : null;
    } catch (Error e) { return null; }
}

/// Everything that will be built to install `item` from the AUR: its own build script, those of the AUR packages it
/// needs (one level down; yay builds deeper ones too, and says so), and yay's own when yay has to be built first.
public async GenericArray<Script> review_scripts (Item item, bool with_yay, Cancellable? cancel, out string? note) {
    note = null;
    var list = new GenericArray<Script> ();
    var own = yield aur_pkgbuild (item.name, cancel);
    if (own == null) { note = "The AUR didn't give %s's build script.".printf (item.name); return list; }
    var s = new Script ();
    s.name = item.name; s.why = "The program"; s.text = own;
    list.add (s);
    Item? full = item;
    if (item.needs.length == 0) full = yield aur_info (item.name, cancel);
    if (full != null) {
        var deps = yield aur_only (full.needs.data);
        int shown = 0;
        foreach (var d in deps) {
            if (shown == 6) { note = "It needs more from the AUR than is shown here; yay builds those too."; break; }
            var t = yield aur_pkgbuild (d, cancel);
            if (t == null) continue;
            var x = new Script ();
            x.name = d; x.why = "Needed by " + item.name; x.text = t;
            list.add (x);
            shown++;
        }
    }
    if (with_yay) {
        var t = yield aur_pkgbuild ("yay", cancel);
        if (t != null) {
            var y = new Script ();
            y.name = "yay"; y.why = "Builds the others; set up first"; y.text = t;
            list.add (y);
        }
    }
    return list;
}

// ── pictures ──

private string picture_cache () { return Path.build_filename (cache_dir (), "software-pictures"); }

/// A picture from the web, kept (PNG and JPEG only): its file, or null.
public async string? fetch_picture (string url) {
    var name = Checksum.compute_for_string (ChecksumType.SHA256, url).substring (0, 24);
    var path = Path.build_filename (picture_cache (), name);
    if (FileUtils.test (path, FileTest.EXISTS)) return path;
    try {
        var bytes = yield fetch (url);
        unowned uint8[] d = bytes.get_data ();
        bool png = d.length > 8 && d[0] == 0x89 && d[1] == 'P';
        bool jpeg = d.length > 3 && d[0] == 0xFF && d[1] == 0xD8;
        if (!png && !jpeg) return null;
        DirUtils.create_with_parents (picture_cache (), 0700);
        FileUtils.set_data (path, d);
        return path;
    } catch (Error e) { return null; }
}

}
