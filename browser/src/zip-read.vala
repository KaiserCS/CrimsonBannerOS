// SPDX-License-Identifier: GPL-3.0-or-later
// Reading a zip that came from anywhere: an extension's package (ext-package.vala) or a signed site (site-model.vala). It may be
// broken or made to do harm, so nothing in it is trusted: names stay inside the folder, and there's a limit to how much. No GTK here.
namespace Online.Ext {

public errordomain PackageError { UNREADABLE, NOT_SUPPORTED, TOO_BIG }

public class ZipRead : Object {
    private const int MOST_FILES = 20000;

    protected class Entry { public string name; public int method; public uint32 sum; public int64 packed; public int64 size; public int64 at; }

    private MappedFile map;
    private unowned uint8[] data;
    private int64 most;                 // bytes, of the file and of what's in it
    private int64 zip;                  // where the zip starts in the file
    protected GenericArray<Entry> files = new GenericArray<Entry> ();
    public int count { get { return files.length; } }

    public ZipRead (string path, int64 most) throws Error {
        this.most = most;
        map = new MappedFile (path, false);
        if (map.get_length () > most) throw new PackageError.TOO_BIG ("it's too big");
        data = (uint8[]) map.get_contents ();
        data.length = (int) map.get_length ();
        zip = after_signature ();
        read_list ();
    }

    public string[] names () {
        string[] all = {};
        for (int i = 0; i < files.length; i++) if (!files[i].name.has_suffix ("/")) all += files[i].name;
        return all;
    }

    /// What one file holds.
    public uint8[] read (string name) throws Error { return contents (find (name)); }

    /// The same without a copy of it, when it's stored as it is; null when it's packed. Its own checksum isn't looked at.
    public Bytes? stored (string name) throws Error {
        var f = find (name);
        if (f.method != 0) return null;
        if (f.packed != f.size) throw new PackageError.UNREADABLE ("the file is damaged");
        var from = start_of (f);
        return map.get_bytes ().slice ((size_t) from, (size_t) (from + f.packed));
    }

    protected Entry? find_or_null (string name) {
        for (int i = 0; i < files.length; i++) if (files[i].name == name) return files[i];
        return null;
    }
    protected Entry find (string name) throws Error {
        var f = find_or_null (name);
        if (f == null) throw new PackageError.UNREADABLE ("there's no %s in it", name);
        return f;
    }

    private uint32 number (int64 at, int bytes) throws PackageError {
        if (at < 0 || at + bytes > data.length) throw new PackageError.UNREADABLE ("the file is damaged");
        uint32 n = 0;
        for (int i = bytes - 1; i >= 0; i--) n = n << 8 | data[at + i];
        return n;
    }

    /// Chrome's: "Cr24", a version, then the signature. It says who made it, not that it's safe, and isn't checked.
    private int64 after_signature () throws PackageError {
        if (data.length < 22) throw new PackageError.UNREADABLE ("it isn't an extension");
        if (number (0, 4) != 0x34327243) return 0;
        var version = number (4, 4);
        if (version == 3) return 12 + (int64) number (8, 4);
        if (version == 2) return 16 + (int64) number (8, 4) + number (12, 4);
        throw new PackageError.NOT_SUPPORTED ("it's a newer kind of .crx than this reads");
    }

    private void read_list () throws PackageError {
        int64 end = -1;
        for (int64 at = data.length - 22; at >= 0 && at >= data.length - 22 - 65535 && end < 0; at--) if (number (at, 4) == 0x06054b50) end = at;
        if (end < zip) throw new PackageError.UNREADABLE ("it isn't an extension");
        var count = number (end + 10, 2);
        int64 at = zip + number (end + 16, 4);
        if (count > MOST_FILES || count == 0xffff) throw new PackageError.TOO_BIG ("there are too many files in it");
        for (uint i = 0; i < count; i++) {
            if (number (at, 4) != 0x02014b50) throw new PackageError.UNREADABLE ("the file is damaged");
            var f = new Entry ();
            var flags = number (at + 8, 2);
            f.method = (int) number (at + 10, 2);
            f.sum = number (at + 16, 4);
            f.packed = number (at + 20, 4);
            f.size = number (at + 24, 4);
            int length = (int) number (at + 28, 2);
            f.at = zip + number (at + 42, 4);
            number (at + 46 + length, 0);
            var name = new StringBuilder ();
            for (int k = 0; k < length; k++) name.append_c ((char) data[at + 46 + k]);
            f.name = name.str;
            at += 46 + length + number (at + 30, 2) + number (at + 32, 2);
            if (f.name.has_suffix ("/")) continue;              // a folder: made as its files are
            if (!safe (f.name, length)) throw new PackageError.UNREADABLE ("it has a file with a name that isn't allowed");
            if ((flags & 1) != 0) throw new PackageError.NOT_SUPPORTED ("it's locked with a password");
            if (f.method != 0 && f.method != 8) throw new PackageError.NOT_SUPPORTED ("it's packed in a way this doesn't read");
            files.add (f);
        }
    }

    public static bool safe (string name, int length) {
        if (name == "" || name.length != length || !name.validate () || name.has_prefix ("/") || "\\" in name) return false;
        for (int i = 0; i < name.length; i++) if (((uint8) name[i]) < 32) return false;
        foreach (var part in name.split ("/")) if (part == "" || part == "." || part == "..") return false;
        return true;
    }

    private int64 start_of (Entry f) throws PackageError {
        if (number (f.at, 4) != 0x04034b50) throw new PackageError.UNREADABLE ("the file is damaged");
        int64 from = f.at + 30 + number (f.at + 26, 2) + number (f.at + 28, 2);
        if (f.packed > data.length || from + f.packed > data.length) throw new PackageError.UNREADABLE ("the file is damaged");
        return from;
    }

    protected uint8[] contents (Entry f) throws Error {
        var from = start_of (f);
        if (f.size > most) throw new PackageError.TOO_BIG ("there's too much in it");
        uint8[] got;
        if (f.method == 0) got = data[from:from + f.packed];
        else if (f.size == 0) got = {};
        else {
            got = new uint8[f.size];
            var open = new ZlibDecompressor (ZlibCompressorFormat.RAW);
            size_t read = 0, wrote = 0;
            unowned uint8[] packed = data[from:from + f.packed];
            // (no more room than it said it needs: one that swells past that stops here)
            var done = open.convert (packed, got, ConverterFlags.INPUT_AT_END, out read, out wrote);
            size_t all_read = read, all_wrote = wrote;
            while (done == ConverterResult.CONVERTED && all_wrote < got.length) {
                done = open.convert (packed[all_read:packed.length], got[all_wrote:got.length], ConverterFlags.INPUT_AT_END, out read, out wrote);
                all_read += read;
                all_wrote += wrote;
            }
            if (all_wrote != got.length) throw new PackageError.UNREADABLE ("the file is damaged");
        }
        if (got.length != f.size || sum_of (got) != f.sum) throw new PackageError.UNREADABLE ("the file is damaged");
        return got;
    }

    private static uint32 sum_of (uint8[] bytes) {
        uint32 table[256];
        for (uint32 i = 0; i < 256; i++) {
            uint32 c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xedb88320U ^ c >> 1 : c >> 1;
            table[i] = c;
        }
        uint32 n = 0xffffffffU;
        foreach (var b in bytes) n = table[(n ^ b) & 0xff] ^ n >> 8;
        return n ^ 0xffffffffU;
    }
}

}
