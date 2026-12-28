// SPDX-License-Identifier: GPL-3.0-or-later
// Backup's model (backupmodel.vala) and a real backup (backuprun.vala): the folders' names and dates, which backups
// are kept, rsync's command line and output, the settings and the history, the drives that suit, the words; then a
// home folder backed up twice into a folder standing for the drive, with rsync, when it's installed.
using Utility;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) { if (!ok) error ("%s", what); }

string joined (string[] a) { return string.joinv ("|", a); }

string tmp_dir (string pattern) {
    try { return DirUtils.make_tmp (pattern); } catch (FileError e) { error ("%s", e.message); }
}

/// Makes two backups of a small home folder and looks at what's on the "drive".
async void two_backups (string tmp, string drive) throws Error {
    var home = Path.build_filename (tmp, "home");
    // Never let the retention test operate on an existing backup tree.
    if (DirUtils.create (drive, 0700) != 0)
        throw new FileError.FAILED ("The test needs a new directory on a writable drive.");
    foreach (var d in new string[] { "Documents", "Downloads", ".cache/thumbs", "Films [old]", "Pictures" })
        DirUtils.create_with_parents (Path.build_filename (home, d), 0755);
    FileUtils.set_contents (Path.build_filename (home, "Documents", "speech.odt"), "Comrades,");
    FileUtils.set_contents (Path.build_filename (home, "Downloads", "big.iso"), "iso");
    FileUtils.set_contents (Path.build_filename (home, ".cache", "thumbs", "a.png"), "png");
    FileUtils.set_contents (Path.build_filename (home, "Films [old]", "reel.mkv"), "film");
    FileUtils.set_contents (Path.build_filename (home, "Pictures", "march.jpg"), "jpg");
    // a read-only folder, which rsync keeps read-only and deleting must still manage
    DirUtils.create_with_parents (Path.build_filename (home, "Pictures", "locked"), 0755);
    FileUtils.set_contents (Path.build_filename (home, "Pictures", "locked", "keep.txt"), "keep");
    Posix.chmod (Path.build_filename (home, "Pictures", "locked"), 0555);
    // file times in the past, so the check after the backup compares them
    foreach (var f in new string[] { "Documents/speech.odt", "Pictures/march.jpg", "Pictures/locked/keep.txt" })
        File.new_for_path (Path.build_filename (home, f)).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 1700000000, FileQueryInfoFlags.NONE);

    var s = new BackupSettings ();
    s.drive_uuid = "u";
    s.drive_name = "Red drive";
    s.leave_out = { Path.build_filename (home, "Films [old]") };
    var run = new BackupRun (home, drive, "Red drive", s);
    run.host = "laptop";
    run.user = "ana";
    run.list_apps = false;
    run.report = false;
    int last_percent = -1;
    run.progress.connect ((pc, text) => { if (pc >= 0) last_percent = pc; });
    var first = yield run.run ();
    yes (first.ok, "the first backup worked: " + first.message);
    var mine = Path.build_filename (drive, BACKUP_TOP, "laptop - ana");
    var names = backup_names (list_names (mine));
    eq (names.length.to_string (), "1", "one backup on the drive");
    var b1 = Path.build_filename (mine, names[0]);
    yes (FileUtils.test (Path.build_filename (b1, "Documents", "speech.odt"), FileTest.EXISTS), "the documents are in it");
    yes (FileUtils.test (Path.build_filename (b1, "Pictures", "locked", "keep.txt"), FileTest.EXISTS), "and the read-only folder");
    yes (!FileUtils.test (Path.build_filename (b1, "Downloads"), FileTest.EXISTS), "Downloads left out");
    yes (!FileUtils.test (Path.build_filename (b1, ".cache"), FileTest.EXISTS), "the cache left out");
    yes (!FileUtils.test (Path.build_filename (b1, "Films [old]"), FileTest.EXISTS), "a folder the person left out (with brackets in its name)");
    yes (first.checked == 3 && first.mismatched == 0, "the three old files read back and matched: %d, %d".printf (first.checked, first.mismatched));
    eq (first.check_text (), "Checked 3 files, all match.", "the check in words");
    yes (last_percent == 100, "the progress reached the end");

    // the backup made a minute later (renamed, as the stamp has a minute's precision) shares the unchanged files
    var earlier = Path.build_filename (mine, backup_stamp (backup_time (names[0]).add_minutes (-1)));
    yes (FileUtils.rename (b1, earlier) == 0, "move the first backup back a minute");
    b1 = earlier;
    FileUtils.set_contents (Path.build_filename (home, "Documents", "speech.odt"), "Comrades, friends,");
    var second = yield run.run ();
    yes (second.ok, "the second backup worked: " + second.message);
    names = backup_names (list_names (mine));
    eq (names.length.to_string (), "2", "two backups");
    var b2 = Path.build_filename (mine, names[1]);
    Posix.Stat a, b;
    Posix.stat (Path.build_filename (b1, "Pictures", "march.jpg"), out a);
    Posix.stat (Path.build_filename (b2, "Pictures", "march.jpg"), out b);
    yes (a.st_ino == b.st_ino, "an unchanged file is the same file in both (a hard link: no more room)");
    string text;
    FileUtils.get_contents (Path.build_filename (b2, "Documents", "speech.odt"), out text);
    eq (text, "Comrades, friends,", "the changed file as it is now");
    FileUtils.get_contents (Path.build_filename (b1, "Documents", "speech.odt"), out text);
    eq (text, "Comrades,", "and as it was in the older backup");

    // a half-made backup is cleared away by the next one; a backup deletes, read-only folders and all
    DirUtils.create_with_parents (Path.build_filename (mine, "2026-12-11 15.00" + BACKUP_PARTIAL), 0755);
    yield delete_backup_tree (b1);
    yes (!FileUtils.test (b1, FileTest.EXISTS), "a backup with a read-only folder deleted");
    var third = yield run.run ();
    yes (third.ok, "the third backup worked");
    yes (run.already_exists == (third.folder == second.folder), "a same-minute retry creates no new history entry");
    foreach (var n in list_names (mine)) yes (!n.has_suffix (BACKUP_PARTIAL), "the half-made backup is gone");
    Posix.chmod (Path.build_filename (home, "Pictures", "locked"), 0755);
}

