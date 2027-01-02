// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

public errordomain WifiError {
    /// Nothing manages this computer's networks: NetworkManager isn't there, or isn't running.
    UNAVAILABLE,
    NO_ADAPTER,
    /// The network didn't take the password, or one it needs is missing.
    PASSWORD,
    /// The network isn't near, or went.
    OUT_OF_RANGE,
    /// It needs an administrator's password, which wasn't given.
    REFUSED,
    TIMED_OUT,
    /// The message is the system's own reason: for the person at the screen, never a log.
    FAILED
}

public enum ConnectionKind {
    NONE,
    WIFI,
    WIRED,
    MOBILE,
    OTHER;

    /// What this computer is connected with, from the kernel alone: Wi-Fi when it's up, then any cable.
    public static ConnectionKind now (string root = "/sys/class/net") {
        bool wired = false;
        try {
            var d = Dir.open (root);
            string? n;
            while ((n = d.read_name ()) != null) {
                if (n == "lo") continue;
                var dir = Path.build_filename (root, n);
                string state;
                try { FileUtils.get_contents (Path.build_filename (dir, "operstate"), out state); }
                catch (FileError gone) { continue; }
                if (state.strip () != "up") continue;
                if (FileUtils.test (Path.build_filename (dir, "wireless"), FileTest.IS_DIR)) return WIFI;
                // bridges, tunnels and virtual machines' interfaces don't count as a cable
                if (FileUtils.test (Path.build_filename (dir, "bridge"), FileTest.IS_DIR)) continue;
                if (n.has_prefix ("veth") || n.has_prefix ("virbr") || n.has_prefix ("docker") || n.has_prefix ("tun")
                    || n.has_prefix ("tap") || n.has_prefix ("wg")) continue;
                wired = true;
            }
        } catch (FileError e) { }
        return wired ? WIRED : NONE;
    }
}

public enum WifiSecurity {
    /// No password.
    OPEN,
    PASSWORD,
    /// A name too, and maybe certificates, as at a university or an office.
    SIGN_IN,
    /// WEP, which protects nothing. This can't set it up.
    OUTDATED
}

/// A connection the system keeps, VPNs apart: a Wi-Fi network joined before, or a cable's settings.
public class SavedConnection : Object {
    public string id { get; set; }
    public string name { get; set; }
    public ConnectionKind kind { get; set; }
    public bool active { get; set; }
    internal string path;
    internal string ssid = "";          // see Wifi.key
}

/// A Wi-Fi network nearby, however many access points it has.
public class WifiNetwork : Object {
    public string name { get; set; }
    /// Per cent.
    public int strength { get; set; }
    public bool connected { get; set; }
    public WifiSecurity security { get; set; }
    /// "WPA2 WPA3", or empty for an open one.
    public string protection { get; set; default = ""; }
    /// What the system keeps for it, when it was joined before.
    public SavedConnection? saved { get; set; }
    internal Variant ssid;
    internal string management = "";    // NetworkManager's key-mgmt
    internal string access_point = "/";
    internal string device = "/";
}

/// The computer's Wi-Fi and the connections it keeps. NetworkManager does the work, over the system bus, and stays out
/// of the interface. Passwords go to it over that bus, never into a file or a command line.
public class Wifi : Object {
    private const string NAME = "org.freedesktop.NetworkManager";
    private const string ROOT = "/org/freedesktop/NetworkManager";
    private const string ACTIVE = NAME + ".Connection.Active";
    private const string WIRELESS = NAME + ".Device.Wireless";
    private const int READING = 5000;
    // an administrator may be asked for a password
    private const int ASKING = 120000;
    private const uint SCANNING = 15000;
    private DBusConnection? bus;
    private uint patience;

    [CCode (cname = "CLOCK_BOOTTIME", cheader_filename = "time.h")]
    private extern const Posix.clockid_t BOOT_CLOCK;

    /// BUS: the tests' own. PATIENCE: how long connecting may take, in milliseconds.
    public Wifi (DBusConnection? bus = null, uint patience = 45000) {
        this.bus = bus;
        this.patience = patience;
    }

