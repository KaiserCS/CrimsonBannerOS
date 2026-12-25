// SPDX-License-Identifier: GPL-3.0-or-later
// Programs on the computer that extensions talk to (runtime.connectNative), as Firefox has it. A program says in a small file
// of its own which extensions may start it. Messages go over its input and output: a length, then JSON. No GTK here, so it's
// tested by itself (test/ext-test.vala).
namespace Online.Ext {

public class Program : Object {
    /// The most it may say at once, as in Firefox.
    private const uint32 MOST_HEARD = 1024 * 1024;
    /// The most waiting for it to read.
    private const size_t MOST_SAID = 64 * 1024 * 1024;
    /// How long it has to end by itself, in seconds.
    private const uint GRACE = 3;

    /// It said something: JSON as text, not read yet.
    public signal void said (string text);
    /// It's over, by itself or not. Comes once, after everything it said.
    public signal void ended ();

    /// It hasn't ended yet, asked to or not.
    public bool alive { get { return process.get_identifier () != null; } }

    private Subprocess process;
    private Queue<Bytes> waiting = new Queue<Bytes> ();
    private size_t waiting_size;
    private bool writing;
    private bool stopped;

    /// For tests: look nowhere else.
    public static string[]? only = null;
    /// Where programs leave their files: the person's first, then the system's.
    public static string[] places () {
        if (only != null) return only;
        return { Path.build_filename (Environment.get_home_dir (), ".mozilla", "native-messaging-hosts"), "/usr/lib/mozilla/native-messaging-hosts", "/usr/lib64/mozilla/native-messaging-hosts" };
    }

    /// The file of the program called `name`, and the program itself, if it lets the extension Mozilla knows as `id` start it.
    public static string find (string[] places, string name, string id, out string path) throws Error {
        path = "";
        // the name is part of a path: nothing in it may lead elsewhere
        if (!Regex.match_simple ("^[A-Za-z0-9_]+(\\.[A-Za-z0-9_]+)*\\z", name)) throw new IOError.INVALID_ARGUMENT ("That can't be a program's name");
        foreach (var place in places) {
            var file = Path.build_filename (place, name + ".json");
            string text;
            try { FileUtils.get_contents (file, out text); } catch (FileError.NOENT e) { continue; }
            var parser = new Json.Parser ();
            parser.load_from_data (text);
            var o = Manifest.as_object (parser.get_root ());
            if (o == null || Manifest.member_text (o, "name") != name || Manifest.member_text (o, "type") != "stdio") throw new IOError.INVALID_DATA ("%s isn't set up right", name);
            if (id == "" || !(id in Manifest.texts (o, "allowed_extensions"))) throw new IOError.PERMISSION_DENIED ("%s doesn't let this extension use it", name);
            path = Manifest.member_text (o, "path") ?? "";
            if (!Path.is_absolute (path)) throw new IOError.INVALID_DATA ("%s isn't set up right", name);
            return file;
        }
        throw new IOError.NOT_FOUND ("No such native application %s", name);
    }

    /// Starts it. What it writes to its errors goes where the browser's do.
    public Program (string file, string path, string id) throws Error {
        process = new Subprocess (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE, path, file, id);
        // else a long message holds the browser up until the program has read it
        Unix.set_fd_nonblocking (((UnixOutputStream) process.get_stdin_pipe ()).fd, true);
        listen.begin ();
    }

    /// JSON, for it.
    public void tell (string text) {
        if (stopped) return;
        if (waiting_size + text.length > MOST_SAID) { stop (); return; }            // it isn't reading
        uint32 size = text.length;
        var whole = new ByteArray.sized (size + 4);
        unowned uint8[] first = (uint8[]) &size;
        first.length = 4;
        whole.append (first);
        whole.append (text.data);
        waiting_size += whole.len;
        waiting.push_tail (ByteArray.free_to_bytes ((owned) whole));
        if (!writing) write.begin ();
    }

    private async void write () {
        writing = true;
        try {
            while (waiting.length > 0 && !stopped) {
                var next = waiting.pop_head ();
                size_t done;
                yield process.get_stdin_pipe ().write_all_async (next.get_data (), Priority.DEFAULT, null, out done);
                waiting_size -= next.length;
            }
        } catch (Error e) { stop (); }
        writing = false;
    }

    private async void listen () {
        var from = process.get_stdout_pipe ();
        try {
            while (!stopped) {
                uint32 size = 0;
                var head = new uint8[4];
                size_t got;
                yield from.read_all_async (head, Priority.DEFAULT, null, out got);
                if (got < 4) break;
                Memory.copy (&size, head, 4);
                if (size > MOST_HEARD) break;
                var words = new uint8[size + 1];           // and the 0 at the end of a string
                yield from.read_all_async (words[0:size], Priority.DEFAULT, null, out got);
                if (got < size) break;
                unowned string text = (string) words;
                if (text.length != size || !text.validate ()) break;
                if (!stopped) said (text);
            }
        } catch (Error e) { }
        stop ();
        ended ();
    }

    /// Asks it to end, and ends it if it doesn't.
    public void stop () {
        if (stopped) return;
        stopped = true;
        waiting.clear ();
        process.send_signal (Posix.Signal.TERM);
        var p = process;
        uint late = Timeout.add_seconds (GRACE, () => { p.force_exit (); return Source.CONTINUE; });
        p.wait_async.begin (null, (o, r) => { try { p.wait_async.end (r); } catch (Error e) { } Source.remove (late); });
    }
}

}
