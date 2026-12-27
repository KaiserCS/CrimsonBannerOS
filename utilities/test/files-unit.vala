// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

// Files: copying, moving, undoing, versions and archives, in a folder of its own
async void files_on_disk (string tmp) throws Error {
    var a = Path.build_filename (tmp, "a");
    var b = Path.build_filename (tmp, "b");
    DirUtils.create_with_parents (Path.build_filename (a, "Drafts", "old"), 0755);
    DirUtils.create_with_parents (b, 0755);
    FileUtils.set_contents (Path.build_filename (a, "Budget 2027.ods"), "budget");
    FileUtils.set_contents (Path.build_filename (a, "Drafts", "speech.odt"), "speech");
    FileUtils.set_contents (Path.build_filename (a, "Drafts", "old", "notes.txt"), "notes");
    FileUtils.set_contents (Path.build_filename (b, "Budget 2027.ods"), "older budget");

    var listed = yield list_folder (a);
    eq (listed.length.to_string (), "2", "a folder's two things listed");
    listed.sort_with_data ((x, y) => { int r = folders_first (x, y); return r != 0 ? r : compare_entries (x, y, SortBy.NAME); });
    eq (listed[0].name, "Drafts", "folders first");
    yes (listed[1].kind == FileKind.SPREADSHEET && listed[1].size == 6, "the spreadsheet, its kind and size");
    int counted = yield count_items (Path.build_filename (a, "Drafts"), false);
    eq (counted.to_string (), "2", "a folder's items counted");
    int64 bytes = yield size_of (File.new_for_path (a));
    eq (bytes.to_string (), "17", "everything in a folder, in bytes");

    // copying a folder tree, and a clash kept beside
    var t = new Transfer ({ Path.build_filename (a, "Drafts"), Path.build_filename (a, "Budget 2027.ods") }, b, false);
    yield t.run ();
    eq (t.errors.length.to_string (), "0", "copied without errors");
    yes (exists (Path.build_filename (b, "Drafts", "old", "notes.txt")), "the folder copied with what's in it");
    yes (exists (Path.build_filename (b, "Budget 2027 (copy).ods")), "a copy beside what was there, not over it");
    eq (t.total_bytes.to_string (), "17", "the bytes counted first");
    eq (t.done_bytes.to_string (), "17", "and all of them done");
    yes (t.fraction == 1, "all the way");
    string text;
    FileUtils.get_contents (Path.build_filename (b, "Budget 2027.ods"), out text);
    eq (text, "older budget", "what was there is untouched");

    // copying into its own folder makes a copy; a folder can't go inside itself
    var d = new Transfer ({ Path.build_filename (a, "Budget 2027.ods") }, a, false);
    yield d.run ();
    yes (exists (Path.build_filename (a, "Budget 2027 (copy).ods")), "a duplicate");
    var self = new Transfer ({ Path.build_filename (a, "Drafts") }, Path.build_filename (a, "Drafts", "old"), true);
    yield self.run ();
    eq (self.errors.length.to_string (), "1", "a folder into itself refused");

    // moving, then undoing it
    var history = new History ();
    var m = new Transfer ({ Path.build_filename (a, "Budget 2027 (copy).ods") }, Path.build_filename (a, "Drafts"), true);
    yield m.run ();
    yes (exists (Path.build_filename (a, "Drafts", "Budget 2027 (copy).ods")) && !exists (Path.build_filename (a, "Budget 2027 (copy).ods")), "moved");
    var step = new Step (Did.MOVED, "Moving 1 item");
    step.from = m.made_from.data;
    step.to = m.made_to.data;
    history.record (step);
    eq (history.next_label, "Moving 1 item", "what Undo would undo");
    var undone = yield history.undo ();
    eq (undone, "Moving 1 item", "undone");
    yes (exists (Path.build_filename (a, "Budget 2027 (copy).ods")), "back where it was");
    yes (history.next_label == null, "nothing more to undo");
    eq (history.redo_label, "Moving 1 item", "what Redo would do again");
    yield history.redo ();
    yes (exists (Path.build_filename (a, "Drafts", "Budget 2027 (copy).ods")) && history.redo_label == null, "moved again");
    eq (history.next_label, "Moving 1 item", "and can be undone again");
    yield history.undo ();
    yes (exists (Path.build_filename (a, "Budget 2027 (copy).ods")), "back once more");

    // what's kept by path follows an undo
    string followed = "";
    history.moved_back.connect ((from, to) => followed = "%s>%s".printf (Path.get_basename (from[0]), Path.get_basename (to[0])));
    var renamed = new Step (Did.RENAMED, "Renaming");
    FileUtils.set_contents (Path.build_filename (a, "after.txt"), "x");
    renamed.from = { Path.build_filename (a, "before.txt") };
    renamed.to = { Path.build_filename (a, "after.txt") };
    history.record (renamed);
    yield history.undo ();
    eq (followed, "after.txt>before.txt", "undoing a rename says where the file went back to");
    FileUtils.remove (Path.build_filename (a, "before.txt"));

    // a USB stick keeps its own Trash, with places written from the top of the stick
    var stick = Path.build_filename (tmp, "stick");
    var its = Path.build_filename (stick, ".Trash-1000");
    foreach (var dir in new string[] { "files", "info" }) DirUtils.create_with_parents (Path.build_filename (its, dir), 0700);
    trash_override = Path.build_filename (tmp, "trash");
    trash_drives_override = { its };
    FileUtils.set_contents (Path.build_filename (its, "files", "minutes.2.txt"), "minutes");
    FileUtils.set_contents (Path.build_filename (its, "info", "minutes.2.txt.trashinfo"), "[Trash Info]\nPath=June%202026/minutes.txt\nDeletionDate=2026-12-03T10:41:00\n");
    FileUtils.set_contents (Path.build_filename (its, "files", "sly"), "sly");
    FileUtils.set_contents (Path.build_filename (its, "info", "sly.trashinfo"), "[Trash Info]\nPath=../../sly\nDeletionDate=2026-12-03T10:41:00\n");
    eq (trash_count ().to_string (), "2", "a drive's Trash counted with the home folder's");
    var origin = Path.build_filename (stick, "June 2026", "minutes.txt");
    bool there = false;
    foreach (var e in yield list_trash ()) {
        if (e.name == "minutes.txt" && e.place == Path.get_dirname (origin)) there = true;
        if (e.trash_name.has_suffix ("sly")) yes (e.place == null, "a place outside the drive isn't believed");
    }
    yes (there, "listed by the name and place it had");
    var binned = new Step (Did.TRASHED, "Moving to the Trash");
    binned.from = { origin };
    history.record (binned);
    yield history.undo ();
    yes (exists (origin) && !exists (Path.build_filename (its, "info", "minutes.2.txt.trashinfo")), "undone on the stick itself");
    history.record (binned);
    try {
        yield history.undo ();
        error ("said it undid what isn't in the Trash");
    } catch (IOError.NOT_FOUND e) { }
    int stuck = yield empty_trash ();
    yes (stuck == 0 && trash_count () == 0, "and emptied with the rest");
    trash_override = null;
    trash_drives_override = null;

    var incoming = a + "/incoming";
    var landing = b + "/incoming";
    FileUtils.set_contents (incoming, "keep");
    var late = new Transfer ({ incoming }, b, true);
    late.clash = Clash.REPLACE;
    late.remember_conflicts ({ "x" });
    FileUtils.set_contents (landing, "late");
    yield late.run ();
    FileUtils.get_contents (landing, out text);
    yes (late.errors.length == 1 && exists (incoming) && text == "late", "no batch approval for new conflicts");
    var changed = new Transfer ({ incoming }, b, true);
    changed.remember_conflicts ({ "incoming" });
    changed.clash = Clash.REPLACE;
    FileUtils.set_contents (landing, "newer");
    yield changed.run ();
    yes (changed.errors.length == 1 && exists (incoming) && exists (landing), "changed destination protected");
    var cross = new Transfer ({ incoming }, b, true);
    var tree = File.new_for_path (a + "/tree");
    tree.make_directory ();
    tree.get_child ("link").make_symbolic_link ("missing");
    FileUtils.set_contents (a + "/tree/file", "checked");
    yield cross.checked_move (tree, File.new_for_path (b + "/tree"));
    yes (!exists (a + "/tree") && FileUtils.read_link (b + "/tree/link") == "missing", "checked tree move with broken link");
    FileUtils.get_contents (b + "/tree/file", out text);
    eq (text, "checked", "copied bytes");
    var corrupt = new Transfer ({ incoming }, b, true);
    var bad = b + "/bad";
    corrupt.progress.connect (() => {
        if (exists (bad)) { try { FileUtils.set_contents (bad, "oops"); } catch (Error e) { error ("%s", e.message); } }
    });
    try {
        yield corrupt.checked_move (File.new_for_path (incoming), File.new_for_path (bad));
        error ("accepted changed bytes");
    } catch (IOError e) { yes (exists (incoming), "source retained on verification failure"); }

    // renaming many at once, two names swapped
    FileUtils.set_contents (Path.build_filename (b, "x.txt"), "x");
    FileUtils.set_contents (Path.build_filename (b, "y.txt"), "y");
    var o = new RenameOptions ();
    o.mode = RenameMode.REPLACE;
    o.find = "^x$|^y$";
    o.regex = true;
    o.replace_with = "z";
    var clash = rename_preview ({ Path.build_filename (b, "x.txt"), Path.build_filename (b, "y.txt") }, o);
    yes (clash[1].problem != null && clash[1].problem.contains ("Same new name"), "two can't end up with one name");
    var swap = new GenericArray<Renamed> ();
    swap.add (new Renamed (Path.build_filename (b, "x.txt"), "y.txt", null));
    swap.add (new Renamed (Path.build_filename (b, "y.txt"), "x.txt", null));
    var from = new GenericArray<string> ();
    var to = new GenericArray<string> ();
    var errors = new GenericArray<string> ();
    rename_apply (swap, from, to, errors);
    FileUtils.get_contents (Path.build_filename (b, "x.txt"), out text);
    eq (text, "y", "names swapped in two steps");
    eq (to.length.to_string (), "2", "both recorded");
    var swaps = new History ();
    var swapped = new Step (Did.RENAMED, "Renaming");
    swapped.from = from.data;
    swapped.to = to.data;
    swaps.record (swapped);
    yield swaps.undo ();
    FileUtils.get_contents (Path.build_filename (b, "x.txt"), out text);
    eq (text, "x", "swapped names swapped back by Undo");
    yield swaps.redo ();
    FileUtils.get_contents (Path.build_filename (b, "x.txt"), out text);
    eq (text, "y", "and again by Redo");
    yield swaps.undo ();
    swaps.record (new Step (Did.MADE, "Making"));
    yes (swaps.redo_label == null, "something new leaves nothing to redo");

    // earlier versions
    var doc = Path.build_filename (a, "Drafts", "speech.odt");
    bool kept = yield keep_version (doc);
    yes (kept, "a version kept");
    kept = yield keep_version (doc);
    yes (!kept, "the same version isn't kept twice");
    FileUtils.set_contents (doc, "speech, longer");
    File.new_for_path (doc).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 2000000000, FileQueryInfoFlags.NONE);
    kept = yield keep_version (doc);
    yes (kept, "a changed one is");
    var vs = versions_of (doc);
    eq (vs.length.to_string (), "2", "two versions");
    yes (vs[0].when == 2000000000, "newest first");
    yield restore_version (doc, vs[1]);
    FileUtils.get_contents (doc, out text);
    eq (text, "speech", "an earlier version put back");

    // archives, when bsdtar is here (libarchive)
    if (which ("bsdtar") != null) {
        var zip = Path.build_filename (tmp, "Drafts.zip");
        yield pack_new (a, { "Drafts" }, zip);
        try { yield pack_new (a, { "incoming" }, zip); error ("overwrote archive"); } catch (Error e) { }
        yes (exists (zip), "packed");
        var into = Path.build_filename (tmp, "out");
        DirUtils.create_with_parents (into, 0755);
        var made = yield extract (zip, into);
        eq (made, Path.build_filename (into, "Drafts"), "one folder inside lands as it is");
        yes (exists (Path.build_filename (into, "Drafts", "old", "notes.txt")), "with everything in it");
        var again = yield extract (zip, into);
        eq (again, Path.build_filename (into, "Drafts 2"), "again: beside, not over");
    }

    // searching below a folder: nearest first
    var found = yield search_below (tmp, "notes", false, 50, null);
    yes (found.length >= 2, "found in both copies");
    yes (found[0].place == Path.build_filename (a, "Drafts", "old") || found[0].place == Path.build_filename (b, "Drafts", "old"), "with the folder each is in");
}

