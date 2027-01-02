// SPDX-License-Identifier: GPL-3.0-or-later

string hex (uint8[] b) {
    var s = new StringBuilder ();
    foreach (var x in b) s.append_printf ("%02x", x);
    return s.str;
}

void lock_password_tests () {
    // RFC 7914's PBKDF2-HMAC-SHA256 test vectors
    yes (hex (Session.LockPassword.pbkdf2_sha256 ("passwd".data, "salt".data, 1, 64)) ==
         "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783",
         "PBKDF2-SHA256, one round, two blocks");
    yes (hex (Session.LockPassword.pbkdf2_sha256 ("Password".data, "NaCl".data, 80000, 64)) ==
         "4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d",
         "PBKDF2-SHA256, 80,000 rounds");
    try {
        var dir = test_dir ("lockpw");
        var path = Path.build_filename (dir, "settings.json");
        // saved as the C# shell's PasswordUtil saves it (the password "comrade")
        FileUtils.set_contents (path, """{"PasswordSalt": "AAECAwQFBgcICQoLDA0ODw==", "PasswordHash": "oWWfUBC/rqel5hOv5s2qSPIOp101VSndLYuPmY4WNMw="}""");
        var s = new Session.Settings (path);
        yes (Session.LockPassword.is_set (s) && Session.LockPassword.verify (s, "comrade") && !Session.LockPassword.verify (s, "Comrade"),
             "the C# shell's lock password");
        FileUtils.set_contents (path, "{}");
        var none = new Session.Settings (path);
        none.set_bool ("LockWithSystemPassword", false);
        yes (Session.LockPassword.use_system (none) && !Session.LockPassword.verify (none, "anything")
             && !Session.LockPassword.verify (none, ""), "an unset lock password requires system authentication");
        yes (Session.LockPassword.use_system (s), "system authentication takes priority over a saved lock password");
        s.set_bool ("LockWithSystemPassword", false);
        yes (!Session.LockPassword.use_system (s), "a configured lock password can be selected explicitly");
        s.set_string ("PasswordHash", "AA==");
        yes (!Session.LockPassword.verify (s, "comrade"), "a truncated lock hash is refused");
    } catch (Error e) { yes (false, "settings file: " + e.message); }
}

void settings_methods_tests () {
    try {
        var dir = test_dir ("methods");
        var path = Path.build_filename (dir, "settings.json");
        FileUtils.set_contents (path, "{}");
        var s = new Session.Settings (path);
        // recent documents, as the C# shell's RecentDocs
        var a = Path.build_filename (dir, "a.odt");
        var b = Path.build_filename (dir, "b.csv");
        var pic = Path.build_filename (dir, "c.png");
        var writer = Path.build_filename (dir, "recent.json");
        foreach (var f in new string[] { a, b, pic }) FileUtils.set_contents (f, "x");
        FileUtils.set_contents (writer, "[\"%s\", \"/gone.odt\"]".printf (b));
        Session.RecentDocs.add (s, b);
        Session.RecentDocs.add (s, pic);
        Session.RecentDocs.add (s, a);
        Session.RecentDocs.add (s, b);
        var docs = Session.RecentDocs.list (s, 12, writer);
        yes (docs.length == 2 && docs[0] == b && docs[1] == a, "recent documents: newest first, once, only documents still there");
        Session.RecentDocs.clear (s, writer);
        string w;
        FileUtils.get_contents (writer, out w);
        var left = s.get_strv ("RecentFiles");
        yes (left.length == 1 && left[0] == pic && w == "[]", "clearing them keeps other recent files");
        // a new lock password, checked as the C# shell checks it
        Session.LockPassword.set_password (s, "comrade");
        yes (Session.LockPassword.is_set (s) && Session.LockPassword.verify (s, "comrade") && !Session.LockPassword.verify (s, "x")
             && Base64.decode (s.get_string ("PasswordSalt")).length == 16, "a new lock password");
        Session.LockPassword.set_password (s, "");
        yes (!Session.LockPassword.is_set (s), "and none");
        // keyboard layouts
        var lst = Path.build_filename (dir, "evdev.lst");
        FileUtils.set_contents (lst, "! layout\n  us   English (US)\n  de   German\n! variant\n  nodeadkeys   de: German (no dead keys)\n");
        var all = Session.Keyboard.layouts (lst);
        Session.Keyboard.set_layouts (s, { "us", "de:nodeadkeys", "us" }, all);
        yes (string.joinv (",", s.get_strv ("KeyboardLayouts")) == "us,de:nodeadkeys", "layouts chosen, each once");
        bool refused = false;
        try { Session.Keyboard.set_layouts (s, { "us", "xx" }, all); } catch (Error e) { refused = true; }
        yes (refused && string.joinv (",", s.get_strv ("KeyboardLayouts")) == "us,de:nodeadkeys", "one XKB hasn't: refused");
        // network interfaces from a sysfs of our own
        var net = Path.build_filename (dir, "net");
        foreach (var n in new string[] { "lo", "eth0", "wlan0", "tun0" }) DirUtils.create_with_parents (Path.build_filename (net, n), 0755);
        FileUtils.set_contents (Path.build_filename (net, "lo", "type"), "772\n");
        FileUtils.set_contents (Path.build_filename (net, "eth0", "type"), "1\n");
        FileUtils.set_contents (Path.build_filename (net, "eth0", "address"), "52:54:00:12:34:56\n");
        FileUtils.set_contents (Path.build_filename (net, "eth0", "operstate"), "up\n");
        FileUtils.set_contents (Path.build_filename (net, "wlan0", "type"), "1\n");
        DirUtils.create (Path.build_filename (net, "wlan0", "wireless"), 0755);
        FileUtils.set_contents (Path.build_filename (net, "wlan0", "operstate"), "down\n");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "type"), "65534\n");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "operstate"), "unknown\n");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "flags"), "0x1091\n");
        var ifs = Session.Net.interfaces (net);
        yes (ifs.length == 3 && ifs[0].name == "eth0" && ifs[0].kind == "Ethernet" && ifs[0].up && ifs[0].mac == "52:54:00:12:34:56"
             && ifs[1].kind == "Tunnel" && ifs[1].up && ifs[2].kind == "Wi-Fi" && !ifs[2].up, "network interfaces, without loopback");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "flags"), "0x1090\n");
        yes (!Session.Net.interfaces (net)[1].up, "a tunnel that's down");
        // which of NetworkManager's connections are a VPN that's up
        var vpn = new VariantType ("a{sv}");
        yes (Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <true>, 'Type': <'vpn'>, 'State': <uint32 2>}"))
             && Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <false>, 'Type': <'wireguard'>, 'State': <uint32 2>}"))
             && !Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <true>, 'Type': <'vpn'>, 'State': <uint32 1>}"))
             && !Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <false>, 'Type': <'tun'>, 'State': <uint32 2>}"))
             && !Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <false>, 'Type': <'802-11-wireless'>, 'State': <uint32 2>}")),
             "a VPN that's connected, and not another tunnel");
    } catch (Error e) { yes (false, "settings methods: " + e.message); }
}