// Run the read half in a new process after unplugging or locking and reopening
// the test drive. Nothing in the original home is needed for this check.
async void read_media (string drive) throws Error {
    var mine = Path.build_filename (drive, BACKUP_TOP, "laptop - ana");
    var names = backup_names (list_names (mine));
    if (names.length == 0) throw new FileError.NOENT ("No complete test backup on this drive.");
    var stamp = names[names.length - 1];
    var saved = Path.build_filename (mine, stamp);
    var single = tmp_dir ("backup-single-XXXXXX");
    var r = new Restore (saved, single, backup_time (stamp));
    yield r.run ({ "Pictures/march.jpg" });
    string text;
    FileUtils.get_contents (Path.build_filename (single, "Pictures", "march.jpg"), out text);
    eq (text, "jpg", "the selected picture came back");
    yes (!FileUtils.test (Path.build_filename (single, "Documents"), FileTest.EXISTS), "only the selection");
    var fresh = tmp_dir ("backup-fresh-XXXXXX");
    int code = yield rsync_with_progress (restore_all_args (saved, fresh), new Cancellable (), (pc) => { });
    yes (code == 0, "restore the whole home after remounting");
    FileUtils.get_contents (Path.build_filename (fresh, "Documents", "speech.odt"), out text);
    eq (text, "Comrades, friends,", "the latest revision came back");
    FileUtils.get_contents (Path.build_filename (fresh, "Pictures", "locked", "keep.txt"), out text);
    eq (text, "keep", "the read-only folder came back");
    foreach (var name in new string[] { "Downloads", ".cache", "Films [old]", BACKUP_APPS })
        yes (!FileUtils.test (Path.build_filename (fresh, name), FileTest.EXISTS), name + " stayed out");
}

async void media_test (string mode, string drive) throws Error {
    if (mode != "--read-media") yield two_backups (tmp_dir ("backup-run-XXXXXX"), drive);
    if (mode != "--write-media") yield read_media (drive);
}

