// SPDX-License-Identifier: GPL-3.0-or-later
// Software's window, laid out as the shell's was: a sidebar (Explore, Crimson Banner, Arch, AUR, Flatpak, AppImage,
// Installed, Updates), a top bar (what Software is doing, and the search), and the page: Explore's front page, each
// source's programs, what's installed, a search across every source, one program's own page, or the build scripts
// to read before something is built from the AUR.
namespace Software {

public enum Place { EXPLORE, CRIMSON, ARCH, AUR, FLATPAK, APPIMAGE, INSTALLED, UPDATES, SEARCH }

private const int PLACES = 8;      // the sidebar's: all but Search

/// Well-known free programs shown on Explore when Flathub has them.
private const string[] PICKS = {
    "org.libreoffice.LibreOffice", "org.mozilla.firefox", "org.gimp.GIMP", "org.inkscape.Inkscape", "org.kde.krita",
    "org.videolan.VLC", "org.blender.Blender", "org.audacityteam.Audacity", "com.obsproject.Studio", "org.kde.kdenlive",
    "org.mozilla.Thunderbird", "org.freecad.FreeCAD", "org.qgis.qgis", "org.octave.Octave", "org.kde.kstars", "org.gnu.emacs"
};

/// Well-known free programs shown on the Arch page when this system's repositories have them.
private const string[] ARCH_PICKS = {
    "libreoffice-fresh", "firefox", "gimp", "inkscape", "krita", "vlc", "blender", "audacity", "obs-studio", "kdenlive",
    "thunderbird", "freecad", "qgis", "octave", "kstars", "emacs"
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
        .script { font-family: monospace; font-size: 12px; padding: 14px; background-color: @panel; }
        .warn-card { border-left: 3px solid #DD6B20; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

public string source_name (Source s) {
    switch (s) {
    case Source.CRIMSON_BANNER: return "Crimson Banner";
    case Source.FLATPAK: return "Flatpak";
    case Source.ARCH: return "Arch";
    case Source.AUR: return "AUR · community";
    default: return "AppImage";
    }
}

private string settings_file () { return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "software.ini"); }

/// The sidebar's "Free software only" switch, kept between runs (off unless turned on).
private bool load_free_only () {
    var k = new KeyFile ();
    try { k.load_from_file (settings_file (), KeyFileFlags.NONE); return k.get_boolean ("Software", "FreeSoftwareOnly"); }
    catch (Error e) { return false; }
}

private void save_free_only (bool on) {
    var k = new KeyFile ();
    try { k.load_from_file (settings_file (), KeyFileFlags.KEEP_COMMENTS); } catch (Error e) { }
    k.set_boolean ("Software", "FreeSoftwareOnly", on);
    try {
        DirUtils.create_with_parents (Path.get_dirname (settings_file ()), 0700);
        k.save_to_file (settings_file ());
    } catch (Error e) { }
}

public class Window : Gtk.ApplicationWindow {
    private Place place = Place.EXPLORE;
    private Place before_search = Place.EXPLORE;
    private GenericArray<Item> ours = new GenericArray<Item> ();
    private GenericArray<Item> flatpaks = new GenericArray<Item> ();
    private GenericArray<Item> appimages = new GenericArray<Item> ();
    private GenericArray<Item> installed = new GenericArray<Item> ();
    // Arch's repositories (read once, from this computer's lists) and the AUR (asked as you search)
    private GenericArray<Item> arch = new GenericArray<Item> ();
    private int arch_not_free;
    private bool loaded_arch;
    private bool loading_arch;
    private GenericArray<Item> aur_found = new GenericArray<Item> ();
    private string aur_words = "";
    private bool aur_asking;
    private string? aur_note;
    private Cancellable? aur_cancel;
    private uint aur_timer;
    private Review? review;
    private Item? confirm_aur;               // "Build the updates" pressed: asked once more, in the list
    private string? ours_note;
    private string? appimage_note;
    private bool loaded_flatpak;
    private bool loaded_appimage;
    private bool loading_flatpak;
    private bool loading_appimage;
    private bool free_only = load_free_only ();   // the sidebar's switch: hide what isn't free
    private Item? detail;
    private string? category;
    private int shown = PAGE;
    private bool sample;
    private string data_dir;

    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Label status_dot = new Gtk.Label ("●");
    private Gtk.Label status_text = new Gtk.Label ("");
    private Gtk.ScrolledWindow page = new Gtk.ScrolledWindow ();
    private Gtk.Button[] nav = new Gtk.Button[PLACES];
    private Gtk.Label updates_badge;

    // what's on this computer
    private GenericArray<FlatpakInstalled> flatpak_rows = new GenericArray<FlatpakInstalled> ();
    private GenericSet<string> flatpak_update_ids = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, Asset> appimage_update_assets = new HashTable<string, Asset> (str_hash, str_equal);
    private GenericSet<string> pacman_here_set = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, string> pacman_have = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> package_records = new HashTable<string, string> (str_hash, str_equal);
    private GenericArray<PackageUpdate> aur_waiting = new GenericArray<PackageUpdate> ();
    private bool has_yay;
    private GenericArray<PackageUpdate> system = new GenericArray<PackageUpdate> ();
    private string? system_error;
    private bool checking;
    private int64 checked_at;
    // what's being done: progress (-1 while it can't say) and a way to stop it, by source:id
    private HashTable<string, Busy> busy = new HashTable<string, Busy> (str_hash, str_equal);

    private class Busy { public int pct = -1; public Cancellable cancel = new Cancellable (); public string verb = ""; }

    /// Build scripts being read before something is built from the AUR.
    private class Review {
        public Item item;
        public string verb;
        public bool with_yay;
        public bool loading = true;
        public GenericArray<Script> scripts = new GenericArray<Script> ();
        public string? note;
        public int tab;
        public Cancellable cancel = new Cancellable ();
        public Review (Item item, string verb) { this.item = item; this.verb = verb; }
    }

    /// Install, update, open or remove: what the window was asked to do.
    public signal void asked (Item item, string verb);

    public Window (Gtk.Application app, string? sample_page) {
        Object (application: app, title: "Software");
        set_default_size (1120, 740);
        system_item.id = "system";
        system_item.name = "The system";
        aur_item.id = "aur-updates";
        aur_item.name = "the AUR's packages";
        aur_item.source = Source.AUR;
        yay_item.id = "yay";
        yay_item.name = "yay";
        yay_item.source = Source.AUR;
        has_yay = yay_program () != null;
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
            if (k == Gdk.Key.Escape && review != null) { close_review (); return true; }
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
        string[] labels = { "Explore", "Crimson Banner", "Arch", "AUR", "Flatpak", "AppImage", "Installed", "Updates" };
        string[] icons = { "view-grid-symbolic", "security-high-symbolic", "package-x-generic-symbolic", "system-users-symbolic",
                           "folder-download-symbolic", "application-x-executable-symbolic", "view-list-symbolic", "software-update-available-symbolic" };
        for (int i = 0; i < PLACES; i++) {
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name (icons[i]));
            var t = new Gtk.Label (labels[i]);
            t.xalign = 0;
            t.hexpand = true;
            row.append (t);
            if ((Place) i == Place.UPDATES) {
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
        // free software comes first everywhere; this hides the rest, for those who want only free software
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        foot.margin_start = 10;
        var label = Crimson.kicker ("Free software only");
        label.hexpand = true;
        label.xalign = 0;
        foot.append (label);
        var only = new Gtk.Switch ();
        only.active = free_only;
        only.valign = Gtk.Align.CENTER;
        only.tooltip_text = "Hide programs whose licence isn't free, or doesn't say";
        only.notify["active"].connect (() => { free_only = only.active; save_free_only (free_only); shown = PAGE; render (); });
        foot.append (only);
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

    /// Arch's packages, from this computer's package lists; only the free ones are kept (and our own repositories'
    /// are left to the Crimson Banner page).
    private async void load_arch () {
        if (loading_arch || loaded_arch || sample || !pacman_here ()) return;
        loading_arch = true;
        render (true);
        GenericArray<Item>? found = null;
        new Thread<void*> ("arch", () => {
            found = arch_catalogue ();
            Idle.add (load_arch.callback);
            return null;
        });
        yield;
        var kept = new GenericArray<Item> ();
        int not_free = 0;
        foreach (var i in found) {
            if (i.repository != null && i.repository.has_prefix ("crimson-banner")) continue;
            kept.add (i);
            if (i.licence != Verdict.FREE) not_free++;
        }
        arch = kept;
        arch_not_free = not_free;
        loading_arch = false;
        loaded_arch = true;
        foreach (var i in arch) mark (i);
        render (true);
    }

    /// Whether a program is shown: everything, free software first, unless the sidebar's switch hides what isn't free.
    private bool shows (Item i) { return !free_only || i.licence == Verdict.FREE; }

    /// The ones shown, free software first, otherwise in the order they came.
    private GenericArray<Item> free_first (GenericArray<Item> items) {
        var out_ = new GenericArray<Item> ();
        foreach (var i in items) if (i.licence == Verdict.FREE) out_.add (i);
        if (!free_only) foreach (var i in items) if (i.licence != Verdict.FREE) out_.add (i);
        return out_;
    }

    /// Asks the AUR, once the typing has paused; only the newest question's answer is shown.
    private void ask_aur_soon (string words) {
        if (aur_timer != 0) { GLib.Source.remove (aur_timer); aur_timer = 0; }
        if (sample || words.length < 2) return;
        aur_timer = Timeout.add (450, () => { aur_timer = 0; ask_aur.begin (words); return GLib.Source.REMOVE; });
    }

    private async void ask_aur (string words) {
        if (aur_cancel != null) aur_cancel.cancel ();
        var cancel = new Cancellable ();
        aur_cancel = cancel;
        aur_asking = true;
        aur_note = null;
        render (true);
        GenericArray<Item> found;
        try { found = yield aur_search (words, cancel); }
        catch (Error e) {
            if (cancel.is_cancelled ()) return;
            found = new GenericArray<Item> ();
            aur_note = e.message.contains ("Too many") ? "Too many matches on the AUR: try a longer word." : "The AUR couldn't be asked (%s).".printf (e.message);
        }
        if (cancel.is_cancelled ()) return;
        aur_asking = false;
        aur_found = found;
        aur_words = words;
        foreach (var i in aur_found) mark (i);
        if (place == Place.SEARCH || place == Place.AUR) render (true);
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
        if (review != null) review.cancel.cancel ();
        review = null;
        category = cat;
        shown = PAGE;
        if (search.text.length > 0) { search.text = ""; place = p; }
        render ();
        if (p == Place.FLATPAK && !loaded_flatpak && !sample) load_flatpak.begin ();
        if (p == Place.APPIMAGE && !loaded_appimage && !sample) load_appimages.begin (false);
        if (p == Place.ARCH) load_arch.begin ();
    }

    private void on_search () {
        var q = search.text.strip ();
        if (q.length > 0 && place != Place.SEARCH) { before_search = place; place = Place.SEARCH; }
        else if (q.length == 0 && place == Place.SEARCH) place = before_search;
        detail = null;
        if (review != null) review.cancel.cancel ();
        review = null;
        shown = PAGE;
        render ();
        if (q.length > 0) { load_arch.begin (); ask_aur_soon (q); }
    }

    /// Programs with an update of their own (Arch's packages update with the system, the AUR's on their own).
    private static bool own_update (Item i) { return i.update_available && i.source != Source.ARCH && i.source != Source.AUR; }

    private int update_count () {
        int n = 0;
        foreach (var i in installed) if (own_update (i)) n++;
        return n;
    }

    private void render (bool keep_scroll = false) {
        double at = page.vadjustment.value;
        int updates = update_count ();
        for (int i = 0; i < PLACES; i++) {
            bool on = (Place) i == place || (place == Place.SEARCH && (Place) i == before_search);
            if (on) nav[i].add_css_class ("on"); else nav[i].remove_css_class ("on");
        }
        int waiting = updates + system.length + aur_waiting.length;
        updates_badge.label = waiting.to_string ();
        updates_badge.visible = waiting > 0;
        set_status (updates);
        Gtk.Widget content;
        if (review != null) content = review_page (review);
        else if (detail != null) content = detail_page (detail);
        else switch (place) {
            case Place.EXPLORE: content = explore_page (); break;
            case Place.INSTALLED: content = installed_page (); break;
            case Place.UPDATES: content = updates_page (); break;
            case Place.SEARCH: content = search_page (); break;
            case Place.ARCH: content = arch_place (); break;
            case Place.AUR: content = aur_place (); break;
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
        else if (loading_arch) { text = "Reading Arch's package lists…"; kind = "busy"; }
        else if (aur_asking) { text = "Asking the AUR…"; kind = "busy"; }
        else if (updates + system.length + aur_waiting.length > 0) { int u = updates + system.length + aur_waiting.length; text = "%d update%s waiting".printf (u, u == 1 ? "" : "s"); kind = "updates"; }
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
        if (item.licence != Verdict.FREE && !item.update_available && !item.installed) {
            var nf = new Gtk.Label (item.licence == Verdict.NOT_FREE ? "NOT FREE SOFTWARE" : "LICENCE NOT STATED");
            nf.add_css_class ("mark");
            nf.add_css_class ("dim-label");
            foot.append (nf);
        }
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
        words.append (Crimson.kicker ("Software · free software first", true));
        words.append (display ("Everything for Crimson Banner OS"));
        words.append (Crimson.muted ("Our own catalogue, Arch's packages, the AUR, Flathub and AppImageHub, in one place. Free software comes first; programs that aren't free are marked as such."));
        row.append (words);
        row.append (lcd ({ "Ours", "Flatpak", "AppImage" }, { ours.length, flatpaks.length, appimages.length }, { 2, 3, 3 }));
        h.append (row);
        col.append (h);

        col.append (section_head ("From Crimson Banner OS", ours.length, "All", () => go (Place.CRIMSON)));
        if (ours.length > 0) col.append (card_grid (ours, false, 6));
        else col.append (empty_card ("security-high-symbolic", "Nothing published yet",
            ours_note ?? "Programs made for Crimson Banner OS that are too big or specialised for every install will appear here."));

        var updates = new GenericArray<Item> ();
        foreach (var i in installed) if (own_update (i)) updates.add (i);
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
            about = "Programs from Flathub (run by the GNOME Foundation with KDE), free software first. New ones go into your own account: no password needed.";
            items = free_first (flatpaks); busy = loading_flatpak;
            if (flatpak_here ()) actions.append (pill (flatpaks.length == 0 ? "Set up Flathub" : "Refresh", flatpaks.length == 0, () => prepare_flathub.begin ()));
            else actions.append (pill ("Install Flatpak", true, () => install_flatpak_itself.begin ()));
        } else {
            kicker = "AppImageHub"; title = "AppImage";
            about = "Programs from AppImageHub, free software first, downloaded from each project's own release into your Applications folder, checked and added to the Start menu.";
            items = free_first (appimages);
            note = appimage_note; busy = loading_appimage;
            actions.append (pill ("Add an AppImage file…", false, add_appimage_file));
            actions.append (pill ("Refresh", false, () => { load_appimages.begin (true); }));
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
            else col.append (empty_card ("application-x-executable-symbolic", "No programs to show", free_only ? "Refresh, or turn off “Free software only”." : "Refresh to fetch AppImageHub's list."));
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
        head.append (Crimson.kicker ("Search · every source", true));
        head.append (display ("“%s”".printf (q)));
        col.append (head);
        // whole-name matches first, then names beginning with it, then names holding it, then the rest; ours first
        var found = new GenericArray<Item> ();
        var rank = new HashTable<Item, int?> (direct_hash, direct_equal);
        var aur = aur_words == q ? aur_found : new GenericArray<Item> ();
        GenericArray<Item>[] sources = { ours, flatpaks, appimages, arch, aur };
        int hidden = 0;
        foreach (var list in sources) foreach (var i in list) {
            if (!shows (i)) { hidden++; continue; }
            var n = i.name.casefold ();
            if (!n.contains (qf) && !i.summary.casefold ().contains (qf) && !i.id.down ().contains (q.down ())) continue;
            int r = n == qf ? 0 : n.has_prefix (qf) ? 1 : n.contains (qf) ? 2 : 3;
            rank.insert (i, (i.licence == Verdict.FREE ? 0 : 100) + r * 10 + (int) i.source);     // free software first
            found.add (i);
        }
        found.sort_with_data ((a, b) => (int) rank.get (a) - (int) rank.get (b));
        string? about_aur = aur_asking ? "Asking the AUR…" : aur_note;
        if (about_aur == null && aur_words == q && aur.length > 0)
            about_aur = "AUR · community: build scripts shared by Arch's users, which nobody reviews; Software shows each one before it builds anything.";
        if (hidden > 0) about_aur = (about_aur != null ? about_aur + " " : "") + "%d more aren't shown: their licence isn't free, or doesn't say (“Free software only” is on).".printf (hidden);
        if (about_aur != null) {
            var a = Crimson.muted (about_aur);
            a.add_css_class ("caption");
            a.margin_start = 4;
            col.append (a);
        }
        if (found.length == 0)
            col.append (empty_card ("system-search-symbolic", "Nothing found", loading_flatpak || loading_appimage || loading_arch || aur_asking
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
        title.append (Crimson.kicker (item.source == Source.AUR ? "AUR · community-built, not reviewed"
            : item.developer != null && item.developer.length > 0 ? item.developer : source_name (item.source), true));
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
        else badges.append (Crimson.badge (item.licence == Verdict.NOT_FREE ? "Not free software" : "Licence not stated", true));
        if (item.version != null && item.version.length > 0) badges.append (Crimson.badge ("Version " + item.version));
        if (item.out_of_date > 0) badges.append (Crimson.badge ("Flagged out of date", true));
        if (item.update_available) badges.append (Crimson.badge ("Update available", true));
        else if (item.installed) badges.append (Crimson.badge ("Installed"));
        title.append (badges);
        head.append (title);
        head.append (buttons (item));
        h.append (head);
        col.append (h);
        if (item.source == Source.AUR) col.append (aur_warning ());
        if (item.licence != Verdict.FREE) col.append (licence_note (item));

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
                var b = m.kind == Method.AUR ? pill ("Review and install…", true, () => start_review (item, "Installing"))
                                             : pill ("Install", true, () => asked (item, "Installing"));
                b.add_css_class ("large");
                b.halign = Gtk.Align.FILL;
                panel.append (b);
                var how = new Gtk.Label (m.kind == Method.PACMAN ? "From [crimson-banner-apps] (pacman)"
                    : m.kind == Method.ARCH ? "From Arch's [%s] repository (pacman)".printf (item.repository ?? "")
                    : m.kind == Method.AUR ? "Built here from its script, with yay"
                    : m.kind == Method.FLATPAK ? "As a Flatpak, for your account" : "As an AppImage, in ~/Applications");
                how.wrap = true;
                how.max_width_chars = 26;
                how.xalign = 0;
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
            if (item.update_available && item.source == Source.AUR) { var u = pill ("Review and update…", true, () => start_review (item, "Updating")); u.add_css_class ("large"); u.halign = Gtk.Align.FILL; panel.append (u); }
            else if (item.update_available) { var u = pill ("Update", true, () => asked (item, "Updating")); u.add_css_class ("large"); u.halign = Gtk.Align.FILL; panel.append (u); }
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
        string?[] keys = { "From", "Licence", "Version", "Installed in", "Website", "Categories", "Votes", "Maintainer", "On the AUR" };
        string[] cats = {};
        for (int i = 0; i < item.categories.length && i < 5; i++) cats += item.categories[i];
        string?[] values = {
            source_name (item.source) + (item.source == Source.FLATPAK ? " (%s)".printf (item.methods.length > 0 && item.methods[0].remote != null ? item.methods[0].remote : FLATHUB)
                                         : item.source == Source.ARCH && item.repository != null ? " [%s]".printf (item.repository) : ""),
            item.license != null && item.license.length > 0 ? item.license + (item.licence == Verdict.FREE ? " · free software" : " · not free software") : "Not stated: check the project's page before relying on it",
            version,
            item.installed ? item.installed_where : null,
            item.homepage,
            cats.length > 0 ? string.joinv (", ", cats) : null,
            item.votes >= 0 ? "%d (popularity %.2f)".printf (item.votes, item.popularity) : null,
            item.source == Source.AUR ? (item.developer ?? "Nobody: it's orphaned") : null,
            item.source == Source.AUR ? aur_page (item.name) : null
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


    // ── Arch's repositories and the AUR ──

    private GenericArray<Item> recorded (string kind) {
        var list = new GenericArray<Item> ();
        var want = kind == "aur" ? Source.AUR : Source.ARCH;
        foreach (var i in installed) if (i.source == want) list.add (i);
        return list;
    }

    private Gtk.Widget arch_place () {
        var col = column ();
        var h = hero ();
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        words.hexpand = true;
        words.append (Crimson.kicker ("Arch Linux · its own repositories", true));
        words.append (display ("Arch packages"));
        words.append (Crimson.muted ("Packages built and signed by Arch Linux's packagers, installed with pacman (the administrator password is asked for) and kept up to date with the system."));
        if (loaded_arch && arch_not_free > 0)
            words.append (Crimson.muted ((free_only ? "Only free software is shown: %d packages are left out, because their licence isn't free or isn't one Software knows."
                                                    : "Free software comes first; %d packages whose licence isn't free, or isn't one Software knows, are marked.").printf (arch_not_free)));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        actions.append (pill ("Search Arch's packages", true, () => search.grab_focus ()));
        words.append (actions);
        row.append (words);
        row.append (lcd ({ "Packages", "Free" }, { arch.length, arch.length - arch_not_free }, { 5, 5 }));
        h.append (row);
        col.append (h);
        if (!pacman_here () && !sample) {
            col.append (empty_card ("package-x-generic-symbolic", "This system doesn't use pacman", "Arch's packages can be installed on Arch Linux and the systems built on it."));
            return col;
        }
        if (loading_arch) { col.append (loading ("Reading Arch's package lists…")); return col; }
        var mine = recorded ("arch");
        if (mine.length > 0) {
            col.append (section_head ("Installed from here", mine.length, null, null));
            col.append (card_grid (mine, false));
        }
        var picks = new GenericArray<Item> ();
        foreach (var id in ARCH_PICKS) foreach (var a in arch) if (a.id == id) picks.add (a);
        col.append (section_head ("Well-known programs", picks.length, null, null));
        if (picks.length > 0) col.append (card_grid (picks, false));
        col.append (empty_card ("system-search-symbolic", "Thousands more",
            "Arch has programs, fonts, libraries and tools. Search for any of them: matches from Arch appear with everything else."));
        return col;
    }

    /// What it means that a program isn't free software, said once, plainly, on its page: no refusal, no lecture.
    private Gtk.Widget licence_note (Item item) {
        var w = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
        var d = disc ("dialog-information-symbolic", 40);
        d.valign = Gtk.Align.START;
        w.append (d);
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var head = new Gtk.Label (item.licence == Verdict.NOT_FREE ? "Not free software" : "Its licence isn't stated");
        head.add_css_class ("h2");
        head.xalign = 0;
        t.append (head);
        t.append (Crimson.muted (item.licence == Verdict.NOT_FREE
            ? "Its licence doesn't give everyone the freedom to use, study, change and share it, so only its makers can see what it does or fix it. Crimson Banner puts free software first and marks programs like this one; it's your choice whether to install it."
            : "The project doesn't say under which licence it's shared, so Software can't tell whether it's free software. Its own page may say more."));
        w.append (t);
        return w;
    }

    private Gtk.Widget aur_warning () {
        var w = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
        w.add_css_class ("warn-card");
        var d = disc ("dialog-warning-symbolic", 40);
        d.valign = Gtk.Align.START;
        w.append (d);
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var head = new Gtk.Label ("Community-built, not reviewed");
        head.add_css_class ("h2");
        head.xalign = 0;
        t.append (head);
        t.append (Crimson.muted ("Anyone with an AUR account can publish a build script, and nobody checks it first. It runs on this computer with your permissions while it builds, and what it builds is installed for everyone. Software shows you the script before anything is built: read it, or ask someone who can."));
        w.append (t);
        return w;
    }

    private Gtk.Widget aur_place () {
        var col = column ();
        var h = hero ();
        h.append (Crimson.kicker ("Arch User Repository · community-built", true));
        h.append (display ("AUR"));
        h.append (Crimson.muted ("Build scripts (PKGBUILDs) shared by Arch's users, for programs Arch doesn't package. yay builds them here and installs them with pacman. Free software comes first."));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        actions.append (pill ("Search the AUR", true, () => search.grab_focus ()));
        if (!has_yay && !sample && pacman_here ()) actions.append (pill ("Set up yay…", false, () => start_review (yay_item, "Setting up")));
        h.append (actions);
        if (!has_yay && !sample)
            h.append (Crimson.muted ("yay isn't installed yet: it's set up with the first program you build (from your repositories when one has it, else built from the AUR too)."));
        col.append (h);
        col.append (aur_warning ());
        if (!pacman_here () && !sample) {
            col.append (empty_card ("package-x-generic-symbolic", "This system doesn't use pacman", "The AUR's build scripts are for Arch Linux and the systems built on it."));
            return col;
        }
        var mine = recorded ("aur");
        if (mine.length > 0) {
            col.append (section_head ("Built from here", mine.length, null, null));
            col.append (card_grid (mine, false));
        }
        if (aur_words.length > 0 && aur_found.length > 0) {
            var shown_ = free_first (aur_found);
            col.append (section_head ("Last search: “%s”".printf (aur_words), shown_.length, null, null));
            col.append (card_grid (shown_, false, 12));
        } else
            col.append (empty_card ("system-search-symbolic", "Search the AUR",
                "Type in the search box: matches from the AUR appear with everything else, marked “AUR · community”."));
        return col;
    }

    // ── reading the build scripts before building ──

    private void start_review (Item item, string verb) {
        if (review != null) review.cancel.cancel ();
        var rv = new Review (item, verb);
        rv.with_yay = !has_yay && item != yay_item;
        review = rv;
        render ();
        if (sample) return;
        load_review.begin (rv);
    }

    private async void load_review (Review rv) {
        if (rv.item == yay_item) {
            bool packaged = yield yay_in_repos ();
            if (packaged) {
                // a repository has it (signed by its packagers): nothing of the AUR's to read
                rv.loading = false;
                rv.note = "One of this system's repositories has yay, so it's installed from there with pacman, signed by that repository's packagers.";
                if (review == rv) render ();
                return;
            }
        }
        string? note;
        var item = rv.item == yay_item ? package_item ("yay", "aur") : rv.item;
        var scripts = yield review_scripts (item, rv.with_yay, rv.cancel, out note);
        if (rv.cancel.is_cancelled ()) return;
        bool yay_packaged = false;
        if (rv.with_yay) yay_packaged = yield yay_in_repos ();
        if (yay_packaged) {
            for (int i = scripts.length - 1; i >= 0; i--) if (scripts[i].name == "yay") scripts.remove_index (i);
            rv.with_yay = false;
        }
        rv.scripts = scripts;
        rv.note = note;
        rv.loading = false;
        if (review == rv) render ();
    }

    private void close_review () {
        if (review == null) return;
        review.cancel.cancel ();
        review = null;
        render ();
    }

    private Gtk.Widget review_page (Review rv) {
        var col = column ();
        col.append (pill ("‹  Back", false, () => close_review ()));
        bool yay_only = rv.item == yay_item;
        var h = hero ();
        h.append (Crimson.kicker ("AUR · community-built, not reviewed", true));
        h.append (display (yay_only ? "Set up yay" : "Read before building %s".printf (rv.item.name)));
        h.append (Crimson.muted (yay_only
            ? "yay builds the AUR's programs. It comes from the AUR itself, so it's built here from its script, like any other."
            : "These scripts run on this computer while %s is built, with your permissions; what they build is then installed for everyone. Look for downloads from places you wouldn't expect, and commands that have nothing to do with building.".printf (rv.item.name)));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        if (!rv.loading && (rv.scripts.length > 0 || (yay_only && rv.note != null))) {
            string what = yay_only ? "Set up yay" : rv.verb == "Updating" ? "Build and update" : "Build and install";
            actions.append (pill (what, true, () => {
                var it = rv.item;
                var verb = rv.verb;
                review = null;
                if (it == yay_item) set_up_yay.begin ();
                else { detail = it; asked (it, verb); }
            }));
        }
        actions.append (pill ("Cancel", false, () => close_review ()));
        h.append (actions);
        if (rv.with_yay) h.append (Crimson.muted ("yay isn't installed: it's built first, from the last script here."));
        if (rv.note != null) h.append (Crimson.muted (rv.note));
        col.append (h);
        if (rv.loading) { col.append (loading ("Fetching the build scripts from the AUR…")); return col; }
        if (rv.scripts.length == 0) {
            if (!yay_only || rv.note == null)
                col.append (empty_card ("dialog-warning-symbolic", "Nothing to read", "The AUR didn't give the build script, so nothing will be built."));
            return col;
        }
        // one tab a script
        var tabs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        for (int i = 0; i < rv.scripts.length; i++) {
            var sc = rv.scripts[i];
            var b = Crimson.pill ("%s · %s".printf (sc.name, sc.why));
            if (i == rv.tab) b.add_css_class ("on");
            int at = i;
            b.clicked.connect (() => { rv.tab = at; render (true); });
            tabs.append (b);
        }
        var tabs_scroll = new Gtk.ScrolledWindow ();
        tabs_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        tabs_scroll.child = tabs;
        col.append (tabs_scroll);
        var cur = rv.scripts[int.min (rv.tab, rv.scripts.length - 1)];
        var view = new Gtk.TextView ();
        view.editable = false;
        view.cursor_visible = false;
        view.monospace = true;
        view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        view.add_css_class ("script");
        view.buffer.text = cur.text;
        var frame = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var k = Crimson.kicker ("PKGBUILD · " + cur.name);
        k.hexpand = true;
        k.xalign = 0;
        top.append (k);
        top.append (pill ("Open on the AUR", false, () => {
            try { AppInfo.launch_default_for_uri (aur_page (cur.name), null); } catch (Error e) { }
        }));
        frame.append (top);
        frame.append (view);
        col.append (frame);
        return col;
    }

    /// yay on its own (the AUR page's "Set up yay…"), after its script was shown.
    private async void set_up_yay () {
        var b = new Busy ();
        b.verb = "Setting up yay";
        busy.insert (key_of (yay_item), b);
        render (true);
        var err = yield yay_setup ((p) => progress_to (b, p), b.cancel);
        busy.remove (key_of (yay_item));
        has_yay = yay_program () != null;
        if (err == null) tell ("yay is set up: programs from the AUR can be built.");
        else if (err != "cancelled") tell ("yay couldn't be set up: " + err);
        render (true);
    }

    // ── what's installed ──

    private GenericArray<Record> records = new GenericArray<Record> ();
    private Item system_item = new Item ();
    private Item aur_item = new Item ();      // the AUR's updates, all together
    private Item yay_item = new Item ();      // yay itself, set up before the first build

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
        foreach (var m in item.methods) if (m.kind == Method.PACMAN || m.kind == Method.ARCH || m.kind == Method.AUR) return m.package;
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
        else if (pac) {
            i.installed_version = pacman_have.lookup (pkg);
            i.installed_where = i.source == Source.AUR ? "the system (built from the AUR)" : "the system (pacman)";
        }
        i.update_available = (fp != null && flatpak_update_ids.contains (fp.id)) || (rec != null && appimage_update_assets.contains (rec.id))
            || (i.source == Source.CRIMSON_BANNER && rec != null && i.version != null && rec.version != i.version)
            || (pac && i.source == Source.ARCH && waiting_in (system, pkg))
            || (pac && i.source == Source.AUR && waiting_in (aur_waiting, pkg));
    }

    private static bool waiting_in (GenericArray<PackageUpdate> list, string name) {
        foreach (var u in list) if (u.name == name) return true;
        return false;
    }

    /// An item for a package Software installed from Arch or the AUR: the one in the lists when it's there.
    private Item package_item (string name, string kind) {
        var list = kind == "aur" ? aur_found : arch;
        foreach (var i in list) if (i.id == name) return i;
        var i = new Item ();
        i.source = kind == "aur" ? Source.AUR : Source.ARCH;
        i.id = name; i.name = name;
        i.summary = kind == "aur" ? "From the AUR" : "From Arch's repositories";
        var m = new Method (kind == "aur" ? Method.AUR : Method.ARCH);
        m.package = name;
        i.methods.add (m);
        return i;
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
            has_yay = yay_program () != null;
            aur_waiting = new GenericArray<PackageUpdate> ();
            if (has_yay) aur_waiting = yield aur_updates ();
            checking = false;
            checked_at = get_real_time ();
        }
        pacman_have = yield pacman_versions ();
        pacman_here_set = new GenericSet<string> (str_hash, str_equal);
        pacman_have.foreach ((k, v) => pacman_here_set.add (k));
        package_records = load_package_records ();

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
        package_records.foreach ((name, kind) => {
            if (!pacman_here_set.contains (name)) return;
            foreach (var i in list) if (pacman_package (i) == name) return;
            var known = package_item (name, kind);
            mark (known);
            list.add (known);
        });
        list.sort ((a, b) => a.update_available != b.update_available ? (a.update_available ? -1 : 1) : a.name.casefold ().collate (b.name.casefold ()));
        installed = list;
        foreach (var i in flatpaks) mark (i);
        foreach (var i in appimages) mark (i);
        foreach (var i in arch) mark (i);
        foreach (var i in aur_found) mark (i);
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
        if (err == null) note_package (item, verb);
        var name = item == system_item ? "the system" : item == aur_item ? "the AUR's packages" : item.name;
        if (err == null) tell ("%s %s: done.".printf (verb, name));
        else if (err != "cancelled") tell ("%s %s didn't work: %s".printf (verb, name, err));
        yield refresh_installed (item == system_item || item == aur_item || item.source == Source.AUR);
        render (true);
    }

    /// Remembers what was installed from Arch or the AUR (so Installed shows it), and forgets what was removed.
    private void note_package (Item item, string verb) {
        if (item.source != Source.ARCH && item.source != Source.AUR) return;
        var pkg = pacman_package (item);
        if (pkg == null || item == aur_item || item == yay_item) return;
        var t = load_package_records ();
        if (verb == "Removing") t.remove (pkg); else t.insert (pkg, item.source == Source.AUR ? "aur" : "arch");
        save_package_records (t);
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
        if (m.kind == Method.ARCH) return yield pacman_install ({ m.package }, (p) => progress_to (b, p), b.cancel);
        if (m.kind == Method.AUR) {
            if (yay_program () == null) {
                b.verb = "Setting up yay";
                var e = yield yay_setup ((p) => progress_to (b, p), b.cancel);
                if (e != null) return "yay couldn't be set up: " + e;
                has_yay = true;
                b.verb = "Building";
                b.pct = -1;
            }
            return yield aur_install ({ m.package }, (p) => progress_to (b, p), b.cancel);
        }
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
        if (item == aur_item) return yield aur_update_all ((p) => progress_to (b, p), b.cancel);
        if (item.source == Source.AUR) { var pk = pacman_package (item); if (pk != null) return yield aur_install ({ pk }, (p) => progress_to (b, p), b.cancel); }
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
        foreach (var i in installed) if (own_update (i)) waiting.add (i);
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
        words.append (Crimson.muted ((programs + system.length + aur_waiting.length > 0
            ? "The system and every program brought up to date in one place. The AUR's packages are built on their own, once you've agreed to it."
            : "Everything is up to date.") + when));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_top = 10;
        if (programs + system.length > 0) actions.append (pill ("Update everything", true, () => update_everything.begin ()));
        actions.append (pill (checking ? "Looking…" : "Check for updates", false, () => check.begin ()));
        words.append (actions);
        row.append (words);
        row.append (lcd ({ "System", "Programs", "AUR" }, { system.length, programs, aur_waiting.length }, { 3, 2, 2 }));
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
        foreach (var i in installed) if (own_update (i)) waiting.add (i);
        col.append (section_head ("Programs", waiting.length, waiting.length > 0 ? "Update all" : null, () => update_all.begin ()));
        if (waiting.length > 0) col.append (card_grid (waiting, true));
        else col.append (empty_card ("emblem-ok-symbolic", "Every program is up to date", "Flatpaks, AppImages and Crimson Banner's own programs."));

        // the AUR's: built from scripts nobody reviews, so never part of "Update everything"
        var ab = busy.lookup (key_of (aur_item));
        col.append (section_head ("From the AUR", aur_waiting.length, aur_waiting.length > 0 && ab == null ? "Build the updates" : null,
                                  () => { if (confirm_aur == null) { confirm_aur = aur_item; render (true); } }));
        if (ab != null) {
            var c = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
            c.append (Crimson.kicker ("Building the AUR's updates… yay asks for the administrator password", true));
            var bar = new Gtk.ProgressBar ();
            Timeout.add (150, () => {
                if (bar.get_root () == null) return GLib.Source.REMOVE;
                if (ab.pct >= 0) bar.fraction = ab.pct / 100.0; else bar.pulse ();
                return GLib.Source.CONTINUE;
            });
            c.append (bar);
            c.append (pill ("Cancel", false, () => ab.cancel.cancel ()));
            col.append (c);
        } else if (aur_waiting.length == 0)
            col.append (empty_card ("emblem-ok-symbolic", has_yay || sample ? "Nothing new on the AUR" : "Nothing from the AUR",
                has_yay || sample ? "Packages built from the AUR, checked with yay." : "Programs built from the AUR (through yay) are checked here."));
        else {
            var list = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
            list.add_css_class ("warn-card");
            var head = Crimson.muted (confirm_aur != null
                ? "These are built from their new build scripts, which nobody has reviewed, and installed. To read a script first, open the package and choose Review and update."
                : "Community-built: each one's new build script hasn't been reviewed by anyone. Open one to read its script, or build them all.");
            head.add_css_class ("caption");
            head.wrap = true;
            head.margin_bottom = 8;
            list.append (head);
            foreach (var u in aur_waiting) {
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                r.margin_top = 4; r.margin_bottom = 4;
                var n = new Gtk.Button.with_label (u.name);
                n.add_css_class ("flat");
                n.halign = Gtk.Align.START;
                var name = u.name;
                n.clicked.connect (() => { detail = package_item (name, "aur"); render (); });
                var spring = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
                spring.hexpand = true;
                r.append (n);
                r.append (spring);
                var v = new Gtk.Label ("%s  →  %s".printf (u.from, u.to));
                v.add_css_class ("caption");
                v.add_css_class ("numeric");
                r.append (v);
                list.append (r);
            }
            if (confirm_aur != null) {
                var row2 = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                row2.margin_top = 10;
                row2.append (pill ("Build and install %d update%s".printf (aur_waiting.length, aur_waiting.length == 1 ? "" : "s"), true,
                    () => { confirm_aur = null; act.begin (aur_item, "Updating"); }));
                row2.append (pill ("Not now", false, () => { confirm_aur = null; render (true); }));
                list.append (row2);
            }
            col.append (list);
        }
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
        var m = new Method (src == Source.FLATPAK ? Method.FLATPAK : src == Source.ARCH ? Method.ARCH : src == Source.AUR ? Method.AUR : Method.APPIMAGE);
        m.package = id;
        if (src == Source.ARCH) { i.repository = "extra"; i.developer = null; }
        if (src == Source.AUR) { i.votes = 412; i.popularity = 3.18; i.developer = "a-volunteer"; }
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
        var closed = sample_item (Source.FLATPAK, "com.example.StudioPro", "Studio Pro", "A sound editor sold by its maker", "AudioVideo");
        closed.license = "LicenseRef-proprietary";
        flatpaks.add (closed);
        appimages.add (sample_item (Source.APPIMAGE, "kdenlive", "Kdenlive", "Video editing", "AudioVideo"));
        arch.add (sample_item (Source.ARCH, "gimp", "gimp", "GNU Image Manipulation Program", "Graphics"));
        arch.add (sample_item (Source.ARCH, "inkscape", "inkscape", "Professional vector graphics editor", "Graphics"));
        arch.add (sample_item (Source.ARCH, "vlc", "vlc", "Multi-platform MPEG, VCD/DVD, and DivX player", "AudioVideo", true));
        arch.add (sample_item (Source.ARCH, "emacs", "emacs", "The extensible, customizable, self-documenting real-time display editor", "Development"));
        var fw = sample_item (Source.ARCH, "example-blobs", "example-blobs", "Firmware for a few wireless cards, as their makers ship it", "System");
        fw.license = "LicenseRef-custom";
        arch.add (fw);
        arch_not_free = 1;
        loaded_arch = true;
        aur_found.add (sample_item (Source.AUR, "freetube", "freetube", "An open source desktop YouTube player built with privacy in mind", "AudioVideo"));
        aur_found.add (sample_item (Source.AUR, "librewolf", "librewolf", "Community-maintained fork of Firefox, focused on privacy, security and freedom", "Network", true, true));
        aur_found.add (sample_item (Source.AUR, "zettlr", "zettlr", "A Markdown editor for the 21st century", "Office"));
        aur_words = "free";
        has_yay = true;
        var w1 = new PackageUpdate (); w1.name = "librewolf"; w1.from = "145.0-1"; w1.to = "145.0.1-1"; aur_waiting.add (w1);
        var w2 = new PackageUpdate (); w2.name = "zettlr"; w2.from = "3.4.3-1"; w2.to = "3.5.0-1"; aur_waiting.add (w2);
        loaded_flatpak = true;
        loaded_appimage = true;
        foreach (var list in new GenericArray<Item>[] { ours, flatpaks, arch, aur_found }) foreach (var i in list) if (i.installed) installed.add (i);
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
        case "arch": place = Place.ARCH; break;
        case "aur": case "aur-detail": case "review": place = Place.AUR; break;
        default: place = Place.EXPLORE; break;
        }
        if (which == "detail") detail = flatpaks[0];
        if (which == "not-free") detail = closed;
        if (which == "aur-detail") detail = aur_found[0];
        if (which == "review") {
            var rv = new Review (aur_found[0], "Installing");
            rv.loading = false;
            var sc = new Script ();
            sc.name = "freetube"; sc.why = "The program";
            sc.text = "# Maintainer: a-volunteer\npkgname=freetube\npkgver=0.23.5\npkgrel=1\npkgdesc='An open source desktop YouTube player built with privacy in mind'\narch=('x86_64')\nurl='https://freetubeapp.io'\nlicense=('AGPL-3.0-or-later')\ndepends=('electron' 'gtk3' 'nss')\nmakedepends=('yarn' 'nodejs' 'git')\nsource=(\"$pkgname-$pkgver.tar.gz::https://github.com/FreeTubeApp/FreeTube/archive/v$pkgver-beta.tar.gz\")\nsha256sums=('0f3a…')\n\nbuild() {\n  cd FreeTube-$pkgver-beta\n  yarn install --frozen-lockfile\n  yarn run build\n}\n\npackage() {\n  cd FreeTube-$pkgver-beta\n  install -Dm644 build/freetube.desktop \"$pkgdir/usr/share/applications/freetube.desktop\"\n}\n";
            rv.scripts.add (sc);
            var dep = new Script ();
            dep.name = "electron-bin"; dep.why = "Needed by freetube"; dep.text = "pkgname=electron-bin\n";
            rv.scripts.add (dep);
            review = rv;
        }
        if (which == "search") { search.text = "in"; return; }
        render ();
    }
}

}
