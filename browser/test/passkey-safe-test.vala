// SPDX-License-Identifier: GPL-3.0-or-later
// Passkeys kept on this computer (src/passkey-safe.vala, src/softkey.c). `--keyring` keeps one in the keyring that's running
// (test/keyring.sh starts one of its own); `--polkit` asks who's there, for trying by hand. Whether the signatures are right is
// for the browser's own test, which checks them as a site would.
using Online.Keys;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAIL", what); if (!ok) failed++; }

Ask asked (string json) throws Error {
    var p = new Json.Parser ();
    p.load_from_data (json);
    return new Ask (p.get_root ().get_object (), "example.org");
}

const string NEW = "{\"op\":\"create\",\"challenge\":\"AAEC\",\"user\":\"AQID\",\"name\":\"ana\",\"algs\":[-7]%s}";

void making () throws Error {
    Held? h;
    var r = Held.make (asked (NEW.printf ("")), true, out h);
    check (r != null && h != null && h.rp == "example.org" && h.user == "AQID" && from_text (h.id).length == 32, "one is made for the site and the account");
    check (r.auth.length == 37 + 16 + 2 + 32 + 77 && r.auth[32] == 0x45 && r.key.length == 91 && r.here && r.kept, "with what a site expects to be told");
    check (Memory.cmp (&r.key[27], &r.auth[97], 32) == 0 && Memory.cmp (&r.key[59], &r.auth[132], 32) == 0, "the same key both ways it's told");
    Held? other;
    Held.make (asked (NEW.printf ("")), false, out other);
    check (other.id != h.id && other.key.compare (h.key) != 0, "no two are alike");
    var hash = new uint8[32];
    var s = h.sign (false, hash);
    check (s != null && s.auth.length == 37 && s.auth[32] == 0x01 && s.user.length == 3 && s.signature[0] == 0x30, "it signs in");
    check (new Held ("example.org", "a", "", "", new Bytes ({ 1, 2, 3 })).sign (true, hash) == null && new Held ("example.org", "a", "", "", null).sign (true, hash) == null, "one that's broken or locked away doesn't");
    var both = asked (NEW.printf (""));
    var here = asked (NEW.printf (",\"where\":\"platform\"")), away = asked (NEW.printf (",\"where\":\"cross-platform\""));
    check (both.here && both.away && here.here && !here.away && !away.here && away.away, "a site can say where a new one may be");
}

async void keeping () throws Error {
    var v = new KeyringSafe ();
    Held? h;
    Held.make (asked (NEW.printf ("")), true, out h);
    yield v.save (h);
    var all = yield v.find ("example.org", false);
    check (all.length == 1 && all[0].id == h.id && all[0].name == "ana" && all[0].key.compare (h.key) == 0, "the keyring keeps it as it was");
    check ((yield v.find ("evil.example", true)).length == 0 && (yield v.find (null, false)).length == 1, "for its own site only");
    yield v.remove (h);
    check ((yield v.find (null, false)).length == 0, "and lets go of it");
}

int main (string[] args) {
    var loop = new MainLoop ();
    if ("--keyring" in args) keeping.begin ((o, r) => { try { keeping.end (r); } catch (Error e) { check (false, e.message); } loop.quit (); });
    else if ("--polkit" in args) {
        var p = new Polkit ();
        p.is_them.begin (new Cancellable (), (o, r) => { print ("can ask: %s, is them: %s\n", p.can.to_string (), p.is_them.end (r).to_string ()); loop.quit (); });
    } else {
        try { making (); } catch (Error e) { check (false, e.message); }
        Idle.add (() => { loop.quit (); return Source.REMOVE; });
    }
    loop.run ();
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}
