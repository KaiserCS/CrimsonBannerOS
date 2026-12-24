// SPDX-License-Identifier: GPL-3.0-or-later
// The keyboards and time zones to choose from, read from the system's own lists (XKB's base.lst, tzdata's
// zone1970.tab), never looked up online. No GTK here: test/unit.vala checks the reading.
namespace Installer {

public class Choice : Object {
    public string id;      // "us", "de:nodeadkeys", "America/Chicago"
    public string label;   // "English (US)", "Chicago (America)"
    public Choice (string id, string label) { this.id = id; this.label = label; }
}

/// A time zone, and where its city is.
public class Zone : Choice {
    public string city;
    public double latitude = 0;
    public double longitude = 0;
    public bool placed = false;       // UTC is nowhere in particular
    public Zone (string id, string label, string city) { base (id, label); this.city = city; }
}

namespace Regions {
    /// What glibc says a locale is, from the head of its definition: "German (Germany)", or null.
    public string? locale_name (string definition) {
        string language = "", territory = "";
        foreach (var raw in definition.split ("\n", 80)) {
            var line = raw.strip ();
            if (line.has_prefix ("END LC_IDENTIFICATION")) break;
            if (language == "" && line.has_prefix ("language")) language = quoted (line);
            else if (territory == "" && line.has_prefix ("territory")) territory = quoted (line);
        }
        if (language == "") return null;
        return territory == "" ? language : "%s (%s)".printf (language, territory);
    }

    string quoted (string line) {
        int a = line.index_of_char ('"'), b = line.last_index_of_char ('"');
        return a >= 0 && b > a ? line.substring (a + 1, b - a - 1).strip () : "";
    }

    // "de_DE.UTF-8" as people say it; its own name where glibc's definitions aren't here or two would read the same
    void name_locales (GenericArray<Choice> list, string folder) {
        var seen = new GenericSet<string> (str_hash, str_equal);
        foreach (var c in list) {
            string text;
            try { FileUtils.get_contents (Path.build_filename (folder, c.id.replace (".UTF-8", "")), out text); }
            catch (FileError e) { seen.add (c.label); continue; }
            var name = text.validate () ? locale_name (text) : null;
            if (name == null) continue;
            c.label = seen.contains (name) ? "%s, %s".printf (name, c.id) : name;
            seen.add (c.label);
        }
    }

    public GenericArray<Choice> locales (string definitions, string folder = "/usr/share/i18n/locales") {
        var list = new GenericArray<Choice> ();
        list.add (new Choice ("en_US.UTF-8", "en_US.UTF-8"));
        foreach (var raw in definitions.split ("\n")) {
            var line = raw.strip ();
            if (line.has_prefix ("#")) line = line.substring (1).strip ();
            var fields = line.replace ("\t", " ").split (" ", 2);
            if (fields.length == 2 && fields[0].contains (".UTF-8") && fields[1].strip () == "UTF-8" &&
                find (list, fields[0]) < 0) list.add (new Choice (fields[0], fields[0]));
        }
        name_locales (list, folder);
        var first = list[0];
        list.remove_index (0);
        list.sort ((a, b) => strcmp (a.label.collate_key (), b.label.collate_key ()));
        list.insert (0, first);
        return list;
    }

    /// XKB's layouts and their variants, from base.lst's "! layout" and "! variant" sections, in its own order
    /// (layouts sorted by name, each followed by its variants).
    public GenericArray<Choice> keyboards (string base_lst) {
        var layouts = new GenericArray<Choice> ();
        var variants = new HashTable<string, GenericArray<Choice>> (str_hash, str_equal);
        string section = "";
        foreach (var raw in base_lst.split ("\n")) {
            var line = raw.strip ();
            if (line == "") continue;
            if (line.has_prefix ("!")) { section = line.substring (1).strip (); continue; }
            int sp = line.index_of_char (' ');
            if (sp < 0) continue;
            var key = line.substring (0, sp);
            var desc = line.substring (sp).strip ();
            if (section == "layout") {
                layouts.add (new Choice (key, desc));
            } else if (section == "variant") {
                // "nodeadkeys      de: German (no dead keys)"
                int colon = desc.index_of (": ");
                if (colon < 0) continue;
                var layout = desc.substring (0, colon);
                var list = variants.lookup (layout);
                if (list == null) { list = new GenericArray<Choice> (); variants.insert (layout, list); }
                list.add (new Choice (layout + ":" + key, desc.substring (colon + 2)));
            }
        }
        layouts.sort ((a, b) => strcmp (a.label.collate_key (), b.label.collate_key ()));
        var all = new GenericArray<Choice> ();
        foreach (var l in layouts) {
            all.add (l);
            var v = variants.lookup (l.id);
            if (v != null) foreach (var c in v) all.add (c);
        }
        return all;
    }

