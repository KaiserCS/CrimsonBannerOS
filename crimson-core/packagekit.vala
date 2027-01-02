// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

/// Read-only fallback for systems without pacman. Only request single-package
/// signals. Leave authorization prompts and installation to the package manager.
internal class PackageKitUpdates : Object {
    private const string NAME = "org.freedesktop.PackageKit";
    private const string ROOT = "/org/freedesktop/PackageKit";
    private const string TRANSACTION = "org.freedesktop.PackageKit.Transaction";
    private const uint64 FILTER_NONE = 1 << 1;
    private const uint INFO_SECURITY = 8;
    private const uint EXIT_SUCCESS = 1;
    private const uint NO_NETWORK = 2;
    private const uint NOT_AUTHORIZED = 48;

    private DBusConnection bus;
    private Cancellable stop = new Cancellable ();
    private HashTable<string, PackageUpdate> packages = new HashTable<string, PackageUpdate> (str_hash, str_equal);

    internal static async UpdateReport check (uint timeout_ms, Cancellable? cancellable) throws Error {
        var provider = new PackageKitUpdates ();
        var deadline = new TimeoutSource (timeout_ms);
        deadline.set_callback (() => { provider.stop.cancel (); return Source.REMOVE; });
        deadline.attach (MainContext.get_thread_default ());
        ulong handler = 0;
        if (cancellable != null) handler = cancellable.connect (() => provider.stop.cancel ());
        try {
            provider.bus = yield Bus.get (BusType.SYSTEM, provider.stop);
            return yield provider.query ();
        } finally {
            deadline.destroy ();
            if (handler != 0) cancellable.disconnect (handler);
        }
    }

    private async UpdateReport query () throws Error {
        UpdateState refresh;
        try {
            refresh = yield transaction ("RefreshCache", new Variant ("(b)", false));
        } catch (Error e) {
            // A policy may allow reading the existing cache but deny refreshing it.
            if (!(e is DBusError.ACCESS_DENIED) && DBusError.get_remote_error (e) != NAME + ".Denied") throw e;
            refresh = UpdateState.CACHED;
        }
        if (refresh != UpdateState.FRESH && refresh != UpdateState.CACHED)
            return new UpdateReport (refresh);

        var result = yield transaction ("GetUpdates", new Variant ("(t)", FILTER_NONE));
        if (result != UpdateState.FRESH) return new UpdateReport (result);
        var list = new GenericArray<PackageUpdate> ();
        packages.foreach ((id, item) => list.add (item));
        list.sort ((a, b) => a.security != b.security ? (a.security ? -1 : 1) : strcmp (a.name, b.name));
        var report = new UpdateReport (refresh);
        report.packages = list.data;
        return report;
    }

    private bool add_package (Variant p) {
        if (!p.is_of_type (new VariantType ("(uss)"))) return false;
        uint info;
        string id, summary;
        p.get ("(uss)", out info, out id, out summary);
        var parts = id.split (";");
        if (parts.length != 4 || parts[0].strip () == "" || parts[1].strip () == "") return false;
        var item = new PackageUpdate ();
        item.id = id;
        item.name = parts[0];
        item.version = parts[1];
        item.summary = summary;
        item.security = (info & 0xffff) == INFO_SECURITY;
        if (item.security || !packages.contains (id)) packages[id] = item;
        return true;
    }

    private async UpdateState transaction (string method, Variant args) throws Error {
        var reply = yield bus.call (NAME, ROOT, NAME, "CreateTransaction", null,
            new VariantType ("(o)"), DBusCallFlags.NONE, 30000, stop);
        string tx;
        reply.get ("(o)", out tx);
        bool finished = false;
        bool waiting = false;
        UpdateState state = UpdateState.FRESH;
        SourceFunc resume = transaction.callback;
        var sub = bus.signal_subscribe (NAME, TRANSACTION, null, tx, null, DBusSignalFlags.NONE,
            (c, sender, path, iface, name, p) => {
                if (finished) return;
                if (name == "Package" && method == "GetUpdates" && !add_package (p))
                    state = UpdateState.FAILED;
                if (name == "ErrorCode") {
                    uint code = p.is_of_type (new VariantType ("(us)")) ? p.get_child_value (0).get_uint32 () : 0;
                    if (code == NO_NETWORK) state = UpdateState.OFFLINE;
                    else if (code == NOT_AUTHORIZED && method == "RefreshCache") state = UpdateState.CACHED;
                    else state = UpdateState.FAILED;
                }
                if (name == "Finished") {
                    if (state == UpdateState.FRESH && (!p.is_of_type (new VariantType ("(uu)")) ||
                            p.get_child_value (0).get_uint32 () != EXIT_SUCCESS))
                        state = UpdateState.FAILED;
                    finished = true;
                    // Finished can arrive before the method's reply. Resume exactly once.
                    if (waiting) resume ();
                }
            });
        var cancel = new CancellableSource (stop);
        cancel.set_callback (() => {
            if (waiting) resume ();
            return Source.REMOVE;
        });
        cancel.attach (MainContext.get_thread_default ());
        try {
            yield bus.call (NAME, tx, TRANSACTION, "SetHints",
                new Variant ("(^as)", new string[] { "interactive=false" }), null, DBusCallFlags.NONE, 30000, stop);
            yield bus.call (NAME, tx, TRANSACTION, method, args, null, DBusCallFlags.NONE, -1, stop);
            if (!finished && !stop.is_cancelled ()) {
                waiting = true;
                yield;
                waiting = false;
            }
            stop.set_error_if_cancelled ();
            return state;
        } finally {
            cancel.destroy ();
            bus.signal_unsubscribe (sub);
            if (!finished && stop.is_cancelled ()) cancel_transaction (tx);
        }
    }

    // Hold the connection until the request reaches the service. The transaction
    // may have finished independently while cancellation was in flight.
    private void cancel_transaction (string tx) {
        bus.call.begin (NAME, tx, TRANSACTION, "Cancel", null, null, DBusCallFlags.NO_AUTO_START, 5000, null,
            (obj, res) => { try { bus.call.end (res); } catch (Error e) { } });
    }
}

}
