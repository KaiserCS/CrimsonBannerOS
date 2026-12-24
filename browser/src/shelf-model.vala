// SPDX-License-Identifier: GPL-3.0-or-later
// Shelves: pages somebody picked, with a note on each, as one signed file that can be given to others. Links and words only, no copies
// of the pages. No window and no WebKit here (shelves.vala has those).
//
// The file: {"Format": 1, "Shelf": "{…}", "Key": …, "Signature": …}. The shelf is text inside it, so that what's signed is exactly what's
// there. The signature says that two shelves are from the same hand. It doesn't say whose: the name in it is only what they wrote.
namespace Online {

/// A shelf's page, before what it goes by.
public const string SHELF_URL = "redstar:shelf/";

public errordomain ShelfTrouble { UNREADABLE, FORGED }

public class ShelfPage : Object {
    public string url;
    public string title;
    public string note = "";
    public ShelfPage (string url, string title, string note = "") { this.url = url; this.title = title; this.note = note; }
}

public class PageShelf : Object {
    public const int MOST = 500;
    private const string SEAL = "Crimson Online shelf 1\n";
    public string id = Uuid.string_random ().replace ("-", "");
    public string name = "";
    public string by = "";
    public string about = "";
    public int64 made;
    public GenericArray<ShelfPage> pages = new GenericArray<ShelfPage> ();
    /// Who signed it, as their key; "" when nobody did.
    public string key = "";
    public bool mine;
    /// What it goes by on this computer.
    public string place = "";
    public string address { owned get { return SHELF_URL + place; } }
    public string day { owned get { return new DateTime.from_unix_local (made).format ("%e %B %Y").strip (); } }
    /// Eight letters and figures to compare with the person who gave it.
    public string sign {
        owned get {
            if (key == "") return "";
            var s = Checksum.compute_for_string (ChecksumType.SHA256, key).up ();
            return s.substring (0, 4) + " " + s.substring (4, 4);
        }
    }

    private static string cut (string s, int most) {
        var t = s.make_valid ().strip ();
        return t.char_count () > most ? t.substring (0, t.index_of_nth_char (most)) : t;
    }
    private static string text (Json.Object o, string name, int most) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (string) ? cut (n.get_string (), most) : "";
    }
    /// Only the web: a file from somebody else mustn't open anything on this computer.
    public static bool fits (string url) {
        var low = url.down ();
        return url.length <= 4096 && (low.has_prefix ("https://") || low.has_prefix ("http://")) && host (url) != "";
    }

    private string inside () {
        var list = new Json.Array ();
        foreach (var p in pages) {
            var o = new Json.Object ();
            o.set_string_member ("Address", p.url);
            o.set_string_member ("Title", p.title);
            if (p.note != "") o.set_string_member ("Note", p.note);
            list.add_object_element (o);
        }
        var s = new Json.Object ();
        s.set_string_member ("Id", id);
        s.set_string_member ("Name", name);
        s.set_string_member ("By", by);
        s.set_string_member ("About", about);
        s.set_int_member ("Made", made);
        s.set_array_member ("Pages", list);
        return written (s);
    }
    private static string written (Json.Object o) {
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        return Json.to_string (n, true);
    }

    /// As a file, signed when there's a key to do it with.
    public string to_file (Bytes? secret) throws Error {
        var words = inside ();
        var o = new Json.Object ();
        o.set_int_member ("Format", 1);
        o.set_string_member ("Shelf", words);
        if (secret != null) {
            var open = Keys.Soft.public_half (secret), signature = Keys.Soft.sign (secret, (SEAL + words).data);
            if (open == null || signature == null) throw new ShelfTrouble.UNREADABLE ("The key to sign with is broken.");
            o.set_string_member ("Key", Base64.encode (open.get_data ()));
            o.set_string_member ("Signature", Base64.encode (signature.get_data ()));
        }
        return written (o);
    }

