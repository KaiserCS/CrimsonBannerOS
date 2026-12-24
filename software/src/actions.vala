// SPDX-License-Identifier: GPL-3.0-or-later
// What Software does to the computer: Flatpaks through the flatpak command (your own installation, no password),
// pacman packages through pkexec (polkit asks for the administrator password; Arch updates everything together, so
// installing brings the system up to date too), the AUR's packages built by yay (which asks through pkexec too), and
// AppImages downloaded, checked against their checksum, kept in
// ~/Applications and given a Start menu entry. Each returns null when it worked, else why not, in plain words.
namespace Software {

public string? flatpak_program () { return Environment.find_program_in_path ("flatpak"); }
public bool pacman_here () { return Environment.find_program_in_path ("pacman") != null && Environment.find_program_in_path ("pkexec") != null; }

/// Runs a program to its end and gives its output (stdout and stderr), or null when it couldn't start.
public async string? output_of (string[] argv, int seconds, out int code) {
    code = -1;
    try {
        var l = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
        l.setenv ("LC_ALL", "C.UTF-8", true);
        var p = l.spawnv (argv);
        uint t = Timeout.add_seconds (seconds, () => { p.force_exit (); return GLib.Source.REMOVE; });
        string? out_text, err;
        yield p.communicate_utf8_async (null, null, out out_text, out err);
        GLib.Source.remove (t);
        code = p.get_if_exited () ? p.get_exit_status () : -1;
        return out_text ?? "";
    } catch (Error e) { return null; }
}

private async string? job (string[] argv, owned Progress? progress, Cancellable? cancel) {
    var j = new Job ();
    if (!yield j.run (argv, cancel, (owned) progress)) return j.reason ();
    if (cancel != null && cancel.is_cancelled ()) return "cancelled";
    return j.code == 0 ? null : j.reason ();
}

// ── Flatpak ──

/// Adds Flathub for you and fetches its catalogue (a few megabytes).
public async string? flatpak_prepare (Cancellable? cancel) {
    var fp = flatpak_program ();
    if (fp == null) return "Flatpak isn't installed.";
    var err = yield job ({ fp, "remote-add", "--user", "--if-not-exists", FLATHUB, FLATHUB_REPO }, null, cancel);
    if (err != null) return "Couldn't add Flathub: " + err;
    err = yield job ({ fp, "update", "--user", "--appstream", "--noninteractive", FLATHUB }, null, cancel);
    return err == null ? null : "Couldn't fetch Flathub's catalogue: " + err;
}

public async GenericArray<FlatpakInstalled> flatpak_installed () {
    var fp = flatpak_program ();
    if (fp == null) return new GenericArray<FlatpakInstalled> ();
    int code;
    var text = yield output_of ({ fp, "list", "--app", "--columns=application,name,version,branch,installation,origin" }, 20, out code);
    return code == 0 && text != null ? parse_flatpak_list (text) : new GenericArray<FlatpakInstalled> ();
}

/// The ids of installed programs with an update waiting.
public async GenericSet<string> flatpak_updates () {
    var set = new GenericSet<string> (str_hash, str_equal);
    var fp = flatpak_program ();
    if (fp == null) return set;
    foreach (var where in new string[] { "--user", "--system" }) {
        int code;
        var text = yield output_of ({ fp, "remote-ls", where, "--updates", "--app", "--columns=application" }, 60, out code);
        if (code == 0 && text != null) foreach (var l in text.split ("\n")) if (l.contains (".")) set.add (l.strip ());
    }
    return set;
}

private string where_flag (string? installation) { return installation == "system" ? "--system" : "--user"; }

public async string? flatpak_install (Method m, owned Progress? progress, Cancellable? cancel) {
    var fp = flatpak_program ();
    if (fp == null) return "Flatpak isn't installed.";
    var remote = m.remote ?? FLATHUB;
    if (m.remote_url != null && m.remote_url.has_prefix ("https://")) {
        var e = yield job ({ fp, "remote-add", "--user", "--if-not-exists", remote, m.remote_url }, null, cancel);
        if (e != null) return "Couldn't add %s: %s".printf (remote, e);
    }
    return yield job ({ fp, "install", "--user", "--noninteractive", "-y", remote, m.ref_name }, (owned) progress, cancel);
}

public async string? flatpak_remove (string id, string? installation, Cancellable? cancel) {
    var fp = flatpak_program ();
    if (fp == null) return "Flatpak isn't installed.";
    return yield job ({ fp, "uninstall", where_flag (installation), "--noninteractive", "-y", id }, null, cancel);
}

/// One program's update, or (id null) all of them.
public async string? flatpak_update (string? id, string? installation, owned Progress? progress, Cancellable? cancel) {
    var fp = flatpak_program ();
    if (fp == null) return "Flatpak isn't installed.";
    string[] argv = { fp, "update" };
    if (id != null) argv += where_flag (installation);
    argv += "--noninteractive"; argv += "-y";
    if (id != null) argv += id;
    return yield job (argv, (owned) progress, cancel);
}

public bool flatpak_run (string id) {
    var fp = flatpak_program ();
    if (fp == null) return false;
    try { Process.spawn_async (null, { fp, "run", id }, null, SpawnFlags.SEARCH_PATH, null, null); return true; }
    catch (SpawnError e) { return false; }
}

// ── pacman ──

/// pacman as root, through pkexec (the password prompt).
public async string? pacman_as_root (string[] args, owned Progress? progress, Cancellable? cancel) {
    var pkexec = Environment.find_program_in_path ("pkexec");
    var pacman = Environment.find_program_in_path ("pacman");
    if (pkexec == null || pacman == null) return "pacman and pkexec are needed for this";
    string[] argv = { pkexec, pacman };
    const string config = "/usr/share/crimson-banner/pacman.conf";
    if (args.length > 0 && args[0] == "-Syu" && FileUtils.test (config, FileTest.IS_REGULAR)) {
        argv += "--config";
        argv += config;
    }
    foreach (var a in args) argv += a;
    var j = new Job ();
    if (!yield j.run (argv, cancel, (owned) progress)) return j.reason ();
    if (cancel != null && cancel.is_cancelled ()) return "cancelled";
    if (j.code == 0) return null;
    return pkexec_said (j) ?? j.reason ();
}

/// What pkexec's refusal means, in words (126: the prompt was closed; 127: polkit said no, which with no prompt shown
/// means no agent answered for the session: polkit says "Not authorized" then too), with
/// pkexec's own words after it; null when pkexec didn't refuse (the command itself failed).
public string? pkexec_said (Job j) {
    if (j.code != 126 && j.code != 127) return null;
    string? own = null;
    foreach (var l in j.tail.split ("\n")) if (l.contains ("pkexec") || l.contains ("authentication agent") || l.contains ("Not authorized") || l.contains ("dismissed")) own = l.strip ();
    string why;
    if (own != null && own.contains ("No authentication agent"))
        why = "no password prompt is running in this session (polkit found no authentication agent)";
    else if (own != null && own.contains ("dismissed"))
        why = "the password prompt was closed";
    else if (j.code == 126)
        why = "the password prompt was closed";
    else
        why = "polkit said no without asking for a password: no password prompt answered in this session (the shell's, which Crimson Banner starts at sign-in)";
    return own != null && !why.contains (own) ? "%s. pkexec said: %s".printf (why, own) : why;
}

/// Which of these packages are installed.
public async GenericSet<string> pacman_installed (string[] names) {
    var set = new GenericSet<string> (str_hash, str_equal);
    var pacman = Environment.find_program_in_path ("pacman");
    if (names.length == 0 || pacman == null) return set;
    string[] argv = { pacman, "-Qq" };
    foreach (var n in names) argv += n;
    int code;
    var text = yield output_of (argv, 30, out code);
    if (text != null) foreach (var l in text.split ("\n")) foreach (var n in names) if (l.strip () == n) set.add (n);
    return set;
}

/// Installs packages, with the system brought up to date in the same go, as Arch expects.
public async string? pacman_install (string[] names, owned Progress? progress, Cancellable? cancel) {
    string[] args = { "-Syu", "--needed", "--noconfirm" };
    foreach (var n in names) args += n;
    return yield pacman_as_root (args, (owned) progress, cancel);
}

/// Removes packages with what only they needed.
public async string? pacman_remove (string[] names, owned Progress? progress, Cancellable? cancel) {
    var here = yield pacman_installed (names);
    if (here.length == 0) return null;
    string[] args = { "-Rns", "--noconfirm" };
    foreach (var n in names) if (here.contains (n)) args += n;
    return yield pacman_as_root (args, (owned) progress, cancel);
}

/// The system's updates waiting: checkupdates (pacman-contrib) fetches fresh lists into a copy of pacman's
/// database, with no password and without touching the system's own; without it, what the last sync knew.
public async GenericArray<PackageUpdate> system_updates (out string? error) {
    error = null;
    int code;
    var cu = Environment.find_program_in_path ("checkupdates");
    if (cu != null) {
        var text = yield output_of ({ cu }, 300, out code);
        if (code == 2) return new GenericArray<PackageUpdate> ();      // nothing to update
        if (code != 0 || text == null) { error = "Check your connection and refresh Updates. If this continues, ask the administrator to check the repository mirrors (checkupdates failed)."; return new GenericArray<PackageUpdate> (); }
        return parse_checkupdates (text);
    }
    var pacman = Environment.find_program_in_path ("pacman");
    if (pacman == null) { error = "this system isn't updated with pacman"; return new GenericArray<PackageUpdate> (); }
    var text = yield output_of ({ pacman, "-Qu" }, 60, out code);
    if ((code != 0 && code != 1) || text == null) { error = "Ask the administrator to check the local package database (pacman -Qu failed)."; return new GenericArray<PackageUpdate> (); }
    return parse_checkupdates (text);
}

/// Brings the whole system up to date.
public async string? system_upgrade (owned Progress? progress, Cancellable? cancel) {
    return yield pacman_as_root ({ "-Syu", "--noconfirm" }, (owned) progress, cancel);
}

/// Adds [crimson-banner-apps] to pacman (the password is asked for), for the first of our programs.
public async string? enable_apps_repo () {
    if (apps_repo_enabled ()) return null;
    var helper = Environment.find_program_in_path ("crimson-apps-repo");
    var pkexec = Environment.find_program_in_path ("pkexec");
    if (helper == null || pkexec == null) return "crimson-apps-repo or pkexec is missing, so the apps repository can't be added";
    int code;
    var text = yield output_of ({ pkexec, helper, "enable" }, 300, out code);
    if (code == 0) return null;
    if (code == 126 || code == 127) return "the password wasn't given";
    var lines = (text ?? "").strip ().split ("\n");
    return lines.length > 0 && lines[lines.length - 1].length > 0 ? lines[lines.length - 1] : "it didn't work";
}

// ── Arch's repositories ──

/// Every package in this system's repositories (pacman -Si, from the lists on this computer): tens of megabytes of
/// text, so it's read away from the window.
public GenericArray<Item> arch_catalogue () {
    var pacman = Environment.find_program_in_path ("pacman");
    if (pacman == null) return new GenericArray<Item> ();
    try {
        var l = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        l.setenv ("LC_ALL", "C.UTF-8", true);
        var p = l.spawnv ({ pacman, "-Si" });
        string? text, err;
        p.communicate_utf8 (null, null, out text, out err);
        return parse_pacman_info (text ?? "");
    } catch (Error e) { return new GenericArray<Item> (); }
}

/// What's installed, with its version.
public async HashTable<string, string> pacman_versions () {
    var pacman = Environment.find_program_in_path ("pacman");
    if (pacman == null) return new HashTable<string, string> (str_hash, str_equal);
    int code;
    var text = yield output_of ({ pacman, "-Q" }, 30, out code);
    return parse_pacman_q (code == 0 && text != null ? text : "");
}

/// The Start menu entries pacman's packages brought, by package.
public async HashTable<string, GenericArray<string>> package_entries () {
    const string FOLDER = "/usr/share/applications";
    var pacman = Environment.find_program_in_path ("pacman");
    string[] argv = { pacman ?? "", "-Qo" };
    try {
        var d = Dir.open (FOLDER);
        string? n;
        while ((n = d.read_name ()) != null) if (n.has_suffix (".desktop")) argv += Path.build_filename (FOLDER, n);
    } catch (Error e) { }
    if (pacman == null || argv.length == 2) return parse_owners ("");
    // an entry no package owns makes pacman answer with an error, beside the answers for the rest
    int code;
    return parse_owners ((yield output_of (argv, 30, out code)) ?? "");
}

/// The packages Software installed from Arch's repositories and the AUR (~/.local/share/redstaros/software-packages:
/// "arch NAME" or "aur NAME" a line), so Installed can show them among the system's thousand.
private string package_records_file () {
    return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "software-packages");
}

