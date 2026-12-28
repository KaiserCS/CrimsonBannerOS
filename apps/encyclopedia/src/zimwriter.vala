// SPDX-License-Identifier: GPL-3.0-or-later
// Writes ZIM files of the newer layout (version 6.1: every page and picture in the part 'C'), for the copies this app
// makes itself (prolewiki.vala) and the tests' example. Contents go to the disk as they come, so a copy may be larger
// than the memory; the lists follow them.
namespace Encyclopedia {

public class ZimWriter : Object {
    private const int BODY = 1024;              // the header and the kinds go before this
    private const int FULL = 1024 * 1024;       // a part is closed when it's this long

    private class Piece {
        public char space; public string path; public string title; public int kind = -1;
        public string to = "";
        public uint32 cluster; public uint32 blob;
        public uint32 number;
    }
    /// One part being filled.
    private class Part {
        public bool packed;
        public ByteArray data = new ByteArray ();
        public uint32[] ends = {};
        public GenericArray<Piece> pieces = new GenericArray<Piece> ();
    }

    private GenericArray<Piece> pieces = new GenericArray<Piece> ();
    private HashTable<string, Piece> known = new HashTable<string, Piece> (str_hash, str_equal);
    private GenericArray<string> mimes = new GenericArray<string> ();
    private uint64[] clusters = {};
    private Part packed = new Part () { packed = true };
    private Part plain = new Part ();
    private File file;
    private FileIOStream stream;
    private BufferedOutputStream output;
    private uint64 at;
    /// The path of the page to begin with.
    public string main = "";

    public ZimWriter (string file) throws Error {
        this.file = File.new_for_path (file);
        stream = this.file.replace_readwrite (null, false, FileCreateFlags.NONE);
        output = new BufferedOutputStream.sized (stream.output_stream, 1 << 18);
        put (new uint8[BODY]);
    }

    public bool has (char space, string path) { return "%c%s".printf (space, path) in known; }

    private Piece? entry (char space, string path, string title) {
        if (has (space, path)) return null;         // the first of a name stays
        var p = new Piece () { space = space, path = path, title = title };
        known["%c%s".printf (space, path)] = p;
        pieces.add (p);
        return p;
    }

    private int kind_of (string mime) {
        uint i;
        if (mimes.find_with_equal_func (mime, str_equal, out i)) return (int) i;
        mimes.add (mime);
        return mimes.length - 1;
    }

    public void add (char space, string path, string title, string mime, uint8[] data, bool pack = true) throws Error {
        var p = entry (space, path, title);
        if (p == null) return;
        p.kind = kind_of (mime);
        var into = pack ? packed : plain;
        into.data.append (data);
        into.ends += into.data.len;
        into.pieces.add (p);
        if (into.data.len >= FULL) flush (into);
    }

    /// A whole file, in a part of its own and not packed: an index is read where it lies.
    public void add_file (char space, string path, string mime, string from) throws Error {
        var p = entry (space, path, "");
        if (p == null) return;
        p.kind = kind_of (mime);
        p.cluster = clusters.length;
        clusters += at;
        var input = File.new_for_path (from).read ();
        uint64 size = (uint64) input.query_info (FileAttribute.STANDARD_SIZE).get_size ();
        var o = new ByteArray ();
        o.append ({ 0x11 });                        // not packed, with places of 8 bytes
        p64 (o, 16);
        p64 (o, 16 + size);
        put (o.data);
        var buf = new uint8[1 << 18];
        uint64 done = 0;
        ssize_t n;
        while ((n = input.read (buf)) > 0) { put (buf[0 : n]); done += n; }
        if (done != size) throw new IOError.FAILED ("%s changed while it was being read", from);
    }

    public void redirect (string path, string title, string to) {
        var p = entry ('C', path, title);
        if (p != null) p.to = to;
    }

    private void put (uint8[] data) throws Error {
        size_t n;
        output.write_all (data, out n);
        at += data.length;
    }

    private static void p16 (ByteArray b, uint v) { b.append ({ (uint8) v, (uint8) (v >> 8) }); }
    private static void p32 (ByteArray b, uint32 v) { p16 (b, v & 0xffff); p16 (b, v >> 16); }
    private static void p64 (ByteArray b, uint64 v) { p32 (b, (uint32) v); p32 (b, (uint32) (v >> 32)); }
    private static void text (ByteArray b, string s) { b.append (s.data); b.append ({ 0 }); }

