// SPDX-License-Identifier: GPL-3.0-or-later
namespace CrimsonLogin {

/// Someone already signed in on this computer's screen: a logind session the login screen can switch to
/// instead of starting a second one for the same person.
public class SignedIn : Object {
    public string id;
    public string user;
    public string seat;
    public string kind;        // logind's Type: wayland, x11, tty…
    public string state;       // online, active or closing
    public uint vt;
    public bool remote;
    public bool locked;
    public uint64 since;       // microseconds since 1970 (logind's Timestamp)
    public string session_class;

    public SignedIn (string id, string user, string seat = "seat0", string kind = "wayland", uint vt = 1,
                     bool locked = true, uint64 since = 0, string state = "online", bool remote = false,
                     string session_class = "user") {
        this.id = id;
        this.user = user;
        this.seat = seat;
        this.kind = kind;
        this.vt = vt;
        this.locked = locked;
        this.since = since;
        this.state = state;
        this.remote = remote;
        this.session_class = session_class;
    }

    public bool graphical { get { return kind == "wayland" || kind == "x11"; } }
}

/// Who is signed in (logind's sessions), and switching to them. Switching is logind's ActivateSession, which
/// changes to their console: their own lock screen then asks for their password, so the login screen never
/// unlocks anyone's desktop itself.
namespace Seats {

    /// A session counts when it is a person's (not a greeter's), here at this seat rather than over the network,
    /// on a console that can be switched to, and not ending.
    public bool counts (SignedIn s, string seat) {
        return s.session_class == "user" && !s.remote && s.seat == seat && s.vt > 0 && s.state != "closing";
    }

    /// One session per person: a desktop over a text console, then the newest.
    public HashTable<string, SignedIn> by_user (GenericArray<SignedIn> all, string seat) {
        var map = new HashTable<string, SignedIn> (str_hash, str_equal);
        for (int i = 0; i < all.length; i++) {
            var s = all[i];
            if (!counts (s, seat)) continue;
            var had = map.get (s.user);
            if (had == null || (s.graphical && !had.graphical) || (s.graphical == had.graphical && s.since > had.since))
                map.insert (s.user, s);
        }
        return map;
    }

    /// "Signed in since 9:14 AM", "since yesterday", "since Tuesday", "since 3 December".
    public string since_label (uint64 since, DateTime now, bool h24 = false) {
        if (since == 0) return "Signed in";
        var at = new DateTime.from_unix_local ((int64) (since / 1000000));
        var today = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
        if (at.compare (today) >= 0) return "Signed in since " + at.format (h24 ? "%H:%M" : "%-l:%M %p");
        var days = (today.difference (at) / TimeSpan.DAY) + 1;
        if (days <= 1) return "Signed in since yesterday";
        if (days < 7) return "Signed in since " + at.format ("%A");
        return "Signed in since %d %s".printf (at.get_day_of_month (), at.format ("%B"));
    }

    /// The seat this login screen is on (greetd sets XDG_SEAT through pam_systemd), else seat0.
    public string own_seat () {
        var s = Environment.get_variable ("XDG_SEAT");
        return s != null && s.length > 0 ? s : "seat0";
    }

    /// Everyone's sessions, from logind on the system bus.
    public async GenericArray<SignedIn> list (DBusConnection bus) throws Error {
        var all = new GenericArray<SignedIn> ();
        var r = yield bus.call ("org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                                "ListSessions", null, new VariantType ("(a(susso))"), DBusCallFlags.NONE, 5000);
        var iter = r.get_child_value (0).iterator ();
        Variant? row;
        while ((row = iter.next_value ()) != null) {
            string id, user, seat, path;
            uint32 uid;
            row.get ("(susso)", out id, out uid, out user, out seat, out path);
            try {
                var p = yield bus.call ("org.freedesktop.login1", path, "org.freedesktop.DBus.Properties", "GetAll",
                                        new Variant ("(s)", "org.freedesktop.login1.Session"),
                                        new VariantType ("(a{sv})"), DBusCallFlags.NONE, 5000);
                var props = p.get_child_value (0);
                all.add (new SignedIn (id, user, seat,
                                       str (props, "Type"), uint_of (props, "VTNr"), bool_of (props, "LockedHint"),
                                       time_of (props, "Timestamp"), str (props, "State"), bool_of (props, "Remote"),
                                       str (props, "Class")));
            } catch (Error e) { /* a session that ended while we asked */ }
        }
        return all;
    }

    private string str (Variant props, string key) {
        var v = props.lookup_value (key, VariantType.STRING);
        return v != null ? v.get_string () : "";
    }

    private uint uint_of (Variant props, string key) {
        var v = props.lookup_value (key, VariantType.UINT32);
        return v != null ? v.get_uint32 () : 0;
    }

    private bool bool_of (Variant props, string key) {
        var v = props.lookup_value (key, VariantType.BOOLEAN);
        return v != null && v.get_boolean ();
    }

    private uint64 time_of (Variant props, string key) {
        var v = props.lookup_value (key, VariantType.UINT64);
        return v != null ? v.get_uint64 () : 0;
    }

    /// Changes to someone's console (polkit's org.freedesktop.login1.chvt, which an active login screen has).
    public async void activate (DBusConnection bus, string id) throws Error {
        yield bus.call ("org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                        "ActivateSession", new Variant ("(s)", id), null, DBusCallFlags.NONE, 5000);
    }

    /// Stops the login screen that a switch brought up on a spare console (crimson-greeter-switch@.service), once
    /// nobody needs it. Its polkit rule lets only the greeter user stop only those units.
    public async void stop_unit (DBusConnection bus, string unit) throws Error {
        yield bus.call ("org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager",
                        "StopUnit", new Variant ("(ss)", unit, "replace"), null, DBusCallFlags.NONE, 5000);
    }

    /// The only units a login screen may stop: crimson-greeter-switch@VT-SESSION.service.
    public bool is_switch_unit (string unit) {
        return Regex.match_simple ("^crimson-greeter-switch@[0-9]+-[A-Za-z0-9]+\\.service$", unit);
    }

    /// The preview's sessions: CRIMSON_GREETER_DEMO_SIGNED_IN=rosa,karl shows those people as signed in.
    public GenericArray<SignedIn> demo (string? names, DateTime now) {
        var all = new GenericArray<SignedIn> ();
        if (names == null) return all;
        int n = 0;
        foreach (var raw in names.split (",")) {
            var name = raw.strip ();
            if (name.length == 0) continue;
            var since = now.add_minutes (-(97 + 211 * n)).to_unix () * 1000000;
            all.add (new SignedIn ("demo%d".printf (n), name, "seat0", "wayland", (uint) (2 + n), true, (uint64) since));
            n++;
        }
        return all;
    }
}

}