    /// Whether a text can be a Wi-Fi password: 8 to 63 characters, or a key of 64 hexadecimal digits.
    public static bool password_fits (string password) {
        if (password.length != 64) return password.length >= 8 && password.length < 64;
        for (int i = 0; i < 64; i++) if (!password[i].isxdigit ()) return false;
        return true;
    }

    // ── asking NetworkManager ──

    private static WifiError problem (Error e) {
        if (e is WifiError) return (WifiError) e;
        var name = DBusError.get_remote_error (e) ?? "";
        if (e is DBusError.SERVICE_UNKNOWN || e is DBusError.NAME_HAS_NO_OWNER || e is DBusError.SPAWN_SERVICE_NOT_FOUND
            || e is DBusError.DISCONNECTED || e is IOError.CLOSED)
            return new WifiError.UNAVAILABLE ("NetworkManager isn't running.");
        if (e is DBusError.ACCESS_DENIED || e is DBusError.AUTH_FAILED || name.has_suffix (".PermissionDenied"))
            return new WifiError.REFUSED ("That needs an administrator's password.");
        if (e is DBusError.NO_REPLY || e is DBusError.TIMEOUT || e is IOError.TIMED_OUT)
            return new WifiError.TIMED_OUT ("NetworkManager did not respond.");
        DBusError.strip_remote_error (e);
        return new WifiError.FAILED ("%s", e.message);
    }

    private async Variant call (string path, string iface, string method, Variant? args = null, string? answer = null,
                                int timeout = READING) throws WifiError {
        try {
            if (bus == null) bus = yield Bus.get (BusType.SYSTEM);
        } catch (Error e) { throw new WifiError.UNAVAILABLE ("The system bus isn't there."); }
        try {
            // not started for this: a computer may manage its networks another way
            var flags = DBusCallFlags.NO_AUTO_START;
            if (timeout == ASKING) flags |= DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION;
            return yield bus.call (NAME, path, iface, method, args, answer == null ? null : new VariantType (answer), flags, timeout);
        } catch (Error e) { throw problem (e); }
    }

    /// Everything NetworkManager has, as it is at one moment: path → interface → property.
    private async Variant everything () throws WifiError {
        return (yield call ("/org/freedesktop", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", null,
                            "(a{oa{sa{sv}}})")).get_child_value (0);
    }

    private static Variant? part (Variant all, string path, string iface) {
        var object = all.lookup_value (path, null);
        return object == null ? null : object.lookup_value (iface, null);
    }

    private static string text (Variant? of, string name) {
        var value = of == null ? null : of.lookup_value (name, null);
        return value != null && (value.is_of_type (VariantType.STRING) || value.is_of_type (VariantType.OBJECT_PATH)) ? value.get_string () : "";
    }

    private static uint32 number (Variant? of, string name) {
        var value = of == null ? null : of.lookup_value (name, VariantType.UINT32);
        return value == null ? 0 : value.get_uint32 ();
    }

    private static bool yes (Variant? of, string name) {
        var value = of == null ? null : of.lookup_value (name, VariantType.BOOLEAN);
        return value != null && value.get_boolean ();
    }

    private delegate void Found (string path, Variant properties);

    private static void each (Variant all, string iface, Found found) {
        for (size_t i = 0; i < all.n_children (); i++) {
            var entry = all.get_child_value (i);
            var properties = entry.get_child_value (1).lookup_value (iface, null);
            if (properties != null) found (entry.get_child_value (0).get_string (), properties);
        }
    }

    private static string[] adapters (Variant all) {
        string[] paths = {};
        each (all, WIRELESS, (path, properties) => { paths += path; });
        return paths;
    }

    // A network's name is bytes, in no promised encoding. To compare, each byte is written out.
    private static string key (Variant? ssid) {
        var s = new StringBuilder ();
        if (ssid != null && ssid.is_of_type (new VariantType ("ay")))
            for (size_t i = 0; i < ssid.n_children (); i++) s.append_printf ("%02x", ssid.get_child_value (i).get_byte ());
        return s.str;
    }

    private static string shown (Variant ssid) {
        var s = new StringBuilder ();
        for (size_t i = 0; i < ssid.n_children (); i++) {
            var c = ssid.get_child_value (i).get_byte ();
            if (c != 0) s.append_c ((char) c);
        }
        return s.str.make_valid ();
    }

