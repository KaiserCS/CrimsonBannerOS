// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's window: the places followed down the side, and for the one chosen the conditions now, the next 24 hours
// and the next 7 days. Forecasts come from Open-Meteo (openmeteo.vala) only for the place on screen; the last one of
// each place is kept, so it's still there without the network.
namespace Weather {

public class WeatherWindow : Gtk.ApplicationWindow {
    /// How old the forecast on screen may get before it's fetched again (while keep_updated is on).
    public const int64 STALE = 30 * 60;

    /// How old the alerts may get before they're asked for again, and the last answer before it no longer says there are none.
    public const int64 ALERTS_STALE = 5 * 60 - 30;
    public const int64 ALERTS_OLD = 60 * 60;

    private PlaceList places;
    private WeatherSettings settings;
    private ForecastCache cache;
    private OpenMeteo net;
    /// The screenshots' example: nothing fetched or saved, the clock stopped.
    private bool sample;
    private bool h24;

    private HashTable<string, Forecast> forecasts = new HashTable<string, Forecast> (str_hash, str_equal);
    private HashTable<string, string> problems = new HashTable<string, string> (str_hash, str_equal);
    private AlertService alert_service = new AlertService ();
    private AlertCache alert_cache;
    private HashTable<string, Alerts> alerts = new HashTable<string, Alerts> (str_hash, str_equal);
    private HashTable<string, string> alert_problems = new HashTable<string, string> (str_hash, str_equal);
    private Place? alerts_fetching;
    private Cancellable? alerts_cancel;
    private uint alerts_timer;
    /// The alerts' part of the page. It's drawn on its own, so a check every few minutes leaves the page where it's scrolled.
    private Gtk.Box? alerts_box;
    private Gtk.Label? alerts_note;
    private string alerts_drawn = "";
    private Place? shown;
    private Place? fetching;
    private Cancellable? fetch_cancel;
    private string page = "place";
    private uint timer;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box sheet;
    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    /// Under COMPACT wide the places fold away behind a key at the top, which shows them in place of the page.
    private const int COMPACT = 820;
    /// From ROOMY wide the six instruments stand in one row; under it, three to a row.
    private const int ROOMY = 1100;
    private bool compact;
    private bool roomy = true;
    private bool navigating;
    private Gtk.Button menu = new Gtk.Button ();
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);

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

    /// Weather's own parts (DESIGN.md, "The apps"); the deck's keys, wells and panels are deck.css's.
    private const string STYLE = """
        .weather-brand { font-size: 21px; font-weight: bold; margin: 0 0 14px 12px; }
        .weather-figure { font-feature-settings: "tnum"; }
        .weather-value { font-size: 15px; font-weight: 600; font-feature-settings: "tnum"; }
        button.nav.weather-place { padding: 6px 10px 6px 8px; margin-bottom: 2px; }
        /* the station: a pane of glass with the sky behind it, reflections leaning across it, the same in both themes */
        .sky-window { border-radius: 14px; border: 1px solid rgba(0, 0, 0, 0.62);
            box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.20), inset 0 1px rgba(255, 255, 255, 0.50),
                0 2px 3px rgba(0, 0, 0, 0.25), 0 6px 14px rgba(0, 0, 0, 0.30); }
        .sky-light { border-radius: 13px;
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 60px, transparent 130px),
                linear-gradient(123deg, transparent 12%, rgba(255, 255, 255, 0.10) 27%, transparent 27.3%,
                    transparent 58%, rgba(255, 255, 255, 0.07) 72%, transparent 88%),
                linear-gradient(to right, rgba(0, 0, 0, 0.26), rgba(0, 0, 0, 0.16) 45%, rgba(0, 0, 0, 0.0)); }
        .sky-words { padding: 14px 24px 16px; }
        /* panes laid over the sky, in the desktop's own glass (Crimson.glass_css) */
        .weather-glass { border-radius: 10px; }
        .weather-glass.instruments { padding: 16px 10px 14px; }
        .weather-glass.gadget { padding: 7px; }
        .instruments label.caption { color: rgba(255, 255, 255, 0.90); }
        .sky-words label, .instruments label { color: #FFFFFF; text-shadow: 0 1px 3px rgba(0, 0, 0, 0.55); }
        .sky-window .weather-now { font-size: 84px; font-weight: 300; font-feature-settings: "tnum"; margin: -14px 0 -10px -3px; }
        .sky-window .weather-words { font-size: 21px; font-weight: 600; }
        .station-lcd { border: none; border-radius: 8px; padding: 14px 20px;
            background-image: linear-gradient(170deg, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 42%);
            box-shadow: inset 0 3px 8px rgba(0, 0, 0, 0.95), inset 0 0 0 1px #000000, 0 1px rgba(255, 255, 255, 0.10); }
        .sky-small { min-width: 40px; min-height: 28px; border-radius: 6px; border: none;
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.35), 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px 2px rgba(0, 0, 0, 0.30); }
        /* the coming hours on a recorder's paper, which keeps its colours in both themes */
        .chart-tray { padding: 8px; border-radius: 10px; }
        .weather-chart:focus:focus-visible { outline-offset: -3px; }
        .weather-chart { border-radius: 3px; background-color: #FBF8EF; color: #2A2823;
            background-image: linear-gradient(to bottom, rgba(70, 50, 20, 0.12), rgba(70, 50, 20, 0) 10px); }
        .weather-alert { border-left: 4px solid @danger; padding: 2px 0 2px 12px; }
        window.high-contrast .weather-alert { border-left-color: white; }
        .weather-found > box { padding: 8px 0; border-bottom: 1px solid @rule; }
        .weather-found { padding: 4px 14px; border-radius: 10px; }
        .weather-found > box:last-child { border-bottom: none; }
        window.high-contrast .sky-window, window.high-contrast .weather-glass, window.high-contrast .station-lcd {
            background: black; box-shadow: none; border: 1px solid white; }
        window.high-contrast .sky-light { background: none; }
        window.high-contrast .weather-glass.gadget { padding: 0; border: none; }
        window.high-contrast .weather-chart { background: black; color: white; }
    """;

