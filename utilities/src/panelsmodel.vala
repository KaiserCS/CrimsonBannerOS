// SPDX-License-Identifier: GPL-3.0-or-later
// What the shell's panels (crimson-panels) work out without GTK, for the unit tests: Ctrl+Alt+Delete's choices, the
// month the sidebar shows, notifications grouped by program, how a notification's time and a copied text are
// written, the sound outputs, and how opaque the panels' glass is.
namespace Panels {

/// The panels the program draws, and the title of each one's window (redstar-comp knows a panel by its title).
public const string[] NAMES = { "sidebar", "clipboard", "emoji", "power" };

/// Quick Settings, the clock's calendar and the notification centre became one sidebar (10 Dec 2026): their old
/// names open it.
public string canonical (string panel) {
    return panel == "quick" || panel == "notifications" || panel == "calendar" ? "sidebar" : panel;
}

public string title_of (string panel) {
    switch (canonical (panel)) {
    case "sidebar": return "Quick settings, calendar and notifications";
    case "clipboard": return "Clipboard history";
    case "emoji": return "Emoji";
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

/// When a notification came: its time today, else its day ("Tue 8 Dec").
public string when (int64 seconds, DateTime now, bool clock24) {
    var t = new DateTime.from_unix_local (seconds);
    if (same_day (t, now)) return t.format (clock24 ? "%H:%M" : "%-l:%M %p");
    return t.format ("%a %-e %b");
}

/// A copied text as the clipboard's list shows it: no carriage returns, trimmed, at most 220 characters.
public string preview (string text) {
    var t = text.replace ("\r", "").strip ();
    if (t.char_count () > 220) t = t.substring (0, t.index_of_nth_char (220)) + "…";
    return t;
}

/// "On" or "Off" under a tile.
public string on_off (bool on) { return on ? "On" : "Off"; }

/// How opaque the panels' glass is for the taskbar's (TaskbarOpacity, 30–100%): halfway from it to solid, so the
/// panels' text reads over any wallpaper (redstar-comp doesn't blur what's behind) and still shows it through; 30% gives
/// 65%, 60% gives 80% and 100% stays solid.
public int glass_alpha (int opacity) {
    int o = opacity.clamp (30, 100);
    return o + (100 - o) / 2;
}

/// A place sound can play: one of the sound server's outputs (a sink), or one of its ports when it has several that
/// are plugged in (a laptop's speakers and headphone socket are two ports of one sink).
public class Output : Object {
    public string sink = "";        // the device
    public string port = "";        // and the port ("" when the device has no choice of them)
    public string label = "";       // "Headphones", "Built-in Audio Analog Stereo"
    public string detail = "";      // the device a port belongs to, else ""
    public string icon = "audio-speakers-symbolic";
    public bool current;            // the default device (and its active port)
}

/// The places to play through: each device, or each port of a device with two or more that aren't unplugged.
public Output[] outputs_of (Crimson.Core.SoundDevice[] devices, string default_device) {
    Output[] list = {};
    foreach (var device in devices) {
        Crimson.Core.SoundPort[] ports = {};
        foreach (var port in device.ports) if (!port.unplugged) ports += port;
        foreach (var port in ports) {
            if (ports.length < 2) break;
            var entry = new Output ();
            entry.sink = device.id;
            entry.port = port.id;
            entry.label = port.label;
            entry.detail = device.label;
            entry.icon = output_icon (port.id + " " + port.label + " " + port.form, device.form, device.bus);
            entry.current = device.id == default_device && port.id == device.active_port;
            list += entry;
        }
        if (ports.length >= 2) continue;
        var entry = new Output ();
        entry.sink = device.id;
        entry.label = device.label;
        string port_text = ports.length == 1 ? ports[0].id + " " + ports[0].label + " " + ports[0].form : "";
        entry.icon = output_icon (port_text + " " + device.id, device.form, device.bus);
        entry.current = device.id == default_device;
        list += entry;
    }
    return list;
}

/// An output's icon, from its port's or sink's names and the device's form factor and bus: headphones, a headset,
/// a screen (HDMI, DisplayPort), Bluetooth, else speakers.
public string output_icon (string names, string form_factor, string bus) {
    var n = (names + " " + form_factor).down ();
    if ("headset" in n) return "audio-headset-symbolic";
    if ("headphone" in n) return "audio-headphones-symbolic";
    if ("hdmi" in n || "displayport" in n) return "video-display-symbolic";
    if (bus == "bluetooth" || "bluez" in n) return "bluetooth-symbolic";
    return "audio-speakers-symbolic";
}

}
