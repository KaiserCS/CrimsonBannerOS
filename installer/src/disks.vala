// SPDX-License-Identifier: GPL-3.0-or-later
// The disks the system can go on, from lsblk's JSON: whole disks that can be written to, never the one the installer
// was started from, nor CD drives, zram or loop devices. No GTK here: test/unit.vala checks it with lsblk's output.
namespace Installer {

/// A partition the manual layout can give a role: an EFI partition, a Linux partition big enough for the system,
/// or a Linux data or home partition of at least 512 MiB.
public class Part : Choice {
    public string path;
    public uint64 size;
    public string fstype;      // "" when unformatted
    public bool esp;           // can be /boot/efi
    public bool system;        // can be /
    public bool data;          // can be /home, /srv, /data or /mnt/name
    public Part (string id, string label, string path, uint64 size, string fstype) {
        base (id, label);
        this.path = path;
        this.size = size;
        this.fstype = fstype;
    }
    /// Whether its files can be kept: an existing ext4, XFS or Btrfs file system.
    public bool reusable () { return fstype == "ext4" || fstype == "xfs" || fstype == "btrfs"; }
}

public class Disk : Object {
    public string path = "";       // /dev/sda
    public string name = "";       // sda
    public string model = "";
    public uint64 size = 0;
    public uint64 sequence = 0;
    public bool removable = false;
    public string transport = "";  // sata, nvme, usb, mmc
    public GenericArray<Choice> esp = new GenericArray<Choice> ();
    public GenericSet<string> reusable = new GenericSet<string> (str_hash, str_equal);
    public GenericArray<Choice> data_parts = new GenericArray<Choice> ();
    public GenericArray<Choice> roots = new GenericArray<Choice> ();
    public GenericArray<Part> parts = new GenericArray<Part> ();    // esp, roots and data_parts, in disk order
    public bool live = false;      // holds the installer itself
    public bool in_use = false;    // something on it is mounted
    public bool lvm = false;       // holds an LVM physical volume: left to the advanced installer
    public string[] holds = {};    // what's on it now: "Windows", "Linux (ext4)", "other partitions"

    public static string human_size (uint64 bytes) {
        double gb = bytes / 1e9;
        if (gb >= 1000) return "%.1f TB".printf (gb / 1000);
        if (gb < 1) return "%.0f MiB".printf (bytes / 1048576.0);
        return "%.0f GB".printf (gb);
    }

    /// "Samsung SSD 870, 500 GB (sda)"; a USB stick says so.
    public string label () {
        var m = model.strip ();
        if (m == "") m = transport == "usb" ? "USB drive" : transport == "nvme" ? "NVMe drive" : transport == "mmc" ? "Memory card" : "Disk";
        return "%s, %s (%s)".printf (m, human_size (size), name);
    }

    public void add_hold (string what) {
        var h = holds;
        h += what;
        holds = h;
    }

    public string holds_text () {
        if (holds.length == 0) return "Nothing on it yet.";
        return "On it now: " + string.joinv (", ", holds) + ".";
    }
}

namespace Disks {
    public const uint64 MIN_SIZE = 20ULL << 30;

    /// The disks in lsblk -J -b -o NAME,PATH,SIZE,MODEL,TYPE,RM,RO,TRAN,FSTYPE,LABEL,MOUNTPOINTS,PARTTYPE,PARTUUID,DISK-SEQ output; the live one
    /// is the disk holding live_source (the device archiso booted from), if given.
    public GenericArray<Disk>? parse (string json, string? live_source = null) {
        var list = new GenericArray<Disk> ();
        var parser = new Json.Parser ();
        try { parser.load_from_data (json); } catch (Error e) { return null; }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
        var devs = root.get_object ().get_array_member ("blockdevices");
        if (devs == null) return list;
        devs.foreach_element ((a, i, node) => {
            var o = node.get_object ();
            if (str (o, "type") != "disk" || flag (o, "ro")) return;
            var name = str (o, "name");
            if (name.has_prefix ("zram") || name.has_prefix ("loop") || name.has_prefix ("sr") || name.has_prefix ("fd")) return;
            var d = new Disk ();
            d.name = name;
            d.path = str (o, "path");
            if (d.path == "") d.path = "/dev/" + name;
            d.model = str (o, "model");
            d.size = num (o, "size");
            d.sequence = num (o, "disk-seq");
            d.removable = flag (o, "rm");
            d.transport = str (o, "tran");
            if (d.size == 0) return;
            var seen = new GenericSet<string> (str_hash, str_equal);
            visit (o, d, seen, live_source);
            list.add (d);
        });
        return list;
    }

