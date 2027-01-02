// SPDX-License-Identifier: GPL-3.0-or-later

void wallpaper_tests () {
    yes (Session.wallpaper_width (3840, 2160, 2560, 1440) == 2560, "decode at the display resolution");
    yes (Session.wallpaper_width (3840, 2160, 3440, 1440) == 3440, "cover a wide display");
    yes (Session.wallpaper_width (3840, 2160, 1080, 1920) == 3414, "portrait height sets the width, rounded up");
    yes (Session.wallpaper_width (3840, 2160, 2560, 1920) == 3414, "share one texture across landscape and portrait");
    yes (Session.wallpaper_width (3840, 2160, 1920 * 2, 1080 * 2) == 3840, "retain all pixels at double scale");
    yes (Session.wallpaper_width (1280, 720, 2560, 1440) == 1280, "never enlarge the source on decode");
    yes (Session.wallpaper_width (3840, 2160, 0, 0) == -1, "no monitor geometry yet");
}

void layout_tests () {
    var l = new Session.Layout (copy_to_tmp ("desktop.json"));
    int w, h, icon;
    l.cell_size (out w, out h, out icon);
    yes (l.size == 2 && w == 116 && icon == 80 && !l.auto_arrange, "the icons' size, as the C# shell wrote it");
    var at = l.place ({ "Projects", "Notes.txt", "New.pdf", "Off the grid.png" }, 4, 6);
    yes (at.lookup ("Projects") == 0 && at.lookup ("Notes.txt") == 4, "each where it was kept (column 1 is 4 down)");
    yes (at.lookup ("New.pdf") == 1 && at.lookup ("Off the grid.png") == 2, "new ones, and one off the grid, in the first free places");
    l.keep ("New.pdf", 3, 2);
    try { l.save (); } catch (Error e) { yes (false, "save: " + e.message); }
    var again = new Session.Layout (l.path);
    yes (again.place ({ "New.pdf" }, 4, 6).lookup ("New.pdf") == 3 * 4 + 2, "a dropped icon stays");
    string text = "";
    try { FileUtils.get_contents (l.path, out text); } catch (Error e) { }
    yes (text.contains ("\"SomethingNewer\":42"), "what it doesn't know is kept");
    again.auto_arrange = true;
    yes (again.place ({ "B", "New.pdf" }, 4, 6).lookup ("New.pdf") == 1, "auto arrange: in order, no gaps");
}

