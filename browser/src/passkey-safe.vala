// SPDX-License-Identifier: GPL-3.0-or-later
// Passkeys kept on this computer: in the desktop's keyring, as passwords are, and used only once it's certain who's there, by polkit,
// which asks for the person's own password (or a finger, where that's set up). No window here. passkeys.vala asks which one to use.
namespace Online.Keys {

public class Held : Object {
    public string rp { get; construct; }
    public string id { get; construct; }            // the web's base64, as the user's is
    public string user { get; construct; }
    public string name { get; construct; }
    /// Null while the keyring is locked.
    public Bytes? key;
    public Held (string rp, string id, string user, string name, Bytes? key) {
        Object (rp: rp, id: id, user: user, name: name);
        this.key = key;
    }
    public string title { owned get { var s = shown (name); return s != "" ? s : "No name"; } }

    // ── what a security key would say ──

    /// The answer to a site: who it's for, that someone was there, and whether they were checked. The count stays at nought, as
    /// it does for every key that keeps none.
    private static ByteArray start (string rp, bool checked, bool fresh) {
        var b = new ByteArray ();
        var sum = new Checksum (ChecksumType.SHA256);
        sum.update (rp.data, rp.length);
        var hash = new uint8[32];
        size_t n = 32;
        sum.get_digest (hash, ref n);
        b.append (hash);
        b.append ({ (uint8) (0x01 | (checked ? 0x04 : 0) | (fresh ? 0x40 : 0)), 0, 0, 0, 0 });
        return b;
    }

    /// A new one, and what the site gets to know of it.
    public static Said? make (Ask ask, bool checked, out Held? held) {
        held = null;
        var key = Soft.make ();
        var open = key != null ? Soft.public_half (key) : null;
        if (open == null) return null;
        var id = new uint8[0];
        for (int i = 0; i < 32; i += 4) { uint32 r = random (); id += (uint8) r; id += (uint8) (r >> 8); id += (uint8) (r >> 16); id += (uint8) (r >> 24); }
        held = new Held (ask.rp, to_text (id), to_text (ask.user), ask.name != "" ? ask.name : ask.display, key);
        var point = open.get_data ();
        var b = start (ask.rp, checked, true);
        // no model number, the id, and the key as COSE has it: {1: 2, 3: -7, -1: 1, -2: x, -3: y}
        b.append (new uint8[16]);
        b.append ({ 0, 32 });
        b.append (id);
        b.append ({ 0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20 });
        b.append (point[27:59]);
        b.append ({ 0x22, 0x58, 0x20 });
        b.append (point[59:91]);
        var r = new Said ();
        r.here = r.kept = true;
        r.id = held.id;
        r.auth = b.data;
        r.key = point;
        r.algorithm = -7;
        return r;
    }

    /// Signs in. `hash`: SHA-256 of the client data.
    public Said? sign (bool checked, uint8[] hash) {
        var auth = start (rp, checked, false);
        var all = new ByteArray ();
        all.append (auth.data);
        all.append (hash);
        var signature = key != null ? Soft.sign (key, all.data) : null;
        if (signature == null) return null;
        var r = new Said ();
        r.here = r.kept = true;
        r.id = id;
        r.auth = auth.data;
        r.signature = signature.get_data ();
        r.user = from_text (user) ?? new uint8[0];
        return r;
    }

    /// From the kernel, not from a generator that starts from a guess.
    private static uint32 random () {
        uint32 r = 0;
        if (Soft.random (&r, 4) != 0) error ("no random numbers");
        return r;
    }
}

/// What a key said, wherever it is.
public class Said : Object {
    public bool here;               // on this computer
    public string id;
    public uint8[] auth;
    public uint8[] key = {};
    public int algorithm;
    public bool kept;
    public uint8[] signature = {};
    public uint8[] user = {};
}

public interface Safe : Object {
    /// Those for a site's name, or all; without their keys while it's locked. `open`: ask the person to unlock it.
    /// An error when there's nowhere to keep any.
    public abstract async GenericArray<Held> find (string? rp, bool open) throws Error;
    public abstract async void save (Held one) throws Error;
    public abstract async void remove (Held one) throws Error;
}

public class KeyringSafe : Object, Safe {
    private static Secret.Schema schema () {
        return new Secret.Schema ("org.redstaros.Online.Passkey", Secret.SchemaFlags.NONE, "rp", Secret.SchemaAttributeType.STRING,
            "id", Secret.SchemaAttributeType.STRING, "user", Secret.SchemaAttributeType.STRING, "name", Secret.SchemaAttributeType.STRING);
    }

