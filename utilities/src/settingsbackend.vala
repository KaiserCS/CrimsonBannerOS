// SPDX-License-Identifier: GPL-3.0-or-later
// No GTK dependency: transport, confirmed state and write policy are independently testable.
namespace SettingsCore {
    public errordomain BackendError { BUSY, UNAVAILABLE, INVALID, REJECTED }

    public abstract class Transport : Object {
        public abstract async HashTable<string, string> read () throws Error;
        public abstract async void write (string key, string value) throws Error;
    }

    public class ShellTransport : Transport {
        private const string NAME = "org.redstaros.Shell";
        private const string PATH = "/org/redstaros/Shell";
        private string? owner;
        private string? pending_owner;
        private async string resolve (DBusConnection bus) throws Error {
            var reply = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus",
                "org.freedesktop.DBus", "GetNameOwner", new Variant ("(s)", NAME),
                new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 3000);
            return reply.get_child_value (0).dup_string ();
        }
        public override async HashTable<string, string> read () throws Error {
            var bus = yield Bus.get (BusType.SESSION);
            string? expected = pending_owner;
            pending_owner = null;
            string target = yield resolve (bus);
            if (expected != null && target != expected)
                throw new BackendError.UNAVAILABLE ("Shell changed before verification");
            var reply = yield bus.call (target, PATH, NAME, "GetSettings", null,
                new VariantType ("(a{ss})"), DBusCallFlags.NO_AUTO_START, 3000);
            if ((yield resolve (bus)) != target)
                throw new BackendError.UNAVAILABLE ("Shell changed during read");
            var result = new HashTable<string, string> (str_hash, str_equal);
            var iter = reply.get_child_value (0).iterator ();
            string key, value;
            while (iter.next ("{ss}", out key, out value)) result.insert (key, value);
            owner = target;
            return result;
        }
        public override async void write (string key, string value) throws Error {
            var bus = yield Bus.get (BusType.SESSION);
            string target = yield resolve (bus);
            if (owner != target) throw new BackendError.UNAVAILABLE ("Shell changed; refresh first");
            yield bus.call (target, PATH, NAME, "SetSetting", new Variant ("(ss)", key, value),
                null, DBusCallFlags.NO_AUTO_START, 3000);
            if ((yield resolve (bus)) != target)
                throw new BackendError.UNAVAILABLE ("Shell changed during write");
            pending_owner = target;
        }
    }

    // Sample mode never contacts the desktop or writes files.
    public class MemoryTransport : Transport {
        private HashTable<string, string> data = new HashTable<string, string> (str_hash, str_equal);
        public MemoryTransport () {
            data.insert ("Theme", "Dark");
            data.insert ("Accent", "#C8102E");
            data.insert ("UiScale", "1");
            data.insert ("HighContrast", "false");
            data.insert ("ReduceMotion", "false");
            data.insert ("Sounds", "true");
        }
        public override async HashTable<string, string> read () throws Error {
            var copy = new HashTable<string, string> (str_hash, str_equal);
            data.foreach ((key, value) => copy.insert (key, value));
            return copy;
        }
        public override async void write (string key, string value) throws Error {
            data.insert (key, value);
        }
    }

    public class Backend : Object {
        private Transport transport;
        private HashTable<string, string> values = new HashTable<string, string> (str_hash, str_equal);
        public bool busy { get; private set; default = false; }
        public bool known { get; private set; default = false; }

        public Backend (Transport transport) { this.transport = transport; }

        public string? get_value (string key) { return known ? values.lookup (key) : null; }

        public static bool valid (string key, string value) {
            switch (key) {
            case "Theme": return value == "Dark" || value == "Light" || value == "System";
            case "Accent":
                return value in new string[] {"#C8102E", "#0078D4", "#107C10", "#D83B01", "#744DA9", "#00828A", "#5D5A58"};
            case "UiScale": return value in new string[] {"1", "1.25", "1.5", "1.75", "2"};
            case "HighContrast": case "ReduceMotion": case "Sounds":
                return value == "true" || value == "false";
            default: return false;
            }
        }

        public async void refresh () throws Error {
            if (busy) throw new BackendError.BUSY ("Operation in progress");
            busy = true;
            known = false;
            try {
                values = yield transport.read ();
                known = true;
            } finally { busy = false; }
        }

        public async void change (string key, string value) throws Error {
            if (busy) throw new BackendError.BUSY ("Operation in progress");
            if (!known || !values.contains (key))
                throw new BackendError.UNAVAILABLE ("Refresh settings first");
            if (!valid (key, value)) throw new BackendError.INVALID ("Unsupported setting or value");
            busy = true;
            known = false;
            try {
                yield transport.write (key, value);
                values = yield transport.read ();
                known = true;
                if (values.lookup (key) != value)
                    throw new BackendError.REJECTED ("Shell did not confirm the requested value");
            } finally { busy = false; }
        }
    }
}
