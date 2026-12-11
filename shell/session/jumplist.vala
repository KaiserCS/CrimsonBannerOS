// SPDX-License-Identifier: GPL-3.0-or-later
// A program's recent files, for its taskbar button's menu (as Windows' jump lists, and the C# shell's JumpList):
// the files opened lately that it opens, from GTK's recently-used list, which the programs themselves keep. A file
// is the program's when the list says that program opened it, or when it's a kind of file the program says it opens
// (its desktop entry's MimeType). Without GTK, so the tests can check it.
namespace Session {

/// One entry of the recently-used list: the file, its kind, when, and the programs that opened it.
public class RecentUse : Object {
    public string path;
    public string mime;
    public int64 when;
    public string[] apps;

    public RecentUse (string path, string mime, int64 when, string[] apps = {}) {
        this.path = path;
        this.mime = mime;
        this.when = when;
        this.apps = apps;
    }
}

namespace JumpList {
    public const int MAX = 7;

    public delegate bool Exists (string path);

    /// Whether a kind of file is one of the program's (MimeType=, split by ";"): the same, a subtype ("text/x-vala"
    /// is text/plain), or a whole family ("image/*").
    public bool handles (string mime_types, string mime) {
        if (mime == "" || mime == "application/octet-stream") return false;
        foreach (var t in mime_types.split (";")) {
            t = t.strip ();
            if (t == "") continue;
            if (t == mime) return true;
            if (t.has_suffix ("/*") && mime.has_prefix (t[0:t.length - 1])) return true;
            if (ContentType.is_a (mime, t)) return true;
        }
        return false;
    }

    /// Whether the list's name for a program (GTK records the program's name, or its command) is this program.
    public bool named (string recorded, string name, string exec, string file_id) {
        var r = recorded.strip ().down ();
        if (r == "") return false;
        if (r == name.strip ().down () || r == file_id.down ()) return true;
        // the command's program: "gnome-text-editor %U" → gnome-text-editor; a reverse-DNS id's last part
        var argv = exec.strip ().split (" ");
        if (argv.length > 0 && argv[0] != "" && r == Path.get_basename (argv[0]).down ()) return true;
        int dot = file_id.last_index_of (".");
        return dot > 0 && r == file_id.substring (dot + 1).down ();
    }

    /// The program's files, newest first, each once, at most <max>, that <exists> (null: on the disk) says are there.
    public string[] recent (RecentUse[] uses, string name, string exec, string file_id, string mime_types,
                            int max = MAX, Exists? exists = null) {
        var sorted = new GenericArray<RecentUse> ();
        foreach (var u in uses) sorted.add (u);
        sorted.sort ((a, b) => a.when < b.when ? 1 : a.when > b.when ? -1 : strcmp (a.path, b.path));
        string[] r = {};
        var seen = new GenericSet<string> (str_hash, str_equal);
        foreach (var u in sorted.data) {
            if (r.length >= max) break;
            if (u.path == "" || seen.contains (u.path)) continue;
            bool mine = handles (mime_types, u.mime);
            foreach (var a in u.apps) if (!mine && named (a, name, exec, file_id)) mine = true;
            if (!mine) continue;
            seen.add (u.path);
            if (exists != null ? !exists (u.path) : !FileUtils.test (u.path, FileTest.EXISTS)) continue;
            r += u.path;
        }
        return r;
    }
}

}
