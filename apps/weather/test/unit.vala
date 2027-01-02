// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's model: weather codes, units, the forecast read from the server's JSON, clocks, places (found, typed and
// kept), settings, the kept forecasts, the pictures, and the forecast and place search servers through a stand-in
// server on this computer (no network in tests).
using Weather;

string dir;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) { if (!ok) error ("%s", what); }

void near (double got, double want, double tol, string what) {
    if (Math.fabs (got - want) > tol) error ("%s: got %.6f, expected %.6f", what, got, want);
}

string temp_file (string name) { return Path.build_filename (dir, name); }

Forecast sample_forecast () {
    try { return Forecast.parse (Sample.forecast_json (Sample.places ()[0])); }
    catch (Error e) { error ("the example forecast: %s", e.message); }
}

/// A server on this computer answering in place of Open-Meteo's; it notes what was asked.
class Stand : Object {
    public delegate void Answer (string path, HashTable<string, string>? query, Soup.ServerMessage msg);
    public Soup.Server server;
    public GenericArray<string> asked = new GenericArray<string> ();
    public GenericArray<string> agents = new GenericArray<string> ();
    public GenericArray<HashTable<string, string>?> queries = new GenericArray<HashTable<string, string>?> ();
    private Answer answer;
    public string base_url;

    public Stand (owned Answer answer) {
        this.answer = (owned) answer;
        server = (Soup.Server) Object.new (typeof (Soup.Server));
        server.add_handler (null, (s, msg, path, query) => {
            asked.add (path);
            agents.add (msg.get_request_headers ().get_one ("User-Agent") ?? "");
            queries.add (query);
            this.answer (path, query, msg);
        });
        try { server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY); }
        catch (Error e) { error ("the stand-in server: %s", e.message); }
        base_url = "http://127.0.0.1:%d".printf (server.get_uris ().data.get_port ());
    }

    public static void reply (Soup.ServerMessage msg, uint code, string body) {
        msg.set_status (code, null);
        msg.set_response ("application/json", Soup.MemoryUse.COPY, body.data);
    }
}

const string SEARCH = """{"results":[
 {"id":4250542,"name":"Springfield","latitude":39.80172,"longitude":-89.64371,"elevation":182.0,"feature_code":"PPLA",
  "country_code":"US","admin1_id":4896861,"timezone":"America/Chicago","population":114394,"country_id":6252001,
  "country":"United States","admin1":"Illinois","admin2":"Sangamon"},
 {"id":4409896,"name":"Springfield","latitude":37.21533,"longitude":-93.29824,"country_code":"US",
  "timezone":"America/Chicago","country":"United States","admin1":"Missouri"},
 {"id":1,"name":"Nowhere","latitude":120,"longitude":0},
 {"id":2,"latitude":1,"longitude":2},
 {"id":3,"name":"Null Island","latitude":0,"longitude":0}
],"generationtime_ms":0.6}""";

