// SPDX-License-Identifier: GPL-3.0-or-later
// The computer's network interfaces for Settings → Network (the C# shell's SystemInfo.NetworkInterfaces): each one
// but loopback, from /sys/class/net, with its kind, IPv4 address, hardware address and whether it's up.
namespace Session {

[CCode (cname = "crimson_ipv4")]
extern string? crimson_ipv4 (string name);

namespace Net {
    public class Iface : Object {
        public string name;
        public string kind;
        public string ipv4;
        public string mac;
        public bool up;
    }

    private string read (string dir, string file) {
        try {
            string text;
            FileUtils.get_contents (Path.build_filename (dir, file), out text);
            return text.strip ();
        } catch (Error e) { return ""; }
    }

    /// What kind an interface is, by what sysfs shows of it.
    public string kind_of (string dir) {
        if (FileUtils.test (Path.build_filename (dir, "wireless"), FileTest.IS_DIR)
            || FileUtils.test (Path.build_filename (dir, "phy80211"), FileTest.EXISTS)) return "Wi-Fi";
        if (FileUtils.test (Path.build_filename (dir, "bridge"), FileTest.IS_DIR)) return "Bridge";
        if (FileUtils.test (Path.build_filename (dir, "tun_flags"), FileTest.EXISTS)) return "Tunnel";
        switch (read (dir, "type")) {
            case "1": return "Ethernet";
            case "512": return "PPP";
            case "772": return "Loopback";
            case "65534": return "Tunnel";
            default: return "Other";
        }
    }

    /// Every interface but loopback, by name (root: /sys/class/net, another for the tests).
    public Iface[] interfaces (string root = "/sys/class/net") {
        var found = new GenericArray<Iface> ();
        try {
            var d = Dir.open (root);
            string? n;
            while ((n = d.read_name ()) != null) {
                var dir = Path.build_filename (root, n);
                var kind = kind_of (dir);
                if (kind == "Loopback") continue;
                var i = new Iface ();
                i.name = n;
                i.kind = kind;
                i.ipv4 = crimson_ipv4 (n) ?? "-";
                i.mac = read (dir, "address");
                // a tunnel has no cable to feel: the kernel calls it "unknown", and its flags say whether it's up
                var state = read (dir, "operstate");
                i.up = state == "up" || (kind == "Tunnel" && state == "unknown" && read (dir, "flags").has_suffix ("1"));
                found.add (i);
            }
        } catch (Error e) { }
        found.sort ((a, b) => strcmp (a.name, b.name));
        return found.data;
    }
}

}
