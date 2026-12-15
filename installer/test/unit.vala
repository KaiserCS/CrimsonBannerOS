// SPDX-License-Identifier: GPL-3.0-or-later
// The installer's choices, its disks, its lists and what it reads from crimson-install-system, without a display.
using Installer;

const string LSBLK = """{
 "blockdevices": [
  {"name":"sda", "path":"/dev/sda", "size":500107862016, "model":"Samsung SSD 870", "type":"disk", "rm":false, "ro":false, "tran":"sata", "fstype":null, "label":null, "mountpoints":[null],
   "children": [
    {"name":"sda1", "path":"/dev/sda1", "size":536870912, "parttype":"c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "partuuid":"12345678-1234-1234-1234-123456789abc", "model":null, "type":"part", "rm":false, "ro":false, "tran":null, "fstype":"vfat", "label":"SYSTEM", "mountpoints":[null]},
    {"name":"sda2", "path":"/dev/sda2", "size":250000000000, "model":null, "type":"part", "rm":false, "ro":false, "tran":null, "fstype":"ntfs", "label":"Windows", "mountpoints":[null]},
    {"name":"sda3", "path":"/dev/sda3", "size":200000000000, "parttype":"0fc63daf-8483-4772-8e79-3d69d8477de4", "partuuid":"12345678-1234-1234-1234-123456789def", "model":null, "type":"part", "rm":false, "ro":false, "tran":null, "fstype":"ext4", "label":null, "mountpoints":[null]}
   ]},
  {"name":"sdb", "path":"/dev/sdb", "size":16008609792, "model":"Cruzer", "type":"disk", "rm":true, "ro":false, "tran":"usb", "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":[null],
   "children": [ {"name":"sdb1", "path":"/dev/sdb1", "size":1600000000, "model":null, "type":"part", "rm":true, "ro":false, "tran":null, "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":["/run/archiso/bootmnt"]} ]},
  {"name":"nvme0n1", "path":"/dev/nvme0n1", "size":1000204886016, "model":null, "type":"disk", "rm":false, "ro":false, "tran":"nvme", "fstype":null, "label":null, "mountpoints":[null]},
  {"name":"sr0", "path":"/dev/sr0", "size":1073741312, "model":"QEMU DVD-ROM", "type":"rom", "rm":true, "ro":false, "tran":"sata", "fstype":"iso9660", "label":"CRIMSON", "mountpoints":[null]},
  {"name":"zram0", "path":"/dev/zram0", "size":4294967296, "model":null, "type":"disk", "rm":false, "ro":false, "tran":null, "fstype":"swap", "label":null, "mountpoints":["[SWAP]"]},
  {"name":"mmcblk0", "path":"/dev/mmcblk0", "size":8000000000, "model":null, "type":"disk", "rm":false, "ro":false, "tran":"mmc", "fstype":null, "label":null, "mountpoints":[null]}
 ]
}""";

const string BASE_LST = """
! model
  pc105           Generic 105-key PC

! layout
  us              English (US)
  de              German
  gb              English (UK)

! variant
  intl            us: English (US, intl., with dead keys)
  nodeadkeys      de: German (no dead keys)

! option
  grp             Switching to another layout
""";

const string ZONES = "# tzdb\nUS\t+415100-0873900\tAmerica/Chicago\tCentral (most areas)\nGB\t+513030-0000731\tEurope/London\nUS\t+404251-0740023\tAmerica/New_York\tEastern\nAR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\n";

void test_names () {
    assert (Plan.suggest_user ("Alex Rivera") == "alex");
    assert (Plan.suggest_user ("  Zoë Ünal") == "zoe");
    assert (Plan.suggest_user ("123 Main") == "");
    assert (Plan.suggest_user ("Jean-Luc Picard") == "jean-luc");
    assert (Plan.suggest_user ("") == "");
    assert (Plan.suggest_hostname ("alex", true) == "alex-laptop");
    assert (Plan.suggest_hostname ("alex_r", false) == "alex-r-desktop");
    assert (Plan.suggest_hostname ("", false) == "");
}