void desktop_icon_tests () {
    // the home folder and the Trash: the Trash by default, both kept in desktop.json, older files unchanged
    var l = new Session.Layout (copy_to_tmp ("desktop.json"));
    yes (l.show_trash && !l.show_home && string.joinv (",", l.system_names ()) == "/trash", "a file without SystemIcons: the Trash only");
    l.show_home = true;
    l.show_trash = false;
    try { l.save (); } catch (Error e) { yes (false, "save: " + e.message); }
    var again = new Session.Layout (l.path);
    yes (again.show_home && !again.show_trash && again.system_names ()[0] == Session.Layout.HOME, "which are shown, kept");

    // a 3-row grid: a b c down the first column, d e down the second
    var at = new HashTable<string, int> (str_hash, str_equal);
    string[] names = { "a", "b", "c", "d", "e" };
    for (int i = 0; i < names.length; i++) at.insert (names[i], i);
    yes (Session.Layout.next_to (at, null, 0, 1, 3) == "a", "nothing chosen: an arrow chooses the first");
    yes (Session.Layout.next_to (at, "a", 0, 1, 3) == "b" && Session.Layout.next_to (at, "b", 0, -1, 3) == "a", "down and up");
    yes (Session.Layout.next_to (at, "b", 1, 0, 3) == "e" && Session.Layout.next_to (at, "c", 1, 0, 3) == "e", "right: the same row, else the nearest");
    yes (Session.Layout.next_to (at, "c", 0, 1, 3) == null && Session.Layout.next_to (at, "a", -1, 0, 3) == null, "nothing that way: stays");

    // dragging b and d together, holding b, to column 2 row 1: d keeps its place beside it
    l.keep_group (at, { "b", "d" }, "b", 2, 1, 3, 4);
    var now = l.place (names, 3, 4);
    yes (now.lookup ("b") == 2 * 3 + 1 && now.lookup ("d") == 3 * 3 + 0, "dragged together, kept together");
    l.keep_group (at, { "b", "d" }, "b", 3, 2, 3, 4);
    now = l.place (names, 3, 4);
    yes (now.lookup ("b") == 3 * 3 + 2 && now.lookup ("d") == 3 * 3 + 1, "one past the edge stays at it");
    var arranged = new Session.Layout (copy_to_tmp ("desktop.json"));
    arranged.arrange (true);
    arranged.keep_group (at, { "e" }, "e", 3, 0, 3, 4);
    now = arranged.place (names, 3, 4);
    yes (!arranged.auto_arrange && now.lookup ("e") == 9 && now.lookup ("a") == 0 && now.lookup ("d") == 3, "dragged with auto arrange on: it goes off, the rest stay");

    // typing a name's first letters
    string[] labels = { "Bank", "Budget.ods", "notes.txt", "Banner.png" };
    yes (Session.Layout.find_typed (labels, "bu") == 1 && Session.Layout.find_typed (labels, "NO") == 2, "the first starting with what's typed");
    yes (Session.Layout.find_typed (labels, "b", 0) == 1 && Session.Layout.find_typed (labels, "bb", 1) == 3
         && Session.Layout.find_typed (labels, "b", 3) == 0, "one letter again: the next starting with it, round again");
    yes (Session.Layout.find_typed (labels, "x") == -1, "nothing starts so");

    // the Trash: counted, emptied, its notes with it
    try {
        var trash = test_dir ("shell-trash");
        DirUtils.create_with_parents (Path.build_filename (trash, "files", "old folder", "inside"), 0700);
        DirUtils.create_with_parents (Path.build_filename (trash, "info"), 0700);
        FileUtils.set_contents (Path.build_filename (trash, "files", "a.txt"), "a");
        FileUtils.set_contents (Path.build_filename (trash, "files", "old folder", "inside", "b.txt"), "b");
        FileUtils.set_contents (Path.build_filename (trash, "info", "a.txt.trashinfo"), "[Trash Info]\nPath=/home/me/a.txt\n");
        FileUtils.set_contents (Path.build_filename (trash, "info", "gone.trashinfo"), "[Trash Info]\n");
        yes (Session.Trash.count (trash) == 2, "the Trash's count");
        yes (Session.Trash.empty (trash) == 0 && Session.Trash.count (trash) == 0, "emptied");
        yes (!FileUtils.test (Path.build_filename (trash, "info", "a.txt.trashinfo"), FileTest.EXISTS)
             && !FileUtils.test (Path.build_filename (trash, "info", "gone.trashinfo"), FileTest.EXISTS), "its notes too");
        yes (Session.Trash.count (Path.build_filename (trash, "nothing")) == 0 && Session.Trash.empty (Path.build_filename (trash, "nothing")) == 0,
             "no Trash yet: empty");
    } catch (Error e) { yes (false, "the Trash: " + e.message); }
}

Variant udisks_props (string[] pairs_kv, Variant[] values) {
    var b = new VariantBuilder (new VariantType ("a{sv}"));
    for (int i = 0; i < pairs_kv.length; i++) b.add ("{sv}", pairs_kv[i], values[i]);
    return b.end ();
}

Variant ay (string s) { return new Variant.bytestring (s); }

