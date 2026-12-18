// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's window: the places followed down the side, and for the one chosen the conditions now, the next 24 hours
// and the next 7 days. Forecasts come from Open-Meteo (openmeteo.vala) only for the place on screen; the last one of
// each place is kept, so it's still there without the network.
namespace Weather {

public class WeatherWindow : Gtk.ApplicationWindow {
    /// How old the forecast on screen may get before it's fetched again (while keep_updated is on).
    public const int64 STALE = 30 * 60;

    private PlaceList places;
    private WeatherSettings settings;
    private ForecastCache cache;
    private OpenMeteo net;
    /// The screenshots' example: nothing fetched or saved, the clock stopped.
    private bool sample;
    private bool h24;

    private HashTable<string, Forecast> forecasts = new HashTable<string, Forecast> (str_hash, str_equal);
    private HashTable<string, string> problems = new HashTable<string, string> (str_hash, str_equal);
    private Place? shown;
    private Place? fetching;
    private Cancellable? fetch_cancel;
    private string page = "place";
    private uint timer;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

    // the Add a place page
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private GenericArray<Place>? found;
    private string? search_message;
    private bool searching;
    private Cancellable? search_cancel;
    private Gtk.Entry coord_name = new Gtk.Entry ();
    private Gtk.Entry coord_text = new Gtk.Entry ();
    private string? coord_message;

    // the Settings page
    private Gtk.Entry forecast_entry = new Gtk.Entry ();
    private Gtk.Entry search_entry = new Gtk.Entry ();
    private string? server_message;

    public WeatherWindow (Gtk.Application app, PlaceList places, WeatherSettings settings, ForecastCache cache, bool sample = false) {
        Object (application: app, title: "Weather");
        set_default_size (1080, 780);
        add_css_class ("deck-look");   // DESIGN.md, "Deck keys"
        this.places = places;
        this.settings = settings;
        this.cache = cache;
        this.sample = sample;
        h24 = sample ? false : WeatherSettings.clock_24h ();
        net = new OpenMeteo (settings.forecast_server, settings.search_server);

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 200;
        side.hexpand = false;   // (the places' rows expand inside it; the side itself keeps its width)
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        brand.margin_start = 10;
        brand.margin_bottom = 18;
        brand.append (Crimson.kicker ("Crimson Banner OS", true));
        brand.append (Crimson.display ("Weather"));
        side.append (brand);
        nav.accessible_role = Gtk.AccessibleRole.LIST;
        var nav_scroll = new Gtk.ScrolledWindow ();
        nav_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        nav_scroll.vexpand = true;
        nav_scroll.child = nav;
        side.append (nav_scroll);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        foot.margin_start = 10;
        foot.margin_end = 4;
        foot.margin_top = 8;
        foot.append (Crimson.kicker ("Forecasts"));
        foot.append (credit_label ());
        side.append (foot);

        body.hexpand = true;
        body.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        root.append (side);
        root.append (body);
        child = root;

        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            .weather-now { font-size: 64px; font-weight: 300; font-feature-settings: "tnum"; }
            .weather-figure { font-feature-settings: "tnum"; }
            .weather-hour { padding: 8px 4px; border-radius: 10px; }
            .weather-hour.now { background-color: @card; }
            .weather-day { padding: 6px 2px; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);

        // F5 and Ctrl+R: refresh the place on screen
        var keys = new Gtk.ShortcutController ();
        keys.scope = Gtk.ShortcutScope.GLOBAL;
        foreach (var k in new string[] { "F5", "<Control>r" })
            keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (k),
                new Gtk.CallbackAction (() => { if (shown != null && page == "place") update (shown); return true; })));
        add_controller (keys);

        search.placeholder_text = "City or town, such as Springfield, Illinois";
        search.hexpand = true;
        search.update_property (Gtk.AccessibleProperty.LABEL, "Place to search for", -1);
        search.activate.connect (() => find_places ());
        coord_name.placeholder_text = "Name, such as Home";
        coord_name.update_property (Gtk.AccessibleProperty.LABEL, "Name of the place", -1);
        coord_text.placeholder_text = "Latitude, longitude, such as 41.85, -87.65";
        coord_text.hexpand = true;
        coord_text.update_property (Gtk.AccessibleProperty.LABEL, "Coordinates of the place", -1);
        coord_text.activate.connect (add_by_coordinates);
        forecast_entry.text = settings.forecast_server;
        forecast_entry.hexpand = true;
        forecast_entry.update_property (Gtk.AccessibleProperty.LABEL, "Forecast server", -1);
        search_entry.text = settings.search_server;
        search_entry.hexpand = true;
        search_entry.update_property (Gtk.AccessibleProperty.LABEL, "Place search server", -1);

