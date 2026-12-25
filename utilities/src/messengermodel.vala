// SPDX-License-Identifier: GPL-3.0-or-later
// Messenger's model: Crimson Banner's own private network, computer to computer over Yggdrasil (an encrypted IPv6
// mesh; ours is closed by its group password, see packaging/network). No server and no account: each person has a
// pair of keys made on their computer, and their card (name, keys, address, the contacts who hold their messages
// while they're away), signed, is what they share as an invite code or through the committee's signed directory.
//
// Every message is sealed for its reader alone (X25519 to agree a key, ChaCha20-Poly1305, GNU Nettle) and signed by
// its writer (Ed25519), so the contacts that hold it for someone offline can neither read nor change it.
//
// Here: the keys, cards and invite codes, sealing and opening, the protocol's frames, and what's kept on disk
// (contacts, conversations, the outbox, messages held for others, the directory).
namespace Utility {

public const string CARD_PREFIX = "CB1:";
public const int MSG_PORT_BASE = 7730;
public const int MAX_FRAME = 262144;            // one line of the protocol
public const int MAX_TEXT = 16000;              // characters in one message
public const int HOLD_DAYS = 30;                // how long a held message waits
public const int HOLD_PER_CONTACT = 500;        // and how many, for each contact

// ── bytes ──

public string b64 (uint8[] data) { return Base64.encode (data); }

public uint8[]? unb64 (string? text, int want = -1) {
    if (text == null || text == "") return null;
    var t = text.replace ("-", "+").replace ("_", "/");
    while (t.length % 4 != 0) t += "=";
    uint8[] d;
    // Base64.decode is lenient: check the alphabet first
    for (int i = 0; i < t.length; i++) {
        var c = t[i];
        if (!(c.isalnum () || c == '+' || c == '/' || c == '=')) return null;
    }
    d = Base64.decode (t);
    if (want >= 0 && d.length != want) return null;
    return d;
}

public string b64url (uint8[] data) { return Base64.encode (data).replace ("+", "-").replace ("/", "_").replace ("=", ""); }

public uint8[] random_bytes (int n) {
    var buf = new uint8[n];
    var f = FileStream.open ("/dev/urandom", "rb");
    if (f == null || f.read (buf) != n) error ("messenger: no random numbers (/dev/urandom)");
    return buf;
}

private uint8[] concat (uint8[] a, uint8[] b) {
    var r = new uint8[a.length + b.length];
    Memory.copy (r, a, a.length);
    Memory.copy ((uint8*) r + a.length, b, b.length);
    return r;
}

private uint8[] sha256 (uint8[] data) {
    var c = new Checksum (ChecksumType.SHA256);
    c.update (data, data.length);
    var out_ = new uint8[32];
    size_t len = 32;
    c.get_digest (out_, ref len);
    return out_;
}

private bool all_zero (uint8[] b) { uint8 acc = 0; foreach (var x in b) acc |= x; return acc == 0; }

/// Equal without telling, by how long it took, where they differ.
public bool same_bytes (uint8[] a, uint8[] b) {
    if (a.length != b.length) return false;
    uint8 acc = 0;
    for (int i = 0; i < a.length; i++) acc |= a[i] ^ b[i];
    return acc == 0;
}

// ── keys ──

public uint8[] x25519_public (uint8[] secret) {
    var pub = new uint8[32];
    Nettle.curve25519_mul_g (pub, secret);
    return pub;
}

public uint8[] new_x25519_secret () {
    var k = random_bytes (32);
    k[0] &= 248; k[31] &= 127; k[31] |= 64;
    return k;
}

public uint8[] ed25519_public (uint8[] secret) {
    var pub = new uint8[32];
    Nettle.ed25519_public_key (pub, secret);
    return pub;
}

public uint8[] sign_text (uint8[] pub, uint8[] secret, string text) {
    var sig = new uint8[64];
    Nettle.ed25519_sign (pub, secret, text.data, sig);
    return sig;
}

public bool verify_text (uint8[]? pub, string text, uint8[]? sig) {
    if (pub == null || pub.length != 32 || sig == null || sig.length != 64) return false;
    return Nettle.ed25519_verify (pub, text.data, sig) == 1;
}

/// Who someone is, in short: their signing key, for the files and lists that are theirs.
public string key_id (string sign_b64) {
    var k = unb64 (sign_b64);
    if (k == null) k = sign_b64.data;
    return Checksum.compute_for_data (ChecksumType.SHA256, k).substring (0, 24);
}

/// The words to compare in person to be sure a code is really theirs: the key's start, in groups.
public string key_words (string sign_b64) {
    var h = key_id (sign_b64).up ();
    return "%s %s %s %s".printf (h.substring (0, 4), h.substring (4, 4), h.substring (8, 4), h.substring (12, 4));
}

/// This person: their keys (made here, kept here) and what they've chosen.
public class Identity : Object {
    public string name = "";
    public uint8[] sign_secret;
    public uint8[] sign_public;
    public uint8[] box_secret;
    public uint8[] box_public;
    public bool hold_for_contacts = true;       // keep messages for contacts who are away
    public string[] my_holders = {};            // contacts (signing keys) asked to keep mine
    public int64 card_time;

