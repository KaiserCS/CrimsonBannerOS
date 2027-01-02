// SPDX-License-Identifier: GPL-3.0-or-later
// Real GIO calls to a stand-in NetworkManager on a private bus. The host's networks are never touched.
using Crimson.Core;

private const string NM = "org.freedesktop.NetworkManager";
private const string ROOT = "/org/freedesktop/NetworkManager";

[DBus (name = "org.freedesktop.DBus.ObjectManager")]
public class FakeObjects : Object {
    internal FakeManager manager;
    [DBus (signature = "a{oa{sa{sv}}}")]
    public Variant get_managed_objects () throws DBusError, IOError { return manager.everything (); }
}

[DBus (name = "org.freedesktop.NetworkManager.Device")]
public class FakeDevice : Object {
    public signal void state_changed (uint32 now, uint32 before, uint32 reason);
}

[DBus (name = "org.freedesktop.NetworkManager.Device.Wireless")]
public class FakeRadio : Object {
    internal FakeManager manager;
    internal int scans = 0;
    public void request_scan (HashTable<string, Variant> options) throws DBusError, IOError {
        scans++;
        if (manager.scenario == "no scan") throw new DBusError.FAILED ("Scanning not allowed immediately following previous scan");
        Timeout.add (20, () => {
            manager.last_scan++;
            manager.near.append ("new");
            try {
                manager.bus.emit_signal (null, ROOT + "/Devices/1", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    Variant.parse (new VariantType ("(sa{sv}as)"), "('%s.Device.Wireless', {'LastScan': <int64 %lld>}, [])".printf (NM, manager.last_scan)));
            } catch (Error e) { error ("%s", e.message); }
            return Source.REMOVE;
        });
    }
}

[DBus (name = "org.freedesktop.NetworkManager.Settings.Connection")]
public class FakeProfile : Object {
    internal FakeManager manager;
    internal Variant settings;
    internal string path;
    [DBus (signature = "a{sa{sv}}")]
    public Variant get_settings () throws DBusError, IOError { return settings; }
    public void delete () throws DBusError, IOError {
        manager.profiles.remove (path);
        manager.deleted++;
    }
}

[DBus (name = "org.freedesktop.NetworkManager.Connection.Active")]
public class FakeActive : Object {
    public uint32 state { get; internal set; default = 1; }
    public signal void state_changed (uint32 state, uint32 reason);
    internal string profile;
    internal void move (uint32 to) { state = to; state_changed (to, 0); }
}

[DBus (name = "org.freedesktop.NetworkManager")]
public class FakeManager : Object {
    public bool wireless_enabled { get; set; default = true; }
    public bool wwan_enabled { get; set; default = true; }
    internal DBusConnection bus;
    internal string scenario = "";
    internal int64 last_scan = 1;
    internal StringBuilder near = new StringBuilder ();
    internal HashTable<string, FakeProfile> profiles = new HashTable<string, FakeProfile> (str_hash, str_equal);
    internal HashTable<string, FakeActive> actives = new HashTable<string, FakeActive> (str_hash, str_equal);
    internal FakeDevice device = new FakeDevice ();
    internal Variant? given;
    internal string given_point = "";
    internal int deleted = 0;
    internal int count = 0;

    internal string keep (Variant settings) {
        var one = new FakeProfile ();
        one.manager = this;
        one.settings = settings;
        one.path = ROOT + "/Settings/%d".printf (++count);
        try { bus.register_object (one.path, one); } catch (Error e) { error ("%s", e.message); }
        profiles[one.path] = one;
        return one.path;
    }

    internal string start (string profile) {
        var active = new FakeActive ();
        active.profile = profile;
        var path = ROOT + "/ActiveConnection/%d".printf (++count);
        try { bus.register_object (path, active); } catch (Error e) { error ("%s", e.message); }
        actives[path] = active;
        if (scenario == "at once") active.move (2);
        else if (scenario != "silent") Timeout.add (20, () => {
            uint32 reason = scenario == "password" ? 7 : scenario == "supplicant" ? 8 : scenario == "away" ? 53 : scenario == "address" ? 17 : 0;
            if (reason == 0 && scenario != "fails") active.move (2);
            else {
                // as the real one: the connection ends, then the adapter says why
                active.move (4);
                actives.remove (path);
                if (reason != 0) device.state_changed (120, 60, reason);
            }
            return Source.REMOVE;
        });
        return path;
    }

    [DBus (name = "AddAndActivateConnection")]
    public void add_and_activate ([DBus (signature = "a{sa{sv}}")] Variant settings, ObjectPath on, ObjectPath point,
                                  out ObjectPath path, out ObjectPath active) throws DBusError, IOError {
        assert (on == ROOT + "/Devices/1");
        if (scenario == "refused") throw new DBusError.ACCESS_DENIED ("Not authorized: private detail");
        given = settings;
        given_point = point;
        path = new ObjectPath (keep (settings));
        active = new ObjectPath (start (path));
    }

