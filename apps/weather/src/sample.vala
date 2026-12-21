// SPDX-License-Identifier: GPL-3.0-or-later
// An example forecast, made up, in the shape Open-Meteo answers: for the screenshots (crimson-weather --sample) and
// the tests, so neither goes online. A cold week in December: snow showers, snow, a thaw with rain, then clear.
namespace Weather {

namespace Sample {
    public const string ZONE = "America/Chicago";

    /// The example's "now": Thursday the 17th of December 2026, 2:20 PM in Chicago.
    public int64 now () {
        TimeZone tz;
        try { tz = new TimeZone.identifier (ZONE); } catch (Error e) { tz = new TimeZone.offset (-6 * 3600); }
        return new DateTime (tz, 2026, 12, 17, 14, 20, 0).to_unix ();
    }

    public GenericArray<Place> places () {
        var list = new GenericArray<Place> ();
        list.add (new Place ("Chicago", 41.85, -87.65, "Illinois", "United States", ZONE));
        list.add (new Place ("Detroit", 42.33, -83.05, "Michigan", "United States", "America/Detroit"));
        list.add (new Place ("Pittsburgh", 40.44, -80.0, "Pennsylvania", "United States", "America/New_York"));
        return list;
    }

    /// The week's forecast for one of the example places, as the server's JSON (timeformat=unixtime). `shift` warms
    /// or cools every temperature by that many degrees, so the places differ.
    public string forecast_json (Place place, double shift = 0) {
        TimeZone tz;
        try { tz = new TimeZone.identifier (place.timezone ?? ZONE); } catch (Error e) { tz = new TimeZone.offset (-6 * 3600); }
        var start = new DateTime (tz, 2026, 12, 17, 0, 0, 0);
        double[] base_temp = { -1.5, -4, -2, 2.5, 3, -3, -6.5 };
        int[] day_codes = { 85, 73, 3, 63, 2, 1, 0 };
        double[] rain_sum = { 1.2, 6.5, 0, 8.4, 0, 0, 0 };
        double[] rain_max = { 70, 90, 20, 80, 10, 5, 0 };
        double[] wind_max = { 24, 31, 18, 27, 15, 12, 10 };
        double[] uv = { 1.0, 0.6, 0.8, 0.7, 1.3, 1.4, 1.5 };

        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("latitude"); b.add_double_value (place.latitude);
        b.set_member_name ("longitude"); b.add_double_value (place.longitude);
        b.set_member_name ("generationtime_ms"); b.add_double_value (0.5);
        b.set_member_name ("utc_offset_seconds"); b.add_int_value ((int64) (start.get_utc_offset () / TimeSpan.SECOND));
        b.set_member_name ("timezone"); b.add_string_value (place.timezone ?? ZONE);
        b.set_member_name ("timezone_abbreviation"); b.add_string_value (start.get_timezone_abbreviation ());
        b.set_member_name ("elevation"); b.add_double_value (180);

        // now: 2:15 PM, the quarter hour the server would give
        var now = new DateTime (tz, 2026, 12, 17, 14, 15, 0);
        b.set_member_name ("current");
        b.begin_object ();
        b.set_member_name ("time"); b.add_int_value (now.to_unix ());
        b.set_member_name ("interval"); b.add_int_value (900);
        b.set_member_name ("temperature_2m"); b.add_double_value (round1 (temp_at (base_temp, 0, 14.25) + shift));
        b.set_member_name ("relative_humidity_2m"); b.add_int_value (78);
        b.set_member_name ("apparent_temperature"); b.add_double_value (round1 (temp_at (base_temp, 0, 14.25) + shift - 5.2));
        b.set_member_name ("is_day"); b.add_int_value (1);
        b.set_member_name ("precipitation"); b.add_double_value (0);
        b.set_member_name ("weather_code"); b.add_int_value (2);
        b.set_member_name ("wind_speed_10m"); b.add_double_value (19.4);
        b.set_member_name ("wind_direction_10m"); b.add_int_value (248);
        b.set_member_name ("wind_gusts_10m"); b.add_double_value (34.2);
        b.set_member_name ("pressure_msl"); b.add_double_value (1018.3);
        b.end_object ();

        // every hour of the week
        int hours = 24 * base_temp.length;
        b.set_member_name ("hourly");
        b.begin_object ();
        b.set_member_name ("time");
        b.begin_array ();
        for (int i = 0; i < hours; i++) b.add_int_value (start.add_hours (i).to_unix ());
        b.end_array ();
        b.set_member_name ("temperature_2m");
        b.begin_array ();
        for (int i = 0; i < hours; i++) b.add_double_value (round1 (temp_at (base_temp, i / 24, i % 24) + shift));
        b.end_array ();
        b.set_member_name ("precipitation_probability");
        b.begin_array ();
        for (int i = 0; i < hours; i++) {
            var c = hour_code (day_codes, i / 24, i % 24);
            b.add_int_value (wet (c) ? 45 + (i * 7) % 40 : (i * 3) % 12);
        }
        b.end_array ();
        b.set_member_name ("weather_code");
        b.begin_array ();
        for (int i = 0; i < hours; i++) b.add_int_value (hour_code (day_codes, i / 24, i % 24));
        b.end_array ();
        b.set_member_name ("is_day");
        b.begin_array ();
        for (int i = 0; i < hours; i++) b.add_int_value ((i % 24) >= 7 && (i % 24) < 16 ? 1 : 0);
        b.end_array ();
        b.end_object ();

        // every day
        b.set_member_name ("daily");
        b.begin_object ();
        b.set_member_name ("time");
        b.begin_array ();
        for (int d = 0; d < base_temp.length; d++) b.add_int_value (start.add_days (d).to_unix ());
        b.end_array ();
        b.set_member_name ("weather_code");
        b.begin_array ();
        foreach (var c in day_codes) b.add_int_value (c);
        b.end_array ();
        // each day's high and low, from its hours
        b.set_member_name ("temperature_2m_max");
        b.begin_array ();
        for (int d = 0; d < base_temp.length; d++) b.add_double_value (round1 (extreme (base_temp, d, true) + shift));
        b.end_array ();
        b.set_member_name ("temperature_2m_min");
        b.begin_array ();
        for (int d = 0; d < base_temp.length; d++) b.add_double_value (round1 (extreme (base_temp, d, false) + shift));
        b.end_array ();
        b.set_member_name ("sunrise");
        b.begin_array ();
        for (int d = 0; d < base_temp.length; d++) b.add_int_value (start.add_days (d).add_minutes (7 * 60 + 14 + d / 3).to_unix ());
        b.end_array ();
        b.set_member_name ("sunset");
        b.begin_array ();
        for (int d = 0; d < base_temp.length; d++) b.add_int_value (start.add_days (d).add_minutes (16 * 60 + 22 + d / 2).to_unix ());
        b.end_array ();
        add_numbers (b, "precipitation_sum", rain_sum);
        add_numbers (b, "precipitation_probability_max", rain_max);
        add_numbers (b, "wind_speed_10m_max", wind_max);
        add_numbers (b, "uv_index_max", uv);
        b.end_object ();
        b.end_object ();

        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        return g.to_data (null);
    }