void drives_and_background_tests () {
    // UDisks2's GetManagedObjects: a USB stick (mounted), an SD card (not), the computer's own disk, an ignored one
    var objs = new VariantBuilder (new VariantType ("a{oa{sa{sv}}}"));
    void add (VariantBuilder objs, string path, string[] ifaces, Variant[] props) {
        var i = new VariantBuilder (new VariantType ("a{sa{sv}}"));
        for (int k = 0; k < ifaces.length; k++) i.add ("{s@a{sv}}", ifaces[k], props[k]);
        objs.add ("{o@a{sa{sv}}}", path, i.end ());
    }
    string D = "/org/freedesktop/UDisks2/drives/", B = "/org/freedesktop/UDisks2/block_devices/";
    var mounts = new Variant.array (new VariantType ("ay"), { ay ("/run/media/me/STICK") });
    var none = new Variant.array (new VariantType ("ay"), {});
    add (objs, D + "stick", { Session.Drives.DRIVE }, { udisks_props ({ "ConnectionBus", "Vendor", "Model", "CanPowerOff" },
         { new Variant.string ("usb"), new Variant.string ("SanDisk"), new Variant.string ("Cruzer"), new Variant.boolean (true) }) });
    add (objs, B + "sdb1", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "Drive", "IdLabel", "Size", "PreferredDevice", "HintAuto" },
                         { new Variant.object_path (D + "stick"), new Variant.string ("STICK"), new Variant.uint64 (8000000000),
                           ay ("/dev/sdb1"), new Variant.boolean (true) }),
           udisks_props ({ "MountPoints" }, { mounts }) });
    add (objs, D + "card", { Session.Drives.DRIVE }, { udisks_props ({ "MediaRemovable", "Vendor", "Model" },
         { new Variant.boolean (true), new Variant.string (""), new Variant.string ("SD Reader") }) });
    add (objs, B + "mmc1", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "Drive", "Size", "Device", "HintAuto" },
                         { new Variant.object_path (D + "card"), new Variant.uint64 (32 * 1024 * 1024 * 1024LL), ay ("/dev/mmcblk0p1"),
                           new Variant.boolean (false) }),
           udisks_props ({ "MountPoints" }, { none }) });
    add (objs, D + "ssd", { Session.Drives.DRIVE }, { udisks_props ({ "Removable" }, { new Variant.boolean (false) }) });
    add (objs, B + "nvme", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "Drive", "HintSystem" }, { new Variant.object_path (D + "ssd"), new Variant.boolean (true) }),
           udisks_props ({ "MountPoints" }, { none }) });
    add (objs, B + "ignored", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "HintIgnore" }, { new Variant.boolean (true) }), udisks_props ({ "MountPoints" }, { none }) });
    add (objs, B + "swap", { Session.Drives.BLOCK }, { udisks_props ({ "Size" }, { new Variant.uint64 (1) }) });
    var v = Session.Drives.parse (objs.end ());
    yes (v.length == 2 && v[0].label == "32 GB SD Reader" && v[1].label == "STICK", "drives: removable filesystems, by label");
    yes (v[1].mount_point == "/run/media/me/STICK" && v[1].device == "/dev/sdb1" && v[1].removable && v[1].can_power_off
         && v[1].auto_mount && v[1].drive_path == D + "stick", "a mounted USB stick");
    yes (v[0].mount_point == null && v[0].device == "/dev/mmcblk0p1" && !v[0].auto_mount, "an SD card, not mounted, not by itself");
    yes (Session.Drives.arrived ({ v[1] }, v).length == 1 && Session.Drives.arrived (v, v).length == 0, "just plugged in");
    yes (Session.Drives.size_text (512) == "512 B" && Session.Drives.size_text (1536) == "1.5 KB"
         && Session.Drives.size_text (8000000000) == "7.5 GB", "sizes as Files shows them");

    // the system's updates
    var pk = new Crimson.Core.PackageUpdate ();
    pk.security = true;
    Crimson.Core.PackageUpdate[] regular = { new Crimson.Core.PackageUpdate (), new Crimson.Core.PackageUpdate () };
    yes (Session.Updates.ready_text (regular) == "2 updates are ready."
         && Session.Updates.ready_text ({ pk }) == "1 update is ready, 1 for security.",
         "what the notification says");
    var at = new DateTime.local (2026, 12, 11, 9, 0, 0);
    yes (Session.Updates.due (null, at) && !Session.Updates.due ("2026-12-10T22:00:00", at)
         && Session.Updates.due ("2026-12-10T12:59:59.1234567", at) && Session.Updates.stamp (at) == "2026-12-11T09:00:00",
         "once a day (20 hours), in .NET's local format");
    yes (Session.Updates.settled (Crimson.Core.UpdateState.FRESH) && Session.Updates.settled (Crimson.Core.UpdateState.CACHED)
         && Session.Updates.settled (Crimson.Core.UpdateState.UNAVAILABLE) && !Session.Updates.settled (Crimson.Core.UpdateState.OFFLINE)
         && !Session.Updates.settled (Crimson.Core.UpdateState.FAILED), "a failed or offline look is made again");

    // the portal's settings: written once, never over the person's own
    try {
        var dir = test_dir ("portal");
        yes (Session.Portal.write_configs (dir) == 3, "the portal's settings written");
        string got;
        var current = Path.build_filename (dir, "xdg-desktop-portal", "redstar-portals.conf");
        var alias = Path.build_filename (dir, "xdg-desktop-portal", "redstaros-portals.conf");
        FileUtils.get_contents (current, out got);
        var preferred = new KeyFile ();
        preferred.load_from_file (current, KeyFileFlags.NONE);
        yes (preferred.get_string ("preferred", "org.freedesktop.impl.portal.FileChooser") == "crimson;gtk" &&
             preferred.get_string ("preferred", "org.freedesktop.impl.portal.Screenshot") == "wlr" &&
             preferred.get_string ("preferred", "org.freedesktop.impl.portal.ScreenCast") == "wlr",
             "our own chooser handles files and wlr still handles screen capture");
        FileUtils.set_contents (current, Session.Portal.OLD_CONFIG);
        FileUtils.set_contents (alias, Session.Portal.OLD_CONFIG + "# personal settings\n");
        yes (Session.Portal.write_configs (dir) == 1, "only update the unmodified desktop preferences");
        string updated;
        FileUtils.get_contents (current, out updated);
        yes (updated == got, "existing sessions get the same file picker as new ones");
        FileUtils.set_contents (current, Session.Portal.GTK_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "leave GTK's file picker behind");
        FileUtils.get_contents (current, out updated);
        yes (updated == got, "and take up our own");
        FileUtils.set_contents (current, Session.Portal.CHOOSER_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "leave GTK's print window behind");
        FileUtils.get_contents (current, out updated);
        yes (updated.contains ("portal.Print=crimson-print;gtk"), "and take up our own print prompt");
        FileUtils.get_contents (alias, out updated);
        yes (updated == Session.Portal.OLD_CONFIG + "# personal settings\n", "keep the person's portal settings");
        FileUtils.unlink (alias);
        FileUtils.symlink (alias + ".missing", alias);
        yes (Session.Portal.write_configs (dir) == 0 && FileUtils.test (alias, FileTest.IS_SYMLINK),
             "leave dangling portal configuration links alone");
        var legacy = Path.build_filename (dir, "xdg-desktop-portal-wlr", "config");
        var picker = Path.build_filename (dir, "xdg-desktop-portal-wlr", "RedStar");
        string config;
        FileUtils.get_contents (picker, out config);
        yes (config.contains ("chooser_type=dmenu") && config.contains ("--ok-label='Share'") &&
             config.contains ("|| exit 1") && !config.contains ("chooser_type=none"), "share only after a source is chosen");
        FileUtils.set_contents (picker, Session.Portal.MONITOR_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "upgrade the generated monitor picker");
        FileUtils.get_contents (picker, out config);
        yes (config == Session.Portal.WLR_CONFIG && config.contains ("window or monitor"), "offer individual windows");
        FileUtils.set_contents (legacy, Session.Portal.OLD_WLR_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "migrate the old automatic screen selection");
        FileUtils.get_contents (legacy, out config);
        yes (config == Session.Portal.WLR_CONFIG, "upgrades also use the picker");
        FileUtils.set_contents (legacy, "mine");
        FileUtils.set_contents (picker, "custom");
        yes (got.contains ("ScreenCast=wlr") && Session.Portal.write_configs (dir) == 0, "and not again");
    } catch (Error e) { yes (false, "portal: " + e.message); }
}

