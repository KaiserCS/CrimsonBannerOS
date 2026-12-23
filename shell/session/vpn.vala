// SPDX-License-Identifier: GPL-3.0-or-later
// The VPNs that are connected, by name, for the taskbar and the sidebar. NetworkManager is asked, not /sys/class/net:
// there a VPN looks the same as Yggdrasil's tunnel or a virtual machine's.
namespace Session {

public class Vpns : Object {
    private const string NAME = "org.freedesktop.NetworkManager";
    private const string PATH = "/org/freedesktop/NetworkManager";
    private const string ACTIVE = "org.freedesktop.NetworkManager.Connection.Active";
    private DBusConnection? bus;
    private uint soon = 0;
    public string[] names = {};

    public signal void changed ();

    /// Whether one of NetworkManager's active connections is a VPN that's up: its properties, and state 2.
    public static bool counts (Variant properties) {
        bool vpn = false;
        string type = "";
        uint32 state = 0;
        properties.lookup ("Vpn", "b", out vpn);
        properties.lookup ("Type", "s", out type);
        properties.lookup ("State", "u", out state);
        return state == 2 && (vpn || type == "wireguard");
    }

    /// Follows them from now on. Without NetworkManager there are none.
    public async void watch () {
        if (bus != null) return;
        try { bus = yield Bus.get (BusType.SYSTEM); }
        catch (Error e) { return; }
        bus.signal_subscribe (NAME, ACTIVE, "StateChanged", null, null, DBusSignalFlags.NONE, later);
        // NetworkManager itself stopping or starting
        bus.signal_subscribe ("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus", NAME,
                              DBusSignalFlags.NONE, later);
        yield read ();
    }

    private void later () {
        if (soon == 0) soon = Timeout.add (250, () => { soon = 0; read.begin (); return Source.REMOVE; });
    }

    private async Variant ask (string path, string method, Variant args, string type) throws Error {
        // not started for this: a computer without it running has no VPNs of its
        return yield bus.call (NAME, path, "org.freedesktop.DBus.Properties", method, args, new VariantType (type),
                               DBusCallFlags.NO_AUTO_START, 5000);
    }

    private async void read () {
        string[] found = {};
        try {
            var answer = yield ask (PATH, "Get", new Variant ("(ss)", NAME, "ActiveConnections"), "(v)");
            foreach (var path in answer.get_child_value (0).get_variant ().get_objv ()) {
                try {
                    var one = (yield ask (path, "GetAll", new Variant ("(s)", ACTIVE), "(a{sv})")).get_child_value (0);
                    string id = "";
                    if (counts (one) && one.lookup ("Id", "s", out id)) found += id;
                } catch (Error gone) { }          // it went while they were being read
            }
        } catch (Error e) { }
        if (string.joinv ("\n", found) == string.joinv ("\n", names)) return;
        names = found;
        changed ();
    }
}

}