/// A Windows drive's folders, found and copied.
async void windows_drive (string tmp) throws Error {
    string drive = Path.build_filename (tmp, "win dows"), here = Path.build_filename (tmp, "here");
    string ana = Path.build_filename (drive, "Users", "Ana");
    foreach (var d in new string[] { "Windows", "Users/Public/AppData", "Users/Ana/AppData", "Users/Ana/Documents/Letters", "Users/Ana/Music", "Users/Ana/OneDrive/Documents" })
        DirUtils.create_with_parents (Path.build_filename (drive, d), 0755);
    FileUtils.set_contents (ana + "/Documents/Letters/one.txt", "hello");
    FileUtils.set_contents (ana + "/Documents/desktop.ini", "x");
    FileUtils.set_contents (ana + "/Music/desktop.ini", "x");
    FileUtils.set_contents (ana + "/OneDrive/Documents/two.txt", "cloud");
    FileUtils.chmod (ana + "/Documents/Letters/one.txt", 0777);
    FileUtils.symlink (ana + "/Music", ana + "/Documents/My Music");

    var mounts = "/dev/sda1 / ext4 rw 0 0\n/dev/sda3 %s fuseblk ro 0 0\n/dev/sda4 /nowhere ntfs3 ro 0 0\n".printf (drive.replace (" ", "\\040"));
    var roots = WindowsDrive.roots (mounts);
    yes (roots.length == 1 && roots[0] == drive, "the Windows drive among the mounts, with a space in its name");
    var people = WindowsDrive.people (drive);
    yes (people.length == 1 && people[0].name == "Ana", "the people, without Public");
    var folders = WindowsDrive.folders (people[0]);
    yes (folders.length == 2 && folders[0].label == "Documents" && folders[1].label == "Documents in OneDrive", "folders with something in them");

    bool guarded = Posix.getuid () != 0;                  // root reads everything
    if (guarded) {
        FileUtils.set_contents (ana + "/Documents/away.txt", "online only");
        FileUtils.chmod (ana + "/Documents/away.txt", 0);
    }
    for (int round = 0; round < 2; round++) {
        var copy = new WindowsDrive.Copy ();
        yield copy.count (folders);
        yes (copy.total > 0, "counted");
        yield copy.run (folders, (place) => { return here; });
        eq (copy.files.to_string (), "2", "files copied");
        eq (copy.missed.to_string (), guarded ? "1" : "0", "one that can't be read is counted, and the rest still comes");
    }
    string text;
    FileUtils.get_contents (here + "/From Windows/Letters/one.txt", out text);
    eq (text, "hello", "what's in it");
    yes (exists (here + "/From Windows (OneDrive)/two.txt"), "OneDrive's kept apart");
    yes (!exists (here + "/From Windows/desktop.ini") && !exists (here + "/From Windows/My Music") && !exists (here + "/From Windows/away.txt"), "without Windows' notes and links, or half of a file");
    yes (!FileUtils.test (here + "/From Windows/Letters/one.txt", FileTest.IS_EXECUTABLE), "a letter isn't a program");
    yes (exists (here + "/From Windows (copy)/Letters/one.txt"), "a second time goes beside the first");

    var stopped = new WindowsDrive.Copy ();
    stopped.cancel.cancel ();
    yield stopped.run (folders, (place) => { return here + "/none"; });
    yes (stopped.files == 0 && stopped.missed == 0 && !exists (here + "/none"), "stopped before it began");
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/windows-drive", () => {
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("windows-XXXXXX"); } catch (Error e) { error (e.message); }
        var loop = new MainLoop ();
        windows_drive.begin (tmp, (obj, res) => {
            try { windows_drive.end (res); } catch (Error e) { error ("windows drive: %s", e.message); }
            loop.quit ();
        });
        loop.run ();
    });

    Test.add_func ("/files", () => {
        yes (kind_of ("Budget 2027.ods", false) == FileKind.SPREADSHEET, "a spreadsheet");
        yes (kind_of ("photos.tar.gz", false) == FileKind.ARCHIVE, "an archive by its two extensions");
        yes (kind_of ("Meeting.OGG", false) == FileKind.AUDIO, "any case");
        yes (kind_of ("README", false, "text/plain") == FileKind.TEXT, "by its content type when the name doesn't say");
        yes (kind_of ("Drafts.odt", true) == FileKind.FOLDER, "a folder is a folder, whatever it's called");
        yes (group_of (FileKind.PDF) == KindGroup.DOCUMENTS, "PDFs with the documents");
        string stem, ext;
        split_name ("photos.tar.gz", out stem, out ext);
        eq (stem + "|" + ext, "photos|.tar.gz", "two-part extensions");
        split_name (".bashrc", out stem, out ext);
        eq (stem + "|" + ext, ".bashrc|", "a dot file has no extension");
        eq (archive_base ("Old minutes 2025.tar.gz"), "Old minutes 2025", "an archive's name without its extension");
        eq (file_size_text (512), "512 B", "bytes");
        eq (file_size_text (86016), "84 KB", "no .0");
        eq (file_size_text (2516582), "2.4 MB", "one figure after the point");
        eq (file_size_text ((int64) 412 * 1024 * 1024 * 1024), "412 GB", "gigabytes");
        eq (items_text (1) + ", " + items_text (6), "1 item, 6 items", "items");
        var now = new DateTime.local (2026, 12, 3, 12, 0, 0);
        eq (when_text (new DateTime.local (2026, 12, 3, 10, 41, 0).to_unix (), now), "Today 10:41", "today");
        eq (when_text (new DateTime.local (2026, 12, 2, 17, 20, 0).to_unix (), now), "Yesterday 17:20", "yesterday");
        eq (when_text (new DateTime.local (2026, 11, 28, 9, 0, 0).to_unix (), now), "Sat 28 Nov", "this week");
        eq (when_text (new DateTime.local (2026, 11, 26, 9, 0, 0).to_unix (), now), "26 Nov", "a week ago: the date");
        eq (when_text (new DateTime.local (2026, 1, 14, 9, 0, 0).to_unix (), now), "14 Jan", "this year");
        eq (when_text (new DateTime.local (2025, 1, 14, 9, 0, 0).to_unix (), now), "14 Jan 2025", "before");
        eq (left_text (41) + " " + left_text (3725), "0:41 1:02:05", "time left");
        var c = crumbs ("/home/ana/Documents/Committee", "/home/ana");
        eq (c.length.to_string (), "3", "home and two folders");
        eq (c[0].label + "|" + c[2].label + "|" + c[1].path, "Home|Committee|/home/ana/Documents", "their names and paths");
        var r = crumbs ("/etc/pacman.d", "/home/ana");
        eq (r[0].label + "|" + r[1].path + "|" + r[2].path, "This computer|/etc|/etc/pacman.d", "outside home");
        eq (place_text ("/home/ana/Documents", "/home/ana"), "Home › Documents", "as a line");
        eq (string.joinv (" ", folder_pictures ("/home/ana/Music", "/home/ana")), "folder-music folder folder-symbolic", "a usual folder's own mark");
        eq (string.joinv (" ", folder_pictures ("/home/ana", "/home/ana")), "user-home folder folder-symbolic", "home's");
        eq (string.joinv (" ", folder_pictures ("/home/ana/Documents/Music", "/home/ana")), "folder folder-symbolic", "only the usual ones, not others by the name");
        yes (name_matches ("Minutes 26 November.odt", search_words ("nov  minutes")), "every word, any order, any case");
        yes (!name_matches ("Minutes.odt", search_words ("minutes budget")), "all the words");

        // what a search is narrowed to
        var noon = new DateTime.local (2027, 3, 10, 15, 0, 0);
        var small = new Entry ("/t/small.txt", "small.txt", false);
        small.size = 10;
        small.modified = new DateTime.local (2027, 3, 10, 1, 0, 0).to_unix ();
        var limits = new SearchLimits ();
        yes (limits.allow (small, noon), "no limits, anything");
        limits.age = SearchAge.TODAY;
        yes (limits.allow (small, noon), "changed today");
        small.modified = new DateTime.local (2027, 3, 9, 23, 0, 0).to_unix ();
        yes (!limits.allow (small, noon), "changed yesterday, not today");
        limits.age = SearchAge.WEEK;
        limits.size = SearchSize.SMALL;
        yes (limits.allow (small, noon), "this week and small");
        limits.size = SearchSize.LARGE;
        yes (!limits.allow (small, noon), "not large");
        limits.size = SearchSize.SMALL;
        small.is_dir = true;
        yes (!limits.allow (small, noon), "a folder has no size");

        // typing a name
        var typed = new GLib.ListStore (typeof (Entry));
        foreach (var n in new string[] { "Archive", "Budget", "budget 2", "Élan", "bylaws" }) {
            typed.append (new Entry ("/t/" + n, n, false));
        }
        eq (jump_to (typed, "b", 0).to_string (), "1", "the first that begins with it");
        eq (jump_to (typed, "bb", 1).to_string (), "2", "the letter again: the next one");
        eq (jump_to (typed, "bb", 4).to_string (), "1", "and round to the start");
        eq (jump_to (typed, "by", 1).to_string (), "4", "two letters");
        eq (jump_to (typed, "é", 0).to_string (), "3", "any case, accents too");
        yes (jump_to (typed, "x", 0) == uint.MAX, "none");
        yes (kind_of ("Report.cbdoc", false) == FileKind.DOCUMENT && kind_of ("Talk.cbslides", false) == FileKind.PRESENTATION
             && kind_of ("Talk.rsslides", false) == FileKind.PRESENTATION, "Writer's and Slides' own files");
        string? origin;
        int64 when;
        yes (parse_trashinfo ("[Trash Info]\nPath=/home/ana/My%20Notes.txt\nDeletionDate=2026-12-03T10:41:00\n", out origin, out when), "a .trashinfo");
        eq (origin, "/home/ana/My Notes.txt", "where it came from, unescaped");
        yes (when == new DateTime.local (2026, 12, 3, 10, 41, 0).to_unix (), "when it was deleted, in local time");
        yes (!parse_trashinfo ("[Other]\nPath=/x\n", out origin, out when), "only its own section");
        eq (number_name ("Trip ###", 7, "x"), "Trip 007", "numbered with zeros");
        eq (number_name ("* - #", 12, "Banner"), "Banner - 12", "the old name kept");
        eq (number_name ("Photo", 3, "x"), "Photo 3", "no # puts the number at the end");
        eq (change_case ("meeting MINUTES-draft", CaseKind.TITLE), "Meeting Minutes-Draft", "title case");
        eq (change_case ("MEETING minutes", CaseKind.SENTENCE), "Meeting minutes", "sentence case");
        var o = new RenameOptions ();
        o.mode = RenameMode.NUMBER;
        o.pattern = "Banner ##";
        var p = rename_preview ({ "/nowhere/a.png", "/nowhere/b.png" }, o);
        eq (p[0].new_name + "|" + p[1].new_name, "Banner 01.png|Banner 02.png", "extensions kept");
        o.mode = RenameMode.REPLACE;
        o.find = "A";
        o.replace_with = "x/y";
        p = rename_preview ({ "/nowhere/a.png" }, o);
        eq (p[0].problem, "A name can't contain “/”.", "no slashes");
        o.find = "[";
        o.regex = true;
        p = rename_preview ({ "/nowhere/a.png" }, o);
        yes (p[0].problem != null && p[0].problem.has_prefix ("Not a valid pattern"), "a broken pattern said so");
        yes (!versionable (new Entry ("/x/Drafts", "Drafts", true)), "folders have no versions");
        var doc = new Entry ("/x/a.odt", "a.odt", false);
        doc.size = 100;
        yes (versionable (doc), "documents do");
        eq (moved_path ("/h/a/b/c.txt", "/h/a", "/h/z"), "/h/z/b/c.txt", "inside what moved");
        eq (moved_path ("/h/ab", "/h/a", "/h/z"), "/h/ab", "not a folder of a similar name");
        eq (string.joinv ("|", drive_mounts ("/dev/sda2 / ext4 rw 0 0\nproc /proc proc rw 0 0\n/dev/sdb1 /run/media/ana/MY\\040STICK vfat rw 0 0\nserver:/x /mnt/x nfs rw 0 0\n")),
            "/run/media/ana/MY STICK", "only the drives, spaces and all");
        // a folder read again: only what's different changes
        foreach (var in_order in new bool[] { true, false }) {
            var shown = new GLib.ListStore (typeof (Entry));
            var first = new GenericArray<Entry> ();
            foreach (var n in new string[] { "a", "b", "c", "d" }) { var e = new Entry ("/f/" + n, n, false); e.size = 1; first.add (e); }
            update_entries (shown, first, in_order);
            var again = new GenericArray<Entry> ();
            foreach (var n in new string[] { "a", "b", "c2", "d" }) { var e = new Entry ("/f/" + n, n, false); e.size = n == "b" ? 2 : 1; again.add (e); }
            update_entries (shown, again, in_order);
            string names = "";
            for (uint i = 0; i < shown.get_n_items (); i++) names += ((Entry) shown.get_item (i)).name + " ";
            eq (names, in_order ? "a b c2 d " : "a d b c2 ", "the folder as it is now");
            yes (shown.get_item (0) == first[0] && shown.get_item (in_order ? 3 : 1) == first[3], "what didn't change is left alone");
        }
        var bm = Bookmarks.parse ("file:///home/ana/Banner%20artwork\nsftp://server/x Server\nfile:///home/ana/Committee Committee work\n");
        var pins = bm.pins ();
        eq (pins.length.to_string (), "2", "only local folders are pins");
        eq (pins[0].label + "|" + pins[0].path, "Banner artwork|/home/ana/Banner artwork", "a pin without a label: its folder's name");
        eq (pins[1].label, "Committee work", "with one");
        bm.moved ("/home/ana/Committee", "/home/ana/Party/Committee");
        bm.remove ("/home/ana/Banner artwork");
        bm.add ("/home/ana/Leaflets");
        eq (bm.to_text (), "sftp://server/x Server\nfile:///home/ana/Party/Committee Committee work\nfile:///home/ana/Leaflets\n", "the others kept as they were");
        eq (string.joinv (",", parse_remotes ("gdrive:\nnextcloud:\n\n")), "gdrive,nextcloud", "rclone's remotes");
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("files-XXXXXX"); } catch (Error e) { error (e.message); }
        var store = new FilesStore (Path.build_filename (tmp, "files.json"));
        store.toggle_star ("/home/ana/Committee/Budget 2027.ods");
        store.tag ("/home/ana/Committee/Budget 2027.ods", "Committee", true);
        store.tag ("/home/ana/Committee/Minutes.odt", "Due Friday", true);
        store.shelve ({ "/home/ana/Drafts/Speech.odt" });
        store.view = "columns";
        store.name_width = 300;
        store.save ();
        store.set_view ("/home/a/Pictures", "grid");
        store.set_view ("/home/a/Same", store.view);
        store.save ();
        var back = FilesStore.load (store.file);
        eq (back.view_of ("/home/a/Pictures"), "grid", "a folder's own view kept");
        yes (back.view_of ("/home/a/Same") == null, "the usual view isn't kept for each folder");
        back.moved ("/home/a/Pictures", "/home/a/Photos");
        eq (back.view_of ("/home/a/Photos"), "grid", "its view follows a renamed folder");
        back.set_view_everywhere ("columns");
        yes (back.view_of ("/home/a/Photos") == null && back.view == "columns", "one view everywhere");
        back = FilesStore.load (store.file);
        yes (back.is_starred ("/home/ana/Committee/Budget 2027.ods") && back.view == "columns" && back.name_width == 300, "kept and read back");
        eq (string.joinv (",", back.tags_of ("/home/ana/Committee/Budget 2027.ods")), "Committee", "tags");
        yes (back.tag_colour ("Due Friday") == 1, "each tag its colour, in turn");
        back.moved ("/home/ana/Committee", "/home/ana/Party");
        yes (back.is_starred ("/home/ana/Party/Budget 2027.ods") && back.has_tag ("/home/ana/Party/Minutes.odt", "Due Friday"), "stars and tags follow a move");
        back.forget ("/home/ana/Party");
        yes (!back.tagged ("/home/ana/Party/Minutes.odt") && back.starred.length == 0, "and go with what's deleted");
        yes (back.on_shelf ("/home/ana/Drafts/Speech.odt"), "the Shelf kept");
        try { FileUtils.set_contents (Path.build_filename (tmp, "settings.json"), "{\"StarredPaths\": [\"/s\"], \"PinnedFolders\": [\"/p q\"]}"); } catch (Error e) { }
        var fresh = new FilesStore (Path.build_filename (tmp, "new.json"));
        var marks = new Bookmarks ();
        fresh.import_shell (Path.build_filename (tmp, "settings.json"), marks);
        yes (fresh.is_starred ("/s") && marks.has ("/p q"), "the shell's stars and pins brought over");

        var loop = new MainLoop ();
        files_on_disk.begin (tmp, (obj, res) => {
            try { files_on_disk.end (res); } catch (Error e) { error ("files on disk: %s", e.message); }
            loop.quit ();
        });
        loop.run ();
    });

    return Test.run ();
}
