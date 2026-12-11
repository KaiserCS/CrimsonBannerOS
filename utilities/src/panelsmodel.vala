// SPDX-License-Identifier: GPL-3.0-or-later
// What the shell's panels (crimson-panels) work out without GTK, for the unit tests: Ctrl+Alt+Delete's choices, the
// month the sidebar shows, notifications grouped by program, how a notification's time and a copied text are
// written, and pactl's volume.
namespace Panels {

/// The panels the program draws, and the title of each one's window (redstar-comp knows a panel by its title).
public const string[] NAMES = { "sidebar", "clipboard", "power" };

/// Quick Settings, the clock's calendar and the notification centre became one sidebar (10 Dec 2026): their old
/// names open it.
public string canonical (string panel) {
    return panel == "quick" || panel == "notifications" || panel == "calendar" ? "sidebar" : panel;
}

public string title_of (string panel) {
    switch (canonical (panel)) {
    case "sidebar": return "Quick settings, calendar and notifications";
    case "clipboard": return "Clipboard history";
    default: return "Lock, log off or shut down";
    }
}

public bool known (string panel) {
    var p = canonical (panel);
    foreach (var n in NAMES) if (n == p) return true;
    return false;
}

/// A notification's title as the shell sends it, "Messenger · Comrade Ana": the program's name, and what it's about
/// ("" when the title is only the program's name).
public string app_of (string title) {
    int dot = title.index_of (" · ");
    return dot >= 0 ? title.substring (0, dot) : title;
}

public string subject_of (string title) {
    int dot = title.index_of (" · ");
    return dot >= 0 ? title.substring (dot + " · ".length) : "";
}

/// Which group a notification goes in: its program's id, else its program's name.
public string group_key (string app, string title) {
    return app != "" ? app : app_of (title);
}

/// The seven days of the week <day> is in, from the first weekday (1 Monday … 7 Sunday): the sidebar's folded calendar.
public DateTime[] week_days (DateTime day, int first) {
    int back = (day.get_day_of_week () - first + 7) % 7;
    var start = new DateTime.local (day.get_year (), day.get_month (), day.get_day_of_month (), 12, 0, 0).add_days (-back);
    DateTime[] days = {};
    for (int i = 0; i < 7; i++) days += start.add_days (i);
    return days;
}

/// The groups, in the order their newest notification came (the list arrives newest first).
public string[] group_order (string[] apps, string[] titles) {
    string[] keys = {};
    for (int i = 0; i < apps.length && i < titles.length; i++) {
        var k = group_key (apps[i], titles[i]);
        bool seen = false;
        foreach (var o in keys) if (o == k) seen = true;
        if (!seen) keys += k;
    }
    return keys;
}

/// Ctrl+Alt+Delete's menu, in order: what each choice says, and what it asks the shell to do. On another desktop
/// (not the session) Shut down only closes Crimson Banner OS, and the menu says so.
public string[] power_labels (bool session) {
    return { "Lock", session ? "Log off" : "Log off (lock screen)", session ? "Restart" : "Restart Crimson Banner OS",
             session ? "Shut down" : "Close Crimson Banner OS", "Task Manager" };
}

public const string[] POWER_ACTIONS = { "lock", "logoff", "restart", "shutdown", "taskmgr" };

/// The first day of the week where the person lives (1 Monday … 7 Sunday, as GLib counts): Sunday in the countries
/// that start the week on it, Monday elsewhere. From LC_TIME (else LC_ALL, LANG), like "en_US.UTF-8".
public int first_weekday (string? locale) {
    if (locale == null) return 1;
    string l = locale;
    int dot = l.index_of_char ('.');
    if (dot >= 0) l = l.substring (0, dot);
    int at = l.index_of_char ('@');
    if (at >= 0) l = l.substring (0, at);
    int u = l.index_of_char ('_');
    string region = u >= 0 ? l.substring (u + 1) : "";
    foreach (var r in new string[] { "US", "CA", "MX", "BR", "JP", "KR", "TW", "HK", "IL", "PH", "SA", "ZA", "IN", "AU" })
        if (region == r) return 7;
    return 1;
}

public string? time_locale () {
    foreach (var name in new string[] { "LC_ALL", "LC_TIME", "LANG" }) {
        var v = Environment.get_variable (name);
        if (v != null && v != "") return v;
    }
    return null;
}

/// The 42 days a month's page shows: six weeks from the week's first day on or before the 1st.
public DateTime[] page_days (int year, int month, int first) {
    var one = new DateTime.local (year, month, 1, 12, 0, 0);
    int back = (one.get_day_of_week () - first + 7) % 7;
    var start = one.add_days (-back);
    DateTime[] days = {};
    for (int i = 0; i < 42; i++) days += start.add_days (i);
    return days;
}

/// The week's days in the order the page shows them, from its first.
public int[] week_order (int first) {
    int[] order = {};
    for (int i = 0; i < 7; i++) order += (first - 1 + i) % 7 + 1;
    return order;
}

public bool same_day (DateTime a, DateTime b) {
    return a.get_year () == b.get_year () && a.get_day_of_year () == b.get_day_of_year ();
}

/// A day written out: "Thursday, the 10th of December" (with the year: "… December 2026").
public string long_date (DateTime d, bool year = false) {
    int n = d.get_day_of_month ();
    string th = n % 100 >= 11 && n % 100 <= 13 ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th";
    return "%s, the %d%s of %s%s".printf (d.format ("%A"), n, th, d.format ("%B"), year ? d.format (" %Y") : "");
}

/// When a notification came: its time today, else its day ("Tue 8 Dec").
public string when (int64 seconds, DateTime now, bool clock24) {
    var t = new DateTime.from_unix_local (seconds);
    if (same_day (t, now)) return t.format (clock24 ? "%H:%M" : "%l:%M %p").strip ();
    return t.format ("%a %e %b").replace ("  ", " ");
}

/// A copied text as the clipboard's list shows it: no carriage returns, trimmed, at most 220 characters.
public string preview (string text) {
    var t = text.replace ("\r", "").strip ();
    if (t.char_count () > 220) t = t.substring (0, t.index_of_nth_char (220)) + "…";
    return t;
}

/// The volume pactl reports ("Volume: front-left: 42598 /  65% / …"): the first percentage, or -1.
public int volume_of (string pactl) {
    int pc = pactl.index_of_char ('%');
    if (pc < 0) return -1;
    int i = pc;
    while (i > 0 && pactl[i - 1].isdigit ()) i--;
    if (i == pc) return -1;
    return int.parse (pactl.substring (i, pc - i));
}

/// pactl's mute ("Mute: yes").
public bool muted_of (string pactl) { return pactl.strip ().down ().has_suffix ("yes"); }

/// "On" or "Off" under a tile.
public string on_off (bool on) { return on ? "On" : "Off"; }

}
