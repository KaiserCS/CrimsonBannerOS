// SPDX-License-Identifier: GPL-3.0-or-later
// Getting files back (BACKUP-PLAN.md, "Getting files back"): chosen files and folders from one backup put back in the
// home folder. A file that isn't there now goes back where it was; one that's the same is left; one that's different
// stays, and the backup's goes beside it ("speech (from 11 December).odt"). Nothing on the computer is overwritten.
// And the whole home folder back after a reinstall, with rsync, and the apps that were installed.
namespace Utility {

public class Restore : Object {
    /// the backup's dated folder
    public string backup;
    public string home;
    public DateTime when;
    public DateTime now = new DateTime.now_local ();
    public Cancellable cancellable = new Cancellable ();

    public int put;
    public int beside;
    public int same;
    public int failed;
    /// the files to look at, counted first, and how many have been
    public int total;
    public int done;
    /// where the first file put back went (to show it in Files afterwards)
    public string? first_place;
    /// inside a folder put beside the computer's own
    private int besides;

    public signal void progress (double fraction, string name);

    public Restore (string backup, string home, DateTime when) {
        this.backup = backup;
        this.home = home;
        this.when = when;
    }

    public string summary () { return restored_text (put, beside, same, failed, when, now); }

    /// Puts back the given paths (relative to the backup and to the home folder).
    public async void run (string[] rels) {
        total = 0;
        foreach (var r in rels) total += yield count (Path.build_filename (backup, r));
        foreach (var r in rels) {
            if (cancellable.is_cancelled ()) return;
            yield put_back (r, Path.build_filename (home, r));
        }
    }

    private async int count (string path) {
        Posix.Stat st;
        if (Posix.lstat (path, out st) != 0) return 0;
        if (!Posix.S_ISDIR (st.st_mode)) return 1;
        int n = 0;
        foreach (var name in list_names (path)) n += yield count (Path.build_filename (path, name));
        return n;
    }

    /// One thing from the backup (`rel`) to `dest`: a folder merged into the one there, file by file; a file by
    /// restore_action.
    private async void put_back (string rel, string dest) {
        var src = Path.build_filename (backup, rel);
        Posix.Stat s, d;
        if (Posix.lstat (src, out s) != 0) { failed++; return; }
        bool there = Posix.lstat (dest, out d) == 0;
        if (Posix.S_ISDIR (s.st_mode)) {
            if (there && !Posix.S_ISDIR (d.st_mode)) {
                // a file where the folder was: the folder goes beside it, whole
                var other = beside_path (dest);
                if (DirUtils.create_with_parents (other, (int) (s.st_mode & 0777) | 0700) != 0) { failed += yield count (src); return; }
                // what's in it is counted as beside the computer's own
                besides++;
                yield merge (rel, other);
                besides--;
                return;
            }
            if (!there && DirUtils.create_with_parents (dest, (int) (s.st_mode & 0777) | 0700) != 0) { failed += yield count (src); return; }
            yield merge (rel, dest);
            if (!there) Posix.chmod (dest, s.st_mode & 07777);
            return;
        }
        bool equal = there && !Posix.S_ISDIR (d.st_mode) && yield same_file (src, s, dest, d);
        switch (restore_action (there, equal)) {
        case RestoreAction.SAME:
            same++;
            break;
        case RestoreAction.PUT_BACK:
            if (!(yield copy (src, dest))) failed++;
            else if (besides > 0) beside++;
            else put++;
            break;
        default:
            // put beside before, by an earlier restore from this backup: that copy is the same
            if (yield already_beside (src, s, dest)) { same++; break; }
            var other = beside_path (dest);
            if (yield copy (src, other)) beside++; else failed++;
            break;
        }
        done++;
        progress (total > 0 ? (double) done / total : 1, Path.get_basename (rel));
    }

    private async void merge (string rel, string dest) {
        foreach (var name in list_names (Path.build_filename (backup, rel))) {
            if (cancellable.is_cancelled ()) return;
            yield put_back (Path.build_filename (rel, name), Path.build_filename (dest, name));
        }
    }

