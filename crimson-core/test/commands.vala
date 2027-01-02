// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

// The test executable is also the child. No installed tools or desktop needed.
private int fixture (string[] args) {
    switch (args[1]) {
    case "arguments":
        assert (args.length == 4 && args[3] == "" && stdin.getc () == FileStream.EOF);
        stdout.puts (args[2]);
        stderr.puts ("diagnostic\n");
        return 17;
    case "locale":
        stdout.puts (Environment.get_variable ("LC_ALL") ?? "");
        break;
    case "both":
        // Either pipe is large enough to deadlock a reader that drains them sequentially.
        for (int i = 0; i < 128; i++) {
            stderr.puts (string.nfill (8192, 'd'));
            stdout.puts (string.nfill (8192, 'o'));
        }
        break;
    case "boundary":
        stdout.puts (string.nfill (16383, 'x') + "€");
        break;
    case "invalid": stderr.putc ((char) 255); break;
    case "nul": stdout.puts ("before"); stdout.putc (0); stdout.puts ("after"); break;
    case "overflow": case "diagnostic-overflow":
        for (int i = 0; i < 257; i++)
            (args[1] == "overflow" ? stdout : stderr).puts (string.nfill (16384, 'x'));
        break;
    case "wait":
        // EOF does not mean the program has exited.
        FileUtils.close (stdout.fileno ());
        FileUtils.close (stderr.fileno ());
        Thread.usleep ((ulong) (10 * TimeSpan.SECOND));
        break;
    case "wrapper":
        // The wrapper exits but its worker still owns the output pipes.
        try { new Subprocess.newv ({ args[0], "worker", args[2], args[3] }, SubprocessFlags.NONE); }
        catch (Error e) { assert_not_reached (); }
        break;
    case "worker":
        try {
            // A stubborn descendant must not outlive group cancellation.
            if (args[3] == "group") Posix.signal (Posix.Signal.TERM, Posix.SIG_IGN);
            var marker = Path.build_filename (args[2], args[3]);
            FileUtils.set_contents (marker + ".ready", "ready");
            for (int i = 0; i < 500; i++) {
                if (FileUtils.test (Path.build_filename (args[2], "release"), FileTest.EXISTS)) {
                    FileUtils.set_contents (marker, "finished");
                    return 0;
                }
                Thread.usleep (10000);
            }
            return 1;
        } catch (Error e) { assert_not_reached (); }
    case "hold": Thread.usleep ((ulong) (10 * TimeSpan.SECOND)); break;
    default: assert_not_reached ();
    }
    return 0;
}

private async void cancellation_scope (string self) throws Error {
    var dir = DirUtils.make_tmp ("crimson-command-XXXXXX");
    var other = new Subprocess.newv ({ self, "worker", dir, "other" }, SubprocessFlags.NONE);
    foreach (var marker in new string[] { "direct", "group" }) {
        var token = new Cancellable ();
        var flags = marker == "group" ? CommandFlags.NEW_PROCESS_GROUP : CommandFlags.NONE;
        var trigger = new TimeoutSource (10);
        trigger.set_callback (() => {
            if (!FileUtils.test (Path.build_filename (dir, marker + ".ready"), FileTest.EXISTS))
                return Source.CONTINUE;
            token.cancel ();
            return Source.REMOVE;
        });
        trigger.attach (MainContext.get_thread_default ());
        try {
            yield run_command ({ self, "wrapper", dir, marker }, 3000, flags, token);
            assert_not_reached ();
        } catch (IOError.CANCELLED e) { }
    }
    FileUtils.set_contents (Path.build_filename (dir, "release"), "go");
    yield other.wait_check_async ();
    var until = get_monotonic_time () + TimeSpan.SECOND;
    while (!FileUtils.test (Path.build_filename (dir, "direct"), FileTest.EXISTS) && get_monotonic_time () < until)
        Thread.usleep (10000);
    foreach (var name in new string[] { "release", "other.ready", "other", "direct.ready", "direct", "group.ready" })
        assert (FileUtils.unlink (Path.build_filename (dir, name)) == 0);
    // The private group was stopped. The default descendant and unrelated worker finished.
    assert (DirUtils.remove (dir) == 0);
}

