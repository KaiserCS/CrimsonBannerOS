// SPDX-License-Identifier: GPL-3.0-or-later
// The utilities' model: the calculator's arithmetic and keys, times as the clock shows them, notes on disk (saved,
// pinned, searched, deleted), Voice Memos' recording pipeline; Image Viewer's folder, turns and zooms, the screenshot
// and recording programs, Camera's FFmpeg and the calendar's events.
using Utility;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) { if (!ok) error ("%s", what); }

Calc keys (string seq, bool precedence = false) {
    var c = new Calc ();
    c.precedence = precedence;
    foreach (var k in seq.split (" ")) {
        switch (k) {
        case "C": c.clear_all (); break;
        case "CE": c.clear_entry (); break;
        case "<": c.backspace (); break;
        case "=": c.equals (); break;
        case "(": c.open_bracket (); break;
        case ")": c.close_bracket (); break;
        case "±": c.negate (); break;
        case "%": c.percent (); break;
        case "E": c.exponent (); break;
        case "pi": case "e": c.constant (k); break;
        case "+": case "-": case "*": case "/": case "^": case "root": case "mod":
        case "and": case "or": case "xor": case "lsh": case "rsh": c.apply_op (k); break;
        default:
            if (k.get_char (0).isalpha () || k.has_prefix ("si:")) c.unary (k);
            else foreach (var ch in k.to_utf8 ()) c.digit (ch.to_string ());
            break;
        }
    }
    return c;
}

Calc sci (string seq) { return keys (seq, true); }

