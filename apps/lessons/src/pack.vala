// SPDX-License-Identifier: GPL-3.0-or-later
// A course pack (.cbcourse): the course's folder in one file to pass on, a zip that any program can open. It may come from
// anyone, so what it holds is checked by name, kind and size before it's given a place among the courses.
namespace Lessons {

namespace Pack {
    /// What a pack's name ends in, and what it ended in before: those still open.
    public const string EXTENSION = ".cbcourse";
    public const string OLD_EXTENSION = ".course";
    public const int64 MAX_BYTES = 2LL * 1024 * 1024 * 1024;
    public const int MAX_FILES = 2000;

    public bool is_name (string name) { return name.has_suffix (EXTENSION) || name.has_suffix (OLD_EXTENSION); }

    /// Files the sessions name that aren't in the course's folder any more.
    public string[] missing (Course c) {
        string[] gone = {};
        for (int i = 0; i < c.sessions.length; i++)
            for (int k = 0; k < c.sessions[i].files.length; k++) {
                var f = c.sessions[i].files[k];
                if (!FileUtils.test (c.file_path (f), FileTest.IS_REGULAR) && !(f in gone)) gone += f;
            }
        return gone;
    }

    /// Writes the pack: course.json and each file a session uses. Whole, or not at all.
    public void write (Course c, string path, bool dated) throws Error {
        var part = path + ".part";
        try {
            var zip = new Archive.Write ();
            zip.set_format_zip ();
            if (zip.open_filename (part) != Archive.Result.OK) throw new IOError.FAILED ("%s", zip.error_string ());
            var text = c.to_text (dated);
            header (zip, Course.INDEX, text.length);
            data (zip, text.data);
            var done = new GenericSet<string> (str_hash, str_equal);
            var buffer = new uint8[65536];
            for (int i = 0; i < c.sessions.length; i++)
                for (int k = 0; k < c.sessions[i].files.length; k++) {
                    var name = c.sessions[i].files[k];
                    if (!done.add (name)) continue;
                    var file = File.new_for_path (c.file_path (name));
                    if (file.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) != FileType.REGULAR)
                        throw new IOError.NOT_FOUND ("%s isn't in the course's folder any more. Take it out of its session, or put it back", name);
                    var stream = file.read ();
                    int64 size = stream.query_info ("standard::size").get_size (), sent = 0;
                    header (zip, "files/" + name, size);
                    ssize_t n;
                    while ((n = stream.read (buffer)) > 0) { data (zip, buffer[0:n]); sent += n; }
                    if (sent != size) throw new IOError.FAILED ("%s changed while it was being packed. Try again", name);
                }
            if (zip.close () != Archive.Result.OK) throw new IOError.FAILED ("%s", zip.error_string ());
            if (FileUtils.rename (part, path) != 0) throw new IOError.FAILED ("%s", strerror (errno));
        } catch (Error e) {
            FileUtils.remove (part);
            throw e;
        }
    }

    private void header (Archive.Write zip, string name, int64 size) throws Error {
        var e = new Archive.Entry ();
        e.set_pathname (name);
        e.set_size ((Archive.int64_t) size);
        e.set_filetype (Archive.FileType.IFREG);
        e.set_perm (0644);
        if (zip.write_header (e) != Archive.Result.OK) throw new IOError.FAILED ("%s: %s", name, zip.error_string ());
    }

    private void data (Archive.Write zip, uint8[] bytes) throws Error {
        if (bytes.length > 0 && zip.write_data (bytes) != bytes.length) throw new IOError.FAILED ("%s", zip.error_string () ?? "It couldn't be written");
    }

    /// Opens a pack as a new course in `parent`, a course of its own from then on; returns its folder.
    public string open (string path, string parent, int64 most = MAX_BYTES) throws Error {
        DirUtils.create_with_parents (parent, 0755);
        var work = DirUtils.mkdtemp (Path.build_filename (parent, ".opening-XXXXXX"));
        if (work == null) throw new IOError.FAILED ("%s can't be written to: %s", parent, strerror (errno));
        try {
            unpack (path, work, most);
            var c = Course.load (work);
            // a copy is a course of its own: opened twice, or passed back, its dates never mix with the first's
            c.id = Uuid.string_random ();
            for (int i = 0; i < c.sessions.length; i++) c.sessions[i].id = Uuid.string_random ();
            c.save ();
            FileUtils.chmod (work, 0755);
            var place = Course.make_folder (parent, c.name);
            if (FileUtils.rename (work, place) != 0) {          // over the empty folder just made
                DirUtils.remove (place);
                throw new IOError.FAILED ("The course couldn't be put in its place: %s", strerror (errno));
            }
            return place;
        } catch (Error e) {
            clear (work);
            throw e;
        }
    }

    private void unpack (string path, string to, int64 most) throws Error {
        var a = new Archive.Read ();
        a.support_format_zip ();
        if (a.open_filename (path, 65536) != Archive.Result.OK) throw new CourseError.FORMAT ("It isn't a course pack, or it's damaged");
        DirUtils.create (Path.build_filename (to, "files"), 0755);
        var buffer = new uint8[65536];
        int64 total = 0;
        int count = 0;
        while (true) {
            unowned Archive.Entry e;
            var r = a.next_header (out e);
            if (r == Archive.Result.EOF) break;
            if (r != Archive.Result.OK) throw new CourseError.FORMAT ("It isn't a course pack, or it's damaged");
            if (++count > MAX_FILES) throw new CourseError.TOO_BIG ("It holds more than %d files".printf (MAX_FILES));
            var name = e.pathname () ?? "";
            if (e.filetype () == Archive.FileType.IFDIR && name == "files/") continue;
            var plain = name.has_prefix ("files/") ? name.substring (6) : "";
            if (e.filetype () != Archive.FileType.IFREG || e.symlink () != null || e.hardlink () != null || (name != Course.INDEX && !Course.safe_name (plain)))
                throw new CourseError.UNSAFE ("It holds something a course pack shouldn't, so it wasn't opened");
            // created only if it isn't there: two files of one name are refused, never written over
            var stream = File.new_for_path (Path.build_filename (to, name)).create (FileCreateFlags.NONE);
            while (true) {
                ssize_t n = a.read_data (buffer);
                if (n < 0) throw new CourseError.FORMAT ("It's damaged");
                if (n == 0) break;
                total += n;
                if (total > most) throw new CourseError.TOO_BIG ("It's too big to open: over %s".printf (format_size (most)));
                size_t written;
                stream.write_all (buffer[0:n], out written);
            }
            stream.close ();
        }
        if (!FileUtils.test (Path.build_filename (to, Course.INDEX), FileTest.IS_REGULAR)) throw new CourseError.FORMAT ("It isn't a course pack");
    }

    /// Removes the folder a pack was being opened in: only what unpack makes, one level of plain files.
    private void clear (string work) {
        foreach (var dir in new string[] { Path.build_filename (work, "files"), work }) {
            try {
                var d = Dir.open (dir);
                string? n;
                while ((n = d.read_name ()) != null) FileUtils.unlink (Path.build_filename (dir, n));
            } catch (Error e) { }
            DirUtils.remove (dir);
        }
    }
}

}
