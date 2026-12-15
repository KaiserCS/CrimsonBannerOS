// SPDX-License-Identifier: GPL-3.0-or-later
// Making a backup (BACKUP-PLAN.md, "How"): the home folder into a dated folder on the drive with rsync, each unchanged
// file a hard link to the previous backup's; then a sample read back and compared, and old backups thinned out. And
// what runs it without the window: `crimson-backup run` (the hourly timer's command, and "Back up now"), and
// `crimson-backup watch` (from sign-in: a backup as soon as the drive is plugged in, when one is due). A backup in
// progress says how far it's got in a small file in the runtime folder, which the window follows.
namespace Utility {

// ───────── one backup running at a time ─────────

/// The running backup's progress: { "pid", "percent", "text", "drive" }, in $XDG_RUNTIME_DIR.
public string backup_status_path () { return Path.build_filename (Environment.get_user_runtime_dir (), "crimson-backup.json"); }

/// What the running backup says (null when none is running: no file, or its program has gone).
public Json.Object? backup_running () {
    try {
        var p = new Json.Parser ();
        p.load_from_file (backup_status_path ());
        var o = p.get_root ().get_object ();
        var pid = (int) o.get_int_member_with_default ("pid", 0);
        if (pid > 0 && Posix.kill (pid, 0) == 0) return o;
    } catch (Error e) { }
    return null;
}

private void write_status (int percent, string text, string drive) {
    var b = new Json.Builder ();
    b.begin_object ();
    b.set_member_name ("pid"); b.add_int_value (Posix.getpid ());
    b.set_member_name ("percent"); b.add_int_value (percent);
    b.set_member_name ("text"); b.add_string_value (text);
    b.set_member_name ("drive"); b.add_string_value (drive);
    b.end_object ();
    var g = new Json.Generator ();
    g.root = b.get_root ();
    try {
        // written beside and renamed, so the window never reads half of it
        var tmp = backup_status_path () + ".new";
        FileUtils.set_contents (tmp, g.to_data (null));
        if (FileUtils.rename (tmp, backup_status_path ()) != 0) FileUtils.unlink (tmp);
    } catch (Error e) { }
}

// ───────── the backup ─────────

public errordomain BackupError { NOT_WRITABLE, FAILED }

/// One backup of `home` onto a drive open at `drive_root`.
public class BackupRun : Object {
    public string home;
    public string drive_root;
    public string drive_name;
    public BackupSettings settings;
    public string host = Environment.get_host_name ();
    public string user = Environment.get_user_name ();
    /// Write the list of installed apps (pacman's) beside the files: off in the tests.
    public bool list_apps = true;
    /// Say how far it's got in the runtime folder: off in the tests.
    public bool report = true;
    public Cancellable cancellable = new Cancellable ();

    public signal void progress (int percent, string text);

    public BackupRun (string home, string drive_root, string drive_name, BackupSettings settings) {
        this.home = home;
        this.drive_root = drive_root;
        this.drive_name = drive_name;
        this.settings = settings;
    }

    /// This computer's folder of backups on the drive.
    public string folder { owned get { return Path.build_filename (drive_root, BACKUP_TOP, backup_owner (host, user)); } }

    private void say (int percent, string text) {
        progress (percent, text);
        if (report) write_status (percent, text, drive_name);
    }

