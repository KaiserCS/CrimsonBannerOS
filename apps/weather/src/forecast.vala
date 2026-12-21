// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's forecast: what an Open-Meteo server answers to /v1/forecast (metric units, times as Unix seconds), read
// into the conditions now, the hours ahead and the days ahead, with the WMO weather codes in plain words. No GTK and
// no network here, so the tests run anywhere.
namespace Weather {

public errordomain ForecastError { BAD }

/// What a weather code is drawn as (glyph.vala).
public enum Sky { CLEAR, FEW_CLOUDS, PARTLY_CLOUDY, OVERCAST, FOG, DRIZZLE, RAIN, FREEZING, SNOW, SHOWERS, SNOW_SHOWERS, STORM, UNKNOWN }

/// The WMO weather interpretation codes Open-Meteo gives (WMO 4677, the subset its models use), in words and pictures.
namespace Conditions {
    public string words (int code) {
        switch (code) {
        case 0: return "Clear sky";
        case 1: return "Mainly clear";
        case 2: return "Partly cloudy";
        case 3: return "Overcast";
        case 45: return "Fog";
        case 48: return "Freezing fog";
        case 51: return "Light drizzle";
        case 53: return "Drizzle";
        case 55: return "Heavy drizzle";
        case 56: return "Light freezing drizzle";
        case 57: return "Freezing drizzle";
        case 61: return "Light rain";
        case 63: return "Rain";
        case 65: return "Heavy rain";
        case 66: return "Light freezing rain";
        case 67: return "Freezing rain";
        case 71: return "Light snow";
        case 73: return "Snow";
        case 75: return "Heavy snow";
        case 77: return "Snow grains";
        case 80: return "Light showers";
        case 81: return "Showers";
        case 82: return "Heavy showers";
        case 85: return "Light snow showers";
        case 86: return "Snow showers";
        case 95: return "Thunderstorm";
        case 96: return "Thunderstorm with hail";
        case 99: return "Thunderstorm with heavy hail";
        default: return "No description";
        }
    }

    public Sky sky (int code) {
        switch (code) {
        case 0: return Sky.CLEAR;
        case 1: return Sky.FEW_CLOUDS;
        case 2: return Sky.PARTLY_CLOUDY;
        case 3: return Sky.OVERCAST;
        case 45: case 48: return Sky.FOG;
        case 51: case 53: case 55: return Sky.DRIZZLE;
        case 61: case 63: case 65: return Sky.RAIN;
        case 56: case 57: case 66: case 67: return Sky.FREEZING;
        case 71: case 73: case 75: case 77: return Sky.SNOW;
        case 80: case 81: case 82: return Sky.SHOWERS;
        case 85: case 86: return Sky.SNOW_SHOWERS;
        case 95: case 96: case 99: return Sky.STORM;
        default: return Sky.UNKNOWN;
        }
    }

    /// The colours behind a code's sky, by day or night, as a CSS class (skyart.vala, sky_css): "sky-clear-day",
    /// "sky-rain-night"; "" when unknown. Clouds, rain, snow and the rest share a few looks.
    public string sky_class (int code, bool night) {
        string kind;
        switch (sky (code)) {
        case Sky.CLEAR: kind = "clear"; break;
        case Sky.FEW_CLOUDS: case Sky.PARTLY_CLOUDY: kind = "cloudy"; break;
        case Sky.OVERCAST: kind = "overcast"; break;
        case Sky.FOG: kind = "fog"; break;
        case Sky.DRIZZLE: case Sky.RAIN: case Sky.SHOWERS: kind = "rain"; break;
        case Sky.FREEZING: case Sky.SNOW: case Sky.SNOW_SHOWERS: kind = "snow"; break;
        case Sky.STORM: kind = "storm"; break;
        default: return "";
        }
        return "sky-%s-%s".printf (kind, night ? "night" : "day");
    }

