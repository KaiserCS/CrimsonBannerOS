// SPDX-License-Identifier: GPL-3.0-or-later
// What Backup works out, apart from its window and its drive (so the tests need neither): the backups' folder names
// and their dates, which backups to keep, rsync's command line and what it says, the settings and the history kept
// in ~/.config/redstaros, the drives a backup can go to, and the words the window and the notifications use
// (BACKUP-PLAN.md).
namespace Utility {

/// The folder on the drive that holds every computer's backups; each computer and person has one inside it.
public const string BACKUP_TOP = "Crimson Banner backups";
/// A backup being made: renamed to its date only once rsync has finished, so a half-made one never counts.
public const string BACKUP_PARTIAL = ".partial";
/// The list of installed apps, kept in each backup so they can come back after a reinstall.
public const string BACKUP_APPS = "installed-apps.txt";
/// How many files are read back and compared after each backup.
public const int BACKUP_CHECKS = 100;
/// A backup is due when the last good one is this old (a little under an hour, so the hourly timer never just misses).
public const int64 BACKUP_EVERY = 55 * 60;
/// After a week without a backup, a reminder to plug the drive in (at most once a day).
public const int64 BACKUP_REMIND_AFTER = 7 * 24 * 3600;
/// File systems a backup goes on as they are: they keep hard links and Linux permissions.
public const string[] BACKUP_READY_FS = { "ext4", "btrfs", "xfs" };

// ───────── names and dates ─────────

/// A backup's folder: its date and time, "2026-12-11 14.00" (no colons, which some systems can't show).
public string backup_stamp (DateTime t) { return t.format ("%Y-%m-%d %H.%M"); }

/// The date of a backup's folder, or null when the name isn't one (a half-made backup, something else).
public DateTime? backup_time (string name) {
    if (name.length != 16 || name[4] != '-' || name[7] != '-' || name[10] != ' ' || name[13] != '.') return null;
    for (int i = 0; i < 16; i++) if (i != 4 && i != 7 && i != 10 && i != 13 && !name[i].isdigit ()) return null;
    int y = int.parse (name.substring (0, 4)), mo = int.parse (name.substring (5, 2)), d = int.parse (name.substring (8, 2));
    int h = int.parse (name.substring (11, 2)), mi = int.parse (name.substring (14, 2));
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59) return null;
    return new DateTime.local (y, mo, d, h, mi, 0);
}

/// This computer's and person's folder inside BACKUP_TOP: "HOSTNAME - USER".
public string backup_owner (string host, string user) { return "%s - %s".printf (host, user).replace ("/", "-"); }

/// A computer's folder of backups as a person reads it: "ana on laptop".
public string backup_owner_text (string owner) {
    int i = owner.last_index_of (" - ");
    return i > 0 ? "%s on %s".printf (owner.substring (i + 3), owner.substring (0, i)) : owner;
}

/// The backups' names among a folder's, oldest first.
public string[] backup_names (string[] names) {
    var found = new GenericArray<string> ();
    foreach (var n in names) if (backup_time (n) != null) found.add (n);
    found.sort ((a, b) => strcmp (a, b));      // the dates sort as text
    return found.data;
}

// ───────── keeping old ones ─────────

/// The backups to delete to thin them out (BACKUP-PLAN.md, "Keeping old ones"): every one from the last day, the
/// newest of each day for the last month, and the newest of each week before that. The newest is never deleted.
public string[] backups_to_thin (string[] names, DateTime now) {
    var sorted = backup_names (names);
    string[] gone = {};
    var seen_day = new HashTable<string, bool> (str_hash, str_equal);
    var seen_week = new HashTable<string, bool> (str_hash, str_equal);
    // newest first, so the first of each day or week met is the one kept
    for (int i = sorted.length - 1; i >= 0; i--) {
        var name = sorted[i];
        var t = backup_time (name);
        if (i == sorted.length - 1) {
            seen_day[t.format ("%Y-%m-%d")] = true;
            seen_week[t.format ("%G-%V")] = true;
            continue;
        }
        var age = now.difference (t);
        if (age < TimeSpan.DAY) continue;
        bool recent = age < 30 * TimeSpan.DAY;
        var seen = recent ? seen_day : seen_week;
        var key = recent ? t.format ("%Y-%m-%d") : t.format ("%G-%V");
        if (seen.contains (key)) gone += name; else seen[key] = true;
    }
    return gone;
}