async void server_test () throws Error {
    var forecast = Sample.forecast_json (Sample.places ()[0]);
    var stand = new Stand ((path, query, msg) => {
        var name = query != null ? query.lookup ("name") : null;
        if (path == "/v1/forecast") Stand.reply (msg, 200, forecast);
        else if (path == "/alerts/active" && query.lookup ("point") == "41.85,-87.65") Stand.reply (msg, 200, Sample.alerts_json ());
        else if (path == "/alerts/active" && query.lookup ("point") == "43.65,-79.38")
            Stand.reply (msg, 400, """{"title":"Invalid Parameter","status":400,"detail":"Parameter \"point\" is invalid: out of bounds"}""");
        else if (path == "/alerts/active") Stand.reply (msg, 400, """{"title":"Bad Request","detail":"Bad Request"}""");
        else if (path == "/v1/search" && name == "Springfield, Illinois") Stand.reply (msg, 200, SEARCH);
        else if (path == "/v1/search" && name == "Atlantis") Stand.reply (msg, 200, """{"generationtime_ms":0.2}""");
        else if (path == "/bad/v1/forecast") Stand.reply (msg, 400, """{"error":true,"reason":"Latitude must be in range of -90 to 90°. Given: 91.0."}""");
        else if (path == "/busy/v1/forecast") Stand.reply (msg, 503, "<html>busy</html>");
        else if (path == "/slow-down/v1/forecast") Stand.reply (msg, 429, """{"error":true,"reason":"Daily API request limit exceeded."}""");
        else if (path == "/endless/v1/forecast") Stand.reply (msg, 200, string.nfill (4 * 1024 * 1024 + 1, ' '));
        else Stand.reply (msg, 404, "{}");
    });

    var net = new OpenMeteo (stand.base_url + "/", stand.base_url);
    var place = new Place ("Chicago", 41.8512345, -87.6498765, "Illinois", "United States");
    var body = yield net.forecast (place);
    var f = Forecast.parse (body);
    yes (f.days.length == 7, "the week came");
    eq (stand.asked[0], "/v1/forecast", "the forecast's path (the server's trailing slash dropped)");
    var q = stand.queries[0];
    eq (q.lookup ("latitude"), "41.85", "the latitude, rounded to about a kilometre");
    eq (q.lookup ("longitude"), "-87.65", "the longitude, rounded");
    eq (q.lookup ("timezone"), "auto", "the place's own clock");
    eq (q.lookup ("timeformat"), "unixtime", "times as Unix seconds");
    eq (q.lookup ("forecast_days"), "7", "a week");
    yes (q.lookup ("current").contains ("weather_code") && q.lookup ("daily").contains ("sunrise"), "what's asked for");
    yes (q.lookup ("temperature_unit") == null && q.lookup ("wind_speed_unit") == null, "metric, whatever the person shows");
    yes (stand.agents[0].has_prefix ("CrimsonWeather/1.0"), "it says who is asking: " + stand.agents[0]);
    yes (!stand.agents[0].contains ("Chicago"), "and nothing about the place");

    var found = yield net.search ("  Springfield, Illinois ");
    eq (stand.asked[1], "/v1/search", "the search's path");
    eq (stand.queries[1].lookup ("name"), "Springfield, Illinois", "what was typed, trimmed");
    eq (stand.queries[1].lookup ("count"), "10", "ten at most");
    yes (found.length == 3, "three usable places (one out of range, one without a name): %d".printf (found.length));
    eq (found[0].where, "Illinois, United States", "the first");
    eq (found[0].timezone, "America/Chicago", "its time zone");
    eq (found[2].name, "Null Island", "a place at 0, 0 is still a place");

    var none = yield net.search ("Atlantis");
    yes (none.length == 0, "nothing found is an empty list");
    int asked = stand.asked.length;
    var short = yield net.search ("x");
    yes (short.length == 0 && stand.asked.length == asked, "one letter isn't sent");

    try {
        yield new OpenMeteo (stand.base_url + "/bad", stand.base_url).forecast (place);
        error ("a refusal");
    } catch (NetError e) {
        yes (e.message.contains ("(400)") && e.message.contains ("Latitude must be in range"), e.message);
    }
    try {
        yield new OpenMeteo (stand.base_url + "/busy", stand.base_url).forecast (place);
        error ("busy");
    } catch (NetError e) { yes (e.message.contains ("busy (503)"), e.message); }
    try {
        yield new OpenMeteo (stand.base_url + "/slow-down", stand.base_url).forecast (place);
        error ("too many");
    } catch (NetError e) { yes (e.message.contains ("(429)") && e.message.has_prefix ("The forecast server"), e.message); }

    // the official alerts: the same rounding, and nothing else about the person
    var service = new AlertService (stand.base_url);
    asked = stand.asked.length;
    var alerts = Alerts.parse (yield service.alerts (place));
    yes (alerts.items.length == 2 && alerts.covered, "two alerts");
    eq (stand.queries[asked].lookup ("point"), "41.85,-87.65", "the place, rounded");
    yes (stand.queries[asked].size () == 2 && stand.queries[asked].lookup ("status") == "actual", "real alerts only");
    eq (stand.agents[asked], "CrimsonWeather/1.0", "the program's name and no more");
    yes ((yield service.alerts (new Place ("Toronto", 43.65, -79.38))) == null, "a place the service doesn't look after");
    asked = stand.asked.length;
    foreach (var far in new Place[] { new Place ("London", 51.51, -0.13), new Place ("Sydney", -33.87, 151.21) })
        yes ((yield service.alerts (far)) == null, far.name + " has none");
    yes (stand.asked.length == asked, "and the service isn't told of either");
    try {
        yield service.alerts (new Place ("Denver", 39.74, -104.98));
        error ("a refusal read as no alerts");
    } catch (NetError e) { yes (e.message.has_prefix ("The National Weather Service") && e.message.contains ("(400)"), e.message); }

    // far more than a forecast
    try {
        yield new OpenMeteo (stand.base_url + "/endless", stand.base_url).forecast (place);
        error ("too much");
    } catch (NetError e) { yes (e.message.has_prefix ("The forecast server sent more than expected"), e.message); }

    // a server that isn't there (nothing listens on port 1)
    try {
        yield new OpenMeteo ("http://127.0.0.1:1", stand.base_url).forecast (place);
        error ("unreachable");
    } catch (NetError e) { yes (e.message.contains ("couldn't be reached"), e.message); }

    // cancelled: the error says so, and nothing else
    var cancel = new Cancellable ();
    cancel.cancel ();
    try {
        yield net.forecast (place, cancel);
        error ("cancelled");
    } catch (IOError e) { yes (e is IOError.CANCELLED, e.message); }
}

