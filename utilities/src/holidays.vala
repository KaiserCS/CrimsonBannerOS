// SPDX-License-Identifier: GPL-3.0-or-later
// The holidays Calendar, the clock's sidebar and Start's Calendar tile show, worked out for any year rather than
// stored. GLib only: the shell builds this file too (shell/meson.build copies it), and both unit tests check it.
//
// Chosen by the head (15 Dec 2026): the U.S. federal holidays (5 U.S.C. 6103), with Indigenous Peoples' Day for the
// second Monday of October; workers' days, including days for particular groups of working people; and Christmas
// Eve. A federal holiday on a Saturday is observed the Friday before and on a Sunday the Monday after, as federal
// offices do; the other days stay on their dates.
namespace Holidays {

    // [month, day, name]: the fixed federal holidays, which move to a weekday when observed
    const string[,] FEDERAL = {
        { "1", "1", "New Year's Day" }, { "6", "19", "Juneteenth" }, { "7", "4", "Independence Day" },
        { "11", "11", "Veterans Day" }, { "12", "25", "Christmas Day" }
    };

    // [month, day, name]: workers' days, days for groups of working people, and Christmas Eve
    const string[,] DAYS = {
        { "3", "8", "International Women's Day" },                       // the Second International, 1910
        { "4", "28", "Workers' Memorial Day" },                          // for those killed or hurt at work
        { "5", "1", "International Workers' Day" },                      // May Day: Haymarket, 1886
        { "7", "26", "Disability Independence Day" },                    // the Americans with Disabilities Act, 1990
        { "11", "7", "October Revolution Day" },                         // the Great October Socialist Revolution, 1917
        { "12", "3", "International Day of Persons with Disabilities" },
        { "12", "24", "Christmas Eve" }
    };

    // the day of month of the nth (1–5) weekday (1 Monday … 7 Sunday) of a month; n = -1 for the last
    int nth (int year, int month, int weekday, int n) {
        if (n < 0) {
            int last = Date.get_days_in_month ((DateMonth) month, (DateYear) year);
            var d = new DateTime.local (year, month, last, 12, 0, 0);
            return last - (d.get_day_of_week () - weekday + 7) % 7;
        }
        var first = new DateTime.local (year, month, 1, 12, 0, 0);
        return 1 + (weekday - first.get_day_of_week () + 7) % 7 + 7 * (n - 1);
    }

    string key (DateTime d) { return d.format ("%Y-%m-%d"); }

    // two on one day are both named
    void put (HashTable<string, string> t, string date, string name) {
        unowned string? had = t.lookup (date);
        t.insert (date, had == null ? name : had + " and " + name);
    }

    /// A year's holidays as "YYYY-MM-DD" → name, with the observed days of fixed federal ones on a weekend.
    public HashTable<string, string> year (int y) {
        var t = new HashTable<string, string> (str_hash, str_equal);
        for (int i = 0; i < FEDERAL.length[0]; i++) {
            var day = new DateTime.local (y, int.parse (FEDERAL[i, 0]), int.parse (FEDERAL[i, 1]), 12, 0, 0);
            put (t, key (day), FEDERAL[i, 2]);
            int dow = day.get_day_of_week ();
            if (dow == 6) put (t, key (day.add_days (-1)), FEDERAL[i, 2] + " (observed)");
            if (dow == 7) put (t, key (day.add_days (1)), FEDERAL[i, 2] + " (observed)");
        }
        put (t, "%04d-01-%02d".printf (y, nth (y, 1, 1, 3)), "Martin Luther King Jr. Day");
        put (t, "%04d-02-%02d".printf (y, nth (y, 2, 1, 3)), "Washington's Birthday");
        put (t, "%04d-05-%02d".printf (y, nth (y, 5, 1, -1)), "Memorial Day");
        put (t, "%04d-09-%02d".printf (y, nth (y, 9, 1, 1)), "Labor Day");
        put (t, "%04d-10-%02d".printf (y, nth (y, 10, 1, 2)), "Indigenous Peoples' Day");
        put (t, "%04d-11-%02d".printf (y, nth (y, 11, 4, 4)), "Thanksgiving Day");
        for (int i = 0; i < DAYS.length[0]; i++)
            put (t, "%04d-%02d-%02d".printf (y, int.parse (DAYS[i, 0]), int.parse (DAYS[i, 1])), DAYS[i, 2]);
        return t;
    }

    /// The holiday on a "YYYY-MM-DD" day, or null. (New Year's Day on a Saturday is observed on 31 December.)
    public string? on (string date) {
        if (date.length != 10) return null;
        int y = int.parse (date[0:4]);
        if (y < 1971 || y > 9998) return null;
        var t = year (y);          // kept here: lookup's string is the table's
        string? name = t.lookup (date);
        if (name != null) return name;
        var next = year (y + 1);
        return next.lookup (date);
    }

    /// Whether holidays are shown: the choice in calendar.conf (beside events.json in <dir>), on unless turned off.
    public bool shown (string dir) {
        var k = new KeyFile ();
        try {
            k.load_from_file (Path.build_filename (dir, "calendar.conf"), KeyFileFlags.NONE);
            return k.get_boolean ("calendar", "holidays");
        } catch (Error e) { return true; }
    }
}