/// When the drive is full: the oldest backup, unless it's the only one (the newest is never deleted).
public string? oldest_removable (string[] names) {
    var sorted = backup_names (names);
    return sorted.length > 1 ? sorted[0] : null;
}

/// Full is 90% used.
public bool drive_full (uint64 free, uint64 size) { return size > 0 && free < size / 10; }

// ───────── rsync ─────────

/// A folder's name as rsync's patterns take it: its wildcards (* ? [ and the backslash) taken literally.
public string rsync_literal (string name) {
    var b = new StringBuilder ();
    for (int i = 0; i < name.length; i++) {
        char c = name[i];
        if (c == '*' || c == '?' || c == '[' || c == '\\') b.append_c ('\\');
        b.append_c (c);
    }
    return b.str;
}

/// What's left out, as rsync's patterns from the top of the home folder: caches, the Trash, Downloads unless the
/// person wants it, and the folders they chose (those outside the home folder aren't backed up anyway).
public string[] backup_excludes (string home, bool include_downloads, string[] leave_out) {
    string[] ex = { "/.cache/", "/.local/share/Trash/", "/.gvfs/", "/.thumbnails/" };
    if (!include_downloads) ex += "/Downloads/";
    var top = home.has_suffix ("/") ? home : home + "/";
    foreach (var f in leave_out) {
        if (!f.has_prefix (top) || f.length == top.length) continue;
        var rel = f.substring (top.length);
        while (rel.has_suffix ("/")) rel = rel.substring (0, rel.length - 1);
        if (rel != "") ex += "/" + rsync_literal (rel) + "/";
    }
    return ex;
}

/// The command for one backup: the home folder into `into`, every file unchanged since `previous` (a hard link to
/// it, taking no room), with its progress on one line.
public string[] rsync_args (string home, string into, string? previous, string[] excludes) {
    string[] a = { "rsync", "--archive", "--hard-links", "--info=progress2", "--no-inc-recursive", "--one-file-system" };
    if (previous != null) a += "--link-dest=" + previous;
    foreach (var e in excludes) a += "--exclude=" + e;
    a += (home.has_suffix ("/") ? home : home + "/");
    a += (into.has_suffix ("/") ? into : into + "/");
    return a;
}

/// rsync can leave a usable backup with warnings for unreadable (23) or vanished (24) files.
public bool rsync_worked (int code) { return code == 0 || code == 23 || code == 24; }

/// What a failed rsync means, in words (its code in brackets).
public string rsync_error (int code) {
    switch (code) {
    case 11: return "Couldn't write to the drive: it may be full, or it was unplugged (11).";
    case 12: case 10: case 35: return "Lost the drive while backing up: it may have been unplugged (%d).".printf (code);
    case 20: return "The backup was stopped.";
    case 127: return "rsync isn't installed. Install it from Software (or with 'sudo pacman -S rsync').";
    default: return "rsync stopped with an error (%d).".printf (code);
    }
}

/// The percentage on one of rsync's progress lines ("  1,234,567  45%  12.3MB/s  0:01:02 (xfr#…)"), or -1.
public int rsync_percent (string line) {
    int pc = line.index_of_char ('%');
    if (pc <= 0) return -1;
    int i = pc;
    while (i > 0 && line[i - 1].isdigit ()) i--;
    if (i == pc || (i > 0 && line[i - 1] != ' ')) return -1;
    return int.parse (line.substring (i, pc - i)).clamp (0, 100);
}

// ───────── settings ─────────

