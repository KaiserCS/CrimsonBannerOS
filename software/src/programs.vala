// SPDX-License-Identifier: GPL-3.0-or-later
// Programs, not sources: the same program from our catalogue, Arch, Flathub, AppImageHub or the AUR is one program,
// with each source a way to get it ("Get it from"). They're matched by AppStream id, then by name. Arch's packages
// that aren't desktop programs (libraries, fonts, tools), and AUR packages that match no program, stay packages,
// shown after the programs, each with a page of its own.
namespace Software {

/// The order Software suggests sources in (the owner's): our own, Arch, Flatpak, AppImage, the AUR.
public int source_rank (Source s) {
    switch (s) {
    case Source.CRIMSON_BANNER: return 0;
    case Source.ARCH: return 1;
    case Source.FLATPAK: return 2;
    case Source.APPIMAGE: return 3;
    default: return 4;
    }
}

/// Which source's words and pictures a program shows: Flathub's are the fullest, then ours, Arch's, AppImageHub's,
/// the AUR's.
private int face_rank (Item i) {
    switch (i.source) {
    case Source.FLATPAK: return 0;
    case Source.CRIMSON_BANNER: return 1;
    case Source.ARCH: return i.app_id != null ? 2 : 5;
    case Source.APPIMAGE: return 3;
    default: return 4;
    }
}

/// One program, from however many places offer it.
public class Program : Object {
    public string key = "";
    public GenericArray<Item> offers = new GenericArray<Item> ();   // in the suggested order

    /// The offer whose name, words and pictures are shown.
    public Item face {
        owned get {
            Item best = offers[0];
            foreach (var o in offers) if (face_rank (o) < face_rank (best)) best = o;
            return best;
        }
    }

    /// The source Software suggests: the first in the owner's order.
    public Item suggested { get { return offers[0]; } }

    public string name { get { return face.name; } }

    /// The offer that's installed, if one is.
    public Item? installed_offer {
        owned get { foreach (var o in offers) if (o.installed) return o; return null; }
    }

    public bool update_available { get { foreach (var o in offers) if (o.update_available) return true; return false; } }

    /// Free when any way of getting it is (the same program; a source that doesn't state a licence doesn't make it
    /// less free).
    public Verdict licence {
        get {
            var v = Verdict.UNSTATED;
            foreach (var o in offers) {
                var l = o.licence;
                if (l == Verdict.FREE) return l;
                if (l == Verdict.NOT_FREE) v = l;
            }
            return v;
        }
    }

    public bool has (Source s) { foreach (var o in offers) if (o.source == s) return true; return false; }

    public bool in_category (string cat) {
        foreach (var o in offers) foreach (var c in o.categories) if (c == cat) return true;
        return false;
    }

    public void add (Item i) {
        offers.add (i);
        offers.sort ((a, b) => source_rank (a.source) - source_rank (b.source));
    }
}

/// An AppStream id as a key: without ".desktop", in lower case.
public string app_key (string id) {
    var k = id.down ();
    return k.has_suffix (".desktop") ? k.substring (0, k.length - 8) : k;
}

/// Arch's packages read with pacman (versions and licences as the packagers state them) joined with its AppStream
/// data (names, icons, screenshots, categories): the desktop programs among them, each with its package's version,
/// repository and licence. The rest go to `packages`.
public GenericArray<Item> arch_programs (GenericArray<Item> pacman, GenericArray<Item> appstream, GenericArray<Item> packages) {
    var by_name = new HashTable<string, Item> (str_hash, str_equal);
    foreach (var p in pacman) by_name.insert (p.id, p);
    var programs = new GenericArray<Item> ();
    var used = new GenericSet<string> (str_hash, str_equal);
    foreach (var a in appstream) {
        var p = by_name.lookup (a.id);
        if (p == null) continue;                 // in the AppStream data, not in this system's repositories
        a.version = p.version;
        a.repository = p.repository ?? a.repository;
        if (p.license != null) a.license = p.license;
        if (a.homepage == null) a.homepage = p.homepage;
        a.needs = p.needs;
        a.size = p.size;
        programs.add (a);
        used.add (a.id);
    }
    foreach (var p in pacman) if (!used.contains (p.id)) packages.add (p);
    return programs;
}

/// Every source's programs as one list: joined by AppStream id, else by name (a program of the same name from a
/// source the program doesn't have yet joins it). AppImages that match nothing are programs of their own; AUR
/// packages that match nothing go to `packages`. In the order the lists came, each program where it first appeared.
public GenericArray<Program> group_programs (GenericArray<Item>[] lists, GenericArray<Item> packages) {
    var all = new GenericArray<Program> ();
    var by_key = new HashTable<string, Program> (str_hash, str_equal);
    var by_name = new HashTable<string, Program> (str_hash, str_equal);
    var later = new GenericArray<Item> ();
    foreach (var list in lists) foreach (var i in list) {
        if (i.source == Source.AUR || (i.app_id == null && i.source != Source.CRIMSON_BANNER && i.source != Source.FLATPAK)) { later.add (i); continue; }
        var key = i.source == Source.CRIMSON_BANNER ? "crimson:" + i.id : "app:" + app_key (i.app_id ?? i.id);
        var p = by_key.lookup (key);
        if (p == null) {
            var same = by_name.lookup (i.name.casefold ());
            if (same != null && !same.has (i.source) && i.source != Source.CRIMSON_BANNER && !same.has (Source.CRIMSON_BANNER)) p = same;
        }
        if (p == null) {
            p = new Program ();
            p.key = key;
            all.add (p);
            if (!by_name.contains (i.name.casefold ())) by_name.insert (i.name.casefold (), p);
        }
        by_key.insert (key, p);
        p.add (i);
    }
    foreach (var i in later) {
        var p = by_name.lookup (i.name.casefold ());
        if (p != null && !p.has (i.source) && !p.has (Source.CRIMSON_BANNER)) { p.add (i); continue; }
        if (i.source == Source.AUR || i.source == Source.ARCH) { packages.add (i); continue; }
        p = new Program ();
        p.key = "name:" + i.name.casefold ();
        p.add (i);
        all.add (p);
        by_name.insert (i.name.casefold (), p);
    }
    return all;
}

}
