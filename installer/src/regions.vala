// SPDX-License-Identifier: GPL-3.0-or-later
// The keyboards and time zones to choose from, read from the system's own lists (XKB's base.lst, tzdata's
// zone1970.tab), never looked up online. No GTK here: test/unit.vala checks the reading.
namespace Installer {

public class Choice : Object {
    public string id;      // "us", "de:nodeadkeys", "America/Chicago"
    public string label;   // "English (US)", "Chicago (America)"
    public Choice (string id, string label) { this.id = id; this.label = label; }
}

namespace Regions {
    public GenericArray<Choice> locales (string definitions) {
        var list = new GenericArray<Choice> ();
        list.add (new Choice ("en_US.UTF-8", "en_US.UTF-8"));
        foreach (var raw in definitions.split ("\n")) {
            var line = raw.strip ();
            if (line.has_prefix ("#")) line = line.substring (1).strip ();
            var fields = line.replace ("\t", " ").split (" ", 2);
            if (fields.length == 2 && fields[0].contains (".UTF-8") && fields[1].strip () == "UTF-8" &&
                find (list, fields[0]) < 0) list.add (new Choice (fields[0], fields[0]));
        }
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
            list.add (new Choice (id, "%s (%s)".printf (city, region)));
        }
        list.sort ((a, b) => strcmp (a.label.collate_key (), b.label.collate_key ()));
        list.insert (0, new Choice ("UTC", "UTC (no time zone)"));
        return list;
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
        catch (FileError e) { var l = new GenericArray<Choice> (); l.add (new Choice ("UTC", "UTC (no time zone)")); return l; }
        return timezones (text);
    }
}

}