    private static Variant bytes (string name) {
        var b = new VariantBuilder (new VariantType ("ay"));
        for (int i = 0; i < name.length; i++) b.add ("y", (uint8) name[i]);
        return b.end ();
    }

    // ── the radios ──

    /// Whether Wi-Fi is on, and whether every radio is off.
    public async void radios (out bool wifi, out bool airplane) throws WifiError {
        var all = (yield call (ROOT, "org.freedesktop.DBus.Properties", "GetAll", new Variant ("(s)", NAME), "(a{sv})")).get_child_value (0);
        wifi = yes (all, "WirelessEnabled");
        airplane = !wifi && !yes (all, "WwanEnabled");
    }

    private async void turn (string radio, bool on) throws WifiError {
        yield call (ROOT, "org.freedesktop.DBus.Properties", "Set", new Variant ("(ssv)", NAME, radio, new Variant.boolean (on)), null, ASKING);
    }

    public async void set_wifi (bool on) throws WifiError { yield turn ("WirelessEnabled", on); }

    public async void set_airplane (bool on) throws WifiError {
        yield turn ("WirelessEnabled", !on);
        yield turn ("WwanEnabled", !on);
    }

    // ── what's there ──

    /// What the system keeps: the ones in use first, then by name.
    public async SavedConnection[] saved () throws WifiError { return yield kept (yield everything ()); }

    private async SavedConnection[] kept (Variant all) throws WifiError {
        var up = new GenericSet<string> (str_hash, str_equal);
        each (all, ACTIVE, (path, properties) => { up.add (text (properties, "Connection")); });
        string[] paths = {};
        each (all, NAME + ".Settings.Connection", (path, properties) => { paths += path; });
        var found = new GenericArray<SavedConnection> ();
        foreach (var path in paths) {
            Variant settings;
            try { settings = (yield call (path, NAME + ".Settings.Connection", "GetSettings", null, "(a{sa{sv}})")).get_child_value (0); }
            catch (WifiError.UNAVAILABLE e) { throw e; }
            catch (WifiError e) { continue; }           // it went meanwhile, or is another person's
            var about = settings.lookup_value ("connection", null);
            var one = new SavedConnection ();
            one.path = path;
            one.id = text (about, "uuid");
            one.name = text (about, "id");
            one.active = up.contains (path);
            switch (text (about, "type")) {
            case "802-11-wireless":
                one.kind = ConnectionKind.WIFI;
                var wireless = settings.lookup_value ("802-11-wireless", null);
                if (wireless != null) one.ssid = key (wireless.lookup_value ("ssid", null));
                break;
            case "802-3-ethernet": one.kind = ConnectionKind.WIRED; break;
            case "gsm": case "cdma": one.kind = ConnectionKind.MOBILE; break;
            case "loopback": case "bridge": case "tun": case "vpn": case "wireguard": continue;
            default: one.kind = ConnectionKind.OTHER; break;
            }
            if (one.id != "" && one.name != "") found.add (one);
        }
        found.sort ((a, b) => a.active != b.active ? (a.active ? -1 : 1) : a.name.collate (b.name));
        return found.data;
    }

    /// The networks nearby: the connected one first, then the strongest. RESCAN looks again. Otherwise that's only done
    /// when nobody has for half a minute.
    public async WifiNetwork[] networks (bool rescan = false) throws WifiError {
        var all = yield everything ();
        var devices = adapters (all);
        if (devices.length == 0) throw new WifiError.NO_ADAPTER ("This computer has no Wi-Fi adapter.");
        bool looked = false;
        foreach (var device in devices) {
            int64 last = last_scan (part (all, device, WIRELESS));
            Posix.timespec now;
            Posix.clock_gettime (BOOT_CLOCK, out now);
            if (rescan || last < 0 || (int64) now.tv_sec * 1000 - last > 30000) looked |= yield scan (device, last);
        }
        if (looked) all = yield everything ();
        var saved = yield kept (all);
        var found = new GenericArray<WifiNetwork> ();
        foreach (var device in devices) gather (all, device, found);
        foreach (var network in found) foreach (var one in saved)
            if (network.saved == null && one.kind == ConnectionKind.WIFI && one.ssid == key (network.ssid)) network.saved = one;
        found.sort ((a, b) => a.connected != b.connected ? (a.connected ? -1 : 1)
            : a.strength != b.strength ? b.strength - a.strength : a.name.collate (b.name));
        return found.data;
    }

