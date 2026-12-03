// SPDX-License-Identifier: GPL-3.0-or-later
// Running flatpak, pacman and the like, and reading their progress as they go: every "NN%" they print, or pacman's
// "(3/12)" steps, and their last lines for when they fail. And pacman's list of waiting updates.
namespace Software {

/// How far a line of output says it has got: its last "NN%", else pacman's "(3/12)"; -1 for neither.
public int progress_of (string line) {
    try {
        MatchInfo m;
        int last = -1;
        if (new Regex ("(\\d{1,3})(?:\\.\\d+)?\\s?%").match (line, 0, out m)) {
            do { last = int.parse (m.fetch (1)); } while (m.next ());
            if (last <= 100) return last;
        }
        var trimmed = line.strip ();           // kept: the match points into it
        if (new Regex ("^\\(\\s*(\\d+)/(\\d+)\\)").match (trimmed, 0, out m)) {
            int n = int.parse (m.fetch (1)), of = int.parse (m.fetch (2));
            if (of > 0 && n <= of) return n * 100 / of;
        }
    } catch (RegexError e) { }
    return -1;
}

public delegate void Progress (int percent);

/// A program run to its end, its output read as it comes: progress reported, the last eight lines kept.
public class Job : Object {
    public int code = -1;
    public string? cwd;                       // where it runs (makepkg: the build script's folder)
    public string[] env = {};                 // NAME=value, set for it
    public string tail { owned get { return string.joinv ("\n", lines.data); } }
    private GenericArray<string> lines = new GenericArray<string> ();
    private StringBuilder partial = new StringBuilder ();

    /// Runs argv with plain English output and without the variables an AppImage leaves behind. True when it ran.
    public async bool run (string[] argv, Cancellable? cancel, owned Progress? progress) {
        try {
            var l = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
            foreach (var k in new string[] { "APPIMAGE", "APPDIR", "ARGV0", "OWD" }) l.unsetenv (k);
            l.setenv ("LC_ALL", "C.UTF-8", true);
            foreach (var e in env) { int eq = e.index_of ("="); if (eq > 0) l.setenv (e.substring (0, eq), e.substring (eq + 1), true); }
            if (cwd != null) l.set_cwd (cwd);
            var p = l.spawnv (argv);
            ulong handler = 0;
            if (cancel != null) handler = cancel.connect (() => p.force_exit ());
            var stream = p.get_stdout_pipe ();
            uint8[] buf = new uint8[4096];
            ssize_t n;
            try {
                while ((n = yield stream.read_async (buf)) > 0) {
                    for (int i = 0; i < n; i++) {
                        // progress bars rewrite their line with \r: both \r and \n end a line
                        if (buf[i] == '\r' || buf[i] == '\n') { line (partial.str, progress); partial.truncate (0); }
                        else partial.append_c ((char) buf[i]);
                    }
                }
            } catch (Error e) { }
            if (partial.len > 0) line (partial.str, progress);
            try { yield p.wait_async (null); } catch (Error e) { }
            if (cancel != null) cancel.disconnect (handler);
            code = p.get_if_exited () ? p.get_exit_status () : -1;
            return true;
        } catch (Error e) {
            lines.add (e.message);
            return false;
        }
    }

    private void line (string raw, Progress? progress) {
        var l = raw.strip ();
        if (l.length == 0) return;
        int pct = progress_of (l);
        if (pct >= 0 && progress != null) progress (pct);
        lines.add (l);
        while (lines.length > 8) lines.remove_index (0);
    }

    /// The line that says what went wrong: pacman's last "error:", else the last.
    public string reason () {
        for (int i = lines.length - 1; i >= 0; i--) if (lines[i].has_prefix ("error:")) return lines[i];
        return lines.length > 0 ? lines[lines.length - 1] : "it didn't finish";
    }
}

/// One package with an update waiting.
public class PackageUpdate : Object {
    public string name = "";
    public string from = "";
    public string to = "";
}

/// `checkupdates` lines ("name 1.0-1 -> 1.1-1") → updates, by name.
public GenericArray<PackageUpdate> parse_checkupdates (string output) {
    var list = new GenericArray<PackageUpdate> ();
    foreach (var l in output.split ("\n")) {
        string[] p = {};
        foreach (var w in l.strip ().split (" ")) if (w.length > 0) p += w;
        if (p.length < 4 || p[2] != "->") continue;
        var u = new PackageUpdate ();
        u.name = p[0]; u.from = p[1]; u.to = p[3];
        list.add (u);
    }
    list.sort ((a, b) => strcmp (a.name, b.name));
    return list;
}

}
