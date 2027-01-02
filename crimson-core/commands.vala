// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

[Flags]
public enum CommandFlags {
    NONE = 0,
    C_LOCALE,
    DISCARD_STDOUT,
    DISCARD_STDERR,
    NEW_PROCESS_GROUP
}

/// A normal exit, including non-zero codes that have meaning to a particular tool.
public class CommandResult : Object {
    public int exit_code { get; internal set; }
    public string output { get; internal set; default = ""; }
    public string diagnostics { get; internal set; default = ""; }
}

// A wrapper such as checkupdates can leave workers holding its pipes or database.
// Only the opt-in path owns a process group. Keep its leader unreaped until both
// pipes are done so the numeric group ID cannot be reused while we can signal it.
private class CommandChild : Object {
    private Subprocess? direct;
    private Pid leader;
    private bool stopping_group;
    public InputStream? output;
    public InputStream? diagnostics;

    [CCode (cname = "G_SPAWN_CLOEXEC_PIPES", cheader_filename = "glib.h")]
    private extern const SpawnFlags CLOEXEC_PIPES;

    // Runs between fork and exec. Only async-signal-safe operations belong here.
    private static void isolate () {
        if (Posix.setsid () < 0) Posix._exit (125);
    }

    public CommandChild (string[] argv, CommandFlags flags) throws Error {
        try {
            if (CommandFlags.NEW_PROCESS_GROUP in flags) {
                string[]? env = null;
                if (CommandFlags.C_LOCALE in flags) env = Environ.set_variable (Environ.get (), "LC_ALL", "C");
                int out_fd, err_fd;
                Process.spawn_async_with_pipes (null, argv, env,
                    SpawnFlags.SEARCH_PATH | SpawnFlags.DO_NOT_REAP_CHILD | CLOEXEC_PIPES,
                    isolate, out leader, null, out out_fd, out err_fd);
                output = new UnixInputStream (out_fd, true);
                diagnostics = new UnixInputStream (err_fd, true);
            } else {
                bool stdout_pipe = !(CommandFlags.DISCARD_STDOUT in flags);
                bool stderr_pipe = !(CommandFlags.DISCARD_STDERR in flags);
                var launcher = new SubprocessLauncher ((stdout_pipe ? SubprocessFlags.STDOUT_PIPE : SubprocessFlags.STDOUT_SILENCE)
                    | (stderr_pipe ? SubprocessFlags.STDERR_PIPE : SubprocessFlags.STDERR_SILENCE));
                if (CommandFlags.C_LOCALE in flags) launcher.setenv ("LC_ALL", "C", true);
                direct = launcher.spawnv (argv);
                if (stdout_pipe) output = direct.get_stdout_pipe ();
                if (stderr_pipe) diagnostics = direct.get_stderr_pipe ();
            }
        } catch (Error e) {
            // GLib's original error can include the full path to a private executable.
            int code = e.domain == SpawnError.quark () ? e.code : SpawnError.FAILED;
            throw new Error (SpawnError.quark (), code, "The command could not be started.");
        }
    }

    public void stop () {
        if (direct != null) direct.force_exit ();
        else if ((int) leader > 1) {
            // checkupdates uses a TERM trap to release its temporary database lock.
            stopping_group = true;
            Posix.kill (-(int) leader, Posix.Signal.TERM);
        }
    }

    public async int wait_status () throws Error {
        if (direct != null) {
            yield direct.wait_async ();
            return direct.get_status ();
        }
        // Only this main context can signal or reap the leader. A GLib child
        // watch on versions before 2.78 could reap it on a different thread.
        int status;
        while (true) {
            if (stopping_group) {
                // The group can contain workers that ignore TERM. Keep the
                // leader unreaped through the grace period and final signal.
                var grace = new TimeoutSource (150);
                grace.set_callback (wait_status.callback);
                grace.attach (MainContext.get_thread_default ());
                yield;
                Posix.kill (-(int) leader, Posix.Signal.KILL);
                stopping_group = false;
            }
            int pid = Posix.waitpid ((int) leader, out status, Posix.WNOHANG);
            if (pid > 0) break;
            if (pid < 0) {
                if (errno == Posix.EINTR) continue;
                leader = (Pid) 0;
                throw new IOError.FAILED ("Could not wait for the command.");
            }
            // Normally the command has already exited by EOF.
            var tick = new TimeoutSource (10);
            tick.set_callback (wait_status.callback);
            tick.attach (MainContext.get_thread_default ());
            yield;
        }
        Process.close_pid (leader);
        leader = (Pid) 0;
        return status;
    }
}

