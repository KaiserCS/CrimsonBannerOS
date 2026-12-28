// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

public class Snapshot : Object {
    private string directory;
    private string record;
    private FileStream? lease;

    internal Snapshot (string directory) throws Error {
        this.directory = directory;
        record = Path.build_filename (directory, "record");
        lease = directory_lease (directory);
    }

    internal void write (string text) throws Error { save_private (record, text); }

    public string read () throws Error {
        if (FileUtils.test (record, FileTest.IS_SYMLINK) || !FileUtils.test (record, FileTest.IS_REGULAR))
            throw new IOError.INVALID_DATA ("The recovery copy is unavailable.");
        return read_text (record);
    }

    public string saved_at () throws Error {
        var info = File.new_for_path (record).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        return info.get_modification_date_time ().to_local ().format ("%x %X");
    }

    public bool discard () {
        if (FileUtils.unlink (record) != 0 && FileUtils.error_from_errno (errno) != FileError.NOENT) return false;
        DirUtils.remove (directory);
        return true;
    }

    /// Publish exactly the bytes the app checked, under a fresh name only.
    public string restore (string folder, string suffix, string checked) throws Error {
        if (suffix.contains ("/") || checked != read ())
            throw new IOError.BUSY ("The recovery copy changed. Review it again.");
        if (DirUtils.create_with_parents (folder, 0700) != 0)
            throw new IOError.FAILED ("Couldn't create the recovery destination.");
        var id = Uuid.string_random ();
        var stamp = new DateTime.now_local ().format ("%Y-%m-%d %H%M%S");
        var path = Path.build_filename (folder, "Recovered " + stamp + " " + id.substring (0, 8) + suffix);
        // A crash while writing must never leave a partial file in the app's
        // recent list. Publish the completed sibling without replacing any file.
        var stage = Path.build_filename (folder, ".crimson-" + id);
        save_private (stage, checked);
        try {
            File.new_for_path (stage).move (File.new_for_path (path), FileCopyFlags.NO_FALLBACK_FOR_MOVE);
        } finally {
            FileUtils.unlink (stage);
        }
        return path;
    }
}

/// One outstanding checkpoint per active document. A failed retry refreshes
/// that checkpoint. Leaving a document releases it for a later recovery.
public class Recovery : Object {
    private string? folder;
    private Snapshot? current;
    private string? destination;
    public bool protected_copy { get; private set; }

    public Recovery (string application) {
        if (application != "" && application != "." && application != ".." && !application.contains ("/"))
            folder = Path.build_filename (Environment.get_user_state_dir (), application, "recovery");
    }

    public GenericArray<Snapshot> pending () {
        var copies = new GenericArray<Snapshot> ();
        if (folder == null) return copies;
        try {
            var dir = Dir.open (folder);
            string? id;
            while ((id = dir.read_name ()) != null) {
                if (!Uuid.string_is_valid (id)) continue;
                var path = Path.build_filename (folder, id);
                if (FileUtils.test (path, FileTest.IS_SYMLINK) || !FileUtils.test (path, FileTest.IS_DIR)) continue;
                if (!FileUtils.test (Path.build_filename (path, "record"), FileTest.EXISTS)) continue;
                try { copies.add (new Snapshot (path)); }
                catch (Error e) { continue; }
            }
        } catch (FileError.NOENT e) {
            // No recovery folder until the first working save.
        } catch (FileError e) { printerr ("Could not check for recovery copies.\n"); }
        return copies;
    }

    public void leave () {
        current = null;
        destination = null;
        protected_copy = false;
    }

    public void finished () {
        if (current != null && !current.discard ()) printerr ("Couldn't remove the completed recovery copy.\n");
        leave ();
    }

    public void checkpoint (string path, string text) throws Error {
        if (folder == null) throw new IOError.INVALID_ARGUMENT ("Invalid recovery directory.");
        if (path != destination) leave ();
        protected_copy = false;
        if (current == null) {
            var dir = Path.build_filename (folder, Uuid.string_random ());
            if (DirUtils.create_with_parents (dir, 0700) != 0)
                throw new IOError.FAILED ("Couldn't create the recovery folder.");
            current = new Snapshot (dir);
            destination = path;
        }
        current.write (text);
        protected_copy = true;
    }

    internal void prepare (string path, string text) {
        // A full or unavailable state partition must not prevent the primary save.
        try { checkpoint (path, text); }
        catch (Error e) { printerr ("Couldn't update the recovery copy.\n"); }
    }
}

}
