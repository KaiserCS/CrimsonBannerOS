// SPDX-License-Identifier: GPL-3.0-or-later
// A reader for ZIM files (openzim.org's open format, versions 5 and 6), the copies of Wikipedia and its sisters that
// the Kiwix project makes. One file holds every page, picture and style sheet, packed in clusters of about 2 MB and
// listed in the order of their paths. A file came from somewhere else, so nothing in it is trusted: every offset and
// size is checked against the file, and what a cluster unpacks to is limited.
namespace Encyclopedia {

public errordomain ZimError { NOT_A_ZIM, DAMAGED, UNSUPPORTED, NOT_FOUND }

/// One page, picture or other piece of a ZIM file, or another name for one (a redirect).
public class Entry : Object {
    public uint32 number;
    public char space;              // 'C' content, 'M' about the file, 'X' indexes; older files: 'A' articles, 'I' pictures…
    public string path;
    public string title;
    public string mime = "";        // "" for a redirect
    public bool redirect;
    public uint32 target;           // the entry a redirect stands for
    public uint32 cluster;
    public uint32 blob;

    public bool is_page { get { return mime.has_prefix ("text/html"); } }
}

public class ZimFile : Object {
    private const uint32 MAGIC = 72173914;
    private const uint32 NONE = 0xffffffffu;
    private const uint64 MOST = 512 * 1024 * 1024;      // the largest cluster or piece it takes into memory
    private const uint64 CACHE = 48 * 1024 * 1024;

    public string file { get; private set; }
    public string id { get; private set; }              // the file's own UUID, 32 hexadecimal digits
    public uint32 entries { get; private set; }
    public int64 size { get; private set; }
    /// Files made before 2021 keep articles, pictures and styles apart, and name the part in every path.
    public bool parted { get; private set; }

    private int fd = -1;
    private uint32 clusters;
    private uint64 path_list;
    private uint64 cluster_list;
    private uint32 main;
    private string[] mimes = {};
    private uint32 first_page = 0;      // where the pages' part begins and ends in the list of paths
    private uint32 after_pages = 0;
    private uint64 titles_at = 0;       // the list of the entries that are articles, where the file has one
    private uint32 titles = 0;

    private class Cluster { public uint32 number; public uint8[] data; public bool wide; }
    private Mutex busy = Mutex ();
    private Queue<Cluster> kept = new Queue<Cluster> ();     // the one used last first

    public ZimFile (string file) throws Error {
        this.file = file;
        fd = Posix.open (file, Posix.O_RDONLY | Posix.O_CLOEXEC);
        if (fd < 0) throw new ZimError.NOT_FOUND ("%s couldn't be opened: %s", Path.get_basename (file), strerror (errno));
        Posix.Stat st;
        if (Posix.fstat (fd, out st) != 0 || !Posix.S_ISREG (st.st_mode)) throw new ZimError.NOT_A_ZIM ("That isn't a file.");
        size = st.st_size;
        if (size < 80) throw new ZimError.NOT_A_ZIM ("That isn't a ZIM file.");
        var h = read (0, 80);
        if (u32 (h, 0) != MAGIC) throw new ZimError.NOT_A_ZIM ("That isn't a ZIM file.");
        int major = u16 (h, 4), minor = u16 (h, 6);
        if (major != 5 && major != 6) throw new ZimError.UNSUPPORTED ("This file is in version %d of the ZIM format, which Encyclopedia can't read.", major);
        parted = major == 5 || minor < 1;
        var hex = new StringBuilder ();
        for (int i = 8; i < 24; i++) hex.append_printf ("%02x", h[i]);
        id = hex.str;
        entries = u32 (h, 24);
        clusters = u32 (h, 28);
        path_list = u64 (h, 32);
        cluster_list = u64 (h, 48);
        main = u32 (h, 64);
        // a download that stopped early, mostly
        if (!inside (path_list, (uint64) entries * 8) || !inside (cluster_list, (uint64) clusters * 8) || !inside (u64 (h, 56), 1)
            || !inside (u64 (h, 72), 16) || entries == 0)
            throw new ZimError.DAMAGED ("This file isn't whole. Download or copy it again.");
        read_mimes (u64 (h, 56));
        first_page = bound (parted ? 'A' : 'C', "", false);
        after_pages = bound (parted ? 'B' : 'D', "", false);
        find_titles_list ();
    }

