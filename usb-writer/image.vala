// SPDX-License-Identifier: GPL-3.0-or-later
namespace Writer {
public delegate void Report (string phase, double fraction);

private void write_all (int fd, uint8[] buffer, int length) throws Error {
    int offset = 0;
    while (offset < length) {
        ssize_t n = Posix.write (fd, (uint8*) buffer + offset, length - offset);
        if (n < 0 && Posix.errno == Posix.EINTR) continue;
        if (n <= 0) throw new IOError.FAILED ("Write failed: %s", Posix.strerror (Posix.errno));
        offset += (int) n;
    }
}

public string digest_line (string text, string name) throws Error {
    var line = text.chomp ();
    if (line.length < 64 || (line.length > 64 && line.substring (64) != "  " + name &&
                             line.substring (64) != " *" + name))
        throw new IOError.INVALID_DATA ("The checksum must identify this ISO.");
    for (int i = 0; i < 64; i++)
        if (!line[i].isxdigit ()) throw new IOError.INVALID_DATA ("Invalid SHA-256 checksum.");
    return line.substring (0, 64).ascii_down ();
}

public string small_text (InputStream input, Cancellable cancel, int limit = 4096) throws Error {
    var bytes = new uint8[limit + 1];
    size_t n;
    input.read_all (bytes, out n, cancel);
    if (n > limit || !((string) bytes).validate ((ssize_t) n))
        throw new IOError.INVALID_DATA ("Unexpected or oversized metadata.");
    bytes[n] = 0;
    return (string) bytes;
}

// Keep the exact bytes we verified on an anonymous file in the user's cache.
// Changing the original or replacing its path cannot change the write.
public class Image : Object {
    private int fd = -1;
    private Checksum hash = new Checksum (ChecksumType.SHA256);
    public string name { get; private set; }
    public string digest { get; private set; default = ""; }
    public string calculated { get; private set; default = ""; }
    public string? edition { get; private set; }
    public int64 size { get; private set; }
    public const int64 MAX_SIZE = 16L * 1024 * 1024 * 1024;

    public Image (string name) throws Error {
        this.name = name;
        var dir = Path.build_filename (Environment.get_user_cache_dir (), "crimson-usb-writer");
        if (DirUtils.create_with_parents (dir, 0700) != 0) throw new IOError.FAILED ("Cannot create the image cache.");
        string path = Path.build_filename (dir, "image-XXXXXX");
        fd = FileUtils.mkstemp (path);
        if (fd >= 0) Posix.fcntl (fd, Posix.F_SETFD, Posix.FD_CLOEXEC);
        if (fd < 0 || FileUtils.unlink (path) != 0) throw new IOError.FAILED ("Cannot create temporary image.");
    }

    ~Image () { if (fd >= 0) Posix.close (fd); }

    public static Image local (string path, Cancellable cancel, Report report) throws Error {
        var file = File.new_for_path (path);
        var side = File.new_for_path (path + ".sha256");
        if (!path.down ().has_suffix (".iso") || file.query_file_type (0, cancel) != FileType.REGULAR)
            throw new IOError.INVALID_DATA ("Choose a local .iso file.");
        string? expected = null;
        try {
            var info = side.query_info ("standard::type", FileQueryInfoFlags.NONE, cancel);
            if (info.get_file_type () != FileType.REGULAR)
                throw new IOError.INVALID_DATA ("The checksum must be a regular file.");
            expected = digest_line (small_text (side.read (cancel), cancel), file.get_basename ());
        } catch (IOError.NOT_FOUND e) {
            // A file chooser may only grant access to the selected ISO.
        }
        var length = file.query_info ("standard::size", 0, cancel).get_size ();
        var image = new Image (file.get_basename ());
        image.append (file.read (cancel), length, length, cancel, report);
        image.finish (expected);
        return image;
    }