        close_request.connect (() => {
            if (fetch_cancel != null) fetch_cancel.cancel ();
            if (search_cancel != null) search_cancel.cancel ();
            if (timer != 0) { GLib.Source.remove (timer); timer = 0; }
            save_settings ();
            return false;
        });

        // the forecasts kept from before, so the side shows each place's temperature
        for (int i = 0; i < places.items.length; i++) {
            var p = places.items[i];
            Forecast? f = sample ? sample_forecast (p) : cache.load (p);
            if (f != null) forecasts.insert (p.key, f);
        }

        // the place last shown, else the first
        Place? first = null;
        for (int i = 0; i < places.items.length; i++) if (places.items[i].key == settings.shown) first = places.items[i];
        if (first == null && places.items.length > 0) first = places.items[0];
        if (first != null) show_place (first); else show_page ("add");

        // while the window is open: the place on screen once its forecast is over half an hour old
        if (!sample) timer = Timeout.add_seconds (15 * 60, () => {
            if (settings.keep_updated && shown != null) maybe_update (shown);
            return GLib.Source.CONTINUE;
        });
    }

    private int64 now () { return sample ? Sample.now () : get_real_time () / 1000000; }

    private void save_settings () {
        try { settings.save (); } catch (Error e) { warning ("the settings couldn't be saved: %s", e.message); }
    }

    private void save_places () {
        try { places.save (); }
        catch (Error e) { Crimson.tell.begin (this, "The places couldn't be saved", e.message + " They're kept until Weather closes."); }
    }

    private Gtk.Label credit_label () {
        var l = new Gtk.Label (null);
        l.set_markup ("Weather data by <a href=\"https://open-meteo.com/\">Open-Meteo.com</a> (CC BY 4.0)");
        l.add_css_class ("caption");
        l.xalign = 0;
        l.wrap = true;
        l.max_width_chars = 26;
        return l;
    }

    // ───────── the sidebar ─────────

    private void fill_nav () {
        Gtk.Widget? c;
        while ((c = nav.get_first_child ()) != null) nav.remove (c);
        for (int i = 0; i < places.items.length; i++) {
            var p = places.items[i];
            var b = Crimson.nav (p.name);
            var f = forecasts.lookup (p.key);
            // the temperature beside the name, while it's recent enough to be near the truth
            if (f != null && f.now != null && now () - f.now.time < 3 * 3600) {
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                var name = new Gtk.Label (p.name);
                name.xalign = 0;
                name.hexpand = true;
                name.ellipsize = Pango.EllipsizeMode.END;
                row.append (name);
                var t = new Gtk.Label (settings.units.temperature (f.now.temperature));
                t.add_css_class ("muted");
                t.add_css_class ("weather-figure");
                row.append (t);
                b.child = row;
            }
            b.tooltip_text = p.where != "" ? p.where : p.coordinates_text;
            if (page == "place" && shown == p) b.add_css_class ("on");
            b.clicked.connect (() => show_place (p));
            nav.append (b);
        }
        if (places.items.length > 0) {
            var sep = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
            sep.margin_top = 8; sep.margin_bottom = 8; sep.margin_start = 10; sep.margin_end = 10;
            nav.append (sep);
        }
        string[] pages = { "add", "Add a place", "settings", "Settings", "about", "About the forecasts" };
        for (int i = 0; i < pages.length; i += 2) {
            var id = pages[i];
            var b = Crimson.nav (pages[i + 1]);
            if (page == id) b.add_css_class ("on");
            b.clicked.connect (() => show_page (id));
            nav.append (b);
        }
    }

    // ───────── pages ─────────

    public void show_place (Place p) {
        shown = p;
        settings.shown = p.key;
        if (forecasts.lookup (p.key) == null) {
            Forecast? f = sample ? sample_forecast (p) : cache.load (p);
            if (f != null) forecasts.insert (p.key, f);
        }
        show_page ("place");
        if (!sample) maybe_update (p);
    }

    public void show_page (string id) {
        page = id;
        if (id == "place" && shown == null) page = "add";
        Gtk.Widget? c;
        while ((c = body.get_first_child ()) != null) body.remove (c);
        fill_nav ();
        Gtk.Widget content;
        switch (page) {
        case "add": content = add_page (); break;
        case "settings": content = settings_page (); break;
        case "about": content = about_page (); break;
        default: content = place_page (shown); break;
        }
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = content;
        body.append (scroll);
    }

    /// Draws the page again where it is (after a forecast arrives, or a setting changes).
    private void redraw () { show_page (page); }

    private Gtk.Box page_box () {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = 22; col.margin_top = 18; col.margin_end = 28; col.margin_bottom = 28;
        return col;
    }

    private Gtk.Box head (string kicker, string title, string? about) {
        var h = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        h.append (Crimson.kicker (kicker, true));
        h.append (Crimson.display (title));
        if (about != null) h.append (Crimson.muted (about));
        return h;
    }

    private static Gtk.Label h2 (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("h2");
        l.xalign = 0;
        l.wrap = true;
        return l;
    }

    // ───────── a place ─────────

    private Gtk.Widget place_page (Place p) {
        var col = page_box ();
        var f = forecasts.lookup (p.key);
        var t = now ();

        // the name, where it is, and the actions
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var words = head (p.where != "" ? p.where : p.coordinates_text, p.name, null);
        words.hexpand = true;
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (sample) line.append (Crimson.badge ("Example"));
        var status = new Gtk.Label (status_text (p, f, t));
        status.add_css_class ("caption");
        status.xalign = 0;
        status.wrap = true;
        status.accessible_role = Gtk.AccessibleRole.STATUS;
        line.append (status);
        words.append (line);
        top.append (words);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.valign = Gtk.Align.START;
        actions.margin_top = 6;
        var refresh = Crimson.pill ("Refresh");
        refresh.tooltip_text = "Get the forecast again (F5)";
        refresh.sensitive = fetching != p;
        refresh.clicked.connect (() => update (p));
        actions.append (refresh);
        var remove = Crimson.pill ("Remove");
        remove.tooltip_text = "Stop following this place";
        remove.clicked.connect (() => remove_place.begin (p));
        actions.append (remove);
        top.append (actions);
        col.append (top);

        var problem = problems.lookup (p.key);
        if (problem != null) {
            var panel = Crimson.panel ();
            panel.append (h2 (f != null ? "This forecast may be out of date" : "No forecast yet"));
            panel.append (Crimson.muted (problem));
            if (f == null) panel.append (Crimson.muted ("The forecast is kept on this computer once it's here, for when the network isn't."));
            col.append (panel);
        }

        if (f == null) {
            if (problem == null || fetching == p) {
                var empty = fetching == p
                    ? Crimson.empty_state ("content-loading-symbolic", "Asking for the forecast…", "Open-Meteo is asked for %s's forecast. It's kept on this computer once it's here.".printf (p.name))
                    : Crimson.empty_state ("network-offline-symbolic", "No forecast here yet", "Press Refresh when this computer is online. The forecast is kept for when it isn't.");
                empty.margin_top = 60;
                col.append (empty);
            }
            return col;
        }

        var days = f.days_from (t);
        // today's figures only when the forecast's first day is today on the place's clock
        Day? today = null;
        if (days.length > 0) {
            var first = f.local (days[0].date), there = f.local (t);
            if (first.get_year () == there.get_year () && first.get_day_of_year () == there.get_day_of_year ()) today = days[0];
        }
        if (f.now != null) col.append (now_panel (f, today));
        col.append (hours_panel (f, t));
        if (days.length > 0) col.append (days_panel (f, days, t));

        var credit = credit_label ();
        credit.max_width_chars = 120;
        string elevation = f.elevation.is_nan () ? "" : ", %d m above the sea".printf ((int) Math.round (f.elevation));
        var fine = Crimson.muted ("The forecast is for %s%s, on %s's own clock (%s).".printf (
            new Place (p.name, f.latitude, f.longitude).coordinates_text, elevation, p.name, f.timezone));
        fine.add_css_class ("caption");
        col.append (fine);
        col.append (credit);
        return col;
    }

    /// "Updated 2:05 PM · 3:20 PM there", "Updating…", "An example forecast, made up for the pictures".
    private string status_text (Place p, Forecast? f, int64 t) {
        if (sample) return f != null ? "An example forecast, made up for the pictures" : "";
        var parts = new GenericArray<string> ();
        if (fetching == p) parts.add ("Updating…");
        else if (f != null && f.fetched > 0) parts.add (Clock.updated (f.fetched, t, h24));
        if (f != null) {
            var there = f.local (t);
            var here = new DateTime.from_unix_local (t);
            if (there.get_utc_offset () != here.get_utc_offset ()) parts.add ("%s there".printf (Clock.time (there, h24)));
        }
        var sb = new StringBuilder ();
        for (int i = 0; i < parts.length; i++) { if (i > 0) sb.append (" · "); sb.append (parts[i]); }
        return sb.str;
    }

    private Gtk.Widget now_panel (Forecast f, Day? today) {
        var n = f.now;
        var u = settings.units;
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 16);
        // the conditions, and today's readout beside them, or under them in a narrow window
        var row = new Gtk.FlowBox ();
        row.selection_mode = Gtk.SelectionMode.NONE;
        row.min_children_per_line = 1;
        row.max_children_per_line = 2;
        row.column_spacing = 22;
        row.row_spacing = 14;
        var conditions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 22);
        conditions.hexpand = true;
        var words = Conditions.words (n.code);
        conditions.append (new GlyphView (Conditions.sky (n.code), !n.is_day, 92, words));
        var big = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        big.valign = Gtk.Align.CENTER;
        var temp = new Gtk.Label (u.temperature (n.temperature));
        temp.add_css_class ("weather-now");
        temp.xalign = 0;
        temp.update_property (Gtk.AccessibleProperty.LABEL, "%s %s now".printf (u.temperature (n.temperature), u.temperature_unit), -1);
        big.append (temp);
        big.append (h2 (words));
        big.append (Crimson.muted ("Feels like %s".printf (u.temperature (n.feels_like))));
        conditions.append (big);
        row.append (conditions);
        if (today != null) {
            var lcd = Crimson.lcd ({ "High", "Low", "Rain or snow" },
                { u.temperature (today.high), u.temperature (today.low), Units.percent (today.rain_chance) });
            lcd.valign = Gtk.Align.CENTER;
            lcd.halign = Gtk.Align.END;
            lcd.update_property (Gtk.AccessibleProperty.LABEL, "Today: high %s, low %s, %s chance of rain or snow".printf (
                u.temperature (today.high), u.temperature (today.low), Units.percent (today.rain_chance)), -1);
            row.append (lcd);
        }
        for (var c = row.get_first_child (); c != null; c = c.get_next_sibling ()) c.focusable = false;
        panel.append (row);

        var grid = new Gtk.Grid ();
        grid.column_homogeneous = true;
        grid.row_spacing = 12;
        grid.column_spacing = 16;
        string wind = u.wind_speed (n.wind_speed);
        var compass = Units.compass (n.wind_direction);
        if (compass != "") wind += " " + compass;
        string[] figures = {
            "Wind", wind,
            "Gusts", u.wind_speed (n.gusts),
            "Humidity", Units.percent (n.humidity),
            "Pressure", n.pressure.is_nan () ? "–" : "%d hPa".printf ((int) Math.round (n.pressure)),
            "Sunrise", today != null && today.sunrise > 0 ? Clock.time (f.local (today.sunrise), h24) : "–",
            "Sunset", today != null && today.sunset > 0 ? Clock.time (f.local (today.sunset), h24) : "–",
            "Rain and snow", today != null ? u.amount (today.rain_sum) + " today" : "–",
            "UV index", today != null && !today.uv_max.is_nan () ? "%d".printf ((int) Math.round (today.uv_max)) : "–"
        };
        for (int i = 0; i < figures.length; i += 2) {
            var cell = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            cell.append (Crimson.kicker (figures[i]));
            var v = new Gtk.Label (figures[i + 1]);
            v.xalign = 0;
            v.add_css_class ("weather-figure");
            if (figures[i] == "Wind" && compass != "")
                v.update_property (Gtk.AccessibleProperty.LABEL, "%s %s".printf (u.wind_speed (n.wind_speed), Units.compass_words (n.wind_direction)), -1);
            cell.append (v);
            int k = i / 2;
            grid.attach (cell, k % 4, k / 4, 1, 1);
        }
        panel.append (grid);
        return panel;
    }

    private Gtk.Widget hours_panel (Forecast f, int64 t) {
        var u = settings.units;
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        panel.append (Crimson.kicker ("Next 24 hours"));
        var hours = f.next_hours (t, 24);
        if (hours.length == 0) {
            panel.append (Crimson.muted ("The forecast has no hours ahead. Refresh to get a newer one."));
            return panel;
        }
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        row.accessible_role = Gtk.AccessibleRole.LIST;
        for (int i = 0; i < hours.length; i++) {
            var h = hours[i];
            var cell = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            cell.add_css_class ("weather-hour");
            cell.accessible_role = Gtk.AccessibleRole.LIST_ITEM;
            cell.width_request = 58;
            bool current = h.time <= t && t < h.time + 3600;
            var when = current ? "Now" : Clock.hour (f.local (h.time), h24);
            if (current) cell.add_css_class ("now");
            var l = new Gtk.Label (when);
            l.add_css_class ("caption");
            cell.append (l);
            var words = Conditions.words (h.code);
            cell.append (new GlyphView (Conditions.sky (h.code), !h.is_day, 28, words));
            var temp = new Gtk.Label (u.temperature (h.temperature));
            temp.add_css_class ("weather-figure");
            cell.append (temp);
            var chance = new Gtk.Label (!h.rain_chance.is_nan () && h.rain_chance >= 10 ? Units.percent (h.rain_chance) : " ");
            chance.add_css_class ("caption");
            chance.add_css_class ("weather-figure");
            chance.tooltip_text = "Chance of rain or snow";
            cell.append (chance);
            cell.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s, %s%s".printf (when, u.temperature (h.temperature), words,
                h.rain_chance.is_nan () ? "" : ", %s chance of rain or snow".printf (Units.percent (h.rain_chance))), -1);
            row.append (cell);
        }
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        scroll.child = row;
        scroll.propagate_natural_height = true;
        panel.append (scroll);
        return panel;
    }

    private Gtk.Widget days_panel (Forecast f, GenericArray<Day> days, int64 t) {
        var u = settings.units;
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 4);
        panel.append (Crimson.kicker ("Next %d days".printf (days.length)));
        double week_lo, week_hi;
        Forecast.span (days, out week_lo, out week_hi);
        var grid = new Gtk.Grid ();
        grid.column_spacing = 10;
        grid.row_spacing = 2;
        grid.accessible_role = Gtk.AccessibleRole.LIST;
        var today = f.local (t);
        for (int i = 0; i < days.length; i++) {
            var d = days[i];
            var name = Clock.day (f.local (d.date), today);
            var words = Conditions.words (d.code);
            var day = new Gtk.Label (name);
            day.xalign = 0;
            day.width_chars = 9;
            day.add_css_class ("weather-day");
            if (name == "Today") day.add_css_class ("h2");
            grid.attach (day, 0, i, 1, 1);
            grid.attach (new GlyphView (Conditions.sky (d.code), false, 24, words), 1, i, 1, 1);
            var w = new Gtk.Label (words);
            w.xalign = 0;
            w.hexpand = true;
            w.ellipsize = Pango.EllipsizeMode.END;
            grid.attach (w, 2, i, 1, 1);
            var chance = new Gtk.Label (!d.rain_chance.is_nan () && d.rain_chance >= 10 ? Units.percent (d.rain_chance) : "");
            chance.add_css_class ("caption");
            chance.add_css_class ("weather-figure");
            chance.xalign = 1;
            chance.width_chars = 4;
            chance.tooltip_text = "Chance of rain or snow";
            grid.attach (chance, 3, i, 1, 1);
            var lo = new Gtk.Label (u.temperature (d.low));
            lo.add_css_class ("muted");
            lo.add_css_class ("weather-figure");
            lo.xalign = 1;
            lo.width_chars = 4;
            grid.attach (lo, 4, i, 1, 1);
            grid.attach (new RangeBar (d.low, d.high, week_lo, week_hi), 5, i, 1, 1);
            var hi = new Gtk.Label (u.temperature (d.high));
            hi.add_css_class ("weather-figure");
            hi.xalign = 1;
            hi.width_chars = 4;
            grid.attach (hi, 6, i, 1, 1);
            day.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s, low %s, high %s%s".printf (name, words,
                u.temperature (d.low), u.temperature (d.high),
                d.rain_chance.is_nan () ? "" : ", %s chance of rain or snow".printf (Units.percent (d.rain_chance))), -1);
        }
        panel.append (grid);
        return panel;
    }

    private Forecast? sample_forecast (Place p) {
        var list = Sample.places ();
        double shift = 0;
        for (int i = 0; i < list.length; i++) if (list[i].same_as (p)) shift = i * 1.5;
        try {
            var f = Forecast.parse (Sample.forecast_json (p, shift));
            f.fetched = Sample.now ();
            return f;
        } catch (Error e) { return null; }
    }

    // ───────── fetching ─────────

    private void maybe_update (Place p) {
        if (!settings.keep_updated) return;
        var f = forecasts.lookup (p.key);
        if (f == null || now () - f.fetched > STALE) update (p);
    }

    /// Fetches a place's forecast now (one at a time: a new request stops the last).
    public void update (Place p) {
        if (sample) return;
        if (fetching == p) return;
        if (fetch_cancel != null) fetch_cancel.cancel ();
        var cancel = new Cancellable ();
        fetch_cancel = cancel;
        fetching = p;
        if (page == "place" && shown == p) redraw ();
        var client = net;
        client.forecast.begin (p, cancel, (o, r) => {
            try {
                var body = client.forecast.end (r);
                var f = Forecast.parse (body);
                f.fetched = now ();
                forecasts.insert (p.key, f);
                problems.remove (p.key);
                try { cache.save (p, body, f.fetched); }
                catch (Error e) { warning ("the forecast couldn't be kept: %s", e.message); }
            } catch (Error e) {
                if (e is IOError.CANCELLED) return;
                var had = forecasts.lookup (p.key);
                problems.insert (p.key, had != null && had.fetched > 0
                    ? "%s The forecast below is the one from %s.".printf (e.message, Clock.updated (had.fetched, now (), h24).replace ("Updated ", ""))
                    : e.message);
            }
            if (fetch_cancel == cancel) { fetching = null; fetch_cancel = null; }
            if (page == "place" && shown == p) redraw (); else if (page == "place") fill_nav ();
        });
    }

    private async void remove_place (Place p) {
        var answer = yield Crimson.ask (this, "Remove %s?".printf (p.name),
            "Its forecast is forgotten too. You can add it again from Add a place.", { "Remove", "Cancel" }, 1, 0, true);
        if (answer != 0) return;
        places.remove (p);
        if (!sample) cache.forget (p);
        forecasts.remove (p.key);
        problems.remove (p.key);
        save_places ();
        if (shown == p) shown = places.items.length > 0 ? places.items[0] : null;
        if (shown != null) show_place (shown); else show_page ("add");
    }

    // ───────── add a place ─────────

    private Gtk.Widget add_page () {
        var col = page_box ();
        col.append (head ("Add a place", "Add a place",
            "Find a place by name, or give its coordinates. Searching sends what you type to the place search; coordinates need no network."));

        var by_name = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        by_name.append (Crimson.kicker ("By name"));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (search.get_parent () != null) search.unparent ();
        row.append (search);
        var go = Crimson.pill ("Search", true);
        go.sensitive = !searching;
        go.clicked.connect (() => find_places ());
        row.append (go);
        by_name.append (row);
        if (searching) by_name.append (Crimson.muted ("Asking the place search…"));
        if (search_message != null) by_name.append (Crimson.muted (search_message));
        if (found != null && found.length > 0) {
            var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            list.accessible_role = Gtk.AccessibleRole.LIST;
            for (int i = 0; i < found.length; i++) {
                var p = found[i];
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                r.margin_top = 4; r.margin_bottom = 4;
                r.accessible_role = Gtk.AccessibleRole.LIST_ITEM;
                var w = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
                w.hexpand = true;
                var n = new Gtk.Label (p.name);
                n.xalign = 0;
                n.add_css_class ("h2");
                w.append (n);
                var where = p.where;
                var c = new Gtk.Label (where != "" ? where + " · " + p.coordinates_text : p.coordinates_text);
                c.xalign = 0;
                c.add_css_class ("caption");
                w.append (c);
                r.append (w);
                var had = places.find (p);
                var add = Crimson.pill (had != null ? "Show" : "Add");
                add.valign = Gtk.Align.CENTER;
                add.update_property (Gtk.AccessibleProperty.LABEL, "%s %s, %s".printf (had != null ? "Show" : "Add", p.name, where), -1);
                add.clicked.connect (() => follow (p));
                r.append (add);
                list.append (r);
            }
            by_name.append (list);
        }
        col.append (by_name);

        var by_coords = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        by_coords.append (Crimson.kicker ("By coordinates"));
        by_coords.append (Crimson.muted ("Latitude first, then longitude, in degrees: north and east are positive, or write N, S, E or W after each."));
        var crow = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (coord_name.get_parent () != null) coord_name.unparent ();
        if (coord_text.get_parent () != null) coord_text.unparent ();
        coord_name.width_chars = 18;
        crow.append (coord_name);
        crow.append (coord_text);
        var cadd = Crimson.pill ("Add");
        cadd.clicked.connect (add_by_coordinates);
        crow.append (cadd);
        by_coords.append (crow);
        if (coord_message != null) by_coords.append (Crimson.muted (coord_message));
        col.append (by_coords);

        if (places.items.length == 0) {
            var first = Crimson.muted ("Your places are kept on this computer, and the forecast is fetched for the one on screen only.");
            first.add_css_class ("caption");
            col.append (first);
        }
        return col;
    }

    private void find_places () {
        var text = search.text.strip ();
        if (text.char_count () < 2) {
            found = null;
            search_message = "Write at least two letters of the place's name.";
            redraw ();
            return;
        }
        if (sample) return;
        if (search_cancel != null) search_cancel.cancel ();
        var cancel = new Cancellable ();
        search_cancel = cancel;
        searching = true;
        search_message = null;
        found = null;
        redraw ();
        var client = net;
        client.search.begin (text, cancel, (o, r) => {
            try {
                found = client.search.end (r);
                if (found.length == 0) search_message = "Nothing called “%s” was found. Try the nearest town, or give the coordinates.".printf (text);
            } catch (Error e) {
                if (e is IOError.CANCELLED) return;
                search_message = e.message;
            }
            if (search_cancel == cancel) { searching = false; search_cancel = null; }
            if (page == "add") redraw ();
            search.grab_focus ();
        });
    }

    private void follow (Place p) {
        var kept = places.add (p);
        save_places ();
        found = null;
        search_message = null;
        search.text = "";
        show_place (kept);
    }

    private void add_by_coordinates () {
        double lat, lon;
        if (!Place.parse_coordinates (coord_text.text, out lat, out lon)) {
            coord_message = "Those aren't coordinates Weather can read. Write the latitude, then the longitude, such as 41.85, -87.65.";
            redraw ();
            coord_text.grab_focus ();
            return;
        }
        var name = coord_name.text.strip ();
        var p = new Place (name != "" ? name : "%s, %s".printf (Units.decimal (lat, 2), Units.decimal (lon, 2)), lat, lon);
        coord_message = null;
        coord_name.text = "";
        coord_text.text = "";
        follow (p);
    }

    // ───────── settings ─────────

    private Gtk.Widget settings_page () {
        var col = page_box ();
        col.append (head ("Settings", "Settings", null));
        var u = settings.units;

        var units = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        units.append (Crimson.kicker ("Units"));
        units.append (choice ("Temperature", { "°C", "°F" }, u.temp == TempUnit.CELSIUS ? 0 : 1, (i) => {
            u.temp = i == 0 ? TempUnit.CELSIUS : TempUnit.FAHRENHEIT;
        }));
        int wind_at = u.wind == WindUnit.KMH ? 0 : (u.wind == WindUnit.MS ? 1 : 2);
        units.append (choice ("Wind", { "km/h", "m/s", "mph" }, wind_at, (i) => {
            u.wind = i == 0 ? WindUnit.KMH : (i == 1 ? WindUnit.MS : WindUnit.MPH);
        }));
        units.append (choice ("Rain and snow", { "mm", "in" }, u.rain == RainUnit.MM ? 0 : 1, (i) => {
            u.rain = i == 0 ? RainUnit.MM : RainUnit.INCH;
        }));
        col.append (units);

        var updates = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        updates.append (Crimson.kicker ("Updates"));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var l = new Gtk.Label ("Keep the forecast up to date while Weather is open");
        l.xalign = 0;
        l.hexpand = true;
        l.wrap = true;
        row.append (l);
        var sw = new Gtk.Switch ();
        sw.active = settings.keep_updated;
        sw.valign = Gtk.Align.CENTER;
        sw.update_property (Gtk.AccessibleProperty.LABEL, "Keep the forecast up to date while Weather is open", -1);
        sw.notify["active"].connect (() => { settings.keep_updated = sw.active; save_settings (); });
        row.append (sw);
        updates.append (row);
        updates.append (Crimson.muted ("On: the place on screen is fetched again when it's shown and every 15 minutes while its forecast is over half an hour old. Off: only when you press Refresh or add a place. Nothing is fetched while Weather is closed."));
        col.append (updates);

        var servers = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        servers.append (Crimson.kicker ("Servers"));
        servers.append (Crimson.muted ("Open-Meteo's server is free software (AGPL-3.0), so an organisation can run its own and give its address here."));
        foreach (var e in new Gtk.Entry[] { forecast_entry, search_entry }) if (e.get_parent () != null) e.unparent ();
        servers.append (labelled ("Forecast server", forecast_entry));
        servers.append (labelled ("Place search server", search_entry));
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var save = Crimson.pill ("Use these servers");
        save.clicked.connect (() => {
            var f = forecast_entry.text.strip (), s = search_entry.text.strip ();
            if (!OpenMeteo.usable_server (f) || !OpenMeteo.usable_server (s)) {
                server_message = "A server's address starts with https:// (or http://) and names its host, such as https://api.open-meteo.com.";
            } else {
                settings.forecast_server = f;
                settings.search_server = s;
                net = new OpenMeteo (f, s);
                save_settings ();
                server_message = "Saved. The next forecast and search use these servers.";
            }
            redraw ();
        });
        buttons.append (save);
        var reset = Crimson.pill ("Use Open-Meteo's");
        reset.clicked.connect (() => {
            forecast_entry.text = OpenMeteo.FORECAST_SERVER;
            search_entry.text = OpenMeteo.SEARCH_SERVER;
            settings.forecast_server = OpenMeteo.FORECAST_SERVER;
            settings.search_server = OpenMeteo.SEARCH_SERVER;
            net = new OpenMeteo ();
            save_settings ();
            server_message = "Saved. Open-Meteo's own servers are used again.";
            redraw ();
        });
        buttons.append (reset);
        servers.append (buttons);
        if (server_message != null) { servers.append (Crimson.muted (server_message)); server_message = null; }
        col.append (servers);
        return col;
    }

    private delegate void Chosen (int i);

    /// A setting with a few values: its name, then a pill for each, the one set marked.
    private Gtk.Widget choice (string name, string[] values, int at, owned Chosen chosen) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var l = new Gtk.Label (name);
        l.xalign = 0;
        l.width_chars = 16;
        row.append (l);
        var group = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        group.accessible_role = Gtk.AccessibleRole.RADIO_GROUP;
        group.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        for (int i = 0; i < values.length; i++) {
            var b = new Gtk.Button.with_label (values[i]);
            b.add_css_class ("pill");
            if (i == at) b.add_css_class ("on");
            b.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s%s".printf (name, values[i], i == at ? ", chosen" : ""), -1);
            int k = i;
            b.clicked.connect (() => { chosen (k); save_settings (); redraw (); });
            group.append (b);
        }
        row.append (group);
        return row;
    }

    private Gtk.Widget labelled (string name, Gtk.Widget field) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var l = new Gtk.Label (name);
        l.xalign = 0;
        l.width_chars = 18;
        row.append (l);
        row.append (field);
        return row;
    }

    // ───────── about ─────────

    private Gtk.Widget about_page () {
        var col = page_box ();
        col.append (head ("About the forecasts", "Where the forecasts come from",
            "Weather shows forecasts from Open-Meteo, which gathers the open forecasts of national weather services."));
        string[] sections = {
            "Open-Meteo", "A weather service run by OpenMeteo GmbH in Switzerland, free for non-commercial use, without an account. Its server is free software (AGPL-3.0) that anyone may run. Its forecasts are shared under CC BY 4.0: they may be used and passed on, with credit.",
            "The weather services behind it", "Open-Meteo combines the open forecast models of national and international weather services, among them NOAA (the United States), the Canadian Meteorological Centre, Germany's DWD, Météo-France, the Norwegian Meteorological Institute, the UK Met Office and the European Centre for Medium-Range Weather Forecasts. Each picks the best model for the place.",
            "Finding places", "Searching for a place sends what you type to Open-Meteo's place search, which answers from GeoNames, a gazetteer anyone may edit. Places given by their coordinates need no search.",
            "What leaves this computer", "Only when Weather is open: a place's coordinates, rounded to about a kilometre, when its forecast is fetched, and what you type when you search. The requests name Weather, and no account, address book or location service is used. With \"Keep the forecast up to date\" off in Settings, nothing is fetched until you ask.",
            "On this computer", "Your places and settings are in %s; the last forecast of each place is kept in %s, so it can be read without the network.".printf (
                tilde (Path.get_dirname (places.file)), tilde (cache.folder))
        };
        for (int i = 0; i < sections.length; i += 2) {
            var p = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
            p.append (h2 (sections[i]));
            p.append (Crimson.muted (sections[i + 1]));
            col.append (p);
        }
        var credit = credit_label ();
        credit.max_width_chars = 120;
        col.append (credit);
        return col;
    }

    /// A folder in the home folder as ~/…
    private static string tilde (string path) {
        var home = Environment.get_home_dir ();
        return path.has_prefix (home + "/") ? "~" + path.substring (home.length) : path;
    }

    // ───────── the screenshots ─────────

    /// For the screenshots: a place (place, night), Add a place with a search's answer (add), Settings, About, or
    /// a place with no forecast and the network gone (offline).
    public void show_sample (string id) {
        switch (id) {
        case "add":
            search.text = "Springfield";
            found = new GenericArray<Place> ();
            found.add (new Place ("Springfield", 39.80, -89.64, "Illinois", "United States"));
            found.add (new Place ("Springfield", 37.22, -93.30, "Missouri", "United States"));
            found.add (new Place ("Springfield", 42.10, -72.59, "Massachusetts", "United States"));
            found.add (new Place ("Springfield", 39.92, -83.81, "Ohio", "United States"));
            found.add (new Place ("Springfield", 44.05, -123.02, "Oregon", "United States"));
            show_page ("add");
            break;
        case "settings": show_page ("settings"); break;
        case "about": show_page ("about"); break;
        case "offline":
            var p = places.items[places.items.length - 1];
            forecasts.remove (p.key);
            shown = p;
            problems.insert (p.key, "The forecast server couldn't be reached. Check the connection and try again.");
            show_page ("place");
            break;
        default:
            if (places.items.length > 0) show_place (places.items[0]);
            break;
        }
    }
}

}
