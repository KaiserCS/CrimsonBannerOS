// SPDX-License-Identifier: GPL-3.0-or-later
// The route panel, over the map's left side: from where, to where and how, then the time, the distance and what to do
// at each turn. The route is found on this computer (routing.vala), on a thread, and nothing about it is kept.
namespace Atlas {

public class RoutePanel : Gtk.Box {
    public const int WIDTH = 380;

    /// The places that match what's typed, the best first (the window knows the map's places).
    public delegate GenericArray<Place> Finder (string text);

    /// One end of the route.
    private class End : Object {
        public Gtk.SearchEntry entry = new Gtk.SearchEntry ();
        public Place? place;
        public bool filling;              // its text is being set here, not typed
    }

    private MapView view;
    private Finder finder;
    private bool synchronous;
    private End from = new End ();
    private End to = new End ();
    private End? asking;                  // the end the matches are for
    private Travel by = Travel.CAR;
    private Gtk.Box matches = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box answer = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Cancellable? finding;
    internal Route? route { get; private set; }

    /// The panel was closed: the route is gone from the map too.
    public signal void closed ();

    /// synchronous: finds the route before going on (screenshots).
    public RoutePanel (MapView view, owned Finder finder, bool synchronous) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        this.view = view; this.finder = (owned) finder; this.synchronous = synchronous;
        add_css_class ("panel");
        width_request = WIDTH;
        halign = Gtk.Align.START;
        valign = Gtk.Align.START;

        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var title = Crimson.kicker ("PLAN A ROUTE", true);
        title.hexpand = true;
        head.append (title);
        var swap = Crimson.pill ("Swap");
        swap.tooltip_text = "Go the other way: swap the start and the destination";
        swap.clicked.connect (() => {
            var p = from.place;
            fill (from, to.place);
            fill (to, p);
            find ();
        });
        head.append (swap);
        var close = Crimson.pill ("Close");
        close.tooltip_text = "Close the panel and take the route off the map";
        close.clicked.connect (() => { clear (); closed (); });
        head.append (close);
        append (head);
        append (field (from, "From", "Where the route starts"));
        append (field (to, "To", "Where the route goes"));

        var ways = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        Gtk.ToggleButton? first = null;
        foreach (var t in new Travel[] { Travel.CAR, Travel.BICYCLE, Travel.FOOT }) {
            var way = t;
            var b = new Gtk.ToggleButton.with_label (way.label ());
            b.add_css_class ("pill");
            if (first == null) first = b; else b.group = first;
            b.active = way == by;
            b.toggled.connect (() => { if (b.active && by != way) { by = way; find (); } });
            ways.append (b);
        }
        append (ways);
        matches.visible = false;
        append (matches);
        append (answer);
        ask_for_ends ();
    }