void test_account () {
    var p = new Plan ();
    assert (!p.account_ready ());
    p.full_name = "Alex Rivera";
    p.user = "Alex";
    assert (p.user_problem () != null);
    p.user = "root";
    assert (p.user_problem () != null);
    p.user = "alex";
    assert (p.user_problem () == null);
    p.password = "correct horse";
    p.password_again = "correct horsE";
    assert (p.password_problem () != null);
    p.password_again = "correct horse";
    assert (p.password_problem () == null);
    p.hostname = "localhost";
    assert (p.hostname_problem () != null);
    p.hostname = "-bad";
    assert (p.hostname_problem () != null);
    p.hostname = "alex-desktop";
    assert (p.hostname_problem () == null);
    assert (p.account_ready ());
}

void test_strength () {
    assert (Plan.strength ("") == 0);
    assert (Plan.strength ("abc") == 1);
    assert (Plan.strength ("abcdefg") == 2);
    assert (Plan.strength ("abcdefg1") == 3);
    assert (Plan.strength ("correct horse battery") == 4);
    assert (Plan.strength_text (4) != "");
}

void test_input () {
    var p = new Plan ();
    p.disk = "/dev/sda"; p.fs = FileSystem.EXT4; p.full_name = " Alex\nRivera "; p.user = "alex";
    p.password = "a=b c"; p.hostname = "box"; p.keyboard = "de:nodeadkeys"; p.timezone = "Europe/London"; p.autologin = true;
    var s = p.to_input ();
    assert ("disk=/dev/sda\n" in s);
    assert ("swap=auto\n" in s);
    assert ("fs=ext4\n" in s);
    assert ("fullname=Alex Rivera\n" in s);   // the line break went
    assert ("password=a=b c\n" in s);         // everything after the first = is the value
    assert ("autologin=1\n" in s);
    assert ("keyboard=de:nodeadkeys\n" in s);
    assert ("timezone=Europe/London\n" in s);
    assert (!("passphrase=" in s));
    p.encrypt = true;
    assert (!p.encryption_ready ());
    p.passphrase = "a secret";
    p.confirm = "a secret";
    assert (p.encryption_ready ());
    assert ("encrypt=1\npassphrase=a secret\n" in p.to_input ());
    p.swap = "small";
    assert (!p.encryption_ready ());
    assert (s.split ("\n").length == 14);     // thirteen settings, each on its own line
}

void test_disks () {
    var disks = Disks.parse (LSBLK, "/dev/sdb1");
    assert (disks != null);
    assert (disks.length == 4);              // sda, sdb, nvme0n1, mmcblk0: no DVD, no zram
    var sda = disks[0];
    assert (sda.esp.length == 1 && sda.roots.length == 1);
    var plan = new Plan ();
    plan.layout = "replace";
    plan.esp_id = sda.esp[0].id;
    plan.root_id = sda.roots[0].id;
    assert ("layout=replace\n" in plan.to_input ());
    assert ("espid=12345678-1234-1234-1234-123456789abc\nrootid=12345678-1234-1234-1234-123456789def\n" in plan.to_input ());
    assert (sda.data_parts.length == 1);
    plan.layout = "manual";
    var part = new Choice ("23456789-1234-1234-1234-123456789abc", "Linux data");
    assert (plan.add_mount (sda.roots[0], "/data", "ext4") != null);
    foreach (string path in new string[] {"/", "/boot", "/home", "/mnt/..", "/mnt/a/b", "/etc", "/mnt/a\n"})
        assert (plan.add_mount (part, path, "keep") != null);
    assert (plan.add_mount (part, "/mnt/projects", "keep") == null);
    assert (plan.add_mount (part, "/srv", "ext4") != null);
    var home = new Choice ("34567890-1234-1234-1234-123456789abc", "Linux home");
    assert (plan.add_mount (home, "/mnt/projects", "xfs") != null);
    assert (plan.add_mount (home, "/home", "ext4") == null);
    assert ("mounts=" + part.id + ":/mnt/projects:keep," + home.id + ":/home:ext4\n" in plan.to_input ());
    assert (sda.label () == "Samsung SSD 870, 500 GB (sda)");
    assert ("Windows" in sda.holds && "Linux (ext4)" in sda.holds);
    assert (sda.holds.length == 2);           // the EFI partition is no one's files
    assert (Disks.problem (sda) == null);
    assert ("Windows" in sda.holds_text ());
    var usb = disks[1];
    assert (usb.live);
    assert (Disks.problem (usb) != null);
    var nvme = disks[2];
    assert (nvme.label () == "NVMe drive, 1.0 TB (nvme0n1)");
    assert (nvme.holds.length == 0 && nvme.holds_text () == "Nothing on it yet.");
    var mmc = disks[3];
    assert ("small" in Disks.problem (mmc));
    assert (Disks.parse ("not json") == null);
    // the partitions the manual layout's table offers, with what each can be
    assert (sda.parts.length == 2);
    assert (sda.parts[0].esp && !sda.parts[0].system && !sda.parts[0].data);
    assert (sda.parts[1].system && sda.parts[1].data && sda.parts[1].reusable ());
    assert (sda.parts[1].path.has_prefix ("/dev/sda") && sda.parts[1].fstype == "ext4");
    // a disk with an LVM physical volume is left to the advanced installer
    var lvm = Disks.parse ("""{"blockdevices": [{"name":"sdc", "path":"/dev/sdc", "size":256060514304, "type":"disk", "ro":false,
        "children": [{"name":"sdc1", "path":"/dev/sdc1", "size":256059465728, "type":"part", "fstype":"LVM2_member",
                      "partuuid":"45678901-1234-1234-1234-123456789abc", "parttype":"e6d6d379-f507-44c2-a23c-238f2a3df928"}]}]}""");
    assert (lvm != null && lvm.length == 1 && lvm[0].lvm && "LVM volumes" in lvm[0].holds);
    assert ("Advanced partitioning" in Disks.problem (lvm[0]));
}