/// Puts files back from a backup into a home folder that has moved on, and the whole home folder after a reinstall.
async void getting_back (string tmp) throws Error {
    var backup = Path.build_filename (tmp, "backup");
    var home = Path.build_filename (tmp, "home");
    foreach (var d in new string[] { "Documents/Drafts", "Pictures", "Old" }) DirUtils.create_with_parents (Path.build_filename (backup, d), 0755);
    FileUtils.set_contents (Path.build_filename (backup, "Documents", "speech.odt"), "Comrades,");
    FileUtils.set_contents (Path.build_filename (backup, "Documents", "budget.ods"), "2026");
    FileUtils.set_contents (Path.build_filename (backup, "Documents", "Drafts", "leaflet.odt"), "leaflet");
    FileUtils.set_contents (Path.build_filename (backup, "Pictures", "march.jpg"), "jpg");
    FileUtils.set_contents (Path.build_filename (backup, "Old", "notes.txt"), "notes");
    FileUtils.set_contents (Path.build_filename (backup, BACKUP_APPS), "firefox\n");
    // the home folder now: the speech rewritten, the budget the same, the Drafts folder deleted, a file named Old
    DirUtils.create_with_parents (Path.build_filename (home, "Documents"), 0755);
    FileUtils.set_contents (Path.build_filename (home, "Documents", "speech.odt"), "Comrades, friends,");
    FileUtils.set_contents (Path.build_filename (home, "Documents", "budget.ods"), "2026");
    FileUtils.set_contents (Path.build_filename (home, "Old"), "a file now");

    var when = new DateTime.local (2026, 12, 11, 14, 0, 0);
    var r = new Restore (backup, home, when);
    r.now = new DateTime.local (2026, 12, 15, 9, 0, 0);
    double last = 0;
    r.progress.connect ((f, n) => last = f);
    yield r.run ({ "Documents", "Old" });
    string text;
    FileUtils.get_contents (Path.build_filename (home, "Documents", "speech.odt"), out text);
    eq (text, "Comrades, friends,", "the newer speech isn't overwritten");
    FileUtils.get_contents (Path.build_filename (home, "Documents", "speech (from 11 December).odt"), out text);
    eq (text, "Comrades,", "the backup's goes beside it");
    yes (!FileUtils.test (Path.build_filename (home, "Documents", "budget (from 11 December).ods"), FileTest.EXISTS), "the same budget is left");
    FileUtils.get_contents (Path.build_filename (home, "Documents", "Drafts", "leaflet.odt"), out text);
    eq (text, "leaflet", "the deleted folder is back where it was");
    FileUtils.get_contents (Path.build_filename (home, "Old"), out text);
    eq (text, "a file now", "a file where a folder was stays");
    yes (FileUtils.test (Path.build_filename (home, "Old (from 11 December)", "notes.txt"), FileTest.EXISTS), "and the folder goes beside it");
    yes (!FileUtils.test (Path.build_filename (home, "Pictures"), FileTest.EXISTS), "only what was chosen");
    yes (r.put == 1 && r.beside == 2 && r.same == 1 && r.failed == 0, "counted: %d %d %d %d".printf (r.put, r.beside, r.same, r.failed));
    yes (last == 1, "the progress reached the end");
    eq (r.summary (), "Put back 1 file. 2 are beside the ones on this computer now, with “(from 11 December)” in their names. 1 was already as it was.", "in words");

    // again: everything is the same now, and the beside copies aren't made twice
    var again = new Restore (backup, home, when);
    again.now = r.now;
    yield again.run ({ "Documents" });
    yes (again.beside == 0 && again.same == 3, "the same again: %d beside, %d same".printf (again.beside, again.same));
    yes (!FileUtils.test (Path.build_filename (home, "Documents", "speech (from 11 December, 2).odt"), FileTest.EXISTS), "no second copy of the same");
    // the one beside changed since: the next copy takes a free name
    FileUtils.set_contents (Path.build_filename (home, "Documents", "speech (from 11 December).odt"), "edited");
    var third = new Restore (backup, home, when);
    third.now = r.now;
    yield third.run ({ "Documents/speech.odt" });
    yes (third.beside == 1 && FileUtils.test (Path.build_filename (home, "Documents", "speech (from 11 December, 2).odt"), FileTest.EXISTS),
         "a second copy takes a free name");

    // Same metadata, different bytes. A repeat restore must also compare the dated copy.
    var saved = Path.build_filename (backup, "budget.txt");
    var current = Path.build_filename (home, "budget.txt");
    FileUtils.set_contents (saved, "2025");
    FileUtils.set_contents (current, "2026");
    foreach (var file in new string[] { saved, current })
        File.new_for_path (file).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 1700000000, FileQueryInfoFlags.NONE);
    var conflict = new Restore (backup, home, when);
    conflict.now = r.now;
    yield conflict.run ({ "budget.txt" });
    yes (conflict.beside == 1 && conflict.same == 0, "same time and length can hide a change");
    FileUtils.get_contents (current, out text);
    eq (text, "2026", "live version preserved");
    FileUtils.get_contents (Path.build_filename (home, "budget (from 11 December).txt"), out text);
    eq (text, "2025", "saved version restored");
    var repeat = new Restore (backup, home, when);
    repeat.now = r.now;
    yield repeat.run ({ "budget.txt" });
    yes (repeat.same == 1 && repeat.beside == 0, "the dated copy already matches");

    // the whole home folder after a reinstall
    if (Environment.find_program_in_path ("rsync") == null) return;
    var fresh = Path.build_filename (tmp, "fresh");
    DirUtils.create_with_parents (fresh, 0755);
    FileUtils.set_contents (Path.build_filename (fresh, ".bashrc"), "new install's");
    int code = yield rsync_with_progress (restore_all_args (backup, fresh), new Cancellable (), (pc) => { });
    yes (code == 0, "rsync restored everything");
    yes (FileUtils.test (Path.build_filename (fresh, "Pictures", "march.jpg"), FileTest.EXISTS), "the pictures are back");
    yes (FileUtils.test (Path.build_filename (fresh, ".bashrc"), FileTest.EXISTS), "what the backup doesn't have stays");
    yes (!FileUtils.test (Path.build_filename (fresh, BACKUP_APPS), FileTest.EXISTS), "the list of apps stays on the drive");
}

