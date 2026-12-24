// SPDX-License-Identifier: GPL-3.0-or-later
// Addresses for forms (src/form-model.vala), without the browser.
using Online.Forms;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failed++; }

Json.Object parsed (string text) throws Error {
    var p = new Json.Parser ();
    p.load_from_data (text);
    return p.steal_root ().dup_object ();
}

int main () {
    try {
        var file = Path.build_filename (DirUtils.make_tmp ("addresses-XXXXXX"), "deep", "a.json");
        var b = new AddressBook (file);
        var a = Address.typed (parsed ("{\"name\":\"Ana María Ruiz\",\"address-line1\":\" 12 Long Street\",\"address-line2\":\"Flat 3\",\"address-level2\":\"Albany\",\"address-level1\":\"New York\",\"postal-code\":\"12207\",\"country-name\":\"United States\",\"tel\":\"+1 518 555 0100\",\"email\":7}"));
        check (a["given"] == "Ana María" && a["family"] == "Ruiz" && a["street"] == "12 Long Street\nFlat 3" && a["email"] == "" && a.whole, "what was typed is taken apart");
        check (a.title () == "Ana María Ruiz" && a.line () == "12 Long Street, Flat 3, Albany, 12207", "and named");
        check (!Address.typed (parsed ("{\"name\":\"Ana\",\"email\":\"a@b.c\"}")).whole, "a name and an email alone aren't an address");
        b.save (a);
        Posix.Stat st;
        Posix.stat (file, out st);
        check ((st.st_mode & 0777) == 0600, "only their owner can read them");
        var again = new AddressBook (file);
        check (again.all.length == 1 && again.all[0]["street"] == a["street"] && again.all[0]["phone"] == "+1 518 555 0100", "they're there the next time");
        var same = new Address ();
        same["given"] = "ana maria"; same["family"] = "RUIZ"; same["street"] = "12, Long street Flat 3";
        check (again.has (a) && !again.has (new Address ()), "one that's saved is known");
        same["given"] = "Ana María";
        check (again.has (same), "however it's written");
        var o = parsed (a.to_page ());
        check (o.get_string_member ("name") == "Ana María Ruiz" && o.get_string_member ("address-line2") == "Flat 3" && o.get_string_member ("also") == "NY"
            && o.get_string_member ("tel-national") == "518 555 0100" && !o.has_member ("email"), "each box gets its part, and an empty one nothing");
        a["region"] = "on"; a["phone"] = "+4930123456"; a["street"] = "1\n2\n3\n4";
        o = parsed (a.to_page ());
        check (o.get_string_member ("also") == "Ontario" && !o.has_member ("tel-national") && o.get_string_member ("address-line3") == "3, 4", "a number whose country's part can't be told isn't guessed at");
        check (words_for ({ "email", "given-name", "family-name", "address-line1", "address-line2", "x" }) == "name, street, email", "the list says what goes in");
        a["city"] = string.nfill (9000, 'x');
        a["given"] = "A\nB";
        check (a["city"].length == 300 && a["given"] == "A B", "nothing is endless, or on more lines than it has");
        again.remove (again.all[0]);
        check (new AddressBook (file).all.length == 0, "one can be removed");
        FileUtils.set_contents (file, "{\"Format\": 2, \"Addresses\": \"new\"}");
        var odd = new AddressBook (file);
        bool refused = false;
        try { odd.save (a); } catch (Error e) { refused = true; }
        string left;
        FileUtils.get_contents (file, out left);
        check (refused && odd.all.length == 0 && "new" in left, "a file from a later version is left as it is");
    } catch (Error e) { check (false, e.message); }
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}
