// SPDX-License-Identifier: GPL-3.0-or-later
// GLib gives each case its own home and cleans it up after a successful run.
public void init_tests (ref unowned string[] args) {
    Test.init (ref args, "isolate_dirs");
    Test.set_nonfatal_assertions ();
}

public void yes (bool ok, string what) {
    if (!ok) {
        // The TAP result only retains the last failure in a case.
        Test.message ("FAIL %s", what);
        Test.fail_printf ("%s", what);
    } else if (Test.verbose ()) Test.message ("ok   %s", what);
}

// Keep fixtures outside the isolated home so Search can distinguish
// absolute paths from paths it should abbreviate with a tilde.
public string test_path (string name) {
    string root = Environment.get_user_cache_dir ();
    if (DirUtils.create_with_parents (root, 0700) != 0)
        error ("Cannot create the test directory %s", root);
    return Path.build_filename (root, name);
}

// A case can edit several independent copies of the same fixture.
public string test_dir (string name) throws FileError {
    string? dir = DirUtils.mkdtemp (test_path (name + "-XXXXXX"));
    if (dir == null) throw new FileError.FAILED ("Cannot create a temporary directory for %s", name);
    return dir;
}

public string fixture (string name) {
    return Path.build_filename (Environment.get_variable ("SHELL_FIXTURES") ?? "test/fixtures", name);
}

public string copy_to_tmp (string name) {
    string dir;
    try { dir = test_dir ("shell-unit"); } catch (Error e) { error ("tmp: %s", e.message); }
    var to = Path.build_filename (dir, name);
    try {
        string text;
        FileUtils.get_contents (fixture (name), out text);
        FileUtils.set_contents (to, text);
    } catch (Error e) { error ("fixture %s: %s", name, e.message); }
    return to;
}