    private Gtk.Widget field (End end, string label, string about) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var l = new Gtk.Label.with_mnemonic (label);
        l.xalign = 0;
        l.width_chars = 5;
        l.mnemonic_widget = end.entry;
        row.append (l);
        end.entry.hexpand = true;
        end.entry.placeholder_text = "A town, street or useful place";
        end.entry.tooltip_text = about;
        end.entry.search_changed.connect (() => { if (end.place == null) show_matches (end); });
        end.entry.changed.connect (() => {
            if (end.filling || end.place == null) return;
            // typed over: that place isn't meant any more
            end.place = null;
            find ();
        });
        end.entry.activate.connect (() => {
            if (end.place != null || end.entry.text.strip ().length == 0) return;
            var found = finder (end.entry.text.strip ());
            if (found.length > 0) choose (end, found[0]);
        });
        end.entry.stop_search.connect (() => hide_matches ());
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => { if (end.place == null) show_matches (end); });
        end.entry.add_controller (focus);
        row.append (end.entry);
        return row;
    }

    // ───────── the ends ─────────

    private void fill (End end, Place? p) {
        end.filling = true;
        end.place = p;
        end.entry.text = p != null ? p.name : "";
        end.filling = false;
    }

    private void choose (End end, Place p) {
        fill (end, p);
        hide_matches ();
        if (from.place == null) from.entry.grab_focus ();
        else if (to.place == null) to.entry.grab_focus ();
        else view.grab_focus ();
        find ();
    }

    public void start_from (Place p) { choose (from, p); }
    public void go_to (Place p) { choose (to, p); }

    /// Where typing goes first.
    public void ask () { (from.place == null ? from : to).entry.grab_focus (); }

    /// More places are known now: the matches showing are looked for again.
    public void refresh_matches () { if (matches.visible && asking != null) show_matches (asking); }

    private void hide_matches () { matches.visible = false; asking = null; answer.visible = true; }

    private static void empty (Gtk.Box box) {
        Gtk.Widget? c;
        while ((c = box.get_first_child ()) != null) box.remove (c);
    }

    private void show_matches (End end) {
        asking = end;
        empty (matches);
        var text = end.entry.text.strip ();
        if (text.length > 0) {
            var found = finder (text);
            for (int i = 0; i < found.length; i++) {
                var p = found[i];
                matches.append (AtlasWindow.place_row (p, () => choose (end, p)));
            }
            if (found.length == 0) matches.append (note ("No place found by that name yet. Streets and useful places are looked for near the middle of the map."));
        }
        double lat, lon;
        view.center (out lat, out lon);
        var middle = new Place ("The middle of the map", "point", lat, lon, "");
        middle.detail = "Where you're looking";
        matches.append (AtlasWindow.place_row (middle, () => {
            // where it is when it's chosen
            view.center (out lat, out lon);
            choose (end, new Place ("Place on the map", "point", lat, lon, ""));
        }));
        matches.visible = true;
        answer.visible = false;
    }

    // ───────── the route ─────────

    private static Gtk.Label note (string text, bool bad = false) {
        var l = Crimson.muted (text);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 44;
        if (bad) l.add_css_class ("error");
        return l;
    }

    private void ask_for_ends () {
        empty (answer);
        answer.append (note ("Choose where to start and where to go. You can also right-click a place on the map."));
    }

    private void stop () { if (finding != null) { finding.cancel (); finding = null; } }

    /// Forgets the route and both its ends.
    public void clear () {
        stop ();
        fill (from, null);
        fill (to, null);
        hide_matches ();
        route = null;
        view.show_route (null);
        ask_for_ends ();
    }

    /// Finds the route again, once both ends are known.
    private void find () {
        stop ();
        route = null;
        view.show_route (null);
        if (from.place == null || to.place == null || view.map == null) { ask_for_ends (); return; }
        var map = view.map;
        var how = by;
        double lat0 = from.place.lat, lon0 = from.place.lon, lat1 = to.place.lat, lon1 = to.place.lon;
        empty (answer);
        if (synchronous) {
            try { show (Router.find (map, how, lat0, lon0, lat1, lon1)); } catch (Error e) { fail (e, how); }
            return;
        }
        answer.append (note ("Finding the way. A long route takes some seconds."));
        var c = new Cancellable ();
        finding = c;
        new Thread<void*> ("route", () => {
            Route? r = null;
            Error? wrong = null;
            try { r = Router.find (map, how, lat0, lon0, lat1, lon1, c); } catch (Error e) { wrong = e; }
            Idle.add (() => {
                if (c.is_cancelled ()) return GLib.Source.REMOVE;
                finding = null;
                empty (answer);
                if (r != null) show (r); else fail (wrong, how);
                return GLib.Source.REMOVE;
            });
            return null;
        });
    }

    private void fail (Error e, Travel how) {
        string text;
        if (e is RouteError.NO_START || e is RouteError.NO_END)
            text = "There's no way open %s near the %s. Choose a place closer to a road.".printf (how.phrase (), (e is RouteError.NO_START) ? "start" : "destination");
        else if (e is RouteError.NO_WAY)
            text = "The roads on this map don't join these two places %s. Try another way of travelling, or a map that covers more of the way.".printf (how.phrase ());
        else text = "The route couldn't be found, because the map file couldn't be read: %s".printf (e.message);
        answer.append (note (text, true));
    }

    private new void show (Route r) {
        route = r;
        view.show_route (r);
        view.fit_route (WIDTH + 20);
        var sum = new Gtk.Label ("%s · %s".printf (r.time_text, Nearby.distance (r.metres)));
        sum.add_css_class ("title-3");
        sum.add_css_class ("h2");
        sum.xalign = 0;
        answer.append (sum);
        if (r.ferry) answer.append (note ("This route takes a ferry. Check when it sails: waiting isn't counted."));
        if (r.private_road) answer.append (note ("Part of this route is marked private. Check that you may use it."));
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        for (int i = 0; i < r.steps.length; i++) list.append (step_row (r.steps[i]));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.propagate_natural_height = true;
        scroll.min_content_height = 120;
        scroll.max_content_height = 420;
        scroll.child = list;
        answer.append (scroll);
        var about = note ("The time is an estimate. The map doesn't hold speed limits, banned turns, closures or traffic, so follow the signs.");
        about.add_css_class ("caption");
        answer.append (about);
    }

    private Gtk.Widget step_row (RouteStep s) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var t = new Gtk.Label (s.text);
        t.xalign = 0;
        t.hexpand = true;
        t.wrap = true;
        t.max_width_chars = 30;
        row.append (t);
        if (s.metres > 0) {
            var d = Crimson.muted (Nearby.distance (s.metres));
            d.add_css_class ("caption");
            d.add_css_class ("numeric");
            d.wrap = false;
            d.valign = Gtk.Align.CENTER;
            row.append (d);
        }
        var b = new Gtk.Button ();
        b.add_css_class ("flat");
        b.tooltip_text = "Show this on the map";
        b.child = row;
        b.clicked.connect (() => view.show_step (s.lat, s.lon, WIDTH + 20));
        return b;
    }
}

}