    public string sign_b64 { owned get { return b64 (sign_public); } }

    public static Identity create (string name) {
        var me = new Identity ();
        me.name = name;
        me.sign_secret = random_bytes (32);
        me.sign_public = ed25519_public (me.sign_secret);
        me.box_secret = new_x25519_secret ();
        me.box_public = x25519_public (me.box_secret);
        me.card_time = new DateTime.now_utc ().to_unix ();
        return me;
    }

    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("v"); b.add_int_value (1);
        b.set_member_name ("name"); b.add_string_value (name);
        b.set_member_name ("sign_secret"); b.add_string_value (b64 (sign_secret));
        b.set_member_name ("box_secret"); b.add_string_value (b64 (box_secret));
        b.set_member_name ("hold_for_contacts"); b.add_boolean_value (hold_for_contacts);
        b.set_member_name ("my_holders"); b.begin_array (); foreach (var h in my_holders) b.add_string_value (h); b.end_array ();
        b.set_member_name ("card_time"); b.add_int_value (card_time);
        b.end_object ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        g.pretty = true;
        return g.to_data (null);
    }

    public static Identity? from_json (string json) {
        var o = json_object (json);
        if (o == null) return null;
        var ss = unb64 (jtext (o, "sign_secret"), 32);
        var bs = unb64 (jtext (o, "box_secret"), 32);
        if (ss == null || bs == null) return null;
        var me = new Identity ();
        me.name = jtext (o, "name") ?? "";
        me.sign_secret = ss;
        me.sign_public = ed25519_public (ss);
        me.box_secret = bs;
        me.box_public = x25519_public (bs);
        me.hold_for_contacts = !o.has_member ("hold_for_contacts") || o.get_boolean_member ("hold_for_contacts");
        me.my_holders = jstrings (o, "my_holders");
        me.card_time = o.has_member ("card_time") ? o.get_int_member ("card_time") : 0;
        return me;
    }
}

// ── json ──

public Json.Object? json_object (string json) {
    var p = new Json.Parser ();
    try { p.load_from_data (json); } catch (Error e) { return null; }
    var r = p.get_root ();
    return r != null && r.get_node_type () == Json.NodeType.OBJECT ? r.get_object () : null;
}

public string? jtext (Json.Object o, string name) {
    if (!o.has_member (name)) return null;
    var n = o.get_member (name);
    return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : null;
}

public int64 jnum (Json.Object o, string name) {
    if (!o.has_member (name)) return 0;
    var n = o.get_member (name);
    return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (int64) ? n.get_int () : 0;
}

public string[] jstrings (Json.Object o, string name) {
    string[] list = {};
    if (!o.has_member (name) || o.get_member (name).get_node_type () != Json.NodeType.ARRAY) return list;
    foreach (var n in o.get_array_member (name).get_elements ())
        if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) list += n.get_string ();
    return list;
}

public string json_text (Json.Node node, bool pretty = false) {
    var g = new Json.Generator ();
    g.root = node;
    g.pretty = pretty;
    return g.to_data (null);
}

// ── cards ──

/// Where someone's messages can be left while they're away: a contact who agreed to hold them.
public class Holder : Object {
    public string addr = "";
    public int port;
    public string sign = "";
}