/// What the person chose: the drive (by its file system's UUID, and its LUKS container's when encrypted, which is
/// all that shows while it's locked), whether hourly backups are on, and what's left out.
public class BackupSettings : Object {
    public string drive_uuid = "";
    public string crypt_uuid = "";
    public string drive_name = "";
    public bool hourly = true;
    public bool include_downloads;
    public string[] leave_out = {};
    /// When the last reminder to plug the drive in was sent (unix seconds).
    public int64 reminded;

    public bool chosen { get { return drive_uuid != ""; } }

    public static string default_path () { return Path.build_filename (config_dir (), "backup.json"); }

    public static BackupSettings load (string? path = null) {
        var s = new BackupSettings ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (path ?? default_path ());
            var o = p.get_root ().get_object ();
            s.drive_uuid = o.get_string_member_with_default ("drive", "");
            s.crypt_uuid = o.get_string_member_with_default ("encrypted", "");
            s.drive_name = o.get_string_member_with_default ("name", "");
            s.hourly = o.get_boolean_member_with_default ("hourly", true);
            s.include_downloads = o.get_boolean_member_with_default ("downloads", false);
            s.reminded = o.get_int_member_with_default ("reminded", 0);
            string[] out_ = {};
            if (o.has_member ("leave-out"))
                foreach (var n in o.get_array_member ("leave-out").get_elements ()) out_ += n.get_string ();
            s.leave_out = out_;
        } catch (Error e) { }
        return s;
    }

    public void save (string? path = null) throws Error {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("drive"); b.add_string_value (drive_uuid);
        b.set_member_name ("encrypted"); b.add_string_value (crypt_uuid);
        b.set_member_name ("name"); b.add_string_value (drive_name);
        b.set_member_name ("hourly"); b.add_boolean_value (hourly);
        b.set_member_name ("downloads"); b.add_boolean_value (include_downloads);
        b.set_member_name ("reminded"); b.add_int_value (reminded);
        b.set_member_name ("leave-out");
        b.begin_array ();
        foreach (var f in leave_out) b.add_string_value (f);
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.root = b.get_root ();
        var file = path ?? default_path ();
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents (file, g.to_data (null));
    }

    /// The drive is this one (by its file system, or by its LUKS container while it's locked).
    public bool is_drive (DiskPart p) {
        if (!chosen) return false;
        if (p.encrypted) return (crypt_uuid != "" && p.uuid == crypt_uuid) || (p.clear_uuid != "" && p.clear_uuid == drive_uuid);
        return p.uuid == drive_uuid;
    }

    /// "your home folder, except Downloads, caches and the Trash", and the folders left out.
    public string what_text () {
        var t = include_downloads ? "Your home folder, except caches and the Trash" : "Your home folder, except Downloads, caches and the Trash";
        int n = leave_out.length;
        if (n == 1) t += ", and %s".printf (Path.get_basename (leave_out[0]));
        else if (n > 1) t += ", and %d folders you left out".printf (n);
        return t + ".";
    }
}

// ───────── the history ─────────

/// One backup (or an attempt at one).
public class BackupRecord : Object {
    public int64 started;
    public int64 finished;
    public bool ok;
    /// Its folder's name on the drive, when it was made.
    public string folder = "";
    public string drive = "";
    /// What went wrong, or a note on a backup that worked ("12 files couldn't be read").
    public string message = "";
    public int checked;
    public int mismatched;

    // A partial transfer still makes a usable folder, but cannot clear a warning.
    public bool clean { get { return ok && mismatched == 0 && message == ""; } }

    /// The check's result in words: "Checked 100 files, all match."
    public string check_text () {
        if (!ok) return message;
        string t;
        if (checked == 0) t = "No files to check.";
        else if (mismatched == 0) t = "Checked %d %s, all match.".printf (checked, checked == 1 ? "file" : "files");
        else t = "Checked %d files: %d didn't match. Back up again, and if it happens again, try another drive.".printf (checked, mismatched);
        if (message != "") t += " " + message;
        return t;
    }
}