    /// The same file: the same size and either the same time or the same bytes.
    private async bool same_file (string a, Posix.Stat sa, string b, Posix.Stat sb) {
        if (Posix.S_ISLNK (sa.st_mode) || Posix.S_ISLNK (sb.st_mode)) {
            return Posix.S_ISLNK (sa.st_mode) && Posix.S_ISLNK (sb.st_mode) && link_target (a) == link_target (b);
        }
        if (sa.st_size != sb.st_size) return false;
        if (sa.st_mtime == sb.st_mtime) return true;
        return yield same_contents (a, b);
    }

    private static string link_target (string path) {
        try { return FileUtils.read_link (path); } catch (FileError e) { return ""; }
    }

    /// A copy of `src` beside `dest` already, from this backup's date.
    private async bool already_beside (string src, Posix.Stat s, string dest) {
        var dir = Path.get_dirname (dest);
        var name = Path.get_basename (dest);
        for (int n = 1; n < 100; n++) {
            var p = Path.build_filename (dir, restore_beside_name (name, when, now, n));
            Posix.Stat st;
            if (Posix.lstat (p, out st) != 0) return false;
            if (!Posix.S_ISDIR (st.st_mode) && (yield same_file (src, s, p, st))) return true;
        }
        return false;
    }

    /// A free name beside `dest` for the backup's copy.
    private string beside_path (string dest) {
        var dir = Path.get_dirname (dest);
        var name = Path.get_basename (dest);
        for (int n = 1; ; n++) {
            var p = Path.build_filename (dir, restore_beside_name (name, when, now, n));
            Posix.Stat st;
            if (Posix.lstat (p, out st) != 0) return p;
        }
    }

    private async bool copy (string src, string dest) {
        try {
            DirUtils.create_with_parents (Path.get_dirname (dest), 0755);
            yield File.new_for_path (src).copy_async (File.new_for_path (dest),
                FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.ALL_METADATA, Priority.LOW, cancellable, null);
            if (first_place == null) first_place = dest;
            return true;
        } catch (Error e) {
            warning ("restoring %s: %s", src, e.message);
            return false;
        }
    }
}

/// rsync with its progress line read: the exit code (127 when it isn't installed).
public async int rsync_with_progress (string[] args, Cancellable cancellable, owned ProgressFunc said) {
    try {
        var p = new Subprocess.newv (args, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        cancellable.cancelled.connect (() => p.send_signal (Posix.Signal.TERM));
        var lines = new DataInputStream (p.get_stdout_pipe ());
        int last = -1;
        while (true) {
            size_t len;
            var line = yield lines.read_upto_async ("\r\n", 2, Priority.DEFAULT, null, out len);
            if (line == null) break;
            int pc = rsync_percent (line);
            if (pc >= 0 && pc != last) { last = pc; said (pc); }
            try { lines.read_byte (); } catch (Error e) { break; }
        }
        yield p.wait_async ();
        return p.get_if_exited () ? p.get_exit_status () : 20;
    } catch (Error e) {
        return e is SpawnError.NOENT || e.message.contains ("No such file") ? 127 : 1;
    }
}

public delegate void ProgressFunc (int percent);

/// The apps listed in a backup that can be installed again here (empty without pacman).
public string[] reinstallable_apps (string backup) {
    string listed;
    try { FileUtils.get_contents (Path.build_filename (backup, BACKUP_APPS), out listed); }
    catch (Error e) { return {}; }
    if (Environment.find_program_in_path ("pacman") == null) return {};
    try {
        string available, installed;
        int a, b;
        Process.spawn_sync (null, { "pacman", "-Slq" }, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL, null, out available, null, out a);
        Process.spawn_sync (null, { "pacman", "-Qq" }, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL, null, out installed, null, out b);
        if (a != 0 || b != 0) return {};
        return apps_to_reinstall (listed, available, installed);
    } catch (Error e) { return {}; }
}

}
