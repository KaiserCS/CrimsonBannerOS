// SPDX-License-Identifier: GPL-3.0-or-later
// Extensions as other browsers hand them out: Firefox's .xpi is a zip, Chrome's .crx a zip with a signature before it.
// This unpacks one into a folder of the browser's own, from where it's loaded as a folder is (extensions.vala). A file from
// anywhere may be broken or made to do harm, so nothing in it is trusted: names stay inside the folder, only ordinary files are
// written, and there's a limit to how much. No GTK here (test/ext-test.vala).
namespace Online.Ext {

public errordomain PackageError { UNREADABLE, NOT_SUPPORTED, TOO_BIG }

public class Package : Object {
    private const int MOST_FILES = 20000;
    private const int64 MOST_BYTES = 400 << 20;

    private class Entry { public string name; public int method; public uint32 sum; public int64 packed; public int64 size; public int64 at; }

    private MappedFile map;
    private unowned uint8[] data;
    private int64 zip;                  // where the zip starts in the file
    private GenericArray<Entry> files = new GenericArray<Entry> ();

    public Package (string path) throws Error {
        map = new MappedFile (path, false);
        data = (uint8[]) map.get_contents ();
        data.length = (int) map.get_length ();
        if (map.get_length () > MOST_BYTES) throw new PackageError.TOO_BIG ("it's too big");
        zip = after_signature ();
        read_list ();
    }

    /// Its folder's name: the same for each version of one extension, so that a newer one takes the older one's place.
    public string key () throws Error {
        var id = "";
        var p = new Json.Parser ();
        p.load_from_data ((string) text_of (find (prefix () + "manifest.json")));
        var o = Manifest.as_object (p.get_root ());
        if (o == null) throw new PackageError.UNREADABLE ("its manifest isn't an object");
        foreach (unowned string name in new string[] { "browser_specific_settings", "applications" }) {
            var b = o.has_member (name) ? Manifest.as_object (o.get_member (name)) : null;
            var g = b != null && b.has_member ("gecko") ? Manifest.as_object (b.get_member ("gecko")) : null;
            if (g != null && id == "") id = Manifest.member_text (g, "id") ?? "";
        }
        if (id == "") id = Manifest.member_text (o, "key") ?? "";
        if (id == "") id = "name:" + (Manifest.member_text (o, "name") ?? "") + (Manifest.member_text (o, "default_locale") ?? "") + (Manifest.member_text (o, "author") ?? "");
        return Checksum.compute_for_string (ChecksumType.SHA256, id).substring (0, 24);
    }

    /// Writes it all under `folder`, which must not be there yet.
    public void unpack (string folder) throws Error {
        if (DirUtils.create_with_parents (Path.get_dirname (folder), 0700) != 0 || DirUtils.create (folder, 0700) != 0)
            throw new FileError.FAILED ("its folder can't be made: %s", strerror (errno));
        var start = prefix ();
        int64 total = 0;
        for (int i = 0; i < files.length; i++) {
            var f = files[i];
            if (!f.name.has_prefix (start)) continue;
            total += f.size;
            if (total > MOST_BYTES) throw new PackageError.TOO_BIG ("there's too much in it");
            var to = Path.build_filename (folder, f.name.substring (start.length));
            DirUtils.create_with_parents (Path.get_dirname (to), 0700);
            // (never over something there: a zip can name a file twice)
            var stream = File.new_for_path (to).create (FileCreateFlags.PRIVATE);
            stream.write_all (contents (f), null);
            stream.close ();
        }
    }

    /// One that holds everything in a single folder, as source archives do.
    private string prefix () throws Error {
        if (find_or_null ("manifest.json") != null) return "";
        if (files.length > 0) {
            int slash = files[0].name.index_of_char ('/');
            if (slash > 0) {
                var top = files[0].name.substring (0, slash + 1);
                if (find_or_null (top + "manifest.json") != null) return top;
            }
        }
        throw new PackageError.UNREADABLE ("there's no manifest.json in it");
    }

    private Entry? find_or_null (string name) {
        for (int i = 0; i < files.length; i++) if (files[i].name == name) return files[i];
        return null;
    }
    private Entry find (string name) throws Error {
        var f = find_or_null (name);
        if (f == null) throw new PackageError.UNREADABLE ("there's no %s in it", name);
        return f;
    }

    private uint8[] text_of (Entry f) throws Error {
        var bytes = contents (f);
        bytes += 0;
        if (!((string) bytes).validate ()) throw new PackageError.UNREADABLE ("its manifest isn't text");
        return bytes;
    }

    // ── the zip ──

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

    private static bool safe (string name, int length) {
        if (name == "" || name.length != length || !name.validate () || name.has_prefix ("/") || "\\" in name) return false;
        for (int i = 0; i < name.length; i++) if (((uint8) name[i]) < 32) return false;
        foreach (var part in name.split ("/")) if (part == "" || part == "." || part == "..") return false;
        return true;
    }

    private uint8[] contents (Entry f) throws Error {
        if (number (f.at, 4) != 0x04034b50) throw new PackageError.UNREADABLE ("the file is damaged");
        int64 from = f.at + 30 + number (f.at + 26, 2) + number (f.at + 28, 2);
        if (f.packed > data.length || from + f.packed > data.length) throw new PackageError.UNREADABLE ("the file is damaged");
        if (f.size > MOST_BYTES) throw new PackageError.TOO_BIG ("there's too much in it");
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

/// Deletes a folder this made. It follows no links.
public void delete_folder (string path) {
    if (!FileUtils.test (path, FileTest.IS_SYMLINK) && FileUtils.test (path, FileTest.IS_DIR)) {
        try {
            var d = Dir.open (path);
            unowned string? n;
            while ((n = d.read_name ()) != null) delete_folder (Path.build_filename (path, n));
        } catch (Error e) { }
        DirUtils.remove (path);
    } else FileUtils.unlink (path);
}

}