public HashTable<string, string> load_package_records () {
    var t = new HashTable<string, string> (str_hash, str_equal);
    try {
        string text;
        FileUtils.get_contents (package_records_file (), out text);
        foreach (var l in text.split ("\n")) {
            var p = l.strip ().split (" ");
            if (p.length == 2 && (p[0] == "arch" || p[0] == "aur") && aur_name_ok (p[1])) t.insert (p[1], p[0]);
        }
    } catch (Error e) { }
    return t;
}

public void save_package_records (HashTable<string, string> t) {
    var s = new StringBuilder ();
    var names = t.get_keys ();
    names.sort (strcmp);
    foreach (var n in names) s.append ("%s %s\n".printf (t.lookup (n), n));
    try {
        DirUtils.create_with_parents (Path.get_dirname (package_records_file ()), 0700);
        FileUtils.set_contents (package_records_file (), s.str);
    } catch (Error e) { }
}

// ── the AUR, through yay ──

public string? yay_program () { return Environment.find_program_in_path ("yay"); }

/// yay without its questions: pkexec for the password (no terminal here), no diffs or edits offered (Software shows
/// the build scripts first), the tools only the build needed removed afterwards, and the build folder cleaned.
private string[] yay_quiet () {
    return { "--noconfirm", "--sudo", Environment.find_program_in_path ("pkexec") ?? "pkexec",
             "--answerdiff", "None", "--answeredit", "None", "--answerclean", "None", "--removemake", "--cleanafter" };
}

