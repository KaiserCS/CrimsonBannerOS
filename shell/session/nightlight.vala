// SPDX-License-Identifier: GPL-3.0-or-later
// Night light, as the C# shell's NightLight did it: a warmer screen by hand, from sunset to sunrise (worked out offline
// from the time zone's place in the system's zone.tab) or between set hours. redstar-comp tints the screens through
// their gamma ramps ("nightlight r g b", answered with how many screens took it), so nothing is drawn. The colour
// maths and the schedule are here, without GTK, for the tests; the desktop sends the lines (Comp.night_light).
namespace Session {

public class NightLight : Object {
    public const int NEUTRAL = 6500;

    private Settings settings;
    private int last_scheduled = -1;                  // -1 unknown, 0 off, 1 on
    /// The colour temperature on the screen now.
    public int applied { get; private set; default = NEUTRAL; }
    /// Whether the screens can be tinted: unknown (-1) until tried, then 1 or 0.
    public int supported { get; private set; default = -1; }

    /// Tint the screens with these multipliers (the desktop sends them to redstar-comp).
    public signal void send (double r, double g, double b);
    /// The setting was changed by the schedule (the panels show it).
    public signal void changed ();

    public NightLight (Settings settings) { this.settings = settings; }

    /// Red, green and blue multipliers for a colour temperature (1000–6500 K), daylight (6500 K) giving 1, 1, 1:
    /// Tanner Helland's fit to the black-body colours.
    public static void multipliers (int kelvin, out double r, out double g, out double b) {
        // daylight and above: exactly no tint (not a ratio that rounding can leave a hair under 1)
        if (kelvin >= NEUTRAL) { r = g = b = 1; return; }
        double r1, g1, b1, r0, g0, b0;
        blackbody (int.max (1000, int.min (NEUTRAL, kelvin)), out r1, out g1, out b1);
        blackbody (NEUTRAL, out r0, out g0, out b0);
        r = double.min (1, r1 / r0);
        g = double.min (1, g1 / g0);
        b = double.min (1, b1 / b0);
    }

    private static void blackbody (int kelvin, out double r, out double g, out double b) {
        double t = kelvin / 100.0;
        r = t <= 66 ? 255 : 329.698727446 * Math.pow (t - 60, -0.1332047592);
        g = t <= 66 ? 99.4708025861 * Math.log (t) - 161.1195681661 : 288.1221695283 * Math.pow (t - 60, -0.0755148492);
        b = t >= 66 ? 255 : t <= 19 ? 0 : 138.5177312231 * Math.log (t - 10) - 305.0447927307;
        r = r.clamp (0, 255); g = g.clamp (0, 255); b = b.clamp (0, 255);
    }

    /// The line for redstar-comp.
    public static string line (double r, double g, double b) {
        return "nightlight\t%s\t%s\t%s".printf (num (r), num (g), num (b));
    }

    private static string num (double v) {
        var s = "%.4f".printf (v).replace (",", ".");
        while (s.contains (".") && (s.has_suffix ("0") || s.has_suffix ("."))) s = s[0:s.length - 1];
        return s;
    }

    // ── the sun ──

    private static double rad (double d) { return d * Math.PI / 180; }