    public async GenericArray<Held> find (string? rp, bool open) throws Error {
        var how = Secret.SearchFlags.ALL | Secret.SearchFlags.LOAD_SECRETS;
        if (open) how |= Secret.SearchFlags.UNLOCK;
        var about = new HashTable<string, string> (str_hash, str_equal);
        if (rp != null) about["rp"] = rp;
        var all = new GenericArray<Held> ();
        foreach (var r in yield Secret.password_searchv (schema (), about, how, null)) {
            var what = r.attributes;
            if (what["rp"] == null || what["id"] == null) continue;
            Bytes? key = null;
            var item = r as Secret.Item;
            if (item == null || !item.locked) {
                var secret = yield r.retrieve_secret (null);
                if (secret != null && secret.get_text () != null) key = new Bytes (Base64.decode (secret.get_text ()));
            }
            all.add (new Held (what["rp"], what["id"], what["user"] ?? "", what["name"] ?? "", key));
        }
        all.sort_with_data ((a, b) => { int n = strcmp (a.rp, b.rp); return n != 0 ? n : a.name.collate (b.name); });
        return all;
    }

    public async void save (Held one) throws Error {
        var about = new HashTable<string, string> (str_hash, str_equal);
        about["rp"] = one.rp;
        about["id"] = one.id;
        about["user"] = one.user;
        about["name"] = one.name;
        yield Secret.password_storev (schema (), about, Secret.COLLECTION_DEFAULT, "Passkey for %s on %s (Crimson Online)".printf (one.title, one.rp), Base64.encode (one.key.get_data ()), null);
    }

    public async void remove (Held one) throws Error {
        var about = new HashTable<string, string> (str_hash, str_equal);
        about["rp"] = one.rp;
        about["id"] = one.id;
        yield Secret.password_clearv (schema (), about, null);
    }
}

/// Making certain that it's the person whose computer it is.
public interface Doorkeeper : Object {
    /// There's a way to.
    public abstract bool can { get; }
    public abstract async bool is_them (Cancellable stop);
}

public class Polkit : Object, Doorkeeper {
    private const string ACTION = "org.redstaros.online.passkey";
    private const string AT = "org.freedesktop.PolicyKit1";
    private const string AUTHORITY = "/org/freedesktop/PolicyKit1/Authority";
    public bool can {
        get {
            foreach (unowned string dir in Environment.get_system_data_dirs ())
                if (FileUtils.test (Path.build_filename (dir, "polkit-1", "actions", ACTION + ".policy"), FileTest.EXISTS)) return true;
            return false;
        }
    }

    public async bool is_them (Cancellable stop) {
        try {
            var bus = yield Bus.get (BusType.SYSTEM, stop);
            var who = new VariantDict ();
            who.insert_value ("name", bus.unique_name);
            var name = Uuid.string_random ();
            var none = new VariantBuilder (new VariantType ("a{ss}"));
            ulong stopped = stop.connect (() => {
                bus.call.begin (AT, AUTHORITY, AT + ".Authority", "CancelCheckAuthorization", new Variant ("(s)", name), null, DBusCallFlags.NONE, -1, null);
            });
            try {
                // 1: polkit may ask the person. However long they take
                var answer = yield bus.call (AT, AUTHORITY, AT + ".Authority", "CheckAuthorization",
                    new Variant ("((s@a{sv})sa{ss}us)", "system-bus-name", who.end (), ACTION, none, 1, name),
                    new VariantType ("((bba{ss}))"), DBusCallFlags.NONE, int.MAX, null);
                return !stop.is_cancelled () && answer.get_child_value (0).get_child_value (0).get_boolean ();
            } finally { stop.disconnect (stopped); }
        } catch (Error e) {
            printerr ("online: polkit: %s\n", e.message);
            return false;
        }
    }
}

/// For tests, which mustn't touch the person's keyring, nor ask for their password.
public class PretendSafe : Object, Safe, Doorkeeper {
    public GenericArray<Held> all = new GenericArray<Held> ();
    public bool there = false;
    public bool agrees = true;
    public int asked = 0;
    public bool can { get { return there; } }

    public async GenericArray<Held> find (string? rp, bool open) throws Error {
        if (!there) throw new IOError.NOT_FOUND ("no keyring");
        var some = new GenericArray<Held> ();
        foreach (var h in all) if (rp == null || h.rp == rp) some.add (h);
        return some;
    }
    public async void save (Held one) throws Error { all.add (one); }
    public async void remove (Held one) throws Error { all.remove (one); }
    public async bool is_them (Cancellable stop) { asked++; return agrees; }
}

}