bool near (double got, double want, double within) { return (got - want).abs () <= within; }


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

    Test.add_func ("/calculator", () => {
        eq (keys ("12 + 30 =").display, "42", "12 + 30");
        eq (keys ("2 + 3 + 4 =").display, "9", "chained");
        var chain = keys ("2 + 3 *");
        yes (chain.display == "5" && chain.pending == "2 + 3 ×", "the sum so far, worked out as the next operator comes");
        eq (keys ("2 + 3 * 4 =").display, "20", "Standard works left to right, as a desk calculator");
        eq (keys ("7 / 2 =").display, "3.5", "a point, whatever the locale");
        eq (keys ("1 / 0 =").display, "Error", "dividing by nothing");
        eq (keys ("1 / 0 = 5").display, "5", "a digit after an error starts again");
        eq (keys ("0.1 + 0.2 =").display, "0.3", "fifteen figures, as .NET's G15");
        eq (keys ("1.2.3").display, "1.23", "one point");
        eq (keys (".5").display, "0.5", "a point first");
        eq (keys ("123 <").display, "12", "backspace");
        eq (keys ("5 <").display, "0", "backspace to nothing");
        eq (keys ("9 + 8 CE 1 =").display, "10", "CE clears only this number");
        var c = keys ("9 + 8 C");
        yes (c.display == "0" && c.pending == "", "C clears everything");
        eq (Calc.format (1e20), "1E+20", "large numbers");
        eq (Calc.format (-0.25), "-0.25", "negative");
        eq (keys ("5 + *").pending, "5 ×", "a second operator replaces the first");
        eq (keys ("5 + 3 = * 2 =").display, "16", "going on from a result");
        eq (keys ("5 + 3 = 2").display, "2", "a digit after Equals starts again");
        eq (keys ("5 + 3 =").pending, "5 + 3 =", "the finished calculation stays above the result");
        eq (keys ("5 ± ± ±").display, "-5", "± while typing");
        eq (keys ("200 + 10 % =").display, "220", "a percentage of what came before");
        eq (keys ("50 * 10 % =").display, "5", "a hundredth when multiplying");
        eq (keys ("9 sqrt + 1 =").pending, "√(9) + 1 =", "a function, as written");
        eq (keys ("4 recip").display, "0.25", "1/x");
        eq (keys ("0 recip").display, "Error", "1/0");
    });

    Test.add_func ("/calculator/scientific", () => {
        eq (sci ("2 + 3 * 4 =").display, "14", "multiplying first");
        eq (sci ("2 * 3 + 4 =").display, "10", "left to right at the same rank");
        eq (sci ("2 ^ 3 ^ 2 =").display, "512", "powers from the right");
        eq (sci ("2 + 3 * 4 ^ 2 =").display, "50", "powers before multiplying");
        eq (sci ("( 2 + 3 ) * 4 =").display, "20", "brackets");
        eq (sci ("( 2 + 3 ) * 4 =").pending, "(2 + 3) × 4 =", "brackets, as written");
        eq (sci ("2 * ( 3 + ( 4 - 1 ) ) =").display, "12", "brackets inside brackets");
        eq (sci ("2 * ( 3 + 4").pending, "2 × (3 +", "an open bracket, as written");
        eq (sci ("2 * ( 3 + 4 =").display, "14", "Equals closes what's open");
        var open = sci ("( ( 1");
        eq (open.open_brackets.to_string (), "2", "brackets counted");
        eq (sci ("30 sin").display, "0.5", "sin in degrees");
        eq (sci ("180 sin").display, "0", "sin 180° is nought, not 1.2E-16");
        eq (sci ("90 tan").display, "Error", "tan 90° has no value");
        eq (sci ("1 atan").display, "45", "inverse tangent in degrees");
        var rad = new Calc ();
        rad.angle = Angle.RADIANS;
        rad.constant ("pi"); rad.unary ("cos");
        eq (rad.display, "-1", "radians");
        var grad = new Calc ();
        grad.angle = Angle.GRADIANS;
        grad.digit ("1"); grad.digit ("0"); grad.digit ("0"); grad.unary ("sin");
        eq (grad.display, "1", "gradians");
        eq (sci ("5 fact").display, "120", "factorial");
        eq (sci ("2.5 fact").display, "Error", "factorial of whole numbers only");
        eq (sci ("100 log").display, "2", "log");
        eq (sci ("1 exp ln").display, "1", "e^x and ln");
        eq (sci ("27 cbrt").display, "3", "cube root");
        eq (sci ("8 root 3 =").display, "2", "y-th root");
        eq (sci ("8 ± root 3 =").display, "-2", "odd roots of negatives");
        eq (sci ("17 mod 5 =").display, "2", "mod");
        eq (sci ("-1 sqrt").display, "Error", "no real square root");
        eq (sci ("1.5 E 3").display, "1.5E+3", "exponent typed");
        eq (sci ("1.5 E 3 ± + 1 =").display, "1.0015", "a negative exponent");
        eq (sci ("pi * 2 =").pending, "π × 2 =", "π, as written");
        eq (sci ("2 sqr sqr").pending, "sqr(sqr(2))", "functions of functions");
        eq (sci ("3 + 4 sqr =").display, "19", "a function binds tightest");
    });

    Test.add_func ("/calculator/engineering", () => {
        eq (Calc.format_eng (4700), "4.7E+03", "engineering notation");
        eq (Calc.format_eng (0.000022), "22E-06", "small numbers");
        eq (Calc.format_eng (-123456), "-123.456E+03", "negative");
        eq (Calc.format_eng (999.9999999999999), "1E+03", "rounded up to the next thousand");
        eq (Calc.format_eng (12), "12", "no exponent below a thousand");
        eq (Calc.format_si (4700), "4.7 k", "kilo");
        eq (Calc.format_si (2.2e-7), "220 n", "nano");
        eq (Calc.format_si (1e15), "1E+15", "beyond tera");
        eq (sci ("4.7 si:k").display, "4700", "an SI prefix multiplies");
        eq (sci ("4.7 si:k * 2 =").pending, "4.7k × 2 =", "and reads as written");
        eq (sci ("10 si:µ").display, "1E-05", "micro");
        eq (Calc.in_base (255, 16), "FF", "hex");
        eq (Calc.in_base (8, 8), "10", "octal");
        eq (Calc.in_base (5, 2), "0101", "binary in fours");
        eq (Calc.in_base (-1, 16), "FFFFFFFFFFFFFFFF", "two's complement");
        eq (Calc.in_base (12.9, 10), "12", "the whole part");
        yes (Calc.in_base (1e30, 16) == null, "too big for 64 bits");
        eq (sci ("12 and 10 =").display, "8", "AND");
        eq (sci ("12 or 3 =").display, "15", "OR");
        eq (sci ("12 xor 10 =").display, "6", "XOR");
        eq (sci ("0 not").display, "-1", "NOT");
        eq (sci ("1 lsh 4 =").display, "16", "shift left");
        eq (sci ("256 rsh 4 =").display, "16", "shift right");
        eq (sci ("1 or 2 and 3 =").display, "3", "AND before OR");
        eq (sci ("1 + 1 lsh 2 =").display, "8", "adding before shifting");
        var e = new Calc ();
        e.engineering = true;
        e.digit ("4"); e.digit ("7"); e.digit ("0"); e.digit ("0");
        eq (e.display, "4700", "typed as typed");
        e.equals ();
        eq (e.display, "4.7E+03", "the result in engineering notation");
    });

    Test.add_func ("/calculator/history", () => {
        string dir;
        try { dir = DirUtils.make_tmp ("calc-test-XXXXXX"); } catch (Error e) { error (e.message); }
        var path = Path.build_filename (dir, "calculator.json");
        var s = new CalcStore (path);
        s.load ();
        yes (s.entries.length == 0 && s.mode == CalcMode.STANDARD, "nothing yet");
        var c = new Calc ();
        c.calculated.connect ((x, r) => s.add (x, r));
        c.digit ("2"); c.apply_op ("+"); c.digit ("3"); c.equals ();
        c.digit ("5"); c.equals ();
        c.digit ("9"); c.unary ("sqrt"); c.equals ();
        eq (s.entries.length.to_string (), "2", "a plain number is no calculation");
        eq (s.entries[0].expression, "√(9)", "newest first");
        eq (s.entries[1].result, "5", "its result");
        s.mode = CalcMode.ENGINEERING;
        s.angle = Angle.GRADIANS;
        s.try_save ();
        var again = new CalcStore (path);
        again.load ();
        yes (again.entries.length == 2 && again.entries[1].expression == "2 + 3", "read back");
        yes (again.mode == CalcMode.ENGINEERING && again.angle == Angle.GRADIANS, "the mode and angle kept");
        for (int i = 0; i < CalcStore.LIMIT + 5; i++) again.add ("%d + 1".printf (i), (i + 1).to_string ());
        eq (again.entries.length.to_string (), CalcStore.LIMIT.to_string (), "at most a hundred");
        again.clear ();
        var cleared = new CalcStore (path);
        cleared.load ();
        yes (cleared.entries.length == 0 && cleared.mode == CalcMode.ENGINEERING, "cleared, the mode kept");
        try {
            FileUtils.set_contents (path, "{ \"mode\": 7, \"history\": [ 1, { \"expression\": \"1 + 1\" }, { \"expression\": \"2 × 2\", \"result\": \"4\" } ] }");
        } catch (Error e) { error (e.message); }
        var odd = new CalcStore (path);
        odd.load ();
        yes (odd.mode == CalcMode.STANDARD && odd.entries.length == 1 && odd.entries[0].result == "4", "a strange file read as far as it makes sense");
        try { FileUtils.set_contents (path, "not json {"); } catch (Error e) { error (e.message); }
        var broken = new CalcStore (path);
        broken.load ();
        yes (broken.entries.length == 0, "a damaged file starts empty");
        var nowhere = new CalcStore (Path.build_filename (dir, "missing", "calculator.json"));
        Test.expect_message (null, LogLevelFlags.LEVEL_WARNING, "*Calculator history not saved*");
        nowhere.add ("1 + 1", "2");
        Test.assert_expected_messages ();
        yes (nowhere.entries.length == 1, "a failed write keeps the history in memory");
        FileUtils.remove (path);
        DirUtils.remove (dir);
    });

    Test.add_func ("/calculator/financial", () => {
        // as a spreadsheet's PMT, FV, NPER and RATE work them out
        var loan = new Tvm ();
        loan.n = 360; loan.rate = 5; loan.pv = 200000; loan.fv = 0;
        yes (near (loan.solve (TvmField.PMT), -1073.64, 0.005), "a mortgage's monthly payment");
        eq (Tvm.figure (TvmField.PMT, loan.pmt), "-1073.64", "to the cent");
        yes (near (loan.total_interest (), 186511.57, 0.05), "the interest over the loan");
        yes (near (loan.solve (TvmField.PV), 200000, 1e-6), "and back to what was borrowed");
        var save = new Tvm ();
        save.n = 10; save.rate = 6; save.pv = -500; save.pmt = -200; save.at_start = true;
        yes (near (save.solve (TvmField.FV), 2581.40, 0.005), "savings paid at the start of each month");
        var nper = new Tvm ();
        nper.rate = 12; nper.pmt = -100; nper.pv = -1000; nper.fv = 10000; nper.at_start = true;
        yes (near (nper.solve (TvmField.N), 59.6738, 0.0001), "how many payments");
        var rate = new Tvm ();
        rate.n = 48; rate.pmt = -200; rate.pv = 8000;
        yes (near (rate.solve (TvmField.RATE), 9.2418, 0.0005), "the yearly rate");
        var flat = new Tvm ();
        flat.n = 10; flat.rate = 0; flat.pv = 1000;
        yes (near (flat.solve (TvmField.PMT), -100, 1e-9), "no interest");
        var none = new Tvm ();
        none.n = 10; none.pv = 1000; none.pmt = 100; none.fv = 1000;
        yes (none.solve (TvmField.RATE).is_nan (), "no rate makes paying in and getting back agree");
        var yearly = new Tvm ();
        yearly.per_year = 1; yearly.n = 2; yearly.rate = 10; yearly.pv = -100;
        yes (near (yearly.solve (TvmField.FV), 121, 1e-9), "yearly compounding");
        eq (CalcMode.from_id ("financial").title (), "Financial", "modes by name");
        eq (CalcMode.from_id ("nonsense").id (), "standard", "Standard otherwise");
    });

    Test.add_func ("/clock", () => {
        eq (stopwatch_text (0), "00:00.00", "nothing yet");
        eq (stopwatch_text (187250000), "03:07.25", "3:07.25");
        eq (stopwatch_text (3723990000), "62:03.99", "minutes past the hour");
        eq (timer_text (299000001), "05:00", "rounded up to the second");
        eq (timer_text (0), "00:00", "time's up");
        eq (timer_text (-5), "00:00", "not below nothing");
        eq (duration_text (65000000), "1:05", "a minute");
        eq (duration_text (3723000000), "1:02:03", "an hour");
    });

    Test.add_func ("/notes", () => {
        string dir;
        try { dir = DirUtils.make_tmp ("notes-test-XXXXXX"); } catch (Error e) { error (e.message); }
        var s = new NoteStore (dir);
        s.load ();
        yes (s.notes.length == 0, "none yet");
        Note a, b;
        try {
            a = s.create ();
            s.save (a, "\n  Shopping list  \nBread\nTea\n");
            b = s.create ();
            s.save (b, "Committee\nThe next release");
        } catch (Error e) { error (e.message); }
        eq (a.title, "Shopping list", "the first line, trimmed");
        eq (a.preview, "Bread", "the next line");
        eq (new Note ("x").title, "New note", "an empty note");
        eq (new Note ("x").preview, "No additional text", "nothing more");
        a.pinned = true;
        s.save_pins ();
        var again = new NoteStore (dir);
        again.load ();
        yes (again.notes.length == 2, "two notes read back");
        var l = again.list ("");
        eq (l[0].title, "Shopping list", "pinned first");
        yes (l[0].pinned && !l[1].pinned, "the pin kept");
        yes (again.list ("RELEASE").length == 1, "searched in any case");
        yes (again.list ("nothing").length == 0, "not found");
        var gone = l[1];
        again.take (gone);
        yes (FileUtils.test (gone.path, FileTest.EXISTS), "the file stays until the undo's over");
        again.give_back (gone);
        again.take (gone);
        again.forget (gone);
        yes (!FileUtils.test (gone.path, FileTest.EXISTS), "then it goes");
        eq (word_count ("two words\n"), "2 words  ·  10 characters", "words and characters");
        eq (word_count ("one"), "1 word  ·  3 characters", "one word");
        try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    });

    Test.add_func ("/voice-memos", () => {
        var a = record_args ("/tmp/m.ogg");
        eq (a[0], "-e", "end-of-stream on Ctrl+C: the file is closed properly");
        bool opus = false;
        foreach (var x in a) if (x == "opusenc") opus = true;
        yes (opus, "Opus");
        eq (a[a.length - 1], "location=/tmp/m.ogg", "into the file");
        eq (memo_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Memo 2026-12-02 19-04-05.ogg", "a memo's name");
        eq (safe_name ("  a/b\tc  "), "abc", "no slashes or control characters");
        eq (safe_name (".."), "", "not a folder's name");
        yes (memos_folder ().has_suffix ("/Music/Voice Memos"), "in Music");
    });

    Test.add_func ("/image-viewer", () => {
        try {
            yes (is_image ("a.JPG") && is_image ("b.webp") && !is_image ("c.txt") && !is_image ("png"), "pictures by their ending");
            var dir = DirUtils.make_tmp ("viewer-XXXXXX");
            foreach (var n in new string[] { "b.png", "A.jpg", "notes.txt", ".hidden.png", "c.gif" })
                FileUtils.set_contents (Path.build_filename (dir, n), "x");
            var found = images_in (dir);
            eq (found.length.to_string (), "3", "three pictures, hidden ones left out");
            eq (Path.get_basename (found[0]), "A.jpg", "by name, capitals aside");
            eq (Path.get_basename (found[2]), "c.gif", "by name");
            eq (images_in (dir, 2).length.to_string (), "2", "at most as many as asked");
            try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }

            int rot; bool h, v;
            orientation (6, out rot, out h, out v);
            yes (rot == 90 && !h && !v, "EXIF 6: turned right");
            orientation (5, out rot, out h, out v);
            yes (rot == 270 && h && !v, "EXIF 5: flipped, then turned left");
            orientation (1, out rot, out h, out v);
            yes (rot == 0 && !h && !v, "EXIF 1: as it is");

            yes (fit_zoom (4000, 2000, 0, 1000, 1000, false) == 0.25, "a large picture shrinks to fit");
            yes (fit_zoom (400, 200, 0, 1000, 1000, false) == 1, "fit: a small one stays its size");
            yes (fit_zoom (400, 200, 0, 1000, 1000, true) == 2.5, "zoom to fit: a small one fills");
            yes (fit_zoom (2000, 1000, 90, 1000, 1000, false) == 0.5, "sideways: its height across");
            yes (clamp_zoom (100) == 32 && clamp_zoom (0) == 0.02, "zoom kept to 2%–3200%");
            eq (zoom_text (0.8649), "86%", "zoom as a percentage");
            eq (size_text (500), "1 KB", "at least a kilobyte");
            eq (size_text (655360), "640 KB", "kilobytes");
            eq (size_text (2516582), "2.4 MB", "megabytes, one place, with a point");
            eq (size_text (3145728), "3 MB", "no .0");
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/screenshots", () => {
        var w = screenshot_command ("/tmp/s.png", null, (p) => p == "grim" ? "/usr/bin/grim" : null);
        eq (string.joinv (" ", w), "/usr/bin/grim /tmp/s.png", "grim");
        var g = screenshot_command ("/tmp/s.png", "10,20 300x200", (p) => p == "grim" ? "/usr/bin/grim" : null);
        eq (string.joinv (" ", g), "/usr/bin/grim -g 10,20 300x200 /tmp/s.png", "a part, with -g");
        yes (screenshot_command ("/tmp/s.png", null, (p) => p == "maim" ? "/usr/bin/maim" : null) == null, "grim not installed: null");
        yes (screenshot_missing ().contains ("grim"), "what to install");
        eq (screenshot_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Screenshot 2026-12-02 19-04-05.png", "a screenshot's name");
        yes (screenshots_folder ().has_suffix ("/Screenshots"), "in Pictures/Screenshots");
    });

    Test.add_func ("/screen-recorder", () => {
        Area part = { 10, 20, 300, 200 };
        eq (string.joinv (" ", recorder_args ("/tmp/r.mp4", part, true)), "-g 10,20 300x200 --audio -f /tmp/r.mp4",
            "wf-recorder with the area and the microphone");
        eq (string.joinv (" ", recorder_args ("/tmp/r.mp4", null, false)), "-f /tmp/r.mp4", "wf-recorder, everything");
        eq (recording_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Recording 2026-12-02 19-04-05.mp4", "a recording's name");
    });

    Test.add_func ("/camera", () => {
        try {
            var p = string.joinv (" ", photo_args ("/dev/video0", "/tmp/p.jpg"));
            eq (p, "-loglevel error -y -f v4l2 -i /dev/video0 -frames:v 1 /tmp/p.jpg", "one frame");
            yes (!string.joinv (" ", video_args ("/dev/video0", "/tmp/v.mp4")).contains ("frames"), "a video runs until it's stopped");
            yes (is_camera_photo ("Photo 2026-12-02 19-04-05.jpg") && is_camera_photo ("RedStar_20261202_190405.jpg"), "its photos, and earlier ones");
            yes (!is_camera_photo ("Holiday.jpg") && !is_camera_photo ("Photo.png"), "not other pictures");
            var dev = DirUtils.make_tmp ("dev-XXXXXX");
            foreach (var n in new string[] { "video1", "video0", "null" }) FileUtils.set_contents (Path.build_filename (dev, n), "");
            var cams = camera_devices (dev);
            yes (cams.length == 2 && cams[0].has_suffix ("/video0"), "the video devices, in order");
            var sys = DirUtils.make_tmp ("sys-XXXXXX");
            DirUtils.create_with_parents (Path.build_filename (sys, "video0"), 0755);
            FileUtils.set_contents (Path.build_filename (sys, "video0", "name"), "Integrated Camera: Integrated C\n");
            eq (camera_name ("/dev/video0", sys), "Integrated Camera: Integrated C", "a camera by its driver's name");
            eq (camera_name ("/dev/video1", sys), "/dev/video1", "else by its device");
            try { new Subprocess.newv ({ "rm", "-rf", sys }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
            try { new Subprocess.newv ({ "rm", "-rf", dev }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/calendar", () => {
        try {
            eq (parse_time ("9:30"), "09:30", "an hour of one figure");
            eq (parse_time (" 14:05 "), "14:05", "spaces aside");
            eq (parse_time (""), "", "no time: all day");
            yes (parse_time ("24:00") == null && parse_time ("9:7") == null && parse_time ("noon") == null && parse_time ("9:60") == null, "not times");
            var dir = DirUtils.make_tmp ("calendar-XXXXXX");
            var file = Path.build_filename (dir, "events.json");
            // as the shell writes it (System.Text.Json), with a reminder already shown
            FileUtils.set_contents (file, "[{\"Id\":\"abc\",\"Date\":\"2026-12-02\",\"Time\":\"14:00\",\"Title\":\"Library\",\"Notified\":true}]");
            var s = new EventStore (file);
            s.add ("2026-12-02", "", "Rent");
            s.add ("2026-12-02", "09:30", "Committee");
            s.add ("2026-12-20", "18:00", "Choir");
            var day = s.on ("2026-12-02");
            eq (day.length.to_string (), "3", "the day's three");
            eq (day[0].text (), "All day  Rent", "all day first");
            eq (day[1].title, "Committee", "then by time");
            eq (day[2].id, "abc", "the shell's own, kept");
            var again = new EventStore (file);
            yes (again.on ("2026-12-02")[2].notified, "the reminder shown stays shown");
            yes (again.holidays, "holidays are on by default");
            var busy = again.busy_days (2026, 12);
            yes (busy.length == 5, "two busy days in December, the Day of Persons with Disabilities, Christmas Eve and Christmas");
            yes (again.busy (date_key (new DateTime.local (2026, 12, 25, 0, 0, 0))), "Christmas is marked");
            var christmas = again.on ("2026-12-25");
            yes (christmas.length == 1 && christmas[0].holiday && christmas[0].title == "Christmas Day", "Christmas, as a holiday");
            again.remove (christmas[0].id);
            yes (new EventStore (file).on ("2026-12-25").length == 1, "a holiday can't be deleted");
            again.set_holidays (false);
            yes (!new EventStore (file).holidays, "turned off, and remembered");
            yes (again.busy_days (2026, 12).length == 2 && again.on ("2026-12-25").length == 0, "and not shown");
            yes (!Holidays.shown (dir), "the shell's tile sees the choice too");
            yes (again.busy_days (2026, 11).length == 0, "none in November");
            again.remove (day[1].id);
            eq (new EventStore (file).on ("2026-12-02").length.to_string (), "2", "removed, and saved");
            string text;
            FileUtils.get_contents (file, out text);
            yes (text.contains ("\"Title\"") && text.contains ("\"Notified\""), "the shell's names for the fields: " + text);
            try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/calendar/holidays", () => {
        // 2026's federal holidays, as OPM lists them (with Indigenous Peoples' Day), and the workers' days
        string[,] expected = {
            { "2026-01-01", "New Year's Day" }, { "2026-01-19", "Martin Luther King Jr. Day" },
            { "2026-02-16", "Washington's Birthday" }, { "2026-05-25", "Memorial Day" },
            { "2026-06-19", "Juneteenth" }, { "2026-07-04", "Independence Day" },
            { "2026-07-03", "Independence Day (observed)" }, { "2026-09-07", "Labor Day" },
            { "2026-10-12", "Indigenous Peoples' Day" }, { "2026-11-11", "Veterans Day" },
            { "2026-11-26", "Thanksgiving Day" }, { "2026-12-25", "Christmas Day" },
            { "2026-03-08", "International Women's Day" }, { "2026-04-28", "Workers' Memorial Day" }, { "2026-05-01", "International Workers' Day" },
            { "2026-07-26", "Disability Independence Day" }, { "2026-11-07", "October Revolution Day" },
            { "2026-12-03", "International Day of Persons with Disabilities" }, { "2026-12-24", "Christmas Eve" } };
        for (int i = 0; i < expected.length[0]; i++) eq (Holidays.on (expected[i, 0]) ?? "none", expected[i, 1], expected[i, 0]);
        eq ((Holidays.year (2026).size ()).to_string (), "19", "eleven federal holidays, one observed day, six workers' days and Christmas Eve in 2026");
        eq (Holidays.on ("2027-05-01") ?? "none", "International Workers' Day", "May Day on a Saturday stays on its date");
        yes (Holidays.on ("2027-04-30") == null, "with no observed day");
        yes (Holidays.on ("2026-12-23") == null && Holidays.on ("2026-07-05") == null, "ordinary days");
        yes (Holidays.on ("2026-03-31") == null, "no César Chávez Day");
        eq (Holidays.on ("2027-12-24") ?? "none", "Christmas Day (observed) and Christmas Eve", "Christmas on a Saturday: the Friday before, with Christmas Eve");
        eq (Holidays.on ("2023-01-02") ?? "none", "New Year's Day (observed)", "on a Sunday: the Monday after");
        eq (Holidays.on ("2021-12-31") ?? "none", "New Year's Day (observed)", "1 January 2022 a Saturday: 31 December");
        eq (Holidays.on ("2024-05-27") ?? "none", "Memorial Day", "the last Monday of a month with five");
        eq (Holidays.on ("2025-11-27") ?? "none", "Thanksgiving Day", "the fourth Thursday");
        yes (Holidays.on ("bad") == null && Holidays.on ("") == null, "not dates");
    });

    Test.add_func ("/blocks", () => {
        // a game that starts with the bar: stood up at the right, it fills the last column of two rows
        Games.Blocks g = new Games.Blocks (0);
        for (int seed = 0; seed < 200 && g.piece != 0; seed++) g = new Games.Blocks (seed);
        yes (g.piece == 0, "a game that starts with the bar");
        for (int y = Games.Blocks.ROWS - 2; y < Games.Blocks.ROWS; y++)
            for (int x = 0; x < Games.Blocks.COLS - 1; x++) g.well[x, y] = 2;
        yes (g.rotate (1), "the bar stands up");
        while (g.move (1)) { }
        for (int i = 0; i < 4; i++) { int cx, cy; Games.Blocks.cell (g.piece, g.rotation, i, out cx, out cy); yes (g.x + cx == Games.Blocks.COLS - 1, "at the right"); }
        g.hard_drop ();
        eq (g.lines.to_string (), "2", "two rows cleared");
        yes (g.score >= 300, "two rows at level 1, and the drop: %d".printf (g.score));

        var h = new Games.Blocks (2);
        for (int i = 0; i < 20; i++) h.move (-1);
        for (int i = 0; i < 4; i++) h.rotate (1);
        for (int i = 0; i < 4; i++) { int cx, cy; Games.Blocks.cell (h.piece, h.rotation, i, out cx, out cy); yes (h.x + cx >= 0 && h.x + cx < Games.Blocks.COLS, "inside the well"); }

        var full = new Games.Blocks (3);
        for (int i = 0; i < 200 && !full.over; i++) full.hard_drop ();
        yes (full.over, "the game ends when the well is full");
        yes (new Games.Blocks (1).step_seconds == 0.8, "level 1: a step every 0.8 s");
    });

    Test.add_func ("/mahjongg", () => {
        var g = new Games.Mahjongg (4);
        eq (g.tiles.length.to_string (), "136", "136 tiles");
        int[] count = new int[Games.Mahjongg.FACES];
        foreach (var t in g.tiles) count[t.face]++;
        foreach (var c in count) yes (c == 4, "four of each face");
        for (int seed = 0; seed < 5; seed++) {
            var b = new Games.Mahjongg (seed);
            for (int i = 0; i < 200 && !b.won; i++) {
                Games.Tile? x, y;
                if (b.hint (out x, out y)) yes (b.try_remove (x, y), "a hinted pair goes");
                else b.shuffle ();
            }
            yes (b.won, "board %d cleared".printf (seed));
        }
        var m = new Games.Mahjongg (5);
        Games.Tile? covered = null, other = null;
        foreach (var t in m.tiles) if (t.layer == 0 && !m.is_free (t)) { covered = t; break; }
        foreach (var t in m.tiles) if (t != covered && t.face == covered.face) { other = t; break; }
        yes (!m.try_remove (covered, other), "a covered tile stays");
        yes (!m.undo (), "nothing to undo");
        // every face has its own picture on GNOME Mahjongg's sheet
        bool[] used = new bool[43];
        for (int f = 0; f < Games.Mahjongg.FACES; f++) {
            int i = Games.Mahjongg.sheet_index (f);
            yes (i >= 0 && i <= 41 && !used[i], "face %d has its own picture".printf (f));
            used[i] = true;
        }
        yes (Games.Mahjongg.sheet_index (27) == 12 && Games.Mahjongg.sheet_index (33) == 37, "the East wind, the white dragon");
    });

    Test.add_func ("/gems", () => {
        for (int seed = 0; seed < 10; seed++) {
            var g = new Games.Gems (seed);
            yes (g.match_count () == 0, "no lines to begin with");
            yes (g.has_move (), "a move to make");
        }
        var g = new Games.Gems (6);
        int ax, ay, bx, by;
        yes (g.find_move (out ax, out ay, out bx, out by), "a move");
        yes (g.try_swap (ax, ay, bx, by), "the swap makes a line");
        int chain = 0;
        int[] fell;
        while (g.settle (++chain, out fell) > 0) { }
        yes (g.score > 0, "points");
        yes (g.match_count () == 0, "settled");
        for (int x = 0; x < Games.Gems.SIZE; x++) for (int y = 0; y < Games.Gems.SIZE; y++)
            yes (g.board[x, y] >= 0 && g.board[x, y] < Games.Gems.KINDS, "every cell holds a gem");
        yes (!g.try_swap (0, 0, 2, 0), "only neighbours swap");
    });

    Test.add_func ("/pong", () => {
        var l = Games.pong_levels ();
        eq (l.length.to_string (), "4", "four levels");
        for (int i = 1; i < l.length; i++)
            yes (l[i].ball > l[i - 1].ball && l[i].ai_speed > l[i - 1].ai_speed && l[i].ai_error < l[i - 1].ai_error, "harder step by step");
    });

    Test.add_func ("/scores", () => {
        try {
            var dir = DirUtils.make_tmp ("scores-XXXXXX");
            var settings = Path.build_filename (dir, "settings.json");
            FileUtils.set_contents (settings, "{\"Theme\":\"Dark\",\"PongBest\":17,\"BlocksBest\":12000,\"MahjonggTheme\":\"Postmodern\",\"PongLevel\":2}");
            var file = Path.build_filename (dir, "games.ini");
            var s = new Games.Scores (file, settings);
            yes (s.number ("PongBest") == 17 && s.number ("BlocksBest") == 12000, "the scores the shell kept, taken over");
            yes (s.number ("PongLevel") == 2 && s.text ("MahjonggTheme", "Smooth") == "Postmodern", "and the choices");
            yes (s.number ("GemsBest") == 0, "none yet: 0");
            yes (!s.best ("BlocksBest", 900) && s.best ("BlocksBest", 15000), "only a better score is a best");
            // another game saves meanwhile: both stay
            var other = new Games.Scores (file, settings);
            other.put ("GemsBest", 420);
            yes (other.best ("BreakerBest", 760), "Brick Breaker best saved");
            s.put ("PongAiWins", 3);
            var again = new Games.Scores (file, settings);
            yes (again.number ("GemsBest") == 420 && again.number ("PongAiWins") == 3 && again.number ("BlocksBest") == 15000, "nothing lost");
            FileUtils.set_contents (settings, "{\"PongBest\":99}");
            yes (new Games.Scores (file, settings).number ("PongBest") == 17, "taken over once, not again");
            yes (again.number ("BreakerBest") == 760, "Brick Breaker best kept");
            again.reset_scores ();
            yes (again.number ("GemsBest") == 0 && again.number ("BlocksBest") == 0 && again.number ("BreakerBest") == 0, "scores reset");
            yes (again.number ("PongLevel") == 2 && again.text ("MahjonggTheme", "Smooth") == "Postmodern", "choices preserved");
            s.increment ("PongAiWins");
            yes (s.number ("PongAiWins") == 1 && s.best ("PongBest", 2), "open games honor the reset");
            eq (Games.grouped (1234567), "1,234,567", "thousands grouped");
            eq (Games.grouped (12), "12", "small numbers as they are");
            new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait ();
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/specifications", () => {
        string name;
        int cores, threads;
        parse_cpuinfo ("processor\t: 0\nmodel name\t: Intel(R) Core(TM) i5\nphysical id\t: 0\ncore id\t: 0\n\nprocessor\t: 1\nmodel name\t: x\nphysical id\t: 0\ncore id\t: 0\n\n"
                       + "processor\t: 2\nphysical id\t: 0\ncore id\t: 1\n\nprocessor\t: 3\nphysical id\t: 1\ncore id\t: 1\n", out name, out cores, out threads);
        eq (name, "Intel Core i5", "the processor's name");
        yes (cores == 3 && threads == 4, "cores of two processors");
        parse_cpuinfo ("processor\t: 0\nBogoMIPS\t: 50\n", out name, out cores, out threads);
        yes (name == "" && cores == 0 && threads == 1, "a processor that says little");
        var amd = "# list\n1.0.0\n7480,\tC0,\tAMD Radeon RX 7600 XT\n7480,\tCF,\tAMD Radeon RX 7600\n";
        eq (amdgpu_name (amd, "7480", "cf"), "AMD Radeon RX 7600", "by revision");
        eq (amdgpu_name (amd, "7480", "aa"), "", "a revision not listed");
        var pci = "# list\n1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t7480  Navi 33 [Radeon RX 7600]\n\t\t1002 7480  A board\n10de  NVIDIA Corporation\n\t2484  GA104 [GeForce RTX 3070]\n"
                  + "1af4  Red Hat, Inc.\n\t1050  Virtio 1.0 GPU\n";
        eq (pci_name (pci, "1002", "7480"), "AMD Radeon RX 7600", "AMD");
        eq (pci_name (pci, "10de", "2484"), "NVIDIA GeForce RTX 3070", "NVIDIA");
        eq (pci_name (pci, "1af4", "1050"), "Red Hat, Inc. Virtio 1.0 GPU", "without brackets");
        eq (pci_name (pci, "1002", "2484"), "", "another maker's number");
        try {
            // a whole computer
            var root = DirUtils.make_tmp ("specs-XXXXXX");
            string[] files = {
                "sys/class/dmi/id/sys_vendor", "System manufacturer", "sys/class/dmi/id/product_name", "System Product Name",
                "sys/class/dmi/id/board_vendor", "Example", "sys/class/dmi/id/board_name", "B650", "sys/class/dmi/id/board_serial", "SECRET",
                "proc/cpuinfo", "processor\t: 0\nmodel name\t: Example 5\nphysical id\t: 0\ncore id\t: 0\n",
                "proc/meminfo", "MemTotal: 32715366 kB\nMemAvailable: 1000 kB\nSwapTotal: 0 kB\n",
                "sys/class/drm/card1/device/vendor", "0x1002", "sys/class/drm/card1/device/device", "0x7480", "sys/class/drm/card1/device/revision", "0xcf",
                "sys/class/drm/card1/device/mem_info_vram_total", "8573157376", "sys/class/drm/card1-DP-1/status", "connected",
                "usr/share/libdrm/amdgpu.ids", amd,
                "sys/block/loop0/size", "2048", "sys/block/sr0/device/model", "Disc", "sys/block/sr0/size", "2048",
                "sys/block/sda/device/model", "Example HDD   ", "sys/block/sda/size", "7814037168", "sys/block/sda/queue/rotational", "1",
                "sys/block/sdb/device/model", "Reader", "sys/block/sdb/size", "0",
                "etc/os-release", "NAME=x\nPRETTY_NAME=\"Crimson Banner OS\"\n", "proc/sys/kernel/osrelease", "6.18.2" };
            for (int i = 0; i < files.length; i += 2) {
                var at = Path.build_filename (root, files[i]);
                DirUtils.create_with_parents (Path.get_dirname (at), 0755);
                FileUtils.set_contents (at, files[i + 1]);
            }
            eq (specifications_text (read_specifications (root)),
                "Computer\n  Motherboard: Example B650\n\nProcessor\n  Model: Example 5\n  Cores: 1 core, 1 thread\n\nMemory\n  Usable: 31.2 GB\n  Swap: None\n\n"
                + "Graphics\n  Card: AMD Radeon RX 7600 · 8 GB\n\nStorage\n  Drive: Example HDD · 4 TB · hard disk\n\nSystem\n  Version: Crimson Banner OS\n  Kernel: Linux 6.18.2\n",
                "every part, and no serial number");
            yes (read_specifications (Path.build_filename (root, "nowhere")).length == 0, "nothing to read");
            new Subprocess.newv ({ "rm", "-rf", root }, SubprocessFlags.NONE).wait ();
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/task-manager", () => {
        string name;
        uint64 ticks;
        yes (parse_stat ("1234 (Web Content (2)) S 1 1234 1234 0 -1 4194560 100 0 0 0 250 50 0 0 20 0 30 0 100 1000 200", out name, out ticks), "a stat line");
        eq (name, "Web Content (2)", "the name, brackets and spaces and all");
        eq (ticks.to_string (), "300", "user and system time");
        yes (!parse_stat ("nonsense", out name, out ticks), "not a stat line");
        uint64 busy, total;
        yes (parse_cpu_line ("cpu  100 0 50 800 50 0 0 0 0 0", out busy, out total), "the processor's line");
        yes (busy == 150 && total == 1000, "idle and waiting aren't busy: %s of %s".printf (busy.to_string (), total.to_string ()));
        int64 used, whole;
        yes (parse_meminfo ("MemTotal:       16000000 kB\nMemFree:  1000 kB\nMemAvailable:   10000000 kB\n", out used, out whole), "meminfo");
        yes (used == 6000000 && whole == 16000000, "in use: total less available");
        eq (memory_text (used, whole), "5.7 / 15.3 GB", "in gigabytes");
        eq (uptime_text (3 * 3600 + 12 * 60 + 5), "3h 12m", "under a day");
        eq (uptime_text (2 * 86400 + 4 * 3600), "2d 4h", "days");
        eq (process_memory (512L << 20), "512 MB", "megabytes");
        eq (process_memory (3L << 29), "1.5 GB", "gigabytes");
        eq (percent (3.456), "3.5 %", "one place");
        yes (is_desktop ("crimson-shell") && is_desktop ("redstar-comp") && !is_desktop ("crimson-online"), "the desktop's own programs");
        var mine = read_processes ();
        bool found = false;
        int self = (int) Posix.getpid ();
        foreach (var p in mine) if (p.pid == self) { found = true; yes (p.bytes > 0 && p.name.length > 0, "its memory and name"); }
        yes (found, "this test among the running programs");
        // graphics memory: a card, the processor's own graphics, a screen, and a card whose driver doesn't say
        try {
            var dir = DirUtils.make_tmp ("drm-XXXXXX");
            string[] cards = { "card0", "536870912", "104857600", "card1", "8573157376", "7194070220", "card1-DP-1", "99999999999", "1" };
            for (int i = 0; i < cards.length; i += 3) {
                var at = Path.build_filename (dir, cards[i], "device");
                DirUtils.create_with_parents (at, 0755);
                FileUtils.set_contents (Path.build_filename (at, "mem_info_vram_total"), cards[i + 1] + "\n");
                FileUtils.set_contents (Path.build_filename (at, "mem_info_vram_used"), cards[i + 2] + "\n");
            }
            DirUtils.create_with_parents (Path.build_filename (dir, "card2", "device"), 0755);
            yes (read_vram (out used, out whole, dir), "a card that says");
            eq (memory_text (used, whole), "6.7 / 8 GB", "the largest card's");
            yes (!read_vram (out used, out whole, Path.build_filename (dir, "card2")), "none says");
            yes (!read_vram (out used, out whole, Path.build_filename (dir, "nowhere")), "no graphics at all");
            string client;
            yes (parse_fdinfo ("pos:\t0\ndrm-client-id:\t7\ndrm-memory-vram:\t2048 KiB\ndrm-resident-vram:\t3 MiB\ndrm-memory-gtt:\t9 KiB\n", out client) == 3 << 20, "the newer name is used, once");
            yes (parse_fdinfo ("drm-client-id:\t7\ndrm-memory-vram:\t2048 KiB\n", out client) == 2 << 20, "the older name");
            yes (parse_fdinfo ("pos:\t0\n", out client) == 0 && client == "", "not a card's");
            // one program: the card open twice under one client, once more under another, and an ordinary file
            var root = Path.build_filename (dir, "42");
            DirUtils.create_with_parents (Path.build_filename (root, "fd"), 0755);
            DirUtils.create_with_parents (Path.build_filename (root, "fdinfo"), 0755);
            string[] fds = { "3", "/dev/dri/renderD128", "1", "4", "/dev/dri/renderD128", "1", "5", "/dev/dri/renderD128", "2", "6", "/tmp/x", "3" };
            for (int i = 0; i < fds.length; i += 3) {
                FileUtils.symlink (fds[i + 1], Path.build_filename (root, "fd", fds[i]));
                FileUtils.set_contents (Path.build_filename (root, "fdinfo", fds[i]), "drm-client-id:\t%s\ndrm-memory-vram:\t1024 KiB\n".printf (fds[i + 2]));
            }
            yes (process_vram (42, dir) == 2 << 20, "each client once");
            yes (process_vram (43, dir) == 0, "a program that has ended");
            new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait ();
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/terminal", () => {
        try {
            var dir = DirUtils.make_tmp ("term-XXXXXX");
            var file = Path.build_filename (dir, "terminal.json");
            // the shell's own file: read as it wrote it
            FileUtils.set_contents (file, """{ "Profiles": [ { "Name": "Default", "FontFamily": "", "FontSize": 13, "Scheme": "Red Star Dark", "CursorShape": "Bar",
                "CursorBlink": false, "Command": "", "StartIn": "Home", "CustomDir": "", "Scrollback": 5000, "VisualBell": true, "BoldIsBright": false },
                { "Name": "Server", "Command": "ssh -p 2222 'my host'", "StartIn": "Custom", "CustomDir": "/" } ], "Default": "Server", "Zoom": 2 }""");
            var s = TermSettings.load (file);
            yes (s.profiles.length == 2 && s.default_profile.name == "Server" && s.zoom == 2, "profiles, the default, the zoom");
            var d = s.find ("Default");
            yes (d.font_size == 13 && d.cursor_shape == "Bar" && !d.cursor_blink && d.scrollback == 5000 && !d.bold_is_bright, "a profile's settings");
            eq (term_scheme (d.scheme).name, "Crimson Dark", "a scheme's name from before the rename");
            yes (term_scheme ("Crimson Banner").follows_theme && term_scheme ("nothing").follows_theme, "the theme's own, and unknown names");
            eq (string.joinv ("|", term_argv (s.find ("Server"), "/bin/bash")), "ssh|-p|2222|my host", "a profile's command, split as a shell would");
            eq (string.joinv ("|", term_argv (d, "/usr/bin/fish")), "/usr/bin/fish", "the person's shell");
            eq (string.joinv ("|", term_argv (d, null)), "/bin/sh", "no $SHELL");
            eq (s.unique_name ("Server"), "Server 2", "a new profile's name");
            // written back the same way, and read again
            s.profiles.add (d.copy_as ("Copy"));
            s.save (file);
            var again = TermSettings.load (file);
            yes (again.profiles.length == 3 && again.find ("Copy").cursor_shape == "Bar" && again.default_name == "Server", "saved and read back");
            string text;
            FileUtils.get_contents (file, out text);
            yes (text.contains ("\"BoldIsBright\"") && text.contains ("\"Default\" : \"Server\""), "in the shell's form: %s".printf (text.substring (0, 80)));
            // an older file with only its font size, and none at all
            FileUtils.set_contents (file, """{ "fontSize": 99 }""");
            yes (TermSettings.load (file).default_profile.font_size == 40, "an older file's size, kept in range");
            yes (TermSettings.load (Path.build_filename (dir, "none.json")).profiles.length == 1, "no file: one default profile");
            yes (term_scheme (new TermProfile ().scheme).phosphor && term_scheme ("Green Phosphor").phosphor
                 && !term_scheme ("Crimson Banner").phosphor && !term_scheme ("Green on Black").phosphor,
                 "a new profile on the amber phosphor; the other schemes plain screens");
            yes (s.find ("Server").scheme == "Crimson Banner", "a saved profile without a scheme keeps the theme's");
            // where it opens
            var p = new TermProfile ();
            eq (term_start_dir (p, "/tmp", "/", "/home/x"), "/tmp", "the folder asked for");
            eq (term_start_dir (p, null, "/", "/home/x"), "/", "Current: the tab it opened from");
            eq (term_start_dir (p, "/not/there", null, "/home/x"), "/home/x", "else home");
            p.start_in = "Custom"; p.custom_dir = dir;
            eq (term_start_dir (p, null, "/", "/home/x"), dir, "Custom: the profile's folder");
            // a program running in the shell
            yes (!term_busy ("4242 (bash) S 4000 4242 4242 34816 4242 4194304 0 0"), "the shell waiting");
            yes (term_busy ("4242 (my (odd) shell) S 4000 4242 4242 34816 4300 4194304 0 0"), "something running in it");
            // its command line
            var a = TermArgs.parse ({ "crimson-terminal", "--dir", "/srv", "--profile", "Server", "--", "htop", "-d", "5" });
            yes (a.dir == "/srv" && a.profile == "Server" && string.joinv (" ", a.command) == "htop -d 5", "dir, profile and a command");
            a = TermArgs.parse ({ "crimson-terminal", "--working-directory=/x", "-e", "vim", "notes.txt" });
            yes (a.dir == "/x" && string.joinv (" ", a.command) == "vim notes.txt", "as other terminals take them");
            a = TermArgs.parse ({ "crimson-terminal", "--sample", "--light" });
            yes (a.sample == "window" && a.light, "a sample");
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/disks", () => {
        // UDisks2's objects for an SSD the computer runs from, with its partitions out of order, and a USB stick
        // holding a filesystem without a partition table
        var text = """{
          objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD': {'org.freedesktop.UDisks2.Drive': {'Vendor': <'Samsung'>, 'Model': <'SSD'>, 'Size': <uint64 500000000000>}},
          '/org/freedesktop/UDisks2/block_devices/nvme0n1': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/nvme0n1'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD'>}, 'org.freedesktop.UDisks2.PartitionTable': {'Type': <'gpt'>}},
          '/org/freedesktop/UDisks2/block_devices/nvme0n1p2': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/nvme0n1p2'>, 'Size': <uint64 400000000000>, 'IdType': <'ext4'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD'>}, 'org.freedesktop.UDisks2.Partition': {'Number': <uint32 2>, 'Offset': <uint64 1000000000>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <[b'/']>}},
          '/org/freedesktop/UDisks2/block_devices/nvme0n1p1': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/nvme0n1p1'>, 'Size': <uint64 999000000>, 'IdType': <'vfat'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD'>}, 'org.freedesktop.UDisks2.Partition': {'Number': <uint32 1>, 'Offset': <uint64 1000000>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <[b'/boot']>}},
          '/org/freedesktop/UDisks2/drives/SanDisk': {'org.freedesktop.UDisks2.Drive': {'Vendor': <'SanDisk'>, 'Model': <'Ultra'>, 'ConnectionBus': <'usb'>, 'CanPowerOff': <true>}},
          '/org/freedesktop/UDisks2/block_devices/sda': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/sda'>, 'Size': <uint64 32000000000>, 'IdType': <'exfat'>, 'IdLabel': <'PAMPHLETS'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/SanDisk'>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <@aay []>}}
        }""";
        try {
            var v = Variant.parse (new VariantType ("a{oa{sa{sv}}}"), text);
            var list = parse_udisks (v);
            eq (list.length.to_string (), "2", "two drives");
            var ssd = list[0];
            eq (ssd.name, "Samsung SSD", "the fixed drive first, by its maker and model");
            eq (ssd.device, "/dev/nvme0n1", "its device");
            eq (ssd.parts.length.to_string (), "2", "its two partitions, not the whole disk");
            yes (ssd.parts[0].number == 1 && ssd.parts[1].number == 2, "in order on the disk");
            eq (ssd.parts[1].mount_point, "/", "where they're open");
            yes (ssd.in_use_by_system && !ssd.removable, "the computer runs from it");
            var usb = list[1];
            yes (usb.removable && usb.can_power_off, "the stick: removable, and it can be powered off");
            eq (usb.parts.length.to_string (), "1", "a filesystem on the whole stick counts as one partition");
            eq (usb.parts[0].title (), "PAMPHLETS", "by its name");
            yes (usb.parts[0].mount_point == null && !usb.in_use_by_system, "not open");
            eq (usb.whole_block, "/org/freedesktop/UDisks2/block_devices/sda", "formatted as a whole through its block");
        } catch (Error e) { error (e.message); }
        eq (drive_size (500107862016), "500.1 GB", "sizes as drives are sold");
        eq (drive_size (32000000000), "32 GB", "no .0");
        yes (label_limit ("vfat") == 11 && label_limit ("exfat") == 15 && label_limit ("ext4") == 16, "how long a name may be");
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

    Test.add_func ("/studio", () => {
        yes (office_file ("/d/Budget 2027.XLSX") && !office_file ("/d/photo.png"), "the office suite's files, in any case");
        yes (office_file ("deck.ODP") && office_app ("deck.ODP") == "slides", "OpenDocument presentation routing");
        yes (office_file ("deck.PPTX") && office_app ("deck.PPTX") == "slides", "PowerPoint presentation routing");
        yes (office_file ("/d/old.rsslides") && office_app ("/d/old.rsslides") == "slides", "a presentation from before .cbslides");
        eq (office_app ("/d/talk.cbslides") + " " + office_app ("/d/list.csv") + " " + office_app ("/d/notes.md"), "slides sheets writer", "which app opens each");
        eq (office_kind ("/d/a.docx"), "Document", "its kind");
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("studio-XXXXXX"); } catch (Error e) { error (e.message); }
        var settings = Path.build_filename (tmp, "settings.json");
        var writer = Path.build_filename (tmp, "recent.json");
        try {
            FileUtils.set_contents (settings, "{\"RecentFiles\": [\"/d/a.docx\", \"/d/photo.png\", \"/d/b.xlsx\", \"/d/a.docx\"], \"Other\": 1}");
            FileUtils.set_contents (writer, "[\"/d/c.md\", \"/d/b.xlsx\"]");
        } catch (Error e) { error (e.message); }
        eq (string.joinv (",", recent_from_settings (settings, writer, 10, false)), "/d/a.docx,/d/b.xlsx,/d/c.md", "the shell's first, then Writer's, each once, office files only");
        eq (string.joinv (",", recent_from_settings (settings, null, 1, false)), "/d/a.docx", "at most max");
        eq (recent_from_settings (Path.build_filename (tmp, "none.json"), null, 5, false).length.to_string (), "0", "no settings: none");
    });

    Test.add_func ("/wallpapers", () => {
        var q = new WallQuery ();
        q.text = "city at night";
        q.colour = "#cc0000";
        q.min_width = 2560; q.min_height = 1440;
        var u = wallhaven_url (q);
        yes (u.contains ("purity=100") && u.contains ("categories=100") && u.contains ("atleast=2560x1440"), "safe for work, general, at least the size");
        yes (u.contains ("q=city%20at%20night") && u.contains ("colors=cc0000") && u.contains ("sorting=relevance"), "the words, the colour, by relevance");
        q.text = ""; q.general = false;
        u = wallhaven_url (q);
        yes (u.contains ("sorting=toplist") && u.contains ("topRange=1y") && u.contains ("categories=100"), "no words: this year's top; no category: general");
        var page = parse_wallhaven ("{\"data\":[{\"id\":\"ab12\",\"category\":\"general\",\"purity\":\"sfw\",\"path\":\"https://w/full/a.png\",\"thumbs\":{\"large\":\"https://t/a.jpg\"},\"dimension_x\":3840,\"dimension_y\":2160,\"file_type\":\"image/png\",\"url\":\"https://wallhaven.cc/w/ab12\"},{\"id\":\"x\",\"purity\":\"nsfw\",\"path\":\"p\",\"thumbs\":{\"large\":\"t\"}}],\"meta\":{\"current_page\":1,\"last_page\":7,\"total\":150,\"seed\":\"s1\"}}", 1);
        eq (page.items.length.to_string (), "1", "only safe-for-work results");
        var r = page.items[0];
        eq (r.title + "|" + r.resolution + "|" + r.quality, "General wallpaper|3840 × 2160|4K", "its title, size and quality");
        eq ("%d %d %d %s".printf (page.page, page.last_page, page.total, page.seed), "1 7 150 s1", "the pages");
        eq (q.next_page (page).page.to_string () + q.next_page (page).seed, "2s1", "the next page keeps the seed");
        eq (Path.get_basename (wall_local_path (r, "/w")), "wallhaven-ab12.png", "saved by index and id");
        r.id = "ab/12?x"; r.file_type = null; r.full_url = "https://w/full/a.JPEG?x=1";
        eq (Path.get_basename (wall_local_path (r, "/w")), "wallhaven-ab12x.jpeg", "a safe name, the picture's own extension");
        var ov = parse_openverse ("{\"result_count\":40,\"page_count\":2,\"page\":1,\"results\":[{\"id\":\"o1\",\"title\":\"Lake\",\"url\":\"https://o/l.jpg\",\"thumbnail\":\"https://o/t\",\"width\":4000,\"height\":2250,\"creator\":\"Ana\",\"license\":\"by-sa\",\"license_version\":\"4.0\",\"foreign_landing_url\":\"https://f/l\"},{\"id\":\"o2\",\"url\":\"u\",\"width\":800,\"height\":600}]}", 1, 1920, 1080);
        eq (ov.items.length.to_string (), "1", "too small for a screen: left out");
        eq (ov.items[0].licence, "CC BY-SA 4.0", "its licence");
        yes (wall_credit (ov.items[0], "/w/openverse-o1.jpg").has_prefix ("openverse-o1.jpg — “Lake” by Ana, CC BY-SA 4.0"), "its credit");
        eq (parse_wallhaven ("not json", 1).error != null ? "error" : "", "error", "unreadable: said so");
        eq (string.joinv (",", wall_remember ({ "Space", "sea" }, " space ")), "space,sea", "a search remembered first, once");
        string[] many = {};
        for (int i = 0; i < 20; i++) many += "s%d".printf (i);
        eq (wall_remember (many, "new").length.to_string (), "12", "twelve at most");
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("walls-XXXXXX"); } catch (Error e) { error (e.message); }
        foreach (var n in new string[] { "b.JPG", "a.png", "notes.txt", "c.webp" }) {
            try { FileUtils.set_contents (Path.build_filename (tmp, n), ""); } catch (Error e) { error (e.message); }
        }
        var found = wall_images_in (tmp);
        eq (string.joinv (",", found).replace (tmp + "/", ""), "a.png,b.JPG,c.webp", "a folder's pictures, by name");
        eq (wall_credits_in (tmp).size ().to_string (), "0", "no credits kept");
        try {
            FileUtils.set_contents (Path.build_filename (tmp, "credits.txt"), wall_credit (ov.items[0], "/w/openverse-o1.jpg") + "not a credit\n");
        } catch (Error e) { error (e.message); }
        var credits = wall_credits_in (tmp);
        eq (credits.size ().to_string (), "1", "the credits kept beside the pictures");
        eq (credits["openverse-o1.jpg"], "“Lake” by Ana, CC BY-SA 4.0, https://f/l", "a picture's own");
        eq (wall_credit_short (credits["openverse-o1.jpg"]), "“Lake” by Ana, CC BY-SA 4.0", "shown without the address");
        eq (wall_credit_short ("“Lake” by Ana"), "“Lake” by Ana", "one without an address");
        eq (wall_images_in (tmp, 1).length.to_string (), "1", "at most max");
    });

    Test.add_func ("/messenger/keys and cards", () => {
        var ana = Identity.create ("Ana");
        var back = Identity.from_json (ana.to_json ());
        yes (back != null && same_bytes (back.sign_public, ana.sign_public) && same_bytes (back.box_public, ana.box_public), "the keys kept");
        var holders = new GenericArray<Holder> ();
        var card = Card.make (ana, "200:1234::1", 7730, holders);
        yes (card.valid (), "a card it signed holds");
        var code = card.code ();
        yes (code.has_prefix ("CB1:") && !code.contains ("+") && !code.contains ("/") && !code.contains ("="), "an invite code safe to paste");
        var again = Card.from_code ("  " + code.substring (0, 20) + "\n" + code.substring (20) + " ");
        yes (again != null && again.name == "Ana" && again.sign == card.sign && again.addr == "200:1234::1", "read back, pasted with line breaks");
        card.name = "Mallory";
        yes (!card.valid (), "a changed card doesn't hold");
        yes (Card.from_code ("CB1:" + b64url ("{\"name\":\"x\"}".data)) == null, "an unsigned one isn't a card");
        yes (Card.from_code ("hello") == null, "nor is any text");
        var lan = Card.make (ana, "192.168.1.5", 7730, holders);
        yes (!lan.valid (), "only addresses on the Crimson Banner network");
        eq (key_words (ana.sign_b64).length.to_string (), "19", "words to compare in person");
    });

    Test.add_func ("/messenger/sealing", () => {
        var ana = Identity.create ("Ana");
        var ben = Identity.create ("Ben");
        var eve = Identity.create ("Eve");
        var none = new GenericArray<Holder> ();
        var ben_card = Card.make (ben, "200:1::2", 7730, none);
        var e = seal (ana, ben_card, "id-0001-test", "Meeting at seven, comrade.", 1764000000, Card.make (ana, "200:1::1", 7730, none).code ());
        yes (!e.box.contains ("Meeting"), "sealed");
        var l = open_envelope (ben, e);
        yes (l != null && l.text == "Meeting at seven, comrade." && l.from == ana.sign_b64 && l.time == 1764000000, "opened by its reader");
        yes (l.card != null && Card.from_code (l.card) != null, "with its writer's card");
        yes (open_envelope (eve, e) == null, "not by anyone else");
        e.to = eve.sign_b64;
        yes (open_envelope (eve, e) == null, "not even readdressed");
        e.to = ben.sign_b64;
        var wrong_nonce = Envelope.from_object (json_object (json_text (e.to_node ())));
        var nonce = unb64 (e.nonce);
        nonce[0] ^= 1;
        wrong_nonce.nonce = b64 (nonce);
        yes (open_envelope (ben, wrong_nonce) == null, "a changed nonce cannot authenticate");
        var invalid_peer = Envelope.from_object (json_object (json_text (e.to_node ())));
        invalid_peer.eph = b64 (new uint8[32]);
        yes (open_envelope (ben, invalid_peer) == null, "reject an all-zero shared secret");
        var raw = unb64 (e.box);
        raw[3] ^= 1;
        var e2 = Envelope.from_object (json_object (json_text (e.to_node ())));
        e2.box = b64 (raw);
        yes (open_envelope (ben, e2) == null, "a changed one doesn't open");
        var e3 = Envelope.from_object (json_object (json_text (e.to_node ())));
        e3.id = "id-0002-test";
        yes (open_envelope (ben, e3) == null, "nor one given another id");
        yes (Envelope.from_object (json_object ("{\"id\":\"x\"}")) == null, "an envelope needs everything");
        yes (verify_text (ana.sign_public, fetch_text (ana.sign_b64, ben.sign_b64, 5), sign_text (ana.sign_public, ana.sign_secret, fetch_text (ana.sign_b64, ben.sign_b64, 5))), "collecting is signed");
        yes (!verify_text (ana.sign_public, fetch_text (ana.sign_b64, ben.sign_b64, 6), sign_text (ana.sign_public, ana.sign_secret, fetch_text (ana.sign_b64, ben.sign_b64, 5))), "for one time only");
    });

    Test.add_func ("/messenger/store", () => {
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("messenger-XXXXXX"); } catch (Error e) { error (e.message); }
        var s = new MessengerStore (tmp);
        s.me = Identity.create ("Ana");
        s.save_identity ();
        var ben = Identity.create ("Ben");
        var none = new GenericArray<Holder> ();
        var k = s.add_card (Card.make (ben, "200:1::2", 7730, none), "invite");
        k.lines.add (new ChatLine () { id = "a1b2c3d4", mine = true, time = 10, text = "hello", state = "waiting" });
        s.save_lines (k);
        Posix.Stat permissions;
        yes (Posix.stat (tmp, out permissions) == 0 && (permissions.st_mode & 0777) == 0700, "private Messenger folder");
        foreach (var name in new string[] { "identity.json", "chat-" + key_id (k.sign) + ".json" })
            yes (Posix.stat (Path.build_filename (tmp, name), out permissions) == 0 &&
                 (permissions.st_mode & 0777) == 0600, "private " + name);
        ben.name = "Ben S.";
        ben.card_time += 5;
        s.add_card (Card.make (ben, "200:1::3", 7731, none), null);
        eq (s.contacts.length.to_string () + s.contacts[0].card.name + s.contacts[0].card.addr, "1Ben S.200:1::3", "a newer card replaces the old one");
        var eve = Identity.create ("Eve");
        var e = seal (eve, Card.make (ben, "200:1::2", 7730, none), "held-0001", "x", 1);
        yes (s.hold (e, 100) == null && s.held_for (ben.sign_b64).length == 1, "held for a contact");
        var stranger = seal (eve, Card.make (eve, "200:1::9", 7730, none), "held-0002", "x", 1);
        yes (s.hold (stranger, 100) != null, "not for strangers");
        s.me.hold_for_contacts = false;
        yes (s.hold (seal (eve, Card.make (ben, "200:1::2", 7730, none), "held-0003", "x", 1), 100) != null, "not when holding is off");
        s.me.hold_for_contacts = true;
        var again = new MessengerStore (tmp);
        again.load ();
        yes (again.me != null && again.me.sign_b64 == s.me.sign_b64, "who I am, kept");
        eq (again.contacts.length.to_string () + again.contacts[0].lines[0].text + again.contacts[0].lines[0].state, "1hellowaiting", "contacts and conversations kept");
        eq (again.held.length.to_string (), "1", "held messages kept");
        again.release (ben.sign_b64, { "held-0001" });
        eq (again.held.length.to_string (), "0", "released once collected");
        s.expire_held (100 + HOLD_DAYS * 86400 + 1);
        eq (s.held.length.to_string (), "0", "let go after a month");
        s.me.my_holders = { ben.sign_b64 };
        var hs = s.my_holders ();
        eq (hs.length.to_string () + hs[0].addr, "1200:1::3", "my holders, where they are now");
        Posix.system ("chmod -R u+w '%s'; rm -rf '%s'".printf (tmp, tmp));
    });

    Test.add_func ("/messenger/network and directory", () => {
        yes (network_address ("200:abcd::1") && network_address ("301:1::5") && !network_address ("fe80::1") && !network_address ("10.0.0.1") && !network_address ("nonsense"), "the network's addresses");
        eq (own_network_address ("0200abcd00000000000000000000000102 05 07 00 80 ygg0\n"), null, "malformed lines skipped");
        eq (own_network_address ("fe800000000000000000000000000001 02 40 20 80 eth0\n0200abcd000000000000000000000001 05 07 00 80 ygg0\n"), "200:abcd::1", "this computer's address");
        eq (own_network_address ("fe800000000000000000000000000001 02 40 20 80 eth0\n"), null, "none without Yggdrasil");
        var ana = Identity.create ("Ana");
        var code = Card.make (ana, "200:1::1", 7730, new GenericArray<Holder> ()).code ();
        var d = Directory.parse ("{\"kind\":\"crimson-directory\",\"issued\":1764000000,\"title\":\"Members\",\"members\":[{\"code\":\"" + code + "\",\"group\":\"Digital Infrastructure\"},{\"code\":\"CB1:bad\"}]}");
        yes (d != null && d.issued == 1764000000 && d.members.length == 1 && d.members[0].group == "Digital Infrastructure", "the directory's members, each card checked");
        var s = new MessengerStore ("/nonexistent/messenger");
        yes (s.may_have_directory (d, new InetAddress.from_string ("0200:0001:0::1")), "a member gets the directory, however the address is written");
        yes (!s.may_have_directory (d, new InetAddress.from_string ("200:1::2")), "a computer it doesn't list gets nothing");
        var ben = Identity.create ("Ben");
        s.contacts.add (new Contact () { card = Card.make (ben, "200:1::3", 7730, new GenericArray<Holder> ()) });
        yes (!s.may_have_directory (d, new InetAddress.from_string ("200:1::3")), "nor a contact who isn't a member");
        ana.card_time += 5;
        s.contacts.add (new Contact () { card = Card.make (ana, "200:1::4", 7730, new GenericArray<Holder> ()) });
        yes (s.may_have_directory (d, new InetAddress.from_string ("200:1::4")), "a member whose address changed still does");
        ana.card_time -= 10;
        s.contacts[1].card = Card.make (ana, "200:1::5", 7730, new GenericArray<Holder> ());
        yes (!s.may_have_directory (d, new InetAddress.from_string ("200:1::5")), "but not at an address older than the directory's");
        yes (Directory.parse ("{\"kind\":\"other\",\"issued\":1}") == null, "only a directory");
        var f = frame ("{\"t\":\"hello\",\"card\":\"x\"}");
        yes (f != null && jtext (f, "t") == "hello", "a frame");
        yes (frame ("{\"card\":1}") == null && frame ("[]") == null, "not a frame");
        eq (frame_text ("dir?"), "{\"t\":\"dir?\"}\n", "a frame written");
    });

    Test.add_func ("/video-pointer", () => {
        var pointer = new VideoPointer ();
        yes (pointer.moved (0, 0), "first position");
        for (int frame = 0; frame < 180; frame++)
            yes (!pointer.moved (0, 0), "stationary motion must leave the fade deadline alone");
        yes (!pointer.moved (1, 0) && pointer.moved (2, 0), "small movements accumulate");
        yes (pointer.moved (2, -3), "vertical movement wakes the controls");
    });

    Test.add_func ("/dvd", () => {
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("dvd-XXXXXX"); } catch (Error e) { error (e.message); }
        // the least of an ISO 9660 disc: its descriptor in sector 16, and its top folder in sector 20
        foreach (var top in new string[] { "VIDEO_TS", "PICTURES" }) {
            var d = new uint8[21 * 2048];
            d[16 * 2048] = 1;
            Memory.copy (&d[16 * 2048 + 1], "CD001".data, 5);
            Memory.copy (&d[16 * 2048 + 40], "NIGHT_TRAINS                    ".data, 32);
            d[16 * 2048 + 156 + 2] = 20;
            d[16 * 2048 + 156 + 10 + 1] = 8;                // 2048 bytes
            int at = 20 * 2048;
            d[at] = 34; d[at + 25] = 2; d[at + 32] = 1;     // the folder itself
            at += 34;
            d[at] = 42; d[at + 25] = 2; d[at + 32] = 8;
            Memory.copy (&d[at + 33], top.data, 8);
            try { FileUtils.set_data (Path.build_filename (tmp, top + ".iso"), d); FileUtils.set_data (Path.build_filename (tmp, "cut short.iso"), d[0:19 * 2048]); }
            catch (Error e) { error (e.message); }
        }
        eq (dvd_label (Path.build_filename (tmp, "VIDEO_TS.iso")), "NIGHT_TRAINS", "a DVD's label from its image");
        eq (dvd_label (Path.build_filename (tmp, "PICTURES.iso")), null, "another disc isn't one");
        eq (dvd_label (Path.build_filename (tmp, "cut short.iso")), null, "nor is half of one");
        eq (dvd_label ("/nowhere.iso"), null, "nor nothing");
        yes (dvd_at (Path.build_filename (tmp, "VIDEO_TS.iso")) && !dvd_at (Path.build_filename (tmp, "PICTURES.iso")) && !dvd_at (tmp), "what plays as a DVD");
        var film = Path.build_filename (tmp, "Harvest (1931)");
        DirUtils.create_with_parents (Path.build_filename (film, "VIDEO_TS"), 0700);
        try { FileUtils.set_contents (Path.build_filename (film, "VIDEO_TS", "VIDEO_TS.IFO"), "x"); } catch (Error e) { error (e.message); }
        eq (dvd_folder (film), film, "a DVD copied as a folder");
        eq (dvd_folder (Path.build_filename (film, "VIDEO_TS")), film, "given the folder inside it");
        eq (dvd_name (film), "Harvest (1931)", "a folder's name");
        eq (dvd_title ("NIGHT_TRAINS_D1") + "," + dvd_title ("Night Trains") + "," + dvd_title ("DVD_VIDEO") + "," + dvd_title (null), "Night Trains D1,Night Trains,DVD,DVD", "a label as a title");
        Variant drives = null;
        try {
            drives = Variant.parse (new VariantType ("a{oa{sa{sv}}}"), """{
                '/d/full': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <true>, 'Optical': <true>, 'OpticalNumDataTracks': <uint32 1>}},
                '/d/song': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <true>, 'Optical': <true>, 'OpticalNumDataTracks': <uint32 0>}},
                '/d/none': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <false>, 'Optical': <false>}},
                '/d/disk': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <true>, 'Optical': <false>}},
                '/b/sda': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/disk'>, 'Device': <b'/dev/sda'>}},
                '/b/sr0': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/full'>, 'Device': <b'/dev/sr0'>}},
                '/b/sr1': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/song'>, 'Device': <b'/dev/sr1'>}},
                '/b/sr2': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/none'>, 'Device': <b'/dev/sr2'>}}}""");
        } catch (Error e) { error (e.message); }
        var discs = parse_discs (drives);
        yes (discs.length == 1 && discs[0].device == "/dev/sr0" && discs[0].drive == "/d/full", "the drives with a disc of files in them");
    });

    Test.add_func ("/video", () => {
        eq (video_time_text (7000) + " " + video_time_text (724000) + " " + video_time_text (3891000), "0:07 12:04 1:04:51", "times on the deck");
        eq (video_total_text (2460000) + " " + video_total_text (9660000) + " " + video_total_text (7200000), "41 min 2 h 41 min 2 h", "totals in words");
        eq (video_speed_text (1) + " " + video_speed_text (0.75) + " " + video_speed_text (1.5), "1× 0.75× 1.5×", "speeds");
        eq (video_speed_text (video_step_speed (1, 1)) + " " + video_speed_text (video_step_speed (3, 1)) + " " + video_speed_text (video_step_speed (0.25, -1)), "1.25× 3× 0.25×", "a step up or down, kept in range");
        eq (video_next_repeat ("off") + video_next_repeat ("all") + video_next_repeat ("one"), "alloneoff", "repeat goes round");
        yes (video_file ("/v/Film.MKV") && !video_file ("/v/notes.txt") && subtitle_file ("/v/film.en.srt"), "what it opens");
        eq (video_title ("/v/Harbour_at.dusk.mkv"), "Harbour at dusk", "a video's name");
        eq (language_name ("eng") + "," + language_name ("fr") + "," + language_name (null) + "," + language_name ("tlh"), "English,French,Unknown language,tlh", "track languages");
        var l = new VideoList ();
        eq (l.track_text () + " " + l.summary (), "--/-- Empty", "an empty playlist");
        eq (l.add ({ "/a.mp4", "/b.mkv", "/c.webm" }).to_string (), "0", "added; the first given plays");
        eq (l.add ({ "/b.mkv", "/d.mp4" }).to_string () + " " + l.count.to_string (), "1 4", "each once");
        l.index = 3;
        eq (l.after_end ("off").to_string () + l.after_end ("all").to_string () + l.after_end ("one").to_string (), "-103", "after the last: stop, start again, or again");
        eq (l.next ("off").to_string () + l.previous ("off").to_string (), "32", "next stays on the last; previous goes back");
        l.index = 0;
        eq (l.previous ("all").to_string () + l.previous ("off").to_string (), "30", "previous from the first");
        eq (l.track_text (), "01/04", "the deck's track");
        l.lengths.insert ("/a.mp4", 2460000); l.lengths.insert ("/b.mkv", 3600000); l.lengths.insert ("/c.webm", 60000);
        eq (l.summary (), "4 videos", "no total until every length is known");
        l.lengths.insert ("/d.mp4", 3540000);
        eq (l.summary (), "4 videos · 2 h 41 min", "the total");
        l.index = 2;
        l.remove_at (0);
        eq (l.index.to_string () + l.current, "1/c.webm", "removing one before keeps the one playing");
        l.remove_at (1);
        eq (l.index.to_string () + l.current, "1/d.mp4", "removing the one playing moves on");
        l.clear ();
        eq (l.index.to_string () + l.count.to_string (), "-10", "cleared");

        string tmp = "";
        try { tmp = DirUtils.make_tmp ("video-XXXXXX"); } catch (Error e) { error (e.message); }
        foreach (var n in new string[] { "Part 10.mp4", "Part 2.mp4", "notes.txt", ".hidden.mkv", "Intro.webm" }) {
            try { FileUtils.set_contents (Path.build_filename (tmp, n), "x"); } catch (Error e) { error (e.message); }
        }
        eq (string.joinv (",", videos_in (tmp)).replace (tmp + "/", ""), "Intro.webm,Part 2.mp4,Part 10.mp4", "a folder's videos, numbers in order");
        var m = new VideoMemory (Path.build_filename (tmp, "video.json"));
        var a = Path.build_filename (tmp, "Part 2.mp4");
        var b = Path.build_filename (tmp, "Part 10.mp4");
        m.remember (a, 724000, 2600000, 100);
        m.remember (b, 10000, 2600000, 200);
        eq (m.places.length.to_string (), "1", "barely started: not kept");
        m.remember (b, 2580000, 2600000, 300);
        eq (m.places.length.to_string (), "1", "finished: not kept");
        m.remember (b, 600000, 2600000, 400);
        eq (m.recent ().length.to_string () + Path.get_basename (m.recent ()[0].path), "2Part 10.mp4", "the most recent first");
        eq (m.start_at (a).to_string () + " " + m.start_at ("/none.mp4").to_string (), "719000 0", "starts a few seconds back, or from the beginning");
        m.volume = 55; m.repeat = "one"; m.speed = 1.5;
        m.save ();
        var m2 = new VideoMemory (m.file);
        m2.load ();
        eq ("%d %s %s %d".printf (m2.volume, m2.repeat, video_speed_text (m2.speed), m2.places.length), "55 one 1.5× 2", "remembered");
        FileUtils.remove (b);
        eq (m2.recent ().length.to_string (), "1", "a video no longer here isn't offered");
        m2.forget (a);
        eq (m2.recent ().length.to_string (), "0", "forgotten");
        eq (video_when_text (1764900000, 1764900000 + 3600), new DateTime.from_unix_local (1764900000).get_day_of_year () == new DateTime.from_unix_local (1764903600).get_day_of_year () ? "today" : "yesterday", "when, in words");

        // thumbnails: where the specification keeps them, which frame, and how big
        eq (video_thumb_file ("/home/ana/Videos/Harbour at dusk.mkv", "large", "/c"), "/c/thumbnails/large/" +
            Checksum.compute_for_string (ChecksumType.MD5, "file:///home/ana/Videos/Harbour%20at%20dusk.mkv") + ".png", "a thumbnail's place: the MD5 of the URI");
        eq (video_thumb_file ("/v/a.mp4", "normal", "/c").replace (Checksum.compute_for_string (ChecksumType.MD5, "file:///v/a.mp4"), "#"),
            "/c/thumbnails/normal/#.png", "and its size's folder");
        var c = Path.build_filename (tmp, "Intro.webm");
        try { File.new_for_path (c).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 1764900000, FileQueryInfoFlags.NONE); }
        catch (Error e) { error (e.message); }
        eq (video_modified (c).to_string () + " " + video_modified ("/none.mp4").to_string (), "1764900000 -1", "when a video was changed, to the second");
        var times = video_thumb_times (600000);
        eq ("%lld %lld %lld".printf (times[0], times[1], times[2]), "60000 200000 400000", "a tenth of the way in, then a third, then two thirds");
        eq (video_thumb_times (0).length.to_string () + video_thumb_times (-1)[0].to_string (), "10", "the start, when the length isn't known");
        int tw, th;
        int[] sizes = { 1920, 1080, 720, 1280, 320, 180, 100, 60, 4000, 10, 0, 0 };
        string fits = "";
        for (int i = 0; i < sizes.length; i += 2) { video_thumb_fit (sizes[i], sizes[i + 1], 256, out tw, out th); fits += "%dx%d ".printf (tw, th); }
        eq (fits.strip (), "256x144 144x256 256x144 100x60 256x1 256x256", "made to fit, the shape kept; a small one as it is");
        uint8[] black = new uint8[4 * 3 * 3];
        eq (video_frame_variety (black, 3, 3, 12, 4).to_string (), "0", "a black frame doesn't vary");
        uint8[] halves = new uint8[2 * 8];     // two rows of two RGB pixels, two bytes of padding each
        for (int i = 0; i < 6; i++) halves[i] = 255;
        halves[6] = 7; halves[7] = 7;          // padding, not counted
        eq ("%.0f".printf (video_frame_variety (halves, 2, 2, 8, 3)), "16256", "white over black: well above the flat mark");
        yes (video_frame_variety (halves, 2, 2, 8, 3) > VIDEO_FRAME_FLAT && video_frame_variety (black, 4, 4, 12, 3) == 0,
             "a frame's variety, and none from too few bytes");
        Posix.system ("rm -rf '%s'".printf (tmp));
    });

    Test.add_func ("/writer/editing", () => {
        var p = new WPara.of_text ("Minutes of the meeting");
        p.format (0, 7, (r) => { r.bold = true; });
        eq ("%u %s".printf (p.runs.length, p.runs[0].text), "2 Minutes", "formatting a range splits the run");
        yes (p.all_have (0, 7, "bold") && !p.all_have (0, 10, "bold"), "bold across all, or not");
        p.insert (7, "!", p.format_at (7));
        yes (p.runs[0].text == "Minutes!" && p.runs[0].bold, "typing at the end of a bold word carries on bold");
        var tail = p.split_at (9);
        eq (p.text () + "|" + tail.text (), "Minutes! |of the meeting", "Enter cuts the paragraph in two");
        p.append (tail);
        eq (p.text (), "Minutes! of the meeting", "Backspace at the start joins them again");
        p.remove_range (7, 1);
        eq (p.text (), "Minutes of the meeting", "a range deleted");
        p.format (0, p.length (), (r) => { r.bold = false; });
        eq ("%u".printf (p.runs.length), "1", "runs in the same format merge");
        var u = new WPara.of_text ("Café naïve");
        u.format (0, 5, (r) => { r.italic = true; });
        eq (u.runs[0].text, "Café", "byte offsets keep whole characters");
        int w, c;
        var d = WDoc.empty ();
        d.blocks[0].para = new WPara.of_text ("Thirty-one members  from nine buildings");
        d.counts (out w, out c);
        eq ("%d %d".printf (w, c), "5 39", "words and characters");
        eq (wcolor ("#ABC"), "#aabbcc", "short colours");
        eq (wcolor ("rgb(200, 16, 46)"), "#c8102e", "rgb() colours");
        yes (wcolor ("nonsense") == null, "not a colour");
    });

    Test.add_func ("/writer/protected-imports", () => {
        try {
            var dir = DirUtils.make_tmp ("writer-protected-XXXXXX");
            foreach (var ext in new string[] { "odt", "docx" }) {
                var src = Path.build_filename (dir, "source." + ext);
                var copy = Path.build_filename (dir, "copy." + ext);
                var z = new WZip (src);
                if (ext == "docx") {
                    z.add ("word/document.xml", """<a:document xmlns:a="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><a:body><a:p><a:ins><a:r><a:t>Hello</a:t></a:r></a:ins></a:p></a:body></a:document>""".data);
                    z.add ("word/comments.xml", "<comments/>".data);
                    z.add ("word/header1.xml", "<header><fldSimple/></header>".data);
                } else {
                    z.add ("content.xml", """<document xmlns:t="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><body><text><t:p>Hello<annotation/><t:date/><t:change-start/></t:p></text></body></document>""".data);
                }
                z.close ();
                uint8[] before, after;
                FileUtils.get_data (src, out before);
                var d = wdoc_open (src).copy ();
                eq (d.import_loss, "comments, tracked changes, dynamic fields", ext + " identifies unsupported content");
                d.title = "Edited";
                try { wdoc_save (d, src); error ("overwrote import"); } catch (IOError.EXISTS e) {}
                wdoc_save (d, copy);
                var back = wdoc_open (copy);
                eq (back.import_loss, "", "ordinary footer is supported");
                eq (back.title, "Edited", "saved edits");
                yes (back.plain_text ().contains ("Hello"), "retained supported text");
                try { wdoc_save (back, src); error ("overwrote original from copy"); } catch (IOError.EXISTS e) {}
                FileUtils.get_data (src, out after);
                yes (before.length == after.length && Memory.cmp (before, after, before.length) == 0, "original bytes unchanged");
                FileUtils.remove (src);
                FileUtils.remove (copy);
            }
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/writer/formats", () => {
        var dir = DirUtils.make_tmp ("writer-XXXXXX");
        // one document with a bit of everything
        var d = new WDoc ();
        d.title = "Minutes";
        var h = new WPara.of_text ("Minutes of the general meeting", WStyle.H1);
        d.blocks.add (new WBlock.of (h));
        var p = new WPara.of_text ("The landlord has answered none of the requests.");
        p.align = WAlign.JUSTIFY;
        p.format (4, 8, (r) => { r.bold = true; r.color = "#c8102e"; });
        p.format (13, 3, (r) => { r.italic = true; });
        d.blocks.add (new WBlock.of (p));
        var l1 = new WPara.of_text ("to send one letter");
        l1.list = WList.BULLET;
        var l2 = new WPara.of_text ("signed by every tenant");
        l2.list = WList.BULLET;
        l2.level = 1;
        var n1 = new WPara.of_text ("first");
        n1.list = WList.NUMBER;
        d.blocks.add (new WBlock.of (l1));
        d.blocks.add (new WBlock.of (l2));
        d.blocks.add (new WBlock.of (n1));
        var t = new WBlock.table (2, 3);
        t.header_row = true;
        t.rows[0][0] = new WPara.of_text ("Flat");
        t.rows[1][1] = new WPara.of_text ("Damp in the bedroom");
        d.blocks.add (t);
        var link = new WPara.of_text ("See the council's page.");
        link.format (4, 9, (r) => { r.link = "https://example.org/council"; });
        d.blocks.add (new WBlock.of (link));
        var brk = new WBlock (); brk.kind = WKind.BREAK; d.blocks.add (brk);
        var q = new WPara.of_text ("No money without a vote.", WStyle.QUOTE);
        d.blocks.add (new WBlock.of (q));
        // a 2×1 PNG
        uint8[] png = { 0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 2, 0, 0, 0, 1, 8, 2, 0, 0, 0 };
        var img = new WBlock (); img.kind = WKind.IMAGE; img.image = new Bytes (png); img.img_w = 144; img.img_h = 72;
        d.blocks.add (img);
        d.ensure_valid ();
        int iw, ih;
        yes (wimage_size (img.image, out iw, out ih) && iw == 2 && ih == 1, "a PNG's size from its header");

        foreach (var ext in new string[] { "cbdoc", "odt", "docx", "html", "md" }) {
            var f = Path.build_filename (dir, "minutes." + ext);
            try { wdoc_save (d, f); } catch (Error e) { error ("saving %s: %s", ext, e.message); }
            WDoc back;
            try { back = wdoc_open (f); } catch (Error e) { error ("opening %s: %s", ext, e.message); }
            eq (back.import_loss, "", "supported " + ext);
            var paras = back.all_paras ();
            var texts = new StringBuilder ();
            foreach (var x in paras) if (x.text () != "") texts.append (x.text ()).append ("|");
            yes (texts.str.contains ("Minutes of the general meeting|The landlord has answered none of the requests.|to send one letter|signed by every tenant|first|"),
                 "%s: the words come back in order: %s".printf (ext, texts.str));
            yes (texts.str.contains ("Damp in the bedroom"), ext + ": the table's cells");
            WPara? heading = null, body = null, nested = null, quote = null;
            WBlock? table = null;
            int pictures = 0, breaks = 0;
            foreach (var b in back.blocks) {
                if (b.kind == WKind.TABLE) table = b;
                if (b.kind == WKind.IMAGE) pictures++;
                if (b.kind == WKind.BREAK) breaks++;
                if (b.kind != WKind.PARA) continue;
                var tx = b.para.text ();
                if (tx.has_prefix ("Minutes of")) heading = b.para;
                if (tx.has_prefix ("The landlord")) body = b.para;
                if (tx.has_prefix ("signed")) nested = b.para;
                if (tx.has_prefix ("No money")) quote = b.para;
            }
            yes (heading != null && heading.style == WStyle.H1, ext + ": a heading stays a heading");
            yes (nested != null && nested.list == WList.BULLET && nested.level == 1, ext + ": a list item keeps its level");
            yes (table != null && table.rows.length == 2 && table.columns () == 3, ext + ": the table's shape");
            if (ext == "md") continue;     // Markdown keeps words, headings, lists and tables only
            yes (body != null && body.run_at (5) != null && body.run_at (5).bold, ext + ": bold");
            yes (body.run_at (14) != null && body.run_at (14).italic, ext + ": italic");
            eq (body.run_at (5).color, "#c8102e", ext + ": a colour");
            yes (body.align == WAlign.JUSTIFY, ext + ": justified");
            yes (quote != null && quote.style == WStyle.QUOTE, ext + ": a quote");
            yes (pictures == 1, ext + ": the picture");
            var lp = back.blocks[0];
            foreach (var b in back.blocks) if (b.kind == WKind.PARA && b.para.text ().has_prefix ("See")) lp = b;
            eq (lp.para.run_at (6) != null ? lp.para.run_at (6).link : null, "https://example.org/council", ext + ": a link");
            if (ext != "html") yes (breaks == 1, ext + ": the page break");
            if (ext != "html") yes (table.header_row, ext + ": the header row");
        }
        // the page: US Letter unless told otherwise, and each paper either way up in every format with pages
        yes (WDoc.empty ().letter && !WDoc.empty ().landscape && wdoc_from_text ("a").letter, "a new document is US Letter, upright");
        foreach (var ext in new string[] { "cbdoc", "odt", "docx" })
            for (int i = 0; i < 4; i++) {
                var f = Path.build_filename (dir, "page%d.%s".printf (i, ext));
                d.letter = i % 2 == 0;
                d.landscape = i >= 2;
                eq (d.copy ().paper_label (), d.paper_label (), "a copy (Undo's) keeps the page");
                yes (d.landscape == (d.page_width > d.page_height), "a page on its side is wider than it's high");
                try {
                    wdoc_save (d, f);
                    eq (wdoc_open (f).paper_label (), d.paper_label (), ext + ": the paper and which way it lies");
                } catch (Error e) { error ("%s: %s", ext, e.message); }
            }
        // documents from before there was an orientation, or a paper
        yes (cbdoc_parse ("{\"format\":\"crimson-document\",\"paper\":\"letter\",\"blocks\":[]}").paper_label () == "US Letter", "an older document stays upright");
        eq (cbdoc_parse ("{\"format\":\"crimson-document\",\"blocks\":[]}").paper_label (), "A4", "one that names no paper stays A4");
        // an OpenDocument file starts with its type, uncompressed, as the standard asks
        try {
            uint8[] raw;
            FileUtils.get_data (Path.build_filename (dir, "minutes.odt"), out raw);
            // the zip's first entry: stored (method 0), named mimetype at byte 30, its content right after it
            var head = new StringBuilder ();
            if (raw.length > 77) head.append_len ((string) raw[30:77], 47);
            yes (raw.length > 77 && raw[8] == 0 && raw[9] == 0 && head.str == "mimetypeapplication/vnd.oasis.opendocument.text",
                 "the .odt's mimetype comes first, stored: «%s»".printf (head.str));
        } catch (Error e) { error ("%s", e.message); }
        // text and Markdown
        var md = wdoc_from_markdown ("# Agenda\n\n1. Repairs\n2. **The fund**, [notes](https://example.org)\n\n> Quoted\n\n```\ncode line\n```\n");
        eq (md.blocks[0].para.style == WStyle.H1 ? md.blocks[0].para.text () : "", "Agenda", "a Markdown heading");
        yes (md.blocks[2].para.list == WList.NUMBER && md.blocks[2].para.runs[0].bold, "a numbered item with bold");
        eq (md.blocks[2].para.run_at (md.blocks[2].para.length () - 2).link, "https://example.org", "a Markdown link");
        var txt = wdoc_from_text ("one\ntwo\n");
        eq ("%u".printf (txt.blocks.length), "2", "a text file's lines, no empty one at the end");
        // a damaged file says so
        try {
            var bad = Path.build_filename (dir, "bad.docx");
            FileUtils.set_contents (bad, "not a zip");
            wdoc_open (bad);
            error ("a damaged .docx opened");
        } catch (Error e) { }
    });
    Test.add_func ("/music/library", () => {
        string[,] cases = {
            { "/m/Music/Kraftwerk/Radio-Activity/03 - Airwaves.flac", "3", "Airwaves", "Kraftwerk", "Radio-Activity" },
            { "/m/Music/Kraftwerk - Computer World/01. Pocket Calculator.mp3", "1", "Pocket Calculator", "Kraftwerk", "Computer World" },
            { "/m/Music/Mix/07 Laibach - Life Is Life.ogg", "7", "Life Is Life", "Laibach", "Mix" },
            { "/m/Music/song_title.opus", "0", "song title", UNKNOWN_ARTIST, LOOSE_TRACKS },
            { "/m/Music/Artist/Album/CD1-02 Second.flac", "2", "Second", "Artist", "Album" }
        };
        for (int i = 0; i < cases.length[0]; i++) {
            var t = track_from_path (cases[i, 0]);
            eq ("%d|%s|%s|%s".printf (t.number, t.title, t.artist, t.album), "%s|%s|%s|%s".printf (cases[i, 1], cases[i, 2], cases[i, 3], cases[i, 4]), "read from its path: " + cases[i, 0]);
        }
        var albums = group_albums ({ "/m/B/Second/02 b.mp3", "/m/B/Second/01 a.mp3", "/m/B/Second/notes.txt",
                                     "/m/A/First/10 ten.flac", "/m/A/First/2 two.flac", "/m/A/First/bonus.flac" }, (d) => null);
        eq (albums[0].title + "," + albums[1].title, "First,Second", "albums by artist");
        eq (albums[0].tracks[0].title + "," + albums[0].tracks[1].title + "," + albums[0].tracks[2].title, "two,ten,bonus", "numbered order, the rest last");
        eq (albums[0].artist + " " + albums[1].tracks.length.to_string (), "A 2", "the artist, and only music");
        yes (album_matches (albums[0], "two") && album_matches (albums[0], "first a") && !album_matches (albums[0], "first second") && album_matches (albums[1], "  "), "search: every word, songs too");
        var loose = loose_album ({ "/x/One - Song.mp3", "/y/Two - Other.mp3" });
        eq (loose.title + "|" + loose.artist + "|" + loose.tracks[1].number.to_string (), "Loaded tracks|Various artists|2", "loose tracks, in the order given");

        // two discs: in one folder (CD1-01, CD2-01), or a folder each (Album/CD1, Album/Disc 2)
        var d1 = track_from_path ("/m/Music/Artist/Album/CD1-02 Second.flac");
        var d2 = track_from_path ("/m/Music/Artist/Album/Disc 2/01 - Song B.flac");
        eq ("%d %d|%d %d %s %s %s".printf (d1.disc, d1.number, d2.disc, d2.number, d2.title, d2.artist, d2.album), "1 2|2 1 Song B Artist Album", "a disc from the name or its folder");
        var two = group_albums ({ "/m/Music/Band/Live/CD2-01 Song B.flac", "/m/Music/Band/Live/CD1-02 Song A.flac",
                                  "/m/Music/Band/Live/CD2-02 Encore.flac", "/m/Music/Band/Live/CD1-01 Intro.flac" }, (d) => null);
        var order = new StringBuilder ();
        foreach (var t in two[0].tracks) order.append (t.title + ",");
        eq (order.str, "Intro,Song A,Song B,Encore,", "two discs in one folder: the first, then the second");
        var split = group_albums ({ "/m/Music/Band/Live/CD2/01 Song B.flac", "/m/Music/Band/Live/CD1/01 Intro.flac" }, (d) => null);
        eq ("%d %s %s %s %s".printf (split.length, split[0].title, split[0].artist, split[0].tracks[0].title, track_label (split[0].tracks[1], 1, split[0].multi_disc ())),
            "1 Live Band Intro 2-01", "a folder per disc: one album");
        var own = group_albums ({ "/m/Music/CD1/01 a.flac" }, (d) => null);
        eq (own[0].title + " " + track_label (own[0].tracks[0], 0, own[0].multi_disc ()), "CD1 1", "a CD1 folder in the Music folder is an album of its own");
        var guest = group_albums ({ "/m/Music/Singer - Record/01 - Opening.flac", "/m/Music/Singer - Record/02 - Singer feat. Guest - Duet.flac" }, (d) => null);
        eq (guest[0].artist, "Singer", "a guest on one song leaves the album its artist's");

        string tmp = "";
        try { tmp = DirUtils.make_tmp ("music-XXXXXX"); } catch (Error e) { error (e.message); }
        var dir = Path.build_filename (tmp, "Band", "Record");
        DirUtils.create_with_parents (dir, 0755);
        DirUtils.create_with_parents (Path.build_filename (tmp, "Podcasts", "Show"), 0755);
        foreach (var n in new string[] { "Band/Record/01 a.mp3", "Band/Record/back.jpg", "Podcasts/Show/ep.mp3", ".hidden.mp3" }) {
            try { FileUtils.set_contents (Path.build_filename (tmp, n), ""); } catch (Error e) { error (e.message); }
        }
        eq (Path.get_basename (find_cover (dir)), "back.jpg", "the only picture is the cover");
        try { FileUtils.set_contents (Path.build_filename (dir, "Folder.PNG"), ""); } catch (Error e) { }
        eq (Path.get_basename (find_cover (dir)), "Folder.PNG", "folder.* before others");
        try { FileUtils.set_contents (Path.build_filename (dir, "cover.jpg"), ""); } catch (Error e) { }
        eq (Path.get_basename (find_cover (dir)), "cover.jpg", "cover.* first");
        yes (find_cover (Path.build_filename (dir, "none")) == null, "no folder, no cover");
        var files = music_files_in (tmp);
        eq (files.length.to_string () + Path.get_basename (files[0]), "101 a.mp3", "the library leaves out hidden files and Podcasts");
        // music on another drive, linked in; a link back up doesn't loop, and a folder linked twice is read once
        string other = "";
        try { other = DirUtils.make_tmp ("music-other-XXXXXX"); } catch (Error e) { error (e.message); }
        DirUtils.create_with_parents (Path.build_filename (other, "Elsewhere"), 0755);
        try { FileUtils.set_contents (Path.build_filename (other, "Elsewhere", "01 o.mp3"), ""); } catch (Error e) { error (e.message); }
        FileUtils.symlink (Path.build_filename (other, "Elsewhere"), Path.build_filename (tmp, "Elsewhere"));
        FileUtils.symlink (tmp, Path.build_filename (dir, "up"));
        FileUtils.symlink (dir, Path.build_filename (tmp, "Record again"));
        var linked = music_files_in (tmp);
        string[] names = {};
        foreach (var f in linked) names += Path.get_basename (f);
        eq ("%d %s".printf (linked.length, string.joinv (",", names).contains ("01 o.mp3") ? "o" : "-"), "2 o", "links followed, each folder once");
        eq (music_files_in (tmp, 1).length.to_string (), "1", "no more than the most asked for");
        Posix.system ("rm -rf '%s' '%s'".printf (tmp, other));
    });

    Test.add_func ("/music/queue", () => {
        var list = new GenericArray<Track> ();
        for (int i = 0; i < 5; i++) { var t = new Track (); t.title = "t%d".printf (i); list.add (t); }
        var q = new PlayQueue ();
        q.load (list, 2);
        eq (q.current.title + " " + q.track_text (), "t2 03/05", "starts where asked");
        // one call a line: C leaves the order of calls inside one expression open
        var n1 = q.next ();
        var n2 = q.next ();
        var n3 = q.next ();
        eq (n1.title + n2.title + (n3 == null ? "end" : "more"), "t3t4end", "to the end, then stops");
        q.repeat = "all";
        eq (q.after_end ().title, "t0", "repeat all goes round");
        q.repeat = "one";
        var a1 = q.after_end ();
        var a2 = q.next ();
        eq (a1.title + a2.title, "t0t1", "repeat one: again when it ends, on with Next");
        q.repeat = "off";
        var extra = new Track (); extra.title = "x";
        q.put_next (extra);
        var x1 = q.next ();
        var x2 = q.next ();
        eq (x1.title + x2.title, "xt2", "a song put next, then the disc goes on");
        eq (q.previous ().title, "t1", "previous");
        q.set_shuffle (true, 42);
        eq (q.current.title, "t1", "shuffling keeps the one playing first");
        var seen = new HashTable<string, bool> (str_hash, str_equal);
        seen.insert (q.current.title, true);
        for (int i = 0; i < 4; i++) { var n = q.next (); if (n != null) seen.insert (n.title, true); }
        eq (seen.size ().to_string (), "5", "shuffled, each once");
        eq (lcd_time (102000) + " " + lcd_time (3785000), "01:42 63:05", "the deck's time");
        var empty = new PlayQueue ();
        empty.load (new GenericArray<Track> ());
        eq (empty.track_text () + (empty.next () == null ? " none" : ""), "--/-- none", "nothing loaded");

        // tags read while the disc plays: their order, and the song playing kept
        var tagged = new GenericArray<Track> ();
        string[] named = { "Alpha", "Mid", "Zeta" };
        int[] tag_numbers = { 2, 3, 1 };
        for (int i = 0; i < 3; i++) { var t = new Track (); t.title = named[i]; t.path = "/m/" + named[i] + ".flac"; tagged.add (t); }
        var tq = new PlayQueue ();
        tq.load (tagged, 0);
        for (int i = 0; i < 3; i++) tagged[i].number = tag_numbers[i];
        tq.sort_tracks ();
        var after = tq.next ();
        eq ("%s %s %s %s".printf (tagged[0].title, tq.track_text (), after.title, tq.previous ().title), "Zeta 03/03 Mid Alpha", "in tag order, the song playing kept");
        var sq = new PlayQueue ();
        sq.shuffle = true;
        var mixed = new GenericArray<Track> ();
        for (int i = 0; i < 4; i++) { var t = new Track (); t.title = "s%d".printf (i); t.number = 4 - i; mixed.add (t); }
        sq.load (mixed, 1, 7);
        Track[] before = {};
        foreach (var i in sq.order) before += mixed[i];
        sq.sort_tracks ();
        Track[] now_order = {};
        foreach (var i in sq.order) now_order += mixed[i];
        yes (before[0] == now_order[0] && before[1] == now_order[1] && before[3] == now_order[3] && sq.current.title == "s1", "shuffled: the same order and song after sorting");

        // songs that won't play are skipped, until each has failed
        var bad = new PlayQueue ();
        bad.load (list, 0);
        var f1 = bad.after_failure ();
        var f2 = bad.after_failure ();
        bad.played ();
        var f3 = bad.after_failure ();
        eq (f1.title + f2.title + f3.title, "t1t2t3", "a failed song skipped, the count forgotten once one plays");
        var f4 = bad.after_failure ();
        var f5 = bad.after_failure ();
        var f6 = bad.after_failure ();
        var f7 = bad.after_failure ();
        eq ((f4 != null ? f4.title : "-") + (f5 == null && f6 == null && f7 == null ? " stop" : " more"), "t4 stop", "every song on the disc failed: stop");
        var single = new GenericArray<Track> ();
        single.add (list[0]);
        var one_q = new PlayQueue ();
        one_q.repeat = "all";
        one_q.load (single, 0);
        yes (one_q.after_failure () == null, "one song that won't play, repeating: stop");
    });

    Test.add_func ("/music/podcasts", () => {
        var feed = """<?xml version="1.0"?><rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
          <channel><title>The Organiser&apos;s Hour</title><link>https://o.example</link>
          <itunes:author>Local 12</itunes:author><description><![CDATA[<p>Talk about <b>organising</b>.</p>]]></description>
          <image><url>https://o.example/small.png</url></image><itunes:image href="https://o.example/big.png"/>
          <item><title>Ep. 1</title><guid>e1</guid><pubDate>Mon, 01 Dec 2026 09:00:00 GMT</pubDate>
            <enclosure url="https://o.example/1.mp3?x=1" length="1234" type="audio/mpeg"/><itunes:duration>1:02:03</itunes:duration></item>
          <item><title>Ep. 2</title><guid>e2</guid><pubDate>Thu, 04 Dec 2026 09:00:00 -0500</pubDate>
            <enclosure url="https://o.example/2.m4a" type="audio/x-m4a"/><itunes:duration>2730</itunes:duration></item>
          <item><title>No sound</title><guid>e3</guid></item>
          </channel></rss>""";
        var p = parse_feed (feed, "https://o.example/feed");
        yes (p != null, "a feed read");
        eq (p.title + "|" + p.author + "|" + p.image + "|" + p.description, "The Organiser's Hour|Local 12|https://o.example/big.png|Talk about organising.", "the podcast");
        eq (p.episodes.length.to_string () + " " + p.episodes[0].title, "2 Ep. 2", "episodes with sound, newest first");
        eq (p.episodes[1].length.to_string () + " " + p.episodes[0].length.to_string (), "3723000 2730000", "lengths");
        eq (p.episodes[0].date.to_string (), new DateTime.utc (2026, 12, 4, 14, 0, 0).to_unix ().to_string (), "a date with its zone");
        eq (rss_date ("Sun, 30 Nov 2026 23:15:00 EST").to_string (), new DateTime.utc (2026, 12, 1, 4, 15, 0).to_unix ().to_string (), "a US zone");
        eq (rss_date ("nonsense").to_string (), "0", "not a date");
        yes (parse_feed ("<html><body>no</body></html>", "x") == null, "not a feed");
        var local = parse_feed (feed.replace ("https://o.example/2.m4a", "file:///home/someone/secret.m4a"), "https://o.example/feed");
        eq (local.episodes.length.to_string () + " " + local.episodes[0].title, "1 Ep. 1", "an episode that isn't on the web is left out");
        yes (web_address ("HTTPS://a.example/x") && !web_address ("file:///x") && !web_address ("cdda://1"), "web addresses only");

        var kept = new Podcast ();
        kept.feed = p.feed;
        var first_new = merge_feed (kept, p, true);
        eq (first_new.to_string () + (kept.episodes[1].fresh ? "f" : "s"), "1s", "a first read: only the newest is new");
        kept.episodes[0].position = 60000;
        kept.episodes[1].file = "/m/Podcasts/x.mp3";
        var again = parse_feed (feed.replace ("<item><title>Ep. 1</title>", "<item><title>Ep. 3</title><guid>e9</guid><pubDate>Fri, 05 Dec 2026 09:00:00 GMT</pubDate><enclosure url=\"https://o.example/3.mp3\"/></item><item><title>Ep. 1</title>"), p.feed);
        var then_new = merge_feed (kept, again, false);
        eq (then_new.to_string () + " " + kept.episodes[0].title, "1 Ep. 3", "a new episode comes in as new");
        eq (kept.find ("e2").position.to_string () + " " + kept.find ("e1").file, "60000 /m/Podcasts/x.mp3", "what was known keeps its state");
        eq (to_download (kept).length.to_string (), "2", "the newest not heard nor downloaded, to download");
        kept.auto_download = false;
        eq (to_download (kept).length.to_string (), "0", "unless the podcast says not to");
        eq (Path.get_basename (episode_path (kept, kept.find ("e1"), "/m")), "2026-12-01 Ep. 1.mp3", "where an episode goes");
        eq (episode_file_name ("a/b:c?"), "a b c", "a safe name");

        var one = new GenericArray<Podcast> ();
        one.add (kept);
        var opml = make_opml (one);
        var feeds = parse_opml (opml + "");
        eq (string.joinv (",", feeds), "https://o.example/feed", "a list exported and read back");
        eq (parse_opml ("<opml><body><outline text=\"g\"><outline xmlUrl=\"https://a/f\"/><outline xmlUrl=\"https://a/f\"/><outline xmlUrl=\"file:///x\"/></outline></body></opml>").length.to_string (), "1", "nested lists, each feed once, web addresses only");

        eq (index_search_url ("https://gpodder.net/", "tenants union"), "https://gpodder.net/search.json?q=tenants%20union&scale_logo=64", "the index's search");
        var hits = parse_index ("[{\"url\":\"https://a/feed\",\"title\":\"A\",\"subscribers\":5,\"scaled_logo_url\":\"https://a/l.png\"},{\"url\":\"https://b/feed\",\"title\":\"B\",\"subscribers\":50},{\"url\":\"javascript:x\",\"title\":\"bad\"}]");
        eq (hits.length.to_string () + hits[0].title + hits[1].logo, "2Bhttps://a/l.png", "the index's answers: feeds only, most followed first");

        string tmp = "";
        try { tmp = DirUtils.make_tmp ("pods-XXXXXX"); } catch (Error e) { error (e.message); }
        var s = new PodcastStore (Path.build_filename (tmp, "podcasts.json"));
        s.podcasts.add (kept);
        s.index = "https://my.example";
        s.save ();
        var s2 = new PodcastStore (s.file);
        s2.load ();
        eq ("%d %s %s %s".printf (s2.podcasts.length, s2.index, s2.podcasts[0].find ("e2").position.to_string (), s2.podcasts[0].auto_download ? "auto" : "by hand"), "1 https://my.example 60000 by hand", "kept");
        var c = s2.counts ();
        eq ("%d %d %d".printf (c[0], c[1], c[2]), "2 1 1", "new, in progress, downloaded");
        var mine = s2.episodes_of (s2.podcasts[0]);
        var owners = s2.owners ();
        eq ("%d %s %s %d".printf (mine.length, mine[0].title, owners.lookup (mine[2]) == s2.podcasts[0] ? "theirs" : "?", s2.episodes_of (null).length), "3 Ep. 3 theirs 3",
            "one podcast's episodes, newest first, and whose each is");
        eq (episode_day (new DateTime.now_local ().to_unix (), new DateTime.now_local ().to_unix ()), "today", "today");
        Posix.system ("rm -rf '%s'".printf (tmp));
    });

    // the emoji panel (Super+.): the list, finding, skin tones, and the ones used lately
    Test.add_func ("/panels/emoji", () => {
        string tsv = "";
        try { FileUtils.get_contents (Environment.get_variable ("EMOJI_TSV"), out tsv); } catch (Error e) { Test.message ("%s", e.message); Test.fail (); return; }
        var all = Emoji.parse (tsv);
        yes (all.length > 1800, "the whole of Unicode's list");
        int ours = 0;
        foreach (var e in all) {
            if (e.ours) ours++;
            yes (e.name != "" && e.group in Emoji.GROUPS, e.text + " has a name and a group that is shown");
        }
        yes (ours > 90, "with our own drawings marked");
        yes (Emoji.search (all, "heart")[0].name.has_suffix (" heart"), "a heart before the faces with hearts for eyes");
        eq (Emoji.search (all, "Solidarity")[0].text, "✊", "found by what it means");
        eq (Emoji.search (all, "red fla")[0].text, "🚩", "two words, the last half typed");
        eq (Emoji.search (all, "sickle")[0].text, "☭", "the hammer and sickle, which Unicode's list lacks");
        eq (Emoji.search (all, "norw")[0].text, "🇳🇴", "a country's flag");
        eq (Emoji.search (all, "🚀")[0].name, "rocket", "one pasted finds itself");
        yes (Emoji.search (all, "zzqx").length == 0 && Emoji.search (all, " - ").length == 0, "nothing for nonsense");
        eq (Emoji.toned (Emoji.search (all, "raised fist")[0], 3), "✊🏽", "a skin tone");
        eq (Emoji.toned (Emoji.search (all, "victory hand")[0], 1), "✌🏻", "in place of the variation selector");
        eq (Emoji.toned (Emoji.search (all, "woman astronaut")[0], 5), "👩🏿‍🚀", "on the person, not what they do");
        eq (Emoji.toned (Emoji.search (all, "rocket")[0], 5), "🚀", "and only where there is one");

        var file = Path.build_filename (Environment.get_tmp_dir (), "emoji-%d".printf ((int) Posix.getpid ()));
        var r = new Emoji.Recent (file);
        yes (r.texts.length == 0 && r.tone == 0, "nothing at first");
        r.used ("😀"); r.used ("🚩"); r.used ("😀");
        r.choose_tone (4);
        r = new Emoji.Recent (file);
        eq (string.joinv ("", r.texts), "😀🚩", "kept, the newest first and each once");
        yes (r.tone == 4, "and the tone");
        for (int i = 0; i < 60; i++) r.used ("e%d".printf (i));
        yes (r.texts.length == Emoji.Recent.MAX && r.texts[0] == "e59", "no more than fit");
        r.clear ();
        r = new Emoji.Recent (file);
        yes (r.texts.length == 0 && r.tone == 4, "forgotten when asked, the tone stays");
        try { FileUtils.set_contents (file, "tone 99\n\xff\xfe"); } catch (Error e) { Test.fail (); }
        yes (new Emoji.Recent (file).texts.length == 0, "a spoilt file is only an empty list");
        FileUtils.unlink (file);
    });

    // the shell's panels (crimson-panels): Ctrl+Alt+Delete's choices, the clock's month, times, copies and volume
    Test.add_func ("/panels/model", () => {
        eq (string.joinv (",", Panels.power_labels (true)), "Lock,Log off,Restart,Shut down,Task Manager", "the session's menu");
        eq (Panels.power_labels (false)[3], "Close Crimson Banner OS", "on another desktop, Shut down only closes it");
        eq (string.joinv (",", Panels.POWER_ACTIONS), "lock,logoff,restart,shutdown,taskmgr", "what each choice does");
        yes (Panels.known ("calendar") && !Panels.known ("terminal"), "only its own panels");
        yes (Panels.canonical ("notifications") == "sidebar" && Panels.canonical ("calendar") == "sidebar"
             && Panels.canonical ("quick") == "sidebar" && Panels.canonical ("power") == "power",
             "Quick Settings', the clock's and the bell's old panels open the sidebar");
        yes (Panels.title_of ("calendar") == Panels.title_of ("sidebar"), "one window, one title");
        yes (Panels.app_of ("Messenger · Comrade Ana") == "Messenger" && Panels.subject_of ("Messenger · Comrade Ana") == "Comrade Ana",
             "a title is split into its program and its subject");
        yes (Panels.app_of ("Software Updates") == "Software Updates" && Panels.subject_of ("Software Updates") == "",
             "a title that's only the program");
        // Thursday 10 December 2026: its week from Monday 7th, or from Sunday 6th
        var wk = Panels.week_days (new DateTime.local (2026, 12, 10, 9, 0, 0), 1);
        yes (wk.length == 7 && wk[0].get_day_of_month () == 7 && wk[6].get_day_of_month () == 13, "the week, Monday first");
        var wk7 = Panels.week_days (new DateTime.local (2026, 12, 10, 9, 0, 0), 7);
        yes (wk7[0].get_day_of_month () == 6 && wk7[0].get_day_of_week () == 7, "the week, Sunday first");
        var edge = Panels.week_days (new DateTime.local (2027, 1, 1, 9, 0, 0), 1);
        yes (edge[0].get_month () == 12 && edge[0].get_day_of_month () == 28 && edge[6].get_day_of_month () == 3, "a week across the new year");
        var order = Panels.group_order ({ "messenger", "", "messenger", "calendar", "" },
                                        { "Messenger · Ana", "Steam · Sale", "Messenger · Ben", "Calendar · Meeting", "Steam · Update" });
        yes (order.length == 3 && order[0] == "messenger" && order[1] == "Steam" && order[2] == "calendar",
             "grouped by program, newest group first: %s".printf (string.joinv (",", order)));
        // November 2026 begins on a Sunday: six weeks, from the 1st (Sunday first) or Monday 26 October
        var sun = Panels.page_days (2026, 11, 7);
        eq ("%d %s %s".printf (sun.length, date_key (sun[0]), date_key (sun[41])), "42 2026-11-01 2026-12-12", "a week from Sunday");
        var mon = Panels.page_days (2026, 11, 1);
        eq (date_key (mon[0]), "2026-10-26", "the week before, from its Monday");
        for (int i = 0; i < 42; i += 7) yes (mon[i].get_day_of_week () == 1, "every row starts on Monday");
        eq ("%d %d".printf (Panels.week_order (7)[0], Panels.week_order (7)[6]), "7 6", "Sunday to Saturday");
        eq ("%d %d %d".printf (Panels.first_weekday ("en_US.UTF-8"), Panels.first_weekday ("de_DE.UTF-8"), Panels.first_weekday (null)), "7 1 1",
            "the week starts where the person lives");
        var now = new DateTime.local (2026, 12, 9, 15, 0, 0);
        eq (Panels.when (new DateTime.local (2026, 12, 9, 9, 5, 0).to_unix (), now, true), "09:05", "today: its time");
        eq (Panels.when (new DateTime.local (2026, 12, 8, 9, 5, 0).to_unix (), now, true).has_suffix ("8 Dec").to_string (), "true", "before: its day");
        // GLib pads a single-digit hour or day with a figure space (U+2007), which strip () leaves: a digit-wide gap
        var morning = Panels.when (new DateTime.local (2026, 12, 9, 9, 5, 0).to_unix (), now, false);
        yes (morning.has_prefix ("9:05") && !("\u2007" in morning), "a 12-hour time has no padding before its hour");
        yes (!("\u2007" in Panels.when (new DateTime.local (2026, 12, 8, 9, 5, 0).to_unix (), now, true)), "nor a day before 10");
        eq (Panels.preview ("  a\r\nb  "), "a\nb", "trimmed, no carriage returns");
        yes (Panels.preview (string.nfill (300, 'x')).char_count () == 221, "long copies end in an ellipsis");
        eq (Panels.volume_of ("Volume: front-left: 42598 /  65% / -11.23 dB,   front-right: 42598 /  65% / -11.23 dB").to_string (), "65", "pactl's volume");
        eq (Panels.volume_of ("nothing").to_string (), "-1", "no volume");
        yes (Panels.muted_of ("Mute: yes\n") && !Panels.muted_of ("Mute: no"), "pactl's mute");
    });

    // the panels' glass, and where sound plays (pactl --format=json list sinks, as PipeWire's pipewire-pulse writes it)
    Test.add_func ("/panels/glass-and-outputs", () => {
        eq ("%d %d %d %d".printf (Panels.glass_alpha (30), Panels.glass_alpha (60), Panels.glass_alpha (100), Panels.glass_alpha (5)),
            "65 80 100 65", "halfway from the taskbar's opacity to solid, never under its 30%");
        var sinks = """[
          {"index": 52, "name": "alsa_output.pci-0000_00_1f.3.analog-stereo", "description": "Built-in Audio Analog Stereo",
           "active_port": "analog-output-headphones", "properties": {"device.form_factor": "internal", "device.bus": "pci"},
           "ports": [{"name": "analog-output-speaker", "description": "Speakers", "type": "Speaker", "availability": "availability unknown"},
                     {"name": "analog-output-headphones", "description": "Headphones", "type": "Headphones", "availability": "available"},
                     {"name": "analog-output-lineout", "description": "Line Out", "type": "Line", "availability": "not available"}]},
          {"index": 60, "name": "alsa_output.pci-0000_01_00.1.hdmi-stereo", "description": "GA102 HDMI",
           "active_port": "hdmi-output-0", "properties": {"device.bus": "pci"},
           "ports": [{"name": "hdmi-output-0", "description": "HDMI / DisplayPort", "type": "HDMI", "availability": "available"}]},
          {"index": 71, "name": "bluez_output.00_1B_66_A1_B2_C3.1", "description": "WH-1000XM4",
           "properties": {"device.bus": "bluetooth"}, "ports": []},
          {"index": 0, "name": "auto_null", "description": "Dummy Output", "ports": []},
          "not a sink"
        ]""";
        var outs = Panels.outputs_of (sinks, "alsa_output.pci-0000_00_1f.3.analog-stereo");
        eq ("%d".printf (outs.length), "4", "the laptop's two plugged-in ports, the screen and the headphones; no stand-in, no unplugged line out");
        eq ("%s|%s|%s|%s".printf (outs[0].label, outs[0].detail, outs[0].port, outs[0].icon),
            "Speakers|Built-in Audio Analog Stereo|analog-output-speaker|audio-speakers-symbolic", "a port: its name over its device's");
        yes (!outs[0].current && outs[1].current && outs[1].icon == "audio-headphones-symbolic",
             "the default sink's active port is the one chosen");
        eq ("%s|%s|%s|%s".printf (outs[2].label, outs[2].detail, outs[2].port, outs[2].icon),
            "GA102 HDMI||" + "|video-display-symbolic", "a sink with one port: the sink, no port to set");
        yes (!outs[2].current && outs[3].icon == "bluetooth-symbolic" && outs[3].label == "WH-1000XM4", "Bluetooth");
        eq (string.joinv (";", Panels.switch_commands (outs[0])),
            "set-sink-port\talsa_output.pci-0000_00_1f.3.analog-stereo\tanalog-output-speaker;set-default-sink\talsa_output.pci-0000_00_1f.3.analog-stereo",
            "a port, then its sink as the default");
        eq (string.joinv (";", Panels.switch_commands (outs[3])), "set-default-sink\tbluez_output.00_1B_66_A1_B2_C3.1", "a sink alone");
        eq ("%d %d".printf (Panels.outputs_of ("", "x").length, Panels.outputs_of ("{\"name\": 1}", "x").length), "0 0", "nothing readable: none");
        eq (Panels.output_icon ("headset-output", "", "usb"), "audio-headset-symbolic", "a headset");
    });

    return Test.run ();
}
