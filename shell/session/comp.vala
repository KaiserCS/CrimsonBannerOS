// SPDX-License-Identifier: GPL-3.0-or-later
// The connection to redstar-comp ($REDSTAR_COMP_SOCKET; RedStarOS/Services/CompIpc.cs): one line per message, its
// fields separated by tabs. It brings the windows and the virtual desktops (windows.vala, desktops.vala), the global
// shortcuts, and takes the desktop's requests: a role for each of its windows, activate, close, snap, switch desktop.
namespace Session {

public class Comp : Object {
    public Windows windows { get; private set; default = new Windows (); }
    public Desktops desktops { get; private set; }

    private SocketConnection? conn = null;
    private DataInputStream? input = null;
    private Cancellable cancel = new Cancellable ();

    public bool connected { get { return conn != null; } }

    /// A global shortcut ("start", "sidebar", "switcher-next", "taskbar-3"…), with what came after it, if anything.
    public signal void key (string name, string detail);
    /// A window was dropped at an edge or a corner and snapped there (Snap Assist).
    public signal void snapped (uint64 id, string zone);
    /// No input for the time Settings → Power set (true), and back (false).
    public signal void idle (bool on);
    /// The connection ended (the compositor went away).
    public signal void lost ();
    /// One of this desktop's own windows, named by a token in its title, has this id (to activate it).
    public signal void token (string name, uint64 id);

    /// The mark that starts a title naming one of the desktop's windows to redstar-comp (TOKEN_MARK there).
    public const string TOKEN_MARK = "\xE2\x81\xA3rs:";
    private HashTable<string, string> tokens = new HashTable<string, string> (str_hash, str_equal);

    /// The id of one of this desktop's windows by its token, or 0 while it isn't known.
    public uint64 id_of_token (string name) { var v = tokens.lookup (name); return v != null ? uint64.parse (v) : 0; }

    public Comp (Settings? settings = null) {
        desktops = new Desktops (settings);
        desktops.request.connect ((l) => send (l));
    }

    public static string? socket_path () {
        var p = Environment.get_variable ("REDSTAR_COMP_SOCKET");
        return p != null && p != "" ? p : null;
    }

    /// Connects when running inside redstar-comp; false when it isn't there.
    public bool start () {
        var path = socket_path ();
        if (path == null || !FileUtils.test (path, FileTest.EXISTS)) return false;
        try {
            conn = new SocketClient ().connect (new UnixSocketAddress (path));
        } catch (Error e) {
            warning ("redstar-comp: %s", e.message);
            return false;
        }
        input = new DataInputStream (conn.input_stream);
        input.newline_type = DataStreamNewlineType.LF;
        read.begin ();
        // every window the taskbar lists, X11 ones included: this desktop doesn't read X11 itself
        send ("hello\tall");
        return true;
    }

    private async void read () {
        while (conn != null) {
            string? line = null;
            try { line = yield input.read_line_async (Priority.DEFAULT, cancel); }
            catch (Error e) { line = null; }
            if (line == null) break;
            handle (line);
        }
        conn = null;
        windows.clear ();
        lost ();
    }

    /// One message from redstar-comp (public for the tests).
    public void handle (string line) {
        if (windows.handle (line) || desktops.handle (line)) return;
        var f = line.split ("\t");
        switch (f[0]) {
            case "key":
                if (f.length >= 2) key (f[1], f.length > 2 ? string.joinv ("\t", f[2:f.length]) : "");
                break;
            case "snapped":
                if (f.length >= 3) snapped (uint64.parse (f[1]), f[2]);
                break;
            case "token":
                if (f.length >= 3) { tokens.insert (f[1], f[2]); token (f[1], uint64.parse (f[2])); }
                break;
            case "idle-start": idle (true); break;
            case "idle-end": idle (false); break;
        }
    }

    /// Sends one line (see the protocol in redstar-comp.c).
    public void send (string line) {
        if (conn == null) return;
        try {
            conn.output_stream.write_all ((line + "\n").data, null);
        } catch (Error e) {
            warning ("redstar-comp: %s", e.message);
        }
    }

    /// The line that gives one of this desktop's windows a role, by this process and the window's title: "desktop",
    /// "dock" (with the space it keeps: left, right, top, bottom), "panel", "bare", "notification".
    public static string role_line (string role, int pid, string title, int left = 0, int right = 0, int top = 0, int bottom = 0) {
        return string.joinv ("\t", { "role", role, pid.to_string (), title.replace ("\t", " ").replace ("\n", " "),
                                      left.to_string (), right.to_string (), top.to_string (), bottom.to_string () });
    }

    public void role (string role, string title, int left = 0, int right = 0, int top = 0, int bottom = 0) {
        send (role_line (role, (int) Posix.getpid (), title, left, right, top, bottom));
    }

    public void activate (uint64 id) { send ("activate\t" + id.to_string ()); }
    public void close_window (uint64 id) { send ("close\t" + id.to_string ()); }
    /// "left", "right", "maximize", "restore", "minimize".
    public void snap (uint64 id, string how) { send (how + "\t" + id.to_string ()); }
    /// Global shortcuts come here (and not to the window with the keyboard) while on.
    public void take_shortcuts (bool on) { send ("shortcuts\t" + (on ? "on" : "off")); }
    public void accent (string hex) { send ("accent\t" + hex); }
    /// Every window nearly see-through (Show desktop's peek).
    public void peek (bool on) { send ("peek\t" + (on ? "on" : "off")); }
    public void switcher_end () { send ("switcher-end"); }
}

}