    private static int64 last_scan (Variant? wireless) {
        var value = wireless == null ? null : wireless.lookup_value ("LastScan", VariantType.INT64);
        return value == null ? -1 : value.get_int64 ();
    }

    /// Looks for networks, and waits until that's done. False when it can't be now: it was just done, or the radio is off.
    private async bool scan (string device, int64 before) throws WifiError {
        bool done = false;
        uint waiting = 0;
        uint watch = bus.signal_subscribe (NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged", device, WIRELESS,
            DBusSignalFlags.NONE, (c, sender, path, iface, member, args) => {
                int64 now = last_scan (args.get_child_value (1));
                if (now < 0 || now == before || done) return;
                done = true;
                if (waiting != 0) { Source.remove (waiting); waiting = 0; scan.callback (); }
            });
        try {
            yield call (device, WIRELESS, "RequestScan", new Variant ("(a{sv})", null));
            if (!done) {
                waiting = Timeout.add (SCANNING, () => { waiting = 0; scan.callback (); return Source.REMOVE; });
                yield;
            }
            return true;
        } catch (WifiError.UNAVAILABLE e) { throw e; }
        catch (WifiError e) { return false; }
        finally { bus.signal_unsubscribe (watch); }
    }

    private static void gather (Variant all, string device, GenericArray<WifiNetwork> found) {
        var wireless = part (all, device, WIRELESS);
        var points = wireless == null ? null : wireless.lookup_value ("AccessPoints", new VariantType ("ao"));
        if (points == null) return;
        bool up = number (part (all, device, NAME + ".Device"), "State") == 100;
        foreach (var path in points.get_objv ()) {
            var point = part (all, path, NAME + ".AccessPoint");
            var ssid = point == null ? null : point.lookup_value ("Ssid", new VariantType ("ay"));
            if (ssid == null || shown (ssid) == "") continue;           // a hidden one
            var network = new WifiNetwork ();
            network.ssid = ssid;
            network.name = shown (ssid);
            network.device = device;
            network.access_point = path;
            network.connected = up && text (wireless, "ActiveAccessPoint") == path;
            var strength = point.lookup_value ("Strength", VariantType.BYTE);
            network.strength = strength == null ? 0 : int.min (strength.get_byte (), 100);
            protect (network, number (point, "Flags"), number (point, "WpaFlags"), number (point, "RsnFlags"));
            uint same;
            for (same = 0; same < found.length && key (found[same].ssid) != key (ssid); same++) { }
            if (same == found.length) found.add (network);
            else if (network.connected || (!found[same].connected && network.strength > found[same].strength)) found[same] = network;
        }
    }

    // NetworkManager's NM80211ApFlags and NM80211ApSecurityFlags
    private static void protect (WifiNetwork network, uint32 flags, uint32 wpa, uint32 rsn) {
        const uint32 PSK = 0x100, SIGNED_IN = 0x200 | 0x2000, SAE = 0x400, OWE = 0x800;
        uint32 either = wpa | rsn;
        string[] names = {};
        if (wpa != 0) names += "WPA1";
        if ((rsn & (PSK | SIGNED_IN)) != 0) names += "WPA2";
        if ((rsn & SAE) != 0) names += "WPA3";
        if ((either & SIGNED_IN) != 0) names += "802.1X";
        if ((either & PSK) != 0) { network.security = WifiSecurity.PASSWORD; network.management = "wpa-psk"; }
        else if ((either & SAE) != 0) { network.security = WifiSecurity.PASSWORD; network.management = "sae"; }
        else if ((either & SIGNED_IN) != 0) network.security = WifiSecurity.SIGN_IN;
        else if ((either & OWE) != 0) network.management = "owe";           // encrypted, with nothing to type
        else if ((flags & 1) != 0 && either == 0) { network.security = WifiSecurity.OUTDATED; names += "WEP"; }
        network.protection = string.joinv (" ", names);
    }