    // the disk's partitions (and what's inside them): what they hold, what's mounted, whether one is the live medium
    void visit (Json.Object o, Disk d, GenericSet<string> seen, string? live_source) {
        if (live_source != null && (str (o, "path") == live_source || "/dev/" + str (o, "name") == live_source)) d.live = true;
        if (o.has_member ("mountpoints") && o.get_member ("mountpoints").get_node_type () == Json.NodeType.ARRAY) {
            o.get_array_member ("mountpoints").foreach_element ((a, i, n) => {
                if (n.get_node_type () == Json.NodeType.VALUE && n.get_string () != null && n.get_string () != "") d.in_use = true;
            });
        }
        var fstype = str (o, "fstype");
        var label = str (o, "label");
        string id = str (o, "partuuid").down ();
        if (str (o, "type") == "part" && !flag (o, "ro") && id.length == 36 && !o.has_member ("children")) {
            uint64 size = num (o, "size");
            string title = "%s (%s, %s)".printf (str (o, "path"), Disk.human_size (size),
                                                fstype == "" ? "unformatted" : fstype);
            string type = str (o, "parttype").down ();
            if (fstype == "ext4" || fstype == "xfs" || fstype == "btrfs") d.reusable.add (id);
            if (size >= (512ULL << 20) && (type == "0fc63daf-8483-4772-8e79-3d69d8477de4" ||
                                          type == "933ac7e1-2eb4-4f13-b844-0e14e2aef915"))
                d.data_parts.add (new Choice (id, title));
            var part = new Part (id, title, str (o, "path"), size, fstype);
            part.data = d.data_parts.length > 0 && d.data_parts[d.data_parts.length - 1].id == id;
            switch (type) {
            case "c12a7328-f81f-11d2-ba4b-00a0c93ec93b":
                part.esp = fstype == "vfat" && size >= 256ULL << 20;
                if (part.esp) d.esp.add (new Choice (id, title));
                break;
            case "0fc63daf-8483-4772-8e79-3d69d8477de4":
            case "4f68bce3-e8cd-4db1-96e7-fbcaf984b709":
                part.system = size >= MIN_SIZE;
                if (part.system) d.roots.add (new Choice (id, title));
                break;
            }
            if (part.esp || part.system || part.data) d.parts.add (part);
        }
        string? what = null;
        if (fstype == "ntfs" || fstype == "BitLocker") what = "Windows";
        else if (fstype == "ext4" || fstype == "ext3" || fstype == "btrfs" || fstype == "xfs" || fstype == "f2fs")
            what = label == "crimson" ? "Crimson Banner OS" : "Linux (%s)".printf (fstype);
        else if (fstype == "apfs" || fstype == "hfsplus") what = "macOS";
        else if (fstype == "crypto_LUKS") what = "an encrypted system";
        else if (fstype == "LVM2_member") { what = "LVM volumes"; d.lvm = true; }
        else if (fstype == "exfat" || (fstype == "vfat" && label != "EFI" && label != "SYSTEM" && label != "ESP")) what = "files (%s)".printf (fstype);
        if (fstype == "iso9660") d.live = d.live || label.has_prefix ("CRIMSON");
        if (what != null && !seen.contains (what)) { seen.add (what); d.add_hold (what); }
        if (o.has_member ("children")) {
            o.get_array_member ("children").foreach_element ((a, i, n) => visit (n.get_object (), d, seen, live_source));
        }
    }

    /// Why the system can't go on this disk, or null.
    public string? problem (Disk d) {
        if (d.live) return "This disk holds the installer you're running.";
        if (d.size < MIN_SIZE) return "Too small: Crimson Banner OS needs at least 20 GiB.";
        if (d.in_use) return "Something on this disk is in use.";
        if (d.lvm) return "This disk holds LVM volumes, which this installer leaves alone. Use Advanced partitioning.";
        return null;
    }

    string str (Json.Object o, string k) {
        if (!o.has_member (k)) return "";
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return "";
        if (n.get_value_type () == typeof (string)) return n.get_string () ?? "";
        return "";
    }
    bool flag (Json.Object o, string k) {
        if (!o.has_member (k)) return false;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return false;
        if (n.get_value_type () == typeof (bool)) return n.get_boolean ();
        if (n.get_value_type () == typeof (string)) return n.get_string () == "1" || n.get_string () == "true";
        if (n.get_value_type () == typeof (int64)) return n.get_int () != 0;
        return false;
    }
    uint64 num (Json.Object o, string k) {
        if (!o.has_member (k)) return 0;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return 0;
        if (n.get_value_type () == typeof (int64)) return (uint64) n.get_int ();
        if (n.get_value_type () == typeof (string)) return uint64.parse (n.get_string ());
        return 0;
    }

    /// The disks on this computer, now (lsblk), or null when lsblk couldn't be run.
    public GenericArray<Disk>? read () {
        string out_, err;
        var stand_in = Environment.get_variable ("CRIMSON_INSTALLER_LSBLK");   // the tests' lsblk output
        if (stand_in != null) {
            try { FileUtils.get_contents (stand_in, out out_); } catch (FileError e) { return null; }
            return parse (out_, null);
        }
        int status;
        try {
            Process.spawn_sync (null, { "lsblk", "-J", "-b", "-o", "NAME,PATH,SIZE,MODEL,TYPE,RM,RO,TRAN,FSTYPE,LABEL,MOUNTPOINTS,PARTTYPE,PARTUUID,DISK-SEQ" },
                                null, SpawnFlags.SEARCH_PATH, null, out out_, out err, out status);
        } catch (SpawnError e) { return null; }
        if (status != 0) return null;
        string? live = null;
        try {
            string src;
            Process.spawn_sync (null, { "findmnt", "-nro", "SOURCE", "/run/archiso/bootmnt" }, null, SpawnFlags.SEARCH_PATH,
                                null, out src, null, null);
            if (src.strip () != "") live = src.strip ();
        } catch (SpawnError e) { }
        return parse (out_, live);
    }
}

}
