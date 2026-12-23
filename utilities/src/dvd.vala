// SPDX-License-Identifier: GPL-3.0-or-later
// DVD-Video, for Video and Theater Mode: telling one from any other disc, disc image or folder and finding its name,
// and the discs in this computer's drives, through UDisks2. No GStreamer: dvdplayer.vala plays them.
namespace Utility {

private const int DVD_SECTOR = 2048;

/// A DVD-Video's label, as it's written on it, when there's one at `path` (a drive's device, an .iso, or a folder with
/// VIDEO_TS in it); null when there isn't. Reads a few sectors, which a disc that's still spinning up can take seconds
/// over: in a program, on a thread when it's a drive.
public string? dvd_label (string path) {
    if (FileUtils.test (path, FileTest.IS_DIR)) {
        var top = dvd_folder (path);
        return top != null ? Path.get_basename (top) : null;
    }
    var f = FileStream.open (path, "rb");
    return f != null ? iso_dvd_label (f) : null;
}

/// The folder VIDEO_TS is in, given it or VIDEO_TS itself.
public string? dvd_folder (string path) {
    foreach (var name in new string[] { "VIDEO_TS", "video_ts" }) {
        var up = Path.get_basename (path) == name ? Path.get_dirname (path) : path;
        foreach (var index in new string[] { "VIDEO_TS.IFO", "video_ts.ifo" })
            if (FileUtils.test (Path.build_filename (up, name, index), FileTest.IS_REGULAR)) return up;
    }
    return null;
}

/// Every DVD-Video has an ISO 9660 directory beside its UDF one: its label, if VIDEO_TS is in the top folder.
private string? iso_dvd_label (FileStream f) {
    var s = new uint8[DVD_SECTOR];
    if (!read_sector (f, 16, s) || s[0] != 1 || Memory.cmp (&s[1], "CD001".data, 5) != 0) return null;
    var label = new StringBuilder ();
    for (int i = 40; i < 72; i++) label.append_c (s[i] >= 32 && s[i] < 127 ? (char) s[i] : ' ');
    uint32 at = le32 (s, 156 + 2), size = le32 (s, 156 + 10);
    // the top folder is a sector or two; no more than 64 are read of one that says it's huge
    for (uint32 n = 0; n < uint32.min ((size + DVD_SECTOR - 1) / DVD_SECTOR, 64); n++) {
        if (!read_sector (f, (int64) at + n, s)) return null;
        for (int i = 0; i + 33 < DVD_SECTOR && s[i] >= 34; i += s[i]) {
            int len = s[i + 32];
            if ((s[i + 25] & 2) != 0 && len == 8 && i + 41 <= DVD_SECTOR && Memory.cmp (&s[i + 33], "VIDEO_TS".data, 8) == 0) return label.str.strip ();
        }
    }
    return null;
}
private bool read_sector (FileStream f, int64 n, uint8[] into) {
    return f.seek ((long) (n * DVD_SECTOR), FileSeek.SET) == 0 && f.read (into) == DVD_SECTOR;
}
private uint32 le32 (uint8[] b, int at) { return b[at] | b[at + 1] << 8 | b[at + 2] << 16 | (uint32) b[at + 3] << 24; }

/// Whether Video would open this as a DVD rather than a film: a drive, a folder with VIDEO_TS, or an image of one.
public bool dvd_at (string path) {
    if (path.has_prefix ("/dev/")) return true;             // (asked of the disc only as it's played)
    if (FileUtils.test (path, FileTest.IS_DIR)) return dvd_folder (path) != null;
    return path.down ().has_suffix (".iso") && dvd_label (path) != null;
}

/// A disc's name as people say it: "NIGHT_TRAINS_D1" is Night Trains D1. Labels nobody chose are "DVD".
public string dvd_title (string? label) {
    var l = (label ?? "").replace ("_", " ").strip ();
    var plain = l.replace (" ", "").down ();
    if (plain == "" || plain == "dvd" || plain == "dvdvideo" || plain == "dvdvolume" || plain == "cdrom" || plain == "undefined") return "DVD";
    if (l != l.up ()) return l;                             // someone took care over it
    var r = new StringBuilder ();
    foreach (var w in l.split (" ")) {
        if (w == "") continue;
        if (r.len > 0) r.append_c (' ');
        r.append (w.substring (0, 1));
        r.append (w.substring (1).down ());
    }
    return r.str;
}

/// What to call something being played, a DVD or a file.
public string dvd_name (string path) {
    if (path.has_prefix ("/dev/")) return dvd_title (dvd_label (path));
    var name = video_title (dvd_folder (path) ?? path);
    return name.up () == name ? dvd_title (name) : name;
}

/// A disc in a drive.
public class DvdDisc : Object {
    public string device = "";
    public string drive = "";                               // UDisks2's object
    public string title = "DVD";
}

/// The drives with a disc in them that isn't only music, from UDisks2's GetManagedObjects (a{oa{sa{sv}}}).
public GenericArray<DvdDisc> parse_discs (Variant objects) {
    var loaded = new GenericSet<string> (str_hash, str_equal);
    string path;
    Variant ifaces;
    var iter = objects.iterator ();
    while (iter.next ("{o@a{sa{sv}}}", out path, out ifaces)) {
        var d = ifaces.lookup_value ("org.freedesktop.UDisks2.Drive", new VariantType ("a{sv}"));
        if (d == null) continue;
        bool there = false, optical = false;
        uint32 data = 0;
        d.lookup ("MediaAvailable", "b", out there);
        d.lookup ("Optical", "b", out optical);
        d.lookup ("OpticalNumDataTracks", "u", out data);
        if (there && optical && data > 0) loaded.add (path);
    }
    var discs = new GenericArray<DvdDisc> ();
    iter = objects.iterator ();
    while (iter.next ("{o@a{sa{sv}}}", out path, out ifaces)) {
        var b = ifaces.lookup_value ("org.freedesktop.UDisks2.Block", new VariantType ("a{sv}"));
        if (b == null) continue;
        var drive = b.lookup_value ("Drive", VariantType.OBJECT_PATH);
        var device = b.lookup_value ("Device", VariantType.BYTESTRING);
        if (drive == null || device == null || !loaded.contains (drive.get_string ())) continue;
        var disc = new DvdDisc ();
        disc.device = device.get_bytestring ();
        disc.drive = drive.get_string ();
        discs.add (disc);
    }
    return discs;
}

/// The DVDs in this computer's drives, as they're put in and taken out. Without UDisks2 there are none.
public class DiscWatch : Object {
    public GenericArray<DvdDisc> discs = new GenericArray<DvdDisc> ();
    public signal void changed ();
    private DBusConnection? bus;
    private uint watch;
    private uint soon;
    private int turn;

