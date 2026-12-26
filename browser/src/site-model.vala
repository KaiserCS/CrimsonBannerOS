// SPDX-License-Identifier: GPL-3.0-or-later
// Signed sites: a folder of web pages as one file that says whose it is, to be given to others and passed on by them. It's the first
// step of the intranet (SITES.md). No window and no WebKit here (sites.vala has those).
//
// The file is a zip, so it can be opened without this browser: site.json, then the pages under pages/. site.json is
// {"Format": 1, "Site": "{…}", "Key": …, "Signature": …}. Site is text inside it, so that what's signed is exactly what's there, and has
// the size and SHA-256 of every page. The key is the one its publisher has in Messenger (Ed25519), which the members' directory
// puts a name to.
namespace Online {

public const string SITE_SCHEME = "crimson-site";

public errordomain SiteTrouble { UNREADABLE, FORGED, TOO_BIG, OLDER, NO_KEY, NO_PAGES }

public class SitePart : Object {
    public string path;
    public int64 size;
    public string sum;
    public SitePart (string path, int64 size, string sum) { this.path = path; this.size = size; this.sum = sum; }
}

/// Who somebody is in Messenger: this person with their key, and the names in the committee's directory. Messenger checked the
/// directory's signature when it took it in. Only read here, never written.
public class Members : Object {
    public string name { get; private set; default = ""; }
    /// This person's public key; "" without one.
    public string key { get; private set; default = ""; }
    private uint8[] secret = {};
    private HashTable<string, string> names = new HashTable<string, string> (str_hash, str_equal);

    public Members (string dir) {
        var me = read (Path.build_filename (dir, "identity.json"));
        if (me != null) {
            var s = Base64.decode (SignedSite.text (me, "sign_secret", 100));
            var open = Keys.Member.public_half (s);
            if (open != null) {
                secret = s;
                key = Base64.encode (open.get_data ());
                name = SignedSite.text (me, "name", 80);
            }
        }
        var list = read (Path.build_filename (dir, "directory.json"));
        var all = list != null && SignedSite.text (list, "kind", 40) == "crimson-directory" ? list.get_member ("members") : null;
        if (all != null && all.get_node_type () == Json.NodeType.ARRAY) foreach (var n in all.get_array ().get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            // a member's invite code: CB1: and their card, in base64 as addresses have it
            var code = SignedSite.text (n.get_object (), "code", 8000);
            if (!code.has_prefix ("CB1:")) continue;
            var packed = code.substring (4).replace ("-", "+").replace ("_", "/");
            while (packed.length % 4 != 0) packed += "=";
            var bytes = Base64.decode (packed);
            bytes += 0;
            var card = SignedSite.object (((string) bytes).make_valid ());
            if (card != null && SignedSite.text (card, "sign", 100) != "") names[SignedSite.text (card, "sign", 100)] = SignedSite.text (card, "name", 80);
        }
    }

    private static Json.Object? read (string path) {
        string words;
        try { FileUtils.get_contents (path, out words); } catch (Error e) { return null; }
        return SignedSite.object (words);
    }

    /// Their name in the directory; null when they aren't in it.
    public string? known (string key) { return names[key]; }
    /// Somebody else in the directory goes by this name.
    public bool taken (string name, string key) {
        var low = name.casefold ();
        foreach (var k in names.get_keys ()) if (k != key && names[k].casefold () == low) return true;
        return false;
    }
    public Bytes? sign (string words) { return secret.length > 0 ? Keys.Member.sign (secret, words.data) : null; }
}

public class SignedSite : Object {
    /// 2 GB, for video and sound. (A zip that's read as one array can't be bigger.)
    public const int64 MOST_BYTES = 2000 << 20;
    /// A part that's packed has to be unpacked in memory. Those we make never are.
    private const int64 MOST_PACKED = 100 << 20;
    /// Bigger parts are looked through once, not each time they're shown.
    public const int64 BIG = 8 << 20;
    public const int MOST_FILES = 2000;
    private const string SEAL = "Crimson Banner site 1\n";