    ~ZimFile () { if (fd >= 0) Posix.close (fd); }

    // ── bytes ──

    private bool inside (uint64 at, uint64 length) { return at <= size && length <= size - at; }

    private uint8[] read (uint64 at, uint64 length) throws ZimError {
        if (!inside (at, length) || length > MOST) throw new ZimError.DAMAGED ("This file is damaged: something in it lies outside it.");
        var data = new uint8[length];
        size_t have = 0;
        while (have < length) {
            var n = Posix.pread (fd, (uint8*) data + have, (size_t) length - have, (Posix.off_t) (at + have));
            if (n < 0 && errno == Posix.EINTR) continue;
            if (n <= 0) throw new ZimError.DAMAGED ("This file couldn't be read. Is the drive it's on still connected?");
            have += n;
        }
        return data;
    }

    private static int u16 (uint8[] d, size_t at) { return d[at] | d[at + 1] << 8; }
    private static uint32 u32 (uint8[] d, size_t at) { return (uint32) d[at] | (uint32) d[at + 1] << 8 | (uint32) d[at + 2] << 16 | (uint32) d[at + 3] << 24; }
    private static uint64 u64 (uint8[] d, size_t at) { return (uint64) u32 (d, at) | (uint64) u32 (d, at + 4) << 32; }

    /// The words from `at` to the next nought, or null when there's none in what was read.
    private static string? words (uint8[] d, size_t at, out size_t next) {
        for (size_t i = at; i < d.length; i++) if (d[i] == 0) {
            next = i + 1;
            var s = (string) ((uint8*) d + at);
            return s.validate () ? s.dup () : s.make_valid ();
        }
        next = d.length;
        return null;
    }

    private void read_mimes (uint64 at) throws ZimError {
        var d = read (at, uint64.min (size - at, 16384));
        string[] list = {};
        size_t i = 0;
        while (true) {
            var m = words (d, i, out i);
            if (m == null) throw new ZimError.DAMAGED ("This file is damaged: its list of kinds has no end.");
            if (m == "") break;
            list += m;
        }
        mimes = list;
    }

    // ── entries ──

    public Entry entry (uint32 number) throws ZimError {
        if (number >= entries) throw new ZimError.DAMAGED ("This file is damaged: it names an entry it doesn't have.");
        uint64 at = u64 (read (path_list + (uint64) number * 8, 8), 0);
        for (uint64 take = 512; ; take *= 16) {
            if (!inside (at, 16)) throw new ZimError.DAMAGED ("This file is damaged: an entry lies outside it.");
            uint64 room = uint64.min (take, size - at);
            var d = read (at, room);
            var e = new Entry ();
            e.number = number;
            int kind = u16 (d, 0);
            e.space = (char) d[3];
            e.redirect = kind == 0xffff;
            size_t i;
            if (e.redirect) { e.target = u32 (d, 8); i = 12; }
            else {
                e.cluster = u32 (d, 8);
                e.blob = u32 (d, 12);
                if (kind < mimes.length) e.mime = mimes[kind];
                i = 16;
            }
            var p = words (d, i, out i);
            var t = p != null ? words (d, i, out i) : null;
            if (p != null && t != null) {
                e.path = p;
                e.title = t != "" ? t : p.replace ("_", " ");
                return e;
            }
            if (room < take || take > 200000) throw new ZimError.DAMAGED ("This file is damaged: an entry has no end.");
        }
    }