    public async void start () {
        try {
            bus = yield Bus.get (BusType.SYSTEM);
            // a disc's coming and going are changes to its drive's properties, several at once
            watch = bus.signal_subscribe ("org.freedesktop.UDisks2", "org.freedesktop.DBus.Properties", "PropertiesChanged", null, null, DBusSignalFlags.NONE,
                (c, sender, path, iface, name, args) => {
                    var what = args.get_child_value (0).get_string ();
                    if (what == "org.freedesktop.UDisks2.Drive" || what == "org.freedesktop.UDisks2.Block") look_soon ();
                });
            yield look ();
        } catch (Error e) { }
    }

    public void stop () {
        if (watch != 0) bus.signal_unsubscribe (watch);
        if (soon != 0) Source.remove (soon);
        watch = soon = 0;
    }

    private void look_soon () {
        if (soon != 0) return;
        soon = Timeout.add (600, () => { soon = 0; look.begin (); return Source.REMOVE; });
    }

    private async void look () {
        int mine = ++turn;
        var found = new GenericArray<DvdDisc> ();
        try {
            var r = yield bus.call ("org.freedesktop.UDisks2", "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                                    null, null, DBusCallFlags.NONE, 20000, null);
            var all = parse_discs (r.get_child_value (0));
            SourceFunc back = look.callback;
            new Thread<void> ("discs", () => {
                foreach (var d in all) {
                    var label = dvd_label (d.device);
                    if (label == null) continue;
                    d.title = dvd_title (label);
                    found.add (d);
                }
                Idle.add ((owned) back);
            });
            yield;
        } catch (Error e) { }
        if (mine != turn) return;                           // something changed again meanwhile
        bool same = found.length == discs.length;
        for (int i = 0; same && i < found.length; i++) same = found[i].device == discs[i].device && found[i].title == discs[i].title;
        discs = found;
        if (!same) changed ();
    }

    /// Opens the drive's tray. It must have been stopped first.
    public async void eject (string device) throws Error {
        foreach (var d in discs) if (d.device == device)
            yield bus.call ("org.freedesktop.UDisks2", d.drive, "org.freedesktop.UDisks2.Drive", "Eject",
                            new Variant ("(a{sv})", new VariantBuilder (new VariantType ("a{sv}"))), null, DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 30000, null);
    }
}

}