    public string id = Uuid.string_random ().replace ("-", "");
    public string name = "";
    public string about = "";
    /// The name its publisher gives themselves. Only the directory's can be relied on.
    public string by = "";
    /// When this edition was made, in seconds. A later one takes its place.
    public int64 made;
    public GenericArray<SitePart> parts = new GenericArray<SitePart> ();
    public string key = "";
    private Ext.ZipRead? zip;
    private GenericSet<string> looked = new GenericSet<string> (str_hash, str_equal);

    /// What it's called by: made of its publisher's key and its own number, so nobody else can have it.
    public string address { owned get { return Checksum.compute_for_string (ChecksumType.SHA256, SEAL + id + "\n" + key).substring (0, 40); } }
    public string uri { owned get { return SITE_SCHEME + "://" + address + "/"; } }
    public string day { owned get { return new DateTime.from_unix_local (made).format ("%e %B %Y").strip (); } }
    /// Its publisher took it down: an edition with nothing in it.
    public bool withdrawn { get { return parts.length == 0; } }
    public int64 size { get { int64 n = 0; foreach (var p in parts) n += p.size; return n; } }
    /// The key in short, to compare with its owner. The same words as Messenger shows for it.
    public string words { owned get { return words_of (key); } }
    public static string words_of (string key) {
        var h = Checksum.compute_for_data (ChecksumType.SHA256, Base64.decode (key)).up ();
        return "%s %s %s %s".printf (h.substring (0, 4), h.substring (4, 4), h.substring (8, 4), h.substring (12, 4));
    }

    // ── reading ──

    internal static Json.Object? object (string words) {
        try {
            var p = new Json.Parser ();
            p.load_from_data (words);
            return p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT ? p.get_root ().get_object () : null;
        } catch (Error e) { return null; }
    }
    internal static string text (Json.Object o, string name, int most) {
        var n = o.get_member (name);
        if (n == null || n.get_value_type () != typeof (string)) return "";
        var t = n.get_string ().make_valid ().strip ();
        return t.char_count () > most ? t.substring (0, t.index_of_nth_char (most)) : t;
    }
    internal static int64 number (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (int64) ? n.get_int () : -1;
    }
    private static bool hex (string s, int length) {
        if (s.length != length) return false;
        for (int i = 0; i < length; i++) if (!(s[i].isdigit () || s[i] >= 'a' && s[i] <= 'f')) return false;
        return true;
    }

