// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

private void check_mode (string path, uint expected) throws Error {
    var info = File.new_for_path (path).query_info (FileAttribute.UNIX_MODE, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
    assert ((info.get_attribute_uint32 (FileAttribute.UNIX_MODE) & 0777) == expected);
}

private void records (string root) throws Error {
    var dir = Path.build_filename (root, "private");
    var path = Path.build_filename (dir, "record");
    save_private (path, "first");
    check_mode (dir, 0700);
    check_mode (path, 0600);
    assert (FileUtils.chmod (path, 0644) == 0);
    var before = File.new_for_path (path).read ();
    save_private (path, "second · Δ\n");
    check_mode (path, 0600);
    // A reader that already opened the old file still sees the complete original.
    uint8[] data = new uint8[6];
    assert (before.read (data) == 5 && (string) data == "first");
    before.close ();
    assert (read_text (path) == "second · Δ\n");

    var link = Path.build_filename (dir, "link");
    assert (FileUtils.symlink (path, link) == 0);
    save_private (link, "replacement");
    assert (!FileUtils.test (link, FileTest.IS_SYMLINK) && read_text (link) == "replacement");
    try { save_private (dir, "cannot replace a directory"); assert_not_reached (); }
    catch (FileError.ISDIR e) {}
    try { save_private (Path.build_filename (path, "child"), "invalid parent"); assert_not_reached (); }
    catch (FileError.NOTDIR e) {}
    assert (read_text (path) == "second · Δ\n");
    assert (FileUtils.remove (link) == 0 && FileUtils.remove (path) == 0);
    assert (DirUtils.remove (dir) == 0);
}

private void conflicts (string root) throws Error {
    var path = Path.build_filename (root, "shared");
    var first = new WorkingFile ();
    first.save (path, "start");
    var second = new WorkingFile.loaded (path, read_text (path));
    first.save (path, "other");
    var recovery = new Recovery ("conflicts");
    try { second.save (path, "mine", recovery); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    assert (read_text (path) == "other" && recovery.protected_copy);
    try { second.save (path, "retry"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    try { new WorkingFile ().save (path, "new"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    var copy = second.save_copy (root, ".json", "mine");
    recovery.finished ();
    assert (read_text (copy) == "mine" && read_text (path) == "other");
    check_mode (copy, 0600);
    second.save (copy, "continued");
    assert (read_text (copy) == "continued" && read_text (path) == "other");
    assert (FileUtils.chmod (path, 0400) == 0);
    try { first.save (path, "oops"); assert_not_reached (); } catch (IOError.PERMISSION_DENIED e) {}
    assert (read_text (path) == "other");
    assert (FileUtils.remove (path) == 0);
    try { first.save (path, "gone"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    assert (!FileUtils.test (path, FileTest.EXISTS));
    assert (FileUtils.symlink (copy, path) == 0);
    try { first.save (path, "link"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    assert (FileUtils.test (path, FileTest.IS_SYMLINK) && read_text (copy) == "continued");
    assert (FileUtils.remove (path) == 0 && FileUtils.remove (copy) == 0);
    assert (DirUtils.remove (Path.build_filename (root, "conflicts", "recovery")) == 0);
    assert (DirUtils.remove (Path.build_filename (root, "conflicts")) == 0);
}

private void replacements (string root) throws Error {
    var path = Path.build_filename (root, "record");
    var active = new WorkingFile ();
    active.save (path, "original");
    save_private (path, "external");
    var review = active.review (path, "mine");
    assert (review.disk == "external" && !FileUtils.test (review.backup, FileTest.EXISTS));
    try { active.save (path, "mine"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    try { review.confirm (active, path, "edited"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    try { review.confirm (active, path, "mine"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    try { active.review (path, "mine").confirm (active.copy (), path, "mine"); assert_not_reached (); }
    catch (DocumentError.CHANGED e) {}
    assert (read_text (path) == "external");
    review = active.review (path, "mine");
    save_private (path, "second change");
    try { review.confirm (active, path, "mine"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    assert (read_text (path) == "second change" && !FileUtils.test (review.backup, FileTest.EXISTS));
    review = active.review (path, "mine");
    save_private (review.backup, "occupied");
    try { review.confirm (active, path, "mine"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
    assert (read_text (review.backup) == "occupied" && read_text (path) == "second change");
    assert (FileUtils.remove (review.backup) == 0);
    review = active.review (path, "mine");
    assert (FileUtils.chmod (path, 0400) == 0);
    try { review.confirm (active, path, "mine"); assert_not_reached (); } catch (IOError.PERMISSION_DENIED e) {}
    assert (FileUtils.chmod (path, 0600) == 0);
    review = active.review (path, "mine");
    review.confirm (active, path, "mine");
    check_mode (review.backup, 0600);
    assert (read_text (review.backup) == "second change" && read_text (path) == "mine");
    active.save (path, "next");
    assert (read_text (path) == "next");
    assert (FileUtils.remove (review.backup) == 0 && FileUtils.remove (path) == 0);
    try { active.review (path, "mine"); assert_not_reached (); } catch (DocumentError.CHANGED e) {}
}

private void shared_documents (string root) throws Error {
    var path = Path.build_filename (root, "shared");
    var plain = Path.build_filename (root, "plain");
    FileUtils.set_contents (plain, "");
    var usual = File.new_for_path (plain).query_info (FileAttribute.UNIX_MODE, FileQueryInfoFlags.NONE)
        .get_attribute_uint32 (FileAttribute.UNIX_MODE) & 0777;
    var document = new WorkingFile () { shared = true };
    document.save (path, "new");
    check_mode (path, usual);
    foreach (int mode in new int[] { 0664, 0640, 0600 }) {
        assert (FileUtils.chmod (path, mode) == 0);
        document.copy ().save (path, "new");
        check_mode (path, mode);
    }
    // Save As follows the document being saved, not the reviewed destination.
    assert (FileUtils.chmod (path, 0664) == 0);
    new WorkingFile () { shared = true }.save_as (path, "over", new WorkingFile.loaded (path, "new"));
    check_mode (path, 0664);
    // A private record still takes its own mode over a wider file.
    new WorkingFile.loaded (path, "over").save (path, "private");
    check_mode (path, 0600);
    assert (FileUtils.remove (path) == 0 && FileUtils.remove (plain) == 0);
}

private void malformed (string root) throws Error {
    var path = Path.build_filename (root, "text");
    FileUtils.set_data (path, new uint8[] { 'a', 0, 'b' });
    try { read_text (path); assert_not_reached (); } catch (IOError.INVALID_DATA e) {}
    FileUtils.set_data (path, new uint8[] { 0xff });
    try { read_text (path); assert_not_reached (); } catch (IOError.INVALID_DATA e) {}
    save_private (path, "");
    assert (read_text (path) == "");
    assert (FileUtils.remove (path) == 0);
}

private void settings (string root) throws Error {
    var first = new Preferences ("one");
    var second = new Preferences ("two");
    var path = Path.build_filename (root, "example record");
    var dir = Path.build_filename (root, "one");
    var last = Path.build_filename (dir, "last");
    assert (first.last_document () == null && !FileUtils.test (dir, FileTest.EXISTS));
    assert (!new Preferences ("../outside").write ("last", "wrong"));
    assert (!first.write ("../last", "wrong") && !first.write (".", "wrong"));
    save_private (path, "record");
    var cwd = Environment.get_current_dir ();
    assert (Environment.set_current_dir (root) == 0);
    assert (first.remember_document ("example record"));
    assert (Environment.set_current_dir (cwd) == 0);
    check_mode (last, 0600);
    assert (second.last_document () == null);
    assert (new Preferences ("one").last_document () == path);
    FileUtils.set_contents (last, path + "\n");
    assert (first.last_document () == path);
    assert (first.write ("last", root) && first.last_document () == null);
    assert (first.remember_document (path));
    assert (FileUtils.remove (path) == 0 && first.last_document () == null);
    FileUtils.set_data (last, new uint8[] { 'x', 0, 'y' });
    assert (first.read ("last") == null);
    assert (FileUtils.remove (last) == 0 && DirUtils.remove (dir) == 0);
}

int main (string[] args) {
    try {
        if (args.length == 3 && args[1] == "--limited-write") {
            try { save_private (args[2], string.nfill (65536, 'x')); }
            catch (FileError e) { return 0; }
            error ("Write unexpectedly succeeded under the file size limit");
        }
        var root = DirUtils.make_tmp ("crimson-core-XXXXXX");
        Environment.set_variable ("XDG_CONFIG_HOME", root, true);
        Environment.set_variable ("XDG_STATE_HOME", root, true);
        records (root);
        conflicts (root);
        replacements (root);
        shared_documents (root);
        malformed (root);
        settings (root);
        assert (DirUtils.remove (root) == 0);
    } catch (Error e) { error ("%s", e.message); }
    return 0;
}