/// What someone shares to be reached: their name, keys, address on the network, and who holds their messages.
/// Signed, so a card passed on by anyone (or found in the directory) can't be changed on the way.
public class Card : Object {
    public string name = "";
    public string sign = "";        // Ed25519, base64
    public string box = "";         // X25519, base64
    public string addr = "";        // their computer's address on the Crimson Banner network (Yggdrasil, 200::/7)
    public int port;
    public GenericArray<Holder> holders = new GenericArray<Holder> ();
    public int64 time;
    public string sig = "";

    public string signed_text () {
        var s = new StringBuilder ("crimson-card-1\n");
        s.append ("%s\n%s\n%s\n%s\n%d\n".printf (name, sign, box, addr, port));
        foreach (var h in holders) s.append ("%s|%d|%s\n".printf (h.addr, h.port, h.sign));
        s.append (time.to_string ());
        return s.str;
    }

    public bool valid () {
        return name.strip () != "" && name.length <= 80 && unb64 (box, 32) != null && network_address (addr)
            && port > 0 && port < 65536 && verify_text (unb64 (sign, 32), signed_text (), unb64 (sig, 64));
    }

    public static Card make (Identity me, string addr, int port, GenericArray<Holder> holders) {
        var c = new Card ();
        c.name = me.name.strip ();
        c.sign = b64 (me.sign_public);
        c.box = b64 (me.box_public);
        c.addr = addr;
        c.port = port;
        foreach (var h in holders) c.holders.add (h);
        c.time = me.card_time;
        c.sig = b64 (sign_text (me.sign_public, me.sign_secret, c.signed_text ()));
        return c;
    }

    public Json.Node to_node () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("v"); b.add_int_value (1);
        b.set_member_name ("name"); b.add_string_value (name);
        b.set_member_name ("sign"); b.add_string_value (sign);
        b.set_member_name ("box"); b.add_string_value (box);
        b.set_member_name ("addr"); b.add_string_value (addr);
        b.set_member_name ("port"); b.add_int_value (port);
        b.set_member_name ("holders");
        b.begin_array ();
        foreach (var h in holders) {
            b.begin_object ();
            b.set_member_name ("addr"); b.add_string_value (h.addr);
            b.set_member_name ("port"); b.add_int_value (h.port);
            b.set_member_name ("sign"); b.add_string_value (h.sign);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("time"); b.add_int_value (time);
        b.set_member_name ("sig"); b.add_string_value (sig);
        b.end_object ();
        return b.get_root ();
    }

    /// The invite code: CB1: and the card, in a form that survives being pasted anywhere.
    public string code () { return CARD_PREFIX + b64url (json_text (to_node ()).data); }

    public static Card? from_object (Json.Object o) {
        var c = new Card ();
        c.name = jtext (o, "name") ?? "";
        c.sign = jtext (o, "sign") ?? "";
        c.box = jtext (o, "box") ?? "";
        c.addr = jtext (o, "addr") ?? "";
        c.port = (int) jnum (o, "port");
        c.time = jnum (o, "time");
        c.sig = jtext (o, "sig") ?? "";
        if (o.has_member ("holders") && o.get_member ("holders").get_node_type () == Json.NodeType.ARRAY) {
            foreach (var n in o.get_array_member ("holders").get_elements ()) {
                if (n.get_node_type () != Json.NodeType.OBJECT || c.holders.length >= 8) continue;
                var ho = n.get_object ();
                var h = new Holder ();
                h.addr = jtext (ho, "addr") ?? "";
                h.port = (int) jnum (ho, "port");
                h.sign = jtext (ho, "sign") ?? "";
                if (network_address (h.addr) && h.port > 0 && h.port < 65536 && unb64 (h.sign, 32) != null) c.holders.add (h);
            }
        }
        return c.valid () ? c : null;
    }

    /// A card from an invite code (spaces and line breaks from pasting are ignored), or null when it isn't one, or
    /// its signature doesn't match.
    public static Card? from_code (string text) {
        var t = new StringBuilder ();
        foreach (var part in text.strip ().split_set (" \t\r\n")) t.append (part);
        var s = t.str;
        if (!s.has_prefix (CARD_PREFIX) || s.length > 8000) return null;
        var raw = unb64 (s.substring (CARD_PREFIX.length));
        if (raw == null) return null;
        var json = new StringBuilder.sized (raw.length + 1);
        json.append_len ((string) raw, raw.length);
        if (!json.str.validate ()) return null;
        var o = json_object (json.str);
        return o == null ? null : from_object (o);
    }
}