    /// Opens one, whose signature must be right. Its pages are checked as they're read, or all at once by `check`.
    public static SignedSite open (string path) throws Error {
        Ext.ZipRead zip;
        Json.Object? o = null;
        try {
            zip = new Ext.ZipRead (path, MOST_BYTES + (4 << 20));
            var bytes = zip.read ("site.json");
            bytes += 0;
            o = object (((string) bytes).make_valid ());
        }
        catch (Ext.PackageError.TOO_BIG e) { throw new SiteTrouble.TOO_BIG ("It's too big to be a site."); }
        catch (Ext.PackageError e) { throw new SiteTrouble.UNREADABLE ("It isn't a site, or it's damaged."); }
        if (o == null || number (o, "Format") < 1) throw new SiteTrouble.UNREADABLE ("It isn't a site.");
        if (number (o, "Format") != 1) throw new SiteTrouble.UNREADABLE ("It was made by a later version of Crimson Online.");
        var node = o.get_member ("Site");
        var inside = node != null && node.get_value_type () == typeof (string) ? node.get_string () : "";
        var s = new SignedSite ();
        s.key = text (o, "Key", 100);
        var open = Base64.decode (s.key);
        // (one way only to write a key: its address is made of it)
        if (Base64.encode (open) != s.key || !Keys.Member.verify (open, (SEAL + inside).data, Base64.decode (text (o, "Signature", 200))))
            throw new SiteTrouble.FORGED ("It isn't signed, or it was changed after it was signed.");
        var q = object (inside);
        if (q == null) throw new SiteTrouble.UNREADABLE ("It isn't a site.");
        s.id = text (q, "Id", 64);
        s.name = text (q, "Name", 200);
        s.about = text (q, "About", 2000);
        s.by = text (q, "By", 80);
        s.made = number (q, "Made");
        if (!hex (s.id, 32) || s.name == "" || s.made < 0 || s.made > 253402300799) throw new SiteTrouble.UNREADABLE ("It isn't a site.");
        var list = q.get_member ("Files");
        if (list == null || list.get_node_type () != Json.NodeType.ARRAY) throw new SiteTrouble.UNREADABLE ("It isn't a site.");
        if (list.get_array ().get_length () > MOST_FILES) throw new SiteTrouble.TOO_BIG ("There are too many files in it.");
        int64 all = 0;
        foreach (var n in list.get_array ().get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) throw new SiteTrouble.UNREADABLE ("It isn't a site.");
            var f = n.get_object ();
            var p = new SitePart (text (f, "Path", 1000), number (f, "Size"), text (f, "Sha256", 64));
            if (!Ext.ZipRead.safe (p.path, p.path.length) || p.size < 0 || p.size > MOST_BYTES || !hex (p.sum, 64) || s.part (p.path) != null)
                throw new SiteTrouble.UNREADABLE ("It has a file that isn't allowed.");
            all += p.size;
            s.parts.add (p);
        }
        if (all > MOST_BYTES) throw new SiteTrouble.TOO_BIG ("There's too much in it.");
        if (!s.withdrawn && s.front () == null) throw new SiteTrouble.NO_PAGES ("It has no front page.");
        // nothing goes along that its publisher didn't sign
        if (zip.count != s.parts.length + 1) throw new SiteTrouble.FORGED ("Something was added to it after it was signed.");
        s.zip = zip;
        return s;
    }

    private SitePart? part (string path) {
        foreach (var p in parts) if (p.path == path) return p;
        return null;
    }
    private SitePart? front () { return part ("index.html") ?? part ("index.htm"); }

    /// The part an address in it asks for (its path, as addresses have it); null when there's none.
    public SitePart? at (string path) {
        var name = Uri.unescape_string (path);
        if (name == null) return null;
        while (name.has_prefix ("/")) name = name.substring (1);
        if (name == "") return front ();
        if (name.has_suffix ("/")) return part (name + "index.html") ?? part (name + "index.htm");
        return part (name);
    }

    /// A part as it was signed. Not a copy of it, but the place in the file, however big it is.
    public Bytes read (SitePart p) throws Error {
        Bytes? got;
        try {
            got = zip.stored ("pages/" + p.path);
            if (got == null) {
                if (p.size > MOST_PACKED) throw new SiteTrouble.TOO_BIG ("It has a packed file that's too big.");
                got = new Bytes.take (zip.read ("pages/" + p.path));
            }
        } catch (Ext.PackageError e) { throw new SiteTrouble.UNREADABLE ("It's damaged."); }
        if (got.length != p.size) throw new SiteTrouble.FORGED ("It was changed after it was signed.");
        lock (looked) { if (p.size > BIG && looked.contains (p.path)) return got; }
        var sum = new Checksum (ChecksumType.SHA256);
        for (size_t at = 0; at < got.length; at += 1 << 20) {
            var some = got.slice (at, size_t.min (at + (1 << 20), got.length));
            sum.update (some.get_data (), some.length);
        }
        if (sum.get_string () != p.sum) throw new SiteTrouble.FORGED ("It was changed after it was signed.");
        lock (looked) { looked.add (p.path); }
        return got;
    }
    /// It would take a while to read: it's big, and hasn't been looked through yet.
    public bool slow (SitePart p) { lock (looked) { return p.size > BIG && !looked.contains (p.path); } }
    public void check () throws Error { foreach (var p in parts) read (p); }

    // ── making ──

