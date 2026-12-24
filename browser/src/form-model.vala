// SPDX-License-Identifier: GPL-3.0-or-later
// Names and addresses to fill forms with, in a file on this computer that only the person can read. No window and no WebKit here.
namespace Online.Forms {

/// What's kept of one, in the order it's shown.
public const string[] FIELDS = { "given", "family", "organization", "street", "city", "region", "postal", "country", "phone", "email" };
public const string[] LABELS = { "First name", "Last name", "Organisation", "Street address", "City", "State, province or county", "Postal code", "Country", "Phone", "Email" };

public class Address : Object {
    private HashTable<string, string> all = new HashTable<string, string> (str_hash, str_equal);
    public new unowned string get (string field) { return all.contains (field) ? all[field] : ""; }
    public new void set (string field, string text) {
        // one line each, but for the street
        string[] kept = {};
        foreach (var l in text.make_valid ().replace ("\r", "\n").split ("\n")) if (l.strip () != "") kept += l.strip ();
        var s = string.joinv (field == "street" ? "\n" : " ", kept);
        if (s.char_count () > 300) s = s.substring (0, s.index_of_nth_char (300));
        if (s == "") all.remove (field); else all[field] = s;
    }
    public bool empty { get { return all.size () == 0; } }
    public string name { owned get { return (this["given"] + " " + this["family"]).strip (); } }

    /// What it's called in a list.
    public string title () {
        foreach (var s in new string[] { name, this["organization"], line (), this["email"], this["phone"] }) if (s != "") return s;
        return "No name";
    }
    /// The address in a line.
    public string line () {
        string[] some = {};
        foreach (unowned string f in new string[] { "street", "city", "postal" }) if (this[f] != "") some += this[f].replace ("\n", ", ");
        return string.joinv (", ", some);
    }
    /// The same person at the same place, however it's written.
    public string sameness () {
        var s = new StringBuilder ();
        var t = (name + "|" + this["street"]).normalize (-1, NormalizeMode.ALL).casefold ();
        unichar c;
        for (int i = 0; t.get_next_char (ref i, out c);) if (c.isalnum () || c == '|') s.append_unichar (c);
        return s.str;
    }

    // ── to and from a page, whose boxes go by the names in HTML's autocomplete ──

    /// What each box gets.
    public string to_page () {
        var o = new Json.Object ();
        var lines = this["street"].split ("\n");
        put (o, "name", name);
        put (o, "given-name", this["given"]);
        put (o, "family-name", this["family"]);
        put (o, "organization", this["organization"]);
        put (o, "street-address", this["street"]);
        for (int i = 0; i < int.min (lines.length, 3); i++) put (o, "address-line%d".printf (i + 1), i < 2 ? lines[i] : string.joinv (", ", lines[2:lines.length]));
        put (o, "address-level2", this["city"]);
        put (o, "address-level1", this["region"]);
        put (o, "also", other_name (this["region"]));
        put (o, "postal-code", this["postal"]);
        put (o, "country-name", this["country"]);
        put (o, "tel", this["phone"]);
        put (o, "tel-national", at_home (this["phone"]));
        put (o, "email", this["email"]);
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        return Json.to_string (n, false);
    }
    private static void put (Json.Object o, string name, string text) { if (text != "") o.set_string_member (name, text); }

    /// Without the country's number, for a box that has it beside it. "" when it can't be told where that ends.
    private static string at_home (string phone) {
        if (!phone.has_prefix ("+") && !phone.has_prefix ("00")) return phone;
        if (phone.has_prefix ("+1")) return phone.substring (2).strip ();
        int gap = phone.index_of_char (' ');
        return gap > 0 && gap <= 5 ? phone.substring (gap + 1).strip () : "";
    }

    /// What was typed into a page's boxes.
    public static Address typed (Json.Object o) {
        var a = new Address ();
        a["given"] = text (o, "given-name");
        a["family"] = text (o, "family-name");
        if (a.empty) {
            var whole = text (o, "name").strip ();
            int gap = whole.last_index_of_char (' ');
            a["given"] = gap > 0 ? whole.substring (0, gap) : whole;
            if (gap > 0) a["family"] = whole.substring (gap + 1);
        }
        a["organization"] = text (o, "organization");
        a["street"] = text (o, "street-address") != "" ? text (o, "street-address")
            : text (o, "address-line1") + "\n" + text (o, "address-line2") + "\n" + text (o, "address-line3");
        a["city"] = text (o, "address-level2");
        a["region"] = text (o, "address-level1");
        a["postal"] = text (o, "postal-code");
        a["country"] = text (o, "country-name");
        a["phone"] = text (o, "tel") != "" ? text (o, "tel") : text (o, "tel-national");
        a["email"] = text (o, "email");
        return a;
    }
    /// Enough of one to be worth keeping.
    public bool whole { get { return name != "" && this["street"] != "" && (this["city"] != "" || this["postal"] != ""); } }