void test_regions () {
    var l = Regions.locales ("#de_DE.UTF-8 UTF-8  \nen_US.UTF-8 UTF-8\n#en_US ISO-8859-1");
    assert (l.length == 2 && l[1].id == "de_DE.UTF-8");
    var k = Regions.keyboards (BASE_LST);
    assert (k.length == 5);
    assert (k[0].id == "gb");                 // sorted by name: English (UK), English (US) and its variant, German…
    assert (k[1].id == "us" && k[2].id == "us:intl");
    assert (k[3].id == "de" && k[4].id == "de:nodeadkeys" && k[4].label == "German (no dead keys)");
    var z = Regions.timezones (ZONES);
    assert (z[0].id == "UTC");
    assert (z.length == 5);
    assert (z[1].label == "Buenos Aires (America)");
    assert (Regions.find (z, "America/Chicago") > 0);
    assert (Regions.find (z, "Mars/Olympus") == -1);
}

void test_progress () {
    string t;
    assert (Progress.parse ("step 4 copy", out t) == Said.STEP && t == "copy");
    assert (Progress.label (t) == "Copying the system");
    assert (Progress.parse ("progress 42", out t) == Said.PROGRESS && t == "42");
    assert (Progress.parse ("error couldn't mount /home", out t) == Said.ERROR && t == "couldn't mount /home");
    assert (Progress.parse ("done", out t) == Said.DONE);
    assert (Progress.parse ("rsync noise", out t) == Said.NOTHING);
    assert (Progress.count () == 14);
    assert (Progress.index ("finish") == 13);
    assert (Progress.time_left (10, 5) == "Working out how long it will take.");
    assert (Progress.time_left (240, 50) == "About 4 minutes left.");
    assert (Progress.time_left (590, 99) == "About a minute left.");
}

// the steps the window shows are the backend's, in its order
void test_steps_match_backend () {
    string script;
    var path = Environment.get_variable ("INSTALLER_BACKEND") ?? "../crimson-install-system";
    try { FileUtils.get_contents (path, out script); } catch (FileError e) { Test.skip ("no backend at " + path); return; }
    int i = script.index_of ("STEPS=(");
    assert (i >= 0);
    var list = script.substring (i + 7, script.index_of (")", i) - i - 7).split (" ");
    assert (list.length == Progress.count ());
    for (int n = 0; n < list.length; n++) assert (Progress.STEPS[n, 0] == list[n]);
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/plan/names", test_names);
    Test.add_func ("/plan/account", test_account);
    Test.add_func ("/plan/strength", test_strength);
    Test.add_func ("/plan/input", test_input);
    Test.add_func ("/disks/lsblk", test_disks);
    Test.add_func ("/regions/lists", test_regions);
    Test.add_func ("/progress/lines", test_progress);
    Test.add_func ("/progress/steps-match-backend", test_steps_match_backend);
    return Test.run ();
}
