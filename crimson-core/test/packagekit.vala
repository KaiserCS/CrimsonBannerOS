// SPDX-License-Identifier: GPL-3.0-or-later
// Real GIO calls on a private bus. No host PackageKit, package tools or repositories.
using Crimson.Core;

[DBus (name = "org.freedesktop.PackageKit.Transaction")]
public class FakeTransaction : Object {
    internal string scenario;
    internal bool hinted;
    internal bool cancelled;
    public signal void package (uint info, string id, string summary);
    public signal void error_code (uint code, string details);
    public signal void finished (uint status, uint runtime);

    public void set_hints (string[] hints) throws DBusError, IOError {
        assert ("interactive=false" in hints && !("interactive=true" in hints));
        hinted = true;
    }

    public void refresh_cache (bool force) throws DBusError, IOError {
        assert (hinted && !force);
        if (scenario == "stall") return;
        if (scenario == "offline") error_code (2, "private diagnostic");
        if (scenario == "denied") error_code (48, "private diagnostic");
        finished (scenario == "offline" || scenario == "denied" ? 2 : 1, 0);
    }

    public void get_updates (uint64 filters) throws DBusError, IOError {
        assert (hinted && filters == 2 && scenario != "offline");
        if (scenario != "empty") {
            package (5, "alpha;1;x86_64;updates", "First");
            package (5, "openssl;3.0.15-1;x86_64;updates", "TLS");
            package (8, "openssl;3.0.15-1;x86_64;updates", "TLS");
        }
        if (scenario == "partial") package (1, "malformed", "private package");
        if (scenario == "failed") error_code (7, "private diagnostic");
        if (scenario == "late") {
            Timeout.add (10, () => { finished (1, 0); return Source.REMOVE; });
        } else finished (scenario == "exit" ? 2 : 1, 0);
    }

    public void cancel () throws DBusError, IOError {
        assert (scenario == "stall");
        cancelled = true;
    }
}

[DBus (name = "org.freedesktop.PackageKit")]
public class FakePackageKit : Object {
    internal string scenario;
    internal int count;
    internal DBusConnection bus;
    internal FakeTransaction latest;

    public ObjectPath create_transaction () throws DBusError, IOError {
        var path = new ObjectPath ("/org/freedesktop/PackageKit/tx%d".printf (++count));
        latest = new FakeTransaction ();
        latest.scenario = scenario;
        bus.register_object (path, latest);
        return path;
    }
}

private async void exercise (string address) throws Error {
    var discovery = new UpdateDiscovery ();
    assert (!discovery.arch.available);
    var missing = yield discovery.check (2000);
    assert (missing.state == UpdateState.UNAVAILABLE && missing.last_verified == null);

    var flags = DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION;
    var bus = new DBusConnection.for_address_sync (address, flags);
    var fake = new FakePackageKit ();
    fake.bus = bus;
    bus.register_object ("/org/freedesktop/PackageKit", fake);
    bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                   new Variant ("(su)", "org.freedesktop.PackageKit", 0u), null, DBusCallFlags.NONE, 2000);

    foreach (var scenario in new string[] { "empty", "denied", "offline", "partial", "failed", "exit", "stall", "late" }) {
        print ("%s\n", scenario);
        fake.scenario = scenario;
        var before = discovery.last_verified ();
        var report = yield discovery.check (scenario == "stall" ? 150 : 2000);
        var packages = report.packages;
        if (scenario == "empty" || scenario == "late") {
            assert (report.state == UpdateState.FRESH && report.last_verified != null);
            if (before != null) assert (report.last_verified.compare (before) > 0);
        } else {
            assert (before.equal (report.last_verified) && before.equal (discovery.last_verified ()));
            if (scenario == "denied") assert (report.state == UpdateState.CACHED);
            else if (scenario == "offline") assert (report.state == UpdateState.OFFLINE);
            else assert (report.state == UpdateState.FAILED);
        }
        if (scenario == "denied" || scenario == "late") {
            assert (packages.length == 2 && packages[0].security && packages[0].name == "openssl");
            assert (packages[0].version == "3.0.15-1" && packages[1].name == "alpha");
        } else assert (packages.length == 0);
    }
    var cancel = new Cancellable ();
    fake.scenario = "stall";
    var verified = discovery.last_verified ();
    Timeout.add (100, () => { cancel.cancel (); return Source.REMOVE; });
    try {
        yield discovery.check (2000, cancel);
        assert_not_reached ();
    } catch (IOError.CANCELLED e) { }
    var cancelled = fake.latest;
    fake.scenario = "empty";
    assert (discovery.last_verified ().equal (verified));
    var recovered = yield discovery.check (2000);
    assert (recovered.state == UpdateState.FRESH && cancelled.cancelled);
    bus.close_sync ();
}

async int main () {
    try {
        var root = DirUtils.make_tmp ("crimson-packagekit-XXXXXX");
        Environment.set_variable ("XDG_CONFIG_HOME", root, true);
        var daemon = new TestDBus (TestDBusFlags.NONE);
        daemon.up ();
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", daemon.get_bus_address (), true);
        Environment.set_variable ("PATH", root, true);
        yield exercise (daemon.get_bus_address ());
        daemon.down ();
        FileUtils.unlink (Path.build_filename (root, "redstaros", "updates-verified"));
        DirUtils.remove (Path.build_filename (root, "redstaros"));
        DirUtils.remove (root);
    } catch (Error e) { error ("Private PackageKit fixture: %s", e.message); }
    return 0;
}