/// An address on the Crimson Banner network: Yggdrasil's are in 200::/7.
public bool network_address (string? text) {
    if (text == null || text == "") return false;
    var a = new InetAddress.from_string (text);
    if (a == null || a.family != SocketFamily.IPV6) return false;
    return (a.to_bytes ()[0] & 0xfe) == 0x02;
}

public bool from_network (InetAddress a) {
    return a.family == SocketFamily.IPV6 && (a.to_bytes ()[0] & 0xfe) == 0x02;
}

/// This computer's address on the network, from the kernel's list of IPv6 addresses (no privileges needed), or null
/// when Yggdrasil isn't running. `table` is /proc/net/if_inet6's text, for the tests.
public string? own_network_address (string? table = null) {
    string text = table ?? "";
    if (table == null) { try { FileUtils.get_contents ("/proc/net/if_inet6", out text); } catch (Error e) { return null; } }
    foreach (var line in text.split ("\n")) {
        var f = line.strip ().split_set (" \t");
        if (f.length < 1 || f[0].length != 32) continue;
        var h = f[0];
        if (!(h.has_prefix ("02") || h.has_prefix ("03"))) continue;
        var s = new StringBuilder ();
        for (int i = 0; i < 32; i += 4) { if (i > 0) s.append_c (':'); s.append (h.substring (i, 4)); }
        var a = new InetAddress.from_string (s.str);
        if (a != null) return a.to_string ();
    }
    return null;
}

/// Each person on a computer listens on a port of their own.
public int own_port () { return MSG_PORT_BASE + (int) (Posix.getuid () % 1000); }

// ── sealing ──

/// A message on its way: sealed for one reader. What's outside the seal is only who it's for, and an id.
public class Envelope : Object {
    public string id = "";
    public string to = "";          // the reader's signing key
    public string eph = "";         // a key made for this message alone
    public string nonce = "";
    public string box = "";         // the boxed message and its tag
    public int64 held_at;           // when a holder took it (not sent)

    public Json.Node to_node () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("id"); b.add_string_value (id);
        b.set_member_name ("to"); b.add_string_value (to);
        b.set_member_name ("eph"); b.add_string_value (eph);
        b.set_member_name ("nonce"); b.add_string_value (nonce);
        b.set_member_name ("box"); b.add_string_value (box);
        if (held_at > 0) { b.set_member_name ("held_at"); b.add_int_value (held_at); }
        b.end_object ();
        return b.get_root ();
    }

    public static Envelope? from_object (Json.Object o) {
        var e = new Envelope ();
        e.id = jtext (o, "id") ?? "";
        e.to = jtext (o, "to") ?? "";
        e.eph = jtext (o, "eph") ?? "";
        e.nonce = jtext (o, "nonce") ?? "";
        e.box = jtext (o, "box") ?? "";
        e.held_at = jnum (o, "held_at");
        if (!valid_id (e.id) || unb64 (e.to, 32) == null || unb64 (e.eph, 32) == null || unb64 (e.nonce, 12) == null) return null;
        var boxed = unb64 (e.box);
        if (boxed == null || boxed.length < 16 || boxed.length > MAX_FRAME) return null;
        return e;
    }
}

public bool valid_id (string id) {
    if (id.length < 8 || id.length > 64) return false;
    for (int i = 0; i < id.length; i++) if (!(id[i].isalnum () || id[i] == '-')) return false;
    return true;
}

public string new_id () { return Uuid.string_random (); }

private uint8[] seal_key (uint8[] shared, uint8[] eph_pub, uint8[] reader_box) {
    return sha256 (concat (concat (concat ("crimson-box-1".data, shared), eph_pub), reader_box));
}

private string seal_aad (string id, string to) { return "crimson-env-1|" + id + "|" + to; }

