// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/messenger/keys and cards", () => {
        var ana = Identity.create ("Ana");
        var back = Identity.from_json (ana.to_json ());
        yes (back != null && same_bytes (back.sign_public, ana.sign_public) && same_bytes (back.box_public, ana.box_public), "the keys kept");
        var holders = new GenericArray<Holder> ();
        var card = Card.make (ana, "200:1234::1", 7730, holders);
        yes (card.valid (), "a card it signed holds");
        var code = card.code ();
        yes (code.has_prefix ("CB1:") && !code.contains ("+") && !code.contains ("/") && !code.contains ("="), "an invite code safe to paste");
        var again = Card.from_code ("  " + code.substring (0, 20) + "\n" + code.substring (20) + " ");
        yes (again != null && again.name == "Ana" && again.sign == card.sign && again.addr == "200:1234::1", "read back, pasted with line breaks");
        card.name = "Mallory";
        yes (!card.valid (), "a changed card doesn't hold");
        yes (Card.from_code ("CB1:" + b64url ("{\"name\":\"x\"}".data)) == null, "an unsigned one isn't a card");
        yes (Card.from_code ("hello") == null, "nor is any text");
        var lan = Card.make (ana, "192.168.1.5", 7730, holders);
        yes (!lan.valid (), "only addresses on the Crimson Banner network");
        eq (key_words (ana.sign_b64).length.to_string (), "19", "words to compare in person");
    });

    Test.add_func ("/messenger/sealing", () => {
        var ana = Identity.create ("Ana");
        var ben = Identity.create ("Ben");
        var eve = Identity.create ("Eve");
        var none = new GenericArray<Holder> ();
        var ben_card = Card.make (ben, "200:1::2", 7730, none);
        var e = seal (ana, ben_card, "id-0001-test", "Meeting at seven, comrade.", 1764000000, Card.make (ana, "200:1::1", 7730, none).code ());
        yes (!e.box.contains ("Meeting"), "sealed");
        var l = open_envelope (ben, e);
        yes (l != null && l.text == "Meeting at seven, comrade." && l.from == ana.sign_b64 && l.time == 1764000000, "opened by its reader");
        yes (l.card != null && Card.from_code (l.card) != null, "with its writer's card");
        yes (open_envelope (eve, e) == null, "not by anyone else");
        e.to = eve.sign_b64;
        yes (open_envelope (eve, e) == null, "not even readdressed");
        e.to = ben.sign_b64;
        var wrong_nonce = Envelope.from_object (json_object (json_text (e.to_node ())));
        var nonce = unb64 (e.nonce);
        nonce[0] ^= 1;
        wrong_nonce.nonce = b64 (nonce);
        yes (open_envelope (ben, wrong_nonce) == null, "a changed nonce cannot authenticate");
        var invalid_peer = Envelope.from_object (json_object (json_text (e.to_node ())));
        invalid_peer.eph = b64 (new uint8[32]);
        yes (open_envelope (ben, invalid_peer) == null, "reject an all-zero shared secret");
        var raw = unb64 (e.box);
        raw[3] ^= 1;
        var e2 = Envelope.from_object (json_object (json_text (e.to_node ())));
        e2.box = b64 (raw);
        yes (open_envelope (ben, e2) == null, "a changed one doesn't open");
        var e3 = Envelope.from_object (json_object (json_text (e.to_node ())));
        e3.id = "id-0002-test";
        yes (open_envelope (ben, e3) == null, "nor one given another id");
        yes (Envelope.from_object (json_object ("{\"id\":\"x\"}")) == null, "an envelope needs everything");
        yes (verify_text (ana.sign_public, fetch_text (ana.sign_b64, ben.sign_b64, 5), sign_text (ana.sign_public, ana.sign_secret, fetch_text (ana.sign_b64, ben.sign_b64, 5))), "collecting is signed");
        yes (!verify_text (ana.sign_public, fetch_text (ana.sign_b64, ben.sign_b64, 6), sign_text (ana.sign_public, ana.sign_secret, fetch_text (ana.sign_b64, ben.sign_b64, 5))), "for one time only");
    });

    Test.add_func ("/messenger/store", () => {
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("messenger-XXXXXX"); } catch (Error e) { error (e.message); }
        var s = new MessengerStore (tmp);
        s.me = Identity.create ("Ana");
        s.save_identity ();
        var ben = Identity.create ("Ben");
        var none = new GenericArray<Holder> ();
        var k = s.add_card (Card.make (ben, "200:1::2", 7730, none), "invite");
        k.lines.add (new ChatLine () { id = "a1b2c3d4", mine = true, time = 10, text = "hello", state = "waiting" });
        s.save_lines (k);
        Posix.Stat permissions;
        yes (Posix.stat (tmp, out permissions) == 0 && (permissions.st_mode & 0777) == 0700, "private Messenger folder");
        foreach (var name in new string[] { "identity.json", "chat-" + key_id (k.sign) + ".json" })
            yes (Posix.stat (Path.build_filename (tmp, name), out permissions) == 0 &&
                 (permissions.st_mode & 0777) == 0600, "private " + name);
        ben.name = "Ben S.";
        ben.card_time += 5;
        s.add_card (Card.make (ben, "200:1::3", 7731, none), null);
        eq (s.contacts.length.to_string () + s.contacts[0].card.name + s.contacts[0].card.addr, "1Ben S.200:1::3", "a newer card replaces the old one");
        var eve = Identity.create ("Eve");
        var e = seal (eve, Card.make (ben, "200:1::2", 7730, none), "held-0001", "x", 1);
        yes (s.hold (e, 100) == null && s.held_for (ben.sign_b64).length == 1, "held for a contact");
        var stranger = seal (eve, Card.make (eve, "200:1::9", 7730, none), "held-0002", "x", 1);
        yes (s.hold (stranger, 100) != null, "not for strangers");
        s.me.hold_for_contacts = false;
        yes (s.hold (seal (eve, Card.make (ben, "200:1::2", 7730, none), "held-0003", "x", 1), 100) != null, "not when holding is off");
        s.me.hold_for_contacts = true;
        var again = new MessengerStore (tmp);
        again.load ();
        yes (again.me != null && again.me.sign_b64 == s.me.sign_b64, "who I am, kept");
        eq (again.contacts.length.to_string () + again.contacts[0].lines[0].text + again.contacts[0].lines[0].state, "1hellowaiting", "contacts and conversations kept");
        eq (again.held.length.to_string (), "1", "held messages kept");
        again.release (ben.sign_b64, { "held-0001" });
        eq (again.held.length.to_string (), "0", "released once collected");
        s.expire_held (100 + HOLD_DAYS * 86400 + 1);
        eq (s.held.length.to_string (), "0", "let go after a month");
        s.me.my_holders = { ben.sign_b64 };
        var hs = s.my_holders ();
        eq (hs.length.to_string () + hs[0].addr, "1200:1::3", "my holders, where they are now");
        Posix.system ("chmod -R u+w '%s'; rm -rf '%s'".printf (tmp, tmp));
    });

    Test.add_func ("/messenger/network and directory", () => {
        yes (network_address ("200:abcd::1") && network_address ("301:1::5") && !network_address ("fe80::1") && !network_address ("10.0.0.1") && !network_address ("nonsense"), "the network's addresses");
        eq (own_network_address ("0200abcd00000000000000000000000102 05 07 00 80 ygg0\n"), null, "malformed lines skipped");
        eq (own_network_address ("fe800000000000000000000000000001 02 40 20 80 eth0\n0200abcd000000000000000000000001 05 07 00 80 ygg0\n"), "200:abcd::1", "this computer's address");
        eq (own_network_address ("fe800000000000000000000000000001 02 40 20 80 eth0\n"), null, "none without Yggdrasil");
        var ana = Identity.create ("Ana");
        var code = Card.make (ana, "200:1::1", 7730, new GenericArray<Holder> ()).code ();
        var d = Directory.parse ("{\"kind\":\"crimson-directory\",\"issued\":1764000000,\"title\":\"Members\",\"members\":[{\"code\":\"" + code + "\",\"group\":\"Digital Infrastructure\"},{\"code\":\"CB1:bad\"}]}");
        yes (d != null && d.issued == 1764000000 && d.members.length == 1 && d.members[0].group == "Digital Infrastructure", "the directory's members, each card checked");
        var s = new MessengerStore ("/nonexistent/messenger");
        yes (s.may_have_directory (d, new InetAddress.from_string ("0200:0001:0::1")), "a member gets the directory, however the address is written");
        yes (!s.may_have_directory (d, new InetAddress.from_string ("200:1::2")), "a computer it doesn't list gets nothing");
        var ben = Identity.create ("Ben");
        s.contacts.add (new Contact () { card = Card.make (ben, "200:1::3", 7730, new GenericArray<Holder> ()) });
        yes (!s.may_have_directory (d, new InetAddress.from_string ("200:1::3")), "nor a contact who isn't a member");
        ana.card_time += 5;
        s.contacts.add (new Contact () { card = Card.make (ana, "200:1::4", 7730, new GenericArray<Holder> ()) });
        yes (s.may_have_directory (d, new InetAddress.from_string ("200:1::4")), "a member whose address changed still does");
        ana.card_time -= 10;
        s.contacts[1].card = Card.make (ana, "200:1::5", 7730, new GenericArray<Holder> ());
        yes (!s.may_have_directory (d, new InetAddress.from_string ("200:1::5")), "but not at an address older than the directory's");
        yes (Directory.parse ("{\"kind\":\"other\",\"issued\":1}") == null, "only a directory");
        var f = frame ("{\"t\":\"hello\",\"card\":\"x\"}");
        yes (f != null && jtext (f, "t") == "hello", "a frame");
        yes (frame ("{\"card\":1}") == null && frame ("[]") == null, "not a frame");
        eq (frame_text ("dir?"), "{\"t\":\"dir?\"}\n", "a frame written");
    });

    return Test.run ();
}