/// Builds and installs packages from the AUR (names checked: aur_name_ok).
public async string? aur_install (string[] names, owned Progress? progress, Cancellable? cancel) {
    var yay = yay_program ();
    if (yay == null) return "yay isn't installed";
    string[] argv = { yay, "-S", "--needed" };
    foreach (var f in yay_quiet ()) argv += f;
    foreach (var n in names) { if (!aur_name_ok (n)) return "“%s” isn't a package name".printf (n); argv += "aur/" + n; }
    return yield job (argv, (owned) progress, cancel);
}

/// Every package from the AUR with a newer version there (yay -Qua: the AUR is asked, nothing is built).
public async GenericArray<PackageUpdate> aur_updates () {
    var yay = yay_program ();
    if (yay == null) return new GenericArray<PackageUpdate> ();
    int code;
    var text = yield output_of ({ yay, "-Qua" }, 120, out code);
    return parse_checkupdates (text ?? "");
}

public async string? aur_update_all (owned Progress? progress, Cancellable? cancel) {
    var yay = yay_program ();
    if (yay == null) return "yay isn't installed";
    string[] argv = { yay, "-Sua" };
    foreach (var f in yay_quiet ()) argv += f;
    return yield job (argv, (owned) progress, cancel);
}

/// Whether one of this system's repositories has yay (CachyOS's does; Arch's own don't).
public async bool yay_in_repos () {
    var pacman = Environment.find_program_in_path ("pacman");
    if (pacman == null) return false;
    int code;
    yield output_of ({ pacman, "-Si", "yay" }, 30, out code);
    return code == 0;
}