    /// A file somebody gave, or one of the person's own. One whose signature isn't right is refused.
    public static PageShelf from_file (string given) throws Error {
        Json.Object? o = null;
        var p = new Json.Parser ();
        if (given.length <= 8 * 1024 * 1024) try {
            p.load_from_data (given);
            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT) o = p.get_root ().get_object ();
        } catch (Error e) { }
        if (o == null || !o.has_member ("Format") || o.get_member ("Shelf") == null) throw new ShelfTrouble.UNREADABLE ("It isn't a shelf.");
        if (o.get_member ("Format").get_value_type () != typeof (int64) || o.get_int_member ("Format") != 1) throw new ShelfTrouble.UNREADABLE ("It was made by a later version of Crimson Online.");
        var words = o.get_member ("Shelf").get_value_type () == typeof (string) ? o.get_string_member ("Shelf") : "";
        var s = new PageShelf ();
        s.key = text (o, "Key", 400);
        if (s.key != "" || o.has_member ("Signature")) {
            var signature = Base64.decode (text (o, "Signature", 400));
            if (!Keys.Soft.verify (new Bytes (Base64.decode (s.key)), (SEAL + words).data, signature)) throw new ShelfTrouble.FORGED ("It was changed after it was signed.");
        }
        Json.Object? q = null;
        var inner = new Json.Parser ();
        try {
            inner.load_from_data (words);
            if (inner.get_root () != null && inner.get_root ().get_node_type () == Json.NodeType.OBJECT) q = inner.get_root ().get_object ();
        } catch (Error e) { }
        if (q == null) throw new ShelfTrouble.UNREADABLE ("It isn't a shelf.");
        s.id = text (q, "Id", 64);
        s.name = text (q, "Name", 200);
        s.by = text (q, "By", 100);
        s.about = text (q, "About", 2000);
        var made = q.get_member ("Made");
        s.made = made != null && made.get_value_type () == typeof (int64) ? made.get_int ().clamp (0, 253402300799) : 0;
        var list = q.get_member ("Pages");
        if (list != null && list.get_node_type () == Json.NodeType.ARRAY) foreach (var n in list.get_array ().get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT || s.pages.length >= MOST) continue;
            var url = text (n.get_object (), "Address", 4096);
            if (fits (url)) s.pages.add (new ShelfPage (url, text (n.get_object (), "Title", 300), text (n.get_object (), "Note", 2000)));
        }
        if (s.id == "" || s.name == "" || s.pages.length == 0) throw new ShelfTrouble.UNREADABLE ("There's nothing on it.");
        return s;
    }
}

/// The shelves on this computer, each in a file of its own: the person's, and those they were given, as they came.
public class ShelfRack : Object {
    public string dir { get; construct; }
    private GenericArray<PageShelf>? known;
    public ShelfRack (string dir) { Object (dir: dir); }

    /// The person's first, then the rest, each newest first.
    public GenericArray<PageShelf> all () {
        if (known != null) return known;
        known = new GenericArray<PageShelf> ();
        try {
            var d = Dir.open (dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) {
                if (!n.has_suffix (".crimsonshelf")) continue;
                try {
                    string words;
                    FileUtils.get_contents (Path.build_filename (dir, n), out words);
                    var s = PageShelf.from_file (words);
                    s.place = n.substring (0, n.length - ".crimsonshelf".length);
                    s.mine = n.has_prefix ("mine-");
                    known.add (s);
                } catch (Error e) { printerr ("online: the shelf %s: %s\n", n, e.message); }
            }
        } catch (Error e) { }           // none yet
        sort ();
        return known;
    }
    private void sort () { known.sort ((a, b) => a.mine != b.mine ? (a.mine ? -1 : 1) : a.made > b.made ? -1 : a.made < b.made ? 1 : strcmp (a.place, b.place)); }

    public PageShelf? find (string place) {
        foreach (var s in all ()) if (s.place == place) return s;
        return null;
    }

    /// Another by the same hand, to know them by.
    public PageShelf? same_hand (PageShelf one) {
        if (one.key != "") foreach (var s in all ()) if (s.key == one.key && s.place != one.place) return s;
        return null;
    }

    /// The person's own, new or changed.
    public void save (PageShelf s) throws Error {
        s.mine = true;
        s.made = get_real_time () / 1000000;
        s.place = "mine-" + s.id;
        put (s, s.to_file (null));
    }

    /// One they were given goes in as it came. It takes the place of an earlier one only when that's by the same hand.
    public PageShelf take (string words) throws Error {
        var s = PageShelf.from_file (words);
        s.place = place_for (s);
        put (s, words);
        return s;
    }
    public static string place_for (PageShelf s) { return "given-" + Checksum.compute_for_string (ChecksumType.SHA256, s.id + "\n" + s.key).substring (0, 24); }

    private void put (PageShelf s, string words) throws Error {
        var list = all ();
        DirUtils.create_with_parents (dir, 0700);
        var file = file_of (s);
        FileUtils.set_contents_full (file, words, -1, FileSetContentsFlags.CONSISTENT, 0600);
        FileUtils.chmod (file, 0600);
        for (int i = list.length - 1; i >= 0; i--) if (list[i].place == s.place) list.remove_index (i);
        list.add (s);
        sort ();
    }
    private string file_of (PageShelf s) { return Path.build_filename (dir, s.place + ".crimsonshelf"); }

    public void remove (PageShelf s) {
        FileUtils.unlink (file_of (s));
        all ().remove (s);
    }
}

}
