// SPDX-License-Identifier: GPL-3.0-or-later
// Atlas: maps of the world that live on this computer. They come from the Mapsforge project (made from
// OpenStreetMap), one country or region at a time; once downloaded, the map, its search and everything on it work
// without the network.
namespace Atlas {

/// Atlas's own settings (~/.config/crimson-atlas/settings.json, the names Atlas 1 wrote): the map last open, where,
/// and the colours.
public class AtlasSettings : Object {
    public string? map;
    public double lat;
    public double lon;
    public int zoom;
    public string? theme;
    /// What the map doesn't show, by its name in MapView.
    public string[] hidden = {};
    public bool keep = true;

    private static string file () { return Path.build_filename (Environment.get_user_config_dir (), "crimson-atlas", "settings.json"); }

    public static AtlasSettings load () {
        var s = new AtlasSettings ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (file ());
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return s;
            var o = root.get_object ();
            if (o.has_member ("Map") && o.get_member ("Map").get_value_type () == typeof (string)) s.map = o.get_string_member ("Map");
            if (o.has_member ("Lat")) s.lat = o.get_double_member ("Lat");
            if (o.has_member ("Lon")) s.lon = o.get_double_member ("Lon");
            if (o.has_member ("Zoom") && o.get_member ("Zoom").get_value_type () != typeof (void)) s.zoom = (int) o.get_int_member ("Zoom");
            if (o.has_member ("Theme") && o.get_member ("Theme").get_value_type () == typeof (string)) s.theme = o.get_string_member ("Theme");
            if (o.has_member ("Hidden") && o.get_member ("Hidden").get_node_type () == Json.NodeType.ARRAY) {
                string[] hidden = {};
                foreach (var n in o.get_array_member ("Hidden").get_elements ()) if (n.get_value_type () == typeof (string)) hidden += n.get_string ();
                s.hidden = hidden;
            }
        } catch (Error e) { }
        return s;
    }

    public void save () {
        if (!keep) return;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Map"); if (map != null) b.add_string_value (map); else b.add_null_value ();
        b.set_member_name ("Lat"); b.add_double_value (lat);
        b.set_member_name ("Lon"); b.add_double_value (lon);
        b.set_member_name ("Zoom"); b.add_int_value (zoom);
        b.set_member_name ("Theme"); if (theme != null) b.add_string_value (theme); else b.add_null_value ();
        b.set_member_name ("Hidden");
        b.begin_array ();
        foreach (var h in hidden) b.add_string_value (h);
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        try {
            DirUtils.create_with_parents (Path.get_dirname (file ()), 0755);
            g.to_file (file ());
        } catch (Error e) { }
    }
}

public class AtlasWindow : Gtk.ApplicationWindow {
    private MapStore store;
    private bool offline;
    private AtlasSettings settings;
    private Mirror mirror = new Mirror ();
    internal MapView view = new MapView ();
    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label map_line = new Gtk.Label ("");
    private Gtk.Box body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private string page = "map";
    private Gtk.Widget? map_page_;
    private GenericArray<Place> places = new GenericArray<Place> ();
    private Cancellable? indexing;
    private Nearby? nearby;             // streets and useful places around the middle, once a search has read them
    private Cancellable? reading;
    internal Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box results = Crimson.panel (Gtk.Orientation.VERTICAL, 2);
    private RoutePanel routes;
    private Gtk.Button route_button = Crimson.pill ("Route");
    private Gtk.Button measure_button = Crimson.pill ("Measure");
    private Gtk.Box measuring = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Label measured = new Gtk.Label ("");
    private Gtk.Button measure_undo = Crimson.pill ("Undo");
    private Gtk.Button measure_clear = Crimson.pill ("Clear");
    private Place? pinned;       // the place found last: where a route asked for next goes
    private Gtk.Popover here = new Gtk.Popover ();
    private double here_lat;
    private double here_lon;
    private Gtk.DropDown map_pick = new Gtk.DropDown (new Gtk.StringList (null), null);
    private GenericArray<string> pick_files = new GenericArray<string> ();
    private bool filling_pick;
    private string? chosen;       // the place chosen, whose name the search box was filled with: no results for that
    private Gtk.Button theme_button;
    private Gtk.Label where = new Gtk.Label ("");

    // the Maps page
    internal string folder = "";
    internal GenericArray<Region>? regions;
    private string message = "";
    private bool message_bad;
    private bool listing;
    internal Region? downloading;
    internal int64 got;
    internal int64 total = -1;
    private Cancellable? download_cancel;

