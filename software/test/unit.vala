// SPDX-License-Identifier: GPL-3.0-or-later
// Software's rules: which licences are free, our catalogue and its signature, Flathub's AppStream, AppImageHub's
// feed, a release's AppImage, the Start menu entry and the records, progress, pacman's update list, and Arch's
// packages and the AUR's (their licence names, records, answers and build information).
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

string? verify (uint8[] data, uint8[] sig, string keyring) {
    var loop = new MainLoop ();
    string? result = null;
    verify_signature.begin (data, sig, keyring, (o, r) => { result = verify_signature.end (r); loop.quit (); });
    loop.run ();
    return result;
}

GenericArray<Item> arr (Item[] items) { var a = new GenericArray<Item> (); foreach (var i in items) a.add (i); return a; }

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
        var input = new MemoryInputStream.from_bytes (new Bytes (APPSTREAM.data));
        var items = parse_appstream (input, Path.build_filename (dir, "icons"), "flathub");
        eq ("%s,%s,%s".printf (items[0].id, items[1].id, items[2].id), "org.gnome.Mahjongg,com.example.Closed,org.example.Old", "the applications, not the runtime");
        eq (items.length.to_string (), "3", "three of them");
        yes (items[0].licence == Verdict.FREE && items[1].licence == Verdict.NOT_FREE, "each with its licence judged");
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

    Test.add_func ("/flatpak/stream", () => {
        // Cross many input buffers, including adjacent siblings with no whitespace.
        var xml = new StringBuilder ("<components>");
        var app = "<component type='desktop'><id>example.App</id><pkgname>example</pkgname><name>Éditeur &amp; Co</name></component>";
        xml.append ("<metadata>" + app + "</metadata>");
        for (int i = 0; i < 256; i++) xml.append (app);
        xml.append ("</components>");
        var input = new MemoryInputStream.from_bytes (new Bytes (xml.str.data));
        var items = parse_appstream (input, null, "arch", "extra");
        yes (items.length == 256, "only direct children, with no skipped siblings");
        eq (items[0].name, "Éditeur & Co", "first item survives reader cleanup");
        eq (items[255].id, "example", "last item survives reader cleanup");

        // A late parse error must discard even entries that were already read.
        xml.append ("<broken>");
        input = new MemoryInputStream.from_bytes (new Bytes (xml.str.data));
        yes (parse_appstream (input, null, "arch", "extra").length == 0, "no partial catalogue after a malformed tail");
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
            var items = parse_appstream (open_catalogue (gz), null, "flathub");
            yes (items.length == 3 && items[2].id == "org.example.Old", "read the compressed catalogue through the last app");
            uint8[] compressed;
            FileUtils.get_data (gz, out compressed);
            FileUtils.set_data (gz, compressed[0:compressed.length - 4]);
            yes (parse_appstream (open_catalogue (gz), null, "flathub").length == 0, "a truncated gzip trailer invalidates the catalogue");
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
        if (Environment.find_program_in_path ("gpgv") == null) { Test.skip ("no gpgv"); return; }
        // Signed beforehand, by a throwaway key nobody kept: signing here would start gpg-agent and its smart card
        // daemon, which can wait forever on a real computer's card reader. gpgv starts neither. To make them again, in
        // a new GNUPGHOME whose gpg-agent.conf says disable-scdaemon:
        //   gpg --batch --passphrase '' --quick-gen-key 'Test <t@example.invalid>' ed25519 sign never
        //   gpg --batch --detach-sign catalog.json && gpg --batch -o key.gpg --export t@example.invalid
        var signed = Path.build_filename (Environment.get_variable ("SOFTWARE_SOURCE") ?? ".", "test", "fixtures", "signed");
        var data = Path.build_filename (signed, "catalog.json");
        var keyring = Path.build_filename (signed, "key.gpg");
        uint8[] bytes, sig;
        try { FileUtils.get_data (data, out bytes); FileUtils.get_data (data + ".sig", out sig); } catch (Error e) { error (e.message); }
        yes (verify (bytes, sig, keyring) == null, "a good signature");
        uint8[] changed = bytes;
        changed[3] ^= 1;
        yes (verify (changed, sig, keyring) != null, "a changed catalogue");
        yes (verify (bytes, new uint8[] { 1, 2, 3 }, keyring) != null, "not a signature");
        yes (verify (bytes, sig, Path.build_filename (signed, "none.gpg")) != null, "no key");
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
            eq (items.length.to_string (), "3", "projects with a GitHub release, each once");
            eq (items[0].name, "Closed", "the one that isn't free, kept and judged (by name)");
            yes (items[0].licence == Verdict.NOT_FREE, "marked as not free");
            var k = items[1];
            eq (k.name, "Kdenlive", "Kdenlive");
            eq (items[2].name, "Unstated", "and the one that doesn't say");
            eq (k.methods[0].github, "KDE/kdenlive", "its GitHub project");
            eq (k.summary, "Video editor.", "the first sentence");
            eq (k.description, "Video editor. Does lots & more.", "the description, as text");
            eq (k.icon_url, APPIMAGEHUB_BASE + "Kdenlive/icons/128x128/kdenlive.png", "its icon");
            eq (k.homepage, "https://kdenlive.org", "its homepage");
            eq (joined (k.screenshots), APPIMAGEHUB_BASE + "Kdenlive/screenshot.png", "its screenshot");
            yes (items[2].licence == Verdict.UNSTATED, "marked as not saying");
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
        var ups = parse_yay_updates ("zlib 1.3-1 -> 1.3.1-1\n -> yay says something\nfirefox 132.0-1 -> 133.0-1\nnot an update\n");
        eq (ups.length.to_string (), "2", "two updates");
        eq ("%s %s %s".printf (ups[0].name, ups[0].installed, ups[0].version), "firefox 132.0-1 133.0-1", "by name");
        eq (first_sentence ("Video editor. Does lots.\nMore"), "Video editor.", "first sentence");
    });

    Test.add_func ("/updates/words", () => {
        var then = new DateTime.utc (2027, 1, 1, 12, 0, 0);
        Crimson.Core.UpdateState[] states = { FRESH, CACHED, FAILED, OFFLINE, UNAVAILABLE };
        foreach (var s in states) {
            bool fresh = s == Crimson.Core.UpdateState.FRESH;
            // only a successful check that found nothing may say that all is well
            yes (system_note (true, s, 0, then).contains ("up to date") == fresh, "the system's note: " + s.to_string ());
            yes (updates_summary ("18:51", false, 0, true, s).contains ("up to date") == fresh, "the page's line: " + s.to_string ());
            yes (system_note (true, s, 0, then).contains ("Last verified") == !fresh, "when it was last known: " + s.to_string ());
        }
        yes (system_note (true, OFFLINE, 0, null).contains ("offline"), "no connection is named");
        yes (system_note (true, OFFLINE, 0, null).contains ("No successful check recorded"), "never verified");
        yes (system_note (true, CACHED, 3, then).contains ("Last sync: 3 pending"), "an old list is called one");
        yes (system_note (true, FRESH, 3, then).contains ("3 packages"), "updates waiting");
        yes (!system_note (true, null, 0, null).contains ("up to date"), "nothing claimed before the first check");
        eq (updates_summary (null, true, 0, true, null), "Looking for updates…", "the first check, running");
        eq (updates_summary (null, false, 0, true, null), "Not looked yet.", "before the first check");
        eq (updates_summary ("18:51", false, 4, true, FAILED), "Last looked at 18:51 · 4 waiting.", "other programs' updates still count");
        eq (updates_summary ("18:51", false, 0, false, null), "Last looked at 18:51 · everything is up to date.", "a system without pacman");
    });

    Test.add_func ("/arch/licences", () => {
        eq (arch_licence ({ "GPL" }), "GPL-2.0-or-later", "Arch's old GPL: any version");
        eq (arch_licence ({ "GPL3", "custom:MIT" }), "GPL-3.0-only AND MIT", "several, and custom:MIT");
        eq (arch_licence ({ "GPL", "PerlArtistic" }), "GPL-2.0-or-later AND (GPL-1.0-or-later OR Artistic-1.0-Perl)", "Perl's");
        eq (arch_licence ({ "GPL-2.0-only WITH Linux-syscall-note" }), "(GPL-2.0-only WITH Linux-syscall-note)", "an SPDX expression kept whole");
        eq (arch_licence ({}), null, "none listed");
        yes (judge_licence (arch_licence ({ "GPL3", "custom:MIT" })) == Verdict.FREE, "free");
        yes (judge_licence (arch_licence ({ "GPL-2.0-only WITH Linux-syscall-note" })) == Verdict.FREE, "free, with an exception");
        yes (judge_licence (arch_licence ({ "GPL", "PerlArtistic" })) == Verdict.FREE, "Perl's licence is free");
        foreach (var n in new string[] { "custom", "custom:Steam", "unknown", "LicenseRef-NVIDIA" })
            yes (judge_licence (arch_licence ({ "MIT", n })) == Verdict.NOT_FREE, "not free with " + n);
        yes (judge_licence (arch_licence ({})) == Verdict.UNSTATED, "unstated");
    });

    Test.add_func ("/arch/info", () => {
        var items = parse_pacman_info ("""Repository      : extra
Name            : gimp
Version         : 3.0.4-1
Description     : GNU Image Manipulation Program
Architecture    : x86_64
URL             : https://www.gimp.org/
Licenses        : GPL-3.0-or-later  LGPL-3.0-or-later
Groups          : None
Optional Deps   : gutenprint: for sophisticated printing only
                  poppler-glib: for pdf support [installed]

Repository      : multilib
Name            : steam
Version         : 1.0.0.82-1
Description     : Valve's digital software delivery system
URL             : https://steampowered.com/
Licenses        : LicenseRef-steam-subscriber-agreement

Repository      : core
Name            : zstd
Version         : 1.5.7-2
Description     : Zstandard - Fast real-time compression algorithm
URL             : None
Licenses        : BSD-3-Clause  GPL-2.0-only
""");
        yes (items.length == 3, "three: %d".printf (items.length));
        eq (items[0].name, "gimp", "name");
        eq (items[0].repository, "extra", "repository");
        eq (items[0].version, "3.0.4-1", "version");
        eq (items[0].license, "GPL-3.0-or-later AND LGPL-3.0-or-later", "licences, two spaces apart");
        eq (items[0].homepage, "https://www.gimp.org/", "website");
        yes (items[0].source == Software.Source.ARCH && items[0].methods[0].kind == Method.ARCH && items[0].methods[0].package == "gimp", "pacman");
        yes (items[0].licence == Verdict.FREE && items[1].licence == Verdict.NOT_FREE && items[2].licence == Verdict.FREE, "judged");
        eq (items[2].homepage, null, "no website");
        yes (items[0].needs.length == 0, "gimp's record here lists no dependencies");
        var withdeps = parse_pacman_info ("Repository : extra\nName : gegl\nDepends On : babl>=0.1.112  json-glib  libraw\nInstalled Size : 9.40 MiB\n");
        eq (joined (withdeps[0].needs), "babl,json-glib,libraw", "what it depends on, without versions");
        eq (withdeps[0].size, "9.40 MB", "its installed size");
        var q = parse_pacman_q ("gimp 3.0.4-1\nzstd 1.5.7-2\n");
        eq (q.lookup ("zstd"), "1.5.7-2", "installed versions");
    });

    Test.add_func ("/aur", () => {
        try {
            var items = parse_aur ("""{"resultcount":3,"results":[
              {"Name":"freetube","Version":"0.23.5-1","Description":"A YouTube player","URL":"https://freetubeapp.io","NumVotes":412,
               "Popularity":3.18,"OutOfDate":null,"Maintainer":"someone","License":["AGPL3"],"Depends":["electron>=35","gtk3"],"MakeDepends":["yarn"]},
              {"Name":"closed-thing","Version":"1-1","Popularity":9,"OutOfDate":1700000000,"Maintainer":null,"License":["custom"]},
              {"Name":"../../etc","Version":"1-1"}],"type":"multiinfo","version":5}""");
            yes (items.length == 2, "an unsafe name is dropped: %d".printf (items.length));
            eq (items[0].license, "AGPL-3.0-only", "licence");
            yes (items[0].licence == Verdict.FREE && items[1].licence == Verdict.NOT_FREE, "judged");
            eq (joined (items[0].needs), "electron,gtk3,yarn", "needs, without versions");
            yes (items[0].votes == 412 && items[0].popularity > 3 && items[0].out_of_date == 0, "votes, popularity");
            yes (items[1].out_of_date > 0 && items[1].developer == null, "flagged, orphaned");
            yes (items[0].methods[0].kind == Method.AUR && items[0].methods[0].package == "freetube", "built from the AUR");
            rank_aur (items, "freetube");
            eq (items[0].name, "freetube", "a whole-name match first, whatever its popularity");
        } catch (Error e) { error (e.message); }
        try { parse_aur ("""{"type":"error","error":"Too many package results.","resultcount":0,"results":[]}"""); error ("an error answer"); }
        catch (Error e) { eq (e.message, "Too many package results.", "the AUR's error"); }
        yes (aur_name_ok ("python-foo_bar+1.2@x") && !aur_name_ok ("-rf") && !aur_name_ok ("a b") && !aur_name_ok ("a/b") && !aur_name_ok (""), "names");
        eq (aur_search_url ("video editor"), "https://aur.archlinux.org/rpc/v5/search/video%20editor?by=name-desc", "search address");
        eq (aur_info_url ({ "a", "b+c" }), "https://aur.archlinux.org/rpc/v5/info?arg[]=a&arg[]=b%2Bc", "info address");
        eq (aur_pkgbuild_url ("yay"), "https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=yay", "PKGBUILD address");
        eq (string.joinv (",", srcinfo_needs ("""pkgbase = yay
	pkgver = 12.5.0
	makedepends = go>=1.24
	depends = pacman>6.1
	depends = git
	depends_aarch64 = qemu
	depends_x86_64 = glibc

pkgname = yay
""")), "go,pacman,git,glibc", "what yay is built with");
        eq (strip_version ("electron35>=35.1:1"), "electron35", "versions stripped");
    });

    Test.add_func ("/programs/arch", () => {
        var dir = temp_dir ();
        DirUtils.create_with_parents (Path.build_filename (dir, "xml"), 0755);
        DirUtils.create_with_parents (Path.build_filename (dir, "icons", "archlinux-arch-extra", "64x64"), 0755);
        try {
            FileUtils.set_contents (Path.build_filename (dir, "icons", "archlinux-arch-extra", "64x64", "gimp_org.gimp.GIMP.png"), "x");
            FileUtils.set_contents (Path.build_filename (dir, "xml", "extra.xml"), """<?xml version="1.0"?>
<components origin="archlinux-arch-extra">
  <component type="desktop-application"><id>org.gimp.GIMP</id><pkgname>gimp</pkgname><name>GNU Image Manipulation Program</name>
    <summary>Create images and edit photographs</summary><project_license>GPL-3.0+</project_license>
    <icon type="cached" width="64" height="64">gimp_org.gimp.GIMP.png</icon><categories><category>Graphics</category></categories></component>
  <component type="desktop-application"><id>org.inkscape.Inkscape</id><pkgname>inkscape</pkgname><name>Inkscape</name></component>
  <component type="desktop-application"><id>gone.App</id><pkgname>not-in-the-repos</pkgname><name>Gone</name></component>
</components>""");
        } catch (Error e) { error (e.message); }
        var appstream = arch_appstream (dir);
        yes (appstream.length == 3, "three of Arch's programs: %d".printf (appstream.length));
        var g = appstream[0];
        yes (g.source == Software.Source.ARCH && g.id == "gimp" && g.app_id == "org.gimp.GIMP" && g.repository == "extra", "Arch's GIMP, by its package");
        eq (g.icon_path, Path.build_filename (dir, "icons", "archlinux-arch-extra", "64x64", "gimp_org.gimp.GIMP.png"), "its icon");
        yes (g.methods[0].kind == Method.ARCH && g.methods[0].package == "gimp", "installed with pacman");
        var pacman = parse_pacman_info ("Repository : extra\nName : gimp\nVersion : 3.0.4-1\nLicenses : GPL-3.0-or-later\n\nRepository : extra\nName : inkscape\nVersion : 1.4-1\nLicenses : GPL-2.0-or-later\n\nRepository : extra\nName : gegl\nVersion : 0.4.62-1\nLicenses : LGPL-3.0-or-later\n");
        var packages = new GenericArray<Item> ();
        var progs = arch_programs (pacman, appstream, packages);
        yes (progs.length == 2 && packages.length == 1 && packages[0].id == "gegl", "two programs; gegl a package");
        eq (progs[0].version, "3.0.4-1", "the package's version");
        eq (progs[0].license, "GPL-3.0-or-later", "the packagers' licence");
        remove_tree (dir);
    });

    Test.add_func ("/programs/group", () => {
        var gimp_arch = new Item (); gimp_arch.source = Software.Source.ARCH; gimp_arch.id = "gimp"; gimp_arch.app_id = "org.gimp.GIMP"; gimp_arch.name = "GNU Image Manipulation Program";
        var gimp_fp = new Item (); gimp_fp.source = Software.Source.FLATPAK; gimp_fp.id = "org.gimp.GIMP"; gimp_fp.app_id = "org.gimp.GIMP"; gimp_fp.name = "GIMP";
        var ink_arch = new Item (); ink_arch.source = Software.Source.ARCH; ink_arch.id = "inkscape"; ink_arch.app_id = "inkscape.desktop"; ink_arch.name = "Inkscape";
        var ink_fp = new Item (); ink_fp.source = Software.Source.FLATPAK; ink_fp.id = "org.inkscape.Inkscape"; ink_fp.app_id = "org.inkscape.Inkscape"; ink_fp.name = "Inkscape";
        var kden_ai = new Item (); kden_ai.source = Software.Source.APPIMAGE; kden_ai.id = "Kdenlive"; kden_ai.name = "Kdenlive";
        var lone_ai = new Item (); lone_ai.source = Software.Source.APPIMAGE; lone_ai.id = "Lone"; lone_ai.name = "Lone";
        var kden_fp = new Item (); kden_fp.source = Software.Source.FLATPAK; kden_fp.id = "org.kde.kdenlive"; kden_fp.app_id = "org.kde.kdenlive"; kden_fp.name = "Kdenlive";
        var zet_aur = new Item (); zet_aur.source = Software.Source.AUR; zet_aur.id = "zettlr"; zet_aur.name = "zettlr";
        var zet_fp = new Item (); zet_fp.source = Software.Source.FLATPAK; zet_fp.id = "com.zettlr.Zettlr"; zet_fp.app_id = "com.zettlr.Zettlr"; zet_fp.name = "Zettlr";
        var lib_aur = new Item (); lib_aur.source = Software.Source.AUR; lib_aur.id = "libfoo-git"; lib_aur.name = "libfoo-git";
        var planner = new Item (); planner.source = Software.Source.CRIMSON_BANNER; planner.id = "planner"; planner.name = "Planner";
        var packages = new GenericArray<Item> ();
        var all = group_programs ({ arr ({ planner }), arr ({ gimp_arch, ink_arch }), arr ({ gimp_fp, ink_fp, kden_fp, zet_fp }), arr ({ kden_ai, lone_ai }), arr ({ zet_aur, lib_aur }) }, packages);
        string[] names = {};
        foreach (var p in all) names += p.name + "=" + p.offers.length.to_string ();
        eq (string.joinv (",", names), "Planner=1,GIMP=2,Inkscape=2,Kdenlive=2,Zettlr=2,Lone=1", "one program each, by id, then by name");
        yes (all[1].suggested == gimp_arch && all[1].face == gimp_fp, "Arch suggested, Flathub's words shown");
        yes (all[4].suggested == zet_fp && all[4].offers[1] == zet_aur, "the AUR last");
        yes (packages.length == 1 && packages[0] == lib_aur, "an AUR package that matches nothing stays a package");
        gimp_fp.license = "GPL-3.0-or-later";
        yes (all[1].licence == Verdict.FREE, "free when any source says so");
    });

    Test.add_func ("/start-entries", () => {
        var t = parse_owners ("/usr/share/applications/crimson-atlas.desktop is owned by crimson-atlas 1.4-1\n"
            + "error: No package owns /usr/share/applications/mine.desktop\n"
            + "/usr/share/applications/libreoffice-base.desktop is owned by libreoffice-fresh 25.8.3-2\n"
            + "/usr/share/applications/libreoffice-startcenter.desktop is owned by libreoffice-fresh 25.8.3-2\n"
            + "/usr/bin/vim is owned by vim 9.1-1\n");
        yes (t.size () == 2, "two packages with entries");
        eq (t.lookup ("crimson-atlas")[0], "crimson-atlas.desktop", "our own");
        yes (t.lookup ("libreoffice-fresh").length == 2, "a package with several");
        yes (parse_owners ("").size () == 0, "nothing");
        var office = new Item ();
        office.id = "libreoffice-fresh"; office.name = "LibreOffice"; office.app_id = "org.libreoffice.LibreOffice";
        var names = new GenericArray<string> ();
        names.add ("LibreOffice Base"); names.add ("LibreOffice");
        yes (pick_entry (t.lookup ("libreoffice-fresh"), names, office) == 1, "by its name");
        office.app_id = "libreoffice-base.desktop";
        yes (pick_entry (t.lookup ("libreoffice-fresh"), names, office) == 0, "by its AppStream id first");
        yes (pick_entry (new GenericArray<string> (), new GenericArray<string> (), office) == -1, "none to open");
    });

    Test.add_func ("/pacman-steps", () => {
        var s = pacman_step ("( 12/43) upgrading gmic                     [#########-----------]  46%");
        yes (s != null && s.stage == 3 && s.n == 12 && s.total == 43 && s.package == "gmic" && s.verb == "upgrading", "an install step");
        s = pacman_step ("(43/43) checking package integrity");
        yes (s != null && s.stage == 2, "checking");
        yes (pacman_step (":: Synchronizing package databases...").stage == 0, "the lists");
        yes (pacman_step (":: Retrieving packages...").stage == 1, "downloading");
        yes (pacman_step (":: Running post-transaction hooks...").stage == 4, "finishing up");
        yes (pacman_step ("(1/5) Arming ConditionNeedsUpdate...").stage == 4, "a hook");
        yes (pacman_step ("warning: something") == null, "not a step");
    });

    Test.add_func ("/runner", () => {
        var loop = new MainLoop ();
        var job = new Job ();
        int last = -1;
        job.run.begin ({ "sh", "-c", "printf '10%%\\r50%%\\r100%%\\n'; echo 'error: target not found: x' >&2; exit 3" }, null,
                       (p, l) => { if (p >= 0) last = p; }, (o, r) => { job.run.end (r); loop.quit (); });
        loop.run ();
        yes (job.code == 3, "its exit code: %d".printf (job.code));
        yes (last == 100, "its progress, through \\r");
        eq (job.reason (), "error: target not found: x", "what went wrong");
        var locked = new Job ();
        locked.run.begin ({ "sh", "-c", "echo 'error: unable to lock database'; for i in 1 2 3 4 5 6 7 8 9; do echo output; done; echo 'error: transaction failed'; exit 1" },
                          null, null, (o, r) => { locked.run.end (r); loop.quit (); });
        loop.run ();
        eq (locked.reason (), "error: unable to lock database", "cause survives noisy transaction output");
        yes (failure_details (locked.reason ()).contains ("Wait for other"), "database lock advice");
        yes (failure_details ("invalid signature").contains ("Keep signature checks enabled"), "safe signature advice");
        yes (failure_details ("No space left on device").contains ("Free space"), "space advice");
        yes (failure_details ("Could not resolve host").contains ("connection"), "network advice");
        yes (failure_details ("unknown error").has_suffix ("unknown error"), "preserves unknown diagnostics");
        var space = new Job ();
        space.run.begin ({ "sh", "-c", "echo 'error: Update space check: Free 30 MiB'; echo 'error: failed to commit transaction'; exit 1" }, null,
                         null, (o, r) => { space.run.end (r); loop.quit (); });
        loop.run ();
        eq (space.reason (), "error: Update space check: Free 30 MiB", "show the space shortfall");
        var at = new Job ();
        at.cwd = "/";
        at.env = { "CRIMSON_TEST=yes" };
        var loop2 = new MainLoop ();
        at.run.begin ({ "sh", "-c", "echo \"$PWD $CRIMSON_TEST\"" }, null, null, (o, r) => { at.run.end (r); loop2.quit (); });
        loop2.run ();
        eq (at.reason (), "/ yes", "where it runs, and what it's given");
    });

    return Test.run ();
}
