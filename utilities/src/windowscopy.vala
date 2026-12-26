// SPDX-License-Identifier: GPL-3.0-or-later
// Copies folders from a Windows drive into the ones here (Welcome). A file that can't be read, such as one OneDrive
// keeps online, is left out and counted, and the rest still comes; Files' own copying stops at the first.
namespace WindowsDrive {

public class Copy : Object {
    public Cancellable cancel = new Cancellable ();
    public int64 total;                  // bytes to copy, once counted
    public int64 done;
    public int files;                    // copied
    public int missed;                   // files and folders that couldn't be
    public string first_missed = "";
    public string current = "";          // the folder being copied, as its label
    public signal void progress ();

    /// How much there is to copy.
    public async void count (Folder[] folders) throws Error {
        total = 0;
        foreach (var f in folders) total += yield Utility.size_of (File.new_for_path (f.path), cancel);
    }

    /// Each folder into a "From Windows" folder of its own in `dest_of` its place; one from before is kept beside it.
    public async void run (Folder[] folders, owned Destination dest_of) {
        foreach (var f in folders) {
            if (cancel.is_cancelled ()) return;
            current = f.label;
            var dest = dest_of (f.place);
            DirUtils.create_with_parents (dest, 0755);
            var name = f.cloud ? "From Windows (OneDrive)" : "From Windows";
            if (FileUtils.test (Path.build_filename (dest, name), FileTest.EXISTS)) name = Utility.free_name (dest, name);
            yield copy (File.new_for_path (f.path), File.new_for_path (Path.build_filename (dest, name)));
        }
    }

    private async void copy (File src, File dst) {
        int64 before = done, size = 0;
        bool began = false;
        try {
            var info = yield src.query_info_async ("standard::type,standard::size", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel);
            if (info.get_file_type () == FileType.DIRECTORY) {
                yield dst.make_directory_async (Priority.DEFAULT, cancel);
                // the names first, so only one folder is open at a time however deep it goes
                string[] names = {};
                var en = yield src.enumerate_children_async ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel);
                while (true) {
                    var batch = yield en.next_files_async (200, Priority.DEFAULT, cancel);
                    if (batch == null) break;
                    foreach (var i in batch) names += i.get_name ();
                }
                yield en.close_async (Priority.DEFAULT, cancel);
                foreach (var n in names) {
                    if (cancel.is_cancelled ()) return;
                    if (n.down () in new string[] { "desktop.ini", "thumbs.db" }) continue;      // Windows' own notes on a folder
                    yield copy (src.get_child (n), dst.get_child (n));
                }
                return;
            }
            // Windows' links ("My Music" inside Documents) lead to folders that come by themselves
            if (info.get_file_type () != FileType.REGULAR) return;
            size = info.get_size ();
            began = true;
            // everything on an NTFS drive looks like a program: the copies get ordinary permissions
            yield src.copy_async (dst, FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.TARGET_DEFAULT_PERMS, Priority.DEFAULT, cancel, (now, all) => {
                done = before + now;
                progress ();
            });
            files++;
        } catch (Error e) {
            if (began) try { dst.delete (); } catch (Error gone) { }       // no half of a file
            if (e is IOError.CANCELLED) return;
            missed++;
            if (first_missed == "") first_missed = "%s (%s)".printf (src.get_basename (), e.message);
        }
        done = before + size;
        progress ();
    }
}

/// Where a kind of folder is here.
public delegate string Destination (UserDirectory place);

}