    /// The UV index in the World Health Organization's words: "Low" to "Extreme"; "" when not known.
    public string uv_words (double index) {
        if (index.is_nan ()) return "";
        var i = (int) Math.round (index);
        if (i <= 2) return "Low";
        if (i <= 5) return "Moderate";
        if (i <= 7) return "High";
        if (i <= 10) return "Very high";
        return "Extreme";
    }
}

/// The conditions at the time the server gave (its "current" block).
public class Now : Object {
    public int64 time;
    public double temperature = double.NAN;
    public double feels_like = double.NAN;
    public double humidity = double.NAN;
    public double precipitation = double.NAN;
    public int code = -1;
    public bool is_day = true;
    public double wind_speed = double.NAN;      // km/h
    public double wind_direction = double.NAN;  // degrees, where the wind comes from
    public double gusts = double.NAN;           // km/h
    public double pressure = double.NAN;        // hPa, at sea level
}

/// One hour (its start).
public class Hour : Object {
    public int64 time;
    public double temperature = double.NAN;
    /// Per cent; NaN when the server has none for this hour.
    public double rain_chance = double.NAN;
    public int code = -1;
    public bool is_day = true;
}

/// One day, from its local midnight.
public class Day : Object {
    public int64 date;
    public int code = -1;
    public double high = double.NAN;
    public double low = double.NAN;
    public int64 sunrise;
    public int64 sunset;
    public double rain_sum = double.NAN;        // mm
    public double rain_chance = double.NAN;     // per cent, the day's highest
    public double wind_max = double.NAN;        // km/h
    public double uv_max = double.NAN;
}

public class Forecast : Object {
    /// The place's time zone, as the server worked it out ("America/Chicago").
    public string timezone = "UTC";
    public int utc_offset;
    public double latitude;
    public double longitude;
    public double elevation = double.NAN;
    public Now? now;
    public GenericArray<Hour> hours = new GenericArray<Hour> ();
    public GenericArray<Day> days = new GenericArray<Day> ();
    /// When this computer received it (Unix seconds); 0 until then.
    public int64 fetched;

    /// Reads an answer to /v1/forecast asked with timeformat=unixtime. Missing values (null) are NaN.
    public static Forecast parse (string json) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json, -1);
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT)
            throw new ForecastError.BAD ("The forecast couldn't be read.");
        return from_object (root.get_object ());
    }

    public static Forecast from_object (Json.Object o) throws Error {
        if (o.get_boolean_member_with_default ("error", false))
            throw new ForecastError.BAD ("The server refused the forecast: %s", o.get_string_member_with_default ("reason", "no reason given"));
        if (!o.has_member ("latitude") || !o.has_member ("longitude"))
            throw new ForecastError.BAD ("The forecast couldn't be read: it has no place.");
        var f = new Forecast ();
        f.latitude = num (o, "latitude");
        f.longitude = num (o, "longitude");
        f.elevation = num (o, "elevation");
        f.timezone = o.get_string_member_with_default ("timezone", "UTC");
        f.utc_offset = (int) o.get_int_member_with_default ("utc_offset_seconds", 0);

        if (o.has_member ("current") && o.get_member ("current").get_node_type () == Json.NodeType.OBJECT) {
            var c = o.get_object_member ("current");
            var n = new Now ();
            n.time = c.get_int_member_with_default ("time", 0);
            n.temperature = num (c, "temperature_2m");
            n.feels_like = num (c, "apparent_temperature");
            n.humidity = num (c, "relative_humidity_2m");
            n.precipitation = num (c, "precipitation");
            n.code = code_of (c, "weather_code");
            n.is_day = num (c, "is_day") != 0;
            n.wind_speed = num (c, "wind_speed_10m");
            n.wind_direction = num (c, "wind_direction_10m");
            n.gusts = num (c, "wind_gusts_10m");
            n.pressure = num (c, "pressure_msl");
            f.now = n;
        }

        var h = block (o, "hourly");
        if (h != null) {
            var times = h.get_array_member ("time");
            for (uint i = 0; i < times.get_length (); i++) {
                var hour = new Hour ();
                hour.time = times.get_int_element (i);
                hour.temperature = at (h, "temperature_2m", i);
                hour.rain_chance = at (h, "precipitation_probability", i);
                var code = at (h, "weather_code", i);
                hour.code = code.is_nan () ? -1 : (int) code;
                hour.is_day = at (h, "is_day", i) != 0;
                f.hours.add (hour);
            }
        }

        var d = block (o, "daily");
        if (d != null) {
            var times = d.get_array_member ("time");
            for (uint i = 0; i < times.get_length (); i++) {
                var day = new Day ();
                day.date = times.get_int_element (i);
                var code = at (d, "weather_code", i);
                day.code = code.is_nan () ? -1 : (int) code;
                day.high = at (d, "temperature_2m_max", i);
                day.low = at (d, "temperature_2m_min", i);
                var rise = at (d, "sunrise", i), fall = at (d, "sunset", i);
                day.sunrise = rise.is_nan () ? 0 : (int64) rise;
                day.sunset = fall.is_nan () ? 0 : (int64) fall;
                day.rain_sum = at (d, "precipitation_sum", i);
                day.rain_chance = at (d, "precipitation_probability_max", i);
                day.wind_max = at (d, "wind_speed_10m_max", i);
                day.uv_max = at (d, "uv_index_max", i);
                f.days.add (day);
            }
        }
        if (f.now == null && f.hours.length == 0 && f.days.length == 0)
            throw new ForecastError.BAD ("The forecast couldn't be read: it was empty.");
        return f;
    }

    /// A block of arrays ("hourly", "daily") whose "time" is an array; null when there isn't one.
    private static Json.Object? block (Json.Object o, string name) {
        if (!o.has_member (name) || o.get_member (name).get_node_type () != Json.NodeType.OBJECT) return null;
        var b = o.get_object_member (name);
        if (!b.has_member ("time") || b.get_member ("time").get_node_type () != Json.NodeType.ARRAY) return null;
        return b;
    }

    private static double num (Json.Object o, string name) {
        if (!o.has_member (name)) return double.NAN;
        return value_of (o.get_member (name));
    }

    private static int code_of (Json.Object o, string name) {
        var v = num (o, name);
        return v.is_nan () ? -1 : (int) v;
    }

    private static double at (Json.Object block, string name, uint i) {
        if (!block.has_member (name) || block.get_member (name).get_node_type () != Json.NodeType.ARRAY) return double.NAN;
        var a = block.get_array_member (name);
        if (i >= a.get_length ()) return double.NAN;
        return value_of (a.get_element (i));
    }

    private static double value_of (Json.Node n) {
        if (n.get_node_type () != Json.NodeType.VALUE) return double.NAN;
        var t = n.get_value_type ();
        if (t == typeof (double)) return n.get_double ();
        if (t == typeof (int64)) return (double) n.get_int ();
        if (t == typeof (bool)) return n.get_boolean () ? 1 : 0;
        return double.NAN;
    }

    /// The place's own clock (the zone the server named, else its offset from UTC).
    public TimeZone zone () {
        try { return new TimeZone.identifier (timezone); }
        catch (Error e) { return new TimeZone.offset (utc_offset); }
    }

    /// A time on the place's clock.
    public DateTime local (int64 seconds) { return new DateTime.from_unix_utc (seconds).to_timezone (zone ()); }

    /// Up to `count` hours from the one `at` falls in.
    public GenericArray<Hour> next_hours (int64 at, int count) {
        var list = new GenericArray<Hour> ();
        for (int i = 0; i < hours.length && list.length < count; i++)
            if (hours[i].time + 3600 > at) list.add (hours[i]);
        return list;
    }

    /// The days from the one `at` falls in (on the place's clock).
    public GenericArray<Day> days_from (int64 at) {
        var list = new GenericArray<Day> ();
        var today = local (at);
        for (int i = 0; i < days.length; i++) {
            var d = local (days[i].date);
            if (d.get_year () > today.get_year () || (d.get_year () == today.get_year () && d.get_day_of_year () >= today.get_day_of_year ()))
                list.add (days[i]);
        }
        return list;
    }

    /// The lowest and highest temperatures of these days (for the bars that show each day's range).
    public static void span (GenericArray<Day> list, out double lo, out double hi) {
        lo = double.NAN; hi = double.NAN;
        for (int i = 0; i < list.length; i++) {
            if (!list[i].low.is_nan () && (lo.is_nan () || list[i].low < lo)) lo = list[i].low;
            if (!list[i].high.is_nan () && (hi.is_nan () || list[i].high > hi)) hi = list[i].high;
        }
    }
}

