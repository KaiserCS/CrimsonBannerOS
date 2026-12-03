// SPDX-License-Identifier: GPL-3.0-or-later
// Software's rules: which licences are free, our catalogue and its signature, Flathub's AppStream, AppImageHub's
// feed, a release's AppImage, the Start menu entry and the records, progress, and pacman's update list.
using Software;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) { if (!ok) error ("%s", what); }

string joined (GenericArray<string> a) { return string.joinv (",", a.data); }

string temp_dir () {
    try { return DirUtils.make_tmp ("software-test-XXXXXX"); } catch (Error e) { error (e.message); }
}

const string APPSTREAM = """<?xml version="1.0" encoding="UTF-8"?>
<components version="0.8" origin="flathub">
  <component type="desktop-application">
    <id>org.gnome.Mahjongg</id>
    <name>Mahjongg</name>
    <name xml:lang="de">Mahjongg (de)</name>
    <summary>Match tiles and clear the board</summary>
    <description><p>A worthy   challenge.</p><p xml:lang="de">Nein</p><ul><li>Many layouts</li><li>Themes</li></ul></description>
    <project_license>GPL-3.0-or-later</project_license>
    <developer id="org.gnome"><name>The GNOME Project</name></developer>
    <url type="homepage">https://wiki.gnome.org/Apps/Mahjongg</url>
    <icon type="cached" width="64" height="64">org.gnome.Mahjongg.png</icon>
    <icon type="cached" width="128" height="128">org.gnome.Mahjongg.png</icon>
    <categories><category>Game</category><category>BoardGame</category></categories>
    <releases><release version="48.1" timestamp="1"/><release version="48.0"/></releases>
    <screenshots>
      <screenshot><image type="source">https://example.org/second.png</image></screenshot>
      <screenshot type="default"><image type="thumbnail" width="224">https://example.org/small.png</image><image type="source">https://example.org/main.png</image></screenshot>
    </screenshots>
    <bundle type="flatpak" runtime="org.gnome.Platform/x86_64/48">app/org.gnome.Mahjongg/x86_64/stable</bundle>
  </component>
  <component type="desktop-application">
    <id>com.example.Closed</id>
    <name>Closed</name>
    <project_license>LicenseRef-proprietary</project_license>
    <bundle type="flatpak">app/com.example.Closed/x86_64/stable</bundle>
  </component>
  <component type="runtime"><id>org.gnome.Platform</id><name>GNOME</name><project_license>LGPL-2.1</project_license></component>
  <component type="desktop">
    <id>org.example.Old.desktop</id>
    <name>Old style</name>
    <project_license>MIT</project_license>
    <bundle type="flatpak">app/org.example.Old/x86_64/stable</bundle>
  </component>
</components>""";

const string CATALOG = """{
  "format": 1,
  "software": [
    { "id": "planner", "name": "Planner", "summary": "Economic computation for central planning", "license": "GPL-3.0-or-later",
      "version": "1.0.0", "categories": ["Science"], "screenshots": ["https://example.org/1.png", "http://example.org/plain.png"],
      "install": [
        { "kind": "pacman", "package": "crimson-planner" },
        { "kind": "flatpak", "ref": "org.crimsonbanner.Planner", "remote": "crimson-banner", "remoteUrl": "https://example.org/x.flatpakrepo" },
        { "kind": "appimage", "url": "https://example.org/Planner.AppImage", "sha256": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" }
      ] },
    { "id": "nochecksum", "name": "No checksum", "license": "MIT", "install": [ { "kind": "appimage", "url": "https://example.org/a.AppImage" } ] },
    { "id": "plainhttp", "name": "Plain HTTP", "license": "MIT", "install": [ { "kind": "appimage", "url": "http://example.org/a.AppImage", "sha256": "0000000000000000000000000000000000000000000000000000000000000000" } ] },
    { "id": "closed", "name": "Closed", "license": "LicenseRef-proprietary", "install": [ { "kind": "pacman", "package": "closed" } ] },
    { "id": "", "name": "No id", "license": "MIT", "install": [ { "kind": "pacman", "package": "x" } ] }
  ]
}""";

