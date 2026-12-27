// SPDX-License-Identifier: GPL-3.0-or-later
// The store's list (data/catalogue.json): the extensions tried in Crimson Online, each with the one version that was tried
// and what its file has to be. It's part of the browser, so looking through it asks nobody anything. No GTK here
// (test/ext-test.vala).
namespace Online.Ext {

public class Listing : Object {
    public string id;               // its name at addons.mozilla.org
    public string guid;             // and the one its maker gave it, which Mozilla is asked for newer versions by
    public string name;
    public string by;
    public string kind;
    public string about;
    public string fault;            // what's known not to work, "" when it ran without faults
    public string licence;          // "" when it isn't free software; else as its maker states it
    public string version;
    public int64 size;
    public string sha256;
    public string file;             // where it's fetched from
    public string page;             // its page there
    public double rating;           // of 5, by the people there, and how many use it: as of the last tools/catalogue.py
    public int64 users;
    public string paper;            // two colours of its icon
    public string shape;
    public string icon;             // the icon's file in data/icons, "" when it isn't free to pass on

    /// It works, but has known faults: only for developer mode.
    public bool experimental { get { return fault != ""; } }
    public bool free { get { return licence != ""; } }

    /// These bytes are the file that was tried.
    public bool is_this (uint8[] bytes) { return bytes.length == size && Checksum.compute_for_data (ChecksumType.SHA256, bytes) == sha256; }
}

public class Catalogue : Object {
    /// The day the ratings and the numbers of users were asked for.
    public string figures;
    /// Where Mozilla keeps the files.
    public string from;
    public GenericArray<Listing> all = new GenericArray<Listing> ();

    public Catalogue (string json) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json);
        var o = p.get_root ().get_object ();
        string page = o.get_string_member ("page");
        from = o.get_string_member ("from");
        figures = o.get_string_member_with_default ("figures", "");
        foreach (var n in o.get_array_member ("extensions").get_elements ()) {
            var e = n.get_object ();
            var x = new Listing ();
            x.id = e.get_string_member ("id");
            x.guid = e.get_string_member_with_default ("guid", "");
            x.name = e.get_string_member ("name");
            x.by = e.get_string_member ("by");
            x.kind = e.get_string_member ("kind");
            x.about = e.get_string_member ("about");
            x.fault = e.get_string_member_with_default ("fault", "");
            x.licence = e.get_string_member ("licence");
            x.version = e.get_string_member ("version");
            x.size = e.get_int_member ("size");
            x.sha256 = e.get_string_member ("sha256");
            x.file = from + e.get_string_member ("file");
            x.page = page + x.id + "/";
            x.rating = e.get_double_member ("rating");
            x.users = e.get_int_member ("users");
            x.paper = e.get_array_member ("colours").get_string_element (0);
            x.shape = e.get_array_member ("colours").get_string_element (1);
            x.icon = e.get_string_member ("icon");
            all.add (x);
        }
    }

    public Listing? find (string id) {
        for (int i = 0; i < all.length; i++) if (all[i].id == id) return all[i];
        return null;
    }

    /// What the store shows, in its order: free software first, and the experimental ones last, in developer mode only.
    public GenericArray<Listing> shown (bool developer) {
        var list = new GenericArray<Listing> ();
        foreach (bool experimental in developer ? new bool[] { false, true } : new bool[] { false })
            foreach (bool free in new bool[] { true, false })
                for (int i = 0; i < all.length; i++) if (all[i].experimental == experimental && all[i].free == free) list.add (all[i]);
        return list;
    }

    /// May one that came from the store under this name be used without developer mode? One no longer in the list was tried
    /// once too.
    public bool vouched (string? id) {
        if (id == null) return false;
        var l = find (id);
        return l == null || !l.experimental;
    }
}

}
