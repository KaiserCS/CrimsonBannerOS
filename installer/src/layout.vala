// SPDX-License-Identifier: GPL-3.0-or-later
// A disk as the Disk page and Review draw it, now and after installing: what stands where, and how big it is. The sizes
// after installing are crimson-install-system's own. No GTK here: test/unit.vala checks it.
namespace Installer {

public enum Kind { BOOT, SWAP, SYSTEM, KEPT, FORMATTED, FREE }

public class Piece : Object {
    public string name;
    public uint64 size;
    public Kind kind;
    public Piece (string name, uint64 size, Kind kind) { this.name = name; this.size = size; this.kind = kind; }
    public string text () { return "%s %s".printf (name, Disk.human_size (size)); }
}

namespace Layout {
    const uint64 MIB = 1024 * 1024;
    const uint64 GIB = 1024 * MIB;

    /// Swap as crimson-install-system makes it: as large as the memory, 1 to 8 GiB, on disks of 32 GiB or more.
    public uint64 swap_bytes (string swap, uint64 room, uint64 memory) {
        if (swap == "none" || room == 0) return 0;
        if (room < 32 * GIB) return swap == "auto" ? 0ULL : GIB;
        return (memory / MIB).clamp (1024, 8192) * MIB;
    }

    Piece kept (Slice s) {
        if (s.free) return new Piece ("Free", s.size, Kind.FREE);
        if (s.boot) return new Piece ("Boot", s.size, Kind.BOOT);
        return new Piece (s.holds != "" ? s.holds : "Other", s.size, s.holds == "Swap" ? Kind.SWAP : Kind.KEPT);
    }

    public GenericArray<Piece> now (Disk d) {
        var list = new GenericArray<Piece> ();
        foreach (var s in d.slices) list.add (kept (s));
        return list;
    }

    /// The whole disk given to the system.
    public GenericArray<Piece> erased (uint64 size, string swap, bool encrypt, uint64 memory) {
        var list = new GenericArray<Piece> ();
        uint64 boot = (encrypt ? 2561ULL : 513ULL) * MIB;
        uint64 part = encrypt || swap == "file" ? 0 : swap_bytes (swap, size, memory);
        list.add (new Piece ("Boot", boot, Kind.BOOT));
        if (part > 0) list.add (new Piece ("Swap", part, Kind.SWAP));
        list.add (new Piece ("Crimson Banner OS", size > boot + part ? size - boot - part : 0, Kind.SYSTEM));
        return list;
    }

    /// The system in the largest free room, the rest as it was.
    public GenericArray<Piece> beside (Disk d) {
        var list = new GenericArray<Piece> ();
        bool placed = false;
        foreach (var s in d.slices) {
            if (!placed && s.free && s.size == d.largest_free) {
                list.add (new Piece ("Crimson Banner OS", s.size, Kind.SYSTEM));
                placed = true;
            } else list.add (kept (s));
        }
        return list;
    }

    /// The partitions as they've been given roles: paths[i] is used as roles[i], and formatted unless modes[i] is "keep".
    public GenericArray<Piece> chosen (Disk d, string[] paths, string[] roles, string[] modes) {
        var list = new GenericArray<Piece> ();
        foreach (var s in d.slices) {
            string role = "", mode = "keep";
            for (int i = 0; i < paths.length; i++) if (!s.free && paths[i] == s.path) { role = roles[i]; mode = modes[i]; }
            if (role == "/") list.add (new Piece ("Crimson Banner OS", s.size, Kind.SYSTEM));
            else if (role != "" && role != "/boot/efi")
                list.add (new Piece (role, s.size, mode == "keep" ? Kind.KEPT : Kind.FORMATTED));
            else list.add (kept (s));
        }
        return list;
    }

    /// "Boot 512 MiB, Windows 199 GB, Free 50 GB": the drawing in words.
    public string in_words (GenericArray<Piece> pieces) {
        string[] said = {};
        foreach (var p in pieces) said += p.kind == Kind.FORMATTED ? p.text () + ", newly formatted" : p.text ();
        return string.joinv (" · ", said);
    }

    /// How wide each piece is drawn in `width`: in proportion, but never narrower than `least`, so a small one still shows.
    public double[] widths (GenericArray<Piece> pieces, double width, double least) {
        var w = new double[pieces.length];
        double total = 0, small = 0, large = 0;
        foreach (var p in pieces) total += p.size;
        if (pieces.length == 0 || total <= 0) return w;
        least = double.min (least, width / pieces.length);
        for (int i = 0; i < w.length; i++) {
            w[i] = width * (pieces[i].size / total);
            if (w[i] < least) { small += least - w[i]; w[i] = least; } else large += w[i] - least;
        }
        if (large > 0) for (int i = 0; i < w.length; i++) w[i] -= (w[i] - least) * small / large;
        return w;
    }
}

}