/// What's inside the seal: who wrote it (their card, so changes reach their contacts), when, and what they said,
/// signed by them.
public class Letter : Object {
    public string id = "";
    public string from = "";        // the writer's signing key
    public string to = "";
    public int64 time;
    public string kind = "text";
    public string text = "";
    public string? card;            // the writer's card, as a code
    public string sig = "";

    public string signed_text () {
        return "crimson-msg-1\n%s\n%s\n%s\n%s\n%s\n%s".printf (id, from, to, time.to_string (), kind, text);
    }

    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("id"); b.add_string_value (id);
        b.set_member_name ("from"); b.add_string_value (from);
        b.set_member_name ("to"); b.add_string_value (to);
        b.set_member_name ("time"); b.add_int_value (time);
        b.set_member_name ("kind"); b.add_string_value (kind);
        b.set_member_name ("text"); b.add_string_value (text);
        if (card != null) { b.set_member_name ("card"); b.add_string_value (card); }
        b.set_member_name ("sig"); b.add_string_value (sig);
        b.end_object ();
        return json_text (b.get_root ());
    }
}

/// Seals a letter for its reader.
public Envelope seal (Identity me, Card reader, string id, string text, int64 time, string? my_card = null, string kind = "text") {
    var l = new Letter ();
    l.id = id;
    l.from = me.sign_b64;
    l.to = reader.sign;
    l.time = time;
    l.kind = kind;
    l.text = text;
    l.card = my_card;
    l.sig = b64 (sign_text (me.sign_public, me.sign_secret, l.signed_text ()));
    var plain = l.to_json ().data;

    var eph_secret = new_x25519_secret ();
    var eph_pub = x25519_public (eph_secret);
    var reader_box = unb64 (reader.box, 32);
    var shared = new uint8[32];
    Nettle.curve25519_mul (shared, eph_secret, reader_box);
    var key = seal_key (shared, eph_pub, reader_box);
    var nonce = random_bytes (12);
    var ctx = Nettle.ChachaPoly1305 ();
    ctx.set_key (key);
    ctx.set_nonce (nonce);
    ctx.update (seal_aad (id, reader.sign).data);
    var boxed = new uint8[plain.length + 16];
    ctx.encrypt (plain.length, boxed, plain);
    var tag = new uint8[16];
    ctx.digest (tag);
    Memory.copy ((uint8*) boxed + plain.length, tag, 16);

    var e = new Envelope ();
    e.id = id;
    e.to = reader.sign;
    e.eph = b64 (eph_pub);
    e.nonce = b64 (nonce);
    e.box = b64 (boxed);
    return e;
}

/// Opens a letter sealed for me: null when it isn't mine, was changed, or isn't signed by who it says.
public Letter? open_envelope (Identity me, Envelope e) {
    if (e.to != me.sign_b64) return null;
    var eph = unb64 (e.eph, 32);
    var nonce = unb64 (e.nonce, 12);
    var boxed = unb64 (e.box);
    if (eph == null || nonce == null || boxed == null || boxed.length < 16) return null;
    var shared = new uint8[32];
    Nettle.curve25519_mul (shared, me.box_secret, eph);
    if (all_zero (shared)) return null;
    var key = seal_key (shared, eph, me.box_public);
    int n = boxed.length - 16;
    var ctx = Nettle.ChachaPoly1305 ();
    ctx.set_key (key);
    ctx.set_nonce (nonce);
    ctx.update (seal_aad (e.id, e.to).data);
    var plain = new uint8[n + 1];
    ctx.decrypt (n, plain, boxed);
    var tag = new uint8[16];
    ctx.digest (tag);
    if (!same_bytes (tag, boxed[n:boxed.length])) return null;
    plain[n] = 0;
    var json = (string) plain;
    if (!json.validate ()) return null;
    var o = json_object (json);
    if (o == null) return null;
    var l = new Letter ();
    l.id = jtext (o, "id") ?? "";
    l.from = jtext (o, "from") ?? "";
    l.to = jtext (o, "to") ?? "";
    l.time = jnum (o, "time");
    l.kind = jtext (o, "kind") ?? "text";
    l.text = jtext (o, "text") ?? "";
    l.card = jtext (o, "card");
    l.sig = jtext (o, "sig") ?? "";
    // the id and reader inside must be the ones outside; the writer's signature must hold
    if (l.id != e.id || l.to != me.sign_b64 || l.text.char_count () > MAX_TEXT) return null;
    if (!verify_text (unb64 (l.from, 32), l.signed_text (), unb64 (l.sig, 64))) return null;
    return l;
}

