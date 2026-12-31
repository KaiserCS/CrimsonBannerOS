// SPDX-License-Identifier: GPL-3.0-or-later
namespace Writer {
private const string SERVICE = "org.freedesktop.UDisks2";
private const string BLOCK = "org.freedesktop.UDisks2.Block";
[CCode (cname = "writer_matches_fd")]
extern bool matches_fd (int fd, uint64 number, uint64 sequence, uint64 size);

public class Target : Object {
    public string path = "";
    public string device = "";
    public string model = "";
    public uint64 size;
    public uint64 number;
    public uint64 sequence;
    public string label () { return "%s · %s · %s".printf (model, format_size (size), device); }

    public bool same (Target other) {
        return sequence != 0 && sequence == other.sequence && number == other.number && size == other.size &&
               path == other.path && device == other.device && model == other.model;
    }

    public void write_image (Image image, Cancellable cancel, Report report) throws Error {
        if (image.size > size || image.digest == "") throw new IOError.INVALID_DATA ("Select a verified image and a larger drive.");
        require_present (cancel);
        var bus = Bus.get_sync (BusType.SYSTEM, cancel);
        var opts = new VariantBuilder (VariantType.VARDICT);
        opts.add ("{sv}", "flags", new Variant.int32 (Posix.O_EXCL | Posix.O_CLOEXEC | Posix.O_SYNC));
        UnixFDList? descriptors;
        var reply = bus.call_with_unix_fd_list_sync (SERVICE, path, BLOCK, "OpenDevice",
            new Variant ("(s@a{sv})", "rw", opts.end ()), new VariantType ("(h)"),
            DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 120000, null, out descriptors, cancel);
        if (descriptors == null) throw new IOError.FAILED ("No drive handle returned.");
        int fd = descriptors.get (reply.get_child_value (0).get_handle ());
        descriptors = null;
        try {
            require_present (cancel);
            if (!matches_fd (fd, number, sequence, size))
                throw new IOError.FAILED ("The USB drive changed. Refresh and select it again.");
            image.transfer (fd, size, cancel, report);
        } finally {
            Posix.close (fd);
        }
    }

    private void require_present (Cancellable cancel) throws Error {
        foreach (var current in discover (cancel)) if (same (current)) return;
        throw new IOError.FAILED ("The selected USB drive is gone, changed or in use. Unmount it and refresh.");
    }
}

private Variant? iface (Variant info, string name) {
    return info.lookup_value (SERVICE + "." + name, VariantType.VARDICT);
}

public bool eligible (Variant drive, Variant block) {
    return drive.lookup_value ("ConnectionBus", VariantType.STRING)?.get_string () == "usb" &&
           drive.lookup_value ("MediaAvailable", VariantType.BOOLEAN)?.get_boolean () == true &&
           drive.lookup_value ("Optical", VariantType.BOOLEAN)?.get_boolean () == false &&
           block.lookup_value ("ReadOnly", VariantType.BOOLEAN)?.get_boolean () == false &&
           block.lookup_value ("HintSystem", VariantType.BOOLEAN)?.get_boolean () == false &&
           block.lookup_value ("HintIgnore", VariantType.BOOLEAN)?.get_boolean () == false;
}

// Skip every drive with a mounted filesystem, swap or unlocked encryption.
// The kernel's exclusive open also covers holders outside this mount namespace.
public bool busy (Variant objects, string owner) {
    var it = objects.iterator ();
    string path;
    Variant info;
    while (it.next ("{o@a{sa{sv}}}", out path, out info)) {
        var block = iface (info, "Block");
        if (block == null || block.lookup_value ("Drive", VariantType.OBJECT_PATH)?.get_string () != owner) continue;
        var fs = iface (info, "Filesystem");
        if (fs != null) {
            var points = fs.lookup_value ("MountPoints", new VariantType ("aay"));
            if (points == null || points.n_children () != 0) return true;
        }
        if (iface (info, "Swapspace") != null) return true;
        var crypt = iface (info, "Encrypted");
        if (crypt != null && crypt.lookup_value ("CleartextDevice", VariantType.OBJECT_PATH)?.get_string () != "/") return true;
    }
    return false;
}

private string attribute (string disk, string key) throws Error {
    string data;
    FileUtils.get_contents ("/sys/class/block/" + disk + "/" + key, out data);
    return data.strip ();
}

public GenericArray<Target> discover (Cancellable cancel) throws Error {
    var bus = Bus.get_sync (BusType.SYSTEM, cancel);
    var reply = bus.call_sync (SERVICE, "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager",
        "GetManagedObjects", null, new VariantType ("(a{oa{sa{sv}}})"), DBusCallFlags.NONE, 10000, cancel);
    var objects = reply.get_child_value (0);
    var list = new GenericArray<Target> ();
    var it = objects.iterator ();
    string path;
    Variant info;
    while (it.next ("{o@a{sa{sv}}}", out path, out info)) {
        var block = iface (info, "Block");
        if (block == null || iface (info, "Partition") != null) continue;
        var owner = block.lookup_value ("Drive", VariantType.OBJECT_PATH)?.dup_string ();
        if (owner == null || owner == "/") continue;
        var all = objects.lookup_value (owner, null);
        if (all == null) continue;
        var drive = iface (all, "Drive");
        if (drive == null || !eligible (drive, block) || busy (objects, owner)) continue;
        var t = new Target ();
        t.path = path;
        var device = block.lookup_value ("Device", VariantType.BYTESTRING);
        var number = block.lookup_value ("DeviceNumber", VariantType.UINT64);
        var size = block.lookup_value ("Size", VariantType.UINT64);
        if (device == null || number == null || size == null) continue;
        t.device = device.get_bytestring ();
        if (!Regex.match_simple ("^/dev/sd[a-z]+$", t.device)) continue;
        string disk = Path.get_basename (t.device);
        try {
            if (attribute (disk, "removable") != "1" || attribute (disk, "ro") != "0") continue;
            t.sequence = uint64.parse (attribute (disk, "diskseq"));
        } catch (Error e) { continue; }
        t.number = number.get_uint64 ();
        t.size = size.get_uint64 ();
        if (t.number == 0 || t.sequence == 0 || t.size == 0) continue;
        t.model = ((drive.lookup_value ("Vendor", VariantType.STRING)?.get_string () ?? "") + " " +
                   (drive.lookup_value ("Model", VariantType.STRING)?.get_string () ?? "")).strip ();
        if (t.model == "") t.model = "USB drive";
        list.add (t);
    }
    return list;
}
}