/// Sets yay up: from the system's repositories when one has it; else built here from the AUR's own build script
/// (shown first, like every other), with what its .SRCINFO says it needs installed from Arch's repositories, then
/// installed with pacman. Go fetches yay's modules straight from their projects, not through Google's module proxy.
public async string? yay_setup (owned Progress? progress, Cancellable? cancel) {
    if (yay_program () != null) return null;
    if (yield yay_in_repos ()) return yield pacman_install ({ "yay" }, (owned) progress, cancel);
    var makepkg = Environment.find_program_in_path ("makepkg");
    string srcinfo;
    try { srcinfo = bytes_text (yield fetch (aur_srcinfo_url ("yay"), cancel)); }
    catch (Error e) { return "yay's build information couldn't be fetched: " + e.message; }
    string[] needs = { "base-devel", "git" };
    foreach (var n in srcinfo_needs (srcinfo)) if (n != "pacman") needs += n;
    var err = yield pacman_install (needs, null, cancel);
    if (err != null) return "the tools yay is built with couldn't be installed: " + err;
    makepkg = makepkg ?? Environment.find_program_in_path ("makepkg");
    if (makepkg == null) return "makepkg (base-devel) is missing";
    string dir;
    try { dir = DirUtils.make_tmp ("crimson-yay-XXXXXX"); } catch (Error e) { return e.message; }
    var result = yield build_yay (dir, makepkg, (owned) progress, cancel);
    remove_tree (dir);
    return result;
}