public class BackupHistory : Object {
    /// Newest first.
    public GenericArray<BackupRecord> items = new GenericArray<BackupRecord> ();
    private const int KEEP = 400;

    public static string default_path () { return Path.build_filename (config_dir (), "backup-history.json"); }

    public static BackupHistory load (string? path = null) {
        var h = new BackupHistory ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (path ?? default_path ());
            foreach (var n in p.get_root ().get_array ().get_elements ()) {
                var o = n.get_object ();
                var r = new BackupRecord ();
                r.started = o.get_int_member_with_default ("started", 0);
                r.finished = o.get_int_member_with_default ("finished", 0);
                r.ok = o.get_boolean_member_with_default ("ok", false);
                r.folder = o.get_string_member_with_default ("folder", "");
                r.drive = o.get_string_member_with_default ("drive", "");
                r.message = o.get_string_member_with_default ("message", "");
                r.checked = (int) o.get_int_member_with_default ("checked", 0);
                r.mismatched = (int) o.get_int_member_with_default ("mismatched", 0);
                h.items.add (r);
            }
        } catch (Error e) { }
        return h;
    }

    public void save (string? path = null) throws Error {
        var b = new Json.Builder ();
        b.begin_array ();
        foreach (var r in items) {
            b.begin_object ();
            b.set_member_name ("started"); b.add_int_value (r.started);
            b.set_member_name ("finished"); b.add_int_value (r.finished);
            b.set_member_name ("ok"); b.add_boolean_value (r.ok);
            b.set_member_name ("folder"); b.add_string_value (r.folder);
            b.set_member_name ("drive"); b.add_string_value (r.drive);
            b.set_member_name ("message"); b.add_string_value (r.message);
            b.set_member_name ("checked"); b.add_int_value (r.checked);
            b.set_member_name ("mismatched"); b.add_int_value (r.mismatched);
            b.end_object ();
        }
        b.end_array ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        var file = path ?? default_path ();
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents (file, g.to_data (null));
    }

    public void add (BackupRecord r) {
        items.insert (0, r);
        while (items.length > KEEP) items.remove_index (items.length - 1);
    }

    public BackupRecord? last { get { return items.length > 0 ? items[0] : null; } }

    /// The last backup that worked.
    public BackupRecord? last_good {
        get {
            for (int i = 0; i < items.length; i++) if (items[i].clean) return items[i];
            return null;
        }
    }
}

/// Whether a backup should run now: when asked, or when the last good one is BACKUP_EVERY old.
public bool backup_due (int64 last_good, int64 now) { return last_good <= 0 || now - last_good >= BACKUP_EVERY; }

/// Whether to remind the person to plug the drive in: a week since the last backup, once a day.
public bool backup_reminder_due (int64 last_good, int64 reminded, int64 now) {
    return last_good > 0 && now - last_good >= BACKUP_REMIND_AFTER && now - reminded >= 24 * 3600;
}

// ───────── drives ─────────

/// How a partition would be used for backups.
public enum DriveFit {
    /// as it is: a Linux file system, encrypted or not
    READY,
    /// encrypted and locked: its password opens it, then it's looked at again
    LOCKED,
    /// it has to be erased and formatted first (FAT, exFAT, NTFS, nothing)
    ERASE,
    /// not for backups: the computer runs from it, or it's swap
    NO
}

public DriveFit drive_fit (Disk d, DiskPart p) {
    if (p.swap || p.in_use_by_system || (d.in_use_by_system && !d.removable)) return DriveFit.NO;
    if (p.locked) return DriveFit.LOCKED;
    foreach (var fs in BACKUP_READY_FS) if (p.fs_type == fs) return DriveFit.READY;
    return DriveFit.ERASE;
}

/// What the drive list says under a drive.
public string drive_fit_text (DriveFit fit, string fs_type) {
    switch (fit) {
    case DriveFit.READY: return "Ready to use. What's on it stays.";
    case DriveFit.LOCKED: return "Encrypted. Type its password to use it.";
    case DriveFit.ERASE:
        return fs_type == "" ? "Needs to be erased and formatted first."
                             : "Needs to be erased first: %s can't keep Linux files' permissions.".printf (fs_name (fs_type));
    default: return "This computer runs from it.";
    }
}