    /// The time zones in zone1970.tab (one per region of the world that has kept the same clock since 1970), as
    /// "Chicago (America)", sorted by city, with UTC first.
    public GenericArray<Choice> timezones (string zone_tab) {
        var list = new GenericArray<Choice> ();
        foreach (var raw in zone_tab.split ("\n")) {
            if (raw.has_prefix ("#") || raw.strip () == "") continue;
            var f = raw.split ("\t");
            if (f.length < 3) continue;
            var id = f[2];
            int slash = id.last_index_of_char ('/');
            if (slash < 0) continue;
            var city = id.substring (slash + 1).replace ("_", " ");
            var region = id.substring (0, id.index_of_char ('/')).replace ("_", " ");
            var zone = new Zone (id, "%s (%s)".printf (city, region), city);
            zone.placed = place (f[1], out zone.latitude, out zone.longitude);
            list.add (zone);
        }
        list.sort ((a, b) => strcmp (a.label.collate_key (), b.label.collate_key ()));
        list.insert (0, new Zone ("UTC", "UTC (no time zone)", "UTC"));
        return list;
    }

    /// zone1970.tab's "+4151-08739" (degrees and minutes) or "+404251-0740023" (and seconds), in degrees.
    public bool place (string text, out double latitude, out double longitude) {
        latitude = longitude = 0;
        int cut = int.max (text.last_index_of_char ('+'), text.last_index_of_char ('-'));
        if (cut < 5) return false;
        return degrees (text.substring (0, cut), 2, out latitude) && degrees (text.substring (cut), 3, out longitude);
    }

    bool degrees (string text, int wide, out double value) {
        value = 0;
        var digits = text.substring (1);
        if (digits.length != wide + 2 && digits.length != wide + 4) return false;
        for (int i = 0; i < digits.length; i++) if (!digits[i].isdigit ()) return false;
        value = int.parse (digits.substring (0, wide)) + int.parse (digits.substring (wide, 2)) / 60.0;
        if (digits.length == wide + 4) value += int.parse (digits.substring (wide + 2, 2)) / 3600.0;
        if (text[0] == '-') value = -value;
        return true;
    }

    /// The time zone whose city is nearest a place on the map, going round the world where that's shorter; -1 for none.
    public int nearest (GenericArray<Choice> zones, double latitude, double longitude) {
        int best = -1;
        double least = double.MAX;
        for (int i = 0; i < zones.length; i++) {
            var z = zones[i] as Zone;
            if (z == null || !z.placed) continue;
            double across = Math.fabs (z.longitude - longitude);
            if (across > 180) across = 360 - across;
            across *= Math.cos ((z.latitude + latitude) / 2 * Math.PI / 180);
            double down = z.latitude - latitude, far = across * across + down * down;
            if (far < least) { least = far; best = i; }
        }
        return best;
    }

    public int find (GenericArray<Choice> list, string id) {
        for (int i = 0; i < list.length; i++) if (list[i].id == id) return i;
        return -1;
    }

    /// The live system's own time zone (what /etc/localtime points to), or UTC.
    public string current_timezone () {
        try {
            var target = FileUtils.read_link ("/etc/localtime");
            int i = target.index_of ("zoneinfo/");
            if (i >= 0) return target.substring (i + 9);
        } catch (FileError e) { }
        return "UTC";
    }

    public GenericArray<Choice> read_keyboards () {
        string text;
        try { FileUtils.get_contents ("/usr/share/X11/xkb/rules/base.lst", out text); }
        catch (FileError e) { var l = new GenericArray<Choice> (); l.add (new Choice ("us", "English (US)")); return l; }
        return keyboards (text);
    }

    public GenericArray<Choice> read_timezones () {
        string text;
        try { FileUtils.get_contents ("/usr/share/zoneinfo/zone1970.tab", out text); }
        catch (FileError e) { var l = new GenericArray<Choice> (); l.add (new Zone ("UTC", "UTC (no time zone)", "UTC")); return l; }
        return timezones (text);
    }
}

}
