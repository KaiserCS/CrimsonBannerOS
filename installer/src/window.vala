// SPDX-License-Identifier: GPL-3.0-or-later
// The installer's window: the banner of steps on the left, a page on the right and the buttons at its foot.
// Region, Disk, Account and Review (a file each) only gather choices into a Plan; nothing is touched until Install,
// which hands the Plan to crimson-install-system (through sudo, on its standard input) and follows what it says on its
// standard output. How it looks is data/installer.css, over the deck and the glass of crimson-gtk.
namespace Installer {

public enum Mode { NORMAL, SAMPLE, TEST }

public class InstallerWindow : Gtk.ApplicationWindow {
    public const string BACKEND = "/usr/lib/crimson-installer/crimson-install-system";
    public const string ADVANCED = "crimson-install-advanced";
    public const string LOG = "/var/log/crimson-install.log";

    private Plan plan = new Plan ();
    private Mode mode;
    private uint64 memory;
    private Gtk.Stack pages;
    private Rail rail;
    private Gtk.Label foot_note;
    private Gtk.Button back;
    private Gtk.Button next;
    private RegionPage region;
    private DiskPage disk;
    private AccountPage account;
    private ReviewPage review;
    private InstallPage copying;
    private DonePage done;
    private FailedPage failed;
    private bool installing = false;
    private int64 started = 0;
    private int64 finished_in = 0;
    private string last_error = "";

    /// The dialog a --sample page opened, drawn in place of the window.
    public Gtk.Window? sample_dialog { get { return disk.last_dialog; } }

    /// Called once installing has ended: true when the system is in.
    public signal void finished (bool ok, string why);

    public InstallerWindow (Gtk.Application app, Mode mode) {
        Object (application: app, title: "Install Crimson Banner OS", default_width: 980, default_height: 650);
        this.mode = mode;
        bool sample = mode == Mode.SAMPLE;
        add_css_class ("installer");
        Crimson.glass_window (this);
        memory = sample ? 8ULL << 30 : memory_bytes ();

        string definitions = "";
        if (sample) definitions = "de_DE.UTF-8 UTF-8\nes_MX.UTF-8 UTF-8";
        else try { FileUtils.get_contents ("/etc/locale.gen", out definitions); } catch (FileError e) { definitions = ""; }
        var keyboards = sample ? Regions.keyboards ("! layout\n  us  English (US)\n  gb  English (UK)\n  de  German\n") : Regions.read_keyboards ();
        var zones = sample ? Regions.timezones ("US\t+415100-0873900\tAmerica/Chicago\nUS\t+404251-0740023\tAmerica/New_York\n") : Regions.read_timezones ();
        var version = sample ? "26.12.5" : Environment.get_os_info ("VERSION") ?? "";
        region = new RegionPage (plan, version, Regions.locales (definitions), keyboards, zones,
                                 sample ? "America/Chicago" : Regions.current_timezone (), mode == Mode.NORMAL);
        var disks = sample ? Disks.parse (SAMPLE_DISKS, "/dev/sdb1") : Disks.read ();
        if (disks == null) disks = new GenericArray<Disk> ();
        disk = new DiskPage (plan, disks, sample || FileUtils.test ("/sys/firmware/efi", FileTest.IS_DIR), memory);
        account = new AccountPage (plan, !sample && is_laptop ());
        review = new ReviewPage ();
        copying = new InstallPage ();
        done = new DonePage ();
        failed = new FailedPage ();
        region.say_lacks (lacks (disks));

        var whole = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        rail = new Rail ();
        Crimson.on_glass (rail);
        whole.append (rail);
        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        pages = new Gtk.Stack ();
        pages.transition_type = Gtk.StackTransitionType.CROSSFADE;
        pages.transition_duration = 180;
        pages.add_named (region, "region");
        pages.add_named (disk, "disk");
        pages.add_named (account, "account");
        pages.add_named (review, "review");
        pages.add_named (copying, "installing");
        pages.add_named (done, "done");
        pages.add_named (failed, "failed");
        main.append (Crimson.deck_sheet (pages, "beside over-foot"));

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        foot.add_css_class ("foot");
        Crimson.on_glass (foot);
        foot_note = Parts.text ("", "foot-note", 80);
        foot_note.hexpand = true;
        back = new Gtk.Button.with_label ("Back");
        back.add_css_class ("pill");
        back.add_css_class ("large");
        back.clicked.connect (go_back);
        next = new Gtk.Button.with_label ("Next");
        next.add_css_class ("pill");
        next.add_css_class ("large");
        next.add_css_class ("accent");
        next.clicked.connect (go_next);
        foot.append (foot_note);
        foot.append (back);
        foot.append (next);
        main.append (foot);
        whole.append (main);
        child = whole;
        default_widget = next;

        disk.changed.connect (() => { if (pages.visible_child_name == "disk") say_disk (); });
        account.changed.connect (() => { if (pages.visible_child_name == "account") next.sensitive = plan.account_ready (); });
        review.change.connect (show_page);
        done.stay.connect (() => close ());
        done.restart.connect (() => {
            if (mode != Mode.NORMAL) { close (); return; }
            try { Process.spawn_command_line_async ("systemctl reboot"); }
            catch (SpawnError e) { foot_note.label = "Couldn't restart: " + e.message; }
        });
        close_request.connect (() => {
            if (!installing) return false;
            foot_note.label = "It can't be stopped safely now. Wait for it to finish.";
            return true;
        });
        show_page ("region");
    }

