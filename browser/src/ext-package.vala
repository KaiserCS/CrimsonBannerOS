// SPDX-License-Identifier: GPL-3.0-or-later
// Extensions as other browsers hand them out: Firefox's .xpi is a zip, Chrome's .crx a zip with a signature before it.
// This unpacks one into a folder of the browser's own, from where it's loaded as a folder is (extensions.vala). A file from
// anywhere may be broken or made to do harm, so nothing in it is trusted: names stay inside the folder, only ordinary files are
// written, and there's a limit to how much. No GTK here (test/ext-test.vala).
namespace Online.Ext {

/// The zip itself is read by ZipRead (zip-read.vala).
public class Package : ZipRead {
    private const int64 MOST_BYTES = 400 << 20;

    public Package (string path) throws Error { base (path, MOST_BYTES); }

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

    private uint8[] text_of (ZipRead.Entry f) throws Error {
        var bytes = contents (f);
        bytes += 0;
        if (!((string) bytes).validate ()) throw new PackageError.UNREADABLE ("its manifest isn't text");
        return bytes;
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
