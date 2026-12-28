// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

// Optional integration test. TMPDIR must be a disposable 1 MiB filesystem.
// Bound the fixture even if the caller forgot to mount it.
private void full_disk (bool shared) throws Error {
    var root = DirUtils.make_tmp ("full-XXXXXX");
    var path = Path.build_filename (root, "record");
    var filler = Path.build_filename (root, "filler");
    var edits = string.nfill (480 * 1024, 'x');
    var recovery = new Recovery ("crimson-test");
    var working = new WorkingFile ();
    working.save (path, "original");
    save_private (filler, string.nfill (768 * 1024, 'y'));
    if (shared) recovery.checkpoint (path, "earlier edits");
    try { working.save (path, edits, recovery); assert_not_reached (); }
    catch (FileError.NOSPC e) { }
    assert (read_text (path) == "original" && recovery.protected_copy == !shared);
    recovery.leave ();
    var copies = recovery.pending ();
    var expected = shared ? "earlier edits" : edits;
    assert (copies.length == 1 && copies[0].read () == expected);
    if (!shared) {
        try { copies[0].restore (root, ".json", edits); assert_not_reached (); }
        catch (FileError.NOSPC e) { }
        assert (copies[0].read () == edits && read_text (path) == "original");
    }
    assert (FileUtils.remove (filler) == 0);
    var restored = copies[0].restore (root, ".json", expected);
    assert (read_text (restored) == expected && read_text (path) == "original");
    assert (copies[0].discard () && FileUtils.remove (restored) == 0);
    working.save (path, edits, recovery);
    assert (read_text (path) == edits && !recovery.protected_copy);
    assert (FileUtils.remove (path) == 0 && DirUtils.remove (root) == 0);
}

int main (string[] args) {
    try {
        if (args.length == 2 && (args[1] == "--full-disk" || args[1] == "--shared-disk")) {
            bool shared = args[1] == "--shared-disk";
            var state = File.new_for_path (shared ? Environment.get_tmp_dir () : "/tmp")
                .get_child ("crimson-state-" + Uuid.string_random ());
            Environment.set_variable ("XDG_STATE_HOME", state.get_path (), true);
            full_disk (shared);
            state.get_child ("crimson-test").get_child ("recovery").delete ();
            state.get_child ("crimson-test").delete ();
            state.delete ();
            return 0;
        }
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