    [DBus (name = "ActivateConnection")]
    public ObjectPath activate (ObjectPath profile, ObjectPath on, ObjectPath point) throws DBusError, IOError {
        assert (profiles.contains (profile));
        return new ObjectPath (start (profile));
    }

    [DBus (name = "DeactivateConnection")]
    public void deactivate (ObjectPath path) throws DBusError, IOError {
        var active = actives[path];
        assert (active != null);
        Timeout.add (20, () => { active.move (3); active.move (4); actives.remove (path); return Source.REMOVE; });
    }

    private static string point (string name, uint strength, uint flags, uint wpa, uint rsn) {
        return "'%s.AccessPoint': {'Ssid': <%s>, 'Strength': <byte %u>, 'Flags': <uint32 %u>, 'WpaFlags': <uint32 %u>, 'RsnFlags': <uint32 %u>}".printf (
            NM, name, strength, flags, wpa, rsn);
    }

    internal Variant everything () {
        // GVariant's text writes bytes as b'…', which ends in a zero: spelled out instead
        string[] points = {
            point (bytes ("Hall"), 40, 1, 0, 0x188), point (bytes ("Hall"), 70, 1, 0, 0x188), point (bytes ("Library"), 64, 1, 0x100, 0x500),
            point (bytes ("Press"), 30, 1, 0, 0x400), point (bytes ("Guests"), 90, 0, 0, 0), point (bytes ("Campus"), 20, 1, 0, 0x200),
            point (bytes ("Old"), 10, 1, 0, 0), point (bytes ("Quiet"), 9, 0, 0, 0x800), point (bytes (""), 99, 1, 0, 0x100),
            point ("[byte 0xff, 0x41]", 5, 0, 0, 0) };
        if (near.len > 0) points += point (bytes ("New"), 50, 0, 0, 0);
        var s = new StringBuilder ("{");
        string[] paths = {};
        for (int i = 0; i < points.length; i++) {
            paths += "objectpath '%s/AccessPoint/%d'".printf (ROOT, i);
            s.append ("objectpath '%s/AccessPoint/%d': {%s}, ".printf (ROOT, i, points[i]));
        }
        bool on = false;
        foreach (var active in actives.get_values ()) on |= active.state == 2;
        if (scenario != "no adapter")
            s.append ("objectpath '%s/Devices/1': {'%s.Device': {'State': <uint32 %d>}, '%s.Device.Wireless': {'LastScan': <int64 %lld>, 'ActiveAccessPoint': <objectpath '%s/AccessPoint/0'>, 'AccessPoints': <[%s]>}}, ".printf (
                ROOT, NM, on ? 100 : 30, NM, last_scan, ROOT, string.joinv (", ", paths)));
        actives.foreach ((path, active) => s.append ("objectpath '%s': {'%s.Connection.Active': {'Connection': <objectpath '%s'>}}, ".printf (path, NM, active.profile)));
        profiles.foreach ((path, profile) => s.append ("objectpath '%s': {'%s.Settings.Connection': {'Unsaved': <false>}}, ".printf (path, NM)));
        // one that went while the list was made
        s.append ("objectpath '%s/Settings/999': {'%s.Settings.Connection': {'Unsaved': <false>}}}".printf (ROOT, NM));
        try { return Variant.parse (new VariantType ("a{oa{sa{sv}}}"), s.str); } catch (Error e) { error ("%s", e.message); }
    }
}

private string bytes (string name) {
    string[] each = {};
    for (int i = 0; i < name.length; i++) each += "0x%02x".printf ((uint8) name[i]);
    return "@ay [" + string.joinv (", ", each) + "]";
}

private Variant profile (string id, string type, string? ssid = null) throws Error {
    return Variant.parse (new VariantType ("a{sa{sv}}"), "{'connection': {'id': <'%s'>, 'uuid': <'u-%s'>, 'type': <'%s'>}%s}".printf (
        id, id, type, ssid == null ? "" : ", '802-11-wireless': {'ssid': <%s>}".printf (bytes (ssid))));
}

private WifiNetwork named (WifiNetwork[] networks, string name) {
    foreach (var network in networks) if (network.name == name) return network;
    error ("%s isn't there", name);
}

private string setting (Variant settings, string group, string name) {
    var value = settings.lookup_value (group, null).lookup_value (name, null);
    return value == null ? "none" : value.print (false);
}