    private void flush (Part part) throws Error {
        if (part.pieces.length == 0) return;
        for (int i = 0; i < part.pieces.length; i++) { part.pieces[i].cluster = clusters.length; part.pieces[i].blob = i; }
        clusters += at;
        var body = new ByteArray ();
        uint32 first = (part.pieces.length + 1) * 4;
        p32 (body, first);
        foreach (var end in part.ends) p32 (body, first + end);
        body.append (part.data.data);
        if (part.packed) {
            put ({ 5 });
            put (Packing.pack (body.data));
        } else {
            put ({ 1 });
            put (body.data);
        }
        part.data = new ByteArray ();
        part.ends = {};
        part.pieces = new GenericArray<Piece> ();
    }

    private uint32 number_of (string path) throws Error {
        var p = known["C" + path];
        if (p == null) throw new IOError.FAILED ("There's no page “%s” to point to", path);
        return p.number;
    }

    /// Writes the lists and closes the file.
    public void finish () throws Error {
        const string LISTING = "listing/titleOrdered/v1";
        var listed = entry ('X', LISTING, "");
        pieces.sort ((a, b) => a.space != b.space ? (int) a.space - (int) b.space : strcmp (a.path, b.path));
        for (int i = 0; i < pieces.length; i++) pieces[i].number = i;
        // the pages by title, as numbers
        uint html = 0;
        bool any = mimes.find_with_equal_func ("text/html", str_equal, out html);
        var pages = new GenericArray<Piece> ();
        for (int i = 0; i < pieces.length; i++) if (pieces[i].space == 'C' && (pieces[i].to != "" || any && pieces[i].kind == html)) pages.add (pieces[i]);
        pages.sort ((a, b) => strcmp (a.title, b.title));
        var listing = new ByteArray ();
        for (int i = 0; i < pages.length; i++) p32 (listing, pages[i].number);
        listed.kind = kind_of ("application/octet-stream+zimlisting");
        plain.data.append (listing.data);
        plain.ends += plain.data.len;
        plain.pieces.add (listed);
        flush (packed);
        flush (plain);

        uint64[] places = {};
        for (int i = 0; i < pieces.length; i++) {
            var p = pieces[i];
            places += at;
            var o = new ByteArray ();
            p16 (o, p.to != "" ? 0xffff : p.kind);
            o.append ({ 0, (uint8) p.space });
            p32 (o, 0);
            if (p.to != "") p32 (o, number_of (p.to)); else { p32 (o, p.cluster); p32 (o, p.blob); }
            text (o, p.path);
            text (o, p.title == p.path ? "" : p.title);
            put (o.data);
        }
        uint64 paths_at = at;
        var o = new ByteArray ();
        foreach (var x in places) p64 (o, x);
        uint64 clusters_at = at + o.len;
        foreach (var x in clusters) p64 (o, x);
        put (o.data);
        uint64 sum_at = at;
        output.flush ();

        var h = new ByteArray ();
        p32 (h, 72173914); p16 (h, 6); p16 (h, 1);
        for (int i = 0; i < 4; i++) p32 (h, Random.next_int ());        // its own number
        p32 (h, pieces.length); p32 (h, clusters.length);
        p64 (h, paths_at); p64 (h, uint64.MAX); p64 (h, clusters_at); p64 (h, 80);
        p32 (h, main != "" ? number_of (main) : 0xffffffffu); p32 (h, 0xffffffffu);
        p64 (h, sum_at);
        for (int i = 0; i < mimes.length; i++) text (h, mimes[i]);
        h.append ({ 0 });
        if (h.len > BODY) throw new IOError.FAILED ("There are too many kinds of file in it");
        size_t n;
        stream.seek (0, SeekType.SET);
        stream.output_stream.write_all (h.data, out n);

        stream.seek (0, SeekType.SET);
        var sum = new Checksum (ChecksumType.MD5);
        var buf = new uint8[1 << 18];
        ssize_t got;
        while ((got = stream.input_stream.read (buf)) > 0) sum.update (buf, got);
        uint8 digest[16];
        size_t len = 16;
        sum.get_digest (digest, ref len);
        stream.seek (0, SeekType.END);
        stream.output_stream.write_all (digest, out n);
        stream.close ();
    }
}

/// Zstandard, a piece at a time.
namespace Packing {
    public uint8[] pack (uint8[] data) {
        var room = new uint8[Zstd.bound (data.length)];
        var n = Zstd.compress (room, room.length, data, data.length, 9);
        room.resize ((int) n);
        return room;
    }

    public uint8[]? unpack (uint8[] data, size_t size) {
        var room = new uint8[size];
        return Zstd.decompress (room, size, data, data.length) == size ? room : null;
    }
}

}