public string fs_name (string fs) {
    switch (fs) {
    case "vfat": return "FAT";
    case "exfat": return "exFAT";
    case "ntfs": return "NTFS";
    default: return fs;
    }
}

/// A drive's name as Backup says it: its label, else the drive's own.
public string backup_drive_name (Disk d, DiskPart p) { return p.label != "" ? p.label : d.name; }

/// How strong a new password is: a line under the fields, and whether it's long enough to use.
public string password_strength (string pw, out bool usable) {
    usable = false;
    if (pw.length == 0) return "";
    var words = 0;
    foreach (var w in pw.split (" ")) if (w.length >= 2) words++;
    int kinds = 0;
    bool lower = false, upper = false, digit = false, other = false;
    for (int i = 0; i < pw.length; i++) {
        char c = pw[i];
        if (c.islower ()) lower = true; else if (c.isupper ()) upper = true; else if (c.isdigit ()) digit = true; else if (c != ' ') other = true;
    }
    kinds = (lower ? 1 : 0) + (upper ? 1 : 0) + (digit ? 1 : 0) + (other ? 1 : 0);
    if (pw.char_count () < 8) return "Too short: use at least 8 characters, or a few words.";
    usable = true;
    if (words >= 4) return "Strong enough: %d words.".printf (words);
    if (pw.char_count () >= 16 || (pw.char_count () >= 12 && kinds >= 3)) return "Strong enough.";
    return "Weak: a thief with time could guess it. Four ordinary words are stronger.";
}

// ───────── words ─────────

/// The person's 24-hour-clock choice, from the shell's settings (Settings → Time).
public bool clock_24h () {
    try {
        var p = new Json.Parser ();
        p.load_from_file (Path.build_filename (config_dir (), "settings.json"));
        var o = p.get_root ().get_object ();
        return o.has_member ("Clock24h") && o.get_boolean_member ("Clock24h");
    } catch (Error e) { return false; }
}

/// A time as a person says it: "today at 2:00 PM", "yesterday at 9:05 AM", "Tuesday at 2:00 PM" (this week),
/// "Tuesday, the 8th of December at 2:00 PM".
public string backup_when (int64 seconds, DateTime now, bool clock24) {
    var t = new DateTime.from_unix_local (seconds);
    var time = t.format (clock24 ? "%H:%M" : "%-l:%M %p");
    var today = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
    var day = new DateTime.local (t.get_year (), t.get_month (), t.get_day_of_month (), 0, 0, 0);
    int64 days = today.difference (day) / TimeSpan.DAY;
    if (days == 0) return "today at " + time;
    if (days == 1) return "yesterday at " + time;
    if (days > 1 && days < 7) return "%s at %s".printf (t.format ("%A"), time);
    return "%s at %s".printf (Panels.long_date (t, t.get_year () != now.get_year ()), time);
}

/// How long ago, roughly: "a few minutes ago", "3 hours ago", "8 days ago".
public string ago_text (int64 seconds, int64 now) {
    int64 s = now - seconds;
    if (s < 10 * 60) return "a few minutes ago";
    if (s < 3600) return "%d minutes ago".printf ((int) (s / 60));
    if (s < 2 * 3600) return "an hour ago";
    if (s < 24 * 3600) return "%d hours ago".printf ((int) (s / 3600));
    if (s < 2 * 24 * 3600) return "a day ago";
    return "%d days ago".printf ((int) (s / (24 * 3600)));
}

