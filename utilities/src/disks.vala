// SPDX-License-Identifier: GPL-3.0-or-later
// Disks' view of the computer's drives, through UDisks2 on the system bus: the drives and their partitions, read from
// UDisks2's object list; and the calls that open, close, format and eject them. UDisks2 asks polkit, which asks for
// the administrator password where its rules say so (formatting; internal disks); in a Crimson Banner session the
// shell's polkit agent asks.
namespace Utility {

public const string UDISKS = "org.freedesktop.UDisks2";
private const string BLOCK_I = "org.freedesktop.UDisks2.Block";
private const string DRIVE_I = "org.freedesktop.UDisks2.Drive";
private const string PART_I = "org.freedesktop.UDisks2.Partition";
private const string TABLE_I = "org.freedesktop.UDisks2.PartitionTable";
private const string FS_I = "org.freedesktop.UDisks2.Filesystem";
private const string SWAP_I = "org.freedesktop.UDisks2.Swapspace";

/// Where the computer runs from: a partition open at one of these is never formatted or closed from here.
public const string[] SYSTEM_MOUNTS = { "/", "/boot", "/boot/efi", "/efi", "/home", "/usr", "/var" };

/// One partition (or a whole disk holding a filesystem without a partition table).
public class DiskPart : Object {
    public string block = "";            // UDisks2's object
    public string device = "";
    public int number;
    public uint64 offset;
    public uint64 size;
    public string fs_type = "";
    public string label = "";
    public string? mount_point;
    public bool has_filesystem;
    public bool swap;

    public bool in_use_by_system {
        get {
            if (swap) return true;
            if (mount_point == null) return false;
            foreach (var m in SYSTEM_MOUNTS) if (m == mount_point) return true;
            return false;
        }
    }

    /// Its name, or what it holds.
    public string title () { return label.length > 0 ? label : fs_type.length > 0 ? fs_type : "Partition"; }
}

public class Disk : Object {
    public string path = "";             // UDisks2's drive object
    public string name = "";
    public uint64 size;
    public bool removable;
    public bool can_power_off;
    public string? whole_block;
    public string device = "";
    public GenericArray<DiskPart> parts = new GenericArray<DiskPart> ();