    public void append (InputStream source, int64 length, int64 total, Cancellable cancel, Report report) throws Error {
        if (calculated != "" || length <= 0 || total > MAX_SIZE || length > total - size)
            throw new IOError.INVALID_DATA ("Invalid image size. The limit is 16 GiB.");
        var bytes = new uint8[1024 * 1024];
        int64 remaining = length;
        while (remaining > 0) {
            cancel.set_error_if_cancelled ();
            var n = (int) source.read (bytes[0:(int) int64.min (remaining, bytes.length)], cancel);
            if (n == 0) throw new IOError.INVALID_DATA ("Incomplete ISO.");
            write_all (fd, bytes, n);
            hash.update (bytes, n);
            size += n;
            remaining -= n;
            report ("Checking image", (double) size / total);
        }
    }

    public void finish (string? expected) throws Error {
        uint8[] header = new uint8[32774];
        if (size % 512 != 0 || Posix.pread (fd, header, header.length, 0) != header.length ||
            header[510] != 0x55 || header[511] != 0xaa ||
            Posix.memcmp ((uint8*) header + 32769, "CD001", 5) != 0)
            throw new IOError.INVALID_DATA ("Expected a hybrid bootable ISO image.");
        calculated = hash.get_string ();
        // Stable and development images can have identical filenames.
        // Only an exact content match identifies a previously checked build.
        switch (calculated) {
        case "955df51ba31c30732ec28b9d52e85215cfb346de5488962147c410a9800c8a97":
            edition = "Stable 26.12.7"; break;
        case "0477b235f8271bc76109e30a9e212755a06fa71f57bb1b15f13eb4c4378f87b1":
            edition = "Monoceros · development 0966ab53"; break;
        case "e0b1d0bab1e59e20d6057fc416d39b9922acaea27573ca2c304a5f8c63b79f5d":
            edition = "Monoceros · development 103db9f1"; break;
        }
        if (expected != null) check_digest (expected);
        else if (edition != null) digest = calculated;
    }

    public void check_digest (string expected) throws Error {
        if (calculated == "" || calculated != digest_line (expected.strip (), name))
            throw new IOError.INVALID_DATA ("SHA-256 mismatch. Check the image and its matching checksum.");
        digest = calculated;
    }

    public void transfer (int target, uint64 capacity, Cancellable cancel, Report report) throws Error {
        if (digest == "" || capacity < size) throw new IOError.INVALID_DATA ("Unverified image or insufficient space.");
        if (Posix.lseek (fd, 0, Posix.SEEK_SET) < 0 || Posix.lseek (target, 0, Posix.SEEK_SET) < 0)
            throw new IOError.FAILED ("Cannot seek to the start of the image or drive.");
        var bytes = new uint8[1024 * 1024];
        for (int64 done = 0; done < size;) {
            cancel.set_error_if_cancelled ();
            int n = (int) Posix.read (fd, bytes, (size_t) int64.min (bytes.length, size - done));
            if (n <= 0) throw new IOError.FAILED ("Cannot read the staged image.");
            write_all (target, bytes, n);
            done += n;
            report ("Writing USB", (double) done / size);
        }
        report ("Flushing writes", 1);
        if (Posix.fsync (target) != 0) throw new IOError.FAILED ("Could not flush the USB drive.");
        Posix.posix_fadvise (target, 0, 0, Posix.POSIX_FADV_DONTNEED);
        verify (target, cancel, report);
    }

    public void verify (int target, Cancellable cancel, Report report) throws Error {
        var check = new Checksum (ChecksumType.SHA256);
        var bytes = new uint8[1024 * 1024];
        for (int64 done = 0; done < size;) {
            cancel.set_error_if_cancelled ();
            int n = (int) Posix.pread (target, bytes, (size_t) int64.min (bytes.length, size - done), (Posix.off_t) done);
            if (n <= 0) throw new IOError.FAILED ("Could not read back the USB drive.");
            check.update (bytes, n);
            done += n;
            report ("Verifying USB", (double) done / size);
        }
        if (check.get_string () != digest) throw new IOError.INVALID_DATA ("USB verification failed. Do not boot this drive.");
    }
}
}