void night_light_tests () {
    double r, g, b;
    Session.NightLight.multipliers (6500, out r, out g, out b);
    yes (r == 1 && g == 1 && b == 1, "daylight changes nothing");
    Session.NightLight.multipliers (6499, out r, out g, out b);
    yes ((r - 1).abs () < 0.01 && (g - 1).abs () < 0.01 && (b - 1).abs () < 0.01 && r <= 1 && g <= 1 && b <= 1,
         "just under daylight: next to nothing");
    Session.NightLight.multipliers (3400, out r, out g, out b);
    yes (r > 0.999 && g > 0.7 && g < 0.85 && b > 0.4 && b < 0.6 && b < g, "warmer: less blue than green");
    yes (Session.NightLight.line (1, 0.5, 0.25) == "nightlight\t1\t0.5\t0.25", "the line for redstar-comp");
    var evening = new DateTime.local (2026, 12, 10, 22, 30, 0), morning = new DateTime.local (2026, 12, 10, 6, 0, 0),
        noon = new DateTime.local (2026, 12, 10, 12, 0, 0);
    yes (Session.NightLight.scheduled (evening, "hours", "21:00", "07:00") == 1 && Session.NightLight.scheduled (morning, "hours", "21:00", "07:00") == 1
         && Session.NightLight.scheduled (noon, "hours", "21:00", "07:00") == 0, "set hours across midnight");
    yes (Session.NightLight.scheduled (noon, "hours", "09:00", "17:00") == 1 && Session.NightLight.scheduled (noon, "off", "", "") == -1
         && Session.NightLight.scheduled (noon, "hours", "9", "17:00") == -1, "set hours in a day, and none");
    double lat, lon;
    yes (Session.NightLight.parse_coordinates ("+5130-00008", out lat, out lon) && (lat - 51.5).abs () < 0.01 && (lon + 0.1333).abs () < 0.01,
         "zone.tab's coordinates");
    yes (Session.NightLight.place_of ("Europe/London", out lat, out lon, "#x\nGB\t+513030-0000731\tEurope/London\n")
         && (lat - 51.508).abs () < 0.01, "a time zone's place");
    // London in midsummer: light at noon, dark at midnight (UTC)
    var june_noon = new DateTime.utc (2026, 6, 21, 12, 0, 0), june_night = new DateTime.utc (2026, 6, 21, 23, 30, 0);
    yes (Session.NightLight.scheduled (june_noon, "sunset", "", "", true, 51.5, -0.13) == 0
         && Session.NightLight.scheduled (june_night, "sunset", "", "", true, 51.5, -0.13) == 1, "sunset to sunrise");
    double rise, set;
    bool dark;
    yes (!Session.NightLight.sun_times (new DateTime.utc (2026, 12, 21, 0, 0, 0).to_unix () / 86400, 78.2, 15.6, out rise, out set, out dark) && dark,
         "polar night");
}