/// What someone collecting their held messages says, to prove it's them: signed, for one holder, at one time.
public string fetch_text (string for_key, string holder_key, int64 time) {
    return "crimson-fetch-1\n%s\n%s\n%s".printf (for_key, holder_key, time.to_string ());
}

// ── what's kept ──

/// One line of a conversation.
public class ChatLine : Object {
    public string id = "";
    public bool mine;
    public int64 time;
    public string text = "";
    public string state = "";       // mine: waiting, held (with a contact), delivered; theirs: ""
    public bool unread;
}

public class Contact : Object {
    public Card card;
    public string? note;            // where they came from: an invite, the directory
    public int64 seen;              // last heard from directly
    public GenericArray<ChatLine> lines = new GenericArray<ChatLine> ();

    public string sign { get { return card.sign; } }

    public int unread_count () { int n = 0; foreach (var l in lines) if (l.unread) n++; return n; }
    public ChatLine? last () { return lines.length > 0 ? lines[lines.length - 1] : null; }
}

/// Everything Messenger keeps, in ~/.local/share/redstaros/messenger (only this person can read it): who they are,
/// their contacts and conversations, the messages waiting to go, and those held for contacts who are away.
public class MessengerStore : Object {
    public string dir;
    public Identity? me;
    public GenericArray<Contact> contacts = new GenericArray<Contact> ();
    public GenericArray<Envelope> outbox = new GenericArray<Envelope> ();      // mine, not yet delivered or held
    public GenericArray<Envelope> held = new GenericArray<Envelope> ();        // others', kept for my contacts
    public string? directory_json;
    public string? directory_sig;

    public MessengerStore (string dir) {
        this.dir = dir;
    }