    /// Sunrise and sunset (Unix seconds, UTC) on a day (its noon, UTC, as Unix days) at a place: the sunrise equation
    /// with refraction. False when the sun doesn't rise or set that day (dark tells which).
    public static bool sun_times (int64 unix_day, double lat, double lon, out double rise, out double set, out bool dark) {
        rise = set = 0;
        dark = false;
        double jd = unix_day + 0.5 + 2440587.5;
        double n = Math.round (jd - 2451545.0);
        double j_star = n - lon / 360.0;
        double m = Math.fmod (357.5291 + 0.98560028 * j_star, 360);
        double c = 1.9148 * Math.sin (rad (m)) + 0.02 * Math.sin (rad (2 * m)) + 0.0003 * Math.sin (rad (3 * m));
        double lambda = Math.fmod (m + c + 180 + 102.9372, 360);
        double transit = 2451545.0 + j_star + 0.0053 * Math.sin (rad (m)) - 0.0069 * Math.sin (rad (2 * lambda));
        double sin_dec = Math.sin (rad (lambda)) * Math.sin (rad (23.4397));
        double cos_dec = Math.cos (Math.asin (sin_dec));
        double cos_w = (Math.sin (rad (-0.833)) - Math.sin (rad (lat)) * sin_dec) / (Math.cos (rad (lat)) * cos_dec);
        if (cos_w > 1) { dark = true; return false; }
        if (cos_w < -1) return false;
        double w = Math.acos (cos_w) * 180 / Math.PI;
        rise = (transit - w / 360 - 2440587.5) * 86400;
        set = (transit + w / 360 - 2440587.5) * 86400;
        return true;
    }

    /// ISO 6709 as zone.tab writes it: ±DDMM±DDDMM or ±DDMMSS±DDDMMSS.
    public static bool parse_coordinates (string s, out double lat, out double lon) {
        lat = lon = 0;
        int split = -1;
        for (int i = 1; i < s.length; i++) if (s[i] == '+' || s[i] == '-') { split = i; break; }
        if (split < 0) return false;
        return part (s[0:split], 2, out lat) && part (s.substring (split), 3, out lon);
    }

    private static bool part (string p, int deg, out double v) {
        v = 0;
        if (p.length < 1 + deg + 2) return false;
        for (int i = 1; i < p.length; i++) if (!p[i].isdigit ()) return false;
        int sign = p[0] == '-' ? -1 : 1;
        var d = p.substring (1);
        int sec = d.length >= deg + 4 ? int.parse (d.substring (deg + 2, 2)) : 0;
        v = sign * (int.parse (d[0:deg]) + int.parse (d.substring (deg, 2)) / 60.0 + sec / 3600.0);
        return true;
    }

    /// Where a time zone is (its main city), from zone1970.tab / zone.tab.
    public static bool place_of (string tz, out double lat, out double lon, string? tab = null) {
        lat = lon = 0;
        string? text = tab;
        if (text == null)
            foreach (var f in new string[] { "/usr/share/zoneinfo/zone1970.tab", "/usr/share/zoneinfo/zone.tab" }) {
                try { FileUtils.get_contents (f, out text); break; } catch (Error e) { text = null; }
            }
        if (text == null || tz == "") return false;
        foreach (var l in text.split ("\n")) {
            if (l.has_prefix ("#")) continue;
            var f = l.split ("\t");
            if (f.length >= 3 && f[2].strip () == tz && parse_coordinates (f[1], out lat, out lon)) return true;
        }
        return false;
    }

    /// The system's time zone by name ($TZ, /etc/localtime's link, /etc/timezone).
    public static string zone_name () {
        var tz = Environment.get_variable ("TZ");
        if (tz != null && tz != "" && !tz.has_prefix (":")) return tz;
        try {
            var link = FileUtils.read_link ("/etc/localtime");
            int at = link.index_of ("zoneinfo/");
            if (at >= 0) return link.substring (at + 9);
        } catch (Error e) { }
        try {
            string text;
            FileUtils.get_contents ("/etc/timezone", out text);
            return text.strip ();
        } catch (Error e) { }
        return "";
    }

    public static bool can_schedule_sunset () {
        double lat, lon;
        return place_of (zone_name (), out lat, out lon);
    }