void status_tests () {
    string root;
    try { root = test_dir ("shell-sys"); } catch (Error e) { error ("tmp: %s", e.message); }
    var net = Path.build_filename (root, "net");
    var power = Path.build_filename (root, "power");
    try {
        foreach (var d in new string[] { "net/lo", "net/enp3s0", "net/wlan0/wireless", "net/virbr0/bridge", "power/AC", "power/BAT0", "power/hidpp_battery_0" })
            DirUtils.create_with_parents (Path.build_filename (root, d), 0700);
        FileUtils.set_contents (Path.build_filename (net, "lo/operstate"), "unknown\n");
        FileUtils.set_contents (Path.build_filename (net, "enp3s0/operstate"), "down\n");
        FileUtils.set_contents (Path.build_filename (net, "wlan0/operstate"), "down\n");
        FileUtils.set_contents (Path.build_filename (net, "virbr0/operstate"), "up\n");
        yes (Session.Status.network_kind (net) == "offline", "a virtual bridge alone isn't a connection");
        FileUtils.set_contents (Path.build_filename (net, "enp3s0/operstate"), "up\n");
        yes (Session.Status.network_kind (net) == "wired", "a cable");
        FileUtils.set_contents (Path.build_filename (net, "wlan0/operstate"), "up\n");
        yes (Session.Status.network_kind (net) == "wifi", "Wi-Fi wins");
        yes (Session.Status.network_kind ("/nonexistent") == "offline", "no folder: offline");

        FileUtils.set_contents (Path.build_filename (power, "AC/type"), "Mains\n");
        FileUtils.set_contents (Path.build_filename (power, "hidpp_battery_0/type"), "Battery\n");
        FileUtils.set_contents (Path.build_filename (power, "hidpp_battery_0/scope"), "Device\n");
        FileUtils.set_contents (Path.build_filename (power, "hidpp_battery_0/capacity"), "12\n");
        bool charging;
        yes (Session.Status.battery (out charging, power) == -1, "a mouse's battery isn't the computer's");
        FileUtils.set_contents (Path.build_filename (power, "BAT0/type"), "Battery\n");
        FileUtils.set_contents (Path.build_filename (power, "BAT0/capacity"), "87\n");
        FileUtils.set_contents (Path.build_filename (power, "BAT0/status"), "Charging\n");
        yes (Session.Status.battery (out charging, power) == 87 && charging, "the battery, charging");
    } catch (Error e) { yes (false, "status: " + e.message); }
    yes (Session.Status.parse_volume ("Volume: front-left: 32768 /  50% / -18.06 dB,   front-right: 32768 /  50% / -18.06 dB") == 50,
         "pactl's volume");
    yes (Session.Status.parse_volume ("Connection failure") == -1, "no sound server");
    yes (Session.Status.parse_mute ("Mute: yes\n") && !Session.Status.parse_mute ("Mute: no"), "muted or not");
    yes (Session.SoundVolume.concerns ("Event 'change' on sink #45") && Session.SoundVolume.concerns ("Event 'change' on server #4294967295")
         && !Session.SoundVolume.concerns ("Event 'new' on client #84") && !Session.SoundVolume.concerns ("Event 'change' on sink-input #90"),
         "an output's change, and not what reading the volume causes");
    yes (Session.Status.volume_icon (50, false) == "audio-volume-medium-symbolic" && Session.Status.volume_icon (80, true) == "audio-volume-muted-symbolic",
         "the volume's icon");
    yes (Session.Status.battery_icon (87, true) == "battery-level-90-charging-symbolic", "the battery's icon");
}

