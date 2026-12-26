// SPDX-License-Identifier: GPL-3.0-or-later
// A Windows installation's people and their folders, on a drive that is open here: for Welcome, and for the shell's
// import of other browsers' bookmarks. GLib only, and it only reads.
namespace WindowsDrive {

/// Somebody's account on that Windows.
public class Person : Object {
    public string name;
    public string home;          // …/Users/Ana
    public Person (string name, string home) { this.name = name; this.home = home; }
}

/// One of their folders worth bringing, and the folder here it belongs in.
public class Folder : Object {
    public string label;
    public string path;
    public UserDirectory place;
    public bool cloud;           // OneDrive's
    public Folder (string name, string path, UserDirectory place, bool cloud = false) {
        this.label = cloud ? name + " in OneDrive" : name;
        this.path = path; this.place = place; this.cloud = cloud;
    }
}

private bool is_dir (string path) { return FileUtils.test (path, FileTest.IS_DIR); }

/// Where Windows installations are open now, from /proc/self/mounts (or the text given).
public string[] roots (string? mounts = null) {
    string text = mounts ?? "";
    if (mounts == null) try { FileUtils.get_contents ("/proc/self/mounts", out text); } catch (FileError e) { }
    string[] found = {};
    foreach (var line in text.split ("\n")) {
        var f = line.split (" ");
        if (f.length < 3 || !(f[2] in new string[] { "ntfs", "ntfs3", "fuseblk" })) continue;
        var at = f[1].compress ();                       // a space is \040 there
        if (is_dir (Path.build_filename (at, "Users")) && is_dir (Path.build_filename (at, "Windows")) && !(at in found)) found += at;
    }
    return found;
}

/// The people with an account on it, without Windows' own.
public Person[] people (string root) {
    var list = new GenericArray<Person> ();
    var users = Path.build_filename (root, "Users");
    try {
        var dir = Dir.open (users);
        string? n;
        while ((n = dir.read_name ()) != null) {
            if (n.down () in new string[] { "public", "default", "default user", "all users" } || n.down ().has_prefix ("defaultuser")) continue;
            var home = Path.build_filename (users, n);
            if (!FileUtils.test (home, FileTest.IS_SYMLINK) && is_dir (Path.build_filename (home, "AppData"))) list.add (new Person (n, home));
        }
    } catch (FileError e) { }
    list.sort ((a, b) => strcmp (a.name.casefold (), b.name.casefold ()));
    return list.data;
}

private bool holds_files (string path) {
    try {
        var dir = Dir.open (path);
        string? n;
        while ((n = dir.read_name ()) != null) if (n.down () != "desktop.ini") return true;
    } catch (FileError e) { }
    return false;
}

/// Their folders with something in them. OneDrive moves some of them inside its own folder.
public Folder[] folders (Person who) {
    string[] names = { "Documents", "Pictures", "Music", "Videos", "Downloads", "Desktop" };
    UserDirectory[] places = { UserDirectory.DOCUMENTS, UserDirectory.PICTURES, UserDirectory.MUSIC, UserDirectory.VIDEOS,
                               UserDirectory.DOWNLOAD, UserDirectory.DESKTOP };
    Folder[] list = {};
    for (int i = 0; i < names.length; i++) {
        var plain = Path.build_filename (who.home, names[i]);
        var cloud = Path.build_filename (who.home, "OneDrive", names[i]);
        if (holds_files (plain)) list += new Folder (names[i], plain, places[i]);
        if (holds_files (cloud)) list += new Folder (names[i], cloud, places[i], true);
    }
    return list;
}

}