    /// Two alerts in the shape the National Weather Service answers, made up for the example's Thursday.
    public string alerts_json () {
        return """{"type":"FeatureCollection","features":[
            {"properties":{"id":"example-1","status":"Actual","messageType":"Alert","event":"Wind Advisory","severity":"Moderate",
             "areaDesc":"Example County","senderName":"Example weather office",
             "onset":"2026-12-17T12:00:00-06:00","expires":"2026-12-17T20:00:00-06:00","ends":"2026-12-17T20:00:00-06:00",
             "description":"* WHAT...West winds 25 to 35 mph with gusts up to 50 mph.\n\n* WHEN...Until 8 PM CST this evening.",
             "instruction":"Secure outdoor objects."}},
            {"properties":{"id":"example-2","status":"Actual","messageType":"Alert","event":"Winter Storm Warning","severity":"Severe",
             "areaDesc":"Example County; Lakeside","senderName":"Example weather office",
             "onset":"2026-12-18T06:00:00-06:00","expires":"2026-12-18T00:00:00-06:00","ends":"2026-12-19T00:00:00-06:00",
             "description":"* WHAT...Heavy snow expected. Total snow accumulations of\n5 to 8 inches.\n\n* IMPACTS...Travel could be very difficult.",
             "instruction":"If you must travel, keep an extra flashlight, food and water in\nyour vehicle in case of an emergency."}}]}""";
    }

    private void add_numbers (Json.Builder b, string name, double[] values) {
        b.set_member_name (name);
        b.begin_array ();
        foreach (var v in values) b.add_double_value (v);
        b.end_array ();
    }

    /// The day's mean (moving towards the next day's through the day) plus a swing of three degrees, warmest at 3 PM.
    private double temp_at (double[] base_temp, int day, double hour) {
        double next = day + 1 < base_temp.length ? base_temp[day + 1] : base_temp[day];
        double mean = base_temp[day] + (next - base_temp[day]) * hour / 24;
        return mean + 3 * Math.sin (2 * Math.PI * (hour - 9) / 24);
    }

    private double extreme (double[] base_temp, int day, bool highest) {
        double e = temp_at (base_temp, day, 0);
        for (int h = 1; h < 24; h++) {
            var t = temp_at (base_temp, day, h);
            if (highest ? t > e : t < e) e = t;
        }
        return e;
    }

    private double round1 (double v) { return Math.round (v * 10) / 10; }

    private bool wet (int code) { return code >= 51; }

    /// The hours' codes: the day's weather in the middle of it, quieter at either end.
    private int hour_code (int[] day_codes, int day, int hour) {
        var c = day_codes[day];
        if (day == 0) {
            if (hour < 9) return 3;
            if (hour < 16) return 2;
            if (hour < 20) return 85;
            return 3;
        }
        if (c >= 51 && (hour < 6 || hour >= 21)) return 3;
        if (c == 73 && hour < 11) return 71;
        if (c == 63 && hour < 12) return 61;
        return c;
    }
}

}