    // ── connecting ──

    /// Joins a network for the first time and keeps it. One that doesn't connect isn't kept.
    public async void join (WifiNetwork network, string password = "") throws WifiError {
        if (network.security == WifiSecurity.SIGN_IN || network.security == WifiSecurity.OUTDATED)
            throw new WifiError.FAILED ("This network needs more than a password.");
        if (network.security == WifiSecurity.PASSWORD && !password_fits (password)) throw new WifiError.PASSWORD ("That can't be its password.");
        yield add (network.name, network.ssid, network.management, network.security == WifiSecurity.PASSWORD ? password : "",
                   false, network.device, network.access_point);
    }

    /// Joins a network that doesn't show its name. An empty password means an open one.
    public async void join_hidden (string name, string password = "") throws WifiError {
        if (name == "" || name.length > 32) throw new WifiError.OUT_OF_RANGE ("No network has that name.");
        if (password != "" && !password_fits (password)) throw new WifiError.PASSWORD ("That can't be its password.");
        var devices = adapters (yield everything ());
        if (devices.length == 0) throw new WifiError.NO_ADAPTER ("This computer has no Wi-Fi adapter.");
        yield add (name, bytes (name), password == "" ? "" : "wpa-psk", password, true, devices[0], "/");
    }

    private async void add (string name, Variant ssid, string management, string password, bool hidden, string device, string point) throws WifiError {
        var sv = new VariantType ("a{sv}");
        var about = new VariantBuilder (sv);
        about.add ("{sv}", "id", new Variant.string (name));
        about.add ("{sv}", "uuid", new Variant.string (Uuid.string_random ()));
        about.add ("{sv}", "type", new Variant.string ("802-11-wireless"));
        var wireless = new VariantBuilder (sv);
        wireless.add ("{sv}", "ssid", ssid);
        wireless.add ("{sv}", "mode", new Variant.string ("infrastructure"));
        if (hidden) wireless.add ("{sv}", "hidden", new Variant.boolean (true));
        var settings = new VariantBuilder (new VariantType ("a{sa{sv}}"));
        settings.add ("{s@a{sv}}", "connection", about.end ());
        settings.add ("{s@a{sv}}", "802-11-wireless", wireless.end ());
        if (management != "") {
            var security = new VariantBuilder (sv);
            security.add ("{sv}", "key-mgmt", new Variant.string (management));
            if (password != "") security.add ("{sv}", "psk", new Variant.string (password));
            settings.add ("{s@a{sv}}", "802-11-wireless-security", security.end ());
        }
        var attempt = new Attempt (bus);
        string? made = null;
        try {
            var answer = yield call (ROOT, NAME, "AddAndActivateConnection",
                new Variant ("(@a{sa{sv}}oo)", settings.end (), device, point), "(oo)", ASKING);
            made = answer.get_child_value (0).get_string ();
            yield settle (attempt, answer.get_child_value (1).get_string (), password != "");
        } catch (WifiError e) {
            if (made != null) {
                try { yield call (made, NAME + ".Settings.Connection", "Delete", null, null, ASKING); } catch (WifiError gone) { }
            }
            throw e;
        } finally { attempt.stop (); }
    }

    /// Connects with what the system keeps.
    public async void connect_to (SavedConnection saved) throws WifiError {
        yield everything ();            // also opens the bus, which the attempt listens on
        var attempt = new Attempt (bus);
        try {
            var answer = yield call (ROOT, NAME, "ActivateConnection", new Variant ("(ooo)", saved.path, "/", "/"), "(o)", ASKING);
            yield settle (attempt, answer.get_child_value (0).get_string (), saved.kind == ConnectionKind.WIFI);
        } finally { attempt.stop (); }
    }