int main (string[] args) {
    Test.init (ref args);
    Environment.set_variable ("TZ", "America/Chicago", true);
    try { dir = DirUtils.make_tmp ("weather-test-XXXXXX"); } catch (Error e) { error (e.message); }

    Test.add_func ("/conditions", () => {
        eq (Conditions.words (0), "Clear sky", "0");
        eq (Conditions.words (48), "Freezing fog", "48");
        eq (Conditions.words (85), "Light snow showers", "85");
        eq (Conditions.words (99), "Thunderstorm with heavy hail", "99");
        eq (Conditions.words (42), "No description", "a code the server doesn't use");
        yes (Conditions.sky (0) == Sky.CLEAR && Conditions.sky (1) == Sky.FEW_CLOUDS && Conditions.sky (3) == Sky.OVERCAST, "clouds");
        yes (Conditions.sky (57) == Sky.FREEZING && Conditions.sky (67) == Sky.FREEZING, "freezing drizzle and rain");
        yes (Conditions.sky (77) == Sky.SNOW && Conditions.sky (86) == Sky.SNOW_SHOWERS && Conditions.sky (96) == Sky.STORM, "snow and storms");
        yes (Conditions.sky (-1) == Sky.UNKNOWN, "unknown");
    });

    Test.add_func ("/skies", () => {
        yes (Conditions.sky_class (0, false) == "sky-clear-day" && Conditions.sky_class (82, true) == "sky-rain-night"
             && Conditions.sky_class (67, false) == "sky-snow-day", "each sky's colours");
        yes (Conditions.sky_class (42, false) == "" && Conditions.sky_class (-1, true) == "", "none for a code that isn't known");
        yes (Conditions.uv_words (0) == "Low" && Conditions.uv_words (2.4) == "Low" && Conditions.uv_words (2.5) == "Moderate"
             && Conditions.uv_words (7) == "High" && Conditions.uv_words (8) == "Very high" && Conditions.uv_words (11) == "Extreme"
             && Conditions.uv_words (double.NAN) == "", "the UV index in words");
    });

    Test.add_func ("/units", () => {
        var us = Units.for_locale ("en_US.UTF-8");
        yes (us.temp == TempUnit.FAHRENHEIT && us.wind == WindUnit.MPH && us.rain == RainUnit.INCH, "the United States");
        var uk = Units.for_locale ("en_GB.UTF-8@euro");
        yes (uk.temp == TempUnit.CELSIUS && uk.wind == WindUnit.KMH && uk.rain == RainUnit.MM, "elsewhere, metric");
        yes (Units.for_locale (null).temp == TempUnit.CELSIUS && Units.for_locale ("C").temp == TempUnit.CELSIUS, "no locale");
        yes (Units.for_locale ("es_US").temp == TempUnit.FAHRENHEIT, "any language in the United States");

        var m = new Units ();
        eq (m.temperature (7.4), "7°", "rounded");
        eq (m.temperature (-3.4), "−3°", "a minus sign");
        eq (m.temperature (-0.4), "0°", "no minus zero");
        eq (m.temperature (double.NAN), "–", "unknown");
        eq (us.temperature (0), "32°", "freezing in °F");
        eq (us.temperature (-40), "−40°", "where the scales meet");
        eq (us.temperature_unit, "°F", "°F");
        eq (m.wind_speed (19.4), "19 km/h", "km/h");
        eq (us.wind_speed (16.09344), "10 mph", "mph");
        m.wind = WindUnit.MS;
        eq (m.wind_speed (36), "10 m/s", "m/s");
        eq (m.amount (0), "0 mm", "no rain");
        eq (m.amount (1.24), "1.2 mm", "a little");
        eq (m.amount (12.6), "13 mm", "a lot, whole");
        eq (us.amount (25.4), "1.00 in", "an inch");
        eq (us.amount (0.1), "0 in", "too little to show in inches");
        eq (Units.percent (69.6), "70%", "per cent");
        eq (Units.compass (0), "N", "north");
        eq (Units.compass (248), "W", "west-south-west, on eight points");
        eq (Units.compass (225), "SW", "south-west");
        eq (Units.compass (-45), "NW", "negative");
        eq (Units.compass (359), "N", "nearly round");
        eq (Units.compass_words (180), "from the south", "in words");
        eq (Units.decimal (41.856, 2), "41.86", "a point");
        eq (us.to_text (), "fahrenheit,mph,inch", "written");
    });

    Test.add_func ("/forecast", () => {
        var f = sample_forecast ();
        eq (f.timezone, "America/Chicago", "its zone");
        near (f.latitude, 41.85, 1e-9, "its latitude");
        yes (f.now != null, "now");
        yes (f.now.code == 2 && f.now.is_day, "partly cloudy, by day");
        near (f.now.wind_speed, 19.4, 1e-9, "wind");
        near (f.now.pressure, 1018.3, 1e-9, "pressure");
        yes (f.hours.length == 168 && f.days.length == 7, "a week of hours and days");
        eq (Conditions.words (f.days[1].code), "Snow", "tomorrow's snow");
        yes (f.days[0].high > f.days[0].low, "high above low");

        var next = f.next_hours (Sample.now (), 24);
        yes (next.length == 24, "24 hours ahead");
        eq (Clock.hour (f.local (next[0].time), false), "2 PM", "from the hour we're in (2:20 PM)");
        eq (Clock.hour (f.local (next[1].time), true), "15:00", "then the next, on a 24-hour clock");
        var late = f.next_hours (f.hours[f.hours.length - 1].time + 1800, 24);
        yes (late.length == 1, "the last half hour of the week has one hour left");
        yes (f.next_hours (f.hours[f.hours.length - 1].time + 7200, 24).length == 0, "and then none");

        var days = f.days_from (Sample.now ());
        yes (days.length == 7, "the whole week from today");
        var later = f.days_from (Sample.now () + 2 * 86400);
        yes (later.length == 5 && later[0] == f.days[2], "two days on, from Saturday");
        double lo, hi;
        Forecast.span (days, out lo, out hi);
        near (lo, -9.5, 1e-9, "the week's coldest");
        near (hi, 5.8, 1e-9, "the week's warmest");
        yes (f.days[0].sunrise > f.days[0].date && f.days[0].sunset > f.days[0].sunrise, "the sun rises and sets that day");
        eq (Clock.time (f.local (f.days[0].sunrise), false), "7:14 AM", "sunrise");
        eq (Clock.time (f.local (f.days[0].sunset), true), "16:22", "sunset");

        // missing values are unknown, not zero
        try {
            var g = Forecast.parse ("""{"latitude":1,"longitude":2,"timezone":"Europe/Oslo","hourly":{"time":[1,3601],"temperature_2m":[null,4.5],"precipitation_probability":[null,null]},"daily":{"time":[0],"temperature_2m_max":[null]}}""");
            yes (g.now == null, "no current block");
            yes (g.hours[0].temperature.is_nan () && g.hours[1].temperature == 4.5, "a null temperature");
            yes (g.hours[1].rain_chance.is_nan () && g.hours[1].code == -1, "a null chance, a missing code");
            yes (g.days[0].high.is_nan () && g.days[0].sunrise == 0, "a day without figures");
            eq (g.zone ().get_identifier (), "Europe/Oslo", "the zone named");
        } catch (Error e) { error ("nulls: %s", e.message); }

        string[] bad = { "", "[]", "not json", """{"latitude":1}""", """{"latitude":1,"longitude":2}""",
                         """{"error":true,"reason":"Cannot initialize WeatherVariable from invalid String value tempeture_2m"}""" };
        foreach (var b in bad) {
            try { Forecast.parse (b); error ("read «%s»", b); }
            catch (Error e) { yes (e.message.length > 0, "an error for «%s»".printf (b)); }
        }
        try { Forecast.parse (bad[5]); } catch (Error e) { yes (e.message.contains ("tempeture_2m"), "the server's reason: " + e.message); }
    });

    Test.add_func ("/clock", () => {
        TimeZone tz;
        try { tz = new TimeZone.identifier ("America/Chicago"); } catch (Error e) { error (e.message); }
        var t = new DateTime (tz, 2026, 12, 17, 14, 5, 0);
        eq (Clock.time (t, false), "2:05 PM", "12-hour");
        eq (Clock.time (t, true), "14:05", "24-hour");
        eq (Clock.hour (new DateTime (tz, 2026, 12, 17, 0, 0, 0), false), "12 AM", "midnight");
        var today = new DateTime (tz, 2026, 12, 17, 9, 0, 0);
        eq (Clock.day (new DateTime (tz, 2026, 12, 17, 0, 0, 0), today), "Today", "today");
        eq (Clock.day (new DateTime (tz, 2026, 12, 18, 0, 0, 0), today), "Tomorrow", "tomorrow");
        eq (Clock.day (new DateTime (tz, 2026, 12, 19, 0, 0, 0), today), "Saturday", "then the day's name");
        eq (Clock.day (new DateTime (tz, 2027, 1, 1, 0, 0, 0), new DateTime (tz, 2026, 12, 31, 23, 0, 0)), "Tomorrow", "over the new year");
        var now = t.to_unix ();
        eq (Clock.updated (now - 600, now, false), "Updated 1:55 PM", "a few minutes ago");
        eq (Clock.updated (now - 86400, now, false), "Updated yesterday, 2:05 PM", "yesterday");
        eq (Clock.updated (now - 3 * 86400, now, true), "Updated Monday, 14:05", "this week");
        eq (Clock.updated (now - 40 * 86400, now, false), "Updated 7 November 2026", "long ago");
    });

    Test.add_func ("/coordinates", () => {
        double lat, lon;
        string[] good = { "41.85, -87.65", "41.85 -87.65", "41.85N 87.65W", "41.85° N, 87.65° W", "41,85; -87,65", "+41.85 −87.65", "41.85n87.65w" };
        foreach (var g in good) {
            yes (Place.parse_coordinates (g, out lat, out lon), "read «%s»".printf (g));
            near (lat, 41.85, 1e-9, g);
            near (lon, -87.65, 1e-9, g);
        }
        yes (Place.parse_coordinates ("-33.87 151.21", out lat, out lon) && lat < 0 && lon > 0, "Sydney");
        yes (Place.parse_coordinates ("33.87S, 151.21E", out lat, out lon) && lat < 0 && lon > 0, "Sydney, by hemisphere");
        string[] bad = { "", "Chicago", "41.85", "91, 0", "0, 181", "-41 S 10 E", "41.85, -87.65, 3", "41.85 N 87.65 N" };
        foreach (var b in bad) yes (!Place.parse_coordinates (b, out lat, out lon), "refused «%s»".printf (b));
    });

    Test.add_func ("/places", () => {
        var p = new Place ("Chicago", 41.85, -87.65, "Illinois", "United States", "America/Chicago");
        eq (p.where, "Illinois, United States", "where");
        eq (new Place ("Singapore", 1.29, 103.85, "Singapore", "Singapore").where, "", "a city that is its own country");
        eq (new Place ("Home", 1, 2).where, "", "only coordinates");
        eq (p.coordinates_text, "41.85° N, 87.65° W", "coordinates");
        eq (new Place ("Sydney", -33.87, 151.21).coordinates_text, "33.87° S, 151.21° E", "south and east");
        eq (p.key, "41.85_-87.65", "its key");
        yes (p.same_as (new Place ("Chicago (Loop)", 41.852, -87.648)), "within a kilometre is the same");
        yes (!p.same_as (new Place ("Evanston", 42.04, -87.69)), "the next town isn't");

        var file = temp_file ("places/places.json");
        var list = new PlaceList (file);
        list.load ();
        yes (list.items.length == 0, "none yet");
        list.add (p);
        list.add (new Place ("Home", 51.5, -0.12));
        var again = list.add (new Place ("Chicago again", 41.851, -87.651));
        yes (again == p && list.items.length == 2, "the same place once");
        list.move (list.items[1], -1);
        eq (list.items[0].name, "Home", "moved up");
        list.move (list.items[0], -1);
        eq (list.items[0].name, "Home", "the first stays first");
        try { list.save (); } catch (Error e) { error ("saved: %s", e.message); }

        var back = new PlaceList (file);
        back.load ();
        yes (back.items.length == 2, "two read back");
        eq (back.items[1].name, "Chicago", "in order");
        eq (back.items[1].region, "Illinois", "its region");
        eq (back.items[1].timezone, "America/Chicago", "its zone");
        yes (back.items[0].region == null && back.items[0].country == null, "none for Home");
        near (back.items[1].longitude, -87.65, 1e-9, "its longitude");
        back.remove (back.items[0]);
        yes (back.items.length == 1, "removed");

        // a list that can't be read is kept aside, not overwritten
        var broken = temp_file ("broken.json");
        try { FileUtils.set_contents (broken, "{\"Places\": [ {\"Name\": \"Half"); } catch (Error e) { error (e.message); }
        var b = new PlaceList (broken);
        Test.expect_message (null, LogLevelFlags.LEVEL_WARNING, "*couldn't be read*");
        b.load ();
        Test.assert_expected_messages ();
        yes (b.items.length == 0, "nothing read");
        yes (FileUtils.test (broken + ".unreadable", FileTest.EXISTS) && !FileUtils.test (broken, FileTest.EXISTS), "kept aside");

        // entries without what a place needs are skipped
        var odd = temp_file ("odd.json");
        try {
            FileUtils.set_contents (odd, """{"Places":[{"Name":"Ok","Latitude":1,"Longitude":2},{"Name":"","Latitude":1,"Longitude":2},
                {"Name":"Far","Latitude":95,"Longitude":2},{"Latitude":1,"Longitude":2},{"Name":"Text","Latitude":"1","Longitude":2},3]}""");
        } catch (Error e) { error (e.message); }
        var o = new PlaceList (odd);
        o.load ();
        yes (o.items.length == 1 && o.items[0].name == "Ok", "only the usable place");

        // the example list isn't written
        var ex = new PlaceList (temp_file ("never/places.json"));
        ex.keep = false;
        ex.items = Sample.places ();
        try { ex.save (); } catch (Error e) { error (e.message); }
        yes (!FileUtils.test (temp_file ("never"), FileTest.EXISTS), "nothing written for the example");

        try {
            yes (Place.parse_search ("""{"generationtime_ms":1}""").length == 0, "no results");
            Place.parse_search ("""{"error":true,"reason":"Parameter count must be between 1 and 100."}""");
            error ("a refusal read as places");
        } catch (Error e) { yes (e.message.contains ("between 1 and 100"), e.message); }
    });

    Test.add_func ("/settings", () => {
        var file = temp_file ("settings/settings.json");
        var s = WeatherSettings.load (file, "en_US.UTF-8");
        yes (s.alerts, "official alerts");
        yes (s.units.temp == TempUnit.FAHRENHEIT && s.keep_updated, "the region's units, kept up to date");
        eq (s.forecast_server, OpenMeteo.FORECAST_SERVER, "Open-Meteo's forecasts");
        s.units.temp = TempUnit.CELSIUS;
        s.units.wind = WindUnit.MS;
        s.keep_updated = false;
        s.alerts = false;
        s.forecast_server = "https://weather.example.org";
        s.shown = "41.85_-87.65";
        try { s.save (); } catch (Error e) { error (e.message); }
        var back = WeatherSettings.load (file, "en_US.UTF-8");
        yes (back.units.temp == TempUnit.CELSIUS && back.units.wind == WindUnit.MS && back.units.rain == RainUnit.INCH, "units read back");
        yes (!back.keep_updated, "not kept up to date");
        yes (!back.alerts, "no alerts");
        eq (back.forecast_server, "https://weather.example.org", "an organisation's own server");
        eq (back.search_server, OpenMeteo.SEARCH_SERVER, "the search unchanged");
        eq (back.shown, "41.85_-87.65", "the place last shown");

        var odd = temp_file ("odd-settings.json");
        try { FileUtils.set_contents (odd, """{"Temperature":"kelvin","ForecastServer":"ftp://x","SearchServer":"https://","KeepUpdated":"yes"}"""); }
        catch (Error e) { error (e.message); }
        var o = WeatherSettings.load (odd, "de_DE.UTF-8");
        yes (o.alerts, "settings from before the alerts have them on");
        yes (o.units.temp == TempUnit.CELSIUS, "an unknown unit: the region's");
        eq (o.forecast_server, OpenMeteo.FORECAST_SERVER, "an address that isn't a web server is ignored");
        eq (o.search_server, OpenMeteo.SEARCH_SERVER, "an address without a host is ignored");

        yes (OpenMeteo.usable_server ("https://api.open-meteo.com/") && OpenMeteo.usable_server ("http://10.0.0.5:8080"), "servers");
        yes (!OpenMeteo.usable_server ("api.open-meteo.com") && !OpenMeteo.usable_server (""), "not servers");

        var desktop = temp_file ("desktop.json");
        yes (!WeatherSettings.clock_24h (desktop), "no desktop settings: 12-hour");
        try { FileUtils.set_contents (desktop, """{"Theme":"Dark","Clock24h":true}"""); } catch (Error e) { error (e.message); }
        yes (WeatherSettings.clock_24h (desktop), "the desktop's 24-hour clock");
    });

    Test.add_func ("/cache", () => {
        var cache = new ForecastCache (temp_file ("cache"));
        var p = Sample.places ()[0];
        yes (cache.load (p) == null, "nothing kept yet");
        try { cache.save (p, Sample.forecast_json (p), 1797000000); } catch (Error e) { error (e.message); }
        var f = cache.load (p);
        yes (f != null && f.fetched == 1797000000 && f.days.length == 7, "kept, with when it came");
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (cache.path_for (p));
            var o = parser.get_root ().get_object ();
            eq (o.get_object_member ("Place").get_string_member ("Name"), "Chicago", "and for which place, for other programs");
            yes (o.get_object_member ("Forecast").has_member ("current"), "the server's answer as it came");
        } catch (Error e) { error (e.message); }
        try { FileUtils.set_contents (cache.path_for (p), "{\"Fetched\": 1, \"Forecast\": "); } catch (Error e) { error (e.message); }
        yes (cache.load (p) == null, "a broken file is fetched again");
        cache.forget (p);
        yes (!FileUtils.test (cache.path_for (p), FileTest.EXISTS), "forgotten");
        try { cache.save (p, "not json", 1); error ("kept something that isn't a forecast"); } catch (Error e) { }
    });

    Test.add_func ("/alerts", () => {
        Alerts a;
        try { a = Alerts.parse (Sample.alerts_json ()); } catch (Error e) { error (e.message); }
        var t = Sample.now ();
        eq (a.items[0].event, "Winter Storm Warning", "the gravest first");
        eq (a.items[0].when (t, false), "from tomorrow 6:00 AM until Saturday 12:00 AM", "one to come, on the place's clock");
        eq (a.items[1].when (t, true), "until 20:00", "one in force");
        yes (a.active (t).length == 2 && a.active (t + 6 * 3600).length == 1 && a.active (t + 3 * 86400).length == 0,
             "each goes when its weather ends, not when its message does");
        eq (Alert.flow (a.items[0].description), "* WHAT...Heavy snow expected. Total snow accumulations of 5 to 8 inches.\n\n"
            + "* IMPACTS...Travel could be very difficult.", "broken lines joined, paragraphs kept");
        eq (Alert.flow ("Stage   Flow\n12 ft   300\n- one\n- two"), "Stage   Flow\n12 ft   300\n- one\n- two", "tables and lists kept");

        const string LIST = """{"features":[{"properties":{"event":"Flood Watch","status":"%s","messageType":"%s","severity":"Unknown",
            "onset":null,"ends":null,"expires":"%s","description":null}}]}""";
        try {
            var b = Alerts.parse (LIST.printf ("Actual", "Alert", "2026-12-17T21:00:00+00:00"));
            eq (b.items[0].when (t, false) + b.items[0].severity + b.items[0].description, "", "nothing made up where the service is silent");
            yes (b.active (t).length == 1 && b.active (t + 3600).length == 0, "without an end, it goes with its message");
            yes (Alerts.parse (LIST.printf ("Exercise", "Alert", "")).items.length == 0, "no exercises");
            yes (Alerts.parse (LIST.printf ("Actual", "Cancel", "")).items.length == 0, "no cancellations");
            yes (Alerts.parse ("""{"features":[]}""").items.length == 0, "none");
        } catch (Error e) { error (e.message); }
        foreach (var bad in new string[] { "", "[]", "{}", """{"features":null}""", """{"features":[7]}""", """{"features":[{"properties":{}}]}""" }) {
            try { Alerts.parse (bad); error ("read «%s» as no alerts", bad); } catch (Error e) { }
        }

        var cache = new AlertCache (temp_file ("alerts"));
        var p = Sample.places ()[0];
        yes (cache.load (p) == null, "nothing kept yet");
        try { cache.save (p, Sample.alerts_json (), 1797000000); } catch (Error e) { error (e.message); }
        var kept = cache.load (p);
        yes (kept != null && kept.covered && kept.fetched == 1797000000 && kept.items.length == 2, "kept, with when they came");
        try { cache.save (p, "not json", 1); error ("kept something that isn't alerts"); } catch (Error e) { }
        yes (cache.load (p) != null, "a failed write leaves the last");
        try { cache.save (p, null, 5); } catch (Error e) { error (e.message); }
        yes (cache.load (p) != null && !cache.load (p).covered, "a place without alerts is remembered");
        try { FileUtils.set_contents (cache.path_for (p), """{"Fetched":5,"Covered":true,"Alerts":"""); } catch (Error e) { error (e.message); }
        yes (cache.load (p) == null, "a broken file isn't read as none");
        cache.forget (p);
        yes (!FileUtils.test (cache.path_for (p), FileTest.EXISTS), "forgotten");
    });

    Test.add_func ("/glyphs", () => {
        Sky[] all = { Sky.CLEAR, Sky.FEW_CLOUDS, Sky.PARTLY_CLOUDY, Sky.OVERCAST, Sky.FOG, Sky.DRIZZLE, Sky.RAIN, Sky.FREEZING,
                      Sky.SNOW, Sky.SHOWERS, Sky.SNOW_SHOWERS, Sky.STORM, Sky.UNKNOWN };
        foreach (var size in new int[] { 24, 96 }) {
            foreach (var sky in all) {
                foreach (var night in new bool[] { false, true }) {
                    var img = new Cairo.ImageSurface (Cairo.Format.ARGB32, size + 8, size + 8);
                    var cr = new Cairo.Context (img);
                    cr.set_source_rgb (1, 1, 1);
                    Glyph.draw (cr, sky, night, 4, 4, size);
                    img.flush ();
                    unowned uint8[] px = img.get_data ();
                    int stride = img.get_stride (), inked = 0, outside = 0, low = 0;
                    for (int y = 0; y < size + 8; y++)
                        for (int x = 0; x < size + 8; x++) {
                            var a = px[y * stride + x * 4 + 3];
                            if (a > 40) {
                                inked++;
                                if (x < 3 || y < 3 || x > size + 4 || y > size + 4) outside++;
                                if (y > 4 + size * 0.8) low++;
                            }
                        }
                    // what falls, under the cloud
                    if (sky in new Sky[] { Sky.DRIZZLE, Sky.RAIN, Sky.FREEZING, Sky.SNOW, Sky.SHOWERS, Sky.SNOW_SHOWERS, Sky.STORM })
                        yes (low > size / 4, "%s at %d has something falling (%d pixels)".printf (sky.to_string (), size, low));
                    int area = size * size;
                    yes (inked > area / 25, "%s %s at %d is drawn (%d pixels)".printf (sky.to_string (), night ? "night" : "day", size, inked));
                    yes (inked < area / 2, "%s at %d is lines, not a block (%d pixels)".printf (sky.to_string (), size, inked));
                    yes (outside == 0, "%s at %d stays in its square".printf (sky.to_string (), size));
                }
            }
        }
    });

    Test.add_func ("/server", () => {
        var loop = new MainLoop ();
        server_test.begin ((o, r) => { try { server_test.end (r); } catch (Error e) { error ("%s", e.message); } loop.quit (); });
        loop.run ();
    });

    var r = Test.run ();
    try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    return r;
}