    /// Makes the backup; its record for the history (ok or not). Throws only NOT_WRITABLE, which the window can fix
    /// (the drive's top folder belongs to root).
    public async BackupRecord run () throws BackupError {
        var r = new BackupRecord ();
        r.started = new DateTime.now_local ().to_unix ();
        r.drive = drive_name;
        say (0, "Getting ready…");
        try {
            var top = File.new_for_path (Path.build_filename (drive_root, BACKUP_TOP));
            if (!top.query_exists ()) top.make_directory ();
            var mine = File.new_for_path (folder);
            if (!mine.query_exists ()) mine.make_directory ();
        } catch (Error e) {
            if (e is IOError.PERMISSION_DENIED) throw new BackupError.NOT_WRITABLE ("Backup can't write to “%s”.".printf (drive_name));
            return failed (r, "Couldn't make the backups' folder on “%s”: %s".printf (drive_name, e.message));
        }

        // a half-made backup from before (the drive was unplugged, the computer was turned off) goes
        var names = list_names (folder);
        foreach (var n in names) if (n.has_suffix (BACKUP_PARTIAL)) yield delete_tree (Path.build_filename (folder, n));
        names = backup_names (list_names (folder));

        // room first: when the drive is 90% full, the oldest go
        yield make_room ();
        names = backup_names (list_names (folder));

        var stamp = backup_stamp (new DateTime.from_unix_local (r.started));
        if (stamp in names) {
            // one was made this minute: that's this hour's
            r.ok = true;
            r.folder = stamp;
            r.finished = new DateTime.now_local ().to_unix ();
            return r;
        }
        string? previous = names.length > 0 ? Path.build_filename (folder, names[names.length - 1]) : null;
        var partial = Path.build_filename (folder, stamp + BACKUP_PARTIAL);
        var args = rsync_args (home, partial, previous, backup_excludes (home, settings.include_downloads, settings.leave_out));
        say (0, previous == null ? "Copying your files for the first time… this one takes longest." : "Copying what changed…");
        int code = yield run_rsync (args);
        if (cancellable.is_cancelled ()) {
            yield delete_tree (partial);
            return failed (r, "The backup was stopped.");
        }
        if (!rsync_worked (code)) {
            yield delete_tree (partial);
            return failed (r, rsync_error (code));
        }
        if (code == 23) r.message = "Some files couldn't be read, and weren't backed up.";
        if (list_apps) save_app_list (partial);
        if (FileUtils.rename (partial, Path.build_filename (folder, stamp)) != 0)
            return failed (r, "Couldn't finish the backup: %s".printf (strerror (errno)));
        r.folder = stamp;

        say (100, "Checking the backup…");
        int mismatched;
        r.checked = yield check (Path.build_filename (folder, stamp), r.started, out mismatched);
        r.mismatched = mismatched;

        say (100, "Tidying up old backups…");
        foreach (var n in backups_to_thin (list_names (folder), new DateTime.now_local ()))
            yield delete_tree (Path.build_filename (folder, n));
        r.ok = true;
        r.finished = new DateTime.now_local ().to_unix ();
        return r;
    }

    private BackupRecord failed (BackupRecord r, string message) {
        r.ok = false;
        r.message = message;
        r.finished = new DateTime.now_local ().to_unix ();
        return r;
    }

    private async void make_room () {
        while (true) {
            uint64 free, size;
            if (!space (drive_root, out free, out size) || !drive_full (free, size)) return;
            var oldest = oldest_removable (list_names (folder));
            if (oldest == null) return;
            say (0, "“%s” is nearly full: removing the oldest backup…".printf (drive_name));
            yield delete_tree (Path.build_filename (folder, oldest));
        }
    }

