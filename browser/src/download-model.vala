// SPDX-License-Identifier: GPL-3.0-or-later
// Downloads that haven't finished: what's needed to go on with each, and the file that remembers them. No window and no WebKit here.
namespace Online {

/// A file on its way.
public class Unfinished : Object {
    public string[] urls = {};      // where it was asked for, then where that led
    public string referer = "";
    public string path = "";        // what it will be
    public string part = "";        // what has come so far
    public string etag = "";
    public string modified = "";
    public string kind = "";        // the MIME type
    public int64 total = 0;         // 0: the site didn't say
    public bool ranges = false;     // the site sends a file from the middle, and says which version it is
    public string room = "";        // the room it was asked for in (rooms.vala): whose cookies go with it
    public bool secret = false;     // from a private window: never remembered

    public int64 have {
        get {
            Posix.Stat s = {};
            return part != "" && Posix.lstat (part, out s) == 0 && Posix.S_ISREG (s.st_mode) ? (int64) s.st_size : 0;
        }
    }
    public bool can_restart { get { return urls.length > 0; } }
    public bool can_resume { get { return can_restart && ranges && have > 0; } }

    /// What tells the site which version we have part of. A weak tag ("W/") won't do: it allows other bytes.
    public string version () { return etag != "" && !etag.has_prefix ("W/") ? etag : modified; }

    /// What the site said with the file. `coded`: it's squeezed on the way, so its places aren't the file's.
    public void learn (int64 length, string? kind, string? etag, string? modified, string? ranges, bool coded) {
        total = coded || length < 0 ? 0 : length;
        this.kind = kind ?? "";
        this.etag = etag ?? "";
        this.modified = modified ?? "";
        this.ranges = !coded && total > 0 && version () != "" && (ranges ?? "").down ().strip () != "none";
    }

    /// Everything that's on its way has come.
    public bool whole () { return total <= 0 || have == total; }
}

/// What an extension asked for with a file it saves (ext-saves.vala).
public class Wish : Object {
    /// Under the Downloads folder, with folders of its own or without. "" for whatever the site calls it.
    public string name = "";
    /// Its maker's name for itself.
    public string by = "";
    /// The person is asked where it goes.
    public bool ask;
    /// Its row in the browser's list is there.
    public signal void row_made (Object row);

    /// A name it may have there, or an error: never a way out of the folder, and never a hidden file.
    public static string clean (string? wanted) throws Error {
        if (wanted == null || wanted == "") return "";
        if (!wanted.validate () || wanted.has_prefix ("/")) throw new IOError.INVALID_FILENAME ("filename must be a relative path");
        string[] parts = {};
        foreach (var part in wanted.split ("/")) {
            if (part == "") continue;
            if (part == ".." || part == ".") throw new IOError.INVALID_FILENAME ("filename must not contain back-references (..)");
            var b = new StringBuilder ();
            unichar c;
            for (int i = 0; part.get_next_char (ref i, out c);) {
                if (b.len > 180) break;
                b.append_unichar (c.iscntrl () || c == '\\' ? '_' : c);
            }
            // a long name keeps what says its kind
            var dot = part.last_index_of (".");
            if (b.len > 180 && dot > 0 && part.length - dot <= 12 && part.substring (dot).validate ()) b.append (part.substring (dot));
            var clean = b.str.strip ();
            if (clean.has_prefix (".")) clean = "_" + clean.substring (1);
            if (clean == "") clean = "_";
            parts += clean;
        }
        if (parts.length == 0 || parts.length > 12 || wanted.has_suffix ("/")) throw new IOError.INVALID_FILENAME ("filename must name a file");
        return string.joinv ("/", parts);
    }
}

/// How one download stands, for the browser's button on the taskbar. OVER: done, cancelled, or not started again since last time.
public enum Going { OVER, UNDER_WAY, PAUSED, FAILED }

/// What the button shows for all of them.
public struct Standing {
    public Going state;
    public double part;         // of 1, or -1 when no site says how much there is
    public string words;
}

/// Those under way come first, then one that failed, then those the person paused. `parts` below 0: nobody knows.
/// The one with the most left to do says how far.
public Standing add_up (Going[] states, double[] parts) {
    Standing all = { Going.OVER, -1, "" };
    foreach (var wanted in new Going[] { Going.UNDER_WAY, Going.FAILED, Going.PAUSED }) {
        int n = 0;
        for (int i = 0; i < states.length; i++) {
            if (states[i] != wanted) continue;
            n++;
            if (parts[i] >= 0 && (all.part < 0 || parts[i] < all.part)) all.part = parts[i];
        }
        if (n == 0) continue;
        all.state = wanted;
        var far = all.part >= 0 ? "%d%%".printf ((int) (all.part * 100)) : "";
        if (wanted == Going.UNDER_WAY) all.words = (n == 1 ? "Downloading" : "Downloading %d files".printf (n)) + (far != "" ? ", " + far : "");
        else if (wanted == Going.FAILED) all.words = n == 1 ? "A download stopped" : "%d downloads stopped".printf (n);
        else all.words = "Paused" + (far != "" ? " at " + far : "");
        return all;
    }
    return all;
}

public enum Reply { GOES_ON, FROM_THE_START, HAVE_ALL, NOT_IT, REFUSED }

/// What an answer to "the rest, please" means. `range` is its Content-Range.
public Reply judge (Unfinished u, int64 have, uint status, string? range, string? etag, string? kind) {
    var page = (kind ?? "").has_prefix ("text/html") && u.kind != "" && !u.kind.has_prefix ("text/html");
    if (status == 206) {
        int64 first = -1, last = -1, total = -1;
        if (have <= 0 || !read_range (range, out first, out last, out total)) return Reply.REFUSED;
        if (etag != null && u.etag != "" && etag != u.etag) return Reply.NOT_IT;
        return first == have && last >= first && (total < 0 || total == u.total) ? Reply.GOES_ON : Reply.NOT_IT;
    }
    if (status == 416) {
        int64 first, last, total;
        read_range (range, out first, out last, out total);
        return have > 0 && total == have && have == u.total ? Reply.HAVE_ALL : Reply.NOT_IT;
    }
    if (status == 200) return page ? Reply.REFUSED : Reply.FROM_THE_START;
    return Reply.REFUSED;
}

/// "bytes 5-9/10", or "bytes */10". What isn't said is -1.
public bool read_range (string? range, out int64 first, out int64 last, out int64 total) {
    first = last = total = -1;
    var said = (range ?? "").strip ().down ();
    if (!said.has_prefix ("bytes ")) return false;
    var two = said.substring (6).split ("/");
    if (two.length != 2) return false;
    total = number (two[1]);
    var ends = two[0].split ("-");
    if (total < 0 && two[1] != "*" || ends.length != 2) return false;
    first = number (ends[0]);
    last = number (ends[1]);
    return first >= 0 && last >= 0;
}

private int64 number (string s) {
    if (s.length < 1 || s.length > 18) return -1;
    for (int i = 0; i < s.length; i++) if (!s[i].isdigit ()) return -1;
    return int64.parse (s);
}

/// The unfinished ones, in a file only the person can read.
public class UnfinishedList : Object {
    public string file { get; construct; }
    public GenericArray<Unfinished> all = new GenericArray<Unfinished> ();