    public WeatherWindow (Gtk.Application app, PlaceList places, WeatherSettings settings, ForecastCache cache, bool sample = false) {
        Object (application: app, title: "Weather");
        set_default_size (1180, 860);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"
        this.places = places;
        this.settings = settings;
        this.cache = cache;
        alert_cache = new AlertCache (cache.folder);
        this.sample = sample;
        h24 = sample ? false : WeatherSettings.clock_24h ();
        net = new OpenMeteo (settings.forecast_server, settings.search_server);

        side.width_request = 214;
        side.hexpand = false;   // (the places' rows expand inside it; the side itself keeps its width)
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Label ("Weather");
        brand.add_css_class ("weather-brand");
        brand.xalign = 0;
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
        menu.add_css_class ("pill");
        menu.halign = Gtk.Align.START;
        menu.clicked.connect (() => { navigating = !navigating; lay_out (); });
        bar.margin_start = 14; bar.margin_top = 10; bar.margin_bottom = 10; bar.margin_end = 14;
        Crimson.on_glass (bar);
        bar.append (menu);
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        sheet = Crimson.deck_sheet (body, "beside");
        root.append (sheet);
        var whole = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        whole.append (bar);
        // let the window go narrower than the arrangement on screen needs, so the next one can take over (a window
        // snapped to half the screen is told its size once)
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        spread.hexpand = spread.vexpand = true;
        spread.child = root;
        whole.append (spread);
        child = whole;
        lay_out ();
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                // the page is drawn again to suit, once this layout is done
                if (compact != (w < COMPACT) || roomy != (w >= ROOMY))
                    Idle.add (() => { fit (w); return GLib.Source.REMOVE; });
            });
        });

        var css = new Gtk.CssProvider ();
        css.load_from_string (panes () + STYLE + sky_css (".sky-window") + sky_css (".sky-small"));
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);

        // F5 and Ctrl+R: refresh the place on screen
        var keys = new Gtk.ShortcutController ();
        keys.scope = Gtk.ShortcutScope.GLOBAL;
        foreach (var k in new string[] { "F5", "<Control>r" })
            keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (k),
                new Gtk.CallbackAction (() => { if (shown != null && page == "place") refresh (shown); return true; })));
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
            if (alerts_cancel != null) alerts_cancel.cancel ();
            if (alerts_timer != 0) { GLib.Source.remove (alerts_timer); alerts_timer = 0; }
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
        // and its alerts, which can be short warnings, every 5 minutes; those that are over go
        if (!sample) alerts_timer = Timeout.add_seconds (5 * 60, () => {
            if (shown != null) { maybe_update_alerts (shown); draw_alerts (shown); }
            return GLib.Source.CONTINUE;
        });
    }

    /// The panes over the sky, in the taskbar's glass: its tint and opacity as Settings has them.
    private static string panes () {
        int r, g, b, opacity;
        Crimson.Theme.glass_from_settings (out r, out g, out b, out opacity);
        return Crimson.glass_css (".weather-glass", 26)
            + ".weather-glass { background-color: %s; }\n".printf (Crimson.glass_colour (r, g, b, opacity));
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
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            b.add_css_class ("weather-place");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var f = forecasts.lookup (p.key);
            // the sky and temperature beside the name, while they're recent enough to be near the truth
            bool fresh = f != null && f.now != null && now () - f.now.time < 3 * 3600;
            if (fresh) row.append (sky_pane (f.now.code, !f.now.is_day, Conditions.words (f.now.code)));
            else {
                var pin = new Gtk.Image.from_icon_name ("mark-location-symbolic");
                pin.width_request = 40;
                pin.height_request = 28;
                pin.opacity = 0.55;
                row.append (pin);
            }
            var name = new Gtk.Label (p.name);
            name.xalign = 0;
            name.hexpand = true;
            name.ellipsize = Pango.EllipsizeMode.END;
            row.append (name);
            if (fresh) {
                var t = new Gtk.Label (settings.units.temperature (f.now.temperature));
                t.add_css_class ("weather-figure");
                row.append (t);
            }
            b.child = row;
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
        string[] pages = {
            "add", "Add a place", "list-add-symbolic",
            "settings", "Settings", "preferences-system-symbolic",
            "about", "About the forecasts", "help-about-symbolic"
        };
        for (int i = 0; i < pages.length; i += 3) {
            var id = pages[i];
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name (pages[i + 2]));
            row.append (new Gtk.Label (pages[i + 1]));
            b.child = row;
            if (page == id) b.add_css_class ("on");
            b.clicked.connect (() => { navigating = false; lay_out (); show_page (id); });
            nav.append (b);
        }
    }

    // ───────── pages ─────────

    /// Arranges the window for a width.
    public void fit (int width) {
        if (compact != (width < COMPACT)) navigating = false;
        compact = width < COMPACT;
        roomy = width >= ROOMY;
        lay_out ();
        redraw ();
    }

    /// The places beside the page; in a narrow window, one or the other, with a key to change between them.
    private void lay_out () {
        bar.visible = compact;
        side.visible = !compact || navigating;
        side.hexpand = compact;
        side.margin_end = compact ? 14 : 6;
        sheet.visible = !compact || !navigating;
        Crimson.sheet_place (sheet, compact ? "under-bar" : "beside");
        menu.label = navigating ? "Back" : "Places";
    }

    public void show_place (Place p) {
        shown = p;
        settings.shown = p.key;
        if (forecasts.lookup (p.key) == null) {
            Forecast? f = sample ? sample_forecast (p) : cache.load (p);
            if (f != null) forecasts.insert (p.key, f);
        }
        if (alerts.lookup (p.key) == null && settings.alerts) {
            Alerts? a = sample ? new Alerts () : alert_cache.load (p);
            if (sample) a.fetched = now ();
            if (a != null) alerts.insert (p.key, a);
        }
        navigating = false;
        lay_out ();
        show_page ("place");
        if (!sample) { maybe_update (p); maybe_update_alerts (p); }
    }

    public void show_page (string id) {
        page = id;
        if (id == "place" && shown == null) page = "add";
        alerts_box = null;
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
        col.margin_start = compact ? 14 : 22; col.margin_top = 18; col.margin_end = compact ? 14 : 28; col.margin_bottom = 28;
        return col;
    }

    private Gtk.Box head (string? kicker, string title, string? about) {
        var h = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        if (kicker != null) h.append (Crimson.kicker (kicker));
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
        refresh.tooltip_text = "Get the forecast and alerts again (F5)";
        refresh.sensitive = fetching != p;
        refresh.clicked.connect (() => this.refresh (p));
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

        alerts_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        alerts_drawn = "";
        draw_alerts (p);
        col.append (alerts_box);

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
        if (f.now != null) {
            col.append (station (f, today, t));
        }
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

    /// The official alerts in force, the gravest first, each with what to do and the service's own words folded away.
    /// Under them, or alone when there are none, whose they are and when they were checked.
    private void draw_alerts (Place p) {
        if (alerts_box == null || page != "place" || shown != p) return;
        var t = now ();
        var a = settings.alerts ? alerts.lookup (p.key) : null;
        var active = a != null ? a.active (t) : new GenericArray<Alert> ();
        var note = alerts_words (p, a, active.length, t);
        var drawing = "drawn";
        for (int i = 0; i < active.length; i++) drawing += "\n%s %s".printf (active[i].id, active[i].when (t, h24));
        if (drawing == alerts_drawn) {      // (an alert being read stays open)
            alerts_note.label = note;
            return;
        }
        alerts_drawn = drawing;
        Gtk.Widget? c;
        while ((c = alerts_box.get_first_child ()) != null) alerts_box.remove (c);
        var into = alerts_box;
        if (active.length > 0) {
            into = Crimson.panel (Gtk.Orientation.VERTICAL, 14);
            into.append (Crimson.kicker (active.length == 1 ? "Official alert" : "%d official alerts".printf (active.length), true));
            alerts_box.append (into);
        }
        for (int i = 0; i < active.length; i++) into.append (alert_row (active[i], t));
        alerts_note = new Gtk.Label (note);
        alerts_note.add_css_class ("caption");
        alerts_note.xalign = 0;
        alerts_note.wrap = true;
        alerts_note.accessible_role = Gtk.AccessibleRole.STATUS;
        into.append (alerts_note);
    }

    private string alerts_words (Place p, Alerts? a, int active, int64 t) {
        if (!settings.alerts) return "Official weather alerts are off in Settings.";
        if (a != null && !a.covered)
            return "Weather has no official alerts for this place. Check with its own weather service.";
        var problem = alert_problems.lookup (p.key);
        if (a == null) {
            if (alerts_fetching == p) return "Checking for official alerts…";
            return problem != null ? "Official alerts couldn't be checked. " + problem
                : "Official alerts haven't been checked. Press Refresh when this computer is online.";
        }
        var checked = Clock.updated (a.fetched, t, h24).replace ("Updated ", "");
        if (problem != null) return "Official alerts were last checked %s, and couldn't be checked again. %s".printf (checked, problem);
        if (t - a.fetched >= ALERTS_OLD) return "Official alerts were last checked %s. Press Refresh for any since.".printf (checked);
        if (sample && active > 0) return "Example alerts, made up for the pictures.";
        return active > 0 ? "From the National Weather Service. Checked %s.".printf (checked)
            : "No official alerts in force from the National Weather Service. Checked %s.".printf (checked);
    }

    private Gtk.Widget alert_row (Alert a, int64 t) {
        var row = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        row.add_css_class ("weather-alert");
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        top.append (new Gtk.Image.from_icon_name ("dialog-warning-symbolic"));
        var name = h2 (a.event);
        top.append (name);
        if (a.severity != "") {
            var badge = Crimson.badge (a.severity);
            badge.valign = Gtk.Align.CENTER;
            top.append (badge);
        }
        row.append (top);
        var when = a.when (t, h24);
        if (when != "") {
            var l = new Gtk.Label (when.substring (0, 1).up () + when.substring (1));
            l.xalign = 0;
            l.wrap = true;
            row.append (l);
        }
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        words.margin_top = 6;
        string[] parts = { "What to do", a.instruction, "The alert", a.description, "Where", a.area, "Issued by", a.sender };
        for (int i = 0; i < parts.length; i += 2) {
            if (parts[i + 1].strip () == "") continue;
            words.append (Crimson.kicker (parts[i]));
            var l = new Gtk.Label (Alert.flow (parts[i + 1]));
            l.xalign = 0;
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            words.append (l);
        }
        if (words.get_first_child () != null) {
            var more = new Gtk.Expander ("What to do and details");
            more.update_property (Gtk.AccessibleProperty.LABEL, "What to do and details: " + a.event, -1);
            more.child = words;
            row.append (more);
        }
        return row;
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

    /// A window on the sky: the conditions now written on it, today's high, low and chance of rain on the display
    /// beside them (under them in a narrow window), and the instruments below, on glass laid over the sky.
    private Gtk.Widget station (Forecast f, Day? today, int64 t) {
        var n = f.now;
        var u = settings.units;
        var words = Conditions.words (n.code);
        var colours = Conditions.sky_class (n.code, !n.is_day);
        bool plain = Crimson.Theme.high_contrast_from_settings ();
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        text.add_css_class ("sky-words");
        text.valign = Gtk.Align.FILL;
        var temp = new Gtk.Label (u.temperature (n.temperature));
        temp.add_css_class ("weather-now");
        temp.xalign = 0;
        temp.vexpand = true;
        temp.update_property (Gtk.AccessibleProperty.LABEL, "%s %s now".printf (u.temperature (n.temperature), u.temperature_unit), -1);
        text.append (temp);
        var sky = new Gtk.Label (words);
        sky.add_css_class ("weather-words");
        sky.xalign = 0;
        sky.wrap = true;
        text.append (sky);
        var feels = new Gtk.Label ("Feels like %s".printf (u.temperature (n.feels_like)));
        feels.xalign = 0;
        text.append (feels);

        // the painted sky runs behind the display too when that stands beside the words, its sun clear of it
        const int DISPLAY = 188;
        Gtk.Widget art;
        if (plain || colours == "") {
            art = new GlyphView (Conditions.sky (n.code), !n.is_day, 110, words);
            art.halign = Gtk.Align.END;
            art.margin_end = 28 + (compact || today == null ? 0 : DISPLAY);
        } else {
            art = new SkyArt.open (n.code, !n.is_day, compact || today == null ? 0 : DISPLAY);
        }
        text.hexpand = true;
        var beside = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        beside.append (text);
        var view = new Gtk.Overlay ();
        view.hexpand = true;
        view.height_request = 208;
        view.child = art;
        view.add_overlay (beside);
        view.set_measure_overlay (beside, true);
        var top = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        top.append (view);

        if (today != null) {
            var lcd = Crimson.lcd ({ "High", "Low", "Rain or snow" },
                { u.temperature (today.high), u.temperature (today.low), Units.percent (today.rain_chance) });
            lcd.add_css_class ("station-lcd");
            lcd.halign = Gtk.Align.FILL;
            lcd.homogeneous = true;
            if (!compact) { lcd.orientation = Gtk.Orientation.VERTICAL; lcd.spacing = 6; lcd.width_request = 158; lcd.vexpand = true; }
            else lcd.spacing = 12;
            for (var c = lcd.get_first_child (); c != null; c = c.get_next_sibling ()) c.valign = Gtk.Align.CENTER;
            lcd.update_property (Gtk.AccessibleProperty.LABEL, "Today: high %s, low %s, %s chance of rain or snow".printf (
                u.temperature (today.high), u.temperature (today.low), Units.percent (today.rain_chance)), -1);
            var gadget = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            gadget.add_css_class ("weather-glass");
            gadget.add_css_class ("gadget");
            gadget.margin_start = compact ? 12 : 0;
            gadget.margin_top = compact ? 0 : 12;
            gadget.margin_end = 12;
            gadget.append (lcd);
            if (compact) top.append (gadget); else beside.append (gadget);
        }

        var over = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        over.add_css_class ("sky-light");
        over.append (top);
        var dials = instruments (f, today, t);
        dials.margin_start = dials.margin_end = dials.margin_bottom = 12;
        over.append (dials);
        var window = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        window.add_css_class ("sky-window");
        window.add_css_class (colours != "" ? colours : "sky-overcast-day");
        window.overflow = Gtk.Overflow.HIDDEN;
        over.hexpand = true;
        window.append (over);
        return window;
    }

    /// The instruments on their pane of glass: each a dial or gauge, its figure, and what goes with it.
    private Gtk.Widget instruments (Forecast f, Day? today, int64 t) {
        var n = f.now;
        var u = settings.units;
        var panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        panel.add_css_class ("weather-glass");
        panel.add_css_class ("instruments");
        var grid = new Gtk.Grid ();     // (not a FlowBox: Tab stops at one with nothing in it to focus)
        grid.column_homogeneous = true;
        grid.column_spacing = 6;
        grid.row_spacing = 18;
        Gtk.Widget[] all = {};

        string wind = u.wind_speed (n.wind_speed), from = Units.compass_words (n.wind_direction);
        var compass = Units.compass (n.wind_direction);
        all += instrument ("Wind", new WindDial (n.wind_direction), compass != "" ? wind + " " + compass : wind,
            "Gusts " + u.wind_speed (n.gusts), from != "" ? wind + " " + from : wind);
        all += instrument ("Pressure", new ScaleDial (n.pressure, 960, 1060, 5, "hPa"),
            n.pressure.is_nan () ? "–" : "%d hPa".printf ((int) Math.round (n.pressure)), "At sea level");
        all += instrument ("Humidity", new ScaleDial (n.humidity, 0, 100, 10, "%"), Units.percent (n.humidity), "Relative");

        double rain = today != null ? today.rain_sum : double.NAN;
        all += instrument ("Rain and snow", new RainGauge (rain), u.amount (rain), "Today");
        double uv = today != null ? today.uv_max : double.NAN;
        all += instrument ("UV index", new ScaleDial (uv, 0, 12, 6, "UV", 8),
            uv.is_nan () ? "–" : "%d".printf ((int) Math.round (uv)), Conditions.uv_words (uv));

        double rise = double.NAN, fall = double.NAN;
        string light = "–", times = "";
        if (today != null && today.sunrise > 0 && today.sunset > today.sunrise) {
            var up = f.local (today.sunrise);
            var down = f.local (today.sunset);
            rise = hour_of (up);
            fall = hour_of (down);
            var minutes = (int) ((today.sunset - today.sunrise) / 60);
            light = "%d h %d min".printf (minutes / 60, minutes % 60);
            times = "%s to %s".printf (Clock.time (up, h24), Clock.time (down, h24));
        }
        all += instrument ("Daylight", new DayDial (rise, fall, hour_of (f.local (t))), light, times,
            times != "" ? "%s, sunrise and sunset %s".printf (light, times) : light);
        int columns = roomy ? 6 : 3;
        for (int k = 0; k < all.length; k++) {
            all[k].hexpand = true;
            grid.attach (all[k], k % columns, k / columns, 1, 1);
        }
        panel.append (grid);
        return panel;
    }

    private static double hour_of (DateTime t) { return t.get_hour () + t.get_minute () / 60.0; }

    /// `spoken`: the figure for screen readers, where the one written is short.
    private static Gtk.Widget instrument (string name, Gtk.Widget dial, string value, string note, string? spoken = null) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        col.valign = Gtk.Align.START;
        var k = Crimson.kicker (name);
        k.xalign = 0.5f;
        k.justify = Gtk.Justification.CENTER;
        k.margin_bottom = 8;
        col.append (k);
        col.append (dial);
        var v = new Gtk.Label (value);
        v.add_css_class ("weather-value");
        v.margin_top = 8;
        if (spoken != null) v.update_property (Gtk.AccessibleProperty.LABEL, spoken, -1);
        col.append (v);
        var c = new Gtk.Label (note);
        c.add_css_class ("caption");
        c.add_css_class ("weather-figure");
        c.wrap = true;
        c.justify = Gtk.Justification.CENTER;
        col.append (c);
        return col;
    }

    private Gtk.Widget hours_panel (Forecast f, int64 t) {
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        var hours = f.next_hours (t, 24);
        panel.append (Crimson.kicker ("Next 24 hours"));
        if (hours.length == 0) {
            panel.append (Crimson.muted ("The forecast has no hours ahead. Refresh to get a newer one."));
            return panel;
        }
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        var chart = new HourChart (f, hours, t, settings.units, h24);
        scroll.child = chart;
        scroll.propagate_natural_height = true;
        // where the hours don't all fit, the arrow keys move along them
        unowned HourChart strip = chart;      // (unowned: the handlers belong to what they'd hold)
        unowned Gtk.Adjustment adj = scroll.hadjustment;
        adj.changed.connect (() => { strip.focusable = adj.upper > adj.page_size + 1; });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Left && k != Gdk.Key.Right) return false;
            adj.value += (k == Gdk.Key.Left ? -1 : 1) * adj.page_size / 3;
            return true;
        });
        chart.add_controller (keys);
        var tray = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        tray.add_css_class ("deck-sunk");
        tray.add_css_class ("chart-tray");
        tray.append (scroll);
        panel.append (tray);
        var key = new Gtk.Label ("The line is the temperature, the bars the chance of rain or snow.");
        key.add_css_class ("caption");
        key.xalign = 0;
        key.wrap = true;
        panel.append (key);
        return panel;
    }

    private Gtk.Widget days_panel (Forecast f, GenericArray<Day> days, int64 t) {
        var u = settings.units;
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 4);
        panel.append (Crimson.kicker ("Next %d days".printf (days.length)));
        double week_lo, week_hi;
        Forecast.span (days, out week_lo, out week_hi);
        var grid = new Gtk.Grid ();
        grid.column_spacing = 12;
        grid.row_spacing = 10;
        grid.margin_top = 8;
        grid.accessible_role = Gtk.AccessibleRole.LIST;
        var today = f.local (t);
        for (int i = 0; i < days.length; i++) {
            var d = days[i];
            var name = Clock.day (f.local (d.date), today);
            var words = Conditions.words (d.code);
            var day = new Gtk.Label (name);
            day.xalign = 0;
            day.width_chars = 9;
            if (name == "Today") day.add_css_class ("h2");
            if (compact) {
                // a narrow window: the words under the day's name
                var both = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
                both.hexpand = true;
                both.append (day);
                var small = new Gtk.Label (words);
                small.add_css_class ("caption");
                small.xalign = 0;
                small.wrap = true;
                both.append (small);
                grid.attach (both, 0, i, 1, 1);
            } else {
                grid.attach (day, 0, i, 1, 1);
                var w = new Gtk.Label (words);
                w.xalign = 0;
                w.hexpand = true;
                w.width_chars = 6;
                w.ellipsize = Pango.EllipsizeMode.END;
                grid.attach (w, 2, i, 1, 1);
            }
            grid.attach (sky_pane (d.code, false, words), 1, i, 1, 1);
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

    private void refresh (Place p) {
        update (p);
        update_alerts (p);
    }

    private void maybe_update_alerts (Place p) {
        if (!settings.keep_updated) return;
        var a = alerts.lookup (p.key);
        // where the service looks after doesn't change from day to day: Refresh asks again
        if (a == null || (a.covered && now () - a.fetched > ALERTS_STALE)) update_alerts (p);
    }

    /// Asks for a place's official alerts now. A forecast that can't come doesn't stop them, nor they it.
    private void update_alerts (Place p) {
        if (sample || !settings.alerts || alerts_fetching == p) return;
        if (alerts_cancel != null) alerts_cancel.cancel ();
        var cancel = new Cancellable ();
        alerts_cancel = cancel;
        alerts_fetching = p;
        draw_alerts (p);
        alert_service.alerts.begin (p, cancel, (o, r) => {
            try {
                var body = alert_service.alerts.end (r);
                if (cancel.is_cancelled ()) return;
                var a = body != null ? Alerts.parse (body) : new Alerts ();
                a.covered = body != null;
                a.fetched = now ();
                alerts.insert (p.key, a);
                alert_problems.remove (p.key);
                try { alert_cache.save (p, body, a.fetched); }
                catch (Error e) { warning ("the alerts couldn't be kept: %s", e.message); }
            } catch (Error e) {
                if (cancel.is_cancelled ()) return;
                alert_problems.insert (p.key, e.message);
            }
            alerts_fetching = null;
            alerts_cancel = null;
            draw_alerts (p);
        });
    }

    private void stop_alerts () {
        if (alerts_cancel != null) alerts_cancel.cancel ();
        alerts_cancel = null;
        alerts_fetching = null;
    }

    private void forget_alerts (Place p) {
        alerts.remove (p.key);
        alert_problems.remove (p.key);
        if (!sample) alert_cache.forget (p);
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
            "Its forecast and alerts are forgotten too. You can add it again from Add a place.", { "Remove", "Cancel" }, 1, 0, true);
        if (answer != 0) return;
        places.remove (p);
        if (!sample) cache.forget (p);
        if (alerts_fetching == p) stop_alerts ();
        forget_alerts (p);
        forecasts.remove (p.key);
        problems.remove (p.key);
        save_places ();
        if (shown == p) shown = places.items.length > 0 ? places.items[0] : null;
        if (shown != null) show_place (shown); else show_page ("add");
    }

    // ───────── add a place ─────────

    private Gtk.Widget add_page () {
        var col = page_box ();
        col.append (head (null, "Add a place",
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
            var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            list.add_css_class ("deck-sunk");
            list.add_css_class ("weather-found");
            list.accessible_role = Gtk.AccessibleRole.LIST;
            for (int i = 0; i < found.length; i++) {
                var p = found[i];
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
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
        var crow = new Gtk.Box (compact ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 8);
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
        col.append (head (null, "Settings", null));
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

        var official = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        official.append (Crimson.kicker ("Official alerts"));
        var arow = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        const string ALERTS = "Show weather alerts from the National Weather Service";
        var al = new Gtk.Label (ALERTS);
        al.xalign = 0;
        al.hexpand = true;
        al.wrap = true;
        arow.append (al);
        var asw = new Gtk.Switch ();
        asw.active = settings.alerts;
        asw.valign = Gtk.Align.CENTER;
        asw.update_property (Gtk.AccessibleProperty.LABEL, ALERTS, -1);
        asw.notify["active"].connect (() => {
            settings.alerts = asw.active;
            save_settings ();
            // off, none are left behind to be read as if they were still being checked
            if (!asw.active) {
                stop_alerts ();
                for (int i = 0; i < places.items.length; i++) forget_alerts (places.items[i]);
            }
        });
        arow.append (asw);
        official.append (arow);
        official.append (Crimson.muted ("For the United States and its territories. While Weather is open, the place on screen is checked every 5 minutes, or only when you press Refresh if keeping up to date is off. Voice Assistant can read out the alerts kept here. Weather gives no warning while it's closed, so keep another way to hear of danger."));
        col.append (official);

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

    /// A setting with a few values: its name, then a key for each in a sunk tray, the one set pressed in.
    private Gtk.Widget choice (string name, string[] values, int at, owned Chosen chosen) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var l = new Gtk.Label (name);
        l.xalign = 0;
        l.width_chars = 16;
        row.append (l);
        var group = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        group.add_css_class ("deck-seg");
        group.accessible_role = Gtk.AccessibleRole.RADIO_GROUP;
        group.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        for (int i = 0; i < values.length; i++) {
            var b = new Gtk.Button.with_label (values[i]);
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
        col.append (head (null, "Where the forecasts come from",
            "Weather shows forecasts from Open-Meteo, which gathers the open forecasts of national weather services."));
        string[] sections = {
            "Open-Meteo", "A weather service run by OpenMeteo GmbH in Switzerland, free for non-commercial use, without an account. Its server is free software (AGPL-3.0) that anyone may run. Its forecasts are shared under CC BY 4.0: they may be used and passed on, with credit.",
            "The weather services behind it", "Open-Meteo combines the open forecast models of national and international weather services, among them NOAA (the United States), the Canadian Meteorological Centre, Germany's DWD, Météo-France, the Norwegian Meteorological Institute, the UK Met Office and the European Centre for Medium-Range Weather Forecasts. Each picks the best model for the place.",
            "Official alerts", "Weather alerts come from the National Weather Service, a public agency of the United States, and are shown in its own words. It looks after the United States and its territories, so Weather has none for places elsewhere. The service neither runs nor endorses Weather.",
            "Finding places", "Searching for a place sends what you type to Open-Meteo's place search, which answers from GeoNames, a gazetteer anyone may edit. Places given by their coordinates need no search.",
            "What leaves this computer", "Only when Weather is open: a place's coordinates, rounded to about a kilometre, when its forecast is fetched and, in or near the United States, when its alerts are, and what you type when you search. The requests name Weather, and no account, address book or location service is used. With \"Keep the forecast up to date\" off in Settings, nothing is fetched until you ask.",
            "On this computer", "Your places and settings are in %s; the last forecast and alerts of each place are kept in %s, so they can be read without the network.".printf (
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

    /// For the screenshots: a place (place, night), its alerts (alerts), a clear night (night), Add a place with a search's answer (add), Settings, About, or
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
        case "alerts":
            show_place (places.items[0]);
            try {
                var a = Alerts.parse (Sample.alerts_json ());
                a.fetched = now ();
                alerts.insert (shown.key, a);
            } catch (Error e) { warning ("the example alerts: %s", e.message); }
            show_page ("place");
            for (var c = alerts_box.get_first_child ().get_first_child (); c != null; c = c.get_next_sibling ())
                if (c.has_css_class ("weather-alert")) { ((Gtk.Expander) c.get_last_child ()).expanded = true; break; }
            break;
        case "night":
            show_place (places.items[0]);
            var f = forecasts.lookup (shown.key);
            f.now.is_day = false;
            f.now.code = 0;
            show_page ("place");
            break;
        case "settings": show_page ("settings"); break;
        case "about": show_page ("about"); break;
        case "offline":
            var p = places.items[places.items.length - 1];
            forecasts.remove (p.key);
            shown = p;
            problems.insert (p.key, "The forecast server couldn't be reached because this computer is offline. Connect, then try again.");
            show_page ("place");
            break;
        default:
            if (places.items.length > 0) show_place (places.items[0]);
            break;
        }
    }
}

}