private async void exercise (string self) throws Error {
    const string argument = "a b ' \" ; * $HOME $(false)\n世界";
    var result = yield run_command ({ self, "arguments", argument, "" }, 3000);
    assert (result.exit_code == 17 && result.output == argument && result.diagnostics == "diagnostic\n");
    result = yield run_command ({ self, "locale" }, 3000, CommandFlags.C_LOCALE);
    assert (result.output == "C");
    result = yield run_command ({ self, "locale" }, 3000);
    assert (result.output == (Environment.get_variable ("LC_ALL") ?? ""));

    result = yield run_command ({ self, "overflow" }, 5000, CommandFlags.DISCARD_STDOUT);
    assert (result.exit_code == 0 && result.output == "");
    result = yield run_command ({ self, "arguments", argument, "" }, 3000, CommandFlags.DISCARD_STDOUT);
    assert (result.exit_code == 17 && result.output == "" && result.diagnostics == "diagnostic\n");
    result = yield run_command ({ self, "arguments", argument, "" }, 3000, CommandFlags.DISCARD_STDERR);
    assert (result.exit_code == 17 && result.output == argument && result.diagnostics == "");
    var silent = CommandFlags.DISCARD_STDOUT | CommandFlags.DISCARD_STDERR;
    result = yield run_command ({ self, "arguments", argument, "" }, 3000, silent);
    assert (result.exit_code == 17 && result.output == "" && result.diagnostics == "");
    try { yield run_command ({ self, "hold" }, 100, silent); assert_not_reached (); }
    catch (IOError.TIMED_OUT e) {}

    result = yield run_command ({ self, "both" }, 5000);
    assert (result.output == string.nfill (1048576, 'o') && result.diagnostics == string.nfill (1048576, 'd'));
    result = yield run_command ({ self, "boundary" }, 3000);
    assert (result.output == string.nfill (16383, 'x') + "€");
    foreach (var what in new string[] { "invalid", "nul", "overflow", "diagnostic-overflow" }) {
        try {
            yield run_command ({ self, what, argument }, 5000);
            assert_not_reached ();
        } catch (Error e) {
            assert (!e.message.contains (argument));
            if (what.has_suffix ("overflow")) assert (e is IOError.MESSAGE_TOO_LARGE);
            else assert (e is IOError.INVALID_DATA);
        }
    }

    try { yield run_command ({}, 1000); assert_not_reached (); }
    catch (IOError.INVALID_ARGUMENT e) {}
    try { yield run_command ({ self, "wait" }, 0); assert_not_reached (); }
    catch (IOError.INVALID_ARGUMENT e) {}
    var missing = self + "/private-missing";
    foreach (var scope in new CommandFlags[] { CommandFlags.NONE, CommandFlags.NEW_PROCESS_GROUP }) {
        try { yield run_command ({ missing, argument }, 3000, scope); assert_not_reached (); }
        catch (SpawnError e) { assert (!e.message.contains (argument) && !e.message.contains (missing)); }
        result = yield run_command ({ self, "arguments", argument, "" }, 3000, scope);
        assert (result.exit_code == 17 && result.output == argument && result.diagnostics == "diagnostic\n");
        try { yield run_command ({ self, "wait" }, 100, scope); assert_not_reached (); }
        catch (IOError.TIMED_OUT e) { }
    }
    result = yield run_command ({ self, "diagnostic-overflow" }, 5000,
        CommandFlags.NEW_PROCESS_GROUP | CommandFlags.DISCARD_STDERR);
    assert (result.exit_code == 0 && result.diagnostics == "");
    yield cancellation_scope (self);

    var cancel = new Cancellable ();
    cancel.cancel ();
    // A missing executable would produce a spawn error if cancellation were checked too late.
    try { yield run_command ({ missing }, 3000, CommandFlags.NONE, cancel); assert_not_reached (); }
    catch (IOError.CANCELLED e) {}

    cancel = new Cancellable ();
    var request = new TimeoutSource (50);
    request.set_callback (() => { cancel.cancel (); return Source.REMOVE; });
    request.attach (MainContext.get_thread_default ());
    try { yield run_command ({ self, "hold" }, 3000, CommandFlags.NONE, cancel); assert_not_reached (); }
    catch (IOError.CANCELLED e) {}

    var token = new Cancellable ();
    try { yield run_command ({ self, "wait" }, 100, CommandFlags.NONE, token); assert_not_reached (); }
    catch (IOError.TIMED_OUT e) {}
    assert (!token.is_cancelled ());
    result = yield run_command ({ self, "locale" }, 3000, CommandFlags.C_LOCALE, token);
    assert (result.exit_code == 0 && result.output == "C");
}

int main (string[] args) {
    if (args.length > 1) return fixture (args);
    // Only this private context runs. Timers on the global default would never fire.
    var context = new MainContext ();
    context.push_thread_default ();
    var loop = new MainLoop (context);
    exercise.begin (args[0], (o, res) => {
        try { exercise.end (res); }
        catch (Error e) { error ("command test: %s", e.message); }
        loop.quit ();
    });
    loop.run ();
    context.pop_thread_default ();
    return 0;
}