    /// What a name stands for in the end.
    public Entry resolve (Entry from) throws ZimError {
        var e = from;
        for (int hops = 0; e.redirect; hops++) {
            if (hops > 16) throw new ZimError.DAMAGED ("This file is damaged: “%s” leads round in a circle.", from.title);
            e = entry (e.target);
        }
        return e;
    }

    /// The first entry not before (space, path); with `past`, the first after everything that begins with path.
    private uint32 bound (char space, string path, bool past, uint32 low = 0, uint32 high = NONE) throws ZimError {
        uint32 lo = low, hi = high == NONE ? entries : high;
        while (lo < hi) {
            uint32 mid = lo + (hi - lo) / 2;
            var e = entry (mid);
            int c = (int) (uint8) e.space - (int) (uint8) space;
            if (c == 0) c = past && e.path.has_prefix (path) ? 0 : strcmp (e.path, path);
            if (c < 0 || (past && c == 0)) lo = mid + 1; else hi = mid;
        }
        return lo;
    }

    private Entry? find_in (char space, string path) throws ZimError {
        var i = bound (space, path, false);
        if (i >= entries) return null;
        var e = entry (i);
        return e.space == space && e.path == path ? e : null;
    }

    /// The entry an address names, as links in the pages do (and addresses in the file's indexes).
    public Entry? find (string address) throws ZimError {
        if (!parted) return find_in ('C', address);
        if (address.length < 3 || address[1] != '/') return null;
        return find_in (address[0], address.substring (2));
    }

    /// The same for an index's answers, which name the part in every file.
    public Entry? find_indexed (string address) throws ZimError {
        if (address.length > 2 && address[1] == '/') return find_in (address[0], address.substring (2));
        return find_in (parted ? 'A' : 'C', address);
    }

    /// An entry's address, as find () takes it.
    public string address (Entry e) { return parted ? "%c/%s".printf (e.space, e.path) : e.path; }

    /// The page the file says to begin with.
    public Entry? main_page () {
        try {
            var e = main != NONE && main < entries ? entry (main) : find_in ('W', "mainPage");
            if (e == null) return null;
            e = resolve (e);
            return e.is_page ? e : null;
        } catch (ZimError e) { return null; }
    }

    // ── contents ──

    /// What an entry holds (a redirect: what it stands for).
    public Bytes contents (Entry from) throws ZimError {
        var e = resolve (from);
        uint64 at, length;
        Cluster? c = place (e, out at, out length);
        if (c == null) return new Bytes.take (read (at, length));
        return new Bytes (c.data[at : at + length]);
    }

    public string text (Entry e) throws ZimError {
        var b = contents (e);
        unowned uint8[] d = b.get_data ();
        var s = new StringBuilder.sized (d.length + 1);
        s.append_len ((string) d, d.length);
        return s.str.validate () ? s.str : s.str.make_valid ();
    }

    /// Where an entry lies in the file itself, when it isn't packed (the indexes never are).
    public bool lies_at (Entry e, out int64 at) throws ZimError {
        uint64 a, length;
        var c = place (e, out a, out length);
        at = (int64) a;
        return c == null;
    }