public enum TempUnit { CELSIUS, FAHRENHEIT }
public enum WindUnit { KMH, MS, MPH }
public enum RainUnit { MM, INCH }

/// How figures are shown. The forecast is always fetched metric, so a change needs no new request.
public class Units : Object {
    public TempUnit temp = TempUnit.CELSIUS;
    public WindUnit wind = WindUnit.KMH;
    public RainUnit rain = RainUnit.MM;

    /// The units a region writes: degrees Fahrenheit, miles an hour and inches in the United States, Liberia and
    /// Myanmar (and their territories' locales), metric everywhere else. `locale` is a POSIX locale ("en_US.UTF-8").
    public static Units for_locale (string? locale) {
        var u = new Units ();
        string territory = "";
        if (locale != null) {
            var s = locale;
            var at = s.index_of_char ('.');
            if (at >= 0) s = s.substring (0, at);
            at = s.index_of_char ('@');
            if (at >= 0) s = s.substring (0, at);
            at = s.index_of_char ('_');
            if (at >= 0) territory = s.substring (at + 1).up ();
        }
        switch (territory) {
        case "US": case "LR": case "MM": case "PR": case "GU": case "VI": case "AS": case "MP": case "UM":
            u.temp = TempUnit.FAHRENHEIT; u.wind = WindUnit.MPH; u.rain = RainUnit.INCH;
            break;
        default:
            break;
        }
        return u;
    }

    /// The locale that decides measurements: LC_ALL, else LC_MEASUREMENT, else LANG.
    public static string? measurement_locale () {
        foreach (var name in new string[] { "LC_ALL", "LC_MEASUREMENT", "LANG" }) {
            var v = Environment.get_variable (name);
            if (v != null && v != "" && v != "C" && v != "POSIX") return v;
        }
        return null;
    }