    const string SAMPLE_DISKS = """{"blockdevices": [
      {"name":"sda", "path":"/dev/sda", "size":500107862016, "model":"Samsung SSD 870", "type":"disk", "rm":false, "ro":false, "tran":"sata", "fstype":null, "label":null, "mountpoints":[null],
       "children": [ {"name":"sda1", "path":"/dev/sda1", "start":2048, "size":536870912, "parttype":"c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "partuuid":"11111111-1234-1234-1234-123456789abc", "type":"part", "fstype":"vfat", "label":"SYSTEM", "mountpoints":[null]},
                     {"name":"sda2", "path":"/dev/sda2", "start":1050624, "size":199000000000, "type":"part", "fstype":"ntfs", "label":"Windows", "mountpoints":[null]},
                     {"name":"sda3", "path":"/dev/sda3", "start":389724160, "size":60000000000, "type":"part", "parttype":"4f68bce3-e8cd-4db1-96e7-fbcaf984b709", "partuuid":"33333333-1234-1234-1234-123456789abc", "fstype":"ext4"},
                     {"name":"sda4", "path":"/dev/sda4", "start":506912768, "size":60000000000, "type":"part", "parttype":"933ac7e1-2eb4-4f13-b844-0e14e2aef915", "partuuid":"44444444-1234-1234-1234-123456789abc"},
                     {"name":"sda5", "path":"/dev/sda5", "start":624101376, "size":50000000000, "type":"part", "parttype":"0fc63daf-8483-4772-8e79-3d69d8477de4", "partuuid":"55555555-1234-1234-1234-123456789abc", "fstype":"xfs"} ]},
      {"name":"nvme0n1", "path":"/dev/nvme0n1", "size":1000204886016, "model":"WD Blue SN580", "type":"disk", "rm":false, "ro":false, "tran":"nvme", "fstype":null, "label":null, "mountpoints":[null]},
      {"name":"sdb", "path":"/dev/sdb", "size":16008609792, "model":"USB stick", "type":"disk", "rm":true, "ro":false, "tran":"usb", "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":[null],
       "children": [ {"name":"sdb1", "path":"/dev/sdb1", "size":1600000000, "type":"part", "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":["/run/archiso/bootmnt"]} ]}
    ]}""";

    // ── this computer ──

    private string lacks (GenericArray<Disk> disks) {
        string[] said = {};
        if (memory > 0 && memory < 1900ULL * 1024 * 1024)
            said += "This computer has %s of memory. Crimson Banner OS wants at least 2 GB, and will be slow with less.".printf (Disk.human_size (memory));
        bool any = false;
        foreach (var d in disks) if (Disks.problem (d) == null) any = true;
        if (!any) said += "There's no disk here it can go on. It needs one of at least 20 GiB that isn't the installer's own.";
        return string.joinv ("\n", said);
    }

    private static uint64 memory_bytes () {
        string info;
        try { FileUtils.get_contents ("/proc/meminfo", out info); } catch (FileError e) { return 0; }
        foreach (var line in info.split ("\n")) {
            if (line.has_prefix ("MemTotal:")) return uint64.parse (line.substring (9).strip ().split (" ")[0]) * 1024;
        }
        return 0;
    }