    /// offline: the screenshots' example; nothing fetched or saved.
    public AtlasWindow (Gtk.Application app, MapStore store, bool offline = false) {
        Object (application: app, title: "Atlas");
        set_default_size (1220, 820);
        add_css_class ("deck-look");   // DESIGN.md, "Deck keys"
        this.store = store;
        this.offline = offline;
        settings = offline ? new AtlasSettings () : AtlasSettings.load ();
        settings.keep = !offline;
        view.synchronous = offline;
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        view.use_palette (Palette.named (settings.theme ?? (mode == Crimson.Mode.LIGHT ? "day" : "night")));

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 206;
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        brand.margin_start = 10;
        brand.margin_bottom = 18;
        brand.append (Crimson.kicker ("CRIMSON BANNER OS", true));
        var name = new Gtk.Label ("Atlas");
        name.add_css_class ("display");
        name.xalign = 0;
        brand.append (name);
        side.append (brand);
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        foot.margin_start = 10;
        foot.margin_end = 4;
        // where the map is: here, as the bar over the map has no room for it
        where.add_css_class ("caption");
        where.add_css_class ("muted");
        where.add_css_class ("numeric");
        where.xalign = 0;
        where.margin_bottom = 8;
        foot.append (where);
        foot.append (Crimson.kicker ("THE WORLD, OFFLINE"));
        map_line.add_css_class ("caption");
        map_line.add_css_class ("muted");
        map_line.xalign = 0;
        map_line.wrap = true;
        map_line.wrap_mode = Pango.WrapMode.WORD_CHAR;
        map_line.max_width_chars = 24;
        foot.append (map_line);
        side.append (foot);
        string[] pages = { "map", "Map", "maps", "Maps", "about", "About the maps" };
        for (int i = 0; i < pages.length; i += 2) {
            var id = pages[i];
            var b = Crimson.nav (pages[i + 1]);
            b.set_data<string> ("page", id);
            b.clicked.connect (() => show_page (id));
            nav.append (b);
        }
        body.hexpand = true;
        body.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        root.append (side);
        root.append (body);
        child = root;

        theme_button = Crimson.pill ("Day");
        theme_button.clicked.connect (() => {
            view.use_palette (view.palette == Palette.day ? Palette.night : Palette.day);
            settings.theme = view.palette.name;
            theme_button.label = (view.palette == Palette.day ? "NIGHT" : "DAY");
        });
        theme_button.label = view.palette == Palette.day ? "NIGHT" : "DAY";
        theme_button.tooltip_text = "Day or night colours";
        view.view_changed.connect (() => where.label = where_text ());
        foreach (var h in settings.hidden) view.set_shown (h, false);
        search.placeholder_text = "Search places";
        search.tooltip_text = "Search places on this map, and streets and useful places near its middle";
        search.width_request = 220;
        search.search_changed.connect (show_results);
        search.activate.connect (() => {
            var found = Places.search (places, search.text, 1);
            if (found.length == 0 && nearby != null && serves ()) found = nearby.search (search.text, 1);
            if (found.length > 0) choose (found[0]);
        });
        results.halign = Gtk.Align.START;
        results.valign = Gtk.Align.START;
        results.margin_start = 10;
        results.margin_top = 56;
        results.width_request = 360;
        results.visible = false;
        var esc = new Gtk.EventControllerKey ();
        esc.key_pressed.connect ((val, code, state) => { if (val == Gdk.Key.Escape) { results.visible = false; return true; } return false; });
        search.add_controller (esc);
        routes = new RoutePanel (view, find_places, offline);
        routes.margin_start = 10;
        routes.margin_top = 56;
        routes.margin_bottom = 26;
        routes.visible = false;
        routes.closed.connect (() => { show_routes (false); view.grab_focus (); });
        route_button.tooltip_text = "Plan a route by car, by bicycle or on foot";
        route_button.clicked.connect (() => {
            if (routes.visible) { routes.clear (); show_routes (false); return; }
            show_routes (true);
            if (pinned != null) routes.go_to (pinned); else routes.ask ();
        });
        here_menu ();
        measure_button.tooltip_text = "Measure distances on the map";
        measure_button.clicked.connect (() => {
            view.measuring = !view.measuring;
            if (view.measuring) view.grab_focus ();
        });
        view.measure_changed.connect (say_measured);
        measure_panel ();
        map_pick.notify["selected"].connect (() => {
            if (filling_pick) return;
            var i = (int) map_pick.selected;
            if (i >= 0 && i < pick_files.length && (view.map == null || pick_files[i] != view.map.path)) open_map (pick_files[i]);
        });
        close_request.connect (() => {
            if (indexing != null) indexing.cancel ();
            if (reading != null) reading.cancel ();
            if (download_cancel != null) download_cancel.cancel ();
            if (!offline && view.map != null) {
                double lat, lon;
                view.center (out lat, out lon);
                settings.map = view.map.path; settings.lat = lat; settings.lon = lon; settings.zoom = view.zoom;
            }
            settings.save ();
            return false;
        });

        var maps = store.maps ();
        string? first = null;
        for (int i = 0; i < maps.length; i++) if (maps[i] == settings.map) first = maps[i];
        bool restore = first != null && settings.zoom > 0;
        if (first == null && maps.length > 0) first = maps[0];
        show_page ("map");
        if (first != null) {
            var f = first;
            if (offline) open_map (f);
            // once the window has its size, so the map fits it
            else Idle.add (() => {
                if (restore) open_map (f, { settings.lat, settings.lon }, settings.zoom); else open_map (f);
                return GLib.Source.REMOVE;
            });
        }
    }

