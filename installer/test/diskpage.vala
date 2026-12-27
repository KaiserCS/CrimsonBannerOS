// SPDX-License-Identifier: GPL-3.0-or-later
// Use the actual GTK controls with synthetic disks. Never run the backend.
using Installer;

int main () {
    Gtk.init ();
    var disks = Disks.parse ("""{"blockdevices":[
        {"type":"disk","name":"vda","size":42949672960,"children":[{"type":"part","fstype":"ext4"}]},
        {"type":"disk","name":"vdb","size":42949672960,"fstype":"crypto_LUKS"},
        {"type":"disk","name":"vdc","size":42949672960,"children":[{"type":"part"}]},
        {"type":"disk","name":"vdd","size":42949672960},
        {"type":"disk","name":"vde","size":42949672960,"children":[{"type":"part","fstype":"ntfs"}]}
    ]}""");
    var plan = new Plan ();
    var page = new DiskPage (plan, disks, true, 8ULL << 30);
    assert (plan.disk == "/dev/vda");
    for (int i = 0; i <= disks.length; i++) {
        var disk = disks[i % disks.length];
        assert (page.pick_disk (disk.path));
        assert (!page.ready && plan.layout == "" && !plan.encrypt);
        assert (plan.passphrase == "" && plan.confirm == "");
        if (i == 0) page.sample_encrypted ();
        else page.sample_erase ();
        assert (page.ready && plan.layout == "erase");
    }
    print ("Installer requires a layout for every target disk.\n");
    return 0;
}
