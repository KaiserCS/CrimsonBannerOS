// SPDX-License-Identifier: GPL-3.0-or-later

// Exercise the reader with a solid archive, a compressed tar with a link, and a single
// compressed stream whose original size isn't in the header.
private async void other_formats (string dir) throws Error {
    foreach (string suffix in new string[] { ".tar.gz", ".txt.gz", ".7z" }) {
        bool raw = suffix == ".txt.gz";
        var path = Path.build_filename (dir, "Notes" + suffix);
        var writer = new Archive.Write ();
        if (suffix == ".7z") assert (writer.set_format_7zip () == Archive.Result.OK);
        else {
            assert (writer.add_filter_gzip () == Archive.Result.OK);
            if (raw) assert (writer.set_format_raw () == Archive.Result.OK);
            else assert (writer.set_format_pax_restricted () == Archive.Result.OK);
        }
        assert (writer.open_filename (path) == Archive.Result.OK);
        var entry = new Archive.Entry ();
        entry.set_pathname ("./May/Notes.txt");
        entry.set_filetype (Archive.FileType.IFREG);
        entry.set_size (5);
        assert (writer.write_header (entry) == Archive.Result.OK);
        assert (writer.write_data ("notes".data) == 5);
        if (suffix == ".tar.gz") {
            var link = new Archive.Entry ();
            link.set_pathname ("outside");
            link.set_filetype (Archive.FileType.IFLNK);
            link.set_symlink ("../");
            link.set_size (0);
            assert (writer.write_header (link) == Archive.Result.OK);
        }
        assert (writer.close () == Archive.Result.OK);

        var index = new Unpack.Index (path);
        var cancel = new Cancellable ();
        yield index.load (cancel);
        assert (index.files == 1);
        var selection = new HashTable<string, bool> (str_hash, str_equal);
        var made = yield index.extract (dir, selection, cancel);
        if (suffix == ".tar.gz") {
            assert (index.skipped == 1);
            assert (!Utility.exists (Path.build_filename (made, "outside")));
        }
        string text;
        FileUtils.get_contents (Path.build_filename (made, raw ? "Notes.txt" : "May/Notes.txt"), out text);
        assert (text == "notes");
    }
}

private async void corrupt_zip (string dir) throws Error {
    string path = Path.build_filename (dir, "Damaged.zip");
    var zip = new Utility.WZip (path);
    zip.add ("important.txt", "original".data, true);
    zip.close ();
    uint8[] bytes;
    FileUtils.get_data (path, out bytes);
    // Flip a byte in the stored payload, leaving the header and directory intact.
    bytes[30 + "important.txt".length] ^= 1;
    FileUtils.set_data (path, bytes);
    var index = new Unpack.Index (path);
    var cancel = new Cancellable ();
    yield index.load (cancel);
    var selection = new HashTable<string, bool> (str_hash, str_equal);
    try {
        yield index.extract (dir, selection, cancel);
        assert_not_reached ();
    } catch (IOError.INVALID_DATA e) { }
    assert (!Utility.exists (Path.build_filename (dir, "Damaged")));
}

private async void exercise (string dir) throws Error {
    yield other_formats (dir);
    yield corrupt_zip (dir);
    var path = Path.build_filename (dir, "Minutes.zip");
    var zip = new Utility.WZip (path);
    zip.add ("May/vote.txt", "yes".data);
    zip.add ("May/agenda.txt", "budget".data);
    zip.add ("June.txt", "plans".data);
    zip.close ();

    var index = new Unpack.Index (path);
    var cancel = new Cancellable ();
    yield index.load (cancel);
    assert (index.files == 3 && index.entries.length == 4 && index.expanded == 14);
    var choice = new HashTable<string, bool> (str_hash, str_equal);
    choice.insert ("May", true);
    var folder = yield index.extract (dir, choice, cancel);
    string contents;
    FileUtils.get_contents (Path.build_filename (folder, "May", "vote.txt"), out contents);
    assert (contents == "yes");
    assert (!Utility.exists (Path.build_filename (folder, "June.txt")));
    choice.remove_all ();
    var second = yield index.extract (dir, choice, cancel);
    assert (second != folder && Utility.exists (Path.build_filename (second, "June.txt")));
    assert (!Utility.exists (Path.build_filename (folder, "June.txt")));

    var cancelled = new Cancellable ();
    cancelled.cancel ();
    try {
        yield index.extract (dir, choice, cancelled);
        assert_not_reached ();
    } catch (IOError.CANCELLED e) { }
    FileUtils.set_contents (path, "plain text");
    try {
        yield index.extract (dir, choice, cancel);
        assert_not_reached ();
    } catch (IOError.INVALID_DATA e) { }
    var listing = Dir.open (dir);
    unowned string? name;
    while ((name = listing.read_name ()) != null) assert (!name.has_prefix (".unpack-"));

    foreach (string bad in new string[] { "", "../escape", "/absolute", "dir/../../escape", "C:\\escape", "one/./two" }) {
        if (bad != "") {
            var invalid = new Utility.WZip (path);
            invalid.add ("one/two", "first".data);
            invalid.add (bad, "second".data);
            invalid.close ();
        }
        try {
            yield new Unpack.Index (path).load (cancel);
            assert_not_reached ();
        } catch (IOError.INVALID_DATA e) { }
    }
}

int main () {
    var loop = new MainLoop ();
    int code = 0;
    try {
        var dir = DirUtils.make_tmp ("unpack-test-XXXXXX");
        exercise.begin (dir, (obj, result) => {
            try { exercise.end (result); }
            catch (Error err) { stderr.printf ("%s\n", err.message); code = 1; }
            Utility.delete_tree.begin (File.new_for_path (dir), null, (o, r) => {
                try { Utility.delete_tree.end (r); }
                catch (Error err) { stderr.printf ("%s\n", err.message); code = 1; }
                loop.quit ();
            });
        });
        loop.run ();
    } catch (Error err) { stderr.printf ("%s\n", err.message); return 1; }
    return code;
}