void desktop_files_tests () {
    try {
        var dir = test_dir ("deskfiles");
        var desktop = Path.build_filename (dir, "Desktop");
        var other = Path.build_filename (dir, "Other");
        DirUtils.create_with_parents (desktop, 0755);
        DirUtils.create_with_parents (Path.build_filename (other, "Folder", "inner"), 0755);
        FileUtils.set_contents (Path.build_filename (other, "Folder", "inner", "deep.txt"), "deep");
        FileUtils.set_contents (Path.build_filename (other, "note.txt"), "hello");
        // free names, as the C# shell's FileOps.UniquePath
        yes (Session.FileOps.unique_path (desktop, "note.txt") == Path.build_filename (desktop, "note.txt"), "a free name as it is");
        var copied = Session.FileOps.copy_into (Path.build_filename (other, "note.txt"), desktop);
        var again = Session.FileOps.copy_into (Path.build_filename (other, "note.txt"), desktop);
        var third = Session.FileOps.copy_into (Path.build_filename (other, "note.txt"), desktop);
        yes (Path.get_basename (copied) == "note.txt" && Path.get_basename (again) == "note (copy).txt"
             && Path.get_basename (third) == "note (copy 2).txt", "copies under free names");
        var tree = Session.FileOps.copy_into (Path.build_filename (other, "Folder"), desktop);
        string deep;
        FileUtils.get_contents (Path.build_filename (tree, "inner", "deep.txt"), out deep);
        yes (deep == "deep" && Path.get_basename (Session.FileOps.copy_into (Path.build_filename (other, "Folder"), desktop)) == "Folder (copy)",
             "a whole folder copied; a folder keeps its whole name");
        var moved = Session.FileOps.move_into (Path.build_filename (other, "note.txt"), desktop);
        yes (Path.get_basename (moved) == "note (copy 3).txt" && !FileUtils.test (Path.build_filename (other, "note.txt"), FileTest.EXISTS),
             "moved in, under a free name");
        yes (Session.FileOps.move_into (moved, desktop) == moved, "moving into its own folder: nothing to do");

        // the clipboard as Files and GNOME's file managers put it
        string[] paths = { "/home/me/a b.txt", "/home/me/Folder" };
        var text = Session.FileClip.to_text (paths, true);
        yes (text == "cut\nfile:///home/me/a%20b.txt\nfile:///home/me/Folder", "GNOME's copied-files list");
        bool cut;
        var back = Session.FileClip.parse (text, out cut);
        yes (cut && back.length == 2 && back[0] == "/home/me/a b.txt", "and read back");
        back = Session.FileClip.parse (Session.FileClip.to_uri_list (paths), out cut);
        yes (!cut && back.length == 2 && back[1] == "/home/me/Folder", "a URI list: copied");

        // the layout: a renamed icon keeps its place; sorting or auto arrange lays them out afresh
        var lpath = Path.build_filename (dir, "desktop.json");
        var l = new Session.Layout (lpath);
        l.keep ("a.txt", 2, 3);
        l.rename ("a.txt", "b.txt");
        var at = l.place ({ "b.txt" }, 5, 5);
        yes (at.lookup ("b.txt") == 2 * 5 + 3, "renamed, it keeps its place");
        l.sort_by (3);
        at = l.place ({ "b.txt" }, 5, 5);
        yes (l.sort == 3 && at.lookup ("b.txt") == 0, "sorting lays them out afresh");
        l.keep ("b.txt", 1, 1);
        l.arrange (true);
        l.save ();
        var read = new Session.Layout (lpath);
        yes (read.auto_arrange && read.sort == 3 && read.place ({ "b.txt" }, 5, 5).lookup ("b.txt") == 0, "auto arrange, saved");
    } catch (Error e) { yes (false, "desktop files: " + e.message); }
}

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/desktop/wallpaper", wallpaper_tests);
    Test.add_func ("/desktop/layout", layout_tests);
    Test.add_func ("/desktop/desktop-icon", desktop_icon_tests);
    Test.add_func ("/desktop/drives-and-background", drives_and_background_tests);
    Test.add_func ("/desktop/desktop-files", desktop_files_tests);
    return Test.run ();
}