    public double degrees (double celsius) { return temp == TempUnit.FAHRENHEIT ? celsius * 9 / 5 + 32 : celsius; }

    /// "7°", "−3°" (a minus sign, not a hyphen), "–" when not known.
    public string temperature (double celsius) {
        if (celsius.is_nan ()) return "–";
        var v = (int) Math.round (degrees (celsius));
        if (v == 0) return "0°";   // not −0°
        return v < 0 ? "−%d°".printf (-v) : "%d°".printf (v);
    }

    public string temperature_unit { get { return temp == TempUnit.FAHRENHEIT ? "°F" : "°C"; } }

    public string wind_speed (double kmh) {
        if (kmh.is_nan ()) return "–";
        switch (wind) {
        case WindUnit.MS: return "%d m/s".printf ((int) Math.round (kmh / 3.6));
        case WindUnit.MPH: return "%d mph".printf ((int) Math.round (kmh / 1.609344));
        default: return "%d km/h".printf ((int) Math.round (kmh));
        }
    }

    /// "2.4 mm", "0.09 in"; "0 mm" for none.
    public string amount (double mm) {
        if (mm.is_nan ()) return "–";
        if (rain == RainUnit.INCH) {
            var inches = mm / 25.4;
            if (inches < 0.005) return "0 in";
            return "%s in".printf (decimal (inches, 2));
        }
        if (mm < 0.05) return "0 mm";
        return "%s mm".printf (decimal (mm, mm < 10 ? 1 : 0));
    }

    public static string percent (double p) {
        if (p.is_nan ()) return "–";
        return "%d%%".printf ((int) Math.round (p));
    }

    /// A number with a point, whatever the locale.
    public static string decimal (double v, int places) {
        var buf = new char[double.DTOSTR_BUF_SIZE];
        return v.format (buf, "%." + places.to_string () + "f").dup ();
    }

    /// Where the wind comes from, on eight points: "N", "NE"…
    public static string compass (double degrees) {
        if (degrees.is_nan ()) return "";
        string[] points = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
        var i = (int) Math.round (Math.fmod (Math.fmod (degrees, 360) + 360, 360) / 45) % 8;
        return points[i];
    }

    /// The same in words, for screen readers: "from the south-west".
    public static string compass_words (double degrees) {
        if (degrees.is_nan ()) return "";
        string[] points = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" };
        var i = (int) Math.round (Math.fmod (Math.fmod (degrees, 360) + 360, 360) / 45) % 8;
        return "from the " + points[i];
    }

    public string to_text () {
        return "%s,%s,%s".printf (temp == TempUnit.FAHRENHEIT ? "fahrenheit" : "celsius",
            wind == WindUnit.MS ? "ms" : (wind == WindUnit.MPH ? "mph" : "kmh"), rain == RainUnit.INCH ? "inch" : "mm");
    }
}

/// Times on a 12-hour clock unless the person turned on the 24-hour clock (DESIGN.md, Writing).
namespace Clock {
    /// "2:05 PM", "14:05".
    public string time (DateTime t, bool h24) {
        if (h24) return t.format ("%H:%M");
        return t.format ("%-l:%M %p");
    }

    /// "2 PM", "14:00": an hour's label.
    public string hour (DateTime t, bool h24) {
        if (h24) return t.format ("%H:00");
        return t.format ("%-l %p");
    }

    /// "Today", "Tomorrow", then the day's name ("Saturday").
    public string day (DateTime d, DateTime today) {
        var a = new DateTime.local (d.get_year (), d.get_month (), d.get_day_of_month (), 0, 0, 0);
        var b = new DateTime.local (today.get_year (), today.get_month (), today.get_day_of_month (), 0, 0, 0);
        var diff = (int) Math.round (a.difference (b) / (double) TimeSpan.DAY);
        if (diff == 0) return "Today";
        if (diff == 1) return "Tomorrow";
        return d.format ("%A");
    }

    /// "Updated 2:05 PM", "Updated yesterday, 9:00 PM", "Updated Monday, 9:00 PM", on this computer's clock.
    public string updated (int64 fetched, int64 now, bool h24) {
        var f = new DateTime.from_unix_local (fetched);
        var n = new DateTime.from_unix_local (now);
        var a = new DateTime.local (f.get_year (), f.get_month (), f.get_day_of_month (), 0, 0, 0);
        var b = new DateTime.local (n.get_year (), n.get_month (), n.get_day_of_month (), 0, 0, 0);
        var days = (int) Math.round (b.difference (a) / (double) TimeSpan.DAY);
        if (days <= 0) return "Updated " + time (f, h24);
        if (days == 1) return "Updated yesterday, " + time (f, h24);
        if (days < 7) return "Updated %s, %s".printf (f.format ("%A"), time (f, h24));
        return "Updated %s".printf (f.format ("%-d %B %Y"));
    }
}

}