    public UnfinishedList (string file) { Object (file: file); }

    public void load () {
        var p = new Json.Parser ();
        try { p.load_from_file (file); } catch (Error e) { return; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return;
        root.get_array ().foreach_element ((a, i, n) => {
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var o = n.get_object ();
            var u = new Unfinished ();
            u.part = text (o, "part");
            // (only what we named ourselves is ever deleted)
            if (!Path.is_absolute (u.part) || !Path.get_basename (u.part).has_prefix (".crimson-") || !u.part.has_suffix (".part")) return;
            u.path = text (o, "path");
            string[] urls = {};
            foreach (var k in new string[] { "url", "led-to" }) if (text (o, k) != "") urls += text (o, k);
            u.urls = urls;
            u.referer = text (o, "referer");
            u.etag = text (o, "etag");
            u.modified = text (o, "modified");
            u.kind = text (o, "type");
            u.room = text (o, "room");
            u.total = int64.parse (text (o, "total"));
            u.ranges = text (o, "ranges") == "yes";
            if (u.urls.length == 0 || !Path.is_absolute (u.path)) { FileUtils.unlink (u.part); return; }     // a private window's
            tidy (u);
            if (u.have > 0) all.add (u);
        });
        save ();
    }

    /// WebKit's own name for the same bytes, and the empty file that keeps the place, are left behind when it's cut short.
    private static void tidy (Unfinished u) {
        Posix.Stat ours = {}, its = {};
        var other = u.path + ".wkdownload";
        if (Posix.lstat (u.part, out ours) == 0 && Posix.lstat (other, out its) == 0 && ours.st_ino == its.st_ino && ours.st_dev == its.st_dev) FileUtils.unlink (other);
        if (Posix.lstat (u.path, out its) == 0 && Posix.S_ISREG (its.st_mode) && its.st_size == 0) FileUtils.unlink (u.path);
    }

    private static string text (Json.Object o, string k) {
        var n = o.get_member (k);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }

    public void add (Unfinished u) { if (!all.find (u)) all.add (u); save (); }
    public void remove (Unfinished u) { if (all.remove (u)) save (); }

    public void save () {
        if (all.length == 0) { FileUtils.unlink (file); return; }
        var b = new Json.Builder ();
        b.begin_array ();
        foreach (var u in all) {
            b.begin_object ();
            put (b, "part", u.part);
            if (!u.secret) {
                put (b, "path", u.path);
                if (u.urls.length > 0) put (b, "url", u.urls[0]);
                if (u.urls.length > 1) put (b, "led-to", u.urls[1]);
                put (b, "referer", u.referer);
                put (b, "etag", u.etag);
                put (b, "modified", u.modified);
                put (b, "type", u.kind);
                if (u.room != "") put (b, "room", u.room);
                put (b, "total", u.total.to_string ());
                put (b, "ranges", u.ranges ? "yes" : "no");
            }
            b.end_object ();
        }
        b.end_array ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        g.pretty = true;
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        try { FileUtils.set_contents_full (file, g.to_data (null), -1, FileSetContentsFlags.CONSISTENT, 0600); }
        catch (Error e) { printerr ("online: couldn't remember the downloads: %s\n", e.message); }
    }

    private static void put (Json.Builder b, string k, string v) { b.set_member_name (k); b.add_string_value (v); }
}

}