// Keep reading after the limit so a writer is never blocked or interrupted just
// because it was verbose. Never return a truncated package list as a success.
private async string read_command_pipe (InputStream stream, Cancellable stop, bool discard) throws Error {
    const int LIMIT = 4 * 1024 * 1024;
    var text = new StringBuilder ();
    var buffer = new uint8[16384];
    bool overflow = false;
    ssize_t n;
    while ((n = yield stream.read_async (buffer, Priority.DEFAULT, stop)) > 0) {
        if (discard) continue;
        if (text.len + n > LIMIT) overflow = true;
        if (!overflow) text.append_len ((string) buffer, n);
    }
    if (overflow) throw new IOError.MESSAGE_TOO_LARGE ("Command output exceeded 4 MiB.");
    // Validate after joining the chunks. A character may cross a read boundary.
    if (!text.str.validate_len (text.len))
        throw new IOError.INVALID_DATA ("Command output contains invalid UTF-8 or a zero byte.");
    return text.str;
}

/// Run a finite text command directly, with no shell or inherited stdin.
/// Deadlines and cancellation apply to both pipes and the direct child.
/// NEW_PROCESS_GROUP also stops descendants still in the isolated group.
public async CommandResult run_command (string[] argv, uint timeout_ms, CommandFlags flags = CommandFlags.NONE,
                                       Cancellable? cancellable = null) throws Error {
    if (argv.length == 0 || argv[0] == null || argv[0] == "" || timeout_ms == 0)
        throw new IOError.INVALID_ARGUMENT ("A program and a positive timeout are required.");
    foreach (var arg in argv)
        if (arg == null) throw new IOError.INVALID_ARGUMENT ("A command argument is missing.");
    if (cancellable != null) cancellable.set_error_if_cancelled ();

    var child = new CommandChild (argv, flags);
    var stop = new Cancellable ();
    var context = MainContext.get_thread_default ();
    var deadline = new TimeoutSource (timeout_ms);
    bool expired = false;
    deadline.set_callback (() => {
        if (stop.is_cancelled ()) return Source.REMOVE;
        expired = true;
        stop.cancel ();
        child.stop ();
        return Source.REMOVE;
    });
    deadline.attach (context);
    CancellableSource? request = null;
    if (cancellable != null) {
        request = new CancellableSource (cancellable);
        request.set_callback (() => {
            if (stop.is_cancelled ()) return Source.REMOVE;
            stop.cancel ();
            child.stop ();
            return Source.REMOVE;
        });
        request.attach (context);
    }

    var result = new CommandResult ();
    try {
        // Drain both pipes concurrently, even if one stream fills before the other.
        InputStream[] pipes = {};
        if (child.output != null) pipes += child.output;
        if (child.diagnostics != null) pipes += child.diagnostics;
        int pending = pipes.length;
        Error? failure = null;
        SourceFunc resume = run_command.callback;
        foreach (var pipe in pipes) {
            bool diagnostic = pipe == child.diagnostics;
            bool discard = (diagnostic ? CommandFlags.DISCARD_STDERR : CommandFlags.DISCARD_STDOUT) in flags;
            read_command_pipe.begin (pipe, stop, discard, (o, res) => {
                try {
                    var text = read_command_pipe.end (res);
                    if (diagnostic) result.diagnostics = text;
                    else result.output = text;
                } catch (Error e) {
                    if (failure == null) failure = e;
                }
                if (--pending == 0) resume ();
            });
        }
        if (pending != 0) yield;
        // Always reap the direct child, including after cancellation.
        int status = yield child.wait_status ();
        if (expired) throw new IOError.TIMED_OUT ("The command timed out.");
        if (cancellable != null) cancellable.set_error_if_cancelled ();
        if (failure != null) throw failure;
        if (!Process.if_exited (status)) throw new IOError.FAILED ("The command was interrupted.");
        result.exit_code = Process.exit_status (status);
        return result;
    } finally {
        deadline.destroy ();
        if (request != null) request.destroy ();
    }
}

}