    private async int run_rsync (string[] args) {
        try {
            var p = new Subprocess.newv (args, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            cancellable.cancelled.connect (() => p.send_signal (Posix.Signal.TERM));
            var lines = new DataInputStream (p.get_stdout_pipe ());
            int last = -1;
            while (true) {
                size_t len;
                // progress2 rewrites its line with carriage returns
                var line = yield lines.read_upto_async ("\r\n", 2, Priority.DEFAULT, null, out len);
                if (line == null) break;
                int pc = rsync_percent (line);
                if (pc >= 0 && pc != last) { last = pc; say (pc, "Backing up… %d%%".printf (pc)); }
                // the line's end (an error here is the end of the output)
                try { lines.read_byte (); } catch (Error e) { break; }
            }
            yield p.wait_async ();
            return p.get_if_exited () ? p.get_exit_status () : 20;
        } catch (Error e) {
            return e is SpawnError.NOENT || e.message.contains ("No such file") ? 127 : 1;
        }
    }

    /// The list of explicitly installed apps, for after a reinstall.
    private void save_app_list (string into) {
        if (Environment.find_program_in_path ("pacman") == null) return;
        try {
            string outs;
            int status;
            Process.spawn_command_line_sync ("pacman -Qqe", out outs, null, out status);
            var target = Path.build_filename (into, BACKUP_APPS);
            if (status == 0 && !FileUtils.test (target, FileTest.EXISTS)) FileUtils.set_contents (target, outs);
        } catch (Error e) { }
    }

    /// Reads back up to BACKUP_CHECKS files chosen at random and compares them with the home folder's; files changed
    /// since the backup began are passed over. How many were compared.
    private async int check (string backup, int64 started, out int mismatched) {
        mismatched = 0;
        var sample = new GenericArray<string> ();
        seen_files = 0;
        yield sample_files (backup, "", sample);
        int checked = 0;
        foreach (var rel in sample.data) {
            var mine = Path.build_filename (home, rel);
            Posix.Stat st;
            if (Posix.lstat (mine, out st) != 0 || (int64) st.st_mtime >= started) continue;
            checked++;
            if (!(yield same_contents (mine, Path.build_filename (backup, rel)))) mismatched++;
        }
        return checked;
    }

    private int seen_files;

    /// Reservoir sampling: each regular file has the same chance of being among the BACKUP_CHECKS kept.
    private async void sample_files (string root, string rel, GenericArray<string> sample) {
        try {
            var dir = File.new_for_path (Path.build_filename (root, rel));
            var e = yield dir.enumerate_children_async ("standard::name,standard::type", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.LOW);
            while (true) {
                var infos = yield e.next_files_async (200, Priority.LOW);
                if (infos == null) break;
                foreach (var i in infos) {
                    var r = rel == "" ? i.get_name () : Path.build_filename (rel, i.get_name ());
                    if (i.get_file_type () == FileType.DIRECTORY) yield sample_files (root, r, sample);
                    else if (i.get_file_type () == FileType.REGULAR && r != BACKUP_APPS) {
                        seen_files++;
                        if (sample.length < BACKUP_CHECKS) sample.add (r);
                        else {
                            int k = Random.int_range (0, seen_files);
                            if (k < BACKUP_CHECKS) sample[k] = r;
                        }
                    }
                }
            }
        } catch (Error e) { }
    }
}

/// Two files hold the same bytes.
public async bool same_contents (string a, string b) {
    try {
        var x = yield File.new_for_path (a).read_async ();
        var y = yield File.new_for_path (b).read_async ();
        var bx = new uint8[65536];
        var by = new uint8[65536];
        while (true) {
            size_t nx, ny;
            yield x.read_all_async (bx, Priority.LOW, null, out nx);
            yield y.read_all_async (by, Priority.LOW, null, out ny);
            if (nx != ny || Posix.memcmp (bx, by, nx) != 0) return false;
            if (nx < bx.length) return true;
        }
    } catch (Error e) { return false; }
}

/// A folder's names (none when it can't be read).
public string[] list_names (string folder) {
    string[] names = {};
    try {
        var d = Dir.open (folder);
        string? n;
        while ((n = d.read_name ()) != null) names += n;
    } catch (FileError e) { }
    return names;
}

/// Free room and size of the file system holding `path`.
public bool space (string path, out uint64 free, out uint64 size) {
    free = 0; size = 0;
    try {
        var fi = File.new_for_path (path).query_filesystem_info ("filesystem::free,filesystem::size");
        free = fi.get_attribute_uint64 ("filesystem::free");
        size = fi.get_attribute_uint64 ("filesystem::size");
        return size > 0;
    } catch (Error e) { return false; }
}

/// Deletes a backup: its folders made writable first, as rsync keeps a read-only folder read-only.
public async void delete_tree (string path) {
    Posix.Stat st;
    if (Posix.lstat (path, out st) != 0) return;
    if (Posix.S_ISDIR (st.st_mode)) {
        Posix.chmod (path, (st.st_mode & 07777) | Posix.S_IRWXU);
        foreach (var n in list_names (path)) yield delete_tree (Path.build_filename (path, n));
        DirUtils.remove (path);
        // a large backup takes a while to delete: let the window breathe
        Idle.add (delete_tree.callback, Priority.LOW);
        yield;
    } else FileUtils.unlink (path);
}

// ───────── the drive ─────────

/// The chosen drive among UDisks2's, if it's plugged in.
public DiskPart? find_backup_part (GenericArray<Disk> disks, BackupSettings s, out Disk? disk) {
    disk = null;
    foreach (var d in disks) foreach (var p in d.parts) if (s.is_drive (p)) { disk = d; return p; }
    return null;
}

/// Where the drive is open, opening it if it isn't (it must be unlocked already).
public async string open_backup_part (DiskPart p) throws Error {
    if (p.mount_point != null) return p.mount_point;
    return yield mount (p);
}

/// A notification from the background (no window): through the desktop's notification server.
public void backup_notify (string title, string body, bool urgent = false) {
    try {
        var bus = Bus.get_sync (BusType.SESSION);
        var hints = new VariantBuilder (new VariantType ("a{sv}"));
        hints.add ("{sv}", "desktop-entry", new Variant.string ("crimson-backup"));
        hints.add ("{sv}", "urgency", new Variant.byte (urgent ? 2 : 1));
        bus.call_sync ("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify",
                       new Variant ("(susssasa{sv}i)", "Backup", 0, "crimson-backup", title, body, new string[0], hints, -1),
                       null, DBusCallFlags.NONE, 5000);
    } catch (Error e) { message ("couldn't notify: %s", e.message); }
}

// ───────── crimson-backup run, crimson-backup watch ─────────

/// The backup this program is making (for SIGTERM: Backup's Stop, or the session ending).
private BackupRun? active_run;

/// One backup to the chosen drive, if it's plugged in (and, with `if_due`, if one is due); notifications only when
/// the person is needed. The exit code: 0 when there was nothing to do or it worked.
public async int backup_now (bool if_due) {
    var s = BackupSettings.load ();
    if (!s.chosen) { message ("no drive chosen for backups"); return 0; }
    if (if_due && !s.hourly) return 0;
    var history = BackupHistory.load ();
    var good = history.last_good;
    int64 now = new DateTime.now_local ().to_unix ();
    if (if_due && !backup_due (good != null ? good.finished : 0, now)) return 0;
    if (backup_running () != null) { message ("a backup is already running"); return 0; }
    write_status (0, "Looking for “%s”…".printf (s.drive_name), s.drive_name);

    GenericArray<Disk> disks;
    try { disks = yield list_disks (); }
    catch (Error e) { FileUtils.unlink (backup_status_path ()); message ("UDisks2: %s", e.message); return 1; }
    Disk? d;
    var p = find_backup_part (disks, s, out d);
    if (p == null) {
        FileUtils.unlink (backup_status_path ());
        if (backup_reminder_due (good != null ? good.finished : 0, s.reminded, now)) {
            backup_notify ("Plug in “%s” to back up".printf (s.drive_name),
                           "The last backup was %s.".printf (ago_text (good.finished, now)));
            s.reminded = now;
            try { s.save (); } catch (Error e) { }
        }
        return 0;
    }
    if (p.locked) {
        FileUtils.unlink (backup_status_path ());
        backup_notify ("Unlock “%s” to back up".printf (s.drive_name), "Open Backup and type the drive's password.");
        return 0;
    }
    string root;
    try { root = yield open_backup_part (p); }
    catch (Error e) {
        FileUtils.unlink (backup_status_path ());
        backup_notify ("The backup failed", "Couldn't open “%s”: %s".printf (s.drive_name, e.message), true);
        return 1;
    }
    var run = new BackupRun (Environment.get_home_dir (), root, s.drive_name, s);
    active_run = run;
    BackupRecord r;
    try { r = yield run.run (); }
    catch (BackupError e) {
        r = new BackupRecord ();
        r.started = r.finished = now;
        r.drive = s.drive_name;
        r.message = e.message + " Open Backup to fix it.";
    }
    active_run = null;
    FileUtils.unlink (backup_status_path ());
    history = BackupHistory.load ();         // the window may have written to it meanwhile
    history.add (r);
    try { history.save (); } catch (Error e) { warning ("history: %s", e.message); }
    if (!r.ok && run.cancellable.is_cancelled ()) return 0;      // stopped on purpose: nothing to tell
    if (!r.ok) {
        uint64 free, size;
        if (space (root, out free, out size) && drive_full (free, size))
            backup_notify ("“%s” is full".printf (s.drive_name), "Use a bigger drive, or leave out large folders (Backup → Change…).", true);
        else backup_notify ("The backup failed", r.message, true);
        return 1;
    }
    if (r.mismatched > 0) backup_notify ("A backup didn't check out", r.check_text (), true);
    return 0;
}

/// From sign-in: listens to UDisks2, and makes a backup as soon as the chosen drive is plugged in (when one is due).
public void backup_watch (MainLoop loop) {
    uint soon = 0;
    try {
        var bus = Bus.get_sync (BusType.SYSTEM);
        bus.signal_subscribe (UDISKS, "org.freedesktop.DBus.ObjectManager", "InterfacesAdded", null, null, DBusSignalFlags.NONE,
            (c, sender, obj, ifn, sig, args) => {
                if (soon != 0) GLib.Source.remove (soon);
                // UDisks2 says several things for one drive: wait until it's settled (and the shell has opened it)
                soon = Timeout.add_seconds (8, () => { soon = 0; backup_now.begin (true); return GLib.Source.REMOVE; });
            });
    } catch (Error e) { warning ("UDisks2: %s", e.message); loop.quit (); }
}

/// `crimson-backup run [--if-due]`, `crimson-backup watch`; -1 when the arguments are the window's.
public int backup_command (string[] args) {
    if (args.length < 2 || (args[1] != "run" && args[1] != "watch")) return -1;
    var loop = new MainLoop ();
    int code = 0;
    // stopped (Backup's Stop, the session ending): rsync is stopped and the half-made backup removed before leaving
    Unix.signal_add (Posix.Signal.TERM, () => {
        if (active_run != null) active_run.cancellable.cancel (); else loop.quit ();
        return GLib.Source.CONTINUE;
    });
    if (args[1] == "run") {
        bool due = args.length > 2 && args[2] == "--if-due";
        backup_now.begin (due, (o, r) => { code = backup_now.end (r); loop.quit (); });
    } else backup_watch (loop);
    loop.run ();
    return code;
}

}
