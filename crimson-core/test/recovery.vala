// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

int main (string[] args) {
    try {
        var child = args.length == 2 && args[1] == "--interrupt";
        if (!child) {
            var root = DirUtils.make_tmp ("crimson-recovery-XXXXXX");
            Environment.set_variable ("XDG_STATE_HOME", root, true);
        }
        var working = new WorkingFile ();
        var recovery = new Recovery ("crimson-test");
        var path = Path.build_filename (Environment.get_user_state_dir (), "original.json");
        if (child) {
            recovery.checkpoint (path, "interrupted");
            // Exit without running any application shutdown or save callbacks.
            Process.exit (0);
        }

        save_private (path, "original");
        Process.spawn_sync (null, { args[0], "--interrupt" }, null, 0, null);
        var pending = recovery.pending ();
        assert (pending.length == 1 && pending[0].read () == "interrupted");
        assert (pending[0].saved_at ().length > 0);
        assert (recovery.pending ().length == 0);
        assert (new Recovery ("another-app").pending ().length == 0);
        var snapshot = pending[0];
        var folder = Environment.get_user_state_dir ();
        try { snapshot.restore (folder, ".json", "different"); assert_not_reached (); } catch (IOError.BUSY e) {}
        try { snapshot.restore (path, ".json", snapshot.read ()); assert_not_reached (); } catch (Error e) {}
        var restored = snapshot.restore (folder, ".json", snapshot.read ());
        assert (read_text (restored) == "interrupted" && read_text (path) == "original");
        var info = File.new_for_path (restored).query_info (FileAttribute.UNIX_MODE, 0);
        assert ((info.get_attribute_uint32 (FileAttribute.UNIX_MODE) & 0777) == 0600);
        assert (snapshot.discard () && recovery.pending ().length == 0);

        var blocked = Path.build_filename (folder, "blocked");
        DirUtils.create (blocked, 0700);
        foreach (var text in new string[] { "first", "second" }) {
            try { working.save (blocked, text, recovery); assert_not_reached (); } catch (FileError e) {}
            assert (recovery.protected_copy && recovery.pending ().length == 0);
        }
        recovery.leave ();
        var after = recovery.pending ();
        assert (after.length == 1 && after[0].read () == "second");
        assert (after[0].discard ());
        try { working.save (blocked, "retry", recovery); assert_not_reached (); } catch (FileError e) {}
        DirUtils.remove (blocked);
        working.save (blocked, "retry", recovery);
        assert (!recovery.protected_copy && read_text (blocked) == "retry");
        assert (recovery.pending ().length == 0);
        // An unavailable state folder must not block an otherwise good save.
        var invalid = new Recovery ("../outside");
        try { invalid.checkpoint (path, "invalid"); assert_not_reached (); } catch (IOError.INVALID_ARGUMENT e) {}
        var unavailable = new Recovery ("original.json");
        working.save (blocked, "saved", unavailable);
        assert (read_text (blocked) == "saved" && read_text (path) == "original");
        foreach (var file in new string[] { path, restored, blocked }) assert (FileUtils.remove (file) == 0);
        assert (DirUtils.remove (Path.build_filename (folder, "crimson-test", "recovery")) == 0);
        assert (DirUtils.remove (Path.build_filename (folder, "crimson-test")) == 0);
        assert (DirUtils.remove (folder) == 0);
    } catch (Error e) { error ("%s", e.message); }
    return 0;
}
