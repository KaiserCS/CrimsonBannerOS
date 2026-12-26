// SPDX-License-Identifier: GPL-3.0-or-later
// The programs that read and write PDFs for Folio: its own reader (reader.vala, on Poppler) and qpdf. A PDF can come from
// anyone, so both run inside bubblewrap, with no network, no environment and only the document's working folder.
namespace Folio {

public errordomain Trouble {
    PASSWORD,       // it's locked, or the password is wrong
    TOOL,           // a program is missing or can't run here
    BROKEN,         // the file can't be read
    FAILED
}

public class Tools : Object {
    /// The document's own folder: the copies being worked from. Only this person can read it, and it goes when the window does.
    public string folder { get; private set; }
    private int counter = 0;

    public Tools () throws Error {
        clear_old ();
        var home = home_folder ();
        DirUtils.create_with_parents (home, 0700);
        folder = DirUtils.mkdtemp (Path.build_filename (home, "%d-XXXXXX".printf (Posix.getpid ())));
        if (folder == null) throw new Trouble.FAILED ("there's no room to work in %s", home);
    }

    private static string home_folder () {
        return Path.build_filename (Environment.get_user_cache_dir (), "crimson-folio");
    }

    /// Folders left by a Folio that was killed.
    private static void clear_old () {
        try {
            var d = Dir.open (home_folder ());
            string? n;
            while ((n = d.read_name ()) != null) {
                int pid = int.parse (n.split ("-")[0]);
                if (pid > 0 && pid != Posix.getpid () && Posix.kill ((Posix.pid_t) pid, 0) != 0 && Posix.errno == Posix.ESRCH)
                    remove_folder (Path.build_filename (home_folder (), n));
            }
        } catch (Error e) { }               // none yet
    }

    private static void remove_folder (string path) {
        try {
            var d = Dir.open (path);
            string? n;
            while ((n = d.read_name ()) != null) FileUtils.unlink (Path.build_filename (path, n));
        } catch (Error e) { }
        DirUtils.remove (path);
    }

    public void clear () { remove_folder (folder); }

    /// A name for a new file in the folder.
    public string fresh (string kind) { return "%s-%d".printf (kind, ++counter); }

    public string at (string name) { return Path.build_filename (folder, name); }

    /// What starts <program> with nothing of the person's in reach but the folder, as /work.
    private string[] inside (string program, bool write) throws Error {
        // for a developer's machine or container that allows no user namespaces; never set by the desktop
        if (Environment.get_variable ("CRIMSON_FOLIO_SANDBOX") == "off") return { program };
        var bwrap = Environment.find_program_in_path ("bwrap");
        if (bwrap == null) throw new Trouble.TOOL ("bubblewrap isn't installed, and Folio opens nothing without it");
        string[] a = { bwrap, "--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--setenv", "LANG", "C.UTF-8", "--ro-bind", "/usr", "/usr" };
        foreach (var d in new string[] { "/bin", "/lib", "/lib64", "/etc/fonts", "/etc/ld.so.cache", "/var/cache/fontconfig" }) { a += "--ro-bind-try"; a += d; a += d; }
        foreach (var d in new string[] { "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", write ? "--bind" : "--ro-bind", folder, "/work", "--chdir", "/work" }) a += d;
        if (!program.has_prefix ("/usr/")) { a += "--ro-bind"; a += program; a += "/tmp/program"; a += "/tmp/program"; }
        else a += program;
        return a;
    }

    /// Our reader, started and waiting for its first question.
    public Subprocess start_reader () throws Error {
        var l = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        if (Environment.get_variable ("CRIMSON_FOLIO_SANDBOX") == "off") l.set_cwd (folder);
        return l.spawnv (inside (reader_program (), false));
    }

    private static string reader_program () throws Error {
        var said = Environment.get_variable ("CRIMSON_FOLIO_READER");
        string[] places = {};
        if (said != null) places += said;
        try { places += Path.build_filename (Path.get_dirname (FileUtils.read_link ("/proc/self/exe")), "crimson-folio-reader"); } catch (Error e) { }
        places += "/usr/lib/crimson-folio/crimson-folio-reader";
        places += "/usr/local/lib/crimson-folio/crimson-folio-reader";
        foreach (var p in places) if (FileUtils.test (p, FileTest.IS_EXECUTABLE)) return p;
        throw new Trouble.TOOL ("Folio's reader isn't installed");
    }

    /// Runs qpdf on files in the folder, and gives what it says. The arguments go in through a pipe, so a password is never
    /// on a command line, where others on this computer could see it.
    public async string qpdf (string[] args) throws Error {
        var program = Environment.find_program_in_path ("qpdf");
        if (program == null) throw new Trouble.TOOL ("qpdf isn't installed");
        foreach (var a in args) if ("\n" in a) throw new Trouble.FAILED ("a line break can't be part of that");
        var l = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
        if (Environment.get_variable ("CRIMSON_FOLIO_SANDBOX") == "off") l.set_cwd (folder);
        var command = inside (program, true);
        foreach (var a in new string[] { "--no-warn", "--warning-exit-0", "@-" }) command += a;
        var p = l.spawnv (command);
        Bytes? said, wrong;
        yield p.communicate_async (new Bytes ((string.joinv ("\n", args) + "\n").data), null, out said, out wrong);
        if (!p.get_successful ()) {
            var why = wrong == null ? "" : words (wrong);
            if ("invalid password" in why) throw new Trouble.PASSWORD ("the password isn't right");
            if (why.has_prefix ("bwrap:")) throw new Trouble.TOOL ("bubblewrap can't start here: %s", why.strip ());
            debug ("qpdf: %s", why);
            throw new Trouble.FAILED ("%s", plain (why));
        }
        return said == null ? "" : words (said);
    }

    private static string words (Bytes b) {
        var s = new StringBuilder.sized (b.get_size () + 1);
        s.append_len ((string) b.get_data (), (ssize_t) b.get_size ());
        return s.str.make_valid ();
    }

    /// The last thing qpdf said, without its name and the file's.
    private static string plain (string why) {
        var last = "";
        foreach (var line in why.split ("\n")) if (line.strip () != "" && !line.has_prefix ("For help") && !line.has_prefix ("Usage")) last = line.strip ();
        if (last.has_prefix ("qpdf: ")) last = last.substring (6);
        return last == "" ? "the PDF couldn't be written" : last;
    }
}

}
