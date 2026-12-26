// SPDX-License-Identifier: GPL-3.0-or-later
// Newer editions of the intranet's hub. The committee signs its pages into one file with the project's key (tools/publish-hub.sh) and puts
// it on GitHub. This fetches the file, and takes it only when that key signed it and it was made after the one that's here. No GTK here.
namespace Online {

public class HubNews : Object {
    public const string FROM = "https://github.com/KaiserCS/CrimsonBannerOS/releases/download/intranet/hub.gpg";
    private const int64 MOST = 20 << 20;
    /// Where it's kept: "pages", as they were in the file, and "looked", whose date is when GitHub was last asked.
    public string dir { get; construct; }
    public string from { get; construct; }
    public string? keyring { get; construct; }
    private Soup.Session net = new Soup.Session ();
    private bool looking;

    public HubNews (string dir, string from = FROM, string? keyring = project_key ()) { Object (dir: dir, from: from, keyring: keyring); }

    construct {
        net.user_agent = "CrimsonOnline (hub)";
        net.timeout = 30;
    }

    /// The project's public key, which comes with Software.
    public static string? project_key () {
        foreach (unowned var d in Environment.get_system_data_dirs ()) {
            var k = Path.build_filename (d, "crimson-banner", "software", "crimson-banner.gpg");
            if (FileUtils.test (k, FileTest.IS_REGULAR)) return k;
        }
        return null;
    }

    /// The hub that was fetched. Its pages may not be there.
    public HubFolder kept () { return new HubFolder (Path.build_filename (dir, "pages")); }

    /// Whether it's `seconds` since it last looked.
    public bool due (int64 seconds) {
        try {
            var then = File.new_for_path (Path.build_filename (dir, "looked")).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE).get_modification_date_time ();
            int64 ago = new DateTime.now_utc ().to_unix () - then.to_unix ();
            return ago < 0 || ago >= seconds;
        } catch (Error e) { return true; }
    }

    /// Asks once. True: there was a newer one than `than`, and it's kept now.
    public async bool look (int64 than) throws Error {
        if (looking) return false;
        looking = true;
        try {
            DirUtils.create_with_parents (dir, 0700);
            FileUtils.set_contents (Path.build_filename (dir, "looked"), "");      // (also when it fails: not again at once)
            var ask = new Soup.Message ("GET", from);
            var got = yield net.send_async (ask, Priority.DEFAULT, null);
            if (ask.status_code == 404) return false;       // none was published yet
            if (ask.status_code != 200) throw new IOError.FAILED ("GitHub answered “%s”.", ask.reason_phrase ?? ask.status_code.to_string ());
            var all = new ByteArray ();
            while (true) {
                var some = yield got.read_bytes_async (1 << 18, Priority.DEFAULT, null);
                if (some.get_size () == 0) break;
                all.append (some.get_data ());
                if (all.len > MOST) throw new IOError.INVALID_DATA ("What's there is too big to be the hub.");
            }
            return yield take (all.data, than);
        } finally { looking = false; }
    }

    /// Takes the signed file when it's right and newer than `than`.
    public async bool take (uint8[] file, int64 than) throws Error {
        var temp = DirUtils.make_tmp ("crimson-hub-XXXXXX");
        var coming = Path.build_filename (dir, "coming");
        try {
            var zip = Path.build_filename (temp, "hub.zip");
            yield open_signed (file, temp, zip);
            var held = new Ext.ZipRead (zip, MOST);
            remove_all (coming);
            foreach (var name in held.names ()) {
                if (!Ext.ZipRead.safe (name, name.length)) throw new IOError.INVALID_DATA ("The hub has a file whose name isn't allowed.");
                var to = Path.build_filename (coming, name);
                DirUtils.create_with_parents (Path.get_dirname (to), 0700);
                FileUtils.set_data (to, held.read (name));
            }
            var hub = new HubFolder (coming);
            if (!hub.here || hub.made <= 0) throw new IOError.INVALID_DATA ("What's there isn't the hub.");
            if (hub.made <= int64.max (than, kept ().made)) return false;
            var pages = Path.build_filename (dir, "pages");
            remove_all (pages);
            if (FileUtils.rename (coming, pages) != 0) throw new FileError.FAILED ("%s", strerror (errno));
            return true;
        } finally {
            remove_all (temp);
            remove_all (coming);
        }
    }

    /// GnuPG's verifier writes what was signed to `to`. It's only to be read when the project's key signed it.
    private async void open_signed (uint8[] file, string temp, string to) throws Error {
        if (keyring == null) throw new IOError.NOT_FOUND ("This computer has no project key to check it with.");
        var gpgv = Environment.find_program_in_path ("gpgv");
        if (gpgv == null) throw new IOError.NOT_FOUND ("GnuPG (gpgv) isn't installed, so it can't be checked.");
        var signed = Path.build_filename (temp, "hub.gpg");
        var home = Path.build_filename (temp, "home");
        FileUtils.set_data (signed, file);
        DirUtils.create (home, 0700);
        var p = new Subprocess (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE, gpgv, "--homedir", home,
            "--keyring", File.new_for_path (keyring).get_path (), "--output", to, signed);
        yield p.wait_async (null);
        if (!p.get_if_exited () || p.get_exit_status () != 0) throw new IOError.INVALID_DATA ("It isn't signed with the project's key, so it wasn't used.");
    }

    /// Deletes a folder of ours and what's in it.
    private static void remove_all (string path) {
        try {
            var d = Dir.open (path);
            unowned string? n;
            while ((n = d.read_name ()) != null) {
                var f = Path.build_filename (path, n);
                if (FileUtils.test (f, FileTest.IS_DIR) && !FileUtils.test (f, FileTest.IS_SYMLINK)) remove_all (f); else FileUtils.unlink (f);
            }
        } catch (Error e) { }
        DirUtils.remove (path);
    }
}

}