    internal static string text (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }
}

/// "name, street, city": what those boxes are for.
public string words_for (string[] boxes) {
    string[] order = { "name", "organisation", "street", "city", "region", "postal code", "country", "phone", "email" }, some = {};
    foreach (unowned string word in order) foreach (unowned string b in boxes) if (word_for (b) == word) { some += word; break; }
    return string.joinv (", ", some);
}
private string word_for (string box) {
    switch (box) {
    case "name": case "given-name": case "family-name": return "name";
    case "organization": return "organisation";
    case "street-address": case "address-line1": case "address-line2": case "address-line3": return "street";
    case "address-level2": return "city";
    case "address-level1": return "region";
    case "postal-code": return "postal code";
    case "country": case "country-name": return "country";
    case "tel": case "tel-national": return "phone";
    case "email": return "email";
    }
    return "";
}

// A list of states can go by the letters or by the name.
private const string STATES = "AL Alabama|AK Alaska|AZ Arizona|AR Arkansas|CA California|CO Colorado|CT Connecticut|DE Delaware|DC District of Columbia|FL Florida|GA Georgia|HI Hawaii|ID Idaho|IL Illinois|IN Indiana|IA Iowa|KS Kansas|KY Kentucky|LA Louisiana|ME Maine|MD Maryland|MA Massachusetts|MI Michigan|MN Minnesota|MS Mississippi|MO Missouri|MT Montana|NE Nebraska|NV Nevada|NH New Hampshire|NJ New Jersey|NM New Mexico|NY New York|NC North Carolina|ND North Dakota|OH Ohio|OK Oklahoma|OR Oregon|PA Pennsylvania|PR Puerto Rico|RI Rhode Island|SC South Carolina|SD South Dakota|TN Tennessee|TX Texas|UT Utah|VT Vermont|VA Virginia|WA Washington|WV West Virginia|WI Wisconsin|WY Wyoming|"
    + "AB Alberta|BC British Columbia|MB Manitoba|NB New Brunswick|NL Newfoundland and Labrador|NS Nova Scotia|NT Northwest Territories|NU Nunavut|ON Ontario|PE Prince Edward Island|QC Quebec|SK Saskatchewan|YT Yukon";
private string other_name (string region) {
    var r = region.casefold ();
    foreach (var s in STATES.split ("|")) {
        if (s.substring (0, 2).casefold () == r) return s.substring (3);
        if (s.substring (3).casefold () == r) return s.substring (0, 2);
    }
    return "";
}

/// {"Format": 1, "Addresses": [{"given": …}…]}
public class AddressBook : Object {
    public string file { get; construct; }
    public GenericArray<Address> all = new GenericArray<Address> ();
    private bool unread;                // there's a file, and it isn't one this can read: it's never written over
    public AddressBook (string file) { Object (file: file); }

    construct {
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT || root.get_object ().get_int_member_with_default ("Format", 0) != 1) unread = true;
            else {
                var list = root.get_object ().get_member ("Addresses");
                if (list != null && list.get_node_type () == Json.NodeType.ARRAY) foreach (var n in list.get_array ().get_elements ()) {
                    if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                    var a = new Address ();
                    foreach (unowned string f in FIELDS) a[f] = Address.text (n.get_object (), f);
                    if (!a.empty) all.add (a);
                }
            }
        } catch (Error e) { unread = FileUtils.test (file, FileTest.EXISTS); }
    }

    public bool has (Address one) {
        var s = one.sameness ();
        foreach (var a in all) if (a.sameness () == s) return true;
        return false;
    }

    /// Adds it, or keeps what was changed in it.
    public void save (Address one) throws Error {
        bool there = all.find (one);
        if (!there) all.add (one);
        try { write (); } catch (Error e) { if (!there) all.remove (one); throw e; }
    }

    public void remove (Address one) throws Error {
        uint at;
        if (!all.find (one, out at)) return;
        all.remove_index (at);
        try { write (); } catch (Error e) { all.insert ((int) at, one); throw e; }
    }

    private void write () throws Error {
        if (unread) throw new IOError.INVALID_DATA ("%s can't be read, so it was left as it is.".printf (file));
        var list = new Json.Array ();
        foreach (var a in all) {
            var o = new Json.Object ();
            foreach (unowned string f in FIELDS) if (a[f] != "") o.set_string_member (f, a[f]);
            list.add_object_element (o);
        }
        var root = new Json.Object ();
        root.set_int_member ("Format", 1);
        root.set_array_member ("Addresses", list);
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (root);
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents_full (file, Json.to_string (n, false), -1, FileSetContentsFlags.CONSISTENT | FileSetContentsFlags.DURABLE, 0600);
        FileUtils.chmod (file, 0600);
    }
}

}
