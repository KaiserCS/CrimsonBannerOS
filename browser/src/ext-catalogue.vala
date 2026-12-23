// SPDX-License-Identifier: GPL-3.0-or-later
// The store's list (data/catalogue.json): the extensions tried in Crimson Online, each with the one version that was tried
// and what its file has to be. It's part of the browser, so looking through it asks nobody anything. No GTK here
// (test/ext-test.vala).
namespace Online.Ext {

public class Listing : Object {
    public string id;               // its name at addons.mozilla.org
    public string name;
    public string by;
    public string kind;
    public string about;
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

    public bool free { get { return licence != ""; } }

    /// These bytes are the file that was tried.
    public bool is_this (uint8[] bytes) { return bytes.length == size && Checksum.compute_for_data (ChecksumType.SHA256, bytes) == sha256; }
}

public class Catalogue : Object {
    /// The day the ratings and the numbers of users were asked for.
    public string figures;
    public GenericArray<Listing> all = new GenericArray<Listing> ();

    public Catalogue (string json) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json);
        var o = p.get_root ().get_object ();
        string from = o.get_string_member ("from"), page = o.get_string_member ("page");
        figures = o.get_string_member_with_default ("figures", "");
        foreach (var n in o.get_array_member ("extensions").get_elements ()) {
            var e = n.get_object ();
            var x = new Listing ();
            x.id = e.get_string_member ("id");
            x.name = e.get_string_member ("name");
            x.by = e.get_string_member ("by");
            x.kind = e.get_string_member ("kind");
            x.about = e.get_string_member ("about");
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

    /// The kinds there are, in the list's order.
    public string[] kinds () {
        string[] k = {};
        for (int i = 0; i < all.length; i++) if (!(all[i].kind in k)) k += all[i].kind;
        return k;
    }
}

}
