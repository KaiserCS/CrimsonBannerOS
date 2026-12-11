// SPDX-License-Identifier: GPL-3.0-or-later
// Drives through UDisks2 (freedesktop.org's disk service), as the C# shell's RemovableDrives: which filesystems there
// are, read from UDisks2's GetManagedObjects. src/drives.vala listens on the system bus and mounts them; this part
// only reads, without GTK or a bus, for the tests.
namespace Session {

/// A drive's filesystem that can be opened: a USB stick, an SD card, a phone in storage mode, a second disk.
public class Volume : Object {
    public string object_path = "";
    public string device = "";
    public string label = "";
    public uint64 size;
    public string? mount_point;
    public bool removable;
    public string? drive_path;
    public bool can_power_off;
    /// UDisks2's hint that it may be mounted by itself when plugged in (false for drives marked noauto)
    public bool auto_mount = true;
}

namespace Drives {
    public const string NAME = "org.freedesktop.UDisks2";
    public const string ROOT = "/org/freedesktop/UDisks2";
    public const string BLOCK = "org.freedesktop.UDisks2.Block";
    public const string FILESYSTEM = "org.freedesktop.UDisks2.Filesystem";
    public const string DRIVE = "org.freedesktop.UDisks2.Drive";

    /// 1536 → "1.5 KB", as the C# shell's FileOps.FormatSize (powers of 1024, one decimal at most).
    public string size_text (uint64 bytes) {
        string[] u = { "B", "KB", "MB", "GB", "TB" };
        double v = bytes;
        int i = 0;
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
        if (i == 0) return "%llu B".printf (bytes);
        var r = Math.round (v * 10) / 10;
        string n = r == Math.floor (r) ? "%.0f".printf (r) : "%.1f".printf (r);
        return n + " " + u[i];
    }

    /// A NUL-terminated byte string (UDisks2's paths are "ay").
    public string bytes (Variant? v) {
        if (v == null || !v.is_of_type (new VariantType ("ay"))) return "";
        var d = v.get_data_as_bytes ();
        var b = d.get_data ();
        int n = 0;
        while (n < b.length && b[n] != 0) n++;
        return ((string) b).substring (0, n);
    }

    private static Variant? prop (Variant? props, string key) {
        if (props == null) return null;
        return props.lookup_value (key, null);
    }

    private static bool flag (Variant? props, string key) {
        var v = prop (props, key);
        return v != null && v.is_of_type (VariantType.BOOLEAN) && v.get_boolean ();
    }

    private static string text (Variant? props, string key) {
        var v = prop (props, key);
        return v != null && (v.is_of_type (VariantType.STRING) || v.is_of_type (VariantType.OBJECT_PATH)) ? v.get_string () : "";
    }

    /// The filesystems worth showing, from GetManagedObjects' a{oa{sa{sv}}}, by label. The computer's own disks
    /// (HintSystem, not removable) and those UDisks2 says to ignore are left out.
    public Volume[] parse (Variant objects) {
        var list = new GenericArray<Volume> ();
        if (!objects.is_of_type (new VariantType ("a{oa{sa{sv}}}"))) return {};
        var iter = objects.iterator ();
        string path;
        Variant ifaces;
        while (iter.next ("{o@a{sa{sv}}}", out path, out ifaces)) {
            var block = ifaces.lookup_value (BLOCK, null);
            var fs = ifaces.lookup_value (FILESYSTEM, null);
            if (block == null || fs == null || flag (block, "HintIgnore")) continue;
            var drive_path = text (block, "Drive");
            Variant? drive = null;
            if (drive_path.length > 1) {
                var d = objects.lookup_value (drive_path, null);
                if (d != null) drive = d.lookup_value (DRIVE, null);
            }
            bool removable = flag (drive, "Removable") || flag (drive, "MediaRemovable") || text (drive, "ConnectionBus") == "usb";
            if (flag (block, "HintSystem") && !removable) continue;      // the computer's own disks are under / already
            string? mount = null;
            var mounts = prop (fs, "MountPoints");
            if (mounts != null && mounts.is_of_type (new VariantType ("aay")))
                for (size_t i = 0; i < mounts.n_children () && mount == null; i++) {
                    var m = bytes (mounts.get_child_value (i));
                    if (m != "") mount = m;
                }
            var sz = prop (block, "Size");
            uint64 size = sz != null && sz.is_of_type (VariantType.UINT64) ? sz.get_uint64 () : 0;
            var vm = (text (drive, "Vendor").strip () + " " + text (drive, "Model").strip ()).strip ();
            string label = text (block, "IdLabel");
            if (label == "") label = text (block, "HintName");
            if (label == "") {
                var sized = size > 0 ? size_text (size) + " " : "";
                if (vm != "") label = sized + vm;
                else label = size > 0 ? sized + "drive" : "Drive";
            }
            var v = new Volume ();
            v.object_path = path;
            v.device = bytes (prop (block, "PreferredDevice"));
            if (v.device == "") v.device = bytes (prop (block, "Device"));
            v.label = label;
            v.size = size;
            v.mount_point = mount;
            v.removable = removable;
            v.drive_path = drive_path.length > 1 ? drive_path : null;
            v.can_power_off = flag (drive, "CanPowerOff");
            var auto = prop (block, "HintAuto");
            v.auto_mount = auto == null || !auto.is_of_type (VariantType.BOOLEAN) || auto.get_boolean ();
            list.add (v);
        }
        list.sort ((a, b) => strcmp (a.label.casefold (), b.label.casefold ()));
        return list.data;
    }

    /// The removable ones in now that weren't in before (just plugged in).
    public Volume[] arrived (Volume[] before, Volume[] now) {
        Volume[] r = {};
        foreach (var v in now) {
            if (!v.removable) continue;
            bool had = false;
            foreach (var b in before) if (b.object_path == v.object_path) had = true;
            if (!had) r += v;
        }
        return r;
    }
}

}