private async void exercise (string address) throws Error {
    var flags = DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION;
    var mine = yield new DBusConnection.for_address (address, flags);
    var wifi = new Wifi (mine, 400);
    try { yield wifi.networks (); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.UNAVAILABLE); }
    bool on, airplane;
    try { yield wifi.radios (out on, out airplane); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.UNAVAILABLE); }

    var bus = yield new DBusConnection.for_address (address, flags);
    var fake = new FakeManager ();
    fake.bus = bus;
    var radio = new FakeRadio ();
    radio.manager = fake;
    var objects = new FakeObjects ();
    objects.manager = fake;
    bus.register_object ("/org/freedesktop", objects);
    bus.register_object (ROOT, fake);
    bus.register_object (ROOT + "/Devices/1", fake.device);
    bus.register_object (ROOT + "/Devices/1", radio);
    yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                    new Variant ("(su)", NM, 0u), null, DBusCallFlags.NONE, 2000);

    // the radios
    yield wifi.radios (out on, out airplane);
    assert (on && !airplane);
    yield wifi.set_wifi (false);
    yield wifi.radios (out on, out airplane);
    assert (!on && !airplane);
    yield wifi.set_airplane (true);
    yield wifi.radios (out on, out airplane);
    assert (!on && airplane && !fake.wwan_enabled);
    yield wifi.set_airplane (false);
    yield wifi.radios (out on, out airplane);
    assert (on && !airplane);

    // what's nearby: one entry a network, strongest first, and a scan waited for
    fake.keep (profile ("Our hall", "802-11-wireless", "Hall"));
    fake.keep (profile ("Cable", "802-3-ethernet"));
    fake.keep (profile ("Tunnel", "wireguard"));
    fake.keep (profile ("Modem", "gsm"));
    var networks = yield wifi.networks (true);
    assert (radio.scans == 1 && named (networks, "New").strength == 50);
    assert (networks[0].name == "Guests" && networks[0].security == WifiSecurity.OPEN && networks[0].protection == "");
    assert (networks[1].name == "Hall" && networks[1].strength == 70 && !networks[1].connected && networks[1].protection == "WPA2");
    assert (networks[1].saved != null && networks[1].saved.name == "Our hall" && networks[0].saved == null);
    assert (networks.length == 9);
    assert (named (networks, "Library").protection == "WPA1 WPA2 WPA3" && named (networks, "Library").security == WifiSecurity.PASSWORD);
    assert (named (networks, "Campus").security == WifiSecurity.SIGN_IN && named (networks, "Campus").protection == "WPA2 802.1X");
    assert (named (networks, "Old").security == WifiSecurity.OUTDATED && named (networks, "Quiet").security == WifiSecurity.OPEN);
    fake.scenario = "no scan";              // one that isn't allowed now still shows what's known
    assert ((yield wifi.networks (true)).length == 9 && radio.scans == 2);
    fake.scenario = "no adapter";
    try { yield wifi.networks (); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.NO_ADAPTER); }
    try { yield wifi.join_hidden ("Cellar"); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.NO_ADAPTER); }
    fake.scenario = "";
    var saved = yield wifi.saved ();
    assert (saved.length == 3 && saved[0].name == "Cable" && saved[0].kind == ConnectionKind.WIRED && saved[1].kind == ConnectionKind.MOBILE
            && saved[2].kind == ConnectionKind.WIFI && !saved[2].active);

    // connecting with what's kept, also when it's quicker than the answer, and leaving again
    foreach (var how in new string[] { "", "at once" }) {
        fake.scenario = how;
        yield wifi.connect_to (networks[1].saved);
        networks = yield wifi.networks ();
        assert (networks[0].name == "Hall" && networks[0].connected && networks[0].strength == 40 && networks[0].saved.active);
        yield wifi.disconnect_from (networks[0].saved);
        networks = yield wifi.networks ();
        assert (!named (networks, "Hall").connected && fake.actives.length == 0);
    }

    // joining: what NetworkManager is given, and nothing kept when it fails
    fake.scenario = "";
    uint kept = fake.profiles.length;
    yield wifi.join (named (networks, "Library"), "p@ss: word\\ ");
    assert (fake.profiles.length == ++kept);
    assert (setting (fake.given, "802-11-wireless-security", "key-mgmt") == "'wpa-psk'");
    assert (fake.given.lookup_value ("802-11-wireless-security", null).lookup_value ("psk", null).get_string () == "p@ss: word\\ ");
    assert (setting (fake.given, "connection", "id") == "'Library'" && setting (fake.given, "802-11-wireless", "hidden") == "none");
    assert (fake.given_point.has_suffix ("/AccessPoint/2"));
    yield wifi.join (named (networks, "Press"), "only the third");
    assert (setting (fake.given, "802-11-wireless-security", "key-mgmt") == "'sae'");
    yield wifi.join (named (networks, "Guests"));
    assert (fake.given.lookup_value ("802-11-wireless-security", null) == null);
    yield wifi.join (named (networks, "Quiet"));
    assert (setting (fake.given, "802-11-wireless-security", "key-mgmt") == "'owe'");
    foreach (var network in networks) if (network.strength == 5) {          // a name that isn't text
        yield wifi.join (network);
        assert (fake.given.lookup_value ("802-11-wireless", null).lookup_value ("ssid", null).get_data_as_bytes ().compare (new Bytes ({ 0xff, 0x41 })) == 0);
    }
    yield wifi.join_hidden ("Cellar é", "long enough");
    assert (setting (fake.given, "802-11-wireless", "hidden") == "true" && fake.given_point == "/");
    assert (fake.given.lookup_value ("802-11-wireless", null).lookup_value ("ssid", null).n_children () == 9);
    kept = fake.profiles.length;

    string[] ways = { "password", "supplicant", "away", "address", "fails", "silent", "refused" };
    foreach (var way in ways) {
        fake.scenario = way;
        fake.deleted = 0;
        try { yield wifi.join (named (networks, "Library"), "long enough"); assert_not_reached (); }
        catch (WifiError e) {
            switch (way) {
            case "password": case "supplicant": assert (e is WifiError.PASSWORD); break;
            case "away": assert (e is WifiError.OUT_OF_RANGE); break;
            case "address": assert (e is WifiError.FAILED && e.message.contains ("no address")); break;
            case "fails": assert (e is WifiError.FAILED); break;
            case "silent": assert (e is WifiError.TIMED_OUT); break;
            case "refused": assert (e is WifiError.REFUSED && !e.message.contains ("private")); break;
            }
        }
        assert (fake.profiles.length == kept && fake.deleted == (way == "refused" ? 0 : 1));
    }
    // what was kept before stays when it doesn't connect
    fake.scenario = "supplicant";
    try { yield wifi.connect_to (named (networks, "Hall").saved); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.PASSWORD); }
    assert (fake.profiles.length == kept);
    fake.scenario = "";

    fake.given = null;
    foreach (var bad in new string[] { "", "short", string.nfill (65, 'a'), string.nfill (64, 'g') })
        try { yield wifi.join (named (networks, "Library"), bad); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.PASSWORD); }
    foreach (var name in new string[] { "Campus", "Old" })
        try { yield wifi.join (named (networks, name), "long enough"); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.FAILED); }
    try { yield wifi.join_hidden (string.nfill (33, 'n')); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.OUT_OF_RANGE); }
    assert (fake.given == null && Wifi.password_fits (string.nfill (64, 'a')) && Wifi.password_fits (string.nfill (63, 'z')));

    yield wifi.forget (named (networks, "Hall").saved);
    assert (named (yield wifi.networks (), "Hall").saved == null);
    yield bus.close ();
    try { yield wifi.saved (); assert_not_reached (); } catch (WifiError e) { assert (e is WifiError.UNAVAILABLE); }
    yield mine.close ();
}