private async string? build_yay (string dir, string makepkg, owned Progress? progress, Cancellable? cancel) {
    try {
        var tarball = Path.build_filename (dir, "yay.tar.gz");
        FileUtils.set_data (tarball, (yield fetch (aur_snapshot_url ("yay"), cancel)).get_data ());
        int code;
        var said = yield output_of ({ "tar", "-xzf", tarball, "-C", dir }, 60, out code);
        if (code != 0) return "yay's build script couldn't be unpacked: " + (said ?? "").strip ();
        var j = new Job ();
        j.cwd = Path.build_filename (dir, "yay");
        j.env = { "GOPROXY=direct", "GOSUMDB=off", "GOTOOLCHAIN=local", "GOFLAGS=-modcacherw" };
        if (!yield j.run ({ makepkg, "--noconfirm", "--cleanbuild" }, cancel, (owned) progress)) return j.reason ();
        if (cancel != null && cancel.is_cancelled ()) return "cancelled";
        if (j.code != 0) return "yay didn't build: " + j.reason ();
        string? built = null;
        var d = Dir.open (j.cwd);
        string? f;
        while ((f = d.read_name ()) != null)
            if (f.has_prefix ("yay-") && !f.has_prefix ("yay-debug") && f.contains (".pkg.tar") && !f.has_suffix (".sig")) built = Path.build_filename (j.cwd, f);
        if (built == null) return "yay built, but its package wasn't found";
        return yield pacman_as_root ({ "-U", "--noconfirm", built }, null, cancel);
    } catch (Error e) {
        return e.message;
    }
}

/// Of these dependencies, the ones neither installed nor in this system's repositories: the AUR's own.
public async string[] aur_only (string[] needs) {
    string[] out_ = {};
    var pacman = Environment.find_program_in_path ("pacman");
    if (pacman == null || needs.length == 0) return out_;
    string[] argv = { pacman, "-T" };
    foreach (var n in needs) argv += n;
    int code;
    var missing = yield output_of (argv, 30, out code);        // what isn't satisfied by what's installed
    if (missing == null) return out_;
    foreach (var raw in missing.split ("\n")) {
        var n = strip_version (raw);
        if (n.length == 0 || !aur_name_ok (n)) continue;
        yield output_of ({ pacman, "-Sp", "--print-format", "%n", n }, 30, out code);
        if (code != 0) out_ += n;                                   // no repository provides it
    }
    return out_;
}

// ── AppImages ──

/// A project's latest release's AppImage for this computer, from GitHub.
public async Asset? latest_appimage (string github, Cancellable? cancel) throws Error {
    var json = bytes_text (yield fetch ("https://api.github.com/repos/%s/releases/latest".printf (github), cancel));
    return pick_asset (json, flatpak_arch ());
}

/// Downloads to `target`, checking the checksum (when given) and that it's an AppImage; deletes it when not.
public async void download (string url, string target, string? sha256, owned Progress? progress, Cancellable? cancel) throws Error {
    var msg = new Soup.Message ("GET", url);
    var input = yield session ().send_async (msg, Priority.DEFAULT, cancel);
    if (msg.status_code < 200 || msg.status_code >= 300) throw new IOError.FAILED ("%u %s", msg.status_code, msg.reason_phrase ?? "");
    int64 total = msg.response_headers.get_content_length ();
    var hash = new Checksum (ChecksumType.SHA256);
    var file = File.new_for_path (target);
    var output = yield file.replace_async (null, false, FileCreateFlags.REPLACE_DESTINATION, Priority.DEFAULT, cancel);
    uint8[] buf = new uint8[1 << 16];
    int64 got = 0;
    int last = -1;
    try {
        ssize_t n;
        while ((n = yield input.read_async (buf, Priority.DEFAULT, cancel)) > 0) {
            unowned uint8[] chunk = buf[0:n];
            size_t written;
            yield output.write_all_async (chunk, Priority.DEFAULT, cancel, out written);
            hash.update (chunk, n);
            got += n;
            if (total > 0 && progress != null) {
                int pct = (int) (got * 100 / total);
                if (pct != last) { last = pct; progress (pct, ""); }
            }
        }
        yield output.close_async (Priority.DEFAULT, cancel);
    } catch (Error e) {
        FileUtils.remove (target);
        throw e;
    }
    if (sha256 != null && hash.get_string ().down () != sha256.down ()) {
        FileUtils.remove (target);
        throw new IOError.INVALID_DATA ("The download doesn't match its checksum, so it wasn't kept.");
    }
    if (!is_appimage (target)) {
        FileUtils.remove (target);
        throw new IOError.INVALID_DATA ("The download isn't an AppImage, so it wasn't kept.");
    }
}

