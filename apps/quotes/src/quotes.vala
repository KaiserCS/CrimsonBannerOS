// SPDX-License-Identifier: GPL-3.0-or-later
// The quotations (data/quotes.json, compiled in) and which one is a day's. Everything is on the computer and nothing is
// written: the day alone decides, so everyone has the same quotation on the same day. No GTK here.
namespace Quotes {

public errordomain QuotesError { BAD_FILE }

public class Person : Object {
    public string name = "";
    public string years = "";
    public string about = "";
}

public class Quote : Object {
    public string text = "";
    public Person by;
    public string title = "";
    public int year;                // 0: written over several years, so not given
    public string url = "";

    /// Where it's from, as it's shown: "On Practice, 1937".
    public string source () {
        return year > 0 ? "%s, %d".printf (title, year) : title;
    }

    /// The quotation as it's copied: in quotation marks, with who, where from and the page it's on.
    public string to_text () {
        // marks inside the quotation become single ones
        var inner = text.replace ("“", "‘").replace ("”", "’");
        return "“%s”\n— %s, %s\n%s".printf (inner, by.name, source (), url);
    }
}

public class Collection : Object {
    /// In the order they come round.
    public GenericArray<Quote> items = new GenericArray<Quote> ();

    /// The quotations that come with the app.
    public static Collection built_in () throws Error {
        var bytes = resources_lookup_data ("/org/redstaros/Quotes/quotes.json", ResourceLookupFlags.NONE);
        return parse ((string) bytes.get_data ());
    }

    public static Collection parse (string json) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json);
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new QuotesError.BAD_FILE ("not a list of quotations");
        var o = root.get_object ();
        if (!o.has_member ("people") || !o.has_member ("works")) throw new QuotesError.BAD_FILE ("no people or no works");
        var people = new HashTable<string, Person> (str_hash, str_equal);
        o.get_object_member ("people").foreach_member ((all, key, node) => {
            var m = node.get_object ();
            var one = new Person ();
            one.name = m.get_string_member_with_default ("name", "");
            one.years = m.get_string_member_with_default ("years", "");
            one.about = m.get_string_member_with_default ("about", "");
            people.insert (key, one);
        });
        var keys = new GenericArray<string> ();                          // in the order they first appear
        var each = new HashTable<string, GenericArray<Quote>> (str_hash, str_equal);
        var works = o.get_array_member ("works");
        for (uint i = 0; i < works.get_length (); i++) {
            var w = works.get_object_element (i);
            var key = w.get_string_member_with_default ("by", "");
            var by = people.lookup (key);
            if (by == null) throw new QuotesError.BAD_FILE ("“%s” isn't among the people", key);
            if (!each.contains (key)) { keys.add (key); each.insert (key, new GenericArray<Quote> ()); }
            var quotes = w.get_array_member ("quotes");
            for (uint j = 0; j < quotes.get_length (); j++) {
                var q = new Quote ();
                q.text = quotes.get_string_element (j);
                q.by = by;
                q.title = w.get_string_member_with_default ("title", "");
                q.year = (int) w.get_int_member_with_default ("year", 0);
                q.url = w.get_string_member_with_default ("url", "");
                each.lookup (key).add (q);
            }
        }
        var c = new Collection ();
        c.items = spread (keys, each);
        if (c.items.length == 0) throw new QuotesError.BAD_FILE ("no quotations");
        return c;
    }

    private class Place : Object {
        public double at;
        public Quote quote;
    }

    // Each person's quotations evenly over the whole round, starting a little apart, so no one speaks for days on end
    private static GenericArray<Quote> spread (GenericArray<string> keys, HashTable<string, GenericArray<Quote>> each) {
        var places = new GenericArray<Place> ();
        for (int k = 0; k < keys.length; k++) {
            var theirs = each.lookup (keys[k]);
            double start = ((k + 1) * 0.6180339887) % 1.0;
            for (int i = 0; i < theirs.length; i++) {
                var p = new Place ();
                p.at = (i + start) / theirs.length;
                p.quote = theirs[i];
                places.add (p);
            }
        }
        places.sort ((a, b) => a.at < b.at ? -1 : a.at > b.at ? 1 : 0);
        var list = new GenericArray<Quote> ();
        foreach (var p in places.data) list.add (p.quote);
        return list;
    }

    /// The day's quotation: each comes once before any comes again.
    public Quote for_day (DateTime day) {
        var d = Date ();
        d.set_dmy ((DateDay) day.get_day_of_month (), (DateMonth) day.get_month (), (DateYear) day.get_year ());
        return items[(int) (d.get_julian () % items.length)];
    }
}

}
