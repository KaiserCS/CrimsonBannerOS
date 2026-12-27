// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/calendar", () => {
        try {
            eq (parse_time ("9:30"), "09:30", "an hour of one figure");
            eq (parse_time (" 14:05 "), "14:05", "spaces aside");
            eq (parse_time (""), "", "no time: all day");
            yes (parse_time ("24:00") == null && parse_time ("9:7") == null && parse_time ("noon") == null && parse_time ("9:60") == null, "not times");
            var dir = DirUtils.make_tmp ("calendar-XXXXXX");
            var file = Path.build_filename (dir, "events.json");
            // as the shell writes it (System.Text.Json), with a reminder already shown
            FileUtils.set_contents (file, "[{\"Id\":\"abc\",\"Date\":\"2026-12-02\",\"Time\":\"14:00\",\"Title\":\"Library\",\"Notified\":true}]");
            var s = new EventStore (file);
            s.add ("2026-12-02", "", "Rent");
            s.add ("2026-12-02", "09:30", "Committee");
            s.add ("2026-12-20", "18:00", "Choir");
            var day = s.on ("2026-12-02");
            eq (day.length.to_string (), "3", "the day's three");
            eq (day[0].text (), "All day  Rent", "all day first");
            eq (day[1].title, "Committee", "then by time");
            eq (day[2].id, "abc", "the shell's own, kept");
            var again = new EventStore (file);
            yes (again.on ("2026-12-02")[2].notified, "the reminder shown stays shown");
            yes (again.holidays, "holidays are on by default");
            var busy = again.busy_days (2026, 12);
            yes (busy.length == 5, "two busy days in December, the Day of Persons with Disabilities, Christmas Eve and Christmas");
            yes (again.busy (date_key (new DateTime.local (2026, 12, 25, 0, 0, 0))), "Christmas is marked");
            var christmas = again.on ("2026-12-25");
            yes (christmas.length == 1 && christmas[0].holiday && christmas[0].title == "Christmas Day", "Christmas, as a holiday");
            again.remove (christmas[0].id);
            yes (new EventStore (file).on ("2026-12-25").length == 1, "a holiday can't be deleted");
            again.set_holidays (false);
            yes (!new EventStore (file).holidays, "turned off, and remembered");
            yes (again.busy_days (2026, 12).length == 2 && again.on ("2026-12-25").length == 0, "and not shown");
            yes (!Holidays.shown (dir), "the shell's tile sees the choice too");
            yes (again.busy_days (2026, 11).length == 0, "none in November");
            again.remove (day[1].id);
            eq (new EventStore (file).on ("2026-12-02").length.to_string (), "2", "removed, and saved");
            string text;
            FileUtils.get_contents (file, out text);
            yes (text.contains ("\"Title\"") && text.contains ("\"Notified\""), "the shell's names for the fields: " + text);
            try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/calendar/holidays", () => {
        // 2026's federal holidays, as OPM lists them (with Indigenous Peoples' Day), and the workers' days
        string[,] expected = {
            { "2026-01-01", "New Year's Day" }, { "2026-01-19", "Martin Luther King Jr. Day" },
            { "2026-02-16", "Washington's Birthday" }, { "2026-05-25", "Memorial Day" },
            { "2026-06-19", "Juneteenth" }, { "2026-07-04", "Independence Day" },
            { "2026-07-03", "Independence Day (observed)" }, { "2026-09-07", "Labor Day" },
            { "2026-10-12", "Indigenous Peoples' Day" }, { "2026-11-11", "Veterans Day" },
            { "2026-11-26", "Thanksgiving Day" }, { "2026-12-25", "Christmas Day" },
            { "2026-03-08", "International Women's Day" }, { "2026-04-28", "Workers' Memorial Day" }, { "2026-05-01", "International Workers' Day" },
            { "2026-07-26", "Disability Independence Day" }, { "2026-11-07", "October Revolution Day" },
            { "2026-12-03", "International Day of Persons with Disabilities" }, { "2026-12-24", "Christmas Eve" } };
        for (int i = 0; i < expected.length[0]; i++) eq (Holidays.on (expected[i, 0]) ?? "none", expected[i, 1], expected[i, 0]);
        eq ((Holidays.year (2026).size ()).to_string (), "19", "eleven federal holidays, one observed day, six workers' days and Christmas Eve in 2026");
        eq (Holidays.on ("2027-05-01") ?? "none", "International Workers' Day", "May Day on a Saturday stays on its date");
        yes (Holidays.on ("2027-04-30") == null, "with no observed day");
        yes (Holidays.on ("2026-12-23") == null && Holidays.on ("2026-07-05") == null, "ordinary days");
        yes (Holidays.on ("2026-03-31") == null, "no César Chávez Day");
        eq (Holidays.on ("2027-12-24") ?? "none", "Christmas Day (observed) and Christmas Eve", "Christmas on a Saturday: the Friday before, with Christmas Eve");
        eq (Holidays.on ("2023-01-02") ?? "none", "New Year's Day (observed)", "on a Sunday: the Monday after");
        eq (Holidays.on ("2021-12-31") ?? "none", "New Year's Day (observed)", "1 January 2022 a Saturday: 31 December");
        eq (Holidays.on ("2024-05-27") ?? "none", "Memorial Day", "the last Monday of a month with five");
        eq (Holidays.on ("2025-11-27") ?? "none", "Thanksgiving Day", "the fourth Thursday");
        yes (Holidays.on ("bad") == null && Holidays.on ("") == null, "not dates");
    });

    return Test.run ();
}
