// SPDX-License-Identifier: GPL-3.0-or-later
// Official weather alerts, read from the National Weather Service's JSON (nws.vala fetches it) and from the file Weather
// keeps them in. Voice Assistant reads that file with this code too. No GTK or network here.
namespace Weather {

public errordomain AlertError { BAD }

/// One alert, in the words of the service that issued it.
public class Alert : Object {
    public string id = "";
    /// "Winter Storm Warning".
    public string event = "";
    /// "Extreme", "Severe", "Moderate", "Minor" or "" when the service doesn't say.
    public string severity = "";
    public string area = "";
    public string sender = "";
    public string description = "";
    public string instruction = "";
    /// These keep the place's own offset. Null when the service gave none.
    public DateTime? onset;
    public DateTime? ends;
    /// When the message runs out, which isn't when the weather does.
    public DateTime? expires;

    public bool over (int64 now) {
        var end = ends ?? expires;
        return end != null && end.to_unix () <= now;
    }

    internal int rank {
        get {
            switch (severity) {
            case "Extreme": return 0;
            case "Severe": return 1;
            case "Moderate": return 2;
            case "Minor": return 3;
            default: return 4;
            }
        }
    }

    /// "until 5:00 AM", "from tomorrow 1:00 PM until Thursday 4:00 PM", on the place's clock; "" when nothing is known.
    public string when (int64 now, bool h24) {
        var text = "";
        if (onset != null && onset.to_unix () > now) text = "from " + moment (onset, now, h24);
        if (ends != null) text += (text != "" ? " " : "") + "until " + moment (ends, now, h24);
        return text;
    }

    private static string moment (DateTime t, int64 now, bool h24) {
        var today = new DateTime.from_unix_utc (now).to_timezone (t.get_timezone ());
        if (t.difference (today) > 6 * TimeSpan.DAY) return "%s, %s".printf (t.format ("%-d %B"), Clock.time (t, h24));
        var day = Clock.day (t, today);
        if (day == "Today") return Clock.time (t, h24);
        return "%s %s".printf (day == "Tomorrow" ? "tomorrow" : day, Clock.time (t, h24));
    }

    /// The service breaks its lines at 69 characters. This joins them again, leaving paragraphs, lists and tables.
    public static string flow (string text) {
        var sb = new StringBuilder ();
        var before = "";
        foreach (var raw in text.replace ("\r", "").strip ().split ("\n")) {
            var line = raw.chomp ();
            bool own = line == "" || before == "" || line[0] == ' ' || line[0] == '-' || line[0] == '*' || line[0] == '.'
                || "  " in line || "  " in before;
            if (sb.len > 0) sb.append (own ? "\n" : " ");
            sb.append (line);
            before = line;
        }
        return sb.str;
    }
}

/// What the service had for one place when it was asked.
public class Alerts : Object {
    public int64 fetched;
    /// False when the service doesn't look after the place, so having no alerts says nothing about its weather.
    public bool covered = true;
    /// The gravest first.
    public GenericArray<Alert> items = new GenericArray<Alert> ();

    public static Alerts parse (string json) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json, -1);
        if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT)
            throw new AlertError.BAD ("The alerts couldn't be read.");
        return from_object (p.get_root ().get_object ());
    }

    public static Alerts from_object (Json.Object o) throws AlertError {
        // an answer without the list isn't an answer with none in it
        if (!o.has_member ("features") || o.get_member ("features").get_node_type () != Json.NodeType.ARRAY)
            throw new AlertError.BAD ("The alerts couldn't be read.");
        var all = new Alerts ();
        foreach (var n in o.get_array_member ("features").get_elements ()) {
            var p = n.get_node_type () == Json.NodeType.OBJECT ? n.get_object ().get_member ("properties") : null;
            if (p == null || p.get_node_type () != Json.NodeType.OBJECT)
                throw new AlertError.BAD ("The alerts couldn't be read.");
            var d = p.get_object ();
            var a = new Alert ();
            a.event = text (d, "event").strip ();
            if (a.event == "") throw new AlertError.BAD ("The alerts couldn't be read.");
            // tests and exercises go through the same service
            if (text (d, "status") != "Actual" || text (d, "messageType") == "Cancel") continue;
            a.id = text (d, "id");
            a.severity = text (d, "severity");
            if (a.severity == "Unknown") a.severity = "";
            a.area = text (d, "areaDesc");
            a.sender = text (d, "senderName");
            a.description = text (d, "description");
            a.instruction = text (d, "instruction");
            a.onset = time (d, "onset");
            a.ends = time (d, "ends");
            a.expires = time (d, "expires");
            all.items.add (a);
        }
        all.items.sort_with_data ((a, b) => {
            if (a.rank != b.rank) return a.rank - b.rank;
            int64 x = a.onset != null ? a.onset.to_unix () : 0, y = b.onset != null ? b.onset.to_unix () : 0;
            return x < y ? -1 : x > y ? 1 : strcmp (a.id, b.id);
        });
        return all;
    }

    /// The alerts Weather kept in a file (nws.vala, AlertCache). Null when there are none kept, or they can't be read.
    public static Alerts? load (string path) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) return null;
            var o = p.get_root ().get_object ();
            var fetched = o.get_member ("Fetched");
            var covered = o.get_member ("Covered");
            if (fetched == null || fetched.get_value_type () != typeof (int64)
                || covered == null || covered.get_value_type () != typeof (bool)) return null;
            Alerts a;
            if (covered.get_boolean ()) {
                var answer = o.get_member ("Alerts");
                if (answer == null || answer.get_node_type () != Json.NodeType.OBJECT) return null;
                a = from_object (answer.get_object ());
            } else {
                a = new Alerts ();
                a.covered = false;
            }
            a.fetched = fetched.get_int ();
            return a;
        } catch (Error e) { return null; }
    }

    /// Those that aren't over.
    public GenericArray<Alert> active (int64 now) {
        var list = new GenericArray<Alert> ();
        for (int i = 0; i < items.length; i++) if (!items[i].over (now)) list.add (items[i]);
        return list;
    }

    private static string text (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }

    private static DateTime? time (Json.Object o, string name) {
        var t = text (o, name);
        return t != "" ? new DateTime.from_iso8601 (t, null) : null;
    }
}

}
