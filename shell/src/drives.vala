// SPDX-License-Identifier: GPL-3.0-or-later
// Drives plugged in, as the C# shell's RemovableDrives and DesktopWindow.DriveArrived: another desktop's automounter
// does this itself; in a Crimson Banner session nothing else would, so drives would never appear. A removable drive
// plugged in is mounted at once (where UDisks2 says it may be), and a notification offers to open it in Files. One
// that can't be mounted by itself still offers Open, which asks (polkit may want the administrator's password).
// Mounting a removable drive is allowed for the active session by polkit's default rules.
namespace Shell {

public class Drives : Object {
    private unowned Desk desk;
    private DBusConnection? bus = null;
    private Session.Volume[] volumes = {};
    private bool loaded = false;
    private uint refresh_later = 0;
    private bool maybe_new = false;

    public Drives (Desk desk) { this.desk = desk; }

    public async void start () {
        try {
            bus = yield Bus.get (BusType.SYSTEM);
        } catch (Error e) { message ("drives: no system bus (%s)", e.message); return; }
        bus.signal_subscribe (Session.Drives.NAME, "org.freedesktop.DBus.ObjectManager", null, null, null, DBusSignalFlags.NONE,
            (c, sender, path, iface, name, args) => soon (name == "InterfacesAdded"));
        bus.signal_subscribe (Session.Drives.NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged", null, null,
            DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => soon (false));
        yield refresh (false);
        loaded = true;
    }

    // a drive comes as several objects at once (its drive, its partitions): one look when they've settled
    private void soon (bool added) {
        maybe_new |= added;
        if (refresh_later != 0) return;
        refresh_later = Timeout.add (300, () => {
            refresh_later = 0;
            var n = maybe_new;
            maybe_new = false;
            refresh.begin (n);
            return Source.REMOVE;
        });
    }

    private async void refresh (bool look_for_new) {
        if (bus == null) return;
        try {
            var r = yield bus.call (Session.Drives.NAME, Session.Drives.ROOT, "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                                    null, new VariantType ("(a{oa{sa{sv}}})"), DBusCallFlags.NONE, 10000);
            var before = volumes;
            volumes = Session.Drives.parse (r.get_child_value (0));
            if (look_for_new && loaded && Session.ShellSettings.is_session ())
                foreach (var v in Session.Drives.arrived (before, volumes)) arrived.begin (v);
        } catch (Error e) {
            if (!loaded) message ("drives: UDisks2 isn't there (%s)", e.message);
            else warning ("drives: %s", e.message);
        }
    }

    private async void arrived (Session.Volume v) {
        string? at = v.mount_point;
        if (at == null && v.auto_mount) {
            try { at = yield mount (v); }
            catch (Error e) { message ("drives: couldn't mount %s by itself: %s", v.device, e.message); }
        }
        var label = v.label;
        var path = v.object_path;
        desk.say ("Files", "Drive connected", at != null ? "“%s” is ready.".printf (label) : "“%s” is plugged in.".printf (label),
                  "Open", () => open.begin (path, label, at));
    }

    private async void open (string path, string label, string? at) {
        try {
            var where = at;
            if (where == null) {
                Session.Volume? now = null;
                foreach (var x in volumes) if (x.object_path == path) now = x;
                if (now == null) throw new IOError.NOT_FOUND ("it isn't plugged in any more");
                where = yield mount (now);
            }
            desk.open_path (where);
        } catch (Error e) {
            desk.say ("Files", "Drive", "Couldn't open “%s”: %s".printf (label, e.message));
        }
    }

    /// Mounts it (UDisks2 picks /run/media/USER/LABEL) and says where. Up to two minutes: polkit may ask.
    public async string mount (Session.Volume v) throws Error {
        if (v.mount_point != null) return v.mount_point;
        if (bus == null) throw new IOError.NOT_CONNECTED ("UDisks2 isn't running");
        var r = yield bus.call (Session.Drives.NAME, v.object_path, Session.Drives.FILESYSTEM, "Mount",
                                new Variant ("(a{sv})", new VariantBuilder (new VariantType ("a{sv}"))),
                                new VariantType ("(s)"), DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 120000);
        string where;
        r.get ("(s)", out where);
        return where;
    }
}

}
