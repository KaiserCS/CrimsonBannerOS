// SPDX-License-Identifier: GPL-3.0-or-later
// What a site may ask of a security key, and what it's told back (WebAuthn, https://www.w3.org/TR/webauthn-3/). No window
// here, so the tests can go through it (test/passkey-test.vala).
namespace Online.Keys {

/// Named as the web names them: see `web_name`.
public errordomain Refusal { TYPE, SECURITY, NOT_ALLOWED, NOT_SUPPORTED, CONSTRAINT, INVALID_STATE }

public string web_name (Error e) {
    if (e is Refusal.TYPE) return "TypeError";
    if (e is Refusal.SECURITY) return "SecurityError";
    if (e is Refusal.NOT_SUPPORTED) return "NotSupportedError";
    if (e is Refusal.CONSTRAINT) return "ConstraintError";
    if (e is Refusal.INVALID_STATE) return "InvalidStateError";
    return "NotAllowedError";
}

/// Told to a site for nearly everything, so it can't learn which keys someone has.
public const string NOT_ALLOWED = "The request was not allowed, or took too long.";

// ── the web's base64 ──

public string to_text (uint8[] b) { return Base64.encode (b).replace ("+", "-").replace ("/", "_").replace ("=", ""); }

public uint8[]? from_text (string s) {
    for (int i = 0; i < s.length; i++) if (!s[i].isalnum () && s[i] != '-' && s[i] != '_') return null;
    if (s.length % 4 == 1) return null;
    return Base64.decode (s.replace ("-", "+").replace ("_", "/") + string.nfill ((4 - s.length % 4) % 4, '='));
}

// ── which site ──

/// "https://example.org:8443": the scheme, the name and a port that isn't the usual one. "" for what has none.
public string origin_of (string address, out string host) {
    host = "";
    try {
        var u = Uri.parse (address, UriFlags.NONE);
        var scheme = u.get_scheme ().down ();
        if (scheme != "https" && scheme != "http" || u.get_host () == null || u.get_host () == "") return "";
        host = u.get_host ().down ();
        int port = u.get_port (), usual = scheme == "https" ? 443 : 80;
        return scheme + "://" + (host.contains (":") ? "[" + host + "]" : host) + (port < 0 || port == usual ? "" : ":%d".printf (port));
    } catch (Error e) { return ""; }
}

/// Encrypted, or on this very computer.
public bool may_ask (string origin, string host) {
    return origin.has_prefix ("https://") || origin.has_prefix ("http://") && (host == "localhost" || host.has_suffix (".localhost"));
}

/// Whose keys a page may ask for: its own site's, or those of a wider name it's part of (login.example.org may ask for
/// example.org's), but never those of a name that many share (org, co.uk).
public bool may_ask_for (string host, string rp) {
    if (rp == "" || rp.length > 253 || Hostname.is_ip_address (host)) return false;
    for (int i = 0; i < rp.length; i++) if (!rp[i].islower () && !rp[i].isdigit () && rp[i] != '-' && rp[i] != '.' && rp[i] != '_') return false;
    if (rp == host) return true;
    return rp[0] != '.' && host.has_suffix ("." + rp) && !Soup.tld_domain_is_public_suffix (rp);
}

// ── what's asked ──

public class Ask : Object {
    public bool create;
    public string rp;
    public string rp_name = "";
    public string challenge;
    public uint8[] user = {};
    public string name = "";
    public string display = "";
    public int[] algorithms = {};
    public GenericArray<Bytes> list = new GenericArray<Bytes> ();
    public Wish verify;
    public Wish keep = Wish.NO;
    public uint seconds;
    /// Where the site lets a new one be: on this computer, on a key that can be taken along.
    public bool here = true;
    public bool away = true;

