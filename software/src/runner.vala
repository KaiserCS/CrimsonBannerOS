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

/// How a job is going: a percentage when a line gives one (else -1), and the line itself.
public delegate void Progress (int percent, string line);

/// A safe next step, with the original package manager diagnostic shown separately.
public string? recovery_hint (string reason) {
    var l = reason.down ();
    if (l.contains ("signature") || l.contains ("unknown trust") || l.contains ("invalid or corrupted package") || l.contains ("public key"))
        return "Check the system clock and the source's signing key with its maintainer. Keep signature checks enabled.";
    if (l.contains ("update space check") || l.contains ("too full") || l.contains ("no space left") || l.contains ("not enough free disk space"))
        return "Free space on the affected drive, empty the Trash and try again.";
    if (l.contains ("unable to lock database") || l.contains ("could not lock database") || l.contains ("db.lck"))
        return "Wait for other package operations to finish, then retry. If the lock persists, ask the administrator to check for an interrupted update.";
    if (l.contains ("exists in filesystem") || l.contains ("conflicting files"))
        return "Check which package owns the conflicting file with the administrator before retrying. Keep the file in place.";
    if (l.contains ("conflicting dependencies") || l.contains ("breaks dependency") || l.contains ("could not satisfy dependencies"))
        return "Refresh Updates and apply a full system update. If the conflict remains, report the package names to the maintainer.";
    if (l.contains ("authentication agent") || l.contains ("polkit") || l.contains ("password prompt") || l.contains ("permission denied"))
        return "Sign in again and retry with an authorised account. If the password prompt is missing, ask the administrator to check the authentication service.";
    if (l.contains ("target not found") || l.contains ("no remote refs found") || l.contains ("nothing matches"))
        return "Refresh the catalogue and check that the package is available from the selected source.";
    if (l.contains ("could not resolve") || l.contains ("couldn't resolve") || l.contains ("timed out") || l.contains ("failed retrieving file") || l.contains ("network is unreachable") || l.contains ("could not connect"))
        return "Check your internet connection and retry. If only this source fails, check its mirror or service status.";
    return null;
}

public string failure_details (string diagnostic) {
    var hint = recovery_hint (diagnostic) ?? "Refresh the installed list and check what changed. If the problem persists, share this diagnostic with the maintainer.";
    return hint + "\n\n" + diagnostic;
}

/// A program run to its end, its output read as it comes: progress reported, the last eight lines kept.
public class Job : Object {
    public int code = -1;
    public string? cwd;                       // where it runs (makepkg: the build script's folder)
    public string[] env = {};                 // NAME=value, set for it
    public string tail { owned get { return string.joinv ("\n", lines.data); } }
    private GenericArray<string> lines = new GenericArray<string> ();
    private string? diagnostic;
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
        if (progress != null) progress (progress_of (l), l);
        // Generic transaction summaries and progress can displace the cause from the tail.
        if (recovery_hint (l) != null && (diagnostic == null || l.has_prefix ("error: Update space check:")))
            diagnostic = l;
        lines.add (l);
        while (lines.length > 8) lines.remove_index (0);
    }

    /// The line that says what went wrong: pacman's last "error:", else the last.
    public string reason () {
        if (diagnostic != null) return diagnostic;
        // Keep the actionable diagnostic ahead of pacman's generic transaction failure.
        foreach (var l in lines.data)
            if (l.has_prefix ("error: Update space check:") || l.contains ("too full:") || l.contains ("not enough free disk space")) return l;
        for (int i = lines.length - 1; i >= 0; i--) if (lines[i].has_prefix ("error:")) return lines[i];
        return lines.length > 0 ? lines[lines.length - 1] : "it didn't finish";
    }
}

/// Where pacman is, from one of its lines: the stage (0 getting the lists, 1 downloading, 2 checking, 3 installing,
/// 4 finishing up), and for steps it counts ("( 12/43) upgrading gmic") the step, the count and the package.
public class PacmanStep : Object {
    public int stage;
    public int n;
    public int total;
    public string package = "";
    public string verb = "";
}

public PacmanStep? pacman_step (string raw) {
    var l = raw.strip ();
    var s = new PacmanStep ();
    if (l.has_prefix (":: Synchronizing")) { s.stage = 0; return s; }
    if (l.has_prefix (":: Retrieving") || l.has_prefix ("downloading ")) { s.stage = 1; return s; }
    if (l.has_prefix (":: Running post-transaction") || l.has_prefix (":: Processing package changes")) { s.stage = l.has_prefix (":: Running") ? 4 : 3; return s; }
    if (!l.has_prefix ("(")) return null;
    int close = l.index_of (")");
    if (close < 0) return null;
    var count = l.substring (1, close - 1).strip ().split ("/");
    if (count.length != 2) return null;
    s.n = int.parse (count[0]);
    s.total = int.parse (count[1]);
    if (s.n <= 0 || s.total <= 0) return null;
    var rest = l.substring (close + 1).strip ();
    if (rest.has_prefix ("checking") || rest.has_prefix ("loading")) { s.stage = 2; s.verb = rest; return s; }
    foreach (var v in new string[] { "upgrading", "installing", "reinstalling", "removing", "downgrading" })
        if (rest.has_prefix (v + " ")) {
            s.stage = 3;
            s.verb = v;
            var p = rest.substring (v.length + 1).strip ();
            int sp = p.index_of (" ");
            s.package = sp > 0 ? p.substring (0, sp) : p;
            if (s.package.has_suffix ("...")) s.package = s.package.substring (0, s.package.length - 3);
            return s;
        }
    s.stage = 4;           // a hook's count: "(1/5) Arming ConditionNeedsUpdate..."
    s.verb = rest;
    return s;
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