    /// The map's colours, by name ("day", "night").
    public void use_colours (string name) {
        view.use_palette (Palette.named (name));
        theme_button.label = view.palette == Palette.day ? "NIGHT" : "DAY";
    }

    public void show_page (owned string id) {
        page = id;
        for (var c = nav.get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (c.get_data<string> ("page") == id) c.add_css_class ("on"); else c.remove_css_class ("on");
        }
        where.visible = id == "map";
        map_line.label = "Maps are kept in " + store.folder;
        Gtk.Widget? c;
        while ((c = body.get_first_child ()) != null) body.remove (c);
        results.visible = false;
        if (id == "map") {
            if (map_page_ == null) map_page_ = map_page ();
            body.append (map_page_);
            return;
        }
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = id == "maps" ? maps_page () : about_page ();
        body.append (scroll);
    }

    private void refresh () { if (page != "map") show_page (page); }

    private void say (string text, bool bad = false) { message = text; message_bad = bad; }

    private static Gtk.Label muted (string text) {
        var l = Crimson.muted (text);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 110;
        return l;
    }

    private Gtk.Box page_box (string kicker, string title, string about) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        col.margin_start = 22; col.margin_top = 18; col.margin_end = 28; col.margin_bottom = 32;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        head.append (Crimson.kicker (kicker, true));
        head.append (Crimson.display (title));
        head.append (muted (about));
        col.append (head);
        if (message.length > 0) {
            var t = new Gtk.Label (message);
            t.wrap = true;
            t.xalign = 0;
            t.add_css_class ("h2");
            if (message_bad) t.add_css_class ("error");
            var p = Crimson.panel ();
            p.append (t);
            col.append (p);
            message = "";
        }
        return col;
    }

    // ───────── the map ─────────

    private Gtk.Widget map_page () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.margin_start = 10; bar.margin_top = 14; bar.margin_end = 16; bar.margin_bottom = 10;
        bar.append (search);
        map_pick.width_request = 180;
        map_pick.tooltip_text = "The map to show";
        bar.append (map_pick);
        bar.append (route_button);
        bar.append (measure_button);
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        bar.append (gap);
        var whole = Crimson.pill ("Whole map");
        whole.clicked.connect (() => { if (view.map != null) view.open (view.map); });
        var minus = Crimson.pill ("−");
        minus.tooltip_text = "Zoom out (−)";
        minus.clicked.connect (() => view.zoom_by (-1));
        var plus = Crimson.pill ("+");
        plus.tooltip_text = "Zoom in (+)";
        plus.clicked.connect (() => view.zoom_by (1));
        bar.append (whole);
        bar.append (minus);
        bar.append (plus);
        bar.append (shown_button ());
        bar.append (theme_button);

        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        frame.add_css_class ("map-frame");
        frame.overflow = Gtk.Overflow.HIDDEN;
        frame.margin_start = 10; frame.margin_end = 16; frame.margin_bottom = 16;
        frame.append (view);
        var css = new Gtk.CssProvider ();
        css.load_from_string (".map-frame { border-radius: 8px; }");
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        col.append (bar);
        col.append (frame);
        var overlay = new Gtk.Overlay ();
        overlay.child = col;
        overlay.add_overlay (measuring);
        overlay.add_overlay (routes);
        overlay.add_overlay (results);
        return overlay;
    }

    /// "Show": what's on the map, each kind of thing with a switch.
    private Gtk.Widget shown_button () {
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        list.margin_start = 8; list.margin_end = 8; list.margin_top = 8; list.margin_bottom = 8;
        list.append (Crimson.kicker ("ON THE MAP"));
        string[] all = { "names", "Street and river names, road numbers" };
        foreach (unowned string g in Useful.GROUPS) all += g;
        for (int i = 0; i < all.length; i += 2) {
            var id = all[i];
            var check = new Gtk.CheckButton.with_label (all[i + 1]);
            check.active = view.shows (id);
            check.toggled.connect (() => {
                view.set_shown (id, check.active);
                string[] hidden = {};
                for (int k = 0; k < all.length; k += 2) if (!view.shows (all[k])) hidden += all[k];
                settings.hidden = hidden;
            });
            list.append (check);
        }
        var note = muted ("Useful places appear as you zoom in, from zoom 13.");
        note.add_css_class ("caption");
        note.max_width_chars = 28;
        list.append (note);
        var pop = new Gtk.Popover ();
        pop.child = list;
        var b = new Gtk.MenuButton ();
        b.label = "Show";
        b.add_css_class ("pill");
        b.tooltip_text = "Choose what the map shows";
        b.valign = Gtk.Align.CENTER;
        b.popover = pop;
        return b;
    }

    private void fill_map_pick () {
        filling_pick = true;
        pick_files = store.maps ();
        string[] names = {};
        uint at = 0;
        for (int i = 0; i < pick_files.length; i++) {
            names += map_name (pick_files[i]);
            if (view.map != null && pick_files[i] == view.map.path) at = i;
        }
        map_pick.model = new Gtk.StringList (names);
        map_pick.selected = at;
        filling_pick = false;
    }

    private static string map_name (string file) {
        var b = Path.get_basename (file);
        return b.has_suffix (".map") ? b.substring (0, b.length - 4) : b;
    }

    public void open_map (string file, double[]? at = null, int zoom = -1) {
        MapFile m;
        try { m = new MapFile (file); }
        catch (Error e) {
            say ("%s couldn't be opened: %s".printf (Path.get_basename (file), e.message), true);
            show_page ("maps");
            return;
        }
        routes.clear ();
        pinned = null;
        view.open (m, at, zoom);
        fill_map_pick ();
        where.label = where_text ();
        places = new GenericArray<Place> ();
        nearby = null;
        if (reading != null) { reading.cancel (); reading = null; }
        if (indexing != null) indexing.cancel ();
        var c = new Cancellable ();
        indexing = c;
        search.placeholder_text = "Finding the places…";
        if (offline) {
            try { places = Places.build (m); } catch (Error e) { }
            search.placeholder_text = "Search %d places".printf (places.length);
            return;
        }
        new Thread<void*> ("places", () => {
            GenericArray<Place>? list = null;
            try { list = Places.for_map (m, c); } catch (Error e) { }
            Idle.add (() => {
                if (c.is_cancelled () || list == null) return GLib.Source.REMOVE;
                places = list;
                search.placeholder_text = "Search %d places".printf (list.length);
                if (search.text.strip ().length > 0) show_results ();
                return GLib.Source.REMOVE;
            });
            return null;
        });
    }

    private string where_text () {
        if (view.map == null) return "";
        double lat, lon;
        view.center (out lat, out lon);
        return "%.3f° %s  %.3f° %s\nZoom %d".printf (Math.fabs (lat), lat >= 0 ? "N" : "S", Math.fabs (lon), lon >= 0 ? "E" : "W", view.zoom);
    }

    /// Whether the streets and useful places read are those around the middle of the view.
    private bool serves () {
        if (nearby == null || view.map == null) return false;
        double lat, lon;
        view.center (out lat, out lon);
        return nearby.serves (view.map.path, lat, lon);
    }

    /// Reads the streets and useful places around the middle of the view, then shows the results again.
    private void read_nearby () {
        if (view.map == null || reading != null) return;
        var m = view.map;
        double lat, lon;
        view.center (out lat, out lon);
        if (offline) { try { nearby = new Nearby (m, lat, lon); } catch (Error e) { } return; }
        var c = new Cancellable ();
        reading = c;
        new Thread<void*> ("nearby", () => {
            Nearby? n = null;
            try { n = new Nearby (m, lat, lon, c); } catch (Error e) { }
            Idle.add (() => {
                if (c.is_cancelled ()) return GLib.Source.REMOVE;
                reading = null;
                if (n == null) return GLib.Source.REMOVE;
                nearby = n;
                if (results.visible) show_results ();
                routes.refresh_matches ();
                return GLib.Source.REMOVE;
            });
            return null;
        });
    }

    internal void show_results () {
        var q = search.text.strip ();
        if (chosen != null && q == chosen.strip ()) { results.visible = false; return; }
        if (q.length > 0) chosen = null;
        if (q.length == 0) { results.visible = false; return; }
        if (!serves ()) read_nearby ();
        bool ready = serves ();
        var found = Places.search (places, q, 5);
        var near = ready ? nearby.search (q, 13 - int.max (5, found.length)) : new GenericArray<Place> ();
        Gtk.Widget? old;
        while ((old = results.get_first_child ()) != null) results.remove (old);
        var col = results;
        if (found.length == 0 && near.length == 0)
            col.append (muted (places.length == 0 || !ready ? "The places on this map are still being found."
                : "No town on this map has that name, and no street or useful place within %.0f km of its middle.".printf (Nearby.REACH)));
        for (int i = 0; i < found.length; i++) col.append (result_row (found[i]));
        if (near.length > 0) {
            var k = Crimson.kicker ("NEAR THE MIDDLE OF THE MAP");
            k.margin_start = 10; k.margin_top = 6; k.margin_bottom = 2;
            col.append (k);
            for (int i = 0; i < near.length; i++) col.append (result_row (near[i]));
        }
        results.visible = true;
    }

    /// The places that match, for the route panel: towns first, then streets and useful places near the middle.
    private GenericArray<Place> find_places (string text) {
        var found = Places.search (places, text, 4);
        if (!serves ()) read_nearby ();
        if (serves ()) {
            var near = nearby.search (text, 8 - found.length);
            for (int i = 0; i < near.length; i++) found.add (near[i]);
        }
        return found;
    }

    private void show_routes (bool on) {
        routes.visible = on;
        results.visible = false;
        if (on) route_button.add_css_class ("on"); else route_button.remove_css_class ("on");
    }

    /// The distance measured, over the map's upper right.
    private void measure_panel () {
        measuring.halign = Gtk.Align.END;
        measuring.valign = Gtk.Align.START;
        measuring.margin_top = 72;
        measuring.margin_end = 26;
        measuring.visible = false;
        measuring.append (Crimson.kicker ("DISTANCE", true));
        measured.add_css_class ("title-3");
        measured.add_css_class ("h2");
        measured.xalign = 0;
        measuring.append (measured);
        var about = muted ("Click the map to add points. With the keyboard, move with the arrows (Shift for small steps) and press Enter.");
        about.add_css_class ("caption");
        about.max_width_chars = 34;
        measuring.append (about);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        measure_undo.tooltip_text = "Take away the last point (Backspace)";
        measure_undo.clicked.connect (() => { view.undo_measure (); view.grab_focus (); });
        measure_clear.tooltip_text = "Take away all the points";
        measure_clear.clicked.connect (() => { view.clear_measure (); view.grab_focus (); });
        var done = Crimson.pill ("Done");
        done.tooltip_text = "Stop measuring (Escape)";
        done.clicked.connect (() => { view.measuring = false; view.grab_focus (); });
        row.append (measure_undo);
        row.append (measure_clear);
        row.append (done);
        measuring.append (row);
    }

    private void say_measured () {
        measuring.visible = view.measuring;
        if (view.measuring) measure_button.add_css_class ("on"); else measure_button.remove_css_class ("on");
        if (view.measure_count > 1) measured.label = Measure.text (view.measured);
        else measured.label = view.measure_count == 0 ? "Choose a first point" : "Choose the next point";
        measure_undo.sensitive = measure_clear.sensitive = view.measure_count > 0;
    }

    /// The right click's menu: a route from there, or to there.
    private void here_menu () {
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        string[] texts = { "Route from here", "Route to here" };
        for (int i = 0; i < 2; i++) {
            bool start = i == 0;
            var b = new Gtk.Button.with_label (texts[i]);
            b.add_css_class ("flat");
            b.clicked.connect (() => {
                here.popdown ();
                show_routes (true);
                var p = new Place ("Place on the map", "point", here_lat, here_lon, "");
                if (start) routes.start_from (p); else routes.go_to (p);
            });
            list.append (b);
        }
        here.child = list;
        here.set_parent (view);
        view.destroy.connect (() => here.unparent ());
        view.place_asked.connect ((x, y, lat, lon) => {
            here_lat = lat; here_lon = lon;
            Gdk.Rectangle at = { (int) x, (int) y, 1, 1 };
            here.pointing_to = at;
            here.popup ();
        });
    }

    private Gtk.Widget result_row (Place p) { return place_row (p, () => choose (p)); }

    public delegate void Chosen ();

    /// A place found, as a row to press.
    internal static Gtk.Widget place_row (Place p, owned Chosen chosen) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var n = new Gtk.Label (p.name);
        n.add_css_class ("h2");
        n.xalign = 0;
        n.hexpand = true;
        n.ellipsize = Pango.EllipsizeMode.END;
        n.max_width_chars = 24;
        n.tooltip_text = p.name;
        row.append (n);
        var k = Crimson.muted (p.kind_text);
        k.add_css_class ("caption");
        row.append (k);
        var b = new Gtk.Button ();
        b.add_css_class ("flat");
        b.child = row;
        b.clicked.connect (() => chosen ());
        return b;
    }

    internal void choose (Place p) {
        chosen = p.name;
        search.text = p.name;
        results.visible = false;
        pinned = p;
        view.pin (p.lat, p.lon, p.zoom);
        view.grab_focus ();
    }

    // ───────── maps: on this computer, and to download ─────────

    private Gtk.Widget maps_page () {
        var col = page_box ("MAPS · ON THIS COMPUTER", "Maps",
            "Each map is a country or region, made from OpenStreetMap by the Mapsforge project. Download one and it works without the network: roads, towns, rivers, and search.");
        var maps = store.maps ();
        int64 size = 0;
        for (int i = 0; i < maps.length; i++) size += file_size (maps[i]);
        col.append (Crimson.lcd ({ "MAPS", "ON DISK", "SOURCE" }, { "%02d".printf (maps.length), Mirror.size_text (size).up (), "MAPSFORGE" }));
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        for (int i = 0; i < maps.length; i++) list.append (map_row (maps[i]));
        col.append (list);

        col.append (Crimson.kicker ("DOWNLOAD A MAP", true));
        if (downloading != null) col.append (download_panel (downloading));
        var crumbs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var top = Crimson.pill ("The world", folder == "");
        top.clicked.connect (() => browse.begin (""));
        crumbs.append (top);
        var acc = "";
        foreach (var part in folder.split ("/")) {
            if (part.length == 0) continue;
            acc += part + "/";
            var here = acc;
            var sep = Crimson.muted ("›");
            sep.valign = Gtk.Align.CENTER;
            crumbs.append (sep);
            var b = Crimson.pill (Mirror.pretty (part), here == folder);
            b.clicked.connect (() => browse.begin (here));
            crumbs.append (b);
        }
        col.append (crumbs);
        if (regions == null) {
            if (listing) col.append (muted ("Asking the Mapsforge server what it has…"));
            else {
                var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
                box.append (muted ("Atlas asks the server only when you ask it to: the list of continents, then a continent's countries."));
                var load = Crimson.pill ("See what's there", true);
                load.halign = Gtk.Align.START;
                load.clicked.connect (() => browse.begin (folder));
                box.append (load);
                col.append (box);
            }
        } else {
            var grid = new Gtk.FlowBox ();
            grid.selection_mode = Gtk.SelectionMode.NONE;
            grid.homogeneous = true;
            grid.column_spacing = 10;
            grid.row_spacing = 10;
            grid.min_children_per_line = 2;
            grid.max_children_per_line = 6;
            for (int i = 0; i < regions.length; i++) grid.append (region_card (regions[i]));
            col.append (grid);
        }
        return col;
    }

    private static int64 file_size (string f) {
        try { return File.new_for_path (f).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); }
        catch (Error e) { return 0; }
    }

    private static string degrees (double v, string pos, string neg) {
        return "%.1f°%s".printf (Math.fabs (v), v < 0 ? neg : pos);
    }

    private Gtk.Widget map_row (string file) {
        var name = map_name (file);
        bool sample = Path.get_basename (file) == SampleMap.FILE_NAME;
        string about;
        try {
            var m = new MapFile (file);
            about = "%s · made %s · %s to %s, %s to %s".printf (Mirror.size_text (file_size (file)), m.date.format ("%-d %B %Y"),
                degrees (m.min_lat, "N", "S"), degrees (m.max_lat, "N", "S"), degrees (m.min_lon, "E", "W"), degrees (m.max_lon, "E", "W"));
        } catch (Error e) { about = "This file couldn't be read: " + e.message; }
        bool open = view.map != null && view.map.path == file;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        text.hexpand = true;
        var title = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var t = new Gtk.Label (name);
        t.add_css_class ("title-3");
        t.add_css_class ("h2");
        title.append (t);
        if (sample) { var b = Crimson.badge ("Example"); b.valign = Gtk.Align.CENTER; title.append (b); }
        if (open) { var b = Crimson.badge ("Open", true); b.valign = Gtk.Align.CENTER; title.append (b); }
        text.append (title);
        text.append (muted (sample ? "An invented island, so there's a map before any is downloaded. " + about : about));
        row.append (text);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        buttons.valign = Gtk.Align.CENTER;
        var o = Crimson.pill ("Open", !open);
        o.clicked.connect (() => { open_map (file); show_page ("map"); });
        buttons.append (o);
        if (!sample) {
            var del = Crimson.pill ("Remove");
            bool sure = false;
            del.clicked.connect (() => {
                if (!sure) { sure = true; del.label = "REMOVE FOR GOOD?"; del.add_css_class ("danger"); return; }
                if (view.map != null && view.map.path == file) view.open (null);
                store.remove_map (file);
                say (name + " was removed.");
                if (view.map == null) {
                    var rest = store.maps ();
                    if (rest.length > 0) open_map (rest[0]);
                }
                refresh ();
            });
            buttons.append (del);
        }
        row.append (buttons);
        var p = Crimson.panel ();
        p.append (row);
        return p;
    }

    private Gtk.Widget region_card (Region r) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var n = new Gtk.Label (r.name);
        n.add_css_class ("h2");
        n.xalign = 0;
        n.ellipsize = Pango.EllipsizeMode.END;
        n.max_width_chars = 1;
        n.hexpand = true;
        n.tooltip_text = r.name;
        col.append (n);
        if (r.is_folder) {
            col.append (muted ("Regions"));
            var b = Crimson.pill ("Open");
            b.halign = Gtk.Align.START;
            b.clicked.connect (() => browse.begin (r.path));
            col.append (b);
        } else {
            var bits = new GenericArray<string> ();
            if (r.size_text.length > 0) bits.add (r.size_text);
            if (r.date != null) bits.add (r.date);
            col.append (muted (string.joinv (" · ", bits.data)));
            var part = store.partial (r);
            if (store.has (r)) { var b = Crimson.badge ("On this computer", true); b.halign = Gtk.Align.START; col.append (b); }
            else if (downloading == r) { var b = Crimson.badge ("Downloading", true); b.halign = Gtk.Align.START; col.append (b); }
            else {
                var b = Crimson.pill (part >= 0 ? "Carry on (%s here)".printf (Mirror.size_text (part)) : "Download", true);
                b.halign = Gtk.Align.START;
                b.sensitive = downloading == null;
                b.clicked.connect (() => download.begin (r));
                col.append (b);
            }
        }
        var p = Crimson.panel ();
        p.width_request = 214;
        p.append (col);
        return p;
    }

    private Gtk.Widget download_panel (Region r) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var t = new Gtk.Label ("Downloading " + r.name);
        t.add_css_class ("h2");
        t.xalign = 0;
        t.hexpand = true;
        head.append (t);
        var stop = Crimson.pill ("Stop");
        stop.clicked.connect (() => { if (download_cancel != null) download_cancel.cancel (); });
        head.append (stop);
        col.append (head);
        int64 all = total > 0 ? total : r.size;
        var bar = new Gtk.ProgressBar ();
        if (all > 0) bar.fraction = (double) got / all; else bar.pulse ();
        col.append (bar);
        col.append (muted ("%s%s. Stopped or cut off, it carries on from here next time.".printf (Mirror.size_text (got), all > 0 ? " of " + Mirror.size_text (all) : "")));
        var p = Crimson.panel ();
        p.append (col);
        return p;
    }

    private async void browse (string f) {
        folder = f;
        regions = null;
        if (offline) { refresh (); return; }
        listing = true;
        refresh ();
        try { regions = yield mirror.list (f); }
        catch (Error e) { say (e.message, true); }
        listing = false;
        refresh ();
    }

    private async void download (Region r) {
        if (downloading != null || offline) return;
        downloading = r;
        got = int64.max (0, store.partial (r));
        total = r.size;
        var c = new Cancellable ();
        download_cancel = c;
        refresh ();
        int64 last = 0;
        try {
            var file = yield mirror.download (r.path, store.folder, (g, t) => {
                got = g; total = t;
                var now = get_monotonic_time ();
                if (now - last < 500000) return;
                last = now;
                refresh ();
            }, c);
            say ("%s is on this computer. Open it from the list, or pick it on the map.".printf (r.name));
            downloading = null;
            fill_map_pick ();
            if (view.map == null || Path.get_basename (view.map.path) == SampleMap.FILE_NAME) open_map (file);
        } catch (Error e) {
            if (e is IOError.CANCELLED) say ("The download of %s was stopped. What came is kept: it carries on from there.".printf (r.name));
            else say (e.message, true);
        }
        downloading = null;
        download_cancel = null;
        refresh ();
    }

    // ───────── about ─────────

    private Gtk.Widget about_page () {
        var col = page_box ("ABOUT THE MAPS", "Where the maps come from",
            "Atlas draws its maps itself, on this computer, from map files anyone may download and share.");
        string[] sections = {
            "OpenStreetMap", "The map of the world made by its own people: millions of volunteers who survey their streets, villages and rivers. Its data is © OpenStreetMap contributors, free under the Open Database Licence (ODbL): it may be used, shared and changed, with credit, and what's made from it stays as free.",
            "The Mapsforge project", "A community project that turns OpenStreetMap into compact files, one per country or region, remade every few weeks, and offers them free. Atlas downloads them from the university mirror the project points programs to (Hochschule Esslingen), or from its own server if the mirror can't be reached.",
            "On this computer", "Maps are kept in %s. Atlas goes online only when you ask for the list of maps or download one; it sends nothing about where you look. A download that stops carries on from where it was.".printf (store.folder),
            "Drawing", "Land, sea and water, woods and fields, buildings, roads by importance, railways and borders, with the names of places, streets and rivers, and useful places such as hospitals and stations, placed so they don't overlap. Show chooses which. Day for paper colours, Night for the dark. Drag to move, the wheel or + − to zoom, the arrow keys to pan, a double click to look closer. Measure adds up the straight distance between the points you click.",
            "Routes", "Atlas finds the way by car, by bicycle or on foot from the roads in the map file, on this computer: nothing about where you go is sent or saved. The map doesn't hold speed limits, banned turns, closures or traffic, so the time is an estimate and signs on the road come first. A route stays within one map."
        };
        for (int i = 0; i < sections.length; i += 2) {
            var s = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var h = new Gtk.Label (sections[i]);
            h.add_css_class ("title-3");
            h.add_css_class ("h2");
            h.xalign = 0;
            s.append (h);
            s.append (muted (sections[i + 1]));
            var p = Crimson.panel ();
            p.append (s);
            col.append (p);
        }
        return col;
    }

    /// For the screenshots: the example island (map, map-search, map-street, map-route, map-measure), the Maps page with a server's list, or
    /// About.
    public void sample (string id) {
        var p = id;
        if (p.has_prefix ("map-")) {
            if (p == "map-search") {
                view.pin (SampleMap.PORT_LAT, SampleMap.PORT_LON, 13);
                search.text = "Port";
                Idle.add (() => { show_results (); return GLib.Source.REMOVE; });
            } else if (p == "map-street") view.go_to (-30.4505, -20.257, 16);
            else if (p == "map-measure") {
                view.go_to (-30.40, -20.20, 12);
                view.measuring = true;
                view.add_measure (SampleMap.PORT_LAT, SampleMap.PORT_LON);
                view.add_measure (-30.338, -20.160);
                view.add_measure (-30.396, -20.092);
            } else if (p == "map-route") {
                show_routes (true);
                routes.start_from (Places.search (places, "Port Solidarity", 1)[0]);
                routes.go_to (Places.search (places, "Ironvale", 1)[0]);
            }
            p = "map";
        }
        if (p == "maps") {
            folder = "europe/";
            regions = new GenericArray<Region> ();
            regions.add (new Region ("Albania", "europe/albania.map", false, 24117248, "2026-11-02"));
            regions.add (new Region ("Austria", "europe/austria.map", false, 524288000, "2026-11-02"));
            regions.add (new Region ("France", "europe/france/", true));
            regions.add (new Region ("Germany", "europe/germany/", true));
            regions.add (new Region ("Ireland and Northern Ireland", "europe/ireland-and-northern-ireland.map", false, 251658240, "2026-11-02"));
            regions.add (new Region ("Portugal", "europe/portugal.map", false, 188743680, "2026-11-02"));
            regions.add (new Region ("Spain", "europe/spain.map", false, 838860800, "2026-11-02"));
            regions.add (new Region ("Ukraine", "europe/ukraine.map", false, 692060160, "2026-11-02"));
            downloading = regions[1];
            got = 183500800;
            total = 524288000;
        }
        show_page (p);
    }
}

}