private void connection_now () throws Error {
    var root = DirUtils.make_tmp ("crimson-wifi-XXXXXX");
    foreach (var dir in new string[] { "lo", "enp3s0", "wlan0/wireless", "virbr0/bridge", "tun0" }) DirUtils.create_with_parents (Path.build_filename (root, dir), 0700);
    string[] states = { "lo unknown", "enp3s0 down", "wlan0 down", "virbr0 up", "tun0 up" };
    foreach (var state in states) FileUtils.set_contents (Path.build_filename (root, state.split (" ")[0], "operstate"), state.split (" ")[1] + "\n");
    assert (ConnectionKind.now (root) == ConnectionKind.NONE);
    FileUtils.set_contents (Path.build_filename (root, "enp3s0/operstate"), "up\n");
    assert (ConnectionKind.now (root) == ConnectionKind.WIRED);
    FileUtils.set_contents (Path.build_filename (root, "wlan0/operstate"), "up\n");
    assert (ConnectionKind.now (root) == ConnectionKind.WIFI);
    assert (ConnectionKind.now ("/nonexistent") == ConnectionKind.NONE);
    foreach (var state in states) FileUtils.remove (Path.build_filename (root, state.split (" ")[0], "operstate"));
    foreach (var dir in new string[] { "wlan0/wireless", "virbr0/bridge", "lo", "enp3s0", "wlan0", "virbr0", "tun0", "" }) DirUtils.remove (Path.build_filename (root, dir));
}

async int main () {
    try {
        connection_now ();
        var daemon = new TestDBus (TestDBusFlags.NONE);
        daemon.up ();
        yield exercise (daemon.get_bus_address ());
        daemon.stop ();
    } catch (Error e) { error ("%s", e.message); }
    return 0;
}