    /// What a folder has for a site, without what's hidden, links to elsewhere, and scripts, which don't run in one.
    public static GenericArray<string> gather (string folder, out int left_out, out int64 size) throws Error {
        var found = new GenericArray<string> ();
        left_out = 0;
        size = 0;
        walk (folder, "", found, ref left_out, ref size);
        found.sort (strcmp);
        if (!found.find_with_equal_func ("index.html", str_equal) && !found.find_with_equal_func ("index.htm", str_equal))
            throw new SiteTrouble.NO_PAGES ("There's no index.html in that folder. It's the page a site opens on.");
        return found;
    }
    private static void walk (string folder, string under, GenericArray<string> found, ref int left_out, ref int64 size) throws Error {
        var d = Dir.open (Path.build_filename (folder, under));
        unowned string? n;
        while ((n = d.read_name ()) != null) {
            var path = under + n;
            var full = Path.build_filename (folder, path);
            var low = n.down ();
            Posix.Stat st;
            if (Posix.lstat (full, out st) != 0) continue;
            if (n.has_prefix (".") || Posix.S_ISLNK (st.st_mode) || low.has_suffix (".js") || low.has_suffix (".mjs") || low.has_suffix (".wasm") || path != path.strip () || !Ext.ZipRead.safe (path, path.length)) { left_out++; continue; }
            if (Posix.S_ISDIR (st.st_mode)) { walk (folder, path + "/", found, ref left_out, ref size); continue; }
            if (!Posix.S_ISREG (st.st_mode)) { left_out++; continue; }
            size += st.st_size;
            found.add (path);
            if (found.length > MOST_FILES) throw new SiteTrouble.TOO_BIG ("There are more than %d files in that folder.".printf (MOST_FILES));
            if (size > MOST_BYTES) throw new SiteTrouble.TOO_BIG ("There's more than %d MB in that folder.".printf ((int) (MOST_BYTES >> 20)));
        }
    }

    /// The site as a file at `to`, signed. `folder` null: an edition with nothing in it, which takes the site down. The files are read
    /// twice, for what's signed goes before them, and never all at once.
    public void pack (string? folder, Members me, string to) throws Error {
        key = me.key;
        by = me.name;
        parts = new GenericArray<SitePart> ();
        var list = new Json.Array ();
        uint32[] sums = {};
        if (folder != null) {
            int left_out;
            int64 size, all = 0;
            foreach (var path in gather (folder, out left_out, out size)) {
                uint32 crc;
                var p = measure (folder, path, out crc);
                all += p.size;
                if (all > MOST_BYTES) throw new SiteTrouble.TOO_BIG ("There's too much in that folder.");
                parts.add (p);
                sums += crc;
                var f = new Json.Object ();
                f.set_string_member ("Path", p.path);
                f.set_int_member ("Size", p.size);
                f.set_string_member ("Sha256", p.sum);
                list.add_object_element (f);
            }
        }
        var s = new Json.Object ();
        s.set_string_member ("Id", id);
        s.set_string_member ("Name", name);
        s.set_string_member ("About", about);
        s.set_string_member ("By", by);
        s.set_int_member ("Made", made);
        s.set_array_member ("Files", list);
        var inside = written (s);
        var signature = me.sign (SEAL + inside);
        if (signature == null) throw new SiteTrouble.NO_KEY ("There's no key to sign with.");
        var o = new Json.Object ();
        o.set_int_member ("Format", 1);
        o.set_string_member ("Site", inside);
        o.set_string_member ("Key", key);
        o.set_string_member ("Signature", Base64.encode (signature.get_data ()));
        var file = File.new_for_path (to).replace (null, false, FileCreateFlags.PRIVATE);
        var pages = new ZipStore.into (file);
        pages.add ("site.json", written (o).data);
        for (int i = 0; i < parts.length; i++) {
            var again = new Checksum (ChecksumType.SHA256);
            pages.copy ("pages/" + parts[i].path, sums[i], parts[i].size, File.new_for_path (Path.build_filename (folder, parts[i].path)).read (), again);
            if (again.get_string () != parts[i].sum) throw new SiteTrouble.UNREADABLE ("“%s” changed while the site was being made.".printf (parts[i].path));
        }
        file.write_all (pages.finish ().get_data (), null);
        file.close ();
    }