    /// Whether the schedule wants night light at a moment: 1 on, 0 off, -1 no schedule ("off", or it can't tell).
    public static int scheduled (DateTime now, string schedule, string from, string to, bool have_place = false,
                                 double lat = 0, double lon = 0) {
        if (schedule == "hours") {
            int f = minutes (from), t = minutes (to);
            if (f < 0 || t < 0) return -1;
            int n = now.get_hour () * 60 + now.get_minute ();
            return (f <= t ? n >= f && n < t : n >= f || n < t) ? 1 : 0;
        }
        if (schedule == "sunset" && have_place) {
            var day = new DateTime.utc (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
            double rise, set;
            bool dark;
            if (!sun_times (day.to_unix () / 86400, lat, lon, out rise, out set, out dark)) return dark ? 1 : 0;
            double u = now.to_unix ();
            return u < rise || u >= set ? 1 : 0;
        }
        return -1;
    }

    private static int minutes (string hhmm) {
        var p = hhmm.split (":");
        if (p.length != 2 || p[0].length == 0 || p[1].length != 2) return -1;
        foreach (var x in p) for (int i = 0; i < x.length; i++) if (!x[i].isdigit ()) return -1;
        int h = int.parse (p[0]), m = int.parse (p[1]);
        return h < 24 && m < 60 ? h * 60 + m : -1;
    }

    /// Applies the schedule (only when it changes, so turning it off by hand in the evening sticks) and the setting.
    public void evaluate (DateTime? at = null) {
        var now = at ?? new DateTime.now_local ();
        var schedule = settings.get_string ("NightLightSchedule", "off");
        double lat = 0, lon = 0;
        bool place = schedule == "sunset" && place_of (zone_name (), out lat, out lon);
        int want = scheduled (now, schedule, settings.get_string ("NightLightFrom", "21:00"),
                              settings.get_string ("NightLightTo", "07:00"), place, lat, lon);
        bool on = settings.get_bool ("NightLight", false);
        if (want >= 0 && want != last_scheduled) {
            bool first = last_scheduled < 0;
            last_scheduled = want;
            if (!first || (want == 1) != on) {
                on = want == 1;
                settings.set_bool ("NightLight", on);
                try { settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
                changed ();
            }
        }
        if (want < 0) last_scheduled = -1;
        show (on ? settings.get_int ("NightLightKelvin", 3400) : NEUTRAL);
    }

    /// Sends the tint when it differs from what is on the screen (force: again all the same).
    public void show (int kelvin, bool force = false) {
        if (kelvin == applied && !force) return;
        applied = kelvin;
        double r, g, b;
        multipliers (kelvin, out r, out g, out b);
        send (r, g, b);
    }

    /// Quick Settings' line: on or off, and until when, when the schedule changes it.
    public string status (DateTime now, bool clock_24h) {
        bool on = settings.get_bool ("NightLight", false);
        var schedule = settings.get_string ("NightLightSchedule", "off");
        string? at = null;
        if (schedule == "hours") {
            int m = minutes (settings.get_string (on ? "NightLightTo" : "NightLightFrom", on ? "07:00" : "21:00"));
            if (m >= 0) at = clock (m / 60, m % 60, clock_24h);
        } else if (schedule == "sunset") {
            double lat, lon, rise, set, r2, s2;
            bool dark;
            if (place_of (zone_name (), out lat, out lon)) {
                var day = new DateTime.utc (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0).to_unix () / 86400;
                if (sun_times (day, lat, lon, out rise, out set, out dark)) {
                    double u = now.to_unix (), next;
                    if (on) next = u < rise ? rise : (sun_times (day + 1, lat, lon, out r2, out s2, out dark) ? r2 : -1);
                    else next = set;
                    if (next > 0) {
                        var t = new DateTime.from_unix_local ((int64) next);
                        at = clock (t.get_hour (), t.get_minute (), clock_24h);
                    }
                }
            }
        }
        return (on ? "On" : "Off") + (at != null ? " until " + at : "");
    }

    private static string clock (int h, int m, bool h24) {
        if (h24) return "%02d:%02d".printf (h, m);
        return "%d:%02d %s".printf (h % 12 == 0 ? 12 : h % 12, m, h < 12 ? "AM" : "PM");
    }

    /// redstar-comp's answer: how many screens took the tint, and how many couldn't.
    public void report (int ok, int failed) {
        if (ok > 0) supported = 1;
        else if (failed > 0) supported = 0;
    }
}

}