    /// Reads a site's request. `host` is the browser's own word for who's asking.
    public Ask (Json.Object o, string host) throws Refusal {
        create = text (o, "op") == "create";
        if (!create && text (o, "op") != "get") throw new Refusal.TYPE ("Unknown request");
        challenge = text (o, "challenge");
        var bytes = from_text (challenge);
        if (bytes == null || bytes.length == 0) throw new Refusal.TYPE ("The challenge can't be read");
        var named = o.has_member ("rp") && !o.get_null_member ("rp") ? text (o, "rp") : host;
        rp = Hostname.to_ascii (named) ?? "";
        rp = rp.down ();
        if (!may_ask_for (host, rp)) throw new Refusal.SECURITY ("This site can't ask for the keys of “%s”", shown (named));
        verify = wish (text (o, "verify"), Wish.IF_CAN);
        int64 ms = o.get_int_member_with_default ("timeout", 0);
        seconds = ms <= 0 ? 300 : (uint) (ms / 1000).clamp (60, 600);
        foreach (var t in texts (o, "list")) {
            var id = from_text (t);
            if (id != null && id.length > 0 && id.length <= 1023) list.add (new Bytes (id));
        }
        // a list with nothing usable on it isn't the same as none
        if (!create && list.length == 0 && o.get_boolean_member_with_default ("listed", false)) throw new Refusal.NOT_ALLOWED (NOT_ALLOWED);
        if (!create) return;
        user = from_text (text (o, "user")) ?? new uint8[0];
        if (user.length < 1 || user.length > 64) throw new Refusal.TYPE ("The user's id must be 1 to 64 bytes");
        rp_name = cut (text (o, "rpName"));
        name = cut (text (o, "name"));
        display = cut (text (o, "display"));
        int[] kinds = {};
        if (o.has_member ("algs") && o.get_member ("algs").get_node_type () == Json.NodeType.ARRAY)
            o.get_array_member ("algs").foreach_element ((a, i, n) => { if (n.get_value_type () == typeof (int64) && kinds.length < 32) kinds += (int) n.get_int (); });
        algorithms = kinds;
        // (the ones made here are of the first kind, which every site takes)
        if (!(-7 in algorithms) && !(-8 in algorithms)) throw new Refusal.NOT_SUPPORTED ("None of the site's kinds of signature can be made");
        keep = wish (text (o, "keep"), Wish.NO);
        var where = text (o, "where");
        here = where != "cross-platform";
        away = where != "platform";
    }

    private static string text (Json.Object o, string name) {
        if (!o.has_member (name) || o.get_member (name).get_value_type () != typeof (string)) return "";
        return o.get_string_member (name);
    }

    private static string[] texts (Json.Object o, string name) {
        string[] all = {};
        if (o.has_member (name) && o.get_member (name).get_node_type () == Json.NodeType.ARRAY)
            o.get_array_member (name).foreach_element ((a, i, n) => { if (n.get_value_type () == typeof (string) && all.length < 256) all += n.get_string (); });
        return all;
    }

    private static Wish wish (string s, Wish otherwise) {
        return s == "required" ? Wish.MUST : s == "preferred" ? Wish.IF_CAN : s == "discouraged" ? Wish.NO : otherwise;
    }

    /// Keys take 64 bytes of a name.
    private static string cut (string s) {
        if (s.length <= 64) return s;
        int end = 64;
        while (end > 0 && ((uint8) s[end] & 0xC0) == 0x80) end--;
        return s.substring (0, end);
    }

    /// What the site is sent back to compare, and the key signs.
    public string client_data (string origin) {
        return "{\"type\":\"webauthn.%s\",\"challenge\":\"%s\",\"origin\":\"%s\",\"crossOrigin\":false}".printf (create ? "create" : "get", challenge, origin);
    }
}

/// A site's words where the person will read them: on one line, short, and without characters that reorder the rest.
public string shown (string s) {
    var b = new StringBuilder ();
    unichar c;
    int n = 0;
    for (int i = 0; s.get_next_char (ref i, out c);) {
        var t = c.type ();
        if (t == UnicodeType.CONTROL || t == UnicodeType.FORMAT || t == UnicodeType.LINE_SEPARATOR || t == UnicodeType.PARAGRAPH_SEPARATOR) continue;
        if (++n > 48) { b.append ("…"); break; }
        b.append_unichar (c);
    }
    return b.str.strip ();
}

// ── what's told ──

/// The new key wrapped as sites expect it, with nobody vouching for it: who made the key isn't the site's business.
public uint8[] attestation (uint8[] auth) {
    var b = new ByteArray ();
    b.append ({ 0xa3, 0x63, 'f', 'm', 't', 0x64, 'n', 'o', 'n', 'e', 0x67, 'a', 't', 't', 'S', 't', 'm', 't', 0xa0, 0x68, 'a', 'u', 't', 'h', 'D', 'a', 't', 'a' });
    if (auth.length < 256) b.append ({ 0x58, (uint8) auth.length });
    else b.append ({ 0x59, (uint8) (auth.length >> 8), (uint8) auth.length });
    b.append (auth);
    return b.data;
}

public string told (string[] names, string[] values, int algorithm = 0, bool kept = false, bool here = false) {
    var o = new Json.Object ();
    for (int i = 0; i < names.length; i++) o.set_string_member (names[i], values[i]);
    if (algorithm != 0) { o.set_int_member ("alg", algorithm); o.set_boolean_member ("kept", kept); }
    if (here) o.set_boolean_member ("here", true);
    var n = new Json.Node (Json.NodeType.OBJECT);
    n.set_object (o);
    return Json.to_string (n, false);
}

public string refusal (Error e) { return told ({ "error", "words" }, { web_name (e), (e is Refusal) ? e.message : NOT_ALLOWED }); }

}
