// SPDX-License-Identifier: GPL-3.0-or-later
// Software's window, laid out as the shell's was: a sidebar (Explore, Crimson Banner, Flatpak, AppImage, Installed),
// a top bar (what Software is doing, and the search), and the page: Explore's front page, each source's programs,
// what's installed, a search across all three, or one program's own page.
namespace Software {

public enum Place { EXPLORE, CRIMSON, FLATPAK, APPIMAGE, INSTALLED, UPDATES, SEARCH }

/// Well-known free programs shown on Explore when Flathub has them.
private const string[] PICKS = {
    "org.libreoffice.LibreOffice", "org.mozilla.firefox", "org.gimp.GIMP", "org.inkscape.Inkscape", "org.kde.krita",
    "org.videolan.VLC", "org.blender.Blender", "org.audacityteam.Audacity", "com.obsproject.Studio", "org.kde.kdenlive",
    "org.mozilla.Thunderbird", "org.freecad.FreeCAD", "org.qgis.qgis", "org.octave.Octave", "org.kde.kstars", "org.gnu.emacs"
};

/// freedesktop.org's main categories, as people say them, and their pictures.
private const string[] CAT_KEYS = { "Office", "Graphics", "AudioVideo", "Education", "Science", "Development", "Game", "Network", "Utility", "System" };
private const string[] CAT_LABELS = { "Office", "Graphics", "Sound & video", "Education", "Science", "Development", "Games", "Internet", "Utilities", "System" };
private const string[] CAT_ICONS = { "x-office-document-symbolic", "applications-graphics-symbolic", "applications-multimedia-symbolic",
    "accessories-dictionary-symbolic", "applications-science-symbolic", "utilities-terminal-symbolic", "applications-games-symbolic",
    "web-browser-symbolic", "applications-utilities-symbolic", "applications-system-symbolic" };

private const int PAGE = 60;

private bool css_added;

public void add_css () {
    if (css_added) return;
    css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .sw-side { border-right: 1px solid @rule; padding: 20px 14px 16px 14px; }
        .sw-side button.nav { padding: 8px 10px; }
        .sw-side button.nav.on { box-shadow: inset 3px 0 @accent; }
        .glow { background-image: linear-gradient(155deg, alpha(@accent, 0.19), transparent 55%); }
        .hero { padding: 24px 28px; }
        button.card { background-color: @panel; border: 1px solid @panel_border; border-radius: 12px; padding: 14px; min-height: 80px; }
        button.card:hover { background-color: @hover; }
        .app-icon { border-radius: 12px; }
        .letter-icon { background-image: linear-gradient(160deg, #3A3A42, #1E1E24); color: #FFFFFF; font-weight: 600; border-radius: 12px; }
        .letter-small { font-size: 25px; }
        .letter-big { font-size: 46px; }
        .disc { background-color: @accent_soft; border-radius: 999px; color: @accent_text; }
        .card-name { font-size: 14.5px; font-weight: 600; }
        .card-summary { font-size: 12px; }
        .mark { font-size: 10px; font-weight: bold; letter-spacing: 0.5px; }
        .mark.installed, .dot.ready { color: #38A169; }
        .mark.update, .dot.busy { color: #DD6B20; }
        .dot.updates { color: @accent_text; }
        .shot { border-radius: 12px; background-color: @panel; border: 1px solid @panel_border; }
        .fact-key { font-size: 10px; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

public string source_name (Source s) {
    switch (s) {
    case Source.CRIMSON_BANNER: return "Crimson Banner";
    case Source.FLATPAK: return "Flatpak";
    default: return "AppImage";
    }
}

public class Window : Gtk.ApplicationWindow {
    private Place place = Place.EXPLORE;
    private Place before_search = Place.EXPLORE;
    private GenericArray<Item> ours = new GenericArray<Item> ();
    private GenericArray<Item> flatpaks = new GenericArray<Item> ();
    private GenericArray<Item> appimages = new GenericArray<Item> ();
    private GenericArray<Item> installed = new GenericArray<Item> ();
    private string? ours_note;
    private string? appimage_note;
    private bool loaded_flatpak;
    private bool loaded_appimage;
    private bool loading_flatpak;
    private bool loading_appimage;
    private bool show_unstated;
    private Item? detail;
    private string? category;
    private int shown = PAGE;
    private bool sample;
    private string data_dir;

    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Label status_dot = new Gtk.Label ("●");
    private Gtk.Label status_text = new Gtk.Label ("");
    private Gtk.ScrolledWindow page = new Gtk.ScrolledWindow ();
    private Gtk.Button[] nav = new Gtk.Button[6];
    private Gtk.Label updates_badge;

    // what's on this computer
    private GenericArray<FlatpakInstalled> flatpak_rows = new GenericArray<FlatpakInstalled> ();
    private GenericSet<string> flatpak_update_ids = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, Asset> appimage_update_assets = new HashTable<string, Asset> (str_hash, str_equal);
    private GenericSet<string> pacman_here_set = new GenericSet<string> (str_hash, str_equal);
    private GenericArray<PackageUpdate> system = new GenericArray<PackageUpdate> ();
    private string? system_error;
    private bool checking;
    private int64 checked_at;
    // what's being done: progress (-1 while it can't say) and a way to stop it, by source:id
    private HashTable<string, Busy> busy = new HashTable<string, Busy> (str_hash, str_equal);

    private class Busy { public int pct = -1; public Cancellable cancel = new Cancellable (); public string verb = ""; }

    /// Install, update, open or remove: what the window was asked to do.
    public signal void asked (Item item, string verb);

    public Window (Gtk.Application app, string? sample_page) {
        Object (application: app, title: "Software");
        set_default_size (1120, 740);
        system_item.id = "system";
        system_item.name = "The system";
        data_dir = FileUtils.test (Path.build_filename (Config.DATA, "catalog.json"), FileTest.EXISTS) ? Config.DATA : Config.SOURCE;

        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        root.append (sidebar ());
        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        main.append (top_bar ());
        page.hscrollbar_policy = Gtk.PolicyType.NEVER;
        page.vexpand = true;
        main.append (page);
        root.append (main);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.Escape && detail != null) { detail = null; render (); return true; }
            if (k == Gdk.Key.Escape && search.text.length > 0) { search.text = ""; return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        asked.connect ((item, verb) => act.begin (item, verb));

        if (sample_page != null) { show_sample (sample_page); return; }
        render ();
        load.begin ();
    }

    public void search_for (string q) { search.text = q; }

    /// Opens on Updates (Settings' "Open Software", the shell's notice that updates are waiting).
    public void show_updates () { go (Place.UPDATES); }

    // ── the frame ──

    private Gtk.Widget sidebar () {
        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        side.add_css_class ("sw-side");
        side.width_request = 236;
        side.hexpand = false;          // set, so the labels' own hexpand doesn't spread up to it
        var brand = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        brand.margin_start = 10;
        brand.margin_bottom = 20;
        brand.append (Crimson.kicker ("Crimson Banner OS", true));
        var name = new Gtk.Label ("Software");
        name.add_css_class ("h1");
        name.xalign = 0;
        brand.append (name);
        side.append (brand);
        string[] labels = { "Explore", "Crimson Banner", "Flatpak", "AppImage", "Installed", "Updates" };
        string[] icons = { "view-grid-symbolic", "security-high-symbolic", "folder-download-symbolic", "application-x-executable-symbolic",
                           "view-list-symbolic", "software-update-available-symbolic" };
        for (int i = 0; i < 6; i++) {
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name (icons[i]));
            var t = new Gtk.Label (labels[i]);
            t.xalign = 0;
            t.hexpand = true;
            row.append (t);
            if (i == 5) {
                updates_badge = Crimson.badge ("0", true);
                updates_badge.visible = false;
                row.append (updates_badge);
            }
            b.child = row;
            Place p = (Place) i;
            b.clicked.connect (() => go (p));
            nav[i] = b;
            side.append (b);
        }
        var spring = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spring.vexpand = true;
        side.append (spring);
        var foot = Crimson.kicker ("Free software only");
        foot.margin_start = 10;
        side.append (foot);
        return side;
    }

    private Gtk.Widget top_bar () {
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        top.margin_start = 28; top.margin_end = 28; top.margin_top = 18; top.margin_bottom = 10;
        var status = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        status.add_css_class ("status");
        status.valign = Gtk.Align.CENTER;
        status.hexpand = true;
        status.halign = Gtk.Align.START;
        status_dot.add_css_class ("dot");
        status.append (status_dot);
        status.append (status_text);
        top.append (status);
        search.placeholder_text = "Search all software";
        search.add_css_class ("pill-field");
        search.width_request = 340;
        search.valign = Gtk.Align.CENTER;
        search.search_changed.connect (on_search);
        top.append (search);
        return top;
    }

    // ── loading (installed programs and their updates: stage 3) ──

    private async void load () {
        string? note;
        ours = yield load_catalog (true, Path.build_filename (data_dir, "crimson-banner.gpg"), Path.build_filename (data_dir, "catalog.json"), out note);
        ours_note = note;
        render ();
        yield load_flatpak ();
        yield load_appimages (false);
        yield refresh_installed (true);
        render ();
    }

    private async void load_flatpak () {
        if (loading_flatpak) return;
        loading_flatpak = true;
        render ();
        // the catalogue file is read away from the window: it's tens of megabytes
        GenericArray<Item>? found = null;
        new Thread<void*> ("flathub", () => {
            found = flathub_catalogue ();
            Idle.add (load_flatpak.callback);
            return null;
        });
        yield;
        flatpaks = found ?? new GenericArray<Item> ();
        loading_flatpak = false;
        loaded_flatpak = true;
        foreach (var i in flatpaks) mark (i);
        render ();
    }

    private async void load_appimages (bool fetch_now) {
        if (loading_appimage) return;
        loading_appimage = true;
        render ();
        string? note;
        appimages = yield load_appimagehub (fetch_now, out note);
        appimage_note = note;
        loading_appimage = false;
        loaded_appimage = true;
        foreach (var i in appimages) mark (i);
        render ();
    }

    // ── navigation ──

    private void go (Place p, string? cat = null) {
        place = p;
        detail = null;
        category = cat;
        shown = PAGE;
        if (search.text.length > 0) { search.text = ""; place = p; }
        render ();
        if (p == Place.FLATPAK && !loaded_flatpak && !sample) load_flatpak.begin ();
        if (p == Place.APPIMAGE && !loaded_appimage && !sample) load_appimages.begin (false);
    }

    private void on_search () {
        var q = search.text.strip ();
        if (q.length > 0 && place != Place.SEARCH) { before_search = place; place = Place.SEARCH; }
        else if (q.length == 0 && place == Place.SEARCH) place = before_search;
        detail = null;
        shown = PAGE;
        render ();
    }

    private int update_count () { int n = 0; foreach (var i in installed) if (i.update_available) n++; return n; }

    /// Programs and the system's packages waiting.
    private int all_updates () { return update_count () + (system.length > 0 ? 1 : 0); }

    private void render (bool keep_scroll = false) {
        double at = page.vadjustment.value;
        int updates = update_count ();
        for (int i = 0; i < 6; i++) {
            bool on = (Place) i == place || (place == Place.SEARCH && (Place) i == before_search);
            if (on) nav[i].add_css_class ("on"); else nav[i].remove_css_class ("on");
        }
        int waiting = updates + system.length;
        updates_badge.label = waiting.to_string ();
        updates_badge.visible = waiting > 0;
        set_status (updates);
        Gtk.Widget content;
        if (detail != null) content = detail_page (detail);
        else switch (place) {
            case Place.EXPLORE: content = explore_page (); break;
            case Place.INSTALLED: content = installed_page (); break;
            case Place.UPDATES: content = updates_page (); break;
            case Place.SEARCH: content = search_page (); break;
            default: content = source_page (place); break;
        }
        page.child = content;
        if (keep_scroll) Idle.add (() => { page.vadjustment.value = at; return GLib.Source.REMOVE; });
        else page.vadjustment.value = 0;
    }

    private void set_status (int updates) {
        string text, kind;
        if (busy.size () > 0) {
            Busy? first = null;
            busy.foreach ((k, b) => { if (first == null) first = b; });
            text = busy.size () == 1 ? first.verb + (first.pct >= 0 ? " · %d%%".printf (first.pct) : "…") : "%u things in hand…".printf (busy.size ());
            kind = "busy";
        }
        else if (checking) { text = "Looking for updates…"; kind = "busy"; }
        else if (loading_flatpak) { text = "Reading Flathub…"; kind = "busy"; }
        else if (loading_appimage) { text = "Reading AppImageHub…"; kind = "busy"; }
        else if (updates + system.length > 0) { int u = updates + system.length; text = "%d update%s waiting".printf (u, u == 1 ? "" : "s"); kind = "updates"; }
        else { text = "Ready"; kind = "ready"; }
        status_text.label = text.up ();
        foreach (var k in new string[] { "busy", "updates", "ready" }) status_dot.remove_css_class (k);
        status_dot.add_css_class (kind);
    }

    // ── building blocks ──

    private Gtk.Box column () {
        var c = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        c.margin_start = 28; c.margin_end = 28; c.margin_top = 6; c.margin_bottom = 32;
        return c;
    }

    private Gtk.Box hero () {
        var h = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        h.add_css_class ("glow");
        h.add_css_class ("hero");
        return h;
    }

    private static Gtk.Label display (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("display");
        l.xalign = 0;
        l.wrap = true;
        return l;
    }

    private Gtk.Widget lcd (string[] labels, int[] values, int[] digits) {
        string[] v = {};
        for (int i = 0; i < values.length; i++) {
            int top = 1;
            for (int d = 0; d < digits[i]; d++) top *= 10;
            v += "%0*d".printf (digits[i], int.min (values[i], top - 1));
        }
        var l = Crimson.lcd (labels, v);
        l.valign = Gtk.Align.CENTER;
        return l;
    }

    private delegate void Act ();

    private Gtk.Button pill (string text, bool accent, owned Act act) {
        var b = Crimson.pill (text, accent);
        b.halign = Gtk.Align.START;
        b.clicked.connect (() => act ());
        return b;
    }

    private Gtk.Widget section_head (string title, int count, string? action, owned Act? act) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.margin_top = 14;
        row.margin_start = 4;
        var k = Crimson.kicker (title);
        k.wrap = false;
        row.append (k);
        if (count >= 0) row.append (Crimson.badge (count.to_string ()));
        var spring = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        spring.hexpand = true;
        row.append (spring);
        if (action != null && act != null) row.append (pill (action + "  ›", false, (owned) act));
        return row;
    }

    private Gtk.Widget disc (string icon, int size) {
        var d = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        d.add_css_class ("disc");
        d.set_size_request (size, size);
        d.valign = Gtk.Align.CENTER;
        var img = new Gtk.Image.from_icon_name (icon);
        img.pixel_size = size / 2;
        img.vexpand = true;
        img.valign = Gtk.Align.CENTER;
        d.append (img);
        return d;
    }

    /// The program's picture: its own when there's one on this computer, or fetched; its first letter till then.
    private Gtk.Widget icon_for (Item item, int size) {
        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        frame.set_size_request (size, size);
        frame.overflow = Gtk.Overflow.HIDDEN;
        frame.valign = Gtk.Align.CENTER;
        frame.add_css_class ("app-icon");
        if (show_picture (frame, item.icon_path)) return frame;
        frame.add_css_class ("letter-icon");
        var letter = new Gtk.Label (item.name.length > 0 ? item.name.get_char ().toupper ().to_string () : "?");
        letter.add_css_class (size > 80 ? "letter-big" : "letter-small");
        letter.vexpand = true;
        frame.append (letter);
        if (item.icon_url != null && item.icon_url.has_prefix ("https://") && !sample)
            fetch_picture.begin (item.icon_url, (o, r) => {
                var path = fetch_picture.end (r);
                if (path == null) return;
                frame.remove (letter);
                if (show_picture (frame, path)) frame.remove_css_class ("letter-icon"); else frame.append (letter);
            });
        return frame;
    }

    private static bool show_picture (Gtk.Box frame, string? path) {
        if (path == null || path.has_suffix (".svg") || !FileUtils.test (path, FileTest.EXISTS)) return false;
        try {
            var pic = new Gtk.Picture.for_paintable (Gdk.Texture.from_filename (path));
            pic.content_fit = Gtk.ContentFit.CONTAIN;
            pic.vexpand = true;
            pic.hexpand = true;
            frame.append (pic);
            return true;
        } catch (Error e) { return false; }
    }

    private Gtk.Widget card (Item item, bool show_source) {
        var b = new Gtk.Button ();
        b.add_css_class ("card");
        b.width_request = 250;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        row.append (icon_for (item, 56));
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        text.valign = Gtk.Align.CENTER;
        text.hexpand = true;
        var name = new Gtk.Label (item.name);
        name.add_css_class ("card-name");
        name.xalign = 0;
        name.ellipsize = Pango.EllipsizeMode.END;
        text.append (name);
        if (item.summary.length > 0) {
            var s = new Gtk.Label (item.summary);
            s.add_css_class ("muted");
            s.add_css_class ("card-summary");
            s.xalign = 0;
            s.wrap = true;
            s.wrap_mode = Pango.WrapMode.WORD_CHAR;
            s.lines = 2;
            s.ellipsize = Pango.EllipsizeMode.END;
            s.max_width_chars = 30;
            text.append (s);
        }
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (show_source) foot.append (Crimson.badge (source_name (item.source)));
        if (item.update_available || item.installed) {
            var m = new Gtk.Label (item.update_available ? "● UPDATE AVAILABLE" : "● INSTALLED");
            m.add_css_class ("mark");
            m.add_css_class (item.update_available ? "update" : "installed");
            foot.append (m);
        }
        if (foot.get_first_child () != null) { foot.margin_top = 4; text.append (foot); }
        row.append (text);
        b.child = row;
        b.clicked.connect (() => { detail = item; render (); });
        return b;
    }

    private Gtk.FlowBox grid (int min_width) {
        var g = new Gtk.FlowBox ();
        g.selection_mode = Gtk.SelectionMode.NONE;
        g.homogeneous = true;
        g.column_spacing = 14;
        g.row_spacing = 14;
        g.min_children_per_line = 1;
        g.max_children_per_line = 6;
        g.valign = Gtk.Align.START;    // not the page's leftover height
        return g;
    }

    private Gtk.Widget card_grid (GenericArray<Item> items, bool show_source, int limit = int.MAX) {
        var g = grid (250);
        for (int i = 0; i < items.length && i < limit; i++) g.append (card (items[i], show_source));
        return g;
    }

    private void grid_with_more (Gtk.Box col, GenericArray<Item> items, bool show_source) {
        var count = Crimson.kicker ("%d program%s".printf (items.length, items.length == 1 ? "" : "s"));
        count.margin_start = 4;
        count.margin_top = 6;
        col.append (count);
        col.append (card_grid (items, show_source, shown));
        if (items.length > shown) {
            var more = pill ("Show more (%d left)".printf (items.length - shown), false, () => { shown += PAGE; render (); });
            more.halign = Gtk.Align.CENTER;
            col.append (more);
        }
    }

    private Gtk.Widget empty_card (string icon, string title, string text, string? action = null, owned Act? act = null) {
        var c = Crimson.panel (Gtk.Orientation.HORIZONTAL, 18);
        var d = disc (icon, 48);
        d.valign = Gtk.Align.START;
        c.append (d);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var t = new Gtk.Label (title);
        t.add_css_class ("h2");
        t.xalign = 0;
        words.append (t);
        words.append (Crimson.muted (text));
        if (action != null && act != null) {
            var b = pill (action, true, (owned) act);
            b.margin_top = 8;
            words.append (b);
        }
        c.append (words);
        return c;
    }

    private Gtk.Widget loading (string text) {
        var c = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        c.append (Crimson.kicker (text, true));
        var bar = new Gtk.ProgressBar ();
        bar.width_request = 280;
        bar.halign = Gtk.Align.START;
        bar.pulse ();
        Timeout.add (120, () => { if (bar.get_root () == null) return GLib.Source.REMOVE; bar.pulse (); return GLib.Source.CONTINUE; });
        c.append (bar);
        return c;
    }

    private bool flatpak_here () { return Environment.find_program_in_path ("flatpak") != null || sample; }

    // ── the pages ──

    private Gtk.Widget explore_page () {
        var col = column ();
        var h = hero ();
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        words.append (Crimson.kicker ("Software · free programs only", true));
        words.append (display ("Everything for Crimson Banner OS"));
        words.append (Crimson.muted ("Our own catalogue, Flathub and AppImageHub, in one place. Every program here is free software, checked before it's shown."));
        row.append (words);
        row.append (lcd ({ "Ours", "Flatpak", "AppImage" }, { ours.length, flatpaks.length, appimages.length }, { 2, 3, 3 }));
        h.append (row);
        col.append (h);

        col.append (section_head ("From Crimson Banner OS", ours.length, "All", () => go (Place.CRIMSON)));
        if (ours.length > 0) col.append (card_grid (ours, false, 6));
        else col.append (empty_card ("security-high-symbolic", "Nothing published yet",
            ours_note ?? "Programs made for Crimson Banner OS that are too big or specialised for every install will appear here."));

        var updates = new GenericArray<Item> ();
        foreach (var i in installed) if (i.update_available) updates.add (i);
        if (updates.length > 0) {
            col.append (section_head ("Updates", updates.length, "Update all", () => update_all.begin ()));
            col.append (card_grid (updates, true, 6));
        }

        col.append (section_head ("Picks from Flathub", -1, "Browse Flathub", () => go (Place.FLATPAK)));
        var picks = new GenericArray<Item> ();
        foreach (var id in PICKS) foreach (var f in flatpaks) if (f.id == id && picks.length < 9) picks.add (f);
        if (picks.length > 0) col.append (card_grid (picks, false));
        else if (loading_flatpak) col.append (loading ("Reading Flathub's catalogue…"));
        else if (!flatpak_here ()) col.append (empty_card ("folder-download-symbolic", "Flatpak isn't installed",
            "Flatpak (free software from freedesktop.org) brings most desktop programs, from Flathub."));
        else col.append (empty_card ("folder-download-symbolic", "Flathub isn't set up yet", "Its catalogue is fetched once and kept on this computer."));

        col.append (section_head ("Browse by category", -1, null, null));
        var cats = grid (180);
        for (int i = 0; i < CAT_KEYS.length; i++) {
            var b = new Gtk.Button ();
            b.add_css_class ("card");
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            r.append (disc (CAT_ICONS[i], 34));
            var l = new Gtk.Label (CAT_LABELS[i]);
            l.add_css_class ("card-name");
            r.append (l);
            b.child = r;
            var key = CAT_KEYS[i];
            b.clicked.connect (() => go (Place.FLATPAK, key));
            cats.append (b);
        }
        col.append (cats);
        return col;
    }

    private Gtk.Widget source_page (Place p) {
        var col = column ();
        string kicker, title, about;
        GenericArray<Item> items;
        string? note = null;
        bool busy = false;
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        if (p == Place.CRIMSON) {
            kicker = "Our own · signed"; title = "Crimson Banner OS";
            about = "Programs made for Crimson Banner OS, signed with the project's key. On Arch they come from the [crimson-banner-apps] repository and update with the system.";
            items = ours; note = ours_note;
            actions.append (pill ("Check for new programs", false, () => {
                load_catalog.begin (true, Path.build_filename (data_dir, "crimson-banner.gpg"), Path.build_filename (data_dir, "catalog.json"), (o, r) => {
                    string? n;
                    ours = load_catalog.end (r, out n);
                    ours_note = n;
                    render ();
                });
            }));
        } else if (p == Place.FLATPAK) {
            kicker = "Flathub"; title = "Flatpak";
            about = "Free programs from Flathub (run by the GNOME Foundation with KDE). New ones go into your own account: no password needed.";
            items = flatpaks; busy = loading_flatpak;
            if (flatpak_here ()) actions.append (pill (flatpaks.length == 0 ? "Set up Flathub" : "Refresh", flatpaks.length == 0, () => prepare_flathub.begin ()));
            else actions.append (pill ("Install Flatpak", true, () => install_flatpak_itself.begin ()));
        } else {
            kicker = "AppImageHub"; title = "AppImage";
            about = "Free programs from AppImageHub, downloaded from each project's own release into your Applications folder, checked and added to the Start menu.";
            items = new GenericArray<Item> ();
            foreach (var i in appimages) if (show_unstated || i.licence == Verdict.FREE) items.add (i);
            note = appimage_note; busy = loading_appimage;
            actions.append (pill ("Add an AppImage file…", false, add_appimage_file));
            actions.append (pill ("Refresh", false, () => { load_appimages.begin (true); }));
            var unstated = new Gtk.CheckButton.with_label ("Include ones that don't state a licence");
            unstated.active = show_unstated;
            unstated.toggled.connect (() => { show_unstated = unstated.active; render (); });
            actions.append (unstated);
        }
        var h = hero ();
        h.append (Crimson.kicker (kicker, true));
        h.append (display (title));
        h.append (Crimson.muted (about));
        h.append (actions);
        if (note != null) h.append (Crimson.muted (note));
        col.append (h);

        // the categories these programs use, as pills
        var chips = new Gtk.FlowBox ();
        chips.selection_mode = Gtk.SelectionMode.NONE;
        chips.max_children_per_line = 12;
        chips.column_spacing = 6;
        chips.row_spacing = 6;
        int used = 0;
        var all = Crimson.pill ("All");
        if (category == null) all.add_css_class ("on");
        all.clicked.connect (() => { category = null; shown = PAGE; render (); });
        chips.append (all);
        for (int c = 0; c < CAT_KEYS.length; c++) {
            bool any = false;
            foreach (var i in items) foreach (var k in i.categories) if (k == CAT_KEYS[c]) any = true;
            if (!any) continue;
            used++;
            var key = CAT_KEYS[c];
            var b = Crimson.pill (CAT_LABELS[c]);
            if (category == key) b.add_css_class ("on");
            b.clicked.connect (() => { category = key; shown = PAGE; render (); });
            chips.append (b);
        }
        if (used > 1) col.append (chips);
        var filtered = new GenericArray<Item> ();
        foreach (var i in items) {
            if (category == null) { filtered.add (i); continue; }
            foreach (var k in i.categories) if (k == category) { filtered.add (i); break; }
        }

        if (busy && items.length == 0) col.append (loading (p == Place.FLATPAK ? "Reading Flathub's catalogue…" : "Fetching AppImageHub's list…"));
        else if (filtered.length == 0) {
            if (p == Place.CRIMSON) col.append (empty_card ("security-high-symbolic", "Nothing published yet", "When the project publishes a program (tools/publish-app.sh), it appears here."));
            else if (p == Place.FLATPAK && !flatpak_here ()) col.append (empty_card ("folder-download-symbolic", "Flatpak isn't installed", "Install it, and Flathub's programs appear here."));
            else if (p == Place.FLATPAK) col.append (empty_card ("folder-download-symbolic", "Flathub isn't set up yet", "Set it up to see its programs."));
            else col.append (empty_card ("application-x-executable-symbolic", "No programs to show", "Refresh, or tick the box to include ones that don't state a licence."));
        } else grid_with_more (col, filtered, false);
        return col;
    }

    private Gtk.Widget installed_page () {
        var col = column ();
        int updates = update_count ();
        var h = hero ();
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        words.hexpand = true;
        words.append (Crimson.kicker ("On this computer", true));
        words.append (display ("Installed"));
        words.append (Crimson.muted (updates > 0 ? "%d update%s waiting.".printf (updates, updates == 1 ? "" : "s")
            : installed.length > 0 ? "Everything is up to date." : "Programs installed from any of the three sources appear here, with their updates."));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        if (updates > 0) actions.append (pill ("Update all", true, () => update_all.begin ()));
        actions.append (pill (checking ? "Checking…" : "Check for updates", false, () => check.begin ()));
        words.append (actions);
        row.append (words);
        row.append (lcd ({ "Installed", "Updates" }, { installed.length, updates }, { 2, 2 }));
        h.append (row);
        col.append (h);
        if (installed.length == 0) col.append (empty_card ("view-list-symbolic", "Nothing installed from here yet", "Programs installed from any of the three sources appear here, with their updates."));
        else grid_with_more (col, installed, true);
        return col;
    }

    private Gtk.Widget search_page () {
        var q = search.text.strip ();
        var qf = q.casefold ();
        var col = column ();
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        head.margin_start = 4;
        head.margin_top = 6;
        head.append (Crimson.kicker ("Search · all sources", true));
        head.append (display ("“%s”".printf (q)));
        col.append (head);
        // whole-name matches first, then names beginning with it, then names holding it, then the rest; ours first
        var found = new GenericArray<Item> ();
        var rank = new HashTable<Item, int?> (direct_hash, direct_equal);
        GenericArray<Item>[] sources = { ours, flatpaks, appimages };
        foreach (var list in sources) foreach (var i in list) {
            if (i.source == Source.APPIMAGE && !show_unstated && i.licence != Verdict.FREE) continue;
            var n = i.name.casefold ();
            if (!n.contains (qf) && !i.summary.casefold ().contains (qf) && !i.id.down ().contains (q.down ())) continue;
            int r = n == qf ? 0 : n.has_prefix (qf) ? 1 : n.contains (qf) ? 2 : 3;
            rank.insert (i, r * 10 + (int) i.source);
            found.add (i);
        }
        found.sort_with_data ((a, b) => (int) rank.get (a) - (int) rank.get (b));
        if (found.length == 0)
            col.append (empty_card ("system-search-symbolic", "Nothing found", loading_flatpak || loading_appimage
                ? "Still reading the catalogues; try again in a moment." : "Try another word, or browse a category on Explore."));
        else grid_with_more (col, found, true);
        return col;
    }

    private Gtk.Widget detail_page (Item item) {
        var col = column ();
        col.append (pill ("‹  Back", false, () => { detail = null; render (); }));

        var h = hero ();
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 22);
        head.append (icon_for (item, 104));
        var title = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        title.hexpand = true;
        title.valign = Gtk.Align.CENTER;
        title.append (Crimson.kicker (item.developer != null && item.developer.length > 0 ? item.developer : source_name (item.source), true));
        title.append (display (item.name));
        if (item.summary.length > 0) {
            var s = Crimson.muted (item.summary);
            s.add_css_class ("h2");
            title.append (s);
        }
        var badges = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        badges.margin_top = 4;
        badges.append (Crimson.badge (source_name (item.source)));
        if (item.licence == Verdict.FREE) badges.append (Crimson.badge ("Free software"));
        if (item.version != null && item.version.length > 0) badges.append (Crimson.badge ("Version " + item.version));
        if (item.update_available) badges.append (Crimson.badge ("Update available", true));
        else if (item.installed) badges.append (Crimson.badge ("Installed"));
        title.append (badges);
        head.append (title);
        head.append (buttons (item));
        h.append (head);
        col.append (h);

        if (item.screenshots.length > 0) {
            var strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            for (int i = 0; i < item.screenshots.length && i < 6; i++) strip.append (screenshot (item.screenshots[i]));
            var sc = new Gtk.ScrolledWindow ();
            sc.vscrollbar_policy = Gtk.PolicyType.NEVER;
            sc.child = strip;
            sc.height_request = 274;
            col.append (sc);
        }

        var body = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        var about = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        about.hexpand = true;
        about.valign = Gtk.Align.START;
        about.append (Crimson.kicker ("About"));
        var text = new Gtk.Label (item.description.length > 0 ? item.description : item.summary.length > 0 ? item.summary : "Its project hasn't written a description.");
        text.wrap = true;
        text.xalign = 0;
        text.selectable = true;
        text.max_width_chars = 80;
        about.append (text);
        body.append (about);
        body.append (facts (item));
        col.append (body);
        return col;
    }

    private Gtk.Widget buttons (Item item) {
        var panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        panel.valign = Gtk.Align.CENTER;
        panel.width_request = 190;
        var b_now = busy.lookup (key_of (item));
        if (b_now != null) {
            var what = new Gtk.Label (b_now.verb + "…");
            what.add_css_class ("heading");
            what.xalign = 0;
            panel.append (what);
            var bar = new Gtk.ProgressBar ();
            if (b_now.pct >= 0) bar.fraction = b_now.pct / 100.0; else bar.pulse ();
            bar.name = "busy-bar";
            panel.append (bar);
            var stop = pill ("Cancel", false, () => b_now.cancel.cancel ());
            stop.halign = Gtk.Align.FILL;
            panel.append (stop);
            Timeout.add (150, () => {
                if (bar.get_root () == null) return GLib.Source.REMOVE;
                if (b_now.pct >= 0) bar.fraction = b_now.pct / 100.0; else bar.pulse ();
                return GLib.Source.CONTINUE;
            });
            return panel;
        }
        if (!item.installed) {
            var m = sample ? (item.methods.length > 0 ? item.methods[0] : null) : usable (item, (p) => Environment.find_program_in_path (p));
            if (m != null) {
                var b = pill ("Install", true, () => asked (item, "Installing"));
                b.add_css_class ("large");
                b.halign = Gtk.Align.FILL;
                panel.append (b);
                var how = new Gtk.Label (m.kind == Method.PACMAN ? "From [crimson-banner-apps] (pacman)" : m.kind == Method.FLATPAK ? "As a Flatpak, for your account" : "As an AppImage, in ~/Applications");
                how.add_css_class ("caption");
                panel.append (how);
            } else {
                string[] kinds = {};
                foreach (var x in item.methods) { bool seen = false; foreach (var k in kinds) if (k == x.kind) seen = true; if (!seen) kinds += x.kind; }
                var why = Crimson.muted ("This computer can't install it yet: it needs %s.".printf (string.joinv (" or ", kinds)));
                why.add_css_class ("caption");
                why.max_width_chars = 26;
                panel.append (why);
            }
        } else {
            if (item.update_available) { var u = pill ("Update", true, () => asked (item, "Updating")); u.add_css_class ("large"); u.halign = Gtk.Align.FILL; panel.append (u); }
            if (can_open (item)) {
                var o = pill ("Open", !item.update_available, () => asked (item, "Opening"));
                o.add_css_class ("large"); o.halign = Gtk.Align.FILL; panel.append (o);
            }
            var r = pill ("Remove", false, () => asked (item, "Removing"));
            r.add_css_class ("large"); r.halign = Gtk.Align.FILL; panel.append (r);
        }
        return panel;
    }

    private Gtk.Widget facts (Item item) {
        var card = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        card.width_request = 320;
        card.valign = Gtk.Align.START;
        card.append (Crimson.kicker ("Details"));
        string? version = item.version ?? item.installed_version;
        if (item.installed && item.installed_version != null && item.installed_version != item.version)
            version = item.installed_version + (item.version != null ? " (latest %s)".printf (item.version) : "");
        string?[] keys = { "From", "Licence", "Version", "Installed in", "Website", "Categories" };
        string[] cats = {};
        for (int i = 0; i < item.categories.length && i < 5; i++) cats += item.categories[i];
        string?[] values = {
            source_name (item.source) + (item.source == Source.FLATPAK ? " (%s)".printf (item.methods.length > 0 && item.methods[0].remote != null ? item.methods[0].remote : FLATHUB) : ""),
            item.license != null && item.license.length > 0 ? item.license + (item.licence == Verdict.FREE ? " · free software" : "") : "Not stated: check the project's page before relying on it",
            version,
            item.installed ? item.installed_where : null,
            item.homepage,
            cats.length > 0 ? string.joinv (", ", cats) : null
        };
        for (int i = 0; i < keys.length; i++) {
            if (values[i] == null || values[i].strip ().length == 0) continue;
            var f = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            var k = Crimson.kicker (keys[i]);
            k.add_css_class ("fact-key");
            f.append (k);
            var v = new Gtk.Label (values[i]);
            v.xalign = 0;
            v.wrap = true;
            v.wrap_mode = Pango.WrapMode.WORD_CHAR;
            v.selectable = true;
            f.append (v);
            card.append (f);
        }
        return card;
    }

    private Gtk.Widget screenshot (string url) {
        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        frame.add_css_class ("shot");
        frame.overflow = Gtk.Overflow.HIDDEN;
        frame.set_size_request (420, 262);
        var wait = new Gtk.Spinner ();
        wait.spinning = true;
        wait.vexpand = true;
        frame.append (wait);
        if (sample) return frame;
        fetch_picture.begin (url, (o, r) => {
            var path = fetch_picture.end (r);
            frame.remove (wait);
            if (!show_picture (frame, path)) {
                var l = new Gtk.Label ("The picture couldn't be loaded.");
                l.add_css_class ("caption");
                l.vexpand = true;
                frame.append (l);
            }
        });
        return frame;
    }


    // ── what's installed ──

    private GenericArray<Record> records = new GenericArray<Record> ();
    private Item system_item = new Item ();

    private static string key_of (Item i) { return "%d:%s".printf ((int) i.source, i.id); }

    private FlatpakInstalled? flatpak_row (Item item) {
        string? id = null;
        if (item.source == Source.FLATPAK) id = item.id;
        else foreach (var m in item.methods) if (m.kind == Method.FLATPAK && m.ref_name != null) {
            var parts = m.ref_name.split ("/");
            id = parts.length >= 2 ? parts[1] : m.ref_name;
            break;
        }
        if (id == null) return null;
        foreach (var f in flatpak_rows) if (f.id == id) return f;
        return null;
    }

    private Record? appimage_record (Item item) {
        foreach (var r in records) if (r.id == item.id) return r;
        return null;
    }

    private static string? pacman_package (Item item) {
        foreach (var m in item.methods) if (m.kind == Method.PACMAN) return m.package;
        return null;
    }

    private bool can_open (Item item) { return sample || flatpak_row (item) != null || appimage_record (item) != null; }

    private void mark (Item i) {
        if (sample) return;
        var fp = flatpak_row (i);
        var rec = fp == null ? appimage_record (i) : null;
        var pkg = pacman_package (i);
        bool pac = pkg != null && pacman_here_set.contains (pkg);
        i.installed = fp != null || rec != null || pac;
        i.installed_version = null;
        i.installed_where = null;
        if (fp != null) { i.installed_version = fp.version; i.installed_where = fp.installation == "system" ? "the system (all users)" : "your account"; }
        else if (rec != null) { i.installed_version = rec.version; i.installed_where = rec.file; }
        else if (pac) i.installed_where = "the system (pacman)";
        i.update_available = (fp != null && flatpak_update_ids.contains (fp.id)) || (rec != null && appimage_update_assets.contains (rec.id))
            || (i.source == Source.CRIMSON_BANNER && rec != null && i.version != null && rec.version != i.version);
    }

    /// What's installed from each source, and (when asked) which have updates, the system's included.
    private async void refresh_installed (bool check_updates) {
        if (sample) return;
        flatpak_rows = yield flatpak_installed ();
        records = installed_records ();
        if (check_updates) {
            checking = true;
            set_status (update_count ());
            flatpak_update_ids = yield flatpak_updates ();
            appimage_update_assets = yield appimage_updates (null);
            string? err;
            system = yield system_updates (out err);
            system_error = err;
            checking = false;
            checked_at = get_real_time ();
        }
        string[] names = {};
        foreach (var i in ours) { var p = pacman_package (i); if (p != null) names += p; }
        pacman_here_set = yield pacman_installed (names);

        var list = new GenericArray<Item> ();
        foreach (var i in ours) { mark (i); if (i.installed) list.add (i); }
        foreach (var f in flatpak_rows) {
            bool have = false;
            foreach (var i in list) { var r = flatpak_row (i); if (r != null && r.id == f.id) have = true; }
            if (have) continue;
            Item? known = null;
            foreach (var c in flatpaks) if (c.id == f.id) { known = c; break; }
            if (known == null) {
                known = new Item ();
                known.source = Source.FLATPAK; known.id = f.id; known.name = f.name;
                var m = new Method (Method.FLATPAK);
                m.remote = f.origin; m.ref_name = f.id;
                known.methods.add (m);
            }
            mark (known);
            list.add (known);
        }
        foreach (var r in records) {
            bool have = false;
            foreach (var i in list) if (i.id == r.id) have = true;
            if (have) continue;
            Item? known = null;
            foreach (var c in appimages) if (c.id == r.id) { known = c; break; }
            if (known == null) {
                known = new Item ();
                known.source = Source.APPIMAGE; known.id = r.id; known.name = r.name; known.summary = Path.get_basename (r.file);
                known.icon_path = r.icon;
                var m = new Method (Method.APPIMAGE);
                m.github = r.github;
                known.methods.add (m);
            }
            var up = appimage_update_assets.lookup (r.id);
            if (up != null) known.version = up.tag; else if (known.version == null) known.version = r.version;
            mark (known);
            list.add (known);
        }
        list.sort ((a, b) => a.update_available != b.update_available ? (a.update_available ? -1 : 1) : a.name.casefold ().collate (b.name.casefold ()));
        installed = list;
        foreach (var i in flatpaks) mark (i);
        foreach (var i in appimages) mark (i);
    }

    // ── doing things ──

    private void tell (string text) {
        var n = new Notification ("Software");
        n.set_body (text);
        application.send_notification (null, n);
    }

    /// The shell's Start menu looks again (a program installed or removed); nothing when the shell isn't there.
    private static void apps_changed () {
        try {
            Bus.get_sync (BusType.SESSION).call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "ReloadApps",
                null, null, DBusCallFlags.NO_AUTO_START, 2000);
        } catch (Error e) { }
    }

    private async void act (Item item, string verb) {
        if (verb == "Opening") { open_item (item); return; }
        if (sample) return;
        var key = key_of (item);
        if (busy.contains (key)) return;
        var b = new Busy ();
        b.verb = verb;
        busy.insert (key, b);
        render (true);
        string? err;
        if (verb == "Installing") err = yield install (item, b);
        else if (verb == "Updating") err = yield update (item, b);
        else err = yield remove (item, b);
        busy.remove (key);
        if (err == null) apps_changed ();
        var name = item == system_item ? "the system" : item.name;
        if (err == null) tell ("%s %s: done.".printf (verb, name));
        else if (err != "cancelled") tell ("%s %s didn't work: %s".printf (verb, name, err));
        yield refresh_installed (item == system_item);
        render (true);
    }

    private void progress_to (Busy b, int pct) {
        b.pct = pct;
        set_status (update_count ());
    }

    private async string? install (Item item, Busy b) {
        Method? m = null;
        if (item.source == Source.CRIMSON_BANNER) m = usable (item, (p) => Environment.find_program_in_path (p));
        else if (item.methods.length > 0) m = item.methods[0];
        if (m == null) return "This computer can't install it.";
        if (m.kind == Method.FLATPAK) return yield flatpak_install (m, (p) => progress_to (b, p), b.cancel);
        if (m.kind == Method.APPIMAGE) return yield appimage_install (item, m, (p) => progress_to (b, p), b.cancel);
        if (m.kind == Method.PACMAN) {
            // the first of our programs: [crimson-banner-apps] is added (the password is asked for)
            var e = yield enable_apps_repo ();
            if (e != null) return "the apps repository couldn't be added: " + e;
            return yield pacman_install ({ m.package }, (p) => progress_to (b, p), b.cancel);
        }
        return "it can't be installed that way";
    }

    private async string? update (Item item, Busy b) {
        if (item == system_item) return yield system_upgrade ((p) => progress_to (b, p), b.cancel);
        var fp = flatpak_row (item);
        if (fp != null) return yield flatpak_update (fp.id, fp.installation, (p) => progress_to (b, p), b.cancel);
        var rec = appimage_record (item);
        if (rec != null) {
            Method? m = null;
            foreach (var x in item.methods) if (x.kind == Method.APPIMAGE) m = x;
            if (m == null) { m = new Method (Method.APPIMAGE); m.github = rec.github; }
            var it = new Item ();
            it.source = item.source; it.id = rec.id; it.name = rec.name; it.version = item.version;
            return yield appimage_install (it, m, (p) => progress_to (b, p), b.cancel);
        }
        // pacman's packages update with the system (Arch has no partial upgrades)
        if (pacman_package (item) != null) return yield system_upgrade ((p) => progress_to (b, p), b.cancel);
        return "There's no update for it here.";
    }

    private async string? remove (Item item, Busy b) {
        var fp = flatpak_row (item);
        if (fp != null) return yield flatpak_remove (fp.id, fp.installation, b.cancel);
        var rec = appimage_record (item);
        if (rec != null) return appimage_remove (rec);
        var pkg = pacman_package (item);
        if (pkg != null && pacman_here_set.contains (pkg)) return yield pacman_remove ({ pkg }, (p) => progress_to (b, p), b.cancel);
        return "It isn't installed in a way Software can remove.";
    }

    private void open_item (Item item) {
        var fp = flatpak_row (item);
        if (fp != null) { flatpak_run (fp.id); return; }
        var rec = appimage_record (item);
        if (rec != null) appimage_run (rec);
    }

    private async void update_all () {
        var waiting = new GenericArray<Item> ();
        foreach (var i in installed) if (i.update_available) waiting.add (i);
        foreach (var i in waiting) yield act (i, "Updating");
    }

    /// Everything: the system first (Arch's way), then the programs.
    private async void update_everything () {
        if (system.length > 0) yield act (system_item, "Updating");
        yield update_all ();
    }

    private async void check () {
        if (checking || sample) return;
        render (true);
        yield refresh_installed (true);
        render (true);
    }

    private async void install_flatpak_itself () {
        var b = new Busy ();
        b.verb = "Installing Flatpak";
        busy.insert ("flatpak-itself", b);
        render (true);
        var err = yield pacman_install ({ "flatpak" }, (p) => progress_to (b, p), b.cancel);
        busy.remove ("flatpak-itself");
        if (err != null) { if (err != "cancelled") tell ("Couldn't install Flatpak: " + err); render (true); return; }
        yield prepare_flathub ();
    }

    /// Flathub added for you and its catalogue fetched, then read.
    private async void prepare_flathub () {
        if (sample || loading_flatpak) return;
        loading_flatpak = true;
        render (true);
        var err = yield flatpak_prepare (null);
        loading_flatpak = false;
        if (err != null) tell (err);
        yield load_flatpak ();
        yield refresh_installed (false);
        render (true);
    }

    private void add_appimage_file () {
        var d = new Gtk.FileDialog ();
        d.title = "Add an AppImage";
        var f = new Gtk.FileFilter ();
        f.name = "AppImages";
        f.add_pattern ("*.AppImage");
        f.add_pattern ("*.appimage");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        d.open.begin (this, null, (o, r) => {
            try {
                var file = d.open.end (r);
                if (file == null || file.get_path () == null) return;
                var path = file.get_path ();
                appimage_add_file.begin (path, (o2, r2) => {
                    var err = appimage_add_file.end (r2);
                    tell (err == null ? "%s is in your Applications folder and the Start menu.".printf (Path.get_basename (path)) : "Couldn't add it: " + err);
                    if (err == null) apps_changed ();
                    refresh_installed.begin (false, (o3, r3) => { refresh_installed.end (r3); render (true); });
                });
            } catch (Error e) { }
        });
    }

    // ── the updates page ──

    private Gtk.Widget updates_page () {
        var col = column ();
        int programs = update_count ();
        var h = hero ();
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        words.hexpand = true;
        words.append (Crimson.kicker ("This computer", true));
        words.append (display ("Updates"));
        string when = checked_at > 0 ? " Last looked at %s.".printf (new DateTime.from_unix_local (checked_at / 1000000).format ("%H:%M")) : "";
        words.append (Crimson.muted ((programs + system.length > 0
            ? "The system and every program, from all three sources, brought up to date in one place."
            : "Everything is up to date.") + when));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        if (programs + system.length > 0) actions.append (pill ("Update everything", true, () => update_everything.begin ()));
        actions.append (pill (checking ? "Looking…" : "Check for updates", false, () => check.begin ()));
        words.append (actions);
        row.append (words);
        row.append (lcd ({ "System", "Programs" }, { system.length, programs }, { 3, 2 }));
        h.append (row);
        col.append (h);

        col.append (section_head ("The system", system.length, system.length > 0 && !busy.contains (key_of (system_item)) ? "Update the system" : null,
                                  () => act.begin (system_item, "Updating")));
        var sb = busy.lookup (key_of (system_item));
        if (sb != null) {
            var c = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
            c.append (Crimson.kicker ("Updating the system… pacman asks for the administrator password", true));
            var bar = new Gtk.ProgressBar ();
            Timeout.add (150, () => {
                if (bar.get_root () == null) return GLib.Source.REMOVE;
                if (sb.pct >= 0) bar.fraction = sb.pct / 100.0; else bar.pulse ();
                return GLib.Source.CONTINUE;
            });
            c.append (bar);
            var stop = pill ("Cancel", false, () => sb.cancel.cancel ());
            c.append (stop);
            col.append (c);
        } else if (!pacman_here () && !sample)
            col.append (empty_card ("applications-system-symbolic", "The system isn't updated from here",
                "This system doesn't use pacman: its own update tool keeps it up to date."));
        else if (system_error != null)
            col.append (empty_card ("dialog-warning-symbolic", "Couldn't look for system updates", system_error));
        else if (system.length == 0)
            col.append (empty_card ("emblem-ok-symbolic", checking ? "Looking for updates…" : "The system is up to date",
                checked_at > 0 || sample ? "Arch's packages, the kernel and Crimson Banner OS itself." : "Press Check for updates to look."));
        else {
            var list = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
            var head = Crimson.muted ("Arch updates everything together, so these are installed as one (pacman -Syu).");
            head.add_css_class ("caption");
            head.margin_bottom = 8;
            list.append (head);
            for (int i = 0; i < system.length && i < 200; i++) {
                var u = system[i];
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                r.margin_top = 4; r.margin_bottom = 4;
                var n = new Gtk.Label (u.name);
                n.xalign = 0;
                n.hexpand = true;
                n.ellipsize = Pango.EllipsizeMode.END;
                r.append (n);
                var v = new Gtk.Label ("%s  →  %s".printf (u.from, u.to));
                v.add_css_class ("caption");
                v.add_css_class ("numeric");
                r.append (v);
                list.append (r);
            }
            if (system.length > 200) list.append (Crimson.muted ("and %d more".printf (system.length - 200)));
            col.append (list);
        }

        var waiting = new GenericArray<Item> ();
        foreach (var i in installed) if (i.update_available) waiting.add (i);
        col.append (section_head ("Programs", waiting.length, waiting.length > 0 ? "Update all" : null, () => update_all.begin ()));
        if (waiting.length > 0) col.append (card_grid (waiting, true));
        else col.append (empty_card ("emblem-ok-symbolic", "Every program is up to date", "Flatpaks, AppImages and Crimson Banner's own programs."));
        return col;
    }

    // ── the sample: a few programs in each place, as if the catalogues had been read ──

    private Item sample_item (Source src, string id, string name, string summary, string cat, bool is_installed = false, bool update = false) {
        var i = new Item ();
        i.source = src; i.id = id; i.name = name; i.summary = summary; i.license = "GPL-3.0-or-later";
        i.developer = name + " developers"; i.version = "2.4.1"; i.categories.add (cat);
        i.installed = is_installed; i.installed_version = is_installed ? (update ? "2.3.0" : "2.4.1") : null;
        i.update_available = update; i.homepage = "https://example.invalid/" + id;
        i.installed_where = is_installed ? (src == Source.FLATPAK ? "user" : "system") : null;
        i.description = summary + ".\n\nA longer description of what it does, how it fits with the rest of the system and who makes it.";
        var m = new Method (src == Source.FLATPAK ? Method.FLATPAK : Method.APPIMAGE);
        m.url = "https://example.invalid/" + id;
        m.sha256 = string.nfill (64, '0');
        i.methods.add (m);
        return i;
    }

    private void show_sample (string which) {
        sample = true;
        ours.add (sample_item (Source.CRIMSON_BANNER, "planner", "Planner", "Economic computation for central planning", "Office"));
        ours.add (sample_item (Source.CRIMSON_BANNER, "archive", "People's Archive", "Library catalogue and reading room", "Education", true));
        ours.add (sample_item (Source.CRIMSON_BANNER, "atlas", "Atlas", "Maps that work without the network", "Science"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.libreoffice.LibreOffice", "LibreOffice", "The office suite: documents, sheets and slides", "Office", true, true));
        flatpaks.add (sample_item (Source.FLATPAK, "org.gimp.GIMP", "GIMP", "Edit photos and make pictures", "Graphics"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.inkscape.Inkscape", "Inkscape", "Vector drawing", "Graphics"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.kde.krita", "Krita", "Digital painting", "Graphics"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.videolan.VLC", "VLC", "Plays every kind of film and music", "AudioVideo"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.blender.Blender", "Blender", "3D modelling and animation", "Graphics"));
        appimages.add (sample_item (Source.APPIMAGE, "kdenlive", "Kdenlive", "Video editing", "AudioVideo"));
        loaded_flatpak = true;
        loaded_appimage = true;
        foreach (var list in new GenericArray<Item>[] { ours, flatpaks }) foreach (var i in list) if (i.installed) installed.add (i);
        string[] pk = { "linux", "mesa", "firefox", "pipewire", "systemd", "gtk4", "vala" };
        string[] from = { "6.18.3.arch1-1", "25.3.1-1", "145.0-1", "1.4.9-1", "258.2-1", "1:4.20.2-1", "0.56.18-1" };
        string[] to = { "6.18.4.arch1-1", "25.3.2-1", "145.0.1-1", "1.4.10-1", "258.3-1", "1:4.20.3-1", "0.56.19-1" };
        for (int i = 0; i < pk.length; i++) { var u = new PackageUpdate (); u.name = pk[i]; u.from = from[i]; u.to = to[i]; system.add (u); }
        checked_at = new DateTime.local (2026, 12, 3, 9, 41, 0).to_unix () * 1000000;
        if (which == "busy") {
            var b = new Busy ();
            b.verb = "Installing";
            b.pct = 42;
            busy.insert (key_of (flatpaks[1]), b);
            detail = flatpaks[1];
        }
        switch (which) {
        case "crimson": place = Place.CRIMSON; break;
        case "flatpak": place = Place.FLATPAK; break;
        case "appimage": place = Place.APPIMAGE; break;
        case "installed": place = Place.INSTALLED; break;
        case "updates": place = Place.UPDATES; break;
        default: place = Place.EXPLORE; break;
        }
        if (which == "detail") detail = flatpaks[0];
        if (which == "search") { search.text = "in"; return; }
        render ();
    }
}

}