/// How long a backup took: "12 seconds", "4 minutes", "1 hour 5 minutes".
public string took_text (int64 seconds) {
    if (seconds < 60) return "%d %s".printf ((int) seconds, seconds == 1 ? "second" : "seconds");
    int64 m = (seconds + 30) / 60;
    if (m < 60) return "%d %s".printf ((int) m, m == 1 ? "minute" : "minutes");
    int64 h = m / 60;
    m %= 60;
    var t = "%d %s".printf ((int) h, h == 1 ? "hour" : "hours");
    return m == 0 ? t : t + " %d %s".printf ((int) m, m == 1 ? "minute" : "minutes");
}

/// Where things stand, for the top of Backup's window.
public enum BackupState { NOT_CHOSEN, RUNNING, BACKED_UP, WAITING, NEEDS_DRIVE, LOCKED, FAILED, WARNING }

/// The headline for a state: "Your files are backed up", "Plug in Red drive to back up".
public string backup_headline (BackupState state, string drive) {
    switch (state) {
    case BackupState.NOT_CHOSEN: return "Back up your files";
    case BackupState.RUNNING: return "Backing up to “%s”…".printf (drive);
    case BackupState.BACKED_UP: return "Your files are backed up";
    case BackupState.WAITING: return "“%s” is ready for the next backup".printf (drive);
    case BackupState.LOCKED: return "“%s” is locked".printf (drive);
    case BackupState.WARNING: return "Check the last backup";
    case BackupState.FAILED: return "The last backup didn't finish";
    default: return "Plug in “%s” to back up".printf (drive);
    }
}

/// The state from what's known: the drive (plugged in, locked), a backup running, and the history.
public BackupState backup_state (BackupSettings s, BackupRecord? last, BackupRecord? last_good, bool plugged, bool locked,
                                 bool running, int64 now) {
    if (!s.chosen) return BackupState.NOT_CHOSEN;
    if (running) return BackupState.RUNNING;
    if (plugged && locked) return BackupState.LOCKED;
    if (last != null && !last.clean) return last.ok ? BackupState.WARNING : BackupState.FAILED;
    // unplugged soon after a backup is the usual thing with a laptop: no cause for alarm until a day has gone by
    if (!plugged) return last_good != null && now - last_good.finished < 24 * 3600 ? BackupState.BACKED_UP : BackupState.NEEDS_DRIVE;
    if (last_good != null && now - last_good.finished < 2 * 3600) return BackupState.BACKED_UP;
    return BackupState.WAITING;
}

}

namespace Utility {

// ───────── getting files back ─────────

/// What happens to one file put back.
public enum RestoreAction {
    /// it isn't on the computer now: it goes back where it was
    PUT_BACK,
    /// the one on the computer is the same: nothing to do
    SAME,
    /// the one on the computer is different: the backup's goes beside it, "name (from 11 December)"; nothing is
    /// ever overwritten
    BESIDE
}

public RestoreAction restore_action (bool there_now, bool same) {
    if (!there_now) return RestoreAction.PUT_BACK;
    return same ? RestoreAction.SAME : RestoreAction.BESIDE;
}

/// The name for a backup's copy put beside the current one: "speech (from 11 December).odt",
/// "Drafts (from 11 December)", ".bashrc (from 11 December)"; a year when it isn't this year's. `n` > 1 when that
/// name is taken too: "speech (from 11 December, 2).odt".
public string restore_beside_name (string name, DateTime when, DateTime now, int n = 1) {
    var date = when.get_year () == now.get_year () ? when.format ("%-d %B") : when.format ("%-d %B %Y");
    var tag = n > 1 ? " (from %s, %d)".printf (date, n) : " (from %s)".printf (date);
    int dot = name.last_index_of_char ('.');
    // a dot at the start (.bashrc) or none: no extension; a folder's name is passed with is_dir and keeps its dots
    if (dot <= 0) return name + tag;
    return name.substring (0, dot) + tag + name.substring (dot);
}

/// What a restore did, in words: "Put back 12 files." "2 are beside the ones on this computer now, with “(from 11
/// December)” in their names." "3 were already as they were."
public string restored_text (int put, int beside, int same, int failed, DateTime when, DateTime now) {
    string[] parts = {};
    if (put > 0) parts += "Put back %d %s.".printf (put, put == 1 ? "file" : "files");
    if (beside > 0) {
        var date = when.get_year () == now.get_year () ? when.format ("%-d %B") : when.format ("%-d %B %Y");
        parts += "%d %s beside the %s on this computer now, with “(from %s)” in %s.".printf (
            beside, beside == 1 ? "is" : "are", beside == 1 ? "one" : "ones", date, beside == 1 ? "its name" : "their names");
    }
    if (same > 0) parts += "%d %s already as %s.".printf (same, same == 1 ? "was" : "were", same == 1 ? "it was" : "they were");
    if (failed > 0) parts += "%d couldn't be copied.".printf (failed);
    if (parts.length == 0) return "Nothing to put back.";
    return string.joinv (" ", parts);
}

/// The whole home folder back from a backup (after a reinstall): the backup's files over those with the same names,
/// and nothing else touched; the list of apps stays on the drive.
public string[] restore_all_args (string backup, string home) {
    return { "rsync", "--archive", "--hard-links", "--info=progress2", "--no-inc-recursive",
             "--exclude=/" + BACKUP_APPS,
             backup.has_suffix ("/") ? backup : backup + "/", home.has_suffix ("/") ? home : home + "/" };
}

/// One computer's and person's backups on a drive, as found there.
public class BackupSet : Object {
    /// "HOSTNAME - USER"
    public string owner = "";
    public string folder = "";
    /// the backups' folder names, oldest first
    public string[] names = {};
    public string drive = "";