const string RELEASE = """{ "tag_name": "v25.08.1", "assets": [
  { "name": "app-25.08.1-i386.AppImage", "browser_download_url": "https://github.com/x/i386", "size": 1 },
  { "name": "app-25.08.1-aarch64.AppImage", "browser_download_url": "https://github.com/x/arm", "size": 2 },
  { "name": "app-25.08.1-x86_64.AppImage", "browser_download_url": "https://github.com/x/x64", "size": 3, "digest": "sha256:abc123" },
  { "name": "app-25.08.1-x86_64.AppImage.zsync", "browser_download_url": "https://github.com/x/zsync", "size": 4 },
  { "name": "app.tar.gz", "browser_download_url": "https://github.com/x/tgz", "size": 5 }
] }""";

string? which_planner (string p) { return p == "pacman" || p == "crimson-apps-repo" ? "/usr/bin/" + p : null; }
string? which_pacman (string p) { return p == "pacman" ? "/usr/bin/pacman" : null; }
string? which_flatpak (string p) { return p == "flatpak" ? "/usr/bin/flatpak" : null; }
string? which_none (string p) { return null; }

int run (string[] argv) {
    try {
        var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
        p.wait ();
        return p.get_if_exited () ? p.get_exit_status () : -1;
    } catch (Error e) { return -1; }
}

