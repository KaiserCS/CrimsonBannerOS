// SPDX-License-Identifier: GPL-3.0-or-later
// The connection to redstar-comp ($REDSTAR_COMP_SOCKET; the C# shell's CompIpc.cs): one line per message, its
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
    /// The session was locked (Super+L, or the desktop asked) or unlocked: show or hide the lock screen.
    public signal void locked (bool on);
    /// Text was copied somewhere (while watched: clip_watch).
    public signal void copied (string text);
    /// What the computer has for tablet mode: a touchscreen, a switch that says whether it's folded, and whether it is.
    public signal void tablet_hardware (bool touchscreen, bool reports, bool folded);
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
        if (pending != null) timer_done (pending);
        lost ();
    }

    // a question asked of redstar-comp, waiting for its answer lines (one at a time, as the C# shell's Query)
    private class Pending {
        public string[] accept;                       // the answer's lines start with one of these
        public string[] end;                          // and the last one with one of these
        public GenericArray<string> lines = new GenericArray<string> ();
        public bool done;
        public SourceFunc? resume;
    }
    private Pending? pending = null;
    private GenericArray<Pending> waiting = new GenericArray<Pending> ();

    private static bool starts (string line, string[] prefixes) {
        foreach (var p in prefixes) if (line == p || line.has_prefix (p + "\t")) return true;
        return false;
    }

    /// Sends a command and collects its answer: lines starting with accept, up to one starting with end (null without
    /// a connection, or with no answer in 5 s).
    public async string[]? query (string command, string[] accept, string[] end) {
        if (conn == null) return null;
        var p = new Pending ();
        p.accept = accept;
        p.end = end;
        // one question at a time: the answers carry no number to tell them apart
        if (pending != null) {
            p.resume = query.callback;
            waiting.add (p);
            yield;
            // next_question gave the turn to this one (pending is already p), so a question asked meanwhile waits
            if (conn == null) { pending = null; next_question (); return null; }
        }
        pending = p;
        p.resume = query.callback;
        uint timer = Timeout.add (5000, () => { timer_done (p); return Source.REMOVE; });
        send (command);
        yield;
        if (p.done) Source.remove (timer);
        pending = null;
        next_question ();
        return p.done ? p.lines.data : null;
    }

    private void timer_done (Pending p) {
        if (p.done || pending != p) return;
        SourceFunc? r = (owned) p.resume;
        if (r != null) r ();
    }

    private void next_question () {
        if (waiting.length == 0) return;
        var n = waiting[0];
        waiting.remove_index (0);
        pending = n;                                  // its turn from now: none can slip in before it resumes
        SourceFunc? r = (owned) n.resume;
        if (r != null) Idle.add ((owned) r);
    }

    private bool answer (string line) {
        var p = pending;
        if (p == null || p.done || !starts (line, p.accept)) return false;
        p.lines.add (line);
        if (starts (line, p.end)) {
            p.done = true;
            SourceFunc? r = (owned) p.resume;
            if (r != null) Idle.add ((owned) r);
        }
        return true;
    }

    /// A picture of a window, fitting in width × height: premultiplied BGRA rows (w × 4 bytes each), or null (no
    /// answer, no such window, nothing drawn yet, or, given since, the window hasn't drawn since the picture of that
    /// frame). drawn is the frame it shows, to pass as since next time (0: none yet). redstar-comp writes the picture
    /// to a file; it is read and removed here.
    public async Bytes? thumbnail (uint64 id, int width, int height, uint since, bool have_one, out int w, out int h,
                                   out uint drawn) {
        w = h = 0;
        drawn = since;
        var want = "thumb\t" + id.to_string ();
        var ask = "%s\t%d\t%d".printf (want, width, height);
        if (have_one) ask += "\t" + since.to_string ();
        var lines = yield query (ask, { want }, { want });
        if (lines == null || lines.length == 0) return null;
        var f = lines[lines.length - 1].split ("\t");
        if (f.length < 5) return null;
        if (f.length > 5) drawn = (uint) uint64.parse (f[5]);
        var data = read_thumb (f[4], out w, out h);
        FileUtils.unlink (f[4]);
        return data;
    }

    /// redstar-comp's picture file: "RSTHUMB1", the width and height (little-endian 32 bits), then the pixels (public
    /// for the tests). Null when it isn't one, or is cut short.
    public static Bytes? read_thumb (string path, out int w, out int h) {
        w = h = 0;
        uint8[] all;
        try { FileUtils.get_data (path, out all); } catch (Error e) { return null; }
        if (all.length < 16 || Memory.cmp (all, "RSTHUMB1".data, 8) != 0) return null;
        uint32 ww = all[8] | (all[9] << 8) | (all[10] << 16) | ((uint32) all[11] << 24);
        uint32 hh = all[12] | (all[13] << 8) | (all[14] << 16) | ((uint32) all[15] << 24);
        if (ww == 0 || hh == 0 || ww > 4096 || hh > 4096 || all.length != 16 + (size_t) ww * hh * 4) return null;
        w = (int) ww;
        h = (int) hh;
        return new Bytes (all[16:all.length]);
    }

    /// Every screen, as redstar-comp's "output" lines (null: no answer).
    public async string[]? outputs () {
        var lines = yield query ("outputs", { "output", "outputs-end" }, { "outputs-end" });
        if (lines == null) return null;
        string[] list = {};
        foreach (var l in lines) if (l.has_prefix ("output\t")) list += l;
        return list;
    }

    /// The line that sets one screen (public for the tests).
    public static string output_line (string name, bool on, int w, int h, int mhz, int x, int y, double scale, int transform) {
        var sc = "%.3f".printf (scale).replace (",", ".");
        while (sc.has_suffix ("0")) sc = sc[0:sc.length - 1];
        if (sc.has_suffix (".")) sc = sc[0:sc.length - 1];
        return string.joinv ("\t", { "output-set", name, on ? "1" : "0", "%dx%d@%d".printf (w, h, mhz),
                                       x.to_string (), y.to_string (), sc, transform.to_string () });
    }

    /// Sets one screen: "" when it worked, else why not.
    public async string set_output (string name, bool on, int w, int h, int mhz, int x, int y, double scale, int transform) {
        var lines = yield query (output_line (name, on, w, h, mhz, x, y, scale, transform),
                                 { "output-ok", "output-failed" }, { "output-ok", "output-failed" });
        if (lines == null || lines.length == 0) return "redstar-comp didn't answer";
        var f = lines[lines.length - 1].split ("\t");
        return f[0] == "output-ok" ? "" : (f.length > 2 ? f[2] : "the screen refused it");
    }

    public void save_outputs () { send ("outputs-save"); }

    /// Tints every screen (multipliers; all 1: off); ok and failed are how many screens took it and couldn't
    /// (false: no answer).
    public async bool night_light (double r, double g, double b, out int ok, out int failed) {
        ok = failed = 0;
        var lines = yield query (NightLight.line (r, g, b), { "nightlight" }, { "nightlight" });
        if (lines == null || lines.length == 0) return false;
        var f = lines[lines.length - 1].split ("\t");
        if (f.length < 3) return false;
        ok = int.parse (f[1]);
        failed = int.parse (f[2]);
        return true;
    }

    /// One message from redstar-comp (public for the tests).
    public void handle (string line) {
        if (answer (line)) return;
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
            case "locked":
                if (f.length >= 2) locked (f[1] == "1");
                break;
            case "tablet-hardware":
                if (f.length >= 4) tablet_hardware (f[1] == "1", f[2] == "1", f[3] == "1");
                break;
            case "clip":
                // base64 in parts of 3000 characters (2250 bytes, so only the last part is padded)
                if (f.length >= 2 && clip_in.len < 90 * 1024) clip_in.append (f[1]);
                break;
            case "clip-end":
                var b64 = clip_in.str;
                clip_in.truncate ();
                if (b64 == "") break;
                var bytes = Base64.decode (b64);
                int len = bytes.length;
                bytes += 0;
                unowned string text = (string) bytes;
                // read to its first NUL: a text with one in it isn't plain text
                if (len > 0 && text.length == len) copied (text.dup ());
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
    /// "dock" (with the space it keeps: left, right, top, bottom, the screen it goes on, and at the foot how far it
    /// reaches above that space, for Start's banner), "panel", "bare", "notification".
    public static string role_line (string role, int pid, string title, int left = 0, int right = 0, int top = 0, int bottom = 0,
                                    string screen = "", int overhang = 0) {
        string[] f = { "role", role, pid.to_string (), title.replace ("\t", " ").replace ("\n", " "),
                       left.to_string (), right.to_string (), top.to_string (), bottom.to_string () };
        if (screen != "" || overhang > 0) f += screen.replace ("\t", " ").replace ("\n", " ");
        if (overhang > 0) f += overhang.to_string ();
        return string.joinv ("\t", f);
    }

    public void role (string role, string title, int left = 0, int right = 0, int top = 0, int bottom = 0, string screen = "",
                      int overhang = 0) {
        send (role_line (role, (int) Posix.getpid (), title, left, right, top, bottom, screen, overhang));
    }

    public void activate (uint64 id) { send ("activate\t" + id.to_string ()); }
    public void close_window (uint64 id) { send ("close\t" + id.to_string ()); }
    /// "left", "right", "maximize", "restore", "minimize".
    public void snap (uint64 id, string how) { send (how + "\t" + id.to_string ()); }
    /// Global shortcuts come here (and not to the window with the keyboard) while on.
    public void take_shortcuts (bool on) { send ("shortcuts\t" + (on ? "on" : "off")); }
    public void accent (string hex) { send ("accent\t" + hex); }
    /// The title bars' material (Settings' Window title bars): brushed metal, or glass in `tint` (#RRGGBB, already
    /// deep enough for white text: Crimson.Theme.taskbar_tint) and as opaque as the taskbar (`percent`, 30–100).
    public void chrome (bool glass, string tint, int percent) {
        send ("chrome\t" + (glass ? "glass\t%s\t%d".printf (tint, percent) : "metal"));
    }
    /// How soft what's behind glass is, 0 (clear) to 100 (Settings' Glass blur).
    public void blur (int percent) { send ("blur\t%d".printf (percent)); }
    /// The title bars follow the theme: dark or light.
    public void theme (bool dark) { send ("theme\t" + (dark ? "dark" : "light")); }
    /// Every window nearly see-through (Show desktop's peek).
    public void peek (bool on) { send ("peek\t" + (on ? "on" : "off")); }
    public void switcher_end () { send ("switcher-end"); }
    /// Cover every screen and keep input for the lock screen's windows (role "lock"), until unlock.
    public void lock () { send ("lock"); }
    public void unlock () { send ("unlock"); }

    private StringBuilder clip_in = new StringBuilder ();

    /// Hand over what's copied anywhere (the "copied" signal), or stop.
    public void clip_watch (bool on) { send ("clip-watch\t" + (on ? "on" : "off")); }

    /// The lines that make a text the clipboard (public for the tests).
    public static string[] clip_lines (string text) {
        string[] lines = {};
        unowned uint8[] data = text.data;
        for (int at = 0; at < data.length; at += 2250) {
            int n = int.min (2250, data.length - at);
            lines += "clip\t" + Base64.encode (data[at:at + n]);
        }
        lines += "clip-end";
        return lines;
    }

    /// Types a text into the window that has the keyboard, once a panel that's open has closed.
    public void type_text (string text) { send ("type\t" + Base64.encode (text.data)); }

    /// Makes a text the clipboard (redstar-comp offers it, so the shell needs no window with the keyboard).
    public void set_clipboard (string text) {
        foreach (var l in clip_lines (text)) send (l);
    }
}

/// Whether a text is emoji and nothing else, at most 1000 bytes of it: pictures, and what joins and changes them
/// (skin tones, variation selectors, flags' letters and tags, a figure on a keycap).
public bool only_emoji (string text) {
    if (text == "" || text.length > 1000 || !text.validate ()) return false;
    unichar c;
    int i = 0;
    bool picture = false;
    while (text.get_next_char (ref i, out c)) {
        if (c >= '0' && c <= '9' || c == '#' || c == '*') {
            if (!text.substring (i).has_prefix ("\xEF\xB8\x8F\xE2\x83\xA3")) return false;
            picture = true;
        } else if (c >= 0x1F000 && c <= 0x1FAFF || c >= 0x2190 && c <= 0x2BFF || c == 0xA9 || c == 0xAE || c == 0x203C
                   || c == 0x2049 || c == 0x2122 || c == 0x2139 || c == 0x3030 || c == 0x303D || c == 0x3297 || c == 0x3299) {
            picture = true;
        } else if (!(c == 0x200D || c == 0xFE0F || c == 0x20E3 || c >= 0xE0020 && c <= 0xE007F)) return false;
    }
    return picture;
}

}
