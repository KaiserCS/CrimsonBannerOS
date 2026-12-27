// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/specifications", () => {
        string name;
        int cores, threads;
        parse_cpuinfo ("processor\t: 0\nmodel name\t: Intel(R) Core(TM) i5\nphysical id\t: 0\ncore id\t: 0\n\nprocessor\t: 1\nmodel name\t: x\nphysical id\t: 0\ncore id\t: 0\n\n"
                       + "processor\t: 2\nphysical id\t: 0\ncore id\t: 1\n\nprocessor\t: 3\nphysical id\t: 1\ncore id\t: 1\n", out name, out cores, out threads);
        eq (name, "Intel Core i5", "the processor's name");
        yes (cores == 3 && threads == 4, "cores of two processors");
        parse_cpuinfo ("processor\t: 0\nBogoMIPS\t: 50\n", out name, out cores, out threads);
        yes (name == "" && cores == 0 && threads == 1, "a processor that says little");
        var amd = "# list\n1.0.0\n7480,\tC0,\tAMD Radeon RX 7600 XT\n7480,\tCF,\tAMD Radeon RX 7600\n";
        eq (amdgpu_name (amd, "7480", "cf"), "AMD Radeon RX 7600", "by revision");
        eq (amdgpu_name (amd, "7480", "aa"), "", "a revision not listed");
        var pci = "# list\n1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t7480  Navi 33 [Radeon RX 7600]\n\t\t1002 7480  A board\n10de  NVIDIA Corporation\n\t2484  GA104 [GeForce RTX 3070]\n"
                  + "1af4  Red Hat, Inc.\n\t1050  Virtio 1.0 GPU\n";
        eq (pci_name (pci, "1002", "7480"), "AMD Radeon RX 7600", "AMD");
        eq (pci_name (pci, "10de", "2484"), "NVIDIA GeForce RTX 3070", "NVIDIA");
        eq (pci_name (pci, "1af4", "1050"), "Red Hat, Inc. Virtio 1.0 GPU", "without brackets");
        eq (pci_name (pci, "1002", "2484"), "", "another maker's number");
        try {
            // a whole computer
            var root = DirUtils.make_tmp ("specs-XXXXXX");
            string[] files = {
                "sys/class/dmi/id/sys_vendor", "System manufacturer", "sys/class/dmi/id/product_name", "System Product Name",
                "sys/class/dmi/id/board_vendor", "Example", "sys/class/dmi/id/board_name", "B650", "sys/class/dmi/id/board_serial", "SECRET",
                "proc/cpuinfo", "processor\t: 0\nmodel name\t: Example 5\nphysical id\t: 0\ncore id\t: 0\n",
                "proc/meminfo", "MemTotal: 32715366 kB\nMemAvailable: 1000 kB\nSwapTotal: 0 kB\n",
                "sys/class/drm/card1/device/vendor", "0x1002", "sys/class/drm/card1/device/device", "0x7480", "sys/class/drm/card1/device/revision", "0xcf",
                "sys/class/drm/card1/device/mem_info_vram_total", "8573157376", "sys/class/drm/card1-DP-1/status", "connected",
                "usr/share/libdrm/amdgpu.ids", amd,
                "sys/block/loop0/size", "2048", "sys/block/sr0/device/model", "Disc", "sys/block/sr0/size", "2048",
                "sys/block/sda/device/model", "Example HDD   ", "sys/block/sda/size", "7814037168", "sys/block/sda/queue/rotational", "1",
                "sys/block/sdb/device/model", "Reader", "sys/block/sdb/size", "0",
                "etc/os-release", "NAME=x\nPRETTY_NAME=\"Crimson Banner OS\"\n", "proc/sys/kernel/osrelease", "6.18.2" };
            for (int i = 0; i < files.length; i += 2) {
                var at = Path.build_filename (root, files[i]);
                DirUtils.create_with_parents (Path.get_dirname (at), 0755);
                FileUtils.set_contents (at, files[i + 1]);
            }
            eq (specifications_text (read_specifications (root)),
                "Computer\n  Motherboard: Example B650\n\nProcessor\n  Model: Example 5\n  Cores: 1 core, 1 thread\n\nMemory\n  Usable: 31.2 GB\n  Swap: None\n\n"
                + "Graphics\n  Card: AMD Radeon RX 7600 · 8 GB\n\nStorage\n  Drive: Example HDD · 4 TB · hard disk\n\nSystem\n  Version: Crimson Banner OS\n  Kernel: Linux 6.18.2\n",
                "every part, and no serial number");
            yes (read_specifications (Path.build_filename (root, "nowhere")).length == 0, "nothing to read");
            new Subprocess.newv ({ "rm", "-rf", root }, SubprocessFlags.NONE).wait ();
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/task-manager", () => {
        string name;
        uint64 ticks;
        yes (parse_stat ("1234 (Web Content (2)) S 1 1234 1234 0 -1 4194560 100 0 0 0 250 50 0 0 20 0 30 0 100 1000 200", out name, out ticks), "a stat line");
        eq (name, "Web Content (2)", "the name, brackets and spaces and all");
        eq (ticks.to_string (), "300", "user and system time");
        yes (!parse_stat ("nonsense", out name, out ticks), "not a stat line");
        uint64 busy, total;
        yes (parse_cpu_line ("cpu  100 0 50 800 50 0 0 0 0 0", out busy, out total), "the processor's line");
        yes (busy == 150 && total == 1000, "idle and waiting aren't busy: %s of %s".printf (busy.to_string (), total.to_string ()));
        int64 used, whole;
        yes (parse_meminfo ("MemTotal:       16000000 kB\nMemFree:  1000 kB\nMemAvailable:   10000000 kB\n", out used, out whole), "meminfo");
        yes (used == 6000000 && whole == 16000000, "in use: total less available");
        eq (memory_text (used, whole), "5.7 / 15.3 GB", "in gigabytes");
        eq (uptime_text (3 * 3600 + 12 * 60 + 5), "3h 12m", "under a day");
        eq (uptime_text (2 * 86400 + 4 * 3600), "2d 4h", "days");
        eq (process_memory (512L << 20), "512 MB", "megabytes");
        eq (process_memory (3L << 29), "1.5 GB", "gigabytes");
        eq (percent (3.456), "3.5 %", "one place");
        yes (is_desktop ("crimson-shell") && is_desktop ("redstar-comp") && !is_desktop ("crimson-online"), "the desktop's own programs");
        var mine = read_processes ();
        bool found = false;
        int self = (int) Posix.getpid ();
        foreach (var p in mine) if (p.pid == self) { found = true; yes (p.bytes > 0 && p.name.length > 0, "its memory and name"); }
        yes (found, "this test among the running programs");
        // graphics memory: a card, the processor's own graphics, a screen, and a card whose driver doesn't say
        try {
            var dir = DirUtils.make_tmp ("drm-XXXXXX");
            string[] cards = { "card0", "536870912", "104857600", "card1", "8573157376", "7194070220", "card1-DP-1", "99999999999", "1" };
            for (int i = 0; i < cards.length; i += 3) {
                var at = Path.build_filename (dir, cards[i], "device");
                DirUtils.create_with_parents (at, 0755);
                FileUtils.set_contents (Path.build_filename (at, "mem_info_vram_total"), cards[i + 1] + "\n");
                FileUtils.set_contents (Path.build_filename (at, "mem_info_vram_used"), cards[i + 2] + "\n");
            }
            DirUtils.create_with_parents (Path.build_filename (dir, "card2", "device"), 0755);
            yes (read_vram (out used, out whole, dir), "a card that says");
            eq (memory_text (used, whole), "6.7 / 8 GB", "the largest card's");
            yes (!read_vram (out used, out whole, Path.build_filename (dir, "card2")), "none says");
            yes (!read_vram (out used, out whole, Path.build_filename (dir, "nowhere")), "no graphics at all");
            string client;
            yes (parse_fdinfo ("pos:\t0\ndrm-client-id:\t7\ndrm-memory-vram:\t2048 KiB\ndrm-resident-vram:\t3 MiB\ndrm-memory-gtt:\t9 KiB\n", out client) == 3 << 20, "the newer name is used, once");
            yes (parse_fdinfo ("drm-client-id:\t7\ndrm-memory-vram:\t2048 KiB\n", out client) == 2 << 20, "the older name");
            yes (parse_fdinfo ("pos:\t0\n", out client) == 0 && client == "", "not a card's");
            // one program: the card open twice under one client, once more under another, and an ordinary file
            var root = Path.build_filename (dir, "42");
            DirUtils.create_with_parents (Path.build_filename (root, "fd"), 0755);
            DirUtils.create_with_parents (Path.build_filename (root, "fdinfo"), 0755);
            string[] fds = { "3", "/dev/dri/renderD128", "1", "4", "/dev/dri/renderD128", "1", "5", "/dev/dri/renderD128", "2", "6", "/tmp/x", "3" };
            for (int i = 0; i < fds.length; i += 3) {
                FileUtils.symlink (fds[i + 1], Path.build_filename (root, "fd", fds[i]));
                FileUtils.set_contents (Path.build_filename (root, "fdinfo", fds[i]), "drm-client-id:\t%s\ndrm-memory-vram:\t1024 KiB\n".printf (fds[i + 2]));
            }
            yes (process_vram (42, dir) == 2 << 20, "each client once");
            yes (process_vram (43, dir) == 0, "a program that has ended");
            new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait ();
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/disks", () => {
        // UDisks2's objects for an SSD the computer runs from, with its partitions out of order, and a USB stick
        // holding a filesystem without a partition table
        var text = """{
          objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD': {'org.freedesktop.UDisks2.Drive': {'Vendor': <'Samsung'>, 'Model': <'SSD'>, 'Size': <uint64 500000000000>}},
          '/org/freedesktop/UDisks2/block_devices/nvme0n1': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/nvme0n1'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD'>}, 'org.freedesktop.UDisks2.PartitionTable': {'Type': <'gpt'>}},
          '/org/freedesktop/UDisks2/block_devices/nvme0n1p2': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/nvme0n1p2'>, 'Size': <uint64 400000000000>, 'IdType': <'ext4'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD'>}, 'org.freedesktop.UDisks2.Partition': {'Number': <uint32 2>, 'Offset': <uint64 1000000000>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <[b'/']>}},
          '/org/freedesktop/UDisks2/block_devices/nvme0n1p1': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/nvme0n1p1'>, 'Size': <uint64 999000000>, 'IdType': <'vfat'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/Samsung_SSD'>}, 'org.freedesktop.UDisks2.Partition': {'Number': <uint32 1>, 'Offset': <uint64 1000000>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <[b'/boot']>}},
          '/org/freedesktop/UDisks2/drives/SanDisk': {'org.freedesktop.UDisks2.Drive': {'Vendor': <'SanDisk'>, 'Model': <'Ultra'>, 'ConnectionBus': <'usb'>, 'CanPowerOff': <true>}},
          '/org/freedesktop/UDisks2/block_devices/sda': {'org.freedesktop.UDisks2.Block': {'Device': <b'/dev/sda'>, 'Size': <uint64 32000000000>, 'IdType': <'exfat'>, 'IdLabel': <'PAMPHLETS'>, 'Drive': <objectpath '/org/freedesktop/UDisks2/drives/SanDisk'>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <@aay []>}}
        }""";
        try {
            var v = Variant.parse (new VariantType ("a{oa{sa{sv}}}"), text);
            var list = parse_udisks (v);
            eq (list.length.to_string (), "2", "two drives");
            var ssd = list[0];
            eq (ssd.name, "Samsung SSD", "the fixed drive first, by its maker and model");
            eq (ssd.device, "/dev/nvme0n1", "its device");
            eq (ssd.parts.length.to_string (), "2", "its two partitions, not the whole disk");
            yes (ssd.parts[0].number == 1 && ssd.parts[1].number == 2, "in order on the disk");
            eq (ssd.parts[1].mount_point, "/", "where they're open");
            yes (ssd.in_use_by_system && !ssd.removable, "the computer runs from it");
            var usb = list[1];
            yes (usb.removable && usb.can_power_off, "the stick: removable, and it can be powered off");
            eq (usb.parts.length.to_string (), "1", "a filesystem on the whole stick counts as one partition");
            eq (usb.parts[0].title (), "PAMPHLETS", "by its name");
            yes (usb.parts[0].mount_point == null && !usb.in_use_by_system, "not open");
            eq (usb.whole_block, "/org/freedesktop/UDisks2/block_devices/sda", "formatted as a whole through its block");
        } catch (Error e) { error (e.message); }
        eq (drive_size (500107862016), "500.1 GB", "sizes as drives are sold");
        eq (drive_size (32000000000), "32 GB", "no .0");
        yes (label_limit ("vfat") == 11 && label_limit ("exfat") == 15 && label_limit ("ext4") == 16, "how long a name may be");
    });

    return Test.run ();
}