    public static string default_dir () {
        return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "messenger");
    }

    private string path (string name) { return Path.build_filename (dir, name); }

    private void write (string name, string text) {
        try {
            DirUtils.create_with_parents (dir, 0700);
            FileUtils.chmod (dir, 0700);
            var p = path (name);
            FileUtils.set_contents (p + ".tmp", text);
            FileUtils.chmod (p + ".tmp", 0600);
            FileUtils.rename (p + ".tmp", p);
        } catch (Error e) { warning ("messenger: couldn't save %s: %s", name, e.message); }
    }

    private string? read (string name) {
        string text;
        try { FileUtils.get_contents (path (name), out text); } catch (Error e) { return null; }
        return text;
    }

    public void load () {
        var id = read ("identity.json");
        me = id != null ? Identity.from_json (id) : null;
        contacts = new GenericArray<Contact> ();
        var c = read ("contacts.json");
        var root = c != null ? json_object (c) : null;
        if (root != null && root.has_member ("contacts") && root.get_member ("contacts").get_node_type () == Json.NodeType.ARRAY) {
            foreach (var n in root.get_array_member ("contacts").get_elements ()) {
                if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                var o = n.get_object ();
                if (!o.has_member ("card") || o.get_member ("card").get_node_type () != Json.NodeType.OBJECT) continue;
                var card = Card.from_object (o.get_object_member ("card"));
                if (card == null) continue;
                var k = new Contact ();
                k.card = card;
                k.note = jtext (o, "note");
                k.seen = jnum (o, "seen");
                load_lines (k);
                contacts.add (k);
            }
        }
        outbox = load_envelopes ("outbox.json");
        held = load_envelopes ("held.json");
        directory_json = read ("directory.json");
        directory_sig = read ("directory.json.sig");
    }

    private GenericArray<Envelope> load_envelopes (string name) {
        var list = new GenericArray<Envelope> ();
        var t = read (name);
        var root = t != null ? json_object (t) : null;
        if (root == null || !root.has_member ("envelopes") || root.get_member ("envelopes").get_node_type () != Json.NodeType.ARRAY) return list;
        foreach (var n in root.get_array_member ("envelopes").get_elements ())
            if (n.get_node_type () == Json.NodeType.OBJECT) { var e = Envelope.from_object (n.get_object ()); if (e != null) list.add (e); }
        return list;
    }

    private void save_envelopes (string name, GenericArray<Envelope> list) {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("envelopes");
        b.begin_array ();
        foreach (var e in list) b.add_value (e.to_node ());
        b.end_array ();
        b.end_object ();
        write (name, json_text (b.get_root ()));
    }

    public void save_identity () { if (me != null) write ("identity.json", me.to_json ()); }
    public void save_outbox () { save_envelopes ("outbox.json", outbox); }
    public void save_held () { save_envelopes ("held.json", held); }

    public void save_contacts () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("contacts");
        b.begin_array ();
        foreach (var k in contacts) {
            b.begin_object ();
            b.set_member_name ("card"); b.add_value (k.card.to_node ());
            if (k.note != null) { b.set_member_name ("note"); b.add_string_value (k.note); }
            b.set_member_name ("seen"); b.add_int_value (k.seen);
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        write ("contacts.json", json_text (b.get_root (), true));
    }

    private string chat_file (Contact k) { return "chat-" + key_id (k.sign) + ".json"; }

    private void load_lines (Contact k) {
        k.lines = new GenericArray<ChatLine> ();
        var t = read (chat_file (k));
        var root = t != null ? json_object (t) : null;
        if (root == null || !root.has_member ("lines") || root.get_member ("lines").get_node_type () != Json.NodeType.ARRAY) return;
        foreach (var n in root.get_array_member ("lines").get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var o = n.get_object ();
            var l = new ChatLine ();
            l.id = jtext (o, "id") ?? "";
            l.mine = o.has_member ("mine") && o.get_boolean_member ("mine");
            l.time = jnum (o, "time");
            l.text = jtext (o, "text") ?? "";
            l.state = jtext (o, "state") ?? "";
            l.unread = o.has_member ("unread") && o.get_boolean_member ("unread");
            k.lines.add (l);
        }
    }

    public void save_lines (Contact k) {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("lines");
        b.begin_array ();
        foreach (var l in k.lines) {
            b.begin_object ();
            b.set_member_name ("id"); b.add_string_value (l.id);
            b.set_member_name ("mine"); b.add_boolean_value (l.mine);
            b.set_member_name ("time"); b.add_int_value (l.time);
            b.set_member_name ("text"); b.add_string_value (l.text);
            if (l.state != "") { b.set_member_name ("state"); b.add_string_value (l.state); }
            if (l.unread) { b.set_member_name ("unread"); b.add_boolean_value (true); }
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        write (chat_file (k), json_text (b.get_root ()));
    }

    public void save_directory (string json, string sig) {
        directory_json = json;
        directory_sig = sig;
        write ("directory.json", json);
        write ("directory.json.sig", sig);
    }

    public Contact? find (string sign) {
        foreach (var k in contacts) if (k.sign == sign) return k;
        return null;
    }

    /// Adds a contact, or takes a newer card for one already known (never a card for someone else's key).
    public Contact add_card (Card card, string? note) {
        var k = find (card.sign);
        if (k != null) {
            if (card.time >= k.card.time) k.card = card;
            save_contacts ();
            return k;
        }
        k = new Contact ();
        k.card = card;
        k.note = note;
        contacts.add (k);
        save_contacts ();
        return k;
    }

    public void remove_contact (Contact k) {
        contacts.remove (k);
        FileUtils.remove (path (chat_file (k)));
        for (int i = (int) outbox.length - 1; i >= 0; i--) if (outbox[i].to == k.sign) outbox.remove_index (i);
        save_outbox ();
        save_contacts ();
    }

    /// Keeps a message for a contact who's away: only for contacts, only while holding is on, and within limits
    /// (each contact's oldest go first). Null when taken, else why not.
    public string? hold (Envelope e, int64 now) {
        if (me == null || !me.hold_for_contacts) return "this computer doesn't hold messages";
        if (find (e.to) == null) return "not one of my contacts";
        foreach (var h in held) if (h.id == e.id) return null;
        int count = 0, oldest = -1;
        for (int i = 0; i < held.length; i++) if (held[i].to == e.to) { count++; if (oldest < 0) oldest = i; }
        if (count >= HOLD_PER_CONTACT && oldest >= 0) held.remove_index (oldest);
        e.held_at = now;
        held.add (e);
        save_held ();
        return null;
    }

    /// Lets messages older than HOLD_DAYS go.
    public void expire_held (int64 now) {
        bool changed = false;
        for (int i = (int) held.length - 1; i >= 0; i--)
            if (now - held[i].held_at > HOLD_DAYS * 86400) { held.remove_index (i); changed = true; }
        if (changed) save_held ();
    }

    public GenericArray<Envelope> held_for (string sign) {
        var list = new GenericArray<Envelope> ();
        foreach (var e in held) if (e.to == sign) list.add (e);
        return list;
    }

    public void release (string sign, string[] ids) {
        bool changed = false;
        for (int i = (int) held.length - 1; i >= 0; i--)
            if (held[i].to == sign && held[i].id in ids) { held.remove_index (i); changed = true; }
        if (changed) save_held ();
    }

    /// Whether the computer at this address may have `d` from me: only a member's, at the address in the directory or
    /// in a newer card of theirs. Yggdrasil makes each address from its computer's key, so nobody else can call from it.
    public bool may_have_directory (Directory d, InetAddress from) {
        foreach (var m in d.members) {
            if (from.equal (new InetAddress.from_string (m.card.addr))) return true;
            var k = find (m.card.sign);
            if (k != null && k.card.time > m.card.time && from.equal (new InetAddress.from_string (k.card.addr))) return true;
        }
        return false;
    }

    /// The holders in my card: the contacts I've asked to keep my messages, where they are now.
    public GenericArray<Holder> my_holders () {
        var list = new GenericArray<Holder> ();
        if (me == null) return list;
        foreach (var s in me.my_holders) {
            var k = find (s);
            if (k == null || list.length >= 8) continue;
            var h = new Holder ();
            h.addr = k.card.addr;
            h.port = k.card.port;
            h.sign = k.card.sign;
            list.add (h);
        }
        return list;
    }
}