    private static bool is_laptop () {
        string chassis;
        try {
            FileUtils.get_contents ("/sys/class/dmi/id/chassis_type", out chassis);
            int t = int.parse (chassis.strip ());
            if (t == 8 || t == 9 || t == 10 || t == 14 || t == 30 || t == 31 || t == 32) return true;
        } catch (FileError e) { }
        return FileUtils.test ("/sys/class/power_supply/BAT0", FileTest.EXISTS)
            || FileUtils.test ("/sys/class/power_supply/BAT1", FileTest.EXISTS);
    }

    // ── moving between pages ──

    public void show_page (string name) {
        pages.visible_child_name = name;
        int step = name == "region" ? 0 : name == "disk" ? 1 : name == "account" ? 2 : name == "review" ? 3 : name == "done" ? 5 : 4;
        rail.set_current (step);
        back.visible = step >= 1 && step <= 3 || name == "failed";
        next.visible = step <= 3 || name == "failed";
        back.label = name == "failed" ? "Back to the review" : "Back";
        next.label = "Next";
        next.sensitive = true;
        switch (name) {
            case "region":
                foot_note.label = "No internet connection needed: everything comes from this USB stick.";
                break;
            case "disk":
                say_disk ();
                break;
            case "account":
                foot_note.label = "You can add more people later, in Settings, Users.";
                next.sensitive = plan.account_ready ();
                break;
            case "review":
                var d = disk.chosen_disk ();
                if (d != null) review.fill (plan, d, disk.after (), disk.manual_review, region.locale_label, region.zone_label, memory);
                next.label = plan.layout == "erase" ? "Erase and install" : "Install";
                foot_note.label = "Pressing %s makes the changes shown above.".printf (next.label);
                break;
            case "installing":
                foot_note.label = "You can leave it: it finishes on its own.";
                break;
            case "done":
                var minutes = (int) Math.ceil (finished_in / 60.0);
                foot_note.label = "Installed in %d minute%s. A record of each step is in %s.".printf (minutes, minutes == 1 ? "" : "s", LOG);
                done.fill (plan);
                break;
            case "failed":
                foot_note.label = "";
                failed.fill (last_error, plan.layout == "erase", LOG);
                next.label = "Close";
                break;
        }
    }

    private void say_disk () {
        next.label = disk.advanced ? "Open the advanced installer" : "Next";
        next.sensitive = disk.ready;
        foot_note.label = disk.foot;
    }

    private void go_back () {
        var name = pages.visible_child_name;
        show_page (name == "account" ? "disk" : name == "review" ? "account" : name == "failed" ? "review" : "region");
    }

    private void go_next () {
        switch (pages.visible_child_name) {
            case "region": show_page ("disk"); break;
            case "disk":
                if (disk.advanced) open_advanced ();
                else if (disk.ready) show_page ("account");
                break;
            case "account":
                if (plan.account_ready ()) show_page ("review"); else account.insist ();
                break;
            case "review": install (); break;
            case "failed": close (); break;
        }
    }

    // partitions to be made, resized or encrypted beside another system: Calamares, until this installer does those too
    private void open_advanced () {
        if (mode != Mode.NORMAL) return;
        try {
            Process.spawn_async (null, { ADVANCED }, null, SpawnFlags.SEARCH_PATH, null, null);
            close ();
        } catch (SpawnError e) {
            foot_note.label = "The advanced installer couldn't be started: " + e.message;
        }
    }

    // ── installing ──

    private void show_progress (int p) {
        int percent = p.clamp (0, 100);
        copying.show_progress (percent, (get_monotonic_time () - started) / 1000000);
        rail.set_part (percent / 100.0);
    }

    private void install () {
        installing = true;
        started = get_monotonic_time ();
        last_error = "";
        show_page ("installing");
        copying.show_step ("checks");
        show_progress (0);
        Timeout.add_seconds (14, () => {
            if (!installing) return Source.REMOVE;
            copying.next_tip ();
            return Source.CONTINUE;
        });
        if (mode == Mode.SAMPLE) return;
        run_backend.begin ();
    }

