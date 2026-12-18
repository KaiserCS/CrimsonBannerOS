// SPDX-License-Identifier: GPL-3.0-or-later
// Unpack reads headers without making a copy of the contents. Only an explicit extraction writes files.
namespace Unpack {

// These are in libarchive but missing from Vala 0.56's bindings.
[CCode (cname = "archive_read_support_format_rar5", cheader_filename = "archive.h")]
private extern Archive.Result enable_rar5 (Archive.Read reader);
[CCode (cname = "archive_read_support_filter_zstd", cheader_filename = "archive.h")]
private extern Archive.Result enable_zstd (Archive.Read reader);
[CCode (cname = "ARCHIVE_FORMAT_RAW", cheader_filename = "archive.h")]
private extern const int RAW;

public class Index : Object {
    public string path;
    public int64 packed;
    public int64 expanded;
    public int files;
    public int skipped;
    public GenericArray<Utility.Entry> entries = new GenericArray<Utility.Entry> ();

    private HashTable<string, Utility.Entry> by_path = new HashTable<string, Utility.Entry> (str_hash, str_equal);
    private string? version;
    private int name_bytes;
    private const int64 MAX_BYTES = 64L * 1024 * 1024 * 1024;

    public Index (string path) {
        this.path = path;
    }

    // Restrict the reader to archive formats and standalone compressed streams. In particular, an
    // ordinary text file must not be interpreted as an mtree description or a raw archive.
    private Archive.Read reader () throws Error {
        var a = new Archive.Read ();
        a.support_filter_gzip ();
        a.support_filter_xz ();
        a.support_filter_bzip2 ();
        enable_zstd (a);
        a.support_format_tar ();
        a.support_format_zip ();
        a.support_format_7zip ();
        a.support_format_rar ();
        enable_rar5 (a);
        a.support_format_raw ();
        if (a.open_filename (path, 65536) != Archive.Result.OK)
            throw new IOError.INVALID_DATA ("Can't read this archive. Check the format or try another copy.");
        return (owned) a;
    }

    private static string relative_name (string? name) throws Error {
        if (name == null || !name.validate () || name.length > 4096 || name.has_prefix ("/") ||
            name.contains ("\\") || name.contains ("\n") || name.contains ("\r") || (name.length > 1 && name[1] == ':'))
            throw new IOError.INVALID_DATA ("The archive contains an unsafe file name. Check its source.");
        var parts = new StringBuilder ();
        int depth = 0;
        foreach (var part in name.split ("/")) {
            if (part == "" || part == ".") continue;
            if (part == ".." || part.length > 255 || ++depth > 64)
                throw new IOError.INVALID_DATA ("The archive contains an unsafe or overly long path. Check its source.");
            if (parts.len > 0) parts.append_c ('/');
            parts.append (part);
        }
        return parts.str;
    }

    // A zip often omits headers for the parent folders.
    private void add (string name, bool folder, int64 size, int64 modified) throws Error {
        unowned var old = by_path.lookup (name);
        if (old != null) {
            if (old.is_dir && folder) {
                if (modified > 0) old.modified = modified;
                return;
            }
            throw new IOError.INVALID_DATA ("Two items have the same path. Ask for an archive with distinct names.");
        }
        string parent = Path.get_dirname (name);
        if (parent != ".") {
            add (parent, true, 0, 0);
            by_path[parent].items++;
        }
        name_bytes += name.length;
        if (entries.length >= 100000 || name_bytes > 16 * 1024 * 1024)
            throw new IOError.NO_SPACE ("Too many entries to list. Ask for a smaller archive.");
        var item = new Utility.Entry (name, Path.get_basename (name), folder);
        item.place = parent;
        item.modified = modified;
        if (folder) item.items = 0;
        else {
            files++;
            item.size = size;
            if (size > MAX_BYTES || (expanded >= 0 && size > MAX_BYTES - expanded))
                throw new IOError.NO_SPACE ("This archive expands beyond Unpack's 64 GB limit.");
            if (size < 0) expanded = -1;
            else if (expanded >= 0) expanded += size;
        }
        by_path.insert (name, item);
        entries.add (item);
    }

    private void check_source (bool first, Cancellable cancel) throws Error {
        var info = File.new_for_path (path).query_info ("standard::type,standard::size,etag::value",
                                                       FileQueryInfoFlags.NONE, cancel);
        if (info.get_file_type () != FileType.REGULAR)
            throw new IOError.INVALID_ARGUMENT ("Choose an archive file on this computer.");
        if (first) {
            version = info.get_etag ();
            packed = info.get_size ();
        } else if (version != info.get_etag () || packed != info.get_size ())
            throw new IOError.INVALID_DATA ("The archive changed. Open it again before extracting.");
    }

    private static bool wanted (string name, HashTable<string, bool> selection) {
        if (selection.size () == 0) return true;
        for (string p = name; p != "."; p = Path.get_dirname (p))
            if (selection.contains (p)) return true;
        return false;
    }