private void make_executable (string file) {
    Posix.Stat st;
    if (Posix.stat (file, out st) == 0) Posix.chmod (file, st.st_mode | Posix.S_IXUSR | Posix.S_IXGRP | Posix.S_IXOTH);
}

/// Takes one thing out of an AppImage (its --appimage-extract), in `dir`; a minute at most.
private async void extract (string dir, string file, string pattern, Cancellable? cancel) {
    try {
        var l = new SubprocessLauncher (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
        l.set_cwd (dir);
        foreach (var k in new string[] { "APPIMAGE", "APPDIR", "ARGV0", "OWD" }) l.unsetenv (k);
        var p = l.spawnv ({ file, "--appimage-extract", pattern });
        uint t = Timeout.add_seconds (60, () => { p.force_exit (); return GLib.Source.REMOVE; });
        ulong h = 0;
        if (cancel != null) h = cancel.connect (() => p.force_exit ());
        yield p.wait_async (null);
        GLib.Source.remove (t);
        if (cancel != null) cancel.disconnect (h);
    } catch (Error e) { }
}

private bool is_svg (string path) {
    try {
        string text;
        FileUtils.get_contents (path, out text);
        var head = text.chug ();
        return head.has_prefix ("<svg") || head.has_prefix ("<?xml");
    } catch (Error e) { return false; }
}

/// The program's own .desktop and icon, taken out of the AppImage, become a Start menu entry that runs it. When
/// that can't be done, the entry has the name it was given.
private async Record integrate (string file, string fallback_name, Cancellable? cancel) {
    var base_name = Path.get_basename (file);
    var dot = base_name.last_index_of (".");
    var id = safe_name (dot > 0 ? base_name.substring (0, dot) : base_name).down ();
    string name = fallback_name;
    string? icon = null, categories = null, comment = null;
    string? tmp = null;
    try { tmp = DirUtils.make_tmp ("crimson-appimage-XXXXXX"); } catch (Error e) { }
    if (tmp != null) {
        yield extract (tmp, file, "*.desktop", cancel);
        yield extract (tmp, file, ".DirIcon", cancel);
        var root = Path.build_filename (tmp, "squashfs-root");
        try {
            var d = Dir.open (root);
            string? n;
            while ((n = d.read_name ()) != null) {
                if (!n.has_suffix (".desktop")) continue;
                string text;
                FileUtils.get_contents (Path.build_filename (root, n), out text);
                var entry = read_desktop (text);
                if (entry.contains ("Name")) name = entry.get ("Name");
                categories = entry.lookup ("Categories");
                comment = entry.lookup ("Comment");
                break;
            }
        } catch (Error e) { }
        var dir_icon = Path.build_filename (root, ".DirIcon");
        // .DirIcon is often a link to the real picture, which has to be taken out too
        string? target = null;
        try { target = FileUtils.read_link (dir_icon); } catch (FileError e) { }
        if (target != null) {
            var rel = target.has_prefix ("/") ? target.substring (1) : target;
            yield extract (tmp, file, rel, cancel);
            dir_icon = Path.build_filename (root, rel);
        }
        if (FileUtils.test (dir_icon, FileTest.IS_REGULAR)) {
            DirUtils.create_with_parents (appimage_icon_dir (), 0755);
            icon = Path.build_filename (appimage_icon_dir (), id + (is_svg (dir_icon) ? ".svg" : ".png"));
            try { File.new_for_path (dir_icon).copy (File.new_for_path (icon), FileCopyFlags.OVERWRITE); } catch (Error e) { icon = null; }
        }
        remove_tree (tmp);
    }
    DirUtils.create_with_parents (appimage_desktop_dir (), 0755);
    var desktop = Path.build_filename (appimage_desktop_dir (), "crimson-appimage-" + id + ".desktop");
    try { FileUtils.set_contents (desktop, desktop_entry (name, file, icon, categories, comment)); } catch (Error e) { desktop = null; }
    var rec = new Record ();
    rec.name = name; rec.file = file; rec.desktop = desktop; rec.icon = icon;
    rec.installed = new DateTime.now_local ().format ("%Y-%m-%dT%H:%M:%S");
    return rec;
}

/// Installs from a GitHub project's latest release (AppImageHub) or our catalogue (an address and its sha256).
public async string? appimage_install (Item item, Method m, owned Progress? progress, Cancellable? cancel) {
    try {
        string url, version;
        string? sha;
        if (m.github != null) {
            var asset = yield latest_appimage (m.github, cancel);
            if (asset == null) return "%s's latest release has no AppImage for this computer.".printf (m.github);
            url = asset.url; version = asset.tag; sha = asset.sha256;
        } else if (m.url != null && m.sha256 != null) {
            url = m.url; version = item.version ?? ""; sha = m.sha256;
        } else return "There's nothing to download.";
        DirUtils.create_with_parents (applications_folder (), 0755);
        var file = Path.build_filename (applications_folder (), safe_name (item.name) + ".AppImage");
        var part = file + ".part";
        yield download (url, part, sha, (owned) progress, cancel);
        if (FileUtils.rename (part, file) != 0) return "Couldn't put it in your Applications folder.";
        make_executable (file);
        var rec = yield integrate (file, item.name, cancel);
        rec.id = item.id; rec.version = version; rec.github = m.github;
        rec.origin = item.source == Source.CRIMSON_BANNER ? "crimson-banner" : "appimagehub";
        keep_record (rec);
        return null;
    } catch (Error e) {
        if (e.matches (IOError.quark (), IOError.CANCELLED)) return "cancelled";
        return e.message;
    }
}

/// An AppImage you have: copied into ~/Applications (unless it's there already) and given a Start menu entry.
public async string? appimage_add_file (string path) {
    if (!is_appimage (path)) return "That file isn't an AppImage.";
    try {
        DirUtils.create_with_parents (applications_folder (), 0755);
        var full = File.new_for_path (path).get_path ();
        var file = full.has_prefix (applications_folder () + "/") ? full : Path.build_filename (applications_folder (), Path.get_basename (full));
        if (file != full) File.new_for_path (full).copy (File.new_for_path (file), FileCopyFlags.OVERWRITE);
        make_executable (file);
        var b = Path.get_basename (file);
        var dot = b.last_index_of (".");
        var rec = yield integrate (file, dot > 0 ? b.substring (0, dot) : b, null);
        rec.id = "file:" + b;
        rec.origin = "file";
        keep_record (rec);
        return null;
    } catch (Error e) { return e.message; }
}

public string? appimage_remove (Record rec) {
    foreach (var f in new string?[] { rec.file, rec.desktop, rec.icon }) if (f != null && FileUtils.test (f, FileTest.EXISTS)) FileUtils.remove (f);
    try {
        var rest = new GenericArray<Record> ();
        foreach (var r in load_records ()) if (r.id != rec.id) rest.add (r);
        save_records (rest);
        return null;
    } catch (Error e) { return e.message; }
}

/// Installed ones from GitHub whose latest release is newer than what's here (by tag).
public async HashTable<string, Asset> appimage_updates (Cancellable? cancel) {
    var found = new HashTable<string, Asset> (str_hash, str_equal);
    foreach (var r in installed_records ()) {
        if (r.github == null) continue;
        try {
            var a = yield latest_appimage (r.github, cancel);
            if (a != null && a.tag.length > 0 && a.tag != r.version) found.insert (r.id, a);
        } catch (Error e) { }        // offline, or the project moved: no update shown
    }
    return found;
}

public bool appimage_run (Record rec) {
    try { Process.spawn_async (null, { rec.file }, null, (SpawnFlags) 0, null, null); return true; }
    catch (SpawnError e) { return false; }
}

}