// ── the directory ──

/// One member in the committee's directory.
public class Member : Object {
    public Card card;
    public string group = "";       // their branch or committee, when given
}

/// The committee's directory (members.json, signed with the project's key; tools/sign-directory.sh): when it was
/// issued, and the members, each card checked. Null when it isn't one.
public class Directory : Object {
    public int64 issued;
    public string title = "";
    public GenericArray<Member> members = new GenericArray<Member> ();

    public static Directory? parse (string json) {
        var o = json_object (json);
        if (o == null || jtext (o, "kind") != "crimson-directory") return null;
        var d = new Directory ();
        d.issued = jnum (o, "issued");
        d.title = jtext (o, "title") ?? "Members";
        if (o.has_member ("members") && o.get_member ("members").get_node_type () == Json.NodeType.ARRAY) {
            foreach (var n in o.get_array_member ("members").get_elements ()) {
                if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                var mo = n.get_object ();
                var code = jtext (mo, "code");
                var card = code != null ? Card.from_code (code) : null;
                if (card == null) continue;
                var m = new Member ();
                m.card = card;
                m.group = jtext (mo, "group") ?? "";
                d.members.add (m);
            }
        }
        return d.issued > 0 ? d : null;
    }
}

// ── the protocol ──

/// One line of the protocol: {"t": what, …}. Null when it isn't one.
public Json.Object? frame (string line) {
    if (line.length > MAX_FRAME) return null;
    var o = json_object (line);
    return o != null && jtext (o, "t") != null ? o : null;
}

public string frame_text (string t, owned Json.Builder? rest = null) {
    var b = rest ?? new Json.Builder ();
    if (rest == null) b.begin_object ();
    b.set_member_name ("t"); b.add_string_value (t);
    b.end_object ();
    return json_text (b.get_root ()) + "\n";
}

/// When a line in a conversation was written, as the list shows it.
public string chat_time (int64 time, int64 now) {
    var t = new DateTime.from_unix_local (time);
    var n = new DateTime.from_unix_local (now);
    if (t.get_year () == n.get_year () && t.get_day_of_year () == n.get_day_of_year ()) return t.format ("%H:%M");
    if (now - time < 6 * 86400) return t.format ("%a %H:%M");
    return t.format ("%-e %b");
}

}