// Supply a private executable instead of touching the host sound server.
void volume_queries () {
    try {
        var dir = test_dir ("volume");
        var pactl = Path.build_filename (dir, "pactl");
        var pending = Path.build_filename (dir, "pending");
        FileUtils.set_contents (pactl, """#!/bin/sh
[ "$LC_ALL" = C ] && [ "$2" = '@DEFAULT_SINK@' ] || exit 2
dir=${0%/*}
case "$1" in
    get-sink-volume)
        if [ -f "$dir/slow" ] && [ ! -f "$dir/pending" ]; then
            echo "$$" > "$dir/pending"
            exec /bin/sleep 8
        fi
        if [ -f "$dir/fail" ]; then echo '88%'; exit 1; fi
        if [ -f "$dir/pending" ]; then echo '65%'; else echo '25%'; fi ;;
    get-sink-mute) echo 'Mute: yes' ;;
    *) exit 2 ;;
esac
""");
        assert (FileUtils.chmod (pactl, 0700) == 0);
        var volume = new Session.SoundVolume (pactl);
        var loop = new MainLoop ();
        var guard = Timeout.add_seconds (4, () => { error ("Timed out waiting for volume queries"); });
        int changes = 0;
        volume.changed.connect (() => { changes++; });
        volume.read.begin ((o, res) => { volume.read.end (res); loop.quit (); });
        loop.run ();
        assert (volume.level == 25 && volume.muted && changes == 1);

        // Start the second read only after the first program is running.
        FileUtils.set_contents (Path.build_filename (dir, "slow"), "");
        int done = 0;
        volume.read.begin ((o, res) => { volume.read.end (res); if (++done == 2) loop.quit (); });
        Timeout.add (10, () => {
            if (!FileUtils.test (pending, FileTest.EXISTS)) return Source.CONTINUE;
            volume.read.begin ((o, res) => { volume.read.end (res); if (++done == 2) loop.quit (); });
            return Source.REMOVE;
        });
        loop.run ();
        assert (volume.level == 65 && volume.muted && changes == 2);

        FileUtils.set_contents (Path.build_filename (dir, "fail"), "");
        volume.read.begin ((o, res) => { volume.read.end (res); loop.quit (); });
        loop.run ();
        Source.remove (guard);
        assert (volume.level == -1 && !volume.muted && changes == 3);
    } catch (Error e) { error ("volume: %s", e.message); }
}

// UPower's keyboard light, as far as KeyboardLight asks it
[DBus (name = "org.freedesktop.UPower.KbdBacklight")]
public class FakeKeyboardLight : Object {
    internal int level = 0;
    internal int limit = 255;
    public int get_max_brightness () throws DBusError, IOError { return limit; }
    public int get_brightness () throws DBusError, IOError { return level; }
    public void set_brightness (int value) throws DBusError, IOError { level = value; }
}

void keyboard_light_tests () {
    yes (Session.KeyboardLight.next_level (0, 255, 1) == 26 && Session.KeyboardLight.next_level (250, 255, 1) == 255
         && Session.KeyboardLight.next_level (10, 255, -1) == 0, "a tenth at a time, within the range");
    yes (Session.KeyboardLight.next_level (1, 3, 1) == 2 && Session.KeyboardLight.next_level (1, 1, -1) == 0, "a keyboard with few levels steps by one");

    var daemon = new TestDBus (TestDBusFlags.NONE);
    daemon.up ();
    try {
        var flags = DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION;
        var bus = new DBusConnection.for_address_sync (daemon.get_bus_address (), flags);
        var fake = new FakeKeyboardLight ();
        bus.register_object (Session.KeyboardLight.PATH, fake);
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                       new Variant ("(su)", Session.KeyboardLight.SERVICE, 0u), null, DBusCallFlags.NONE, 2000);
        var light = new Session.KeyboardLight (bus);
        int percent = -1;
        var loop = new MainLoop ();
        light.changed.connect ((p) => { percent = p; if (fake.level == 78 || p == 0) loop.quit (); });
        uint limit = 0;
        limit = Timeout.add_seconds (10, () => { loop.quit (); limit = 0; return Source.REMOVE; });
        light.step (1); light.step (1); light.step (1);
        loop.run ();
        yes (fake.level == 78 && percent == 31, "three quick presses all count");
        light.step (-3);
        loop.run ();
        yes (fake.level == 0 && percent == 0, "dimmed until it is off");
        if (limit != 0) Source.remove (limit);
        bus.close_sync ();
    } catch (Error e) { yes (false, "keyboard light: " + e.message); }
    daemon.down ();
}

int main (string[] args) {
    // Keep GVfs from retaining a host session bus across the private keyboard light test.
    Environment.set_variable ("GIO_USE_VFS", "local", true);
    init_tests (ref args);
    Test.add_func ("/services/lock-password", lock_password_tests);
    Test.add_func ("/services/settings-methods", settings_methods_tests);
    Test.add_func ("/services/night-light", night_light_tests);
    Test.add_func ("/services/status", status_tests);
    Test.add_func ("/services/volume-queries", volume_queries);
    Test.add_func ("/services/keyboard-light", keyboard_light_tests);
    return Test.run ();
}
