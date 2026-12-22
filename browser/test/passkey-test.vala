// SPDX-License-Identifier: GPL-3.0-or-later
// What a site may ask of a security key (src/passkey-model.vala): whose keys, from where, and what's read of the request.
using Online.Keys;

private static bool rp (string host, string id) { return may_ask_for (host, id); }

private static Ask? asked (string json, string host = "login.example.org") throws Error {
    var p = new Json.Parser ();
    p.load_from_data (json);
    return new Ask (p.get_root ().get_object (), host);
}

private static string refused (string json, string host = "login.example.org") {
    try { asked (json, host); return ""; } catch (Error e) { return web_name (e); }
}

private static void sites () {
    assert_true (rp ("example.org", "example.org"));
    assert_true (rp ("login.example.org", "example.org"));
    assert_true (rp ("a.b.example.co.uk", "example.co.uk"));
    assert_true (rp ("localhost", "localhost"));
    // someone else's, and names that many share
    foreach (var s in new string[] { "evil.org", "ample.org", "org", "g", "", ".", ".example.org", ".org", "login.example.org.", "www.login.example.org", "EXAMPLE.org", "example.org/", "example.org:443", "exa mple.org" })
        assert_false (rp ("login.example.org", s));
    assert_false (rp ("example.co.uk", "co.uk"));
    assert_false (rp ("someone.github.io", "github.io"));
    assert_false (rp ("notexample.org", "example.org"));
    assert_false (rp ("example.org.", "example.org"));
    assert_false (rp ("127.0.0.1", "127.0.0.1"));
    assert_false (rp ("127.0.0.1", "0.0.1"));
    assert_false (rp ("::1", "::1"));
}

private static void origins () {
    string h;
    assert_cmpstr (origin_of ("https://Example.org:443/a?b#c", out h), CompareOperator.EQ, "https://example.org");
    assert_cmpstr (h, CompareOperator.EQ, "example.org");
    assert_cmpstr (origin_of ("https://example.org:8443/", out h), CompareOperator.EQ, "https://example.org:8443");
    assert_cmpstr (origin_of ("https://bank.org@evil.org/", out h), CompareOperator.EQ, "https://evil.org");
    assert_cmpstr (origin_of ("http://[::1]:80/", out h), CompareOperator.EQ, "http://[::1]");
    foreach (var s in new string[] { "", "about:blank", "file:///etc/passwd", "data:text/html,x", "blob:https://example.org/1", "crimson-extension://x/", "nonsense" })
        assert_cmpstr (origin_of (s, out h), CompareOperator.EQ, "");
    assert_true (may_ask ("https://example.org", "example.org"));
    assert_true (may_ask ("http://localhost:8080", "localhost"));
    assert_false (may_ask ("http://example.org", "example.org"));
    assert_false (may_ask ("http://localhost.evil.org", "localhost.evil.org"));
    assert_false (may_ask ("", ""));
}

private const string NEW = """{"op":"create","challenge":"AAEC","rp":%s,"rpName":"Site","user":"dQ","name":"%s","display":"d","algs":[-257,-7],"list":[],"verify":"%s","keep":"preferred","timeout":%s}""";

private static void asks () {
    try {
        var a = asked (NEW.printf ("null", "ana", "odd", "0"));
        assert_true (a.create && a.rp == "login.example.org" && a.verify == Wish.IF_CAN && a.keep == Wish.IF_CAN && a.seconds == 300);
        assert_true (a.algorithms.length == 2 && a.algorithms[1] == -7 && a.user.length == 1);
        assert_cmpstr (a.client_data ("https://login.example.org"), CompareOperator.EQ,
            "{\"type\":\"webauthn.create\",\"challenge\":\"AAEC\",\"origin\":\"https://login.example.org\",\"crossOrigin\":false}");
        assert_true (asked (NEW.printf ("\"Example.ORG\"", "ana", "required", "1")).seconds == 60);
        // a long name is cut between letters: 33 of these are 66 bytes
        var cut = asked (NEW.printf ("null", string.nfill (1, 'x') + "é".concat ("éééééééééééééééééééééééééééééééé"), "", "99999999"));
        assert_true (cut.name.validate () && cut.name.length == 63 && cut.seconds == 600);
        var g = asked ("{\"op\":\"get\",\"challenge\":\"AAEC\",\"rp\":\"example.org\",\"listed\":true,\"list\":[\"AAEC\",\"!!\",7,\"\"]}");
        assert_true (!g.create && g.list.length == 1 && g.rp == "example.org");
    } catch (Error e) { error ("%s", e.message); }
    assert_cmpstr (refused (NEW.printf ("\"org\"", "a", "", "0")), CompareOperator.EQ, "SecurityError");
    assert_cmpstr (refused (NEW.printf ("\"bank.org\"", "a", "", "0")), CompareOperator.EQ, "SecurityError");
    assert_cmpstr (refused (NEW.printf ("\"\"", "a", "", "0")), CompareOperator.EQ, "SecurityError");
    assert_cmpstr (refused (NEW.printf ("null", "a", "", "0").replace ("-7", "-35")), CompareOperator.EQ, "NotSupportedError");
    assert_cmpstr (refused (NEW.printf ("null", "a", "", "0").replace ("\"dQ\"", "\"\"")), CompareOperator.EQ, "TypeError");
    // a challenge goes into signed text as it is, so it can't be anything but the web's base64
    foreach (var c in new string[] { "", "A", "AA==", "AA\\\"", "AA\\n" })
        assert_cmpstr (refused ("{\"op\":\"get\",\"challenge\":\"" + c + "\"}"), CompareOperator.EQ, "TypeError");
    // a list with nothing usable isn't "any key will do"
    assert_cmpstr (refused ("{\"op\":\"get\",\"challenge\":\"AAEC\",\"listed\":true,\"list\":[\"!!\"]}"), CompareOperator.EQ, "NotAllowedError");
    foreach (var j in new string[] { "{}", "{\"op\":7}", "{\"op\":\"get\",\"challenge\":[]}", "{\"op\":\"get\",\"challenge\":\"AAEC\",\"rp\":{}}" })
        assert_true (refused (j) != "");
}

private static void words () {
    assert_cmpstr (shown ("a\u202egro.knab\n\u200b b"), CompareOperator.EQ, "agro.knab b");
    assert_true (shown (string.nfill (500, 'x')).char_count () == 49);
    uint8[] b = { 0, 255, 254, 62, 63 };
    assert_true (Memory.cmp (from_text (to_text (b)), b, 5) == 0 && !to_text (b).contains ("="));
    var small = attestation (new uint8[164]), large = attestation (new uint8[300]);
    assert_true (small.length == 28 + 2 + 164 && small[28] == 0x58 && small[29] == 164);
    assert_true (large.length == 28 + 3 + 300 && large[28] == 0x59 && large[29] == 1 && large[30] == 44);
}

public static int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/passkeys/sites", sites);
    Test.add_func ("/passkeys/origins", origins);
    Test.add_func ("/passkeys/asks", asks);
    Test.add_func ("/passkeys/words", words);
    return Test.run ();
}