    private static Error damaged (Archive.Read archive) {
        var message = archive.error_string () ?? "";
        if (message.down ().contains ("encrypt") || message.down ().contains ("passphrase"))
            return new IOError.NOT_SUPPORTED ("Unpack can't open password-protected files. Ask for an unencrypted copy.");
        return new IOError.INVALID_DATA ("Can't read the archive. Check for damage or try another copy. %s", message.make_valid ());
    }

    // The same path and type checks apply on both passes. Never restore links, devices, ownership or
    // executable bits. Create files exclusively inside our new private directory.
    private void read (Cancellable cancel, File? root = null, HashTable<string, bool>? selection = null) throws Error {
        check_source (root == null, cancel);
        var a = reader ();
        var buffer = new uint8[65536];
        int64 written = 0;
        int headers = 0;
        while (true) {
            cancel.set_error_if_cancelled ();
            unowned Archive.Entry e;
            var result = a.next_header (out e);
            if (result == Archive.Result.EOF) break;
            if (result != Archive.Result.OK) throw damaged (a);
            if (++headers > 100000) throw new IOError.NO_SPACE ("More than 100,000 entries. Ask for a smaller archive.");
            bool raw = (int) a.format () == RAW;
            if (raw && a.filter_code (0) == Archive.Filter.NONE)
                throw new IOError.INVALID_DATA ("This file isn't a supported archive. Choose a compressed file.");
            bool folder = e.filetype () == Archive.FileType.IFDIR;
            if ((!folder && e.filetype () != Archive.FileType.IFREG) || e.hardlink () != null || e.symlink () != null) {
                if (root == null) skipped++;
                continue;
            }
            var name = relative_name (raw ? Utility.archive_base (Path.get_basename (path)) : e.pathname ());
            if (name == "" && folder) continue;
            if (name == "") throw new IOError.INVALID_DATA ("A file has no name. Check the archive.");
            int64 size = e.size_is_set () ? (int64) e.size () : -1;
            if (root == null) {
                add (name, folder, size, e.mtime_is_set () ? (int64) e.mtime () : 0);
                continue;
            }
            var listed = by_path.lookup (name);
            if (listed == null || listed.is_dir != folder || (!folder && listed.size != size))
                throw new IOError.INVALID_DATA ("The archive changed. Open it again before extracting.");
            if (!wanted (name, selection)) continue;
            var file = root.resolve_relative_path (name);
            var dir = folder ? file : file.get_parent ();
            try { dir.make_directory_with_parents (cancel); }
            catch (IOError.EXISTS err) {
                if (dir.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS, cancel) != FileType.DIRECTORY) throw err;
            }
            if (folder) continue;
            var stream = file.create (FileCreateFlags.PRIVATE, cancel);
            int64 length = 0;
            while (true) {
                cancel.set_error_if_cancelled ();
                ssize_t n = a.read_data (buffer);
                if (n < 0) throw damaged (a);
                if (n == 0) break;
                length += n;
                written += n;
                if (written > MAX_BYTES) throw new IOError.NO_SPACE ("This archive expands beyond Unpack's 64 GB limit.");
                size_t count;
                stream.write_all (buffer[0:(int) n], out count, cancel);
            }
            stream.close (cancel);
            if (size >= 0 && length != size) throw damaged (a);
        }
        if (a.close () != Archive.Result.OK) throw damaged (a);
        check_source (false, cancel);
    }

    // Blocking reads, including skipped data in solid archives, stay off the GTK thread.
    private async void scan (Cancellable cancel, File? root = null, HashTable<string, bool>? selection = null) throws Error {
        Error? failure = null;
        new Thread<void*> ("unpack", () => {
            try { read (cancel, root, selection); }
            catch (Error err) { failure = err; }
            Idle.add (scan.callback);
            return null;
        });
        yield;
        if (failure != null) throw failure;
    }

    public async void load (Cancellable cancel) throws Error {
        yield scan (cancel);
    }

    // Publish a complete folder, never merge into a pre-existing tree. A cancelled or failed job
    // removes only its own staging area.
    public async string extract (string destination, HashTable<string, bool> selection, Cancellable cancel) throws Error {
        string stem = Utility.archive_base (Path.get_basename (path));
        if (stem == "" || stem == "." || stem == "..") stem = "Extracted files";
        var tmp = File.new_for_path (Path.build_filename (destination, ".unpack-" + Uuid.string_random ()));
        if (DirUtils.create (tmp.get_path (), 0700) != 0)
            throw new IOError.FAILED ("Can't create a folder here. Choose a writable folder.");
        try {
            yield scan (cancel, tmp, selection);
            cancel.set_error_if_cancelled ();
            var target = File.new_for_path (Path.build_filename (destination, Utility.free_name (destination, stem, false)));
            tmp.move (target, FileCopyFlags.NO_FALLBACK_FOR_MOVE, cancel);
            return target.get_path ();
        } catch (Error err) {
            yield Utility.delete_tree (tmp);
            throw err;
        }
    }
}
}