    /// Finds an entry's bytes: in the file (null), or in an unpacked cluster.
    private Cluster? place (Entry e, out uint64 at, out uint64 length) throws ZimError {
        if (e.redirect || e.cluster >= clusters) throw new ZimError.DAMAGED ("This file is damaged: “%s” isn't where it says.", e.title);
        uint64 start = u64 (read (cluster_list + (uint64) e.cluster * 8, 8), 0);
        var info = read (start, 1)[0];
        bool wide = (info & 0x10) != 0;
        int w = wide ? 8 : 4;
        uint64 from, to;
        switch (info & 0x0f) {
        case 0: case 1:
            uint64 table = start + 1;
            var o = read (table + (uint64) e.blob * w, 2 * w);
            from = wide ? u64 (o, 0) : u32 (o, 0);
            to = wide ? u64 (o, 8) : u32 (o, 4);
            if (to < from || !inside (table, to)) throw new ZimError.DAMAGED ("This file is damaged: “%s” isn't where it says.", e.title);
            // the table's first offset is its own length: an entry past it isn't there
            var first = read (table, w);
            if (((uint64) e.blob + 2) * w > (wide ? u64 (first, 0) : u32 (first, 0))) throw new ZimError.DAMAGED ("This file is damaged: “%s” isn't where it says.", e.title);
            at = table + from;
            length = to - from;
            return null;
        case 5: break;
        case 4: throw new ZimError.UNSUPPORTED ("This file was made before 2021 and packed in a way Encyclopedia doesn't read. Get a newer edition.");
        default: throw new ZimError.UNSUPPORTED ("This file is packed in a way Encyclopedia doesn't read.");
        }
        var c = unpacked (e.cluster, start + 1, wide);
        uint64 n = c.data.length;
        if (((uint64) e.blob + 2) * w > n) throw new ZimError.DAMAGED ("This file is damaged: “%s” isn't where it says.", e.title);
        size_t slot = (size_t) e.blob * w;
        from = wide ? u64 (c.data, slot) : u32 (c.data, slot);
        to = wide ? u64 (c.data, slot + 8) : u32 (c.data, slot + 4);
        if (to < from || to > n) throw new ZimError.DAMAGED ("This file is damaged: “%s” isn't where it says.", e.title);
        at = from;
        length = to - from;
        return c;
    }

    private Cluster unpacked (uint32 number, uint64 at, bool wide) throws ZimError {
        // held while unpacking too, so a page's many pictures from one cluster unpack it once
        busy.lock ();
        try {
            for (unowned var l = kept.head; l != null; l = l.next) if (l.data.number == number) {
                var c = l.data;
                kept.delete_link (l);
                kept.push_head (c);
                return c;
            }
            var c = new Cluster ();
            c.number = number;
            c.wide = wide;
            c.data = unpack (at);
            kept.push_head (c);
            uint64 sum = 0;
            foreach (var k in kept.head) sum += k.data.length;
            while (sum > CACHE && kept.length > 1) sum -= kept.pop_tail ().data.length;
            return c;
        } finally { busy.unlock (); }
    }

    private uint8[] unpack (uint64 at) throws ZimError {
        var z = new Zstd.Decompressor ();
        var result = new ByteArray ();
        var room = new uint8[256 * 1024];
        uint64 next = at;
        while (true) {
            var packed = read (next, uint64.min (256 * 1024, size - next));
            if (packed.length == 0) throw new ZimError.DAMAGED ("This file is damaged: a part of it has no end.");
            next += packed.length;
            Zstd.InBuffer input = { packed, packed.length, 0 };
            while (true) {
                Zstd.OutBuffer output = { room, room.length, 0 };
                var left = z.run (ref output, ref input);
                if (Zstd.is_error (left)) throw new ZimError.DAMAGED ("This file is damaged: a part of it can't be unpacked.");
                result.append (room[0 : output.pos]);
                if (result.len > MOST) throw new ZimError.DAMAGED ("This file is damaged: a part of it is far too large.");
                if (left == 0) return result.steal ();
                if (input.pos >= input.size && output.pos < output.size) break;     // it wants more
            }
        }
    }

    // ── about the file ──

    public string about (string name) {
        try {
            var e = find_in ('M', name);
            return e != null ? text (e).strip () : "";
        } catch (ZimError e) { return ""; }
    }

    public Bytes? picture () {
        foreach (var name in new string[] { "Illustration_48x48@1", "Illustration_96x96@1" }) {
            try {
                var e = find_in ('M', name);
                if (e != null) return contents (e);
            } catch (ZimError e) { }
        }
        return null;
    }

