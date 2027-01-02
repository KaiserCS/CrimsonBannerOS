// SPDX-License-Identifier: GPL-3.0-or-later
// Shared local storage. Applications own the document format and any recovery UI.
namespace Crimson.Core {

// Linux directory locks survive atomic replacement of the record inside.
// The kernel releases them even when the application is killed.
[CCode (cname = "flock", cheader_filename = "sys/file.h")]
private extern int lock_directory (int fd, int flags);
[CCode (cname = "LOCK_EX", cheader_filename = "sys/file.h")]
private extern const int EXCLUSIVE;
[CCode (cname = "LOCK_NB", cheader_filename = "sys/file.h")]
private extern const int NONBLOCKING;

internal FileStream directory_lease (string directory) throws Error {
    var lease = FileStream.open (directory, "re");
    if (lease == null || lock_directory (lease.fileno (), EXCLUSIVE | NONBLOCKING) != 0)
        throw new IOError.BUSY ("The folder is busy. Try again.");
    return (owned) lease;
}

/// Reject a truncated view of a file before parsing it or verifying a signature.
public string read_text (string path) throws Error {
    string text;
    size_t bytes;
    FileUtils.get_contents (path, out text, out bytes);
    if (bytes != text.length || !text.validate ())
        throw new IOError.INVALID_DATA ("Choose a UTF-8 text file without embedded zero bytes.");
    return text;
}

/// Public-facing documents retain the application's existing GIO replacement
/// semantics, including permissions on shared documents.
public void replace_text (string path, string text) throws Error {
    if (!text.validate ()) throw new IOError.INVALID_DATA ("Cannot save invalid UTF-8 text.");
    File.new_for_path (path).replace_contents (text.data, null, false, FileCreateFlags.NONE, null);
}

/// Save a private UTF-8 record. The final rename replaces a symlink, never its target.
public void save_private (string path, string text) throws Error {
    replace_private (path, text, null);
}

/// Give the staged file the access the document already has. A group that cannot
/// be kept gets no more than everyone else, so access never widens.
private void keep_access (string tmp, FileInfo old) throws Error {
    var file = File.new_for_path (tmp);
    uint32 mode = old.get_attribute_uint32 (FileAttribute.UNIX_MODE) & 0777;
    uint32 gid = old.get_attribute_uint32 (FileAttribute.UNIX_GID);
    var staged = file.query_info (FileAttribute.UNIX_GID, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
    if (staged.get_attribute_uint32 (FileAttribute.UNIX_GID) != gid) {
        try { file.set_attribute_uint32 (FileAttribute.UNIX_GID, gid, FileQueryInfoFlags.NOFOLLOW_SYMLINKS); }
        catch (Error e) { mode &= 0707 | ((mode & 07) << 3); }
    }
    if (FileUtils.chmod (tmp, (int) mode) != 0) {
        int code = errno;
        throw new Error (FileError.quark (), FileUtils.error_from_errno (code), "%s", strerror (code));
    }
}

private void replace_private (string path, string text, WorkingFile? working) throws Error {
    if (!text.validate ()) throw new IOError.INVALID_DATA ("Cannot save invalid UTF-8 text.");
    var dir = Path.get_dirname (path);
    if (working != null && working.tracks (path) && !FileUtils.test (dir, FileTest.IS_DIR))
        throw new DocumentError.CHANGED ("The original folder is unavailable.");
    if (DirUtils.create_with_parents (dir, 0700) != 0) {
        int code = errno;
        throw new Error (FileError.quark (), FileUtils.error_from_errno (code), "%s", strerror (code));
    }

    // GLib can inherit the old file's wider permissions. Stage under a fresh
    // name in this directory so the replacement has its own private mode.
    // A new shared document gets the person's usual permissions instead.
    bool shared = working != null && working.shared;
    FileInfo? old = null;
    if (shared) {
        try { old = File.new_for_path (path).query_info ("unix::mode,unix::gid", FileQueryInfoFlags.NOFOLLOW_SYMLINKS); }
        catch (IOError.NOT_FOUND e) {}
    }
    var tmp = Path.build_filename (dir, ".crimson-" + Uuid.string_random ());
    FileUtils.set_contents_full (tmp, text, text.length,
        FileSetContentsFlags.CONSISTENT | FileSetContentsFlags.DURABLE, shared && old == null ? 0666 : 0600);
    try {
        if (old != null) keep_access (tmp, old);
        // Cooperating writers hold the same lock across the last check and rename.
        FileStream? lease = null;
        if (working != null) {
            lease = directory_lease (dir);
            working.check (path);
        }
        if (FileUtils.rename (tmp, path) != 0) {
            int code = errno;
            throw new Error (FileError.quark (), FileUtils.error_from_errno (code), "%s", strerror (code));
        }
    } catch (Error e) {
        FileUtils.unlink (tmp);
        throw e;
    }
}

/// A model remembers the exact bytes it opened, before parsing or migration.
/// An untracked destination is always a new file, never permission to overwrite.
public class WorkingFile : Object {
    private string? location;
    private string? digest;
    internal uint64 revision { get; private set; }

    /// An ordinary document other people may open, not a private record: a save
    /// keeps the file's permissions, and a new file follows the umask.
    public bool shared { get; set; }

    public WorkingFile () {}

    public WorkingFile.loaded (string path, string text) {
        remember (path, text);
    }

    internal void remember (string path, string text) {
        revision++;
        location = path;
        digest = Checksum.compute_for_string (ChecksumType.SHA256, text);
    }

    public WorkingFile copy () {
        var other = new WorkingFile ();
        other.location = location;
        other.digest = digest;
        other.shared = shared;
        return other;
    }

    internal bool tracks (string path) { return location == path; }

    public static string? disk_hash (string path) throws Error {
        try {
            uint8[] bytes;
            FileUtils.get_data (path, out bytes);
            return Checksum.compute_for_data (ChecksumType.SHA256, bytes);
        } catch (FileError.NOENT e) { return null; }
    }

    private bool existing_target (string path) throws Error {
        FileInfo info;
        try {
            info = File.new_for_path (path).query_info ("standard::type,access::can-write,unix::mode",
                FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        } catch (IOError.NOT_FOUND e) {
            if (!tracks (path)) return false;
            throw new DocumentError.CHANGED ("The original file is missing. Save a copy.");
        }
        if (info.get_file_type () == FileType.DIRECTORY)
            throw new FileError.ISDIR ("The file location is a folder.");
        if (!tracks (path) || info.get_file_type () != FileType.REGULAR)
            throw new DocumentError.CHANGED ("The file changed outside this window. Save a copy and compare the two files.");
        if ((info.has_attribute (FileAttribute.ACCESS_CAN_WRITE) && !info.get_attribute_boolean (FileAttribute.ACCESS_CAN_WRITE)) ||
            (info.has_attribute (FileAttribute.UNIX_MODE) && (info.get_attribute_uint32 (FileAttribute.UNIX_MODE) & 0222) == 0))
            throw new IOError.PERMISSION_DENIED ("The file is read-only. Save a copy.");
        return true;
    }

    internal void check (string path) throws Error {
        if (existing_target (path) && disk_hash (path) != digest)
            throw new DocumentError.CHANGED ("The file changed outside this window. Save a copy or review the changes.");
    }

    public Replacement review (string path, string local) throws Error {
        if (!tracks (path) || !existing_target (path))
            throw new DocumentError.CHANGED ("Only an open working file can be replaced.");
        var disk = read_text (path);
        if (Checksum.compute_for_string (ChecksumType.SHA256, disk) == digest)
            throw new IOError.BUSY ("The original file is back. Retry the save.");
        return new Replacement (this, path, disk, local);
    }

    public void save (string path, string text, Recovery? recovery = null) throws Error {
        if (recovery != null) recovery.prepare (path, text);
        replace_private (path, text, this);
        remember (path, text);
        if (recovery != null) recovery.finished ();
    }

    /// Save As accepted a different existing file. Check the bytes seen before
    /// confirmation, then move this window's baseline only after a successful save.
    public void save_as (string path, string text, WorkingFile confirmed) throws Error {
        if (!confirmed.tracks (path) || (tracks (path) && digest != confirmed.digest))
            throw new DocumentError.CHANGED ("The destination is not the reviewed file.");
        var target = confirmed.copy ();
        target.shared = shared;
        target.save (path, text);
        remember (path, text);
    }

    public string save_copy (string folder, string suffix, string text) throws Error {
        if (suffix.contains ("/")) throw new IOError.INVALID_ARGUMENT ("Invalid file suffix.");
        var stamp = new DateTime.now_local ().format ("%Y-%m-%d %H%M%S");
        var path = Path.build_filename (folder, "Copy " + stamp + " " + Uuid.string_random ().substring (0, 8) + suffix);
        save (path, text);
        return path;
    }
}

/// One decision about two exact versions. Opening a review never changes the
/// ordinary save baseline. The caller validates the document format before asking.
public class Replacement : Object {
    public string disk { get; private set; }
    public string local { get; private set; }
    public string backup { get; private set; }
    private WorkingFile owner;
    private uint64 revision;
    private string path;
    private bool consumed;

    internal Replacement (WorkingFile owner, string path, string disk, string local) {
        this.owner = owner;
        revision = owner.revision;
        this.path = path;
        this.disk = disk;
        this.local = local;
        var stamp = new DateTime.now_local ().format ("%Y-%m-%d %H%M%S");
        backup = Path.build_filename (Path.get_dirname (path), "Before replacement " + stamp + " " +
            Uuid.string_random ().substring (0, 8) + ".bak");
    }

    public void confirm (WorkingFile current, string destination, string edits, Recovery? recovery = null) throws Error {
        if (consumed) throw new DocumentError.CHANGED ("Review the file again.");
        consumed = true;
        if (current != owner || current.revision != revision || destination != path || edits != local)
            throw new DocumentError.CHANGED ("The document changed during review.");
        var reviewed = new WorkingFile.loaded (path, disk);
        reviewed.check (path);
        // A failed backup must leave both the working file and recovery copy alone.
        new WorkingFile ().save (backup, disk);
        // Recheck the reviewed bytes under the save lock after writing the backup.
        reviewed.save (path, local, recovery);
        owner.remember (path, local);
    }
}

/// One text file per preference, below the application's existing XDG config directory.
/// Preferences are optional. A failed preference write must not undo a document save.
public class Preferences : Object {
    private string? directory;

    public Preferences (string application) {
        if (component (application)) directory = Path.build_filename (Environment.get_user_config_dir (), application);
    }

    private bool component (string name) {
        return name != "" && name != "." && name != ".." && !name.contains ("/");
    }

    // Serialise read-modify-write operations across application windows.
    protected FileStream? begin_update () {
        if (directory == null || DirUtils.create_with_parents (directory, 0700) != 0) return null;
        try { return directory_lease (directory); }
        catch (Error e) { return null; }
    }

    public string? read (string key) {
        if (directory == null || !component (key)) return null;
        var path = Path.build_filename (directory, key);
        if (!FileUtils.test (path, FileTest.IS_REGULAR)) return null;
        try { return read_text (path); }
        catch (Error e) { return null; }
    }

    public bool write (string key, string value) {
        if (directory == null || !component (key)) return false;
        try { save_private (Path.build_filename (directory, key), value); }
        catch (Error e) { return false; }
        return true;
    }

    public string? last_document () {
        var path = read ("last");
        if (path == null) return null;
        if (FileUtils.test (path, FileTest.IS_REGULAR)) return path;
        // Earlier readers allowed whitespace around the path.
        var legacy = path.strip ();
        return FileUtils.test (legacy, FileTest.IS_REGULAR) ? legacy : null;
    }

    public virtual bool remember_document (string path) {
        // A command line path may be relative to a different working directory next time.
        if (path == "") return false;
        if (Path.is_absolute (path)) return write ("last", path);
        var absolute = Path.build_filename (Environment.get_current_dir (), path);
        return write ("last", absolute);
    }
}

}