    private static SitePart measure (string folder, string path, out uint32 crc) throws Error {
        var from = File.new_for_path (Path.build_filename (folder, path)).read ();
        var sum = new Checksum (ChecksumType.SHA256);
        var some = new uint8[1 << 18];
        int64 size = 0;
        crc = 0;
        ssize_t n;
        while ((n = from.read (some)) > 0) {
            sum.update (some, n);
            crc = ZipStore.crc (some[0:n], crc);
            size += n;
            if (size > MOST_BYTES) throw new SiteTrouble.TOO_BIG ("There's too much in that folder.");
        }
        return new SitePart (path, size, sum.get_string ());
    }
    private static string written (Json.Object o) {
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        return Json.to_string (n, true);
    }
}

/// One part of the hub's listing, by who publishes the sites in it. Without an id it's a placeholder, for a part still to be decided.
public class HubPart : Object {
    public string id;
    public string name;
    public int64 sites;
}

/// The intranet's hub: a folder of pages. It comes with the browser, and the system's own packages vouch for it in place of a signature.
/// A newer one is fetched when there is one (hub-news.vala).
/// It's at an address no signed site can have (those are 40 figures).
public class HubFolder : Object {
    public const string URI = SITE_SCHEME + "://hub/";
    public string dir { get; construct; }
    public HubFolder (string dir) { Object (dir: dir); }

    public static bool has (string? url) { return url != null && url.has_prefix (URI); }
    public bool here { get { return at ("") != null; } }

    /// The file a path in an address asks for; null when there's none.
    public string? at (string path) {
        var name = Uri.unescape_string (path);
        if (name == null) return null;
        while (name.has_prefix ("/")) name = name.substring (1);
        if (name == "") name = "index.html";
        if (!Ext.ZipRead.safe (name, name.length)) return null;
        var full = Path.build_filename (dir, name);
        return FileUtils.test (full, FileTest.IS_REGULAR) ? full : null;
    }

    private Json.Object? listing () {
        string words;
        try { FileUtils.get_contents (Path.build_filename (dir, "listing.json"), out words); } catch (Error e) { return null; }
        return SignedSite.object (words);
    }

    /// When it was made; 0 when it isn't there, or doesn't say.
    public int64 made { get { var o = listing (); return o != null ? int64.max (0, SignedSite.number (o, "Made")) : 0; } }

    /// What its listing has in each part, as tools/intranet-hub.py counted it.
    public GenericArray<HubPart> parts () {
        var all = new GenericArray<HubPart> ();
        var o = listing ();
        var list = o != null ? o.get_member ("Parts") : null;
        if (list == null || list.get_node_type () != Json.NodeType.ARRAY) return all;
        foreach (var n in list.get_array ().get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var p = new HubPart ();
            p.id = SignedSite.text (n.get_object (), "Id", 40);
            p.name = SignedSite.text (n.get_object (), "Name", 60);
            p.sites = int64.max (0, SignedSite.number (n.get_object (), "Sites"));
            if (p.name != "") all.add (p);
        }
        return all;
    }
}

/// The sites on this computer, each as the file it came in, so that it can be passed on. The person's own have the folder they're made
/// from in mine.json.
public class SiteStand : Object {
    public string dir { get; construct; }
    private GenericArray<SignedSite>? known;
    private HashTable<string, string> folders = new HashTable<string, string> (str_hash, str_equal);
    public SiteStand (string dir) { Object (dir: dir); }

    public GenericArray<SignedSite> all () {
        if (known != null) return known;
        known = new GenericArray<SignedSite> ();
        try {
            var d = Dir.open (dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) {
                if (n.has_prefix (".") || !n.has_suffix (".crimsonsite")) continue;
                try {
                    var s = SignedSite.open (Path.build_filename (dir, n));
                    if (n == s.address + ".crimsonsite") known.add (s);
                } catch (Error e) { printerr ("online: the site %s: %s\n", n, e.message); }
            }
        } catch (Error e) { }           // none yet
        string words;
        try {
            FileUtils.get_contents (mine_file (), out words);
            var o = SignedSite.object (words);
            if (o != null) foreach (unowned string a in o.get_members ()) folders[a] = SignedSite.text (o, a, 4096);
        } catch (Error e) { }
        sort ();
        return known;
    }
    private void sort () { known.sort ((a, b) => a.name.collate (b.name) != 0 ? a.name.collate (b.name) : strcmp (a.address, b.address)); }
    private string mine_file () { return Path.build_filename (dir, "mine.json"); }