string? verify (uint8[] data, uint8[] sig, string keyring) {
    var loop = new MainLoop ();
    string? result = null;
    verify_signature.begin (data, sig, keyring, (o, r) => { result = verify_signature.end (r); loop.quit (); });
    loop.run ();
    return result;
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/licences", () => {
        foreach (var f in new string[] { "GPL-3.0-or-later", "GPL-3.0+", "MIT", "(MIT OR Apache-2.0) AND GPL-2.0-or-later",
                                         "GPL-2.0-only WITH Classpath-exception-2.0", "MIT OR LicenseRef-proprietary", "CC0-1.0 AND MPL-2.0", "mit" })
            yes (judge_licence (f) == Verdict.FREE, "free: " + f);
        foreach (var n in new string[] { "LicenseRef-proprietary", "LicenseRef-proprietary=https://example.com/eula", "MIT AND LicenseRef-proprietary",
                                         "CC-BY-NC-4.0", "Some-Unknown-1.0", "(MIT", "MIT AND", "AND MIT", "MIT WITH" })
            yes (judge_licence (n) == Verdict.NOT_FREE, "not free: " + n);
        foreach (var u in new string?[] { null, "", "  " }) yes (judge_licence (u) == Verdict.UNSTATED, "unstated");
    });

    Test.add_func ("/flatpak/appstream", () => {
        var dir = temp_dir ();
        DirUtils.create_with_parents (Path.build_filename (dir, "icons", "128x128"), 0755);
        try { FileUtils.set_contents (Path.build_filename (dir, "icons", "128x128", "org.gnome.Mahjongg.png"), "x"); } catch (Error e) { error (e.message); }
        var items = parse_appstream (APPSTREAM, dir, "flathub");
        eq ("%s,%s".printf (items[0].id, items[1].id), "org.gnome.Mahjongg,org.example.Old", "the free applications, not the runtime");
        eq (items.length.to_string (), "2", "two of them");
        var m = items[0];
        eq (m.name, "Mahjongg", "its own name, not a translation");
        eq (m.summary, "Match tiles and clear the board", "summary");
        eq (m.description, "A worthy challenge.\n\n• Many layouts\n• Themes", "the description as text");
        eq (m.developer, "The GNOME Project", "developer");
        eq (m.version, "48.1", "the latest release");
        eq (m.icon_path, Path.build_filename (dir, "icons", "128x128", "org.gnome.Mahjongg.png"), "the largest icon that's there");
        eq (joined (m.categories), "Game,BoardGame", "categories");
        eq (m.methods[0].ref_name, "org.gnome.Mahjongg", "the ref");
        eq (m.methods[0].remote, "flathub", "the remote");
        eq (joined (m.screenshots), "https://example.org/main.png,https://example.org/second.png", "the default screenshot first");
        eq (m.homepage, "https://wiki.gnome.org/Apps/Mahjongg", "homepage");
        remove_tree (dir);
    });

    Test.add_func ("/flatpak/list", () => {
        var rows = parse_flatpak_list ("org.gnome.Mahjongg\tMahjongg\t48.1\tstable\tuser\tflathub\norg.kde.kate\tKate\t25.08\tstable\tsystem\tflathub\nnot a row\n");
        eq (rows.length.to_string (), "2", "two rows");
        var k = rows[1];
        eq ("%s|%s|%s|%s|%s|%s".printf (k.id, k.name, k.version, k.branch, k.installation, k.origin), "org.kde.kate|Kate|25.08|stable|system|flathub", "Kate's row");
    });

    Test.add_func ("/flatpak/gzip", () => {
        var dir = temp_dir ();
        var gz = Path.build_filename (dir, "appstream.xml.gz");
        try {
            var c = new ZlibCompressor (ZlibCompressorFormat.GZIP, -1);
            var out_stream = new ConverterOutputStream (File.new_for_path (gz).create (FileCreateFlags.NONE), c);
            out_stream.write_all (APPSTREAM.data, null);
            out_stream.close ();
            eq (gunzip (gz), APPSTREAM, "Flathub's catalogue, unpacked");
        } catch (Error e) { error (e.message); }
        remove_tree (dir);
    });

    Test.add_func ("/catalog", () => {
        try {
            var items = parse_catalog (CATALOG);
            eq (items.length.to_string (), "1", "only free, complete and checksummed entries");
            var p = items[0];
            eq (p.id, "planner", "planner");
            eq (p.methods.length.to_string (), "3", "three ways to install");
            eq (p.methods[2].sha256, string.nfill (64, 'a'), "the checksum, in small letters");
            eq (p.methods[1].remote, "crimson-banner", "its Flatpak remote");
            eq (joined (p.screenshots), "https://example.org/1.png", "https only");

            eq (usable (p, which_planner).kind, Method.PACMAN, "pacman when the apps repository can be added");
            yes (usable (p, which_pacman, 0).kind != Method.PACMAN, "pacman alone isn't enough");
            eq (usable (p, which_pacman, 1).kind, Method.PACMAN, "pacman with the repository there");
            eq (usable (p, which_flatpak, 0).kind, Method.FLATPAK, "else Flatpak");
            eq (usable (p, which_none).kind, Method.APPIMAGE, "else the AppImage");
        } catch (Error e) { error (e.message); }
        bool refused = false;
        try { parse_catalog ("{ \"format\": 2, \"software\": [] }"); } catch (Error e) { refused = e is CatalogError.NEWER_FORMAT; }
        yes (refused, "a newer format is refused rather than misread");
        // the catalogue this build ships with
        var shipped = Path.build_filename (Environment.get_variable ("SOFTWARE_SOURCE") ?? ".", "catalog.json");
        try {
            string text;
            FileUtils.get_contents (shipped, out text);
            parse_catalog (text);
        } catch (Error e) { error ("the shipped catalogue (%s): %s", shipped, e.message); }
        var conf = Path.build_filename (temp_dir (), "pacman.conf");
        try { FileUtils.set_contents (conf, "[core]\nInclude = x\n\n[crimson-banner-apps]\nServer = y\n"); } catch (Error e) { }
        yes (apps_repo_enabled (conf), "the apps repository in pacman.conf");
        yes (!apps_repo_enabled ("/nonexistent"), "no pacman.conf: not there");
    });

    Test.add_func ("/catalog/signature", () => {
        if (Environment.find_program_in_path ("gpg") == null || Environment.find_program_in_path ("gpgv") == null) { Test.skip ("no gpg"); return; }
        var dir = temp_dir ();
        var home = Path.build_filename (dir, "gnupg");
        DirUtils.create (home, 0700);
        yes (run ({ "gpg", "--homedir", home, "--batch", "--passphrase", "", "--quick-gen-key", "Test <t@example.invalid>", "ed25519", "sign", "never" }) == 0, "a key");
        var data = Path.build_filename (dir, "catalog.json");
        try { FileUtils.set_contents (data, "{ \"format\": 1, \"software\": [] }"); } catch (Error e) { }
        yes (run ({ "gpg", "--homedir", home, "--batch", "--detach-sign", "-o", data + ".sig", data }) == 0, "signed");
        var keyring = Path.build_filename (dir, "key.gpg");
        yes (run ({ "gpg", "--homedir", home, "--batch", "-o", keyring, "--export", "t@example.invalid" }) == 0, "the public key");
        uint8[] bytes, sig;
        try { FileUtils.get_data (data, out bytes); FileUtils.get_data (data + ".sig", out sig); } catch (Error e) { error (e.message); }
        yes (verify (bytes, sig, keyring) == null, "a good signature");
        uint8[] changed = bytes;
        changed[3] ^= 1;
        yes (verify (changed, sig, keyring) != null, "a changed catalogue");
        yes (verify (bytes, new uint8[] { 1, 2, 3 }, keyring) != null, "not a signature");
        yes (verify (bytes, sig, Path.build_filename (dir, "none.gpg")) != null, "no key");
        run ({ "gpgconf", "--homedir", home, "--kill", "all" });
        remove_tree (dir);
    });

    Test.add_func ("/appimagehub", () => {
        const string FEED = """{ "items": [
          { "name": "Kdenlive", "description": "<p>Video editor. Does lots &amp; more.</p>", "license": "GPL-3.0-or-later",
            "categories": ["AudioVideo"], "authors": [ { "name": "KDE", "url": "https://kdenlive.org" } ],
            "links": [ { "type": "GitHub", "url": "KDE/kdenlive" }, { "type": "Download", "url": "https://github.com/KDE/kdenlive/releases" } ],
            "icons": [ "Kdenlive/icons/128x128/kdenlive.png" ], "screenshots": [ "Kdenlive/screenshot.png" ] },
          { "name": "NoSource", "license": "MIT", "links": [ { "type": "Download", "url": "https://example.org" } ] },
          { "name": "Closed", "license": "LicenseRef-proprietary", "links": [ { "type": "GitHub", "url": "a/b" } ] },
          { "name": "Unstated", "license": null, "links": [ { "type": "GitHub", "url": "c/d" } ] },
          { "name": "Kdenlive", "license": "MIT", "links": [ { "type": "GitHub", "url": "e/f" } ] }
        ] }""";
        try {
            var items = parse_appimagehub (FEED);
            eq (items.length.to_string (), "2", "projects with a GitHub release and no closed licence, each once");
            var k = items[0];
            eq (k.name, "Kdenlive", "Kdenlive");
            eq (items[1].name, "Unstated", "and the one that doesn't say");
            eq (k.methods[0].github, "KDE/kdenlive", "its GitHub project");
            eq (k.summary, "Video editor.", "the first sentence");
            eq (k.description, "Video editor. Does lots & more.", "the description, as text");
            eq (k.icon_url, APPIMAGEHUB_BASE + "Kdenlive/icons/128x128/kdenlive.png", "its icon");
            eq (k.homepage, "https://kdenlive.org", "its homepage");
            eq (joined (k.screenshots), APPIMAGEHUB_BASE + "Kdenlive/screenshot.png", "its screenshot");
            yes (items[1].licence == Verdict.UNSTATED, "marked as not saying");
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/release", () => {
        try {
            var x = pick_asset (RELEASE, "x86_64");
            eq (x.url, "https://github.com/x/x64", "this computer's");
            eq (x.tag, "v25.08.1", "the release");
            eq (x.sha256, "abc123", "its checksum");
            eq (pick_asset (RELEASE, "aarch64").url, "https://github.com/x/arm", "an ARM computer's");
            eq (pick_asset ("{ \"tag_name\": \"1\", \"assets\": [ { \"name\": \"One.AppImage\", \"browser_download_url\": \"https://github.com/y/one\" } ] }", "x86_64").url,
                "https://github.com/y/one", "one that doesn't say, as it is");
            yes (pick_asset ("{ \"tag_name\": \"1\", \"assets\": [ { \"name\": \"One-armhf.AppImage\", \"browser_download_url\": \"https://github.com/y/one\" } ] }", "x86_64") == null,
                 "never another processor's");
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/appimage/file", () => {
        var dir = temp_dir ();
        var f = Path.build_filename (dir, "a.AppImage");
        uint8[] bytes = new uint8[64];
        bytes[0] = 0x7F; bytes[1] = 'E'; bytes[2] = 'L'; bytes[3] = 'F'; bytes[8] = 'A'; bytes[9] = 'I'; bytes[10] = 2;
        try {
            FileUtils.set_data (f, bytes);
            yes (is_appimage (f), "an AppImage");
            bytes[10] = 0;
            FileUtils.set_data (f, bytes);
            yes (!is_appimage (f), "an ELF file that isn't one");
            FileUtils.set_contents (f, "<html>not found</html>");
            yes (!is_appimage (f), "a web page");
        } catch (Error e) { error (e.message); }
        remove_tree (dir);
    });

    Test.add_func ("/appimage/desktop", () => {
        var text = desktop_entry ("Kden\nlive", "/home/u/Applications/My \"App\" $x.AppImage", "/i/k.png", "AudioVideo;", null);
        var d = read_desktop (text);
        eq (d.get ("Name"), "Kden live", "one line");
        eq (d.get ("Exec"), "\"/home/u/Applications/My \\\\\"App\\\\\" \\\\$x.AppImage\" %U", "the file, quoted");
        eq (d.get ("Icon"), "/i/k.png", "its icon");
        eq (d.get ("Categories"), "AudioVideo;", "its categories");
        eq (read_desktop (desktop_entry ("A", "/a.AppImage", null, null, null)).get ("Categories"), "Utility;", "Utility by default");
        var own = read_desktop ("[Desktop Entry]\nName=App\nName[de]=Anw\nExec=app\n[Desktop Action new]\nName=New window\n");
        eq (own.get ("Name"), "App", "its own section only");
        yes (!own.contains ("Name[de]"), "no translations");
        eq (safe_name ("Kdenlive"), "Kdenlive", "a plain name");
        eq (safe_name ("My App / 2"), "My-App-2", "spaces and slashes");
        eq (safe_name ("../.."), "app", "nothing left");
    });

    Test.add_func ("/appimage/records", () => {
        var dir = temp_dir ();
        var path = Path.build_filename (dir, "appimages.json");
        var file = Path.build_filename (dir, "Kdenlive.AppImage");
        try {
            // as the shell's Software wrote it
            FileUtils.set_contents (path, "[ { \"Id\": \"Kdenlive\", \"Name\": \"Kdenlive\", \"File\": \"%s\", \"Version\": \"v25\", \"GitHub\": \"KDE/kdenlive\", \"Source\": \"appimagehub\", \"Desktop\": null, \"Icon\": null, \"Installed\": \"2026-11-20T10:00:00\" }, { \"Id\": \"gone\", \"Name\": \"Gone\", \"File\": \"/nonexistent.AppImage\" } ]".printf (file));
            FileUtils.set_contents (file, "x");
            eq (load_records (path).length.to_string (), "2", "both read");
            var here = installed_records (path);
            eq (here.length.to_string (), "1", "only the one whose file is there");
            eq (here[0].github, "KDE/kdenlive", "with where its updates come from");
            var r = new Record ();
            r.id = "Kdenlive"; r.name = "Kdenlive"; r.file = file; r.version = "v26"; r.installed = "2026-12-02T21:00:00";
            keep_record (r, path);
            var again = load_records (path);
            eq (again.length.to_string (), "2", "replaced, not added");
            Record? k = null;
            foreach (var x in again) if (x.id == "Kdenlive") k = x;
            eq (k.version, "v26", "the new version kept");
            string text;
            FileUtils.get_contents (path, out text);
            yes (text.contains ("\"GitHub\"") && text.contains ("\"Installed\""), "the shell's names for the fields");
        } catch (Error e) { error (e.message); }
        remove_tree (dir);
    });

    Test.add_func ("/progress", () => {
        yes (progress_of ("Installing 3/5… 42%") == 42, "a percentage");
        yes (progress_of ("10% 20% 73.5 %") == 73, "the last one");
        yes (progress_of ("( 3/12) upgrading firefox") == 25, "pacman's steps");
        yes (progress_of ("nothing here") == -1, "neither");
        yes (progress_of ("150%") == -1, "not over 100");
        var ups = parse_checkupdates ("zlib 1.3-1 -> 1.3.1-1\nfirefox 132.0-1 -> 133.0-1\nnot an update\n");
        eq (ups.length.to_string (), "2", "two updates");
        eq ("%s %s %s".printf (ups[0].name, ups[0].from, ups[0].to), "firefox 132.0-1 133.0-1", "by name");
        eq (first_sentence ("Video editor. Does lots.\nMore"), "Video editor.", "first sentence");
    });

    Test.add_func ("/runner", () => {
        var loop = new MainLoop ();
        var job = new Job ();
        int last = -1;
        job.run.begin ({ "sh", "-c", "printf '10%%\\r50%%\\r100%%\\n'; echo 'error: target not found: x' >&2; exit 3" }, null,
                       (p) => { last = p; }, (o, r) => { job.run.end (r); loop.quit (); });
        loop.run ();
        yes (job.code == 3, "its exit code: %d".printf (job.code));
        yes (last == 100, "its progress, through \\r");
        eq (job.reason (), "error: target not found: x", "what went wrong");
    });

    return Test.run ();
}
