// SPDX-License-Identifier: GPL-3.0-or-later
// Official alerts from the United States' National Weather Service (api.weather.gov), and the file each place's are kept
// in. The service looks after the United States and its territories, and some Pacific islands. It needs no account or
// key. A request carries the place's coordinates rounded to two decimals, and a place far outside is never sent.
namespace Weather {

public class AlertService : Object {
    public const string SERVER = "https://api.weather.gov";
    /// The program's name alone. The service asks for nothing more.
    public const string AGENT = "CrimsonWeather/1.0";
    private const string WHO = "the National Weather Service";

    private Soup.Session session;
    private string server;

    /// `server`: the tests' stand-in.
    public AlertService (string server = SERVER) {
        this.server = server;
        session = new Soup.Session ();
        session.user_agent = AGENT;
        session.timeout = 30;
    }

    /// Whether the service could look after a place: from American Samoa to Alaska, and from Palau east to the Virgin
    /// Islands. Much else is inside, and there the service itself says that it doesn't.
    public static bool near (Place p) {
        return p.latitude >= -16 && p.latitude <= 73 && (p.longitude >= 130 || p.longitude <= -63);
    }

    public static string url (string server, Place p) {
        return "%s/alerts/active?status=actual&point=%s,%s".printf (server, Units.decimal (p.latitude, 2), Units.decimal (p.longitude, 2));
    }

    /// The alerts in force for a place, as the service sent them, or null when it doesn't look after the place.
    public async string? alerts (Place p, Cancellable? cancel = null) throws Error {
        if (!near (p)) return null;
        uint code;
        var body = yield Web.get (session, url (server, p), WHO, cancel, out code);
        if (code == 400 && outside (body)) return null;
        OpenMeteo.check (code, body, WHO);
        return body;
    }

    /// {"title": "Invalid Parameter", "detail": "Parameter \"point\" is invalid: out of bounds"}
    private static bool outside (string body) {
        try {
            var parser = new Json.Parser ();
            parser.load_from_data (body, -1);
            var root = parser.get_root ();
            return root != null && root.get_node_type () == Json.NodeType.OBJECT
                && "out of bounds" in root.get_object ().get_string_member_with_default ("detail", "");
        } catch (Error e) { return false; }
    }
}

/// The last alerts of each place (~/.cache/crimson-weather/alerts-LAT_LON.json): {"Fetched": Unix seconds, "Place": as
/// places.json has it, "Covered": whether the service looks after the place, "Alerts": its answer as it came, or null}.
/// Other programs may read these files (README.md, "Files").
public class AlertCache : Object {
    private string folder;

    public AlertCache (string folder) { this.folder = folder; }

    public string path_for (Place p) { return Path.build_filename (folder, "alerts-" + p.key + ".json"); }

    /// `body`: the service's answer, or null for a place it doesn't look after.
    public void save (Place p, string? body, int64 fetched) throws Error {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Fetched"); b.add_int_value (fetched);
        b.set_member_name ("Place"); p.build (b);
        b.set_member_name ("Covered"); b.add_boolean_value (body != null);
        b.set_member_name ("Alerts");
        if (body != null) b.add_value (Json.from_string (body)); else b.add_null_value ();
        b.end_object ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        DirUtils.create_with_parents (folder, 0700);
        FileUtils.set_contents (path_for (p), g.to_data (null));
    }

    public Alerts? load (Place p) { return Alerts.load (path_for (p)); }

    public void forget (Place p) { FileUtils.remove (path_for (p)); }
}

}