    public SignedSite? find (string address) {
        foreach (var s in all ()) if (s.address == address) return s;
        return null;
    }
    public string file_of (SignedSite s) { return Path.build_filename (dir, s.address + ".crimsonsite"); }
    /// The folder it's made from; null when it isn't the person's own.
    public string? folder_of (SignedSite s) { all (); return folders[s.address]; }

    /// One somebody gave. All of it is checked, on a copy of ours that can't change meanwhile. An older edition than the one here is refused.
    public async SignedSite take (string path) throws Error {
        make_room ();
        var temp = Path.build_filename (dir, ".coming-" + Uuid.string_random ());
        return yield bring (temp, () => {
            var from = File.new_for_path (path).read ();
            if (from.query_info (FileAttribute.STANDARD_SIZE).get_size () > SignedSite.MOST_BYTES + (4 << 20)) throw new SiteTrouble.TOO_BIG ("It's too big to be a site.");
            var to = File.new_for_path (temp).create (FileCreateFlags.PRIVATE);
            to.splice (from, OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET);
        });
    }

    /// The person's own, new or changed, from `folder`.
    public async SignedSite publish (SignedSite s, string folder, Members me) throws Error {
        s.key = me.key;
        var before = find (s.address);
        s.made = int64.max (get_real_time () / 1000000, before != null ? before.made + 1 : 0);      // (whatever the clock says, it's a later one)
        make_room ();
        var temp = Path.build_filename (dir, ".coming-" + Uuid.string_random ());
        var done = yield bring (temp, () => s.pack (folder, me, temp));
        folders[done.address] = folder;
        save_folders ();
        return done;
    }

    private delegate void Work () throws Error;

    /// Has `make` put a site's file at `temp`, looks through all of it, and takes it in. A big one takes a while, so that's beside the window.
    private async SignedSite bring (string temp, owned Work make) throws Error {
        SignedSite? s = null;
        Error? wrong = null;
        SourceFunc back = bring.callback;
        new Thread<void> ("site", () => {
            try {
                make ();
                s = SignedSite.open (temp);
                s.check ();
            } catch (Error e) { wrong = e; }
            Idle.add ((owned) back);
        });
        yield;
        try {
            if (wrong != null) throw wrong;
            settle (s, temp);
            return s;
        } catch (Error e) {
            FileUtils.unlink (temp);
            throw e;
        }
    }

    private void make_room () throws Error {
        all ();
        if (DirUtils.create_with_parents (dir, 0700) != 0) throw new FileError.FAILED ("%s", strerror (errno));
    }

    private void settle (SignedSite s, string temp) throws Error {
        var before = find (s.address);
        if (before != null && before.made > s.made) throw new SiteTrouble.OLDER ("You have a newer edition of “%s”, of %s.".printf (before.name, before.day));
        if (FileUtils.rename (temp, file_of (s)) != 0) throw new FileError.FAILED ("%s", strerror (errno));
        if (before != null) known.remove (before);
        known.add (s);
        sort ();
    }

    private void save_folders () throws Error {
        var o = new Json.Object ();
        foreach (var a in folders.get_keys ()) o.set_string_member (a, folders[a]);
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        FileUtils.set_contents_full (mine_file (), Json.to_string (n, true), -1, FileSetContentsFlags.CONSISTENT, 0600);
    }

    public void remove (SignedSite s) throws Error {
        FileUtils.unlink (file_of (s));
        all ().remove (s);
        if (folders.remove (s.address)) save_folders ();
    }
}

}
