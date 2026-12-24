// SPDX-License-Identifier: GPL-3.0-or-later
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAIL", what); if (!ok) failed++; }

int main () {
    try {
        var file = DirUtils.make_tmp ("online-rooms-XXXXXX") + "/data/rooms.json";
        var l = new RoomList (file);
        l.load ();
        check (l.all.length == 0 && !FileUtils.test (file, FileTest.EXISTS), "none at first, and no file for that");
        var work = l.add ("Work", l.free_colour ());
        var shop = l.add ("Shop “é”", l.free_colour ());
        check (work.colour != shop.colour && RoomList.is_id (work.id) && work.id != shop.id, "each is offered a colour of its own");
        work.tabs = { "https://a.example/?x=1", "https://b.example/" };
        l.save ();
        Posix.Stat s = {};
        check (Posix.stat (file, out s) == 0 && (s.st_mode & 0777) == 0600, "the file is the person's alone");
        var again = new RoomList (file);
        again.load ();
        var w = again.find (work.id);
        check (again.all.length == 2 && w.name == "Work" && w.tabs.length == 2 && w.tabs[0] == "https://a.example/?x=1" && again.all[1].name == "Shop “é”" && again.all[1].colour == shop.colour, "they come back with their tabs");
        check (again.has_name ("wORK", null) && !again.has_name ("work", w) && !again.has_name ("Home", null), "a name is used once, whatever its capitals");
        again.remove (w);
        l.load ();
        check (l.all.length == 1 && l.find (work.id) == null && l.gone.length == 1 && l.gone[0] == work.id, "a removed one's folder is remembered until it's gone");

        check (RoomList.name_from ("  a\nb\t ") == "a b" && RoomList.name_from (" \n ") == "", "a name is one line");
        check (RoomList.name_from (string.nfill (23, 'x') + "éé").char_count () == 24 && RoomList.name_from (string.nfill (23, 'x') + "éé").validate (), "and not a long one");
        check (!RoomList.is_id ("../../../../etc/") && !RoomList.is_id ("") && !RoomList.is_id ("0123456789ABCDEF") && !RoomList.is_id ("0123456789abcdef0"), "an id can't be a path");

        FileUtils.set_contents (file, """{"Rooms":[{"Id":"../../../../home","Name":"Bad"},{"Id":"0123456789abcdef","Name":"","Colour":"Plaid","Tabs":[1,"https://c.example/",null]},{"Id":"0123456789abcdef","Name":"Twice"},7],
            "Removed":["..","0123456789abcdef","fedcba9876543210"]}""");
        l.load ();
        check (l.all.length == 1 && l.all[0].name == "Room" && l.all[0].colour in RoomList.COLOURS && l.all[0].tabs.length == 1, "a file somebody changed is read for what's right in it");
        check (l.gone.length == 1 && l.gone[0] == "fedcba9876543210", "and nothing in it has another folder deleted, or a room's that's there");
        FileUtils.set_contents (file, "{ half");
        l.load ();
        l.add ("New", "Blue");
        string old;
        FileUtils.get_contents (file + ".unreadable", out old);
        check (l.all.length == 1 && old == "{ half", "one that can't be read is put aside, not written over");
    } catch (Error e) { check (false, e.message); }
    print ("%d failed\n", failed);
    return failed == 0 ? 0 : 1;
}