bool run_media (string mode, string drive) {
    var loop = new MainLoop ();
    bool success = false;
    media_test.begin (mode, drive, (o, r) => {
        try {
            media_test.end (r);
            success = true;
        } catch (Error e) { stderr.printf ("Backup media test failed. %s\n", e.message); }
        loop.quit ();
    });
    loop.run ();
    return success;
}

int main (string[] args) {
    Environment.set_variable ("XDG_CONFIG_HOME", tmp_dir ("backup-config-XXXXXX"), true);
    if (args.length > 1 && (args[1] == "--write-media" || args[1] == "--read-media")) {
        if (args.length != 3 || !Path.is_absolute (args[2])) {
            stderr.printf ("Supply the absolute path of the mounted test volume.\n");
            return 2;
        }
        if (Environment.find_program_in_path ("rsync") == null) {
            stderr.printf ("The media test requires rsync.\n");
            return 1;
        }
        if (!run_media (args[1], Path.build_filename (args[2], "crimson-backup-test"))) return 1;
        print ("ok   %s\n", args[1]);
        return 0;
    }
    Test.init (ref args);

    Test.add_func ("/backup/names", () => {
        var t = new DateTime.local (2026, 12, 11, 14, 0, 0);
        eq (backup_stamp (t), "2026-12-11 14.00", "a backup's folder");
        yes (backup_time ("2026-12-11 14.00").equal (t), "and its date back");
        yes (backup_time ("2026-12-11 14.00.partial") == null, "a half-made one isn't a backup");
        yes (backup_time ("2026-13-11 14.00") == null && backup_time ("Pictures") == null, "nor anything else");
        eq (backup_owner ("laptop", "ana"), "laptop - ana", "this computer's folder");
        eq (backup_owner_text ("laptop - ana"), "ana on laptop", "as a person reads it");
        eq (joined (backup_names ({ "2026-12-11 14.00", "notes", "2026-12-10 09.00", "2026-12-11 15.00.partial" })),
            "2026-12-10 09.00|2026-12-11 14.00", "the backups, oldest first");
    });

    Test.add_func ("/backup/keeping", () => {
        var now = new DateTime.local (2026, 12, 11, 15, 0, 0);
        string[] names = {};
        // every hour for three days
        for (int h = 0; h < 72; h++) names += backup_stamp (now.add_hours (-h));
        var gone = backups_to_thin (names, now);
        foreach (var g in gone) yes (now.difference (backup_time (g)) >= TimeSpan.DAY, "nothing from the last day goes: " + g);
        // 24 kept from the last day (now back to 23 hours ago), then one for each earlier day: the 10th, 9th and 8th
        eq ((names.length - gone.length).to_string (), "27", "the last day, and one a day");
        yes (!("2026-12-09 23.00" in gone) && "2026-12-09 22.00" in gone, "the newest of a day is the one kept");

        // weekly before a month
        var old = new DateTime.local (2026, 10, 1, 12, 0, 0);       // a Thursday
        string[] daily = {};
        for (int d = 0; d < 14; d++) daily += backup_stamp (old.add_days (d));
        daily += backup_stamp (now);
        var thinned = backups_to_thin (daily, now);
        // 1–4 October (week 40), 5–11 (41), 12–14 (42): one each
        eq ((daily.length - thinned.length).to_string (), "4", "one a week, and the newest");
        yes (!("2026-10-04 12.00" in thinned) && !("2026-10-11 12.00" in thinned), "each week's newest kept");

        eq (joined (backups_to_thin ({ "2020-01-01 10.00" }, now)), "", "the only backup is never thinned");
        eq (oldest_removable ({ "2026-12-11 14.00", "2026-12-10 09.00" }), "2026-12-10 09.00", "the oldest goes when full");
        yes (oldest_removable ({ "2026-12-11 14.00" }) == null, "but never the newest");
        yes (drive_full (89, 1000) && !drive_full (100, 1000) && !drive_full (0, 0), "full at 90%");
    });

    Test.add_func ("/backup/rsync", () => {
        var ex = backup_excludes ("/home/ana", false, { "/home/ana/VMs", "/home/ana/Films [old]/", "/srv/x", "/home/ana" });
        eq (joined (ex), "/.cache/|/.local/share/Trash/|/.gvfs/|/.thumbnails/|/Downloads/|/VMs/|/Films \\[old]/",
            "caches, Trash, Downloads and the person's folders, wildcards taken literally");
        yes (!("/Downloads/" in backup_excludes ("/home/ana", true, {})), "Downloads when the person wants it");
        var a = rsync_args ("/home/ana", "/run/media/ana/Red/x.partial", "/run/media/ana/Red/prev", { "/.cache/" });
        eq (joined (a), "rsync|--archive|--hard-links|--info=progress2|--no-inc-recursive|--one-file-system|--link-dest=/run/media/ana/Red/prev|--exclude=/.cache/|/home/ana/|/run/media/ana/Red/x.partial/",
            "rsync's command");
        yes (!("--link-dest" in joined (rsync_args ("/h", "/d", null, {}))), "the first backup links to nothing");
        eq (rsync_percent ("    1,234,567  45%   12.34MB/s    0:01:02 (xfr#12, to-chk=3/40)").to_string (), "45", "progress");
        eq (rsync_percent ("sending incremental file list").to_string (), "-1", "not progress");
        eq (rsync_percent ("file50%.txt").to_string (), "-1", "a percent sign in a name isn't progress");
        yes (rsync_worked (0) && rsync_worked (24) && rsync_worked (23) && !rsync_worked (11), "which codes are a backup");
        yes (rsync_error (11).has_suffix ("(11)."), "the code in brackets");
    });

    Test.add_func ("/backup/settings", () => {
        var path = Path.build_filename (tmp_dir ("backup-XXXXXX"), "backup.json");
        var s = BackupSettings.load (path);
        yes (!s.chosen && s.hourly, "no drive yet, hourly when there is one");
        eq (s.what_text (), "Your home folder, except Downloads, caches and the Trash.", "what's backed up");
        s.drive_uuid = "fs-1"; s.crypt_uuid = "luks-1"; s.drive_name = "Red drive"; s.include_downloads = true;
        s.leave_out = { "/home/ana/VMs" };
        try { s.save (path); } catch (Error e) { error ("%s", e.message); }
        var back = BackupSettings.load (path);
        yes (back.chosen && back.crypt_uuid == "luks-1" && back.include_downloads && back.leave_out.length == 1, "kept");
        eq (back.what_text (), "Your home folder, except caches and the Trash, and VMs.", "with Downloads, without VMs");
        string[] more = back.leave_out;
        more += "/home/ana/Games";
        back.leave_out = more;
        eq (back.what_text (), "Your home folder, except caches and the Trash, and 2 folders you left out.", "two left out");

        var locked = new DiskPart ();
        locked.encrypted = true; locked.uuid = "luks-1";
        yes (back.is_drive (locked), "recognised while locked, by its LUKS container");
        var open = new DiskPart ();
        open.encrypted = true; open.uuid = "luks-2"; open.clear_uuid = "fs-1"; open.clear_block = "/b";
        yes (back.is_drive (open), "and open, by its file system");
        var other = new DiskPart ();
        other.uuid = "luks-1";
        yes (!back.is_drive (other), "a plain drive isn't matched by a LUKS UUID");

        var hp = Path.build_filename (Path.get_dirname (path), "history.json");
        var h = BackupHistory.load (hp);
        yes (h.last == null && h.last_good == null, "no history yet");
        var good = new BackupRecord ();
        good.ok = true; good.started = 100; good.finished = 160; good.checked = 100; good.folder = "2026-12-11 14.00";
        var bad = new BackupRecord ();
        bad.ok = false; bad.started = 200; bad.finished = 210; bad.message = rsync_error (11);
        h.add (good); h.add (bad);
        try { h.save (hp); } catch (Error e) { error ("%s", e.message); }
        var h2 = BackupHistory.load (hp);
        yes (h2.last.started == 200 && !h2.last.ok && h2.last_good.folder == "2026-12-11 14.00", "the history kept, newest first");
        eq (h2.last_good.check_text (), "Checked 100 files, all match.", "the check");
        eq (h2.last.check_text (), rsync_error (11), "a failure says what went wrong");
    });

    Test.add_func ("/backup/warnings", () => {
        var s = new BackupSettings ();
        s.drive_uuid = "u";
        var h = new BackupHistory ();
        var good = new BackupRecord ();
        good.ok = true; good.finished = 8000;
        h.add (good);
        var recent = new BackupRecord ();
        recent.ok = true; recent.finished = 9000; recent.checked = 100; recent.mismatched = 1;
        h.add (recent);
        for (int i = 0; i < 2; i++) {
            assert (h.last_good == good);
            foreach (bool plugged in new bool[] { true, false })
                assert (backup_state (s, h.last, h.last_good, plugged, false, false, 9100) == BackupState.WARNING);
            recent.mismatched = 0;
            recent.message = "Some files couldn't be read.";
        }
    });

    Test.add_func ("/backup/when", () => {
        int64 hour = 3600;
        yes (backup_due (0, 1000) && backup_due (1000, 1000 + hour) && !backup_due (1000, 1000 + 30 * 60), "hourly");
        int64 week = 7 * 24 * hour;
        yes (backup_reminder_due (1, 0, 1 + week) && !backup_reminder_due (1, week, 1 + week) && !backup_reminder_due (0, 0, week * 3),
             "reminded after a week, once a day, and not before the first backup");
        var now = new DateTime.local (2026, 12, 11, 15, 30, 0);       // a Friday
        eq (backup_when (new DateTime.local (2026, 12, 11, 14, 0, 0).to_unix (), now, false), "today at 2:00 PM", "today");
        eq (backup_when (new DateTime.local (2026, 12, 10, 9, 5, 0).to_unix (), now, true), "yesterday at 09:05", "yesterday, 24-hour");
        eq (backup_when (new DateTime.local (2026, 12, 8, 14, 0, 0).to_unix (), now, false), "Tuesday at 2:00 PM", "this week");
        eq (backup_when (new DateTime.local (2026, 11, 26, 14, 0, 0).to_unix (), now, false), "Thursday, the 26th of November at 2:00 PM", "before");
        eq (backup_when (new DateTime.local (2025, 11, 26, 14, 0, 0).to_unix (), now, false), "Wednesday, the 26th of November 2025 at 2:00 PM", "another year");
        int64 t = now.to_unix ();
        eq (ago_text (t - 60, t), "a few minutes ago", "minutes");
        eq (ago_text (t - 3 * hour, t), "3 hours ago", "hours");
        eq (ago_text (t - 8 * 24 * hour, t), "8 days ago", "days");
        eq (took_text (12), "12 seconds", "seconds");
        eq (took_text (65 * 60), "1 hour 5 minutes", "an hour and more");

        var s = new BackupSettings ();
        yes (backup_state (s, null, null, false, false, false, t) == BackupState.NOT_CHOSEN, "no drive chosen");
        s.drive_uuid = "u"; s.drive_name = "Red drive";
        var good = new BackupRecord ();
        good.ok = true; good.finished = t - hour;
        yes (backup_state (s, good, good, true, false, false, t) == BackupState.BACKED_UP, "backed up an hour ago");
        yes (backup_state (s, good, good, false, false, false, t) == BackupState.BACKED_UP, "unplugged soon after: still fine");
        good.finished = t - 3 * 24 * hour;
        yes (backup_state (s, good, good, false, false, false, t) == BackupState.NEEDS_DRIVE, "days later: plug it in");
        yes (backup_state (s, good, good, true, true, false, t) == BackupState.LOCKED, "plugged in, locked");
        yes (backup_state (s, good, good, true, false, true, t) == BackupState.RUNNING, "running");
        var bad = new BackupRecord ();
        yes (backup_state (s, bad, good, true, false, false, t) == BackupState.FAILED, "the last one failed");
        eq (backup_headline (BackupState.NEEDS_DRIVE, "Red drive"), "Plug in “Red drive” to back up", "the headline");
    });

    Test.add_func ("/backup/drives", () => {
        var usb = new Disk ();
        usb.removable = true;
        var p = new DiskPart ();
        p.fs_type = "exfat";
        yes (drive_fit (usb, p) == DriveFit.ERASE, "exFAT is erased first");
        yes (drive_fit_text (DriveFit.ERASE, "exfat").contains ("exFAT"), "and says why");
        p.fs_type = "ext4";
        yes (drive_fit (usb, p) == DriveFit.READY, "ext4 is used as it is");
        p.encrypted = true;
        yes (drive_fit (usb, p) == DriveFit.LOCKED, "a locked drive asks for its password");
        var ssd = new Disk ();
        var root = new DiskPart ();
        root.fs_type = "ext4"; root.mount_point = "/";
        ssd.parts.add (root);
        yes (drive_fit (ssd, root) == DriveFit.NO, "never the drive the computer runs from");
        // UDisks2's objects for two encrypted USB drives: one locked, one unlocked and open (its file system a block
        // of its own, which UDisks2 puts on no drive)
        try {
            var v = Variant.parse (new VariantType ("a{oa{sa{sv}}}"), """{
              objectpath '/org/freedesktop/UDisks2/drives/T7': {'org.freedesktop.UDisks2.Drive': {'Vendor': <'Samsung'>, 'Model': <'T7'>, 'ConnectionBus': <'usb'>}},
              '/org/freedesktop/UDisks2/block_devices/sdb1': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/sdb1'>, 'Size': <uint64 500000000000>, 'IdType': <'crypto_LUKS'>, 'IdUUID': <'luks-a'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/T7'>}, 'org.freedesktop.UDisks2.Partition': {'Number': <uint32 1>}, 'org.freedesktop.UDisks2.Encrypted': {'CleartextDevice': <objectpath '/'>}},
              '/org/freedesktop/UDisks2/drives/WD': {'org.freedesktop.UDisks2.Drive': {'Vendor': <'WD'>, 'Model': <'Elements'>, 'ConnectionBus': <'usb'>}},
              '/org/freedesktop/UDisks2/block_devices/sdc1': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/sdc1'>, 'Size': <uint64 1000000000000>, 'IdType': <'crypto_LUKS'>, 'IdUUID': <'luks-b'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/WD'>}, 'org.freedesktop.UDisks2.Partition': {'Number': <uint32 1>}, 'org.freedesktop.UDisks2.Encrypted': {'CleartextDevice': <objectpath '/org/freedesktop/UDisks2/block_devices/dm_2d0'>}},
              '/org/freedesktop/UDisks2/block_devices/dm_2d0': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/dm-0'>, 'Size': <uint64 999000000000>, 'IdType': <'ext4'>, 'IdUUID': <'fs-b'>, 'IdLabel': <'Backups'>, 'Drive': <objectpath '/'>, 'CryptoBackingDevice': <objectpath '/org/freedesktop/UDisks2/block_devices/sdc1'>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <[b'/run/media/ana/Backups']>}}
            }""");
            var list = parse_udisks (v);
            eq (list.length.to_string (), "2", "two drives; the unlocked file system isn't a drive of its own");
            DiskPart? locked_p = null, open_p = null;
            foreach (var d in list) foreach (var x in d.parts) { if (x.uuid == "luks-a") locked_p = x; if (x.uuid == "luks-b") open_p = x; }
            yes (locked_p != null && locked_p.locked && locked_p.encrypted, "the locked one");
            yes (open_p != null && !open_p.locked && open_p.fs_type == "ext4" && open_p.label == "Backups", "the unlocked one, as what's inside it");
            eq (open_p.mount_point, "/run/media/ana/Backups", "open where its file system is");
            eq (open_p.fs_block, "/org/freedesktop/UDisks2/block_devices/dm_2d0", "opened and closed through the inner block");
            eq (open_p.fs_uuid, "fs-b", "known by its file system");
            var settings = new BackupSettings ();
            settings.drive_uuid = "fs-b"; settings.crypt_uuid = "luks-b";
            Disk? found;
            yes (find_backup_part (list, settings, out found) == open_p && found.name == "WD Elements", "the chosen drive found");
        } catch (Error e) { error ("%s", e.message); }

        bool usable;
        eq (password_strength ("", out usable), "", "nothing typed");
        password_strength ("short", out usable);
        yes (!usable, "too short to use");
        eq (password_strength ("red banner over the factory", out usable), "Strong enough: 5 words.", "words");
        yes (usable, "usable");
        yes (password_strength ("password", out usable).has_prefix ("Weak") && usable, "weak, but the person's choice");
    });

    Test.add_func ("/backup/getting-back", () => {
        var when = new DateTime.local (2026, 12, 11, 14, 0, 0);
        var now = new DateTime.local (2026, 12, 15, 9, 0, 0);
        eq (restore_beside_name ("speech.odt", when, now), "speech (from 11 December).odt", "beside, with its date");
        eq (restore_beside_name (".bashrc", when, now), ".bashrc (from 11 December)", "a hidden file keeps its dot");
        eq (restore_beside_name ("Drafts", when, now, 2), "Drafts (from 11 December, 2)", "a second copy");
        eq (restore_beside_name ("a.odt", when, new DateTime.local (2027, 1, 2, 9, 0, 0)), "a (from 11 December 2026).odt", "last year's");
        yes (restore_action (false, false) == RestoreAction.PUT_BACK && restore_action (true, true) == RestoreAction.SAME
             && restore_action (true, false) == RestoreAction.BESIDE, "never overwritten");
        eq (restored_text (1, 0, 0, 0, when, now), "Put back 1 file.", "one file");
        eq (restored_text (0, 1, 0, 1, when, now), "1 is beside the one on this computer now, with “(from 11 December)” in its name. 1 couldn't be copied.", "one beside, one failed");
        eq (restored_text (0, 0, 0, 0, when, now), "Nothing to put back.", "nothing");
        eq (joined (restore_all_args ("/m/b/2026-12-11 14.00", "/home/ana")),
            "rsync|--archive|--hard-links|--info=progress2|--no-inc-recursive|--exclude=/installed-apps.txt|/m/b/2026-12-11 14.00/|/home/ana/", "everything back");
        eq (joined (apps_to_reinstall ("firefox\nyay\ngimp\nfirefox\n\nvim", "firefox\ngimp\nvim\n", "vim\n")), "firefox|gimp",
            "listed, offered here, not installed yet, once each");
        eq (backup_day (when, now), "Friday", "the timeline's day, this week");
        eq (backup_day (new DateTime.local (2026, 11, 26, 14, 0, 0), now), "Thursday, the 26th of November", "before");
        eq (backup_day (new DateTime.local (2026, 12, 14, 20, 0, 0), now), "Yesterday", "yesterday");
        eq (clock_text (when, false), "2:00 PM", "its time");

        var drive = tmp_dir ("backup-sets-XXXXXX");
        foreach (var d in new string[] { "laptop - ana/2026-12-10 09.00", "laptop - ana/2026-12-11 14.00", "desk - ana/2026-12-12 08.00", "empty - ben" })
            DirUtils.create_with_parents (Path.build_filename (drive, BACKUP_TOP, d), 0755);
        var sets = backup_sets (drive, "Red drive");
        eq (sets.length.to_string (), "2", "two computers' backups (one with none is passed over)");
        eq (sets[0].owner, "desk - ana", "the newest first");
        eq (sets[1].newest, "2026-12-11 14.00", "each with its newest");

        var loop = new MainLoop ();
        getting_back.begin (tmp_dir ("backup-back-XXXXXX"), (o, r) => {
            try { getting_back.end (r); } catch (Error e) { error ("getting back: %s", e.message); }
            loop.quit ();
        });
        loop.run ();
    });

    Test.add_func ("/backup/run", () => {
        if (Environment.find_program_in_path ("rsync") == null) { Test.skip ("rsync isn't installed"); return; }
        yes (run_media ("both", Path.build_filename (tmp_dir ("backup-media-XXXXXX"), "drive")), "media round trip");
    });

    return Test.run ();
}