    public string? newest { get { return names.length > 0 ? names[names.length - 1] : null; } }
    public string newest_path { owned get { return Path.build_filename (folder, newest ?? ""); } }
}

/// The sets of backups on a drive open at `root`, the newest first.
public GenericArray<BackupSet> backup_sets (string root, string drive_name) {
    var sets = new GenericArray<BackupSet> ();
    var top = Path.build_filename (root, BACKUP_TOP);
    foreach (var owner in list_names (top)) {
        var s = new BackupSet ();
        s.owner = owner;
        s.folder = Path.build_filename (top, owner);
        s.names = backup_names (list_names (s.folder));
        s.drive = drive_name;
        if (s.names.length > 0) sets.add (s);
    }
    sets.sort ((a, b) => strcmp (b.newest, a.newest));
    return sets;
}

/// The apps to install again: listed in the backup, offered by the repositories (`pacman -Slq`), and not installed
/// yet (`pacman -Qq`). Each argument is one name a line.
public string[] apps_to_reinstall (string listed, string available, string installed) {
    var can = new HashTable<string, bool> (str_hash, str_equal);
    foreach (var n in available.split ("\n")) if (n.strip () != "") can[n.strip ()] = true;
    var have = new HashTable<string, bool> (str_hash, str_equal);
    foreach (var n in installed.split ("\n")) if (n.strip () != "") have[n.strip ()] = true;
    string[] want = {};
    var seen = new HashTable<string, bool> (str_hash, str_equal);
    foreach (var raw in listed.split ("\n")) {
        var n = raw.strip ();
        if (n == "" || seen.contains (n) || have.contains (n) || !can.contains (n)) continue;
        seen[n] = true;
        want += n;
    }
    return want;
}

/// A day as the timeline heads it: "Today", "Yesterday", "Tuesday" (this week), "Tuesday, the 8th of December".
public string backup_day (DateTime t, DateTime now) {
    var today = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
    var day = new DateTime.local (t.get_year (), t.get_month (), t.get_day_of_month (), 0, 0, 0);
    int64 days = today.difference (day) / TimeSpan.DAY;
    if (days == 0) return "Today";
    if (days == 1) return "Yesterday";
    if (days > 1 && days < 7) return t.format ("%A");
    return Panels.long_date (t, t.get_year () != now.get_year ());
}

/// A time of day, as the person's clock shows it.
public string clock_text (DateTime t, bool clock24) { return t.format (clock24 ? "%H:%M" : "%-l:%M %p"); }

}