    private async void run_backend () {
        // a stand-in given by the tests runs as whoever runs the installer; the real one as root, through sudo
        var stand_in = Environment.get_variable ("CRIMSON_INSTALLER_BACKEND");
        string[] argv = stand_in != null ? new string[] { stand_in }
                      : Environment.get_user_name () == "root" ? new string[] { BACKEND } : new string[] { "sudo", "-n", BACKEND };
        bool ok = false;
        try {
            var proc = new Subprocess.newv (argv, SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE);
            var input = proc.get_stdin_pipe ();
            var plan_text = plan.to_input ();
            yield input.write_all_async (plan_text.data, Priority.DEFAULT, null, null);
            yield input.close_async ();
            var lines = new DataInputStream (proc.get_stdout_pipe ());
            string? line;
            while ((line = yield lines.read_line_utf8_async ()) != null) {
                string t;
                switch (Progress.parse (line, out t)) {
                    case Said.STEP:
                        copying.show_step (t);
                        if (mode == Mode.TEST) { print ("step %s\n", Progress.label (t)); stdout.flush (); }
                        break;
                    case Said.PROGRESS: show_progress (int.parse (t)); break;
                    case Said.ERROR: last_error = t; break;
                    case Said.DONE: ok = true; break;
                    default: break;
                }
            }
            yield proc.wait_async ();
            if (!proc.get_successful ()) ok = false;
            if (!ok && last_error == "") last_error = "It stopped without saying why (exit %d).".printf (proc.get_exit_status ());
        } catch (Error e) {
            last_error = "crimson-install-system couldn't be run: " + e.message;
        }
        end_install (ok);
    }

    private void end_install (bool ok) {
        installing = false;
        finished_in = (get_monotonic_time () - started) / 1000000;
        if (ok) show_progress (100);
        show_page (ok ? "done" : "failed");
        finished (ok, last_error);
    }

    // ── what CI and the samples drive ──

    /// Fills the fields as a person would, from a plan file (the same KEY=VALUE lines the backend reads), and goes
    /// through the pages to Install.
    public void run_test_plan (HashTable<string, string> values) {
        if (!region.pick (values["locale"] ?? "en_US.UTF-8", values["keyboard"], values["timezone"])) {
            finished (false, "Unknown locale, keyboard or time zone");
            return;
        }
        int step = 0;
        Timeout.add (700, () => {
            switch (step++) {
                case 0: go_next (); break;     // to Disk
                case 1:
                    if (!disk.pick_disk (values["disk"])) {
                        finished (false, "Missing or unavailable installation disk");
                        return Source.REMOVE;
                    }
                    disk.pick_options (values["fs"] ?? "btrfs", values["swap"] ?? "auto", values["encrypt"] == "1" ? values["passphrase"] : null);
                    if (!disk.ready) { finished (false, "Invalid disk settings"); return Source.REMOVE; }
                    go_next ();               // to Account
                    break;
                case 2:
                    account.fill (values["fullname"] ?? "Test User", values["user"], values["password"] ?? "", values["hostname"],
                                  values["autologin"] == "1", values["rootpassword"]);
                    if (!plan.account_ready ()) { printerr ("crimson-installer: the test plan's account won't do\n"); finished (false, "account"); return Source.REMOVE; }
                    go_next ();               // to Review
                    break;
                case 3:
                    if (mode == Mode.TEST) go_next (); // Install
                    return Source.REMOVE;
            }
            return Source.CONTINUE;
        });
    }

    /// A page as it looks with a sample's choices, for the screenshots.
    public void show_sample (string page) {
        account.fill ("Alex Rivera", null, "correct horse", null, false, null);
        finished_in = 9 * 60;
        if (page != "disk" && page != "keep-windows") disk.sample_erase ();     // the disk page starts without a layout
        switch (page) {
            case "keep-windows":
                show_page ("disk");
                disk.explain_keeping ();
                break;
            case "alongside":
                show_page ("disk");
                disk.sample_beside ();
                break;
            case "encrypted":
                show_page ("disk");
                disk.sample_encrypted ();
                break;
            case "manual":
            case "manual-review":
            case "manual-change":
                show_page ("disk");
                disk.sample_manual ();
                if (page == "manual-review") show_page ("review");
                if (page == "manual-change") disk.sample_change ();
                break;
            case "installing":
                install ();
                started = get_monotonic_time () - 240 * 1000000L;
                copying.show_step ("copy");
                show_progress (62);
                break;
            case "failed":
                last_error = "Couldn't make the file system on /dev/sda4.";
                installing = true;
                started = get_monotonic_time ();
                end_install (false);
                break;
            default:
                show_page (page);
                break;
        }
    }
}

}
