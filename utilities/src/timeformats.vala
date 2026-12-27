// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

/// A recording's length ("1:05", "1:02:03").
public string duration_text (int64 usec) {
    int64 s = usec / 1000000;
    return s >= 3600 ? "%lld:%02lld:%02lld".printf (s / 3600, (s / 60) % 60, s % 60) : "%lld:%02lld".printf (s / 60, s % 60);
}

/// When a place was left, as the list says it: today, yesterday, Tuesday, 26 November.
public string video_when_text (int64 when, int64 now) {
    var t = new DateTime.from_unix_local (when);
    var n = new DateTime.from_unix_local (now);
    int days = n.get_day_of_year () - t.get_day_of_year () + (n.get_year () - t.get_year ()) * 365;
    if (days <= 0) return "today";
    if (days == 1) return "yesterday";
    if (days < 7) return t.format ("%A");
    return t.format ("%-d %B");
}

}

namespace Panels {

/// A day written out: "Thursday, the 10th of December" (with the year: "… December 2026").
public string long_date (DateTime d, bool year = false) {
    int n = d.get_day_of_month ();
    string th = n % 100 >= 11 && n % 100 <= 13 ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th";
    return "%s, the %d%s of %s%s".printf (d.format ("%A"), n, th, d.format ("%B"), year ? d.format (" %Y") : "");
}

}