    public bool in_use_by_system { get { foreach (var p in parts) if (p.in_use_by_system) return true; return false; } }
}

/// Filesystems offered when formatting: UDisks2's name, what it's for, and the program that makes it.
public const string[] FORMAT_TYPES = { "exfat", "vfat", "ext4", "ntfs" };
public const string[] FORMAT_LABELS = {
    "exFAT: works with Linux, Windows and macOS (USB sticks, SD cards)",
    "FAT32: works almost everywhere, files up to 4 GB",
    "ext4: Linux only, the usual choice for Linux disks",
    "NTFS: for Windows"
};
public const string[] FORMAT_TOOLS = { "mkfs.exfat", "mkfs.vfat", "mkfs.ext4", "mkfs.ntfs" };

/// The longest name each filesystem takes.
public int label_limit (string type) {
    switch (type) {
    case "vfat": return 11;
    case "exfat": return 15;
    default: return 16;
    }
}

private Variant? iface (Variant ifaces, string name) { return ifaces.lookup_value (name, new VariantType ("a{sv}")); }

private Variant? prop (Variant? props, string key) { return props == null ? null : props.lookup_value (key, null); }

/// A path or name UDisks2 gives as bytes ending in a zero.
public string bytes_text (Variant? v) {
    if (v == null || !v.is_of_type (VariantType.BYTESTRING)) return "";
    var data = v.get_data_as_bytes ().get_data ();
    var b = new StringBuilder ();
    foreach (var c in data) { if (c == 0) break; b.append_c ((char) c); }
    return b.str;
}

private string text_of (Variant? v) { return v != null && v.is_of_type (VariantType.STRING) ? v.get_string () : ""; }
private uint64 u64_of (Variant? v) { return v != null && v.is_of_type (VariantType.UINT64) ? v.get_uint64 () : 0; }
private bool bool_of (Variant? v) { return v != null && v.is_of_type (VariantType.BOOLEAN) && v.get_boolean (); }

/// Drives and their partitions from UDisks2's GetManagedObjects (a{oa{sa{sv}}}): fixed drives first, then by device.
public GenericArray<Disk> parse_udisks (Variant objects) {
    var disks = new GenericArray<Disk> ();
    // the block devices, each with the drive it belongs to
    var block_paths = new GenericArray<string> ();
    var block_ifaces = new GenericArray<Variant> ();
    var iter = objects.iterator ();
    string path;
    Variant ifaces;
    while (iter.next ("{o@a{sa{sv}}}", out path, out ifaces))
        if (iface (ifaces, BLOCK_I) != null) { block_paths.add (path); block_ifaces.add (ifaces); }

    iter = objects.iterator ();
    while (iter.next ("{o@a{sa{sv}}}", out path, out ifaces)) {
        var drive = iface (ifaces, DRIVE_I);
        if (drive == null) continue;
        var d = new Disk ();
        d.path = path;
        Variant? whole = null;
        for (int i = 0; i < block_paths.length; i++) {
            var bi = block_ifaces[i];
            var block = iface (bi, BLOCK_I);
            var owner = prop (block, "Drive");
            if (owner == null || !owner.is_of_type (VariantType.OBJECT_PATH) || owner.get_string () != path) continue;
            var part = iface (bi, PART_I);
            var fs = iface (bi, FS_I);
            // the whole disk: the block that isn't a partition; listed itself only when it holds a filesystem directly
            if (part == null && whole == null) { whole = bi; d.whole_block = block_paths[i]; }
            if (part == null && (fs == null || iface (bi, TABLE_I) != null)) continue;
            var p = new DiskPart ();
            p.block = block_paths[i];
            p.device = bytes_text (prop (block, "PreferredDevice"));
            if (p.device.length == 0) p.device = bytes_text (prop (block, "Device"));
            var n = prop (part, "Number");
            p.number = n != null && n.is_of_type (VariantType.UINT32) ? (int) n.get_uint32 () : 0;
            p.offset = u64_of (prop (part, "Offset"));
            p.size = u64_of (prop (block, "Size"));
            if (p.size == 0) p.size = u64_of (prop (part, "Size"));
            p.fs_type = text_of (prop (block, "IdType"));
            p.label = text_of (prop (block, "IdLabel"));
            p.has_filesystem = fs != null;
            p.swap = iface (bi, SWAP_I) != null;
            var mounts = prop (fs, "MountPoints");
            if (mounts != null && mounts.is_of_type (new VariantType ("aay")))
                for (size_t k = 0; k < mounts.n_children (); k++) {
                    var m = bytes_text (mounts.get_child_value (k));
                    if (m.length > 0) { p.mount_point = m; break; }
                }
            d.parts.add (p);
        }
        if (d.parts.length == 0 && whole == null) continue;
        d.parts.sort ((a, b) => a.offset < b.offset ? -1 : a.offset > b.offset ? 1 : 0);
        var name = (text_of (prop (drive, "Vendor")) + " " + text_of (prop (drive, "Model"))).strip ();
        d.name = name.length > 0 ? name : "Disk";
        d.size = u64_of (prop (drive, "Size"));
        if (whole != null) {
            var wb = iface (whole, BLOCK_I);
            if (d.size == 0) d.size = u64_of (prop (wb, "Size"));
            d.device = bytes_text (prop (wb, "Device"));
        }
        d.removable = bool_of (prop (drive, "Removable")) || bool_of (prop (drive, "MediaRemovable")) || text_of (prop (drive, "ConnectionBus")) == "usb";
        d.can_power_off = bool_of (prop (drive, "CanPowerOff"));
        disks.add (d);
    }
    disks.sort ((a, b) => a.removable != b.removable ? (a.removable ? 1 : -1) : strcmp (a.device, b.device));
    return disks;
}

/// Bytes as people read them: "500 GB", "1.5 TB" (powers of 1000, as drives are sold).
public string drive_size (uint64 bytes) {
    string[] units = { "bytes", "KB", "MB", "GB", "TB", "PB" };
    double v = bytes;
    int u = 0;
    while (v >= 1000 && u < units.length - 1) { v /= 1000; u++; }
    return u == 0 ? "%s bytes".printf (bytes.to_string ()) : "%s %s".printf (one_place (v), units[u]);
}

// ── the calls ──

/// One call to UDisks2; ALLOW_INTERACTIVE_AUTHORIZATION lets polkit ask for the password.
public async Variant udisks_call (string path, string iface_name, string method, Variant? args, int timeout_ms = 120000) throws Error {
    var bus = yield Bus.get (BusType.SYSTEM);
    return yield bus.call (UDISKS, path, iface_name, method, args, null,
                           DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, timeout_ms, null);
}

public async GenericArray<Disk> list_disks () throws Error {
    var r = yield udisks_call ("/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", null, 20000);
    return parse_udisks (r.get_child_value (0));
}

private Variant no_options () { return new Variant.array (new VariantType ("{sv}"), null); }

/// Opens a filesystem; where it's open.
public async string mount (DiskPart p) throws Error {
    var r = yield udisks_call (p.block, FS_I, "Mount", new Variant.tuple ({ no_options () }));
    return r.get_child_value (0).get_string ();
}

public async void unmount (DiskPart p) throws Error {
    yield udisks_call (p.block, FS_I, "Unmount", new Variant.tuple ({ no_options () }), 60000);
}

private Variant format_options (string label) {
    var b = new VariantBuilder (new VariantType ("a{sv}"));
    b.add ("{sv}", "label", new Variant.string (label));
    b.add ("{sv}", "update-partition-type", new Variant.boolean (true));
    return b.end ();
}

private const int SLOW = 600000;         // formatting can take minutes, and may wait for the password

/// Erases one partition and puts a new filesystem on it.
public async void format_part (Disk d, DiskPart p, string type, string label) throws Error {
    if (p.in_use_by_system || d.in_use_by_system && !d.removable) throw new IOError.PERMISSION_DENIED ("the computer is running from this disk");
    if (p.mount_point != null) yield unmount (p);
    yield udisks_call (p.block, BLOCK_I, "Format", new Variant.tuple ({ new Variant.string (type), format_options (label) }), SLOW);
}

/// Erases the whole drive: a new partition table (GPT) with one partition filling it.
public async void format_disk (Disk d, string type, string label) throws Error {
    if (d.in_use_by_system) throw new IOError.PERMISSION_DENIED ("the computer is running from this disk");
    if (d.whole_block == null) throw new IOError.NOT_SUPPORTED ("UDisks2 doesn't offer this disk as a whole");
    foreach (var p in d.parts) if (p.mount_point != null) yield unmount (p);
    yield udisks_call (d.whole_block, BLOCK_I, "Format", new Variant.tuple ({ new Variant.string ("gpt"), no_options () }), SLOW);
    yield udisks_call (d.whole_block, TABLE_I, "CreatePartitionAndFormat", new Variant.tuple ({
        new Variant.uint64 (0), new Variant.uint64 (0), new Variant.string (""), new Variant.string (label), no_options (),
        new Variant.string (type), format_options (label) }), SLOW);
}

/// Closes what's open on it, and powers it off when it can be.
public async void eject (Disk d) throws Error {
    foreach (var p in d.parts) if (p.mount_point != null) yield unmount (p);
    if (d.can_power_off) yield udisks_call (d.path, DRIVE_I, "PowerOff", new Variant.tuple ({ no_options () }), 30000);
}

}