    private async void settle (Attempt attempt, string active, bool secret) throws WifiError {
        uint32 state = 0;
        try {
            // it may be there already, or have gone before the signal was listened for
            state = (yield call (active, "org.freedesktop.DBus.Properties", "Get", new Variant ("(ss)", ACTIVE, "State"), "(v)"))
                .get_child_value (0).get_variant ().get_uint32 ();
        } catch (WifiError.FAILED gone) { state = Attempt.GONE; }
        uint32 reason;
        switch (yield attempt.outcome (active, state, patience, out reason)) {
        case Attempt.UP: return;
        case Attempt.GONE: break;
        default:
            // NetworkManager would go on trying
            try { yield call (ROOT, NAME, "DeactivateConnection", new Variant ("(o)", active)); } catch (WifiError e) { }
            throw new WifiError.TIMED_OUT ("The network didn't answer.");
        }
        // NetworkManager's NMDeviceStateReason
        switch (reason) {
        case 7: throw new WifiError.PASSWORD ("It needs a password.");
        case 8: case 9: case 10: case 11:
            if (secret) throw new WifiError.PASSWORD ("It didn't accept the password.");
            break;
        case 53: throw new WifiError.OUT_OF_RANGE ("It isn't in range.");
        case 5: case 15: case 16: case 17: throw new WifiError.FAILED ("The network gave this computer no address.");
        }
        throw new WifiError.FAILED ("The network didn't let this computer connect.");
    }

    public async void disconnect_from (SavedConnection saved) throws WifiError {
        string[] actives = {};
        each (yield everything (), ACTIVE, (path, properties) => { if (text (properties, "Connection") == saved.path) actives += path; });
        foreach (var active in actives) {
            var attempt = new Attempt (bus);
            try {
                yield call (ROOT, NAME, "DeactivateConnection", new Variant ("(o)", active), null, ASKING);
                uint32 reason;
                // what's read next should show it gone
                yield attempt.outcome (active, 0, READING, out reason);
            } finally { attempt.stop (); }
        }
    }

    /// Its password goes too.
    public async void forget (SavedConnection saved) throws WifiError {
        yield call (saved.path, NAME + ".Settings.Connection", "Delete", null, null, ASKING);
    }
}

// What becomes of a connection. Listening starts before NetworkManager is asked, because it can be quicker than its answer.
private class Attempt : Object {
    private const string NAME = "org.freedesktop.NetworkManager";
    public const uint32 UP = 2;
    public const uint32 GONE = 4;
    private DBusConnection bus;
    private uint[] watches = {};
    private HashTable<string, uint32> states = new HashTable<string, uint32> (str_hash, str_equal);
    private uint32 why = 0;
    private SourceFunc? told = null;

    public Attempt (DBusConnection bus) {
        this.bus = bus;
        watches += bus.signal_subscribe (NAME, NAME + ".Connection.Active", "StateChanged", null, null, DBusSignalFlags.NONE, (c, sender, path, iface, member, args) => {
            if (!args.is_of_type (new VariantType ("(uu)"))) return;
            states[path] = args.get_child_value (0).get_uint32 ();
            if (told != null) told ();
        });
        // why it failed is only said by the adapter
        watches += bus.signal_subscribe (NAME, NAME + ".Device", "StateChanged", null, null, DBusSignalFlags.NONE, (c, sender, path, iface, member, args) => {
            const uint32 FAILED = 120;
            if (!args.is_of_type (new VariantType ("(uuu)")) || args.get_child_value (0).get_uint32 () != FAILED) return;
            why = args.get_child_value (2).get_uint32 ();
            if (told != null) told ();
        });
    }

    /// Waits until it's UP or GONE, and answers that, or something else when MOST milliseconds have passed.
    public async uint32 outcome (string active, uint32 state, uint most, out uint32 reason) {
        int64 until = get_monotonic_time () + (int64) most * 1000;
        while (true) {
            if (states.contains (active)) state = states[active];
            int64 left = until - get_monotonic_time ();
            if (state == UP || left <= 0 || (state == GONE && why != 0)) break;
            // the adapter's reason can come just after
            uint wait = state == GONE ? 300 : (uint) (left / 1000) + 1;
            bool late = false;
            uint timer = Timeout.add (wait, () => { late = true; told (); return Source.REMOVE; });
            told = outcome.callback;
            yield;
            told = null;
            if (!late) Source.remove (timer);
            else if (state == GONE) break;
        }
        reason = why;
        return state;
    }

    public void stop () {
        foreach (var id in watches) bus.signal_unsubscribe (id);
        watches = {};
    }
}

}
