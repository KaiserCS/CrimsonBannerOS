// SPDX-License-Identifier: GPL-3.0-or-later
// Saved passwords. With --keyring, against a real keyring: test/keyring.sh starts one of its own, never the person's.
using Online.Passwords;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAIL", what); if (!ok) failed++; }

const string HERE = "https://example.org";

Offer judged (Login[] saved, string user, string password, out string name) {
    var known = new GenericArray<Login> ();
    foreach (var l in saved) known.add (l);
    name = user;
    return offer_for (known, ref name, password);
}

void judging () {
    string name;
    var ana = new Login (HERE, "ana", "one");
    check (judged ({}, "ana", "one", out name) == Offer.SAVE && name == "ana", "a first one is offered");
    check (judged ({ ana }, "ana", "one", out name) == Offer.NONE, "one that's saved isn't");
    check (judged ({ ana }, "ana", "two", out name) == Offer.CHANGE, "a different one is a change");
    check (judged ({ ana }, "bo", "one", out name) == Offer.SAVE && name == "bo", "somebody else's is another");
    check (judged ({ ana }, "", "two", out name) == Offer.CHANGE && name == "ana", "with no name on the page it's the only one's");
    check (judged ({ ana, new Login (HERE, "bo", "two") }, "", "three", out name) == Offer.SAVE && name == "", "or nobody's, when there are several");
    check (judged ({ ana }, "", "one", out name) == Offer.NONE, "and nothing when it's theirs already");
    check (judged ({ new Login (HERE, "ana", null) }, "ana", "two", out name) == Offer.NONE, "a locked one isn't guessed at");
    check (judged ({}, "ana", "", out name) == Offer.NONE, "no password, no offer");
    check (new Login ("https://example.org:8443", "", null).host == "example.org:8443" && new Login ("http://localhost", "", null).host == "http://localhost", "an unusual address is shown whole");
}

async void keeping (Vault v, string which) throws Error {
    yield v.save (HERE, "bo", "two");
    yield v.save (HERE, "ana", "pä ss\"wörd\\");
    yield v.save ("https://www.example.org", "ana", "other");
    yield v.save (HERE, "bo", "three");
    var all = yield v.find (HERE, false);
    check (all.length == 2 && all[0].user == "ana" && all[0].password == "pä ss\"wörd\\" && all[1].password == "three", which + ": a site's own, by name, the newest password of each");
    check ((yield v.find (null, false)).length == 3, which + ": all of them");
    check ((yield v.find ("https://example.org.evil.example", true)).length == 0 && (yield v.find ("http://example.org", true)).length == 0, which + ": another site gets nothing");
    yield v.remove (HERE, "bo");
    check ((yield v.find (HERE, false)).length == 1, which + ": one is removed");
}

async void with_keyring () throws Error {
    var v = new Keyring ();
    yield keeping (v, "the keyring");
    var service = yield Secret.Service.get (Secret.ServiceFlags.LOAD_COLLECTIONS, null);
    GLib.List<GLib.DBusProxy> shut;
    var them = new GLib.List<GLib.DBusProxy> ();
    foreach (var c in service.get_collections ()) if (c.label != "session") them.append (c);
    yield service.lock (them, null, out shut);
    var all = yield v.find (HERE, false);
    check (all.length == 1 && all[0].user == "ana" && all[0].password == null, "the keyring, locked: whose there are, and no password");
}

int main (string[] args) {
    judging ();
    var loop = new MainLoop ();
    if ("--keyring" in args) with_keyring.begin ((o, r) => { try { with_keyring.end (r); } catch (Error e) { check (false, e.message); } loop.quit (); });
    else if ("--no-keyring" in args) {
        var v = new Keyring ();
        v.find.begin (HERE, true, (o, r) => { try { v.find.end (r); check (false, "with no keyring there, it says so"); } catch (Error e) { check (true, "with no keyring there, it says so"); } loop.quit (); });
    } else {
        var v = new Pretend ();
        keeping.begin (v, "the pretend one", (o, r) => { try { keeping.end (r); } catch (Error e) { check (false, e.message); } loop.quit (); });
    }
    loop.run ();
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}