    /// How many articles it says it has (0: it doesn't say).
    public int64 articles () { return count_of (about ("Counter")); }

    /// "image/png=4;text/html=9314" → 9314. A kind may have parameters of its own ("text/html;raw=true=3").
    public static int64 count_of (string counter) {
        int64 n = 0;
        foreach (var part in counter.split (";")) if (part.has_prefix ("text/html=")) n += int64.parse (part.substring (10));
        return n;
    }

    /// Opens one of its Xapian indexes ("title", "fulltext").
    public Index? index (string name) {
        try {
            var e = find_in ('X', name + "/xapian");
            if (e == null && parted) e = find_in ('Z', "/" + (name == "title" ? "title" : "fulltextIndex") + "/xapian");
            if (e == null) return null;
            int64 at;
            return lies_at (resolve (e), out at) ? Index.open (file, at) : null;
        } catch (ZimError e) { return null; }
    }

    private void find_titles_list () {
        try {
            var e = find_in ('X', "listing/titleOrdered/v1");
            if (e == null) return;
            uint64 at, length;
            if (place (e, out at, out length) != null) return;
            titles_at = at;
            titles = (uint32) uint64.min (length / 4, entries);
        } catch (ZimError e) { }
    }

    /// An article taken by chance.
    public Entry? any_page () {
        for (int tries = 0; tries < 60; tries++) {
            try {
                uint32 n;
                if (titles > 0) n = u32 (read (titles_at + (uint64) Random.next_int () % titles * 4, 4), 0);
                else if (after_pages > first_page) n = first_page + Random.next_int () % (after_pages - first_page);
                else return null;
                var e = resolve (entry (n));
                if (e.is_page && e.number != (main_page () ?? e).number || entries < 20 && e.is_page) return e;
            } catch (ZimError e) { return null; }
        }
        return null;
    }

    // ── names ──

    private class Span { public string begins; public uint32 low; public uint32 high; }

    /// The entries whose name begins with these words, whatever their case: every way of writing each letter is
    /// followed as long as some name begins so, which is quick in a list of millions. Other names (redirects) count,
    /// so “heart attack” is found where the article is called otherwise.
    public GenericArray<Entry> beginning (string typed, int most, Cancellable? cancel = null) throws ZimError {
        var result = new GenericArray<Entry> ();
        var spans = new GenericArray<Span> ();
        spans.add (new Span () { begins = "", low = first_page, high = after_pages });
        unichar c;
        int i = 0;
        bool any = false;
        while (typed.get_next_char (ref i, out c)) {
            if (cancel != null && cancel.is_cancelled ()) return result;
            any = true;
            unichar[] ways = { c };
            if (c == ' ' || c == '_') ways = { '_', ' ' };
            else {
                if (c.toupper () != c) ways += c.toupper ();
                if (c.tolower () != c) ways += c.tolower ();
            }
            var next = new GenericArray<Span> ();
            for (int s = 0; s < spans.length; s++) foreach (var w in ways) {
                if (next.length >= 48) break;
                var begins = spans[s].begins + w.to_string ();
                var low = bound (parted ? 'A' : 'C', begins, false, spans[s].low, spans[s].high);
                var high = bound (parted ? 'A' : 'C', begins, true, low, spans[s].high);
                if (high > low) next.add (new Span () { begins = begins, low = low, high = high });
            }
            spans = next;
            if (spans.length == 0) return result;
        }
        if (!any) return result;
        // a share of each way it can begin, so the capitals don't take every place
        int share = int.max (4, most / int.max (1, spans.length));
        for (int s = 0; s < spans.length; s++) {
            int taken = 0;
            for (uint32 n = spans[s].low; n < spans[s].high && taken < share; n++) {
                if (cancel != null && cancel.is_cancelled ()) return result;
                var e = entry (n);
                if (!e.redirect && !e.is_page) continue;
                result.add (e);
                taken++;
            }
        }
        return result;
    }
}

}
