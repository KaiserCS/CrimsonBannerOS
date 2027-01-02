// SPDX-License-Identifier: GPL-3.0-or-later
// Software's window: a sidebar (Explore, Crimson Banner, Installed, Updates, the categories, and "Free software only"),
// a top bar (the way back, what Software is doing, and the search), and the page. Programs, not sources: the same
// program from our catalogue, Arch, Flathub, AppImageHub or the AUR is one card, and its page has Install beside its
// name with a menu of where to get it from (Arch suggested after our own). Packages that aren't programs (libraries,
// fonts, tools) have pages too, reached from what a program needs and from the search. When the window is narrow the
// sidebar keeps only its icons, with one for a page of the categories, and a program's buttons go under its name.
namespace Software {

public enum Place { EXPLORE, CRIMSON, CATEGORIES, INSTALLED, UPDATES, SEARCH }

private const int PLACES = 5;      // the sidebar's: all but Search

/// Well-known free programs, first in Explore's rows when a source has them (AppStream ids).
private const string[] PICKS = {
    "org.libreoffice.libreoffice", "org.mozilla.firefox", "org.gimp.gimp", "org.inkscape.inkscape", "org.kde.krita",
    "org.videolan.vlc", "org.blender.blender", "org.audacityteam.audacity", "com.obsproject.studio", "org.kde.kdenlive",
    "org.mozilla.thunderbird", "org.freecad.freecad", "org.qgis.qgis", "org.octave.octave", "org.kde.kstars", "org.gnu.emacs",
    "org.kde.kate", "org.gnome.texteditor", "im.riot.riot", "org.kde.okular"
};

/// freedesktop.org's main categories, as people say them, and their pictures.
private const string[] CAT_KEYS = { "Office", "Graphics", "AudioVideo", "Network", "Development", "Game", "Education", "Science", "Utility", "System" };
private const string[] CAT_LABELS = { "Office", "Graphics", "Sound & video", "Internet & chat", "Development", "Games", "Learning", "Science", "Utilities", "System" };
private const string[] CAT_ICONS = { "x-office-document-symbolic", "applications-graphics-symbolic", "applications-multimedia-symbolic",
    "web-browser-symbolic", "utilities-terminal-symbolic", "applications-games-symbolic", "accessories-dictionary-symbolic",
    "applications-science-symbolic", "applications-utilities-symbolic", "applications-system-symbolic" };

/// pacman's stages, as the Updates detail names them.
private const string[] STAGES = { "Getting the lists", "Downloading", "Checking signatures", "Installing", "Finishing up" };

private const int PAGE = 60;
private const int NARROW = 900;

private bool css_added;

public void add_css () {
    if (css_added) return;
    css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .sw-side { padding: 20px 14px 16px 14px; }
        .sw-side.narrow { padding: 20px 8px 16px 8px; }
        .sw-side button.nav { padding: 8px 10px; }
        .sw-side button.cat { padding: 4px 10px; font-size: 13px; }
        .feature { padding: 0; }
        .feature-name { font-size: 28px; font-weight: bold; }
        .lead { font-size: 14px; }
        .sw-card { padding: 4px 14px 4px 4px; }
        button.open-key { background: none; border: none; box-shadow: none; border-radius: 10px; padding: 8px 10px; }
        button.open-key:hover { background-color: @hover; }
        button.card { background-color: @panel; border: 1px solid @panel_border; border-radius: 12px; padding: 14px; min-height: 60px; }
        button.card:hover { background-color: @hover; }
        button.app-tile { padding: 14px 6px 11px 6px; }
        button.more { color: @accent_text; font-size: 12.5px; font-weight: 600; padding: 4px 8px; }
        menubutton.pill > button { border-radius: 999px; padding: 6px 14px; font-size: 12px; font-weight: bold; }
        menubutton.round > button { border-radius: 999px; padding: 6px; min-width: 20px; min-height: 20px; }
        button.row { background: none; border: none; border-bottom: 1px solid alpha(@rule, 0.6); border-radius: 0; padding: 10px 14px; }
        button.row:hover { background-color: @hover; }
        button.src { background: none; border: none; box-shadow: none; border-radius: 8px; padding: 9px 10px; }
        button.src:hover { background-color: @hover; }
        button.chip { background-color: @panel; border: 1px solid @panel_border; border-radius: 8px; padding: 5px 11px; }
        button.chip:hover { background-color: @hover; }
        .app-icon { border-radius: 12px; }
        .letter-icon { background-image: linear-gradient(160deg, #3A3A42, #1E1E24); color: #FFFFFF; font-weight: 600; border-radius: 12px; }
        .letter-small { font-size: 25px; }
        .letter-big { font-size: 46px; }
        .disc { background-color: @accent_soft; border-radius: 999px; color: @accent_text; }
        .card-name { font-size: 14.5px; font-weight: 600; }
        .card-summary { font-size: 12px; }
        .from { font-size: 11px; }
        .from.warn { color: @warning; }
        .mark { font-size: 10px; font-weight: bold; letter-spacing: 0.5px; }
        .mark.installed { color: @muted; }
        .dot.busy { color: @warning; }
        .dot.updates { color: @accent_text; }
        .shot { border-radius: 12px; background-color: @panel; border: 1px solid @panel_border; }
        .fact-key { font-size: 10px; }
        .fact { font-size: 14px; font-weight: 600; }
        .facts { padding: 12px 4px; }
        expander > title { padding: 6px 2px; }
        .pkg-name { font-family: monospace; font-weight: 600; }
        .script { font-family: monospace; font-size: 12px; padding: 14px; background-color: @panel; }
        .log { font-family: monospace; font-size: 11.5px; padding: 10px 12px; background-color: alpha(black, 0.3); border-radius: 8px; color: alpha(@theme_fg_color, 0.75); }
        .stage { font-size: 10.5px; font-weight: bold; letter-spacing: 0.4px; border-radius: 999px; padding: 2px 10px; border: 1px solid alpha(@theme_fg_color, 0.15); }
        .stage.now { background-color: @accent_soft; border-color: alpha(@accent, 0.55); }
        .stage.next { color: alpha(@theme_fg_color, 0.5); }
        .warn-card { border-left: 3px solid @warning; }

        /* Software on the deck (DESIGN.md, "Deck"): the shared sheet has the pills, trays, panels and fields; here are the
           cards and chips, raised keys that press in, what Software is doing, sunk, and the letter icons, glossy tiles. */
        window.sw-window button.card, window.sw-window button.chip { border: none; color: @fg;
            background-color: mix(@backdrop_top, @fg, 0.035);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.09), rgba(255, 255, 255, 0.0) 45%, rgba(0, 0, 0, 0.06));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.25), 0 6px 14px rgba(0, 0, 0, 0.18); }
        window.sw-window button.card:hover, window.sw-window button.chip:hover { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.05) 55%, rgba(0, 0, 0, 0.04)); }
        window.sw-window button.card:active, window.sw-window button.chip:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38); transform: translateY(1px); }
        window.sw-window .status { border: none; background-color: alpha(@fg, 0.035);
            box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        window.sw-window .letter-icon { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.0) 50%), linear-gradient(160deg, #4A4A54, #1E1E24);
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 0 0 1px rgba(0, 0, 0, 0.45), 0 2px 4px rgba(0, 0, 0, 0.35); text-shadow: 0 1px 2px rgba(0, 0, 0, 0.6); }
        window.sw-window .shot { border: none; box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.35), 0 3px 8px rgba(0, 0, 0, 0.30); }
        window.high-contrast.sw-window button.card, window.high-contrast.sw-window button.chip, window.high-contrast.sw-window .status {
            background-image: none; box-shadow: none; text-shadow: none; transform: none; border: 1px solid white; }
        window.high-contrast.sw-window .sw-side button.nav.on { border: 2px solid #FFD700; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

public string source_name (Source s) {
    switch (s) {
    case Source.CRIMSON_BANNER: return "Crimson Banner";
    case Source.FLATPAK: return "Flatpak";
    case Source.ARCH: return "Arch";
    case Source.AUR: return "the AUR";
    default: return "AppImage";
    }
}

/// What getting it from a source means, in a line.
private string source_why (Item i) {
    switch (i.source) {
    case Source.CRIMSON_BANNER: return "Made by the project and signed with its key. Updates with the system.";
    case Source.ARCH: return "Signed by Arch's packagers. Updates with the rest of the system.";
    case Source.FLATPAK: return "Sandboxed, for your account only. Updates on its own.";
    case Source.APPIMAGE: return "One file in ~/Applications, from the project's own release, checked before it's kept.";
    default: return "Community-built, not reviewed. Built here from its script with yay, which you read first.";
    }
}

/// The same for the facts on a program's page: who vouches for it, and how it's kept up to date.
private string source_trust (Source s) {
    switch (s) {
    case Source.CRIMSON_BANNER: return "Signed by the project";
    case Source.ARCH: return "Signed by its packagers";
    case Source.FLATPAK: return "Sandboxed";
    case Source.APPIMAGE: return "Checked before it's kept";
    default: return "Community-built";
    }
}

private string source_updates (Source s) {
    switch (s) {
    case Source.CRIMSON_BANNER: case Source.ARCH: return "Updates with the system";
    case Source.AUR: return "Updates when you've agreed";
    default: return "Updates on its own";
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
    // each source's offerings, as read
    private GenericArray<Item> ours = new GenericArray<Item> ();
    private GenericArray<Item> flatpaks = new GenericArray<Item> ();
    private GenericArray<Item> appimages = new GenericArray<Item> ();
    private GenericArray<Item> arch = new GenericArray<Item> ();            // Arch's desktop programs
    private GenericArray<Item> arch_packages = new GenericArray<Item> ();   // and the rest of its packages
    private GenericArray<Item> aur_found = new GenericArray<Item> ();       // the AUR's answer to the last search
    private GenericArray<Item> installed = new GenericArray<Item> ();
    // as programs: one each, however many sources offer it; and the packages that aren't programs
    private GenericArray<Program> programs = new GenericArray<Program> ();
    private GenericArray<Item> packages = new GenericArray<Item> ();

    private int arch_not_free;
    private bool loaded_arch;
    private bool loading_arch;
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
    private bool loading_flatpak;
    private bool loading_appimage;
    private bool free_only = load_free_only ();   // the sidebar's switch: hide what isn't free
    private Program? detail;                  // a program's page
    private Item? package_page_of;            // a package's page
    private HashTable<string, int> chosen = new HashTable<string, int> (str_hash, str_equal);   // program → its chosen source
    private string? category;
    private int installed_filter = -1;        // Installed's source filter (a Source), or all
    private GenericSet<string> open_lists = new GenericSet<string> (str_hash, str_equal);       // Updates' lists shown
    private int shown = PAGE;
    private bool sample;
    private bool narrow;
    private int content_width;
    private string data_dir;

    private string rendered_query = "";
    private Gtk.Button? first_result;
    private Gtk.Button? restore_result;
    private string? restore_key;
    private Gtk.Button? cancel_review;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Button back_key;
    private Gtk.Label back_label = new Gtk.Label ("");
    private Gtk.Box status;
    private Gtk.Label status_dot = new Gtk.Label ("●");
    private Gtk.Label status_text = new Gtk.Label ("");
    private Gtk.ScrolledWindow page = new Gtk.ScrolledWindow ();
    private Gtk.Box side;
    private Gtk.Widget brand;
    private Gtk.Widget side_foot;
    private Gtk.Button[] nav = new Gtk.Button[PLACES];
    private Gtk.Label[] nav_labels = new Gtk.Label[PLACES];
    private Gtk.Label updates_badge;
    private Gtk.Widget cats;                  // the sidebar's categories, while there's room for their names
    private Gtk.Button[] cat_keys = {};

    // what's on this computer
    private GenericArray<FlatpakInstalled> flatpak_rows = new GenericArray<FlatpakInstalled> ();
    private GenericSet<string> flatpak_update_ids = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, Asset> appimage_update_assets = new HashTable<string, Asset> (str_hash, str_equal);
    private GenericSet<string> pacman_here_set = new GenericSet<string> (str_hash, str_equal);
    private HashTable<string, string> pacman_have = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> package_records = new HashTable<string, string> (str_hash, str_equal);
    private GenericArray<Crimson.Core.PackageUpdate> aur_waiting = new GenericArray<Crimson.Core.PackageUpdate> ();
    private HashTable<string, GenericArray<string>> entries = new HashTable<string, GenericArray<string>> (str_hash, str_equal);   // package → its Start menu entries
    private HashTable<string, AppInfo> launchers = new HashTable<string, AppInfo> (str_hash, str_equal);   // the entries Start shows, by id
    private bool has_yay;
    private GenericArray<Crimson.Core.PackageUpdate> system = new GenericArray<Crimson.Core.PackageUpdate> ();
    private Crimson.Core.UpdateDiscovery discovery = new Crimson.Core.UpdateDiscovery ();
    private Crimson.Core.UpdateState? system_state;      // how the last check went, null before the first
    private DateTime? system_verified;       // the last successful check
    private bool checking;
    private int64 checked_at;
    // what's being done: progress (-1 while it can't say), where pacman is, its last lines, and a way to stop it
    private HashTable<string, Busy> busy = new HashTable<string, Busy> (str_hash, str_equal);

    private class Busy {
        public int pct = -1;
        public Cancellable cancel = new Cancellable ();
        public string verb = "";
        public int stage = -1;
        public string step = "";
        public GenericArray<string> log = new GenericArray<string> ();
    }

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
        add_css_class ("sw-window");
        add_css_class ("deck-look");
        Crimson.glass_window (this);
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
        var places = sidebar ();
        Crimson.on_glass (places);
        root.append (places);
        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        var top = top_bar ();
        Crimson.on_glass (top);
        main.append (top);
        // no scrollbar, and no say in how narrow the window goes: a page made for more columns is drawn again for fewer
        page.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        page.min_content_width = 340;
        page.vexpand = true;
        main.append (Crimson.deck_sheet (page, "under-bar beside"));
        root.append (main);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if ((m & Gdk.ModifierType.CONTROL_MASK) != 0 && (k == Gdk.Key.f || k == Gdk.Key.F)) {
                search.grab_focus ();
                search.select_region (0, -1);
                return true;
            }
            var current = get_focus ();
            if (k == Gdk.Key.Down && current != null && current.is_ancestor (search)) {
                focus_results ();
                return true;
            }
            if (k == Gdk.Key.F6) {
                if (current != null && current.is_ancestor (page))
                    return place_key ().grab_focus ();
                focus_results ();
                return true;
            }
            if (k == Gdk.Key.Escape && review != null) { close_review (); return true; }
            if (k == Gdk.Key.Escape && (detail != null || package_page_of != null)) { back (); return true; }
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

    /// A narrow window keeps the sidebar's icons only, and puts a program's sources under its description.
    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        bool n = width < NARROW;
        int cols = columns_for (250);
        content_width = width - (n ? 64 : 220) - 8;      // the glass past the sheet
        if (n != narrow) {
            narrow = n;
            Idle.add (() => { fit_width (); return GLib.Source.REMOVE; });
        } else if (columns_for (250) != cols) Idle.add (() => { render (true); return GLib.Source.REMOVE; });
    }

    private void fit_width () {
        side.width_request = narrow ? 64 : 220;
        search.width_request = narrow ? 200 : 340;
        if (narrow) side.add_css_class ("narrow"); else side.remove_css_class ("narrow");
        brand.visible = !narrow;
        side_foot.visible = !narrow;
        foreach (var l in nav_labels) l.visible = !narrow;
        cats.visible = !narrow;
        nav[Place.CATEGORIES].visible = narrow;
        updates_badge.visible = !narrow && updates_badge.label != "0";
        render (true);
    }

    // ── the frame ──

    private Gtk.Widget sidebar () {
        side = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        side.add_css_class ("sw-side");
        side.width_request = 220;
        side.hexpand = false;          // set, so the labels' own hexpand doesn't spread up to it
        var name = new Gtk.Label ("Software");
        name.add_css_class ("h1");
        name.xalign = 0;
        name.margin_start = 10;
        name.margin_bottom = 14;
        brand = name;
        side.append (brand);
        // the places scroll when the window is short: the categories are a long list
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        string[] labels = { "Explore", "Crimson Banner", "Categories", "Installed", "Updates" };
        string[] icons = { "view-grid-symbolic", "security-high-symbolic", "view-list-bullet-symbolic", "view-list-symbolic", "software-update-available-symbolic" };
        for (int i = 0; i < PLACES; i++) {
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            b.tooltip_text = labels[i];
            b.update_property (Gtk.AccessibleProperty.LABEL, labels[i], -1);
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name (icons[i]));
            var t = new Gtk.Label (labels[i]);
            t.xalign = 0;
            t.hexpand = true;
            nav_labels[i] = t;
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
            list.append (b);
        }
        nav[Place.CATEGORIES].visible = false;
        var c = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var ck = Crimson.kicker ("Categories");
        ck.xalign = 0;
        ck.margin_start = 10; ck.margin_top = 16; ck.margin_bottom = 4;
        c.append (ck);
        for (int i = 0; i < CAT_KEYS.length; i++) {
            var b = Crimson.nav (CAT_LABELS[i]);
            b.add_css_class ("cat");
            var key = CAT_KEYS[i];
            b.clicked.connect (() => go (Place.CATEGORIES, key));
            cat_keys += b;
            c.append (b);
        }
        cats = c;
        list.append (cats);
        var sc = new Gtk.ScrolledWindow ();
        sc.hscrollbar_policy = Gtk.PolicyType.NEVER;
        sc.vexpand = true;
        sc.child = list;
        side.append (sc);
        // free software comes first everywhere; this hides the rest, for those who want only free software
        var f = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        f.margin_start = 10;
        f.margin_top = 8;
        var label = new Gtk.Label ("Free software only");
        label.hexpand = true;
        label.xalign = 0;
        f.append (label);
        var only = new Gtk.Switch ();
        only.update_property (Gtk.AccessibleProperty.LABEL, "Free software only", -1);
        only.active = free_only;
        only.valign = Gtk.Align.CENTER;
        only.tooltip_text = "Hide programs whose licence isn't free, or doesn't say";
        only.notify["active"].connect (() => { free_only = only.active; save_free_only (free_only); shown = PAGE; render (); });
        f.append (only);
        side_foot = f;
        side.append (side_foot);
        return side;
    }

    private Gtk.Widget top_bar () {
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        top.margin_start = 12; top.margin_end = 16; top.margin_top = 12; top.margin_bottom = 12;
        back_key = new Gtk.Button ();
        back_key.add_css_class ("pill");
        back_label.ellipsize = Pango.EllipsizeMode.END;
        back_label.max_width_chars = 24;
        back_key.child = back_label;
        back_key.valign = Gtk.Align.CENTER;
        back_key.visible = false;
        back_key.clicked.connect (back);
        top.append (back_key);
        status = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        status.add_css_class ("status");
        status.valign = Gtk.Align.CENTER;
        status_dot.add_css_class ("dot");
        status_text.ellipsize = Pango.EllipsizeMode.END;
        status.append (status_dot);
        status.append (status_text);
        top.append (status);
        var spring = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        spring.hexpand = true;
        top.append (spring);
        search.placeholder_text = "Search programs";
        search.add_css_class ("pill-field");
        search.width_request = 340;
        search.valign = Gtk.Align.CENTER;
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search programs", -1);
        search.search_changed.connect (on_search);
        search.activate.connect (focus_results);
        top.append (search);
        return top;
    }

    // ── loading ──

    private async void load () {
        string? note;
        ours = yield load_catalog (true, Path.build_filename (data_dir, "crimson-banner.gpg"), Path.build_filename (data_dir, "catalog.json"), out note);
        ours_note = note;
        regroup ();
        render ();
        yield load_flatpak ();
        yield load_arch ();
        yield load_appimages (false);
        yield refresh_installed (true);
        render ();
    }

    /// The programs and packages again, after a source's list changed.
    private void regroup () {
        var pk = new GenericArray<Item> ();
        foreach (var p in arch_packages) pk.add (p);
        programs = group_programs ({ ours, arch, flatpaks, appimages, aur_found }, pk);
        packages = pk;
    }

    private async void load_flatpak () {
        if (loading_flatpak) return;
        loading_flatpak = true;
        render (true);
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
        regroup ();
        render (true);
    }

    /// Arch's packages, from this computer's package lists, and its desktop programs among them (Arch's AppStream
    /// data: archlinux-appstream-data). Our own repositories' are left to the Crimson Banner page.
    private async void load_arch () {
        if (loading_arch || loaded_arch || sample || !pacman_here ()) return;
        loading_arch = true;
        render (true);
        GenericArray<Item>? progs = null;
        GenericArray<Item> rest = new GenericArray<Item> ();
        new Thread<void*> ("arch", () => {
            var all = new GenericArray<Item> ();
            foreach (var i in arch_catalogue ()) if (i.repository == null || !i.repository.has_prefix ("crimson-banner")) all.add (i);
            progs = arch_programs (all, arch_appstream (), rest);
            Idle.add (load_arch.callback);
            return null;
        });
        yield;
        arch = progs ?? new GenericArray<Item> ();
        arch_packages = rest;
        int not_free = 0;
        foreach (var i in arch) if (i.licence != Verdict.FREE) not_free++;
        arch_not_free = not_free;
        loading_arch = false;
        loaded_arch = true;
        foreach (var i in arch) mark (i);
        foreach (var i in arch_packages) mark (i);
        regroup ();
        render (true);
    }

    private async void load_appimages (bool fetch_now) {
        if (loading_appimage) return;
        loading_appimage = true;
        render (true);
        string? note;
        appimages = yield load_appimagehub (fetch_now, out note);
        appimage_note = note;
        loading_appimage = false;
        foreach (var i in appimages) mark (i);
        regroup ();
        render (true);
    }

    /// Every list fetched again: our catalogue, AppImageHub's, Flathub's.
    private async void refresh_lists () {
        string? note;
        ours = yield load_catalog (true, Path.build_filename (data_dir, "crimson-banner.gpg"), Path.build_filename (data_dir, "catalog.json"), out note);
        ours_note = note;
        regroup ();
        yield load_appimages (true);
        if (flatpak_here ()) yield prepare_flathub ();
        yield refresh_installed (true);
        render (true);
    }

    /// Whether a program is shown: everything, free software first, unless the sidebar's switch hides what isn't free.
    private bool shows (Program p) { return !free_only || p.licence == Verdict.FREE; }

    /// Asks the AUR, once the typing has paused; only the newest question's answer is shown.
    private void ask_aur_soon (string words) {
        if (aur_timer != 0) { GLib.Source.remove (aur_timer); aur_timer = 0; }
        if (sample || words.length < 2 || !pacman_here ()) return;
        aur_timer = Timeout.add (450, () => { aur_timer = 0; ask_aur.begin (words); return GLib.Source.REMOVE; });
    }

    private async void ask_aur (string words) {
        if (aur_cancel != null) aur_cancel.cancel ();
        var cancel = new Cancellable ();
        aur_cancel = cancel;
        aur_asking = true;
        aur_note = null;
        set_status (update_count ());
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
        regroup ();
        if (place == Place.SEARCH && detail == null && package_page_of == null) render (true); else set_status (update_count ());
    }

    // ── navigation ──

    private void go (Place p, string? cat = null) {
        place = p;
        detail = null;
        package_page_of = null;
        if (review != null) review.cancel.cancel ();
        review = null;
        category = cat;
        shown = PAGE;
        if (search.text.length > 0) { search.text = ""; place = p; }
        render ();
    }

    private void focus_results () {
        // Enter can arrive before SearchEntry's delayed search-changed signal.
        on_search ();
        if (cancel_review != null) cancel_review.grab_focus ();
        else if (back_key.visible && get_focus () != back_key) back_key.grab_focus ();
        else if (first_result != null) first_result.grab_focus ();
        else page.child.child_focus (Gtk.DirectionType.TAB_FORWARD);
    }

    private void back () {
        string? target = package_page_of != null ? key_of (package_page_of) : detail != null ? detail.key : null;
        if (package_page_of != null) package_page_of = null; else detail = null;
        render (true, target);
        if (restore_result == null) focus_results ();
    }

    /// Where the back key goes: the program a package was opened from, else the place.
    private string back_to () {
        if (package_page_of != null && detail != null) return detail.name;
        if (place == Place.SEARCH) return "Search";
        if (place == Place.CATEGORIES && category != null) return category_label (category);
        return nav_labels[(int) place].label;
    }

    /// The sidebar's key for where the window is.
    private Gtk.Button place_key () {
        var p = place == Place.SEARCH ? before_search : place;
        if (p == Place.CATEGORIES && !narrow)
            for (int i = 0; i < CAT_KEYS.length; i++) if (category == null || CAT_KEYS[i] == category) return cat_keys[i];
        return nav[(int) p];
    }

    private static string category_label (string key) {
        for (int i = 0; i < CAT_KEYS.length; i++) if (CAT_KEYS[i] == key) return CAT_LABELS[i];
        return key;
    }

    private void open_program (Program p) { detail = p; package_page_of = null; render (); focus_results (); }

    private void open_package (Item i) { package_page_of = i; render (); focus_results (); }

    private void on_search () {
        var q = search.text.strip ();
        if (rendered_query == q) return;
        rendered_query = q;
        if (q.length > 0 && place != Place.SEARCH) { before_search = place; place = Place.SEARCH; }
        else if (q.length == 0 && place == Place.SEARCH) place = before_search;
        detail = null;
        package_page_of = null;
        if (review != null) review.cancel.cancel ();
        review = null;
        shown = PAGE;
        render ();
        if (q.length > 0) ask_aur_soon (q);
    }

    /// Programs with an update of their own (Arch's packages update with the system, the AUR's on their own).
    private static bool own_update (Item i) { return i.update_available && i.source != Source.ARCH && i.source != Source.AUR; }

    private int update_count () {
        int n = 0;
        foreach (var i in installed) if (own_update (i)) n++;
        return n;
    }

    /// What a screen reader calls a button when the words on it aren't enough. A button made with a label is named by
    /// that label first, so that has to go before the name counts.
    private static void say_name (Gtk.Widget button, string name) {
        button.reset_relation (Gtk.AccessibleRelation.LABELLED_BY);
        button.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
    }

    private void register_result (Gtk.Button button, string key, string name, string description) {
        say_name (button, name);
        button.update_property (Gtk.AccessibleProperty.DESCRIPTION, description, -1);
        button.set_data<string> ("result-key", key);
        if (first_result == null) first_result = button;
        if (key == restore_key) restore_result = button;
    }

    private void render (bool keep_scroll = false, string? target = null) {
        var current = get_focus ();
        bool cancelling = cancel_review != null && current == cancel_review;
        restore_key = target ?? (current != null ? current.get_data<string> ("result-key") : null);
        first_result = restore_result = cancel_review = null;
        double at = page.vadjustment.value;
        int updates = update_count ();
        for (int i = 0; i < PLACES; i++) {
            bool on = (Place) i == place || (place == Place.SEARCH && (Place) i == before_search);
            nav[i].update_state (Gtk.AccessibleState.PRESSED,
                on ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
            if (on) nav[i].add_css_class ("on"); else nav[i].remove_css_class ("on");
        }
        for (int i = 0; i < cat_keys.length; i++) {
            bool on = CAT_KEYS[i] == category && (place == Place.CATEGORIES || (place == Place.SEARCH && before_search == Place.CATEGORIES));
            cat_keys[i].update_state (Gtk.AccessibleState.PRESSED,
                on ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
            if (on) cat_keys[i].add_css_class ("on"); else cat_keys[i].remove_css_class ("on");
        }
        back_key.visible = review == null && (detail != null || package_page_of != null);
        if (back_key.visible) {
            back_label.label = "‹  " + back_to ();
            back_key.update_property (Gtk.AccessibleProperty.LABEL, "Back to " + back_to (), -1);
        }
        int waiting = updates + system.length + aur_waiting.length;
        updates_badge.label = waiting.to_string ();
        updates_badge.visible = waiting > 0 && !narrow;
        nav[Place.UPDATES].tooltip_text = waiting > 0 ? "Updates: %d waiting".printf (waiting) : "Updates";
        set_status (updates);
        Gtk.Widget content;
        if (review != null) content = review_page (review);
        else if (package_page_of != null) content = package_page (package_page_of);
        else if (detail != null) content = program_page (detail);
        else switch (place) {
            case Place.CRIMSON: content = crimson_page (); break;
            case Place.CATEGORIES: content = categories_page (); break;
            case Place.INSTALLED: content = installed_page (); break;
            case Place.UPDATES: content = updates_page (); break;
            case Place.SEARCH: content = search_page (); break;
            default: content = explore_page (); break;
        }
        // a short page's spare height goes below it, never between its parts
        if (content is Gtk.Box) {
            var spare = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            spare.vexpand = true;
            ((Gtk.Box) content).append (spare);
        }
        page.child = content;
        if (restore_result != null) restore_result.grab_focus ();
        else if (cancelling && cancel_review != null) cancel_review.grab_focus ();
        if (keep_scroll) Idle.add (() => { page.vadjustment.value = at; return GLib.Source.REMOVE; });
        else page.vadjustment.value = 0;
    }

    private void set_status (int updates) {
        string text, kind;
        if (busy.size () > 0) {
            Busy? first = null;
            busy.foreach ((k, b) => { if (first == null) first = b; });
            text = busy.size () > 1 ? "%u things in hand…".printf (busy.size ())
                 : first.step.length > 0 ? first.verb + " · " + first.step
                 : first.verb + (first.pct >= 0 ? " · %d%%".printf (first.pct) : "…");
            kind = "busy";
        }
        else if (checking) { text = "Looking for updates…"; kind = "busy"; }
        else if (loading_flatpak) { text = "Reading Flathub…"; kind = "busy"; }
        else if (loading_arch) { text = "Reading Arch's package lists…"; kind = "busy"; }
        else if (loading_appimage) { text = "Reading AppImageHub…"; kind = "busy"; }
        else if (aur_asking) { text = "Asking the AUR…"; kind = "busy"; }
        else if (updates + system.length + aur_waiting.length > 0) { int u = updates + system.length + aur_waiting.length; text = "%d update%s waiting".printf (u, u == 1 ? "" : "s"); kind = "updates"; }
        else { text = ""; kind = "ready"; }
        // only while there's something to say: the sidebar already counts the updates, when it has room to
        status.visible = kind == "busy" || (kind == "updates" && narrow && !back_key.visible && place != Place.UPDATES);
        if (text.char_count () > 52) text = text.substring (0, text.index_of_nth_char (51)) + "…";
        status_text.label = text.up ();
        foreach (var k in new string[] { "busy", "updates", "ready" }) status_dot.remove_css_class (k);
        status_dot.add_css_class (kind);
    }

    // ── building blocks ──

    private Gtk.Box column () {
        var c = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        int m = narrow ? 16 : 28;
        c.margin_start = m; c.margin_end = m; c.margin_top = narrow ? 16 : 24; c.margin_bottom = 32;
        return c;
    }

    /// A page's own title: a kicker when it says something the title doesn't, the title, and a line under it.
    private Gtk.Widget page_title (string? kicker, string text, string? sub) {
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        t.margin_start = 4;
        if (kicker != null) t.append (Crimson.kicker (kicker, true));
        t.append (display (text));
        if (sub != null) t.append (Crimson.muted (sub));
        return t;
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
        var k = new Gtk.Label (title);
        k.add_css_class ("h2");
        k.xalign = 0;
        row.append (k);
        if (count >= 0) row.append (Crimson.badge (count.to_string ()));
        var spring = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        spring.hexpand = true;
        row.append (spring);
        if (action != null && act != null) {
            var b = new Gtk.Button.with_label (action + "  ›");
            b.add_css_class ("flat");
            b.add_css_class ("more");
            say_name (b, action + ": " + title);
            Act go_there = (owned) act;
            b.clicked.connect (() => go_there ());
            row.append (b);
        }
        return row;
    }

    private Gtk.Widget disc (string icon, int size) {
        var d = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        d.add_css_class ("disc");
        d.set_size_request (size, size);
        d.valign = Gtk.Align.CENTER;
        d.vexpand = false;      // the picture fills the disc; the card around it doesn't grow with it
        var img = new Gtk.Image.from_icon_name (icon);
        img.pixel_size = size / 2;
        img.vexpand = true;
        img.valign = Gtk.Align.CENTER;
        d.append (img);
        return d;
    }

    /// A program's picture: its own when there's one on this computer, or fetched; its first letter till then.
    private Gtk.Widget icon_for (Item item, int size) {
        var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        frame.set_size_request (size, size);
        frame.overflow = Gtk.Overflow.HIDDEN;
        frame.valign = Gtk.Align.CENTER;
        frame.add_css_class ("app-icon");
        frame.vexpand = false;          // set, so the letter's own vexpand doesn't spread up through the page
        if (show_icon (frame, item.icon_path, size)) return frame;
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
                if (show_icon (frame, path, size)) frame.remove_css_class ("letter-icon"); else frame.append (letter);
            });
        return frame;
    }

    /// An icon from a file, at exactly <size>; false when there's none that can be shown. An Image, since a Gtk.Picture asks for its file's own size and takes the room a card
    /// has to spare, so icons side by side came out in different sizes and places.
    private static bool show_icon (Gtk.Box frame, string? path, int size) {
        var picture = load_picture (path);
        if (picture == null) return false;
        var pic = new Gtk.Image.from_paintable (picture);
        pic.pixel_size = size;
        frame.append (pic);
        return true;
    }

    private static Gdk.Texture? load_picture (string? path) {
        if (path == null || path.has_suffix (".svg") || !FileUtils.test (path, FileTest.EXISTS)) return null;
        try { return Gdk.Texture.from_filename (path); } catch (Error e) { return null; }
    }

    private static bool has_picture (Program p) {
        foreach (var o in p.offers) if (o.icon_path != null || o.icon_url != null) return true;
        return false;
    }

    /// What a card has to warn of: a program that isn't free, or that comes only from the AUR. Null for the rest, whose
    /// source is on their page.
    private string? warning_of (Program p) {
        var o = p.installed_offer ?? p.suggested;
        string s = o.source == Source.AUR ? "Community-built" : "";
        if (p.licence != Verdict.FREE) s += (s.length > 0 ? " · " : "") + (p.licence == Verdict.NOT_FREE ? "Not free software" : "Licence not stated");
        return s.length > 0 ? s : null;
    }

    private static Gtk.Widget here_mark () {
        var m = new Gtk.Label ("✓ Installed");
        m.add_css_class ("caption");
        m.valign = Gtk.Align.CENTER;
        return m;
    }

    /// The one thing to do with a program from its card: update it, or install it. A program with something to read
    /// first (not free, or built from the AUR) is only opened from there. Null when the page has nothing to add.
    private Gtk.Widget? card_action (Program p) {
        var it = chosen_offer (p);
        var b_now = busy.lookup (key_of (it));
        Gtk.Widget w;
        if (b_now != null) { w = Crimson.muted (b_now.verb + "…"); w.add_css_class ("caption"); }
        else if (it.installed) {
            if (!own_update (it)) return here_mark ();
            w = pill ("Update", false, () => asked (it, "Updating"));
            say_name (w, "Update " + p.name);
        } else {
            if (warning_of (p) != null || it.source == Source.AUR || method_for (it) == null) return null;
            w = pill ("Install", false, () => asked (it, "Installing"));
            say_name (w, "Install " + p.name);
        }
        w.valign = Gtk.Align.CENTER;
        return w;
    }

    /// How this computer would install it, if it can.
    private Method? method_for (Item item) {
        if (sample) return item.methods.length > 0 ? item.methods[0] : null;
        return usable (item, (p) => Environment.find_program_in_path (p));
    }

    /// The part of a card or row that opens a page: the picture, the name and what's under it.
    private Gtk.Button open_key (Gtk.Widget picture, string name, Gtk.Widget?[] under) {
        var b = new Gtk.Button ();
        b.add_css_class ("open-key");
        b.hexpand = true;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.append (picture);
        var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        text.valign = Gtk.Align.CENTER;
        text.hexpand = true;
        var n = new Gtk.Label (name);
        n.add_css_class ("card-name");
        n.xalign = 0;
        n.ellipsize = Pango.EllipsizeMode.END;
        text.append (n);
        foreach (var u in under) if (u != null) text.append (u);
        row.append (text);
        b.child = row;
        return b;
    }

    private Gtk.Widget card (Program p) {
        var face = p.face;
        var box = Crimson.panel (Gtk.Orientation.HORIZONTAL, 4);
        box.add_css_class ("sw-card");
        Gtk.Label? s = null, w = null;
        if (face.summary.length > 0) {
            s = new Gtk.Label (face.summary);
            s.add_css_class ("muted");
            s.add_css_class ("card-summary");
            s.xalign = 0;
            s.wrap = true;
            s.lines = 2;
            s.ellipsize = Pango.EllipsizeMode.END;
            s.width_chars = 10;
            s.max_width_chars = 30;
        }
        var warning = warning_of (p);
        if (warning != null) {
            w = new Gtk.Label (warning);
            w.add_css_class ("from");
            w.add_css_class ("warn");
            w.xalign = 0;
            w.ellipsize = Pango.EllipsizeMode.END;
        }
        var b = open_key (icon_for (face, 44), p.name, { s, w });
        register_result (b, p.key, p.name, face.summary + (warning != null ? " · " + warning : "") +
            (p.update_available ? " · Update waiting" : p.installed_offer != null ? " · Installed" : ""));
        b.clicked.connect (() => open_program (p));
        box.append (b);
        var action = card_action (p);
        if (action != null) box.append (action);
        return box;
    }

    /// One of our own apps on Explore: its picture, its name, and whether it's here.
    private Gtk.Widget app_tile (Program p) {
        var b = new Gtk.Button ();
        b.add_css_class ("card");
        b.add_css_class ("app-tile");
        var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var icon = icon_for (p.face, 56);
        icon.halign = Gtk.Align.CENTER;
        v.append (icon);
        var n = new Gtk.Label (p.name);
        n.add_css_class ("card-name");
        n.margin_top = 4;
        n.ellipsize = Pango.EllipsizeMode.END;
        v.append (n);
        if (p.installed_offer != null) v.append (here_mark ());
        else { var not = new Gtk.Label ("Not installed"); not.add_css_class ("caption"); v.append (not); }
        b.child = v;
        register_result (b, "tile:" + p.key, p.name, p.face.summary + (p.installed_offer != null ? " · Installed" : ""));
        b.clicked.connect (() => open_program (p));
        return b;
    }

    /// Tiles in as many equal columns as the page has room for (each at least min_w wide), laid out by hand: GTK's
    /// FlowBox sizes a short one's height for narrower lines than it draws, and leaves a gap under it.
    private class Tiles : Gtk.Grid {
        private int cols;
        private int n;
        public Tiles (int cols) {
            this.cols = cols;
            column_homogeneous = true;
            column_spacing = 12;
            row_spacing = 12;
            valign = Gtk.Align.START;
            vexpand = false;
        }
        public void add (Gtk.Widget w) { attach (w, n % cols, n / cols); n++; }
        /// Empty cells to the end of the first line, so a short row's tiles keep their width.
        public void finish () { for (int i = n; i < cols; i++) attach (new Gtk.Box (Gtk.Orientation.VERTICAL, 0), i, 0); }
    }

    /// The room between a page's margins.
    private int page_width () { return (content_width > 0 ? content_width : 1120 - 228) - (narrow ? 32 : 56); }

    private int columns_for (int min_w) {
        return int.max (1, int.min (6, (page_width () + 12) / (min_w + 12)));
    }

    private Tiles tiles (int min_w) { return new Tiles (columns_for (min_w)); }

    private Gtk.Widget card_grid (GenericArray<Program> list, int limit = int.MAX) {
        var g = tiles (250);
        for (int i = 0; i < list.length && i < limit; i++) g.add (card (list[i]));
        g.finish ();
        return g;
    }

    private void grid_with_more (Gtk.Box col, GenericArray<Program> list) {
        col.append (card_grid (list, shown));
        if (list.length > shown) {
            var more = pill ("Show more (%d left)".printf (list.length - shown), false, () => { shown += PAGE; render (true); });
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

    /// The programs shown, free software first; in a row, the well-known and those with a picture before the rest.
    private GenericArray<Program> ordered (GenericArray<Program> list, bool picks_first) {
        var out_ = new GenericArray<Program> ();
        foreach (var p in list) if (shows (p)) out_.add (p);
        out_.sort_with_data ((a, b) => {
            int fa = a.licence == Verdict.FREE ? 0 : 1, fb = b.licence == Verdict.FREE ? 0 : 1;
            if (fa != fb) return fa - fb;
            if (picks_first) {
                int pa = pick_rank (a), pb = pick_rank (b);
                if (pa != pb) return pa - pb;
                int ia = has_picture (a) ? 0 : 1, ib = has_picture (b) ? 0 : 1;
                if (ia != ib) return ia - ib;
            }
            return a.name.casefold ().collate (b.name.casefold ());
        });
        return out_;
    }

    private static int pick_rank (Program p) {
        foreach (var o in p.offers) if (o.app_id != null) {
            var k = app_key (o.app_id);
            for (int i = 0; i < PICKS.length; i++) if (PICKS[i] == k) return i;
        }
        return PICKS.length;
    }

    private GenericArray<Program> in_category (string cat) {
        var l = new GenericArray<Program> ();
        foreach (var p in programs) if (p.in_category (cat)) l.add (p);
        return l;
    }

    private int count_from (Source s) {
        int n = 0;
        foreach (var p in programs) if (p.has (s)) n++;
        return n;
    }

    // ── the pages ──

    private Gtk.Widget explore_page () {
        var col = column ();
        var mine = own_programs ();
        var first = featured (mine);
        if (first != null) col.append (feature (first));
        if (mine.length > 0) {
            col.append (section_head ("Made by Crimson Banner", -1, "See all %d".printf (mine.length), () => go (Place.CRIMSON)));
            // one line of them, those not here yet first
            var g = tiles (124);
            int room = columns_for (124), n = 0;
            foreach (var here in new bool[] { false, true })
                foreach (var p in mine) if ((p.installed_offer != null) == here && p != first && n < room) { g.add (app_tile (p)); n++; }
            g.finish ();
            col.append (g);
        }

        if (programs.length == 0) {
            if (loading_flatpak || loading_arch || loading_appimage) col.append (loading ("Reading the catalogues…"));
            else if (!flatpak_here () && !pacman_here ())
                col.append (empty_card ("folder-download-symbolic", "Nothing to show yet", "Install Flatpak, or use a system with pacman, to see programs here."));
        }
        if (!sample && flatpak_here () && loaded_flatpak && flatpaks.length == 0)
            col.append (empty_card ("folder-download-symbolic", "Flathub isn't set up yet", "Its catalogue is fetched once and kept on this computer.", "Set up Flathub", () => prepare_flathub.begin ()));
        else if (!flatpak_here ())
            col.append (empty_card ("folder-download-symbolic", "Flatpak isn't installed", "Flatpak brings most desktop programs, from Flathub, sandboxed for your account.", "Install Flatpak", () => install_flatpak_itself.begin ()));
        if (loaded_arch && arch.length == 0 && pacman_here () && !sample)
            col.append (empty_card ("package-x-generic-symbolic", "Arch's programs have no pictures yet",
                "archlinux-appstream-data gives Arch's programs their names, icons and screenshots. Install it to see them here.", "Install it",
                () => { var it = package_item ("archlinux-appstream-data", "arch"); asked (it, "Installing"); }));

        string[] rows = { "Graphics", "Office", "AudioVideo", "Network", "Development", "Game" };
        foreach (var key in rows) {
            var list = ordered (in_category (key), true);
            if (list.length == 0) continue;
            var k = key;
            col.append (section_head (category_label (key), -1, "See all %d".printf (list.length), () => go (Place.CATEGORIES, k)));
            int across = columns_for (250);
            col.append (card_grid (list, across == 2 ? 4 : int.max (3, across)));
        }

        // where all this comes from, and looking again
        string[] from = {};
        foreach (var s in new Source[] { Source.CRIMSON_BANNER, Source.ARCH, Source.FLATPAK, Source.APPIMAGE }) {
            int n = count_from (s);
            string where = source_name (s);
            if (s == Source.FLATPAK) where = "Flathub";
            else if (s == Source.APPIMAGE) where = "AppImageHub";
            if (n > 0) from += "%d from %s".printf (n, where);
        }
        var foot = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 12);
        foot.margin_top = 14;
        foot.margin_start = 4;
        var counts = Crimson.muted (from.length > 0 ? "Programs: " + string.joinv (", ", from) + "." : "");
        counts.add_css_class ("caption");
        counts.hexpand = true;
        counts.xalign = 0;
        counts.wrap = true;
        foot.append (counts);
        var again = pill ("Check for new programs", false, () => refresh_lists.begin ());
        again.halign = Gtk.Align.START;
        foot.append (again);
        col.append (foot);
        return col;
    }

    private GenericArray<Program> own_programs () {
        var mine = new GenericArray<Program> ();
        foreach (var p in programs) if (p.has (Source.CRIMSON_BANNER)) mine.add (p);
        return mine;
    }

    /// The app Explore opens with: one of ours with a picture to show, those not here yet first, a new one each week.
    /// It goes by the calendar only: nothing is counted or ranked.
    private Program? featured (GenericArray<Program> mine) {
        var can = new GenericArray<Program> ();
        foreach (var p in mine) if (p.face.screenshots.length > 0 && p.installed_offer == null) can.add (p);
        if (can.length == 0) foreach (var p in mine) if (p.face.screenshots.length > 0) can.add (p);
        if (can.length == 0) return null;
        if (sample) return can[int.min (1, can.length - 1)];      // the same one whatever the day, for the tests
        return can[(int) (get_real_time () / 1000000 / (7 * 86400) % can.length)];
    }

    private Gtk.Widget feature (Program p) {
        var face = p.face;
        var it = chosen_offer (p);
        var panel = Crimson.panel (Gtk.Orientation.HORIZONTAL, 0);
        panel.add_css_class ("feature");
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        words.margin_start = 26; words.margin_end = 20; words.margin_top = 24; words.margin_bottom = 24;
        words.valign = Gtk.Align.CENTER;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        head.append (icon_for (face, 60));
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        t.valign = Gtk.Align.CENTER;
        var from = Crimson.kicker ("From Crimson Banner");
        from.wrap = false;
        t.append (from);
        var name = new Gtk.Label (p.name);
        name.add_css_class ("feature-name");
        name.xalign = 0;
        name.wrap = true;
        t.append (name);
        head.append (t);
        words.append (head);
        var about = new Gtk.Label (face.summary);
        about.add_css_class ("lead");
        about.xalign = 0;
        about.wrap = true;
        about.max_width_chars = 36;
        words.append (about);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.margin_top = 4;
        var b_now = busy.lookup (key_of (it));
        if (b_now != null) row.append (Crimson.muted (b_now.verb + "…"));
        else if (it.installed && can_open (it)) {
            var open = pill ("Open", true, () => asked (it, "Opening"));
            say_name (open, "Open " + p.name);
            row.append (open);
        } else if (!it.installed && method_for (it) != null) {
            var install = pill ("Install", true, () => asked (it, "Installing"));
            say_name (install, "Install " + p.name);
            row.append (install);
        }
        var more = pill ("More about it", false, () => open_program (p));
        register_result (more, "feature:" + p.key, "More about " + p.name, face.summary);
        row.append (more);
        words.append (row);
        panel.append (words);
        if (page_width () >= 620) {
            words.width_request = 340;
            var shot = shot_of (face.screenshots[0], "A picture of " + p.name, -1, 236, true);
            shot.hexpand = true;
            shot.margin_top = 14; shot.margin_bottom = 14; shot.margin_end = 14;
            panel.append (shot);
        } else words.hexpand = true;
        return panel;
    }

    private Gtk.Widget crimson_page () {
        var col = column ();
        var mine = own_programs ();
        int here = 0;
        foreach (var p in mine) if (p.installed_offer != null) here++;
        var top = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 16);
        var t = page_title (null, "Crimson Banner apps", "Made by the project, under the GPL, and signed with its key. %d of %d installed.".printf (here, mine.length));
        t.hexpand = true;
        top.append (t);
        var again = pill ("Check for new apps", false, () => {
            load_catalog.begin (true, Path.build_filename (data_dir, "crimson-banner.gpg"), Path.build_filename (data_dir, "catalog.json"), (o, r) => {
                string? n;
                ours = load_catalog.end (r, out n);
                ours_note = n;
                regroup ();
                refresh_installed.begin (false, (o2, r2) => { refresh_installed.end (r2); render (true); });
            });
        });
        again.valign = Gtk.Align.END;
        again.halign = Gtk.Align.START;
        top.append (again);
        col.append (top);
        if (ours_note != null) col.append (Crimson.muted (ours_note));
        if (mine.length == 0) {
            col.append (empty_card ("security-high-symbolic", "Nothing published yet", "When the project publishes an app (tools/publish-app.sh), it appears here."));
            return col;
        }
        var g = tiles (300);
        foreach (var p in mine) g.add (card (p));
        g.finish ();
        col.append (g);
        return col;
    }

    private Gtk.Widget categories_page () {
        var col = column ();
        if (category == null) {
            col.append (page_title (null, "Categories", "Programs by what they're for, free software first."));
            var g = tiles (200);
            for (int i = 0; i < CAT_KEYS.length; i++) {
                int n = 0;
                var key = CAT_KEYS[i];
                foreach (var p in programs) if (shows (p) && p.in_category (key)) n++;
                var b = new Gtk.Button ();
                b.add_css_class ("card");
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                r.append (disc (CAT_ICONS[i], 40));
                var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
                t.valign = Gtk.Align.CENTER;
                var l = new Gtk.Label (CAT_LABELS[i]);
                l.add_css_class ("card-name");
                l.xalign = 0;
                t.append (l);
                var c = Crimson.muted ("%d program%s".printf (n, n == 1 ? "" : "s"));
                c.add_css_class ("caption");
                c.add_css_class ("numeric");
                c.wrap = false;
                t.append (c);
                r.append (t);
                b.child = r;
                b.clicked.connect (() => { category = key; shown = PAGE; render (); });
                g.add (b);
            }
            g.finish ();
            col.append (g);
            return col;
        }
        var list = ordered (in_category (category), true);
        if (narrow) {
            var up = pill ("‹  Categories", false, () => { category = null; render (); });
            up.halign = Gtk.Align.START;
            col.append (up);
        }
        col.append (page_title (null, category_label (category), "%d program%s, free software first.".printf (list.length, list.length == 1 ? "" : "s")));
        if (list.length == 0) col.append (empty_card ("view-list-bullet-symbolic", "Nothing here yet",
            loading_flatpak || loading_arch ? "Still reading the catalogues." : "No program in the catalogues says it's for this."));
        else grid_with_more (col, list);
        return col;
    }

    private Gtk.Widget installed_page () {
        var col = column ();
        int updates = update_count ();
        var top = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 8);
        var t = page_title (null, "Installed", null);
        t.hexpand = true;
        top.append (t);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.valign = Gtk.Align.CENTER;
        if (updates > 1) actions.append (pill ("Update all %d".printf (updates), true, () => update_all.begin ()));
        actions.append (pill ("Add an AppImage file…", false, add_appimage_file));
        top.append (actions);
        col.append (top);
        if (installed.length == 0) {
            col.append (empty_card ("view-list-symbolic", "Nothing installed from here yet", "Find a program on Explore, or search for one."));
            return col;
        }
        // a filter a source, with its count
        var chips = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        chips.add_css_class ("deck-seg");
        chips.halign = Gtk.Align.START;
        int[] which = { -1, (int) Source.CRIMSON_BANNER, (int) Source.ARCH, (int) Source.FLATPAK, (int) Source.APPIMAGE, (int) Source.AUR };
        foreach (var w in which) {
            int n = 0;
            foreach (var i in installed) if (w < 0 || (int) i.source == w) n++;
            if (n == 0 && w >= 0) continue;
            var b = Crimson.pill ("%s %d".printf (w < 0 ? "All" : source_name ((Source) w).replace ("the ", ""), n));
            if (installed_filter == w) b.add_css_class ("on");
            int ww = w;
            b.clicked.connect (() => { installed_filter = ww; render (true); });
            chips.append (b);
        }
        // a narrow window scrolls the tray sideways rather than growing
        var tray = new Gtk.ScrolledWindow ();
        tray.vscrollbar_policy = Gtk.PolicyType.NEVER;
        tray.propagate_natural_height = true;
        tray.child = chips;
        col.append (tray);
        var list = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
        list.add_css_class ("sw-list");
        bool any = false;
        foreach (var i in installed) {
            if (installed_filter >= 0 && (int) i.source != installed_filter) continue;
            if (any) list.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            list.append (installed_row (i, updates == 1));
            any = true;
        }
        col.append (list);
        return col;
    }

    /// A program that's here: what it is, the one button it needs now (Update, else Open), and a menu for the rest.
    private Gtk.Widget installed_row (Item i, bool only_update) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        r.margin_top = 2; r.margin_bottom = 2;
        string how;
        if (own_update (i)) how = i.version != null && i.installed_version != null && i.version != i.installed_version
            ? "Version %s is ready. You have %s.".printf (i.version, i.installed_version) : "An update is ready.";
        else {
            how = source_name (i.source).replace ("the ", "");
            if (i.source == Source.ARCH) how += ", updates with the system";
            else if (i.source == Source.AUR) how += i.update_available ? ", an update is waiting" : ", community-built";
            else if (i.source == Source.FLATPAK && i.installed_where == "the system (all users)") how += ", for all users";
        }
        var w = Crimson.muted (how);
        w.add_css_class ("caption");
        w.xalign = 0;
        w.wrap = false;
        w.ellipsize = Pango.EllipsizeMode.END;
        var b = open_key (icon_for (i, 40), i.name, { w });
        register_result (b, key_of (i), i.name, how);
        b.clicked.connect (() => open_item_page (i));
        r.append (b);
        var b_now = busy.lookup (key_of (i));
        if (b_now != null) {
            var l = Crimson.muted (b_now.verb + "…");
            l.valign = Gtk.Align.CENTER;
            r.append (l);
            return r;
        }
        Gtk.Button? act_key = null;
        if (own_update (i)) {
            act_key = pill ("Update", only_update, () => asked (i, "Updating"));
            say_name (act_key, "Update " + i.name);
        } else if (can_open (i)) {
            act_key = pill ("Open", false, () => asked (i, "Opening"));
            say_name (act_key, "Open " + i.name);
        }
        if (act_key != null) { act_key.valign = Gtk.Align.CENTER; r.append (act_key); }
        r.append (row_menu (i));
        return r;
    }

    private void open_item_page (Item i) {
        var p = program_of (i);
        if (p != null) { chosen.remove (p.key); open_program (p); } else open_package (i);
    }

    private Gtk.Widget row_menu (Item i) {
        var acts = new SimpleActionGroup ();
        var menu = new GLib.Menu ();
        SimpleAction a;
        if (own_update (i) && can_open (i)) {
            a = new SimpleAction ("open", null);
            a.activate.connect (() => asked (i, "Opening"));
            acts.add_action (a);
            menu.append ("Open", "row.open");
        }
        a = new SimpleAction ("details", null);
        a.activate.connect (() => open_item_page (i));
        acts.add_action (a);
        menu.append ("Details", "row.details");
        a = new SimpleAction ("remove", null);
        a.activate.connect (() => ask_remove.begin (i));
        acts.add_action (a);
        menu.append ("Remove…", "row.remove");
        var m = new Gtk.MenuButton ();
        m.icon_name = "view-more-horizontal-symbolic";
        m.has_frame = false;
        m.add_css_class ("round");
        m.valign = Gtk.Align.CENTER;
        m.tooltip_text = "More for " + i.name;
        m.update_property (Gtk.AccessibleProperty.LABEL, "More for " + i.name, -1);
        m.insert_action_group ("row", acts);
        m.menu_model = menu;
        return m;
    }

    /// Asked first, whatever it came from: only pacman's programs would stop for a password.
    private async void ask_remove (Item item) {
        string detail = appimage_record (item) != null ? "Its file in ~/Applications is deleted. What you made with it stays."
            : flatpak_row (item) != null || item.source == Source.FLATPAK ? "What you made with it, and its settings, stay."
            : "What only it needed goes with it. What you made with it stays.";
        int answer = yield Crimson.ask (this, "Remove %s?".printf (item.name), detail, { "Remove", "Cancel" }, 1, 0, true);
        if (answer == 0) asked (item, "Removing");
    }

    private Program? program_of (Item i) {
        foreach (var p in programs) foreach (var o in p.offers) if (o == i) return p;
        return null;
    }

    private Gtk.Widget search_page () {
        var q = search.text.strip ();
        var qf = q.casefold ();
        var col = column ();
        // programs: whole-name matches first, then names beginning with it, then names holding it, then the rest
        var found = new GenericArray<Program> ();
        var rank = new HashTable<Program, int?> (direct_hash, direct_equal);
        int hidden = 0;
        foreach (var p in programs) {
            int r = -1;
            foreach (var o in p.offers) {
                var n = o.name.casefold ();
                int x = n == qf ? 0 : n.has_prefix (qf) ? 1 : n.contains (qf) ? 2
                      : o.summary.casefold ().contains (qf) || o.id.down ().contains (qf) ? 3 : -1;
                if (x >= 0 && (r < 0 || x < r)) r = x;
            }
            if (r < 0) continue;
            if (!shows (p)) { hidden++; continue; }
            rank.insert (p, (p.licence == Verdict.FREE ? 0 : 100) + r * 10 + (has_picture (p) ? 0 : 5));
            found.add (p);
        }
        found.sort_with_data ((a, b) => (int) rank.get (a) - (int) rank.get (b));
        // packages and tools: names first, then descriptions
        var pk = new GenericArray<Item> ();
        foreach (var i in packages) {
            if (i.source == Source.AUR && aur_words != q) continue;
            if (free_only && i.licence != Verdict.FREE) continue;
            if (i.id.down ().contains (qf) || i.summary.casefold ().contains (qf)) pk.add (i);
        }
        pk.sort_with_data ((a, b) => {
            int ra = a.id.down () == qf ? 0 : a.id.down ().has_prefix (qf) ? 1 : a.id.down ().contains (qf) ? 2 : 3;
            int rb = b.id.down () == qf ? 0 : b.id.down ().has_prefix (qf) ? 1 : b.id.down ().contains (qf) ? 2 : 3;
            return ra != rb ? ra - rb : strcmp (a.id, b.id);
        });
        col.append (page_title (null, "“%s”".printf (q),
            "%d program%s and %d package%s. Programs come first, free software first among them.".printf (found.length, found.length == 1 ? "" : "s", pk.length, pk.length == 1 ? "" : "s")));
        string? note = aur_asking ? "Asking the AUR…" : aur_note;
        if (hidden > 0) note = (note != null ? note + " " : "") + "%d more aren't shown: their licence isn't free, or doesn't say (“Free software only” is on).".printf (hidden);
        if (note != null) { var a = Crimson.muted (note); a.add_css_class ("caption"); a.margin_start = 4; col.append (a); }

        col.append (section_head ("Programs", found.length, null, null));
        if (found.length == 0)
            col.append (empty_card ("system-search-symbolic", "No programs found", loading_flatpak || loading_appimage || loading_arch
                ? "Still reading the catalogues; try again in a moment." : "Try another word, or browse the categories."));
        else grid_with_more (col, found);

        if (pk.length > 0) {
            col.append (section_head ("Packages and tools", pk.length, null, null));
            var hint = Crimson.muted ("Libraries, fonts and command-line programs, from Arch and the AUR.");
            hint.add_css_class ("caption");
            hint.margin_start = 4;
            col.append (hint);
            var list = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
            for (int i = 0; i < pk.length && i < 40; i++) list.append (package_row (pk[i]));
            col.append (list);
            if (pk.length > 40) col.append (Crimson.muted ("and %d more: a longer word narrows it.".printf (pk.length - 40)));
        }
        return col;
    }

    private Gtk.Widget package_row (Item i) {
        var b = new Gtk.Button ();
        b.add_css_class ("row");
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        var n = new Gtk.Label (i.id);
        n.add_css_class ("pkg-name");
        n.xalign = 0;
        n.width_chars = narrow ? 14 : 22;
        n.ellipsize = Pango.EllipsizeMode.END;
        r.append (n);
        var s = Crimson.muted (i.summary);
        s.add_css_class ("caption");
        s.hexpand = true;
        s.xalign = 0;
        s.ellipsize = Pango.EllipsizeMode.END;
        r.append (s);
        var from = new Gtk.Label (i.source == Source.AUR ? "AUR · community" : "Arch [%s]".printf (i.repository ?? ""));
        from.add_css_class ("from");
        from.add_css_class (i.source == Source.AUR ? "warn" : "dim-label");
        r.append (from);
        if (i.installed) {
            var m = new Gtk.Label ("● HERE");
            m.add_css_class ("mark");
            m.add_css_class ("installed");
            r.append (m);
        }
        b.child = r;
        register_result (b, key_of (i), i.id, i.summary + " · " + from.label + (i.installed ? " · Installed" : ""));
        b.clicked.connect (() => open_package (i));
        return b;
    }

    // ── a program's page ──

    private Item chosen_offer (Program p) {
        var inst = p.installed_offer;
        int at = chosen.contains (p.key) ? chosen.get (p.key) : -1;
        if (at >= 0 && at < p.offers.length) return p.offers[at];
        return inst ?? p.suggested;
    }

    private Gtk.Widget program_page (Program p) {
        var face = p.face;
        var pick = chosen_offer (p);
        var col = column ();

        var head = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, narrow ? 14 : 20);
        var who = new Gtk.Box (Gtk.Orientation.HORIZONTAL, narrow ? 14 : 20);
        who.hexpand = true;
        who.append (icon_for (face, narrow ? 64 : 88));
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        t.valign = Gtk.Align.CENTER;
        t.hexpand = true;
        t.append (display (p.name));
        if (face.summary.length > 0) {
            var s = new Gtk.Label (face.summary);
            s.add_css_class ("lead");
            s.xalign = 0;
            s.wrap = true;
            t.append (s);
        }
        string by = p.licence == Verdict.FREE ? "Free software" : p.licence == Verdict.NOT_FREE ? "Not free software" : "Licence not stated";
        if (face.developer != null && face.developer.length > 0) by += ", by " + face.developer;
        var line = Crimson.muted (by);
        line.xalign = 0;
        t.append (line);
        if (pick.out_of_date > 0 || p.update_available) {
            var badges = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            badges.margin_top = 4;
            if (pick.out_of_date > 0) badges.append (Crimson.badge ("Flagged out of date", true));
            if (p.update_available) badges.append (Crimson.badge ("Update waiting", true));
            t.append (badges);
        }
        who.append (t);
        head.append (who);
        head.append (program_actions (p, pick));
        col.append (head);

        var b_now = busy.lookup (key_of (pick));
        if (b_now != null) {
            var going = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
            going.append (progress_detail (b_now, false));
            col.append (going);
        }
        // what to know before installing it stays open, above the pictures
        if (pick.source == Source.AUR) col.append (aur_warning ());
        if (p.licence != Verdict.FREE) col.append (licence_note (p.licence));

        if (face.screenshots.length > 0) {
            // two side by side, the rest a scroll away
            int w = narrow ? int.min (420, page_width ()) : (page_width () - 12) / 2;
            w = int.min (w, 520);
            int h = w * 9 / 16;
            var strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            for (int i = 0; i < face.screenshots.length && i < 6; i++)
                strip.append (shot_of (face.screenshots[i], "Picture %d of %s".printf (i + 1, p.name), w, h, false));
            var sc = new Gtk.ScrolledWindow ();
            sc.vscrollbar_policy = Gtk.PolicyType.NEVER;
            sc.child = strip;
            sc.height_request = h + 12;
            col.append (sc);
        }

        col.append (fact_strip (pick));
        var text = new Gtk.Label (face.description.length > 0 ? face.description : face.summary.length > 0 ? face.summary : "Its project hasn't written a description.");
        text.add_css_class ("lead");
        text.wrap = true;
        text.xalign = 0;
        text.selectable = true;
        text.max_width_chars = 80;
        text.margin_start = 2;
        col.append (text);
        var folds = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var needs = needs_of (pick, false);
        if (needs != null) folds.append (needs);
        var rest = fact_list (pick, true);
        if (rest != null) folds.append (fold ("details", "Website and details", pick.homepage ?? "", rest, false));
        col.append (folds);
        return col;
    }

    /// Install, Update or Open beside a program's name, the menu of where to get it from, and Remove.
    private Gtk.Widget program_actions (Program p, Item pick) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 9);
        box.valign = Gtk.Align.CENTER;
        box.halign = narrow ? Gtk.Align.START : Gtk.Align.END;
        box.width_request = 250;
        bool going = busy.contains (key_of (pick));
        var first = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var second = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        second.homogeneous = true;
        string note = "";
        if (!going) {
            GenericArray<Gtk.Button> keys = action_keys (pick, out note);
            for (int i = 0; i < keys.length; i++) {
                keys[i].hexpand = true;
                keys[i].halign = Gtk.Align.FILL;
                (i == 0 ? first : second).append (keys[i]);
            }
        }
        if (p.offers.length > 1 && !going) first.append (source_menu (p, pick));
        if (first.get_first_child () != null) box.append (first);
        if (second.get_first_child () != null) box.append (second);
        if (note.length > 0) {
            var n = Crimson.muted (note);
            n.add_css_class ("caption");
            n.wrap = true;
            n.max_width_chars = 34;
            n.xalign = narrow ? 0 : (float) 0.5;
            box.append (n);
        }
        return box;
    }

    /// What can be done with it, the main thing first and filled with the accent; and a line on what that involves.
    private GenericArray<Gtk.Button> action_keys (Item item, out string note) {
        var keys = new GenericArray<Gtk.Button> ();
        note = "";
        if (!item.installed) {
            var m = method_for (item);
            if (m != null) {
                keys.add (m.kind == Method.AUR ? pill ("Review and install…", true, () => start_review (item, "Installing"))
                                               : pill ("Install", true, () => asked (item, "Installing")));
                note = m.kind == Method.AUR ? "You read its build script first" : m.kind == Method.FLATPAK ? "No password: for your account only"
                     : m.kind == Method.APPIMAGE ? "No password: one file in ~/Applications" : "Asks for the administrator password";
            } else {
                string[] kinds = {};
                foreach (var x in item.methods) { bool seen = false; foreach (var k in kinds) if (k == x.kind) seen = true; if (!seen) kinds += x.kind; }
                note = "This computer can't install it from here yet: it needs %s.".printf (string.joinv (" or ", kinds));
            }
        } else {
            bool up = item.update_available;
            if (up && item.source == Source.AUR) keys.add (pill ("Review and update…", true, () => start_review (item, "Updating")));
            else if (up) keys.add (pill (item.source == Source.ARCH ? "Update the system" : "Update", true, () => asked (item, "Updating")));
            if (up && item.source == Source.ARCH) note = "Arch updates everything together";
            if (can_open (item)) keys.add (pill ("Open", !up, () => asked (item, "Opening")));
            keys.add (pill ("Remove…", false, () => ask_remove.begin (item)));
        }
        foreach (var k in keys) k.add_css_class ("large");
        return keys;
    }

    /// Each source that offers it, in the owner's order, with what choosing it means.
    private Gtk.Widget source_menu (Program p, Item pick) {
        var m = new Gtk.MenuButton ();
        m.add_css_class ("pill");
        m.valign = Gtk.Align.CENTER;
        m.always_show_arrow = true;
        var name = source_name (pick.source).replace ("the ", "");
        m.label = "from " + name;
        m.update_property (Gtk.AccessibleProperty.LABEL, "Where to get it from: " + name, -1);
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        for (int i = 0; i < p.offers.length; i++) {
            var o = p.offers[i];
            var b = new Gtk.Button ();
            b.add_css_class ("src");
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var tick = new Gtk.Image.from_icon_name ("object-select-symbolic");
            tick.valign = Gtk.Align.START;
            tick.margin_top = 2;
            tick.opacity = o == pick ? 1 : 0;
            r.append (tick);
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            var n = new Gtk.Label (source_name (o.source).replace ("the ", "") + (o.installed ? ", installed" : i == 0 && p.installed_offer == null ? ", suggested" : ""));
            n.add_css_class ("heading");
            n.xalign = 0;
            v.append (n);
            var why = Crimson.muted (source_why (o));
            why.add_css_class ("caption");
            why.wrap = true;
            why.xalign = 0;
            why.max_width_chars = 38;
            v.append (why);
            r.append (v);
            b.child = r;
            b.update_property (Gtk.AccessibleProperty.LABEL, n.label, Gtk.AccessibleProperty.DESCRIPTION, source_why (o), -1);
            b.update_state (Gtk.AccessibleState.PRESSED, o == pick ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
            int at = i;
            // once the menu has gone: drawing the page again takes the menu with it
            b.clicked.connect (() => { pop.popdown (); Idle.add (() => { chosen.insert (p.key, at); render (true); back_key.grab_focus (); return GLib.Source.REMOVE; }); });
            list.append (b);
        }
        pop.child = list;
        m.popover = pop;
        return m;
    }

    /// The facts people compare, side by side: its licence, where it comes from, its version, its size.
    private Gtk.Widget fact_strip (Item item) {
        string?[] keys = { "Licence", "From", "Version", item.source == Source.AUR ? "Votes" : "Size" };
        string? votes = item.votes >= 0 ? item.votes.to_string () : null;
        string? version = item.installed && item.installed_version != null ? item.installed_version : item.version;
        string from = item.source == Source.ARCH && item.repository != null ? "Arch [%s]".printf (item.repository) : source_name (item.source).replace ("the ", "");
        string kept = item.installed && item.version != null && item.installed_version != null && item.version != item.installed_version
            ? "%s is out".printf (item.version) : source_updates (item.source);
        bool stated = item.license != null && item.license.length > 0;
        string?[] values = {
            stated ? item.license : "Not stated",
            from,
            version,
            item.source == Source.AUR ? votes : item.size
        };
        string[] under = {
            item.licence == Verdict.FREE ? "Free software" : stated ? "Not free software" : "Its own page may say more",
            source_trust (item.source),
            kept,
            item.source == Source.AUR ? "On the AUR" : "Once installed"
        };
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
        panel.add_css_class ("facts");
        var g = new Gtk.Grid ();
        g.column_homogeneous = true;
        g.row_spacing = 14;
        int n = 0, cols = page_width () >= 620 ? 4 : 2;
        for (int i = 0; i < keys.length; i++) {
            if (values[i] == null || values[i].strip ().length == 0) continue;
            var f = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            f.margin_start = 16; f.margin_end = 8;
            var k = Crimson.muted (keys[i]);
            k.add_css_class ("caption");
            k.xalign = 0;
            f.append (k);
            var v = new Gtk.Label (values[i]);
            v.add_css_class ("fact");
            v.xalign = 0;
            v.wrap = true;
            v.wrap_mode = Pango.WrapMode.WORD_CHAR;
            v.selectable = true;
            f.append (v);
            var u = Crimson.muted (under[i]);
            u.add_css_class ("caption");
            u.xalign = 0;
            u.wrap = true;
            f.append (u);
            g.attach (f, n % cols, n / cols);
            n++;
        }
        panel.append (g);
        return panel;
    }

    /// A part of a page folded to one line until it's opened; it stays as it was left when the page is drawn again.
    private Gtk.Widget fold (string id, string title, string said, Gtk.Widget inside, bool open_first) {
        var e = new Gtk.Expander (null);
        var l = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var t = new Gtk.Label (title);
        t.add_css_class ("heading");
        t.margin_start = 6;
        l.append (t);
        var s = new Gtk.Label (said);
        s.add_css_class ("caption");
        s.ellipsize = Pango.EllipsizeMode.END;
        l.append (s);
        e.label_widget = l;
        e.update_property (Gtk.AccessibleProperty.LABEL, title, Gtk.AccessibleProperty.DESCRIPTION, said, -1);
        inside.margin_top = 6;
        inside.margin_start = 4;
        e.child = inside;
        // what's kept is that it was changed from how it starts
        var key = "fold:" + id;
        e.expanded = open_lists.contains (key) != open_first;
        e.notify["expanded"].connect (() => { if (e.expanded != open_first) open_lists.add (key); else open_lists.remove (key); });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (e);
        return box;
    }

    /// What a package needs: each one, here already or coming with it, opening its own page.
    private Gtk.Widget? needs_of (Item i, bool open) {
        if (i.needs.length == 0 || (i.source != Source.ARCH && i.source != Source.AUR)) return null;
        int here = 0;
        foreach (var d in i.needs) if (pacman_here_set.contains (d)) here++;
        var chips = new Gtk.FlowBox ();
        chips.selection_mode = Gtk.SelectionMode.NONE;
        chips.max_children_per_line = 8;
        chips.column_spacing = 6;
        chips.row_spacing = 6;
        foreach (var d in i.needs) {
            var b = new Gtk.Button ();
            b.add_css_class ("chip");
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var n = new Gtk.Label (d);
            n.add_css_class ("pkg-name");
            r.append (n);
            var s = Crimson.muted (pacman_here_set.contains (d) ? "here" : "comes with it");
            s.add_css_class ("caption");
            r.append (s);
            b.child = r;
            var name = d;
            b.clicked.connect (() => open_package (package_item (name, i.source == Source.AUR && !in_arch (name) ? "aur" : "arch")));
            chips.append (b);
        }
        return fold (open ? "package-needs" : "needs", "What it needs",
            "%d package%s, %d already here".printf (i.needs.length, i.needs.length == 1 ? "" : "s", here), chips, open);
    }

    private bool in_arch (string name) {
        foreach (var a in arch_packages) if (a.id == name) return true;
        foreach (var a in arch) if (a.id == name) return true;
        return false;
    }

    // ── a package's page ──

    private Gtk.Widget package_page (Item item) {
        var col = column ();
        var body = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 18);
        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        main.hexpand = true;
        main.append (Crimson.kicker (item.source == Source.AUR ? "Package · AUR · community-built, not reviewed"
                                     : "Package · Arch [%s]".printf (item.repository ?? "?"), true));
        var name = display (item.id);
        name.add_css_class ("pkg-name");
        main.append (name);
        if (item.summary.length > 0) main.append (Crimson.muted (item.summary));
        if (item.source == Source.AUR) main.append (aur_warning ());
        if (item.licence != Verdict.FREE) main.append (licence_note (item.licence));
        var needs = needs_of (item, true);
        if (needs != null) main.append (needs);
        // the programs that need it
        var users = new GenericArray<Program> ();
        foreach (var p in programs) foreach (var o in p.offers) {
            bool uses = false;
            foreach (var d in o.needs) if (d == item.id) uses = true;
            if (uses) { users.add (p); break; }
        }
        if (users.length > 0) {
            main.append (section_head ("Used by", users.length, null, null));
            // in the room beside the details
            var g = new Tiles (int.max (1, (page_width () - (narrow ? 0 : 318) + 12) / 262));
            for (int i = 0; i < users.length && i < 12; i++) g.add (card (users[i]));
            g.finish ();
            main.append (g);
        }
        body.append (main);
        var aside = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        aside.width_request = narrow ? -1 : 300;
        aside.valign = Gtk.Align.START;
        var actions = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        actions.append (buttons (item));
        if (item.installed && users.length > 0) {
            var n = Crimson.muted ("Installed with what needs it, and removed with it when nothing else does.");
            n.add_css_class ("caption");
            n.wrap = true;
            actions.append (n);
        }
        aside.append (actions);
        aside.append (facts (item));
        body.append (aside);
        col.append (body);
        return col;
    }

    // ── what each page shares: buttons, details, screenshots, notes ──

    private Gtk.Box buttons (Item item) {
        var panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var b_now = busy.lookup (key_of (item));
        if (b_now != null) {
            panel.append (progress_detail (b_now, false));
            return panel;
        }
        string note;
        foreach (var k in action_keys (item, out note)) { k.halign = Gtk.Align.FILL; panel.append (k); }
        if (note.length > 0) {
            var n = Crimson.muted (note);
            n.add_css_class ("caption");
            n.wrap = true;
            panel.append (n);
        }
        return panel;
    }

    private Gtk.Widget facts (Item item) {
        var card = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        card.valign = Gtk.Align.START;
        card.append (Crimson.kicker ("Details"));
        card.append (fact_list (item, false));
        return card;
    }

    /// Its facts, one under another; with `rest`, only those a program's strip doesn't show, and null without any.
    private Gtk.Box? fact_list (Item item, bool rest) {
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        string? version = item.version ?? item.installed_version;
        if (item.installed && item.installed_version != null && item.installed_version != item.version)
            version = item.installed_version + (item.version != null ? " (latest %s)".printf (item.version) : "");
        string? votes = item.votes >= 0 ? "%d (popularity %.2f)".printf (item.votes, item.popularity) : null;
        string?[] keys = { "Licence", "Version", "Size", "Installed in", "Website", "Votes", "Maintainer", "On the AUR" };
        string?[] values = {
            item.license != null && item.license.length > 0 ? item.license + (item.licence == Verdict.FREE ? " · free software" : " · not free software") : "Not stated: check the project's page before relying on it",
            version,
            item.size,
            item.installed ? item.installed_where : null,
            item.homepage,
            votes,
            item.source == Source.AUR ? (item.developer ?? "Nobody: it's orphaned") : null,
            item.source == Source.AUR ? aur_page (item.id) : null
        };
        for (int i = 0; i < keys.length; i++) {
            if (values[i] == null || values[i].strip ().length == 0 || (rest && i < 3)) continue;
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
        return card.get_first_child () != null ? card : null;
    }

    /// A picture from the network (kept once fetched) in a frame of its own size: a Gtk.Picture asks for its file's.
    /// Explore's fills its frame, and goes when it can't be had; a program's page shows the whole picture, or says so.
    private Gtk.Widget shot_of (string url, string words, int width, int height, bool fill) {
        var frame = new Gtk.Overlay ();
        frame.add_css_class ("shot");
        frame.overflow = Gtk.Overflow.HIDDEN;
        frame.valign = Gtk.Align.CENTER;
        var room = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        room.set_size_request (width, height);
        frame.child = room;
        var wait = new Gtk.Spinner ();
        wait.spinning = true;
        wait.halign = Gtk.Align.CENTER;
        wait.valign = Gtk.Align.CENTER;
        frame.add_overlay (wait);
        if (sample) { show_shot (frame, wait, url, words, fill); return frame; }
        fetch_picture.begin (url, (o, r) => show_shot (frame, wait, fetch_picture.end (r), words, fill));
        return frame;
    }

    private static void show_shot (Gtk.Overlay frame, Gtk.Widget wait, string? path, string words, bool fill) {
        frame.remove_overlay (wait);
        var picture = load_picture (path);
        if (picture == null) {
            if (fill) { frame.visible = false; return; }
            var l = new Gtk.Label ("The picture couldn't be loaded.");
            l.add_css_class ("caption");
            frame.add_overlay (l);
            return;
        }
        var pic = new Gtk.Picture.for_paintable (picture);
        pic.content_fit = fill ? Gtk.ContentFit.COVER : Gtk.ContentFit.CONTAIN;
        pic.alternative_text = words;
        frame.add_overlay (pic);
    }

    /// What it means that a program isn't free software, said once, plainly, on its page: no refusal, no lecture.
    private Gtk.Widget licence_note (Verdict v) {
        var w = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
        var d = disc ("dialog-information-symbolic", 40);
        d.valign = Gtk.Align.START;
        w.append (d);
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        t.hexpand = true;
        var head = new Gtk.Label (v == Verdict.NOT_FREE ? "Not free software" : "Its licence isn't stated");
        head.add_css_class ("h2");
        head.xalign = 0;
        t.append (head);
        t.append (long_note (v == Verdict.NOT_FREE
            ? "Its licence doesn't give everyone the freedom to use, study, change and share it, so only its makers can see what it does or fix it. Crimson Banner puts free software first and marks programs like this one; it's your choice whether to install it."
            : "The project doesn't say under which licence it's shared, so Software can't tell whether it's free software. Its own page may say more."));
        w.append (t);
        return w;
    }

    /// A paragraph that uses the page's width, up to a line that's easy to read.
    private static Gtk.Label long_note (string text) {
        var l = Crimson.muted (text);
        l.width_chars = 30;
        l.max_width_chars = 90;
        return l;
    }

    private Gtk.Widget aur_warning () {
        var w = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
        w.add_css_class ("warn-card");
        var d = disc ("dialog-warning-symbolic", 40);
        d.valign = Gtk.Align.START;
        w.append (d);
        var t = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        t.hexpand = true;
        var head = new Gtk.Label ("Community-built, not reviewed");
        head.add_css_class ("h2");
        head.xalign = 0;
        t.append (head);
        t.append (long_note ("Anyone with an AUR account can publish a build script, and nobody checks it first. It runs on this computer with your permissions while it builds, and what it builds is installed for everyone. Software shows you the script before anything is built: read it, or ask someone who can."));
        w.append (t);
        return w;
    }

    /// How a job is going, in detail: what pacman (or yay, flatpak…) is doing now, a bar, its stages when it's
    /// pacman, its last lines, and Cancel. Kept up to date while it's on screen.
    private Gtk.Widget progress_detail (Busy b, bool stages) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        var what = new Gtk.Label ("");
        what.add_css_class ("heading");
        what.xalign = 0;
        what.wrap = true;
        box.append (what);
        var bar = new Gtk.ProgressBar ();
        box.append (bar);
        Gtk.Label[] chips = {};
        if (stages) {
            var row = new Gtk.FlowBox ();
            row.selection_mode = Gtk.SelectionMode.NONE;
            row.max_children_per_line = 5;
            row.column_spacing = 6;
            row.row_spacing = 6;
            foreach (var s in STAGES) {
                var l = new Gtk.Label (s);
                l.add_css_class ("stage");
                chips += l;
                row.append (l);
            }
            box.append (row);
        }
        var log = new Gtk.Label ("");
        log.add_css_class ("log");
        log.xalign = 0;
        log.yalign = 0;
        log.wrap = true;
        log.wrap_mode = Pango.WrapMode.CHAR;
        log.lines = 6;
        log.ellipsize = Pango.EllipsizeMode.END;
        log.selectable = true;
        box.append (log);
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var keep = Crimson.muted ("You can keep working; Software says when it's done.");
        keep.add_css_class ("caption");
        keep.hexpand = true;
        keep.wrap = true;
        keep.xalign = 0;
        foot.append (keep);
        foot.append (pill ("Cancel", false, () => b.cancel.cancel ()));
        box.append (foot);
        Gtk.Label[] c = chips;
        GLib.SourceFunc tick = () => {
            if (box.get_root () == null) return GLib.Source.REMOVE;
            what.label = b.step.length > 0 ? b.step : b.verb + "…";
            if (b.pct >= 0) bar.fraction = b.pct / 100.0; else bar.pulse ();
            for (int i = 0; i < c.length; i++) {
                c[i].label = (b.stage > i ? "✓ " : "") + STAGES[i];
                foreach (var k in new string[] { "done", "now", "next" }) c[i].remove_css_class (k);
                c[i].add_css_class (b.stage > i ? "done" : b.stage == i ? "now" : "next");
            }
            log.label = b.log.length > 0 ? string.joinv ("\n", b.log.data) : "Waiting for the first line…";
            log.visible = true;
            return GLib.Source.CONTINUE;
        };
        tick ();
        Timeout.add (200, (owned) tick);
        return box;
    }

    // ── reading the build scripts before building ──

    private void start_review (Item item, string verb) {
        if (review != null) review.cancel.cancel ();
        var rv = new Review (item, verb);
        rv.with_yay = !has_yay && item != yay_item;
        review = rv;
        render ();
        cancel_review.grab_focus ();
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
        focus_results ();
    }

    private Gtk.Widget review_page (Review rv) {
        var col = column ();
        col.append (pill ("‹  Back", false, () => close_review ()));
        bool yay_only = rv.item == yay_item;
        col.append (page_title ("AUR · community-built, not reviewed", yay_only ? "Set up yay" : "Read before building %s".printf (rv.item.name),
            yay_only ? "yay builds the AUR's programs. It comes from the AUR itself, so it's built here from its script, like any other."
            : "These scripts run on this computer while %s is built, with your permissions; what they build is then installed for everyone. Look for downloads from places you wouldn't expect, and commands that have nothing to do with building.".printf (rv.item.name)));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.margin_start = 4;
        if (!rv.loading && (rv.scripts.length > 0 || (yay_only && rv.note != null))) {
            string what = yay_only ? "Set up yay" : rv.verb == "Updating" ? "Build and update" : "Build and install";
            actions.append (pill (what, true, () => {
                var it = rv.item;
                var verb = rv.verb;
                review = null;
                if (it == yay_item) set_up_yay.begin ();
                else { asked (it, verb); render (); }
            }));
        }
        cancel_review = pill ("Cancel", false, () => close_review ());
        actions.append (cancel_review);
        if (rv.item.votes >= 0) {
            var meta = Crimson.muted ("%d votes · maintained by %s".printf (rv.item.votes, rv.item.developer ?? "nobody (orphaned)"));
            meta.add_css_class ("caption");
            meta.hexpand = true;
            meta.xalign = 1;
            actions.append (meta);
        }
        col.append (actions);
        if (rv.with_yay) col.append (Crimson.muted ("yay isn't installed: it's built first, from the last script here."));
        if (rv.note != null) col.append (Crimson.muted (rv.note));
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

    /// yay on its own, after its script was shown.
    private async void set_up_yay () {
        var b = new Busy ();
        b.verb = "Setting up yay";
        busy.insert (key_of (yay_item), b);
        render (true);
        var err = yield yay_setup ((p, l) => progress_to (b, p, l), b.cancel);
        busy.remove (key_of (yay_item));
        has_yay = yay_program () != null;
        if (err == null) tell ("yay is set up: programs from the AUR can be built.");
        else report_failure ("Couldn't set up yay", err);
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
        if (item.source != Source.APPIMAGE && item.source != Source.CRIMSON_BANNER) return null;
        foreach (var r in records) if (r.id == item.id) return r;
        return null;
    }

    private static string? pacman_package (Item item) {
        foreach (var m in item.methods) if (m.kind == Method.PACMAN || m.kind == Method.ARCH || m.kind == Method.AUR) return m.package;
        return null;
    }

    private bool can_open (Item item) { return sample || flatpak_row (item) != null || appimage_record (item) != null || launcher_of (item) != null; }

    /// The Start menu entry of a program pacman put here.
    private AppInfo? launcher_of (Item item) {
        var pkg = pacman_package (item);
        var ids = pkg != null ? entries.lookup (pkg) : null;
        if (ids == null) return null;
        var shown_ids = new GenericArray<string> ();
        var names = new GenericArray<string> ();
        foreach (var id in ids) {
            var a = launchers.lookup (id);
            if (a != null) { shown_ids.add (id); names.add (a.get_name ()); }
        }
        int at = pick_entry (shown_ids, names, item);
        return at >= 0 ? launchers.lookup (shown_ids[at]) : null;
    }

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

    private static bool waiting_in (GenericArray<Crimson.Core.PackageUpdate> list, string name) {
        foreach (var u in list) if (u.name == name) return true;
        return false;
    }

    /// An item for a package by name, from Arch or the AUR: the one in the lists when it's there.
    private Item package_item (string name, string kind) {
        if (kind == "aur") { foreach (var i in aur_found) if (i.id == name) return i; }
        else {
            foreach (var i in arch_packages) if (i.id == name) return i;
            foreach (var i in arch) if (i.id == name) return i;
        }
        var i = new Item ();
        i.source = kind == "aur" ? Source.AUR : Source.ARCH;
        i.id = name; i.name = name;
        i.summary = kind == "aur" ? "From the AUR" : "From this system's repositories";
        var m = new Method (kind == "aur" ? Method.AUR : Method.ARCH);
        m.package = name;
        i.methods.add (m);
        mark (i);
        return i;
    }

    /// The system's updates waiting, looked up without a password or touching pacman's own lists. Only pacman's: Software
    /// can't install what PackageKit finds elsewhere.
    private async void check_system () {
        if (!discovery.arch.available) return;
        Crimson.Core.UpdateReport report;
        try { report = yield discovery.check (300000); }
        catch (IOError e) { return; }        // only when cancelled, which nothing here does
        system = new GenericArray<Crimson.Core.PackageUpdate> ();
        foreach (var u in report.packages) system.add (u);
        system_state = report.state;
        system_verified = report.last_verified;
    }

    /// What's installed from each source, and (when asked) which have updates, the system's included.
    private async void refresh_installed (bool check_updates) {
        if (sample) return;
        flatpak_rows = yield flatpak_installed ();
        records = installed_records ();
        if (check_updates) {
            checking = true;
            // the Updates page says so itself; elsewhere the status line is enough
            if (place == Place.UPDATES && review == null && detail == null && package_page_of == null) render (true);
            else set_status (update_count ());
            flatpak_update_ids = yield flatpak_updates ();
            appimage_update_assets = yield appimage_updates (null);
            yield check_system ();
            has_yay = yay_program () != null;
            aur_waiting = new GenericArray<Crimson.Core.PackageUpdate> ();
            if (has_yay) aur_waiting = yield aur_updates ();
            checking = false;
            checked_at = get_real_time ();
        }
        pacman_have = yield pacman_versions ();
        pacman_here_set = new GenericSet<string> (str_hash, str_equal);
        pacman_have.foreach ((k, v) => pacman_here_set.add (k));
        entries = yield package_entries ();
        launchers = new HashTable<string, AppInfo> (str_hash, str_equal);
        foreach (var a in AppInfo.get_all ()) if (a.get_id () != null && a.should_show ()) launchers.insert (a.get_id (), a);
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
            foreach (var i in list) if (pacman_package (i) == name && i.source != Source.CRIMSON_BANNER) return;
            var known = package_item (name, kind);
            mark (known);
            list.add (known);
        });
        list.sort ((a, b) => a.update_available != b.update_available ? (a.update_available ? -1 : 1) : a.name.casefold ().collate (b.name.casefold ()));
        installed = list;
        foreach (var i in flatpaks) mark (i);
        foreach (var i in appimages) mark (i);
        foreach (var i in arch) mark (i);
        foreach (var i in arch_packages) if (i.installed || pacman_here_set.contains (i.id)) mark (i);
        foreach (var i in aur_found) mark (i);
    }

    // ── doing things ──

    private void report_failure (string heading, string reason) {
        if (reason == "cancelled") return;
        Crimson.tell.begin (this, heading, failure_details (reason));
    }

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
        else report_failure ("%s %s failed".printf (verb, name), err);
        if (err == null && item.id == "archlinux-appstream-data") { loaded_arch = false; yield load_arch (); }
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

    /// A line from the job: its percentage, where pacman is ("Installing 12 of 43: gmic"), and the last few lines.
    private void progress_to (Busy b, int pct, string line) {
        if (pct >= 0) b.pct = pct;
        if (line.length > 0) {
            b.log.add (line.length > 160 ? line.substring (0, 160) : line);
            while (b.log.length > 6) b.log.remove_index (0);
            var s = pacman_step (line);
            if (s != null) {
                b.stage = s.stage;
                if (s.stage == 3 && s.package.length > 0) {
                    string v = s.verb == "removing" ? "Removing" : s.verb == "installing" ? "Installing" : "Updating";
                    b.step = "%s %d of %d: %s".printf (v, s.n, s.total, s.package);
                    if (pct < 0) b.pct = (int) (100.0 * (s.n - 1) / s.total);
                } else b.step = STAGES[s.stage] + "…";
            }
        }
        set_status (update_count ());
    }

    private async string? install (Item item, Busy b) {
        Method? m = null;
        if (item.source == Source.CRIMSON_BANNER) m = usable (item, (p) => Environment.find_program_in_path (p));
        else if (item.methods.length > 0) m = item.methods[0];
        if (m == null) return "This computer can't install it.";
        if (m.kind == Method.FLATPAK) return yield flatpak_install (m, (p, l) => progress_to (b, p, l), b.cancel);
        if (m.kind == Method.APPIMAGE) return yield appimage_install (item, m, (p, l) => progress_to (b, p, l), b.cancel);
        if (m.kind == Method.ARCH) return yield pacman_install ({ m.package }, (p, l) => progress_to (b, p, l), b.cancel);
        if (m.kind == Method.AUR) {
            if (yay_program () == null) {
                b.verb = "Setting up yay";
                var e = yield yay_setup ((p, l) => progress_to (b, p, l), b.cancel);
                if (e != null) return "yay couldn't be set up: " + e;
                has_yay = true;
                b.verb = "Building";
                b.pct = -1;
            }
            return yield aur_install ({ m.package }, (p, l) => progress_to (b, p, l), b.cancel);
        }
        if (m.kind == Method.PACMAN) {
            // the first of our programs: [crimson-banner-apps] is added (the password is asked for)
            var e = yield enable_apps_repo ();
            if (e != null) return "the apps repository couldn't be added: " + e;
            return yield pacman_install ({ m.package }, (p, l) => progress_to (b, p, l), b.cancel);
        }
        return "it can't be installed that way";
    }

    private async string? update (Item item, Busy b) {
        if (item == system_item) return yield system_upgrade ((p, l) => progress_to (b, p, l), b.cancel);
        if (item == aur_item) return yield aur_update_all ((p, l) => progress_to (b, p, l), b.cancel);
        if (item.source == Source.AUR) { var pk = pacman_package (item); if (pk != null) return yield aur_install ({ pk }, (p, l) => progress_to (b, p, l), b.cancel); }
        var fp = flatpak_row (item);
        if (fp != null) return yield flatpak_update (fp.id, fp.installation, (p, l) => progress_to (b, p, l), b.cancel);
        var rec = appimage_record (item);
        if (rec != null) {
            Method? m = null;
            foreach (var x in item.methods) if (x.kind == Method.APPIMAGE) m = x;
            if (m == null) { m = new Method (Method.APPIMAGE); m.github = rec.github; }
            var it = new Item ();
            it.source = item.source; it.id = rec.id; it.name = rec.name; it.version = item.version;
            return yield appimage_install (it, m, (p, l) => progress_to (b, p, l), b.cancel);
        }
        // pacman's packages update with the system (Arch has no partial upgrades)
        if (pacman_package (item) != null) return yield system_upgrade ((p, l) => progress_to (b, p, l), b.cancel);
        return "There's no update for it here.";
    }

    private async string? remove (Item item, Busy b) {
        var fp = flatpak_row (item);
        if (fp != null) return yield flatpak_remove (fp.id, fp.installation, b.cancel);
        var rec = appimage_record (item);
        if (rec != null) return appimage_remove (rec);
        var pkg = pacman_package (item);
        if (pkg != null && pacman_here_set.contains (pkg)) return yield pacman_remove ({ pkg }, (p, l) => progress_to (b, p, l), b.cancel);
        return "It isn't installed in a way Software can remove.";
    }

    private void open_item (Item item) {
        var fp = flatpak_row (item);
        if (fp != null) { flatpak_run (fp.id); return; }
        var rec = appimage_record (item);
        if (rec != null) { appimage_run (rec); return; }
        var app = launcher_of (item);
        if (app == null) return;
        try { app.launch (null, get_display ().get_app_launch_context ()); }
        catch (Error e) { report_failure ("%s couldn't be opened".printf (item.name), e.message); }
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
        var err = yield pacman_install ({ "flatpak" }, (p, l) => progress_to (b, p, l), b.cancel);
        busy.remove ("flatpak-itself");
        if (err != null) { report_failure ("Couldn't install Flatpak", err); render (true); return; }
        yield prepare_flathub ();
    }

    /// Flathub added for you and its catalogue fetched, then read.
    private async void prepare_flathub () {
        if (sample || loading_flatpak) return;
        loading_flatpak = true;
        render (true);
        var err = yield flatpak_prepare (null);
        loading_flatpak = false;
        if (err != null) report_failure ("Couldn't complete setup", err);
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
                    if (err == null) tell ("%s is in your Applications folder and the Start menu.".printf (Path.get_basename (path)));
                    else report_failure ("Couldn't add the AppImage", err);
                    if (err == null) apps_changed ();
                    refresh_installed.begin (false, (o3, r3) => { refresh_installed.end (r3); render (true); });
                });
            } catch (Error e) { }
        });
    }

    // ── the updates page: three rows (the system, programs, the AUR), each with its count and its button ──

    private Gtk.Widget updates_page () {
        var col = column ();
        int programs_n = update_count ();
        var top = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 16);
        string? when = checked_at > 0 ? new DateTime.from_unix_local (checked_at / 1000000).format ("%H:%M") : null;
        bool arch_here = discovery.arch.available || sample;
        int all = programs_n + system.length + aur_waiting.length;
        var t = page_title (null, "Updates", updates_summary (when, checking, all, arch_here, system_state));
        t.hexpand = true;
        top.append (t);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.valign = Gtk.Align.END;
        if (programs_n + system.length > 0) actions.append (pill ("Update everything", true, () => update_everything.begin ()));
        actions.append (pill (checking ? "Looking…" : "Check now", false, () => check.begin ()));
        top.append (actions);
        col.append (top);

        // the system
        var sb = busy.lookup (key_of (system_item));
        var sys_note = system_note (arch_here, system_state, system.length, system_verified);
        var sys_rows = new GenericArray<string> ();
        foreach (var u in system) sys_rows.add (u.name + "\t" + u.installed + "  →  " + u.version);
        col.append (update_row ("system", system.length, "The system", sys_note, sb,
            system.length > 0 && sb == null ? "Update the system" : null, () => act.begin (system_item, "Updating"), sys_rows, null));

        // programs
        var waiting = new GenericArray<Item> ();
        foreach (var i in installed) if (own_update (i)) waiting.add (i);
        var prog_rows = new GenericArray<string> ();
        foreach (var i in waiting) prog_rows.add (i.name + "\t" + source_name (i.source).replace ("the ", "") + (i.version != null ? " · " + i.version : ""));
        Busy? pb = null;
        foreach (var i in waiting) { var x = busy.lookup (key_of (i)); if (x != null) pb = x; }
        col.append (update_row ("programs", waiting.length, "Programs",
            waiting.length > 0 ? "Flatpaks, AppImages and Crimson Banner's own, each updated on its own." : "Flatpaks, AppImages and Crimson Banner's own: all up to date.",
            pb, waiting.length > 0 && pb == null ? "Update all" : null, () => update_all.begin (), prog_rows, null));

        // the AUR's: built from scripts nobody reviews, so never part of "Update everything"
        var ab = busy.lookup (key_of (aur_item));
        var aur_rows = new GenericArray<string> ();
        foreach (var u in aur_waiting) aur_rows.add (u.name + "\t" + u.installed + "  →  " + u.version);
        Gtk.Widget? confirm = null;
        if (confirm_aur != null && aur_waiting.length > 0) {
            var c = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            var w = Crimson.muted ("These are built from their new build scripts, which nobody has reviewed, and installed. To read a script first, open the package and choose Review and update.");
            w.wrap = true;
            w.xalign = 0;
            c.append (w);
            var r2 = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            r2.append (pill ("Build and install %d update%s".printf (aur_waiting.length, aur_waiting.length == 1 ? "" : "s"), true,
                () => { confirm_aur = null; act.begin (aur_item, "Updating"); }));
            r2.append (pill ("Not now", false, () => { confirm_aur = null; render (true); }));
            c.append (r2);
            confirm = c;
        }
        col.append (update_row ("aur", aur_waiting.length, "From the AUR",
            aur_waiting.length > 0 ? "Community-built: each new build script is shown before it's built, if you open the package. Not part of Update everything."
            : has_yay || sample ? "Packages built from the AUR, checked with yay: up to date." : "Programs built from the AUR (through yay) are checked here.",
            ab, aur_waiting.length > 0 && ab == null && confirm_aur == null ? "Review and build" : null,
            () => { confirm_aur = aur_item; open_lists.add ("aur"); render (true); }, aur_rows, confirm));
        return col;
    }

    /// One of Updates' rows: its count on the readout, what it is, its button, and, opened, its list; while it's
    /// being updated, the detail of how it's going.
    private Gtk.Widget update_row (string id, int count, string name, string note, Busy? b, string? action, owned Act act,
                                   GenericArray<string> rows, Gtk.Widget? extra) {
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        if (id == "aur" && count > 0) panel.add_css_class ("warn-card");
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        head.append (lcd ({ name == "The system" ? "System" : name == "Programs" ? "Programs" : "AUR" }, { count }, { 2 }));
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        var n = new Gtk.Label (name);
        n.add_css_class ("h2");
        n.xalign = 0;
        words.append (n);
        var w = Crimson.muted (note);
        w.add_css_class ("caption");
        w.wrap = true;
        w.xalign = 0;
        words.append (w);
        head.append (words);
        var btns = new Gtk.Box (narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 8);
        btns.valign = Gtk.Align.CENTER;
        if (rows.length > 0 && b == null) {
            bool open = open_lists.contains (id);
            var s = Crimson.pill (open ? "Hide list" : "Show list");
            s.clicked.connect (() => { if (open) open_lists.remove (id); else open_lists.add (id); render (true); });
            btns.append (s);
        }
        if (action != null) btns.append (pill (action, false, (owned) act));
        head.append (btns);
        panel.append (head);
        if (b != null) {
            panel.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            panel.append (progress_detail (b, id == "system"));
        }
        if (extra != null) panel.append (extra);
        if (b == null && open_lists.contains (id) && rows.length > 0) {
            panel.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            for (int i = 0; i < rows.length && i < 300; i++) {
                var parts = rows[i].split ("\t", 2);
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                var l = new Gtk.Label (parts[0]);
                l.xalign = 0;
                l.hexpand = true;
                l.ellipsize = Pango.EllipsizeMode.END;
                r.append (l);
                if (parts.length > 1) {
                    var v = new Gtk.Label (parts[1]);
                    v.add_css_class ("caption");
                    v.add_css_class ("numeric");
                    r.append (v);
                }
                list.append (r);
            }
            if (rows.length > 300) list.append (Crimson.muted ("and %d more".printf (rows.length - 300)));
            var sc = new Gtk.ScrolledWindow ();
            sc.hscrollbar_policy = Gtk.PolicyType.NEVER;
            sc.propagate_natural_height = true;
            sc.max_content_height = 280;
            sc.child = list;
            panel.append (sc);
        }
        return panel;
    }

    // ── the sample: a few programs from each source, as if the catalogues had been read ──

    private Item sample_item (Source src, string id, string name, string summary, string cat, bool is_installed = false, bool update = false) {
        var i = new Item ();
        i.source = src; i.id = id; i.name = name; i.summary = summary; i.license = "GPL-3.0-or-later";
        i.developer = name + " developers"; i.version = "2.4.1"; i.categories.add (cat);
        i.installed = is_installed; i.installed_version = is_installed ? (update ? "2.3.0" : "2.4.1") : null;
        i.update_available = update; i.homepage = "https://example.invalid/" + id;
        i.installed_where = is_installed ? (src == Source.FLATPAK ? "your account" : "the system (pacman)") : null;
        i.description = summary + ".\n\nA longer description of what it does, how it fits with the rest of the system and who makes it.";
        if (src == Source.FLATPAK) i.app_id = id;
        if (src == Source.CRIMSON_BANNER) {
            // our own apps' pictures, from the tree it was built in
            var tree = Path.build_filename (Config.SOURCE, "..", "apps", id);
            i.icon_path = Path.build_filename (tree, "icon.png");
            i.screenshots.add (Path.build_filename (tree, "screenshot-1.png"));
        }
        var m = new Method (src == Source.FLATPAK ? Method.FLATPAK : src == Source.ARCH ? Method.ARCH : src == Source.AUR ? Method.AUR : src == Source.CRIMSON_BANNER ? Method.PACMAN : Method.APPIMAGE);
        m.package = id;
        if (src == Source.ARCH) { i.repository = "extra"; i.developer = null; i.size = "33.4 MB"; }
        if (src == Source.AUR) { i.votes = 412; i.popularity = 3.18; i.developer = "a-volunteer"; }
        m.url = "https://example.invalid/" + id;
        m.sha256 = string.nfill (64, '0');
        i.methods.add (m);
        return i;
    }

    private Item sample_arch (string pkg, string app_id, string name, string summary, string cat, string[] needs, bool is_installed = false) {
        var i = sample_item (Source.ARCH, pkg, name, summary, cat, is_installed);
        i.app_id = app_id;
        foreach (var n in needs) i.needs.add (n);
        return i;
    }

    private void show_sample (string which) {
        sample = true;
        ours.add (sample_item (Source.CRIMSON_BANNER, "planner", "Planner", "Economic computation for central planning", "Office", true));
        ours.add (sample_item (Source.CRIMSON_BANNER, "council", "Council", "Meetings, motions and minutes", "Office", true));
        ours.add (sample_item (Source.CRIMSON_BANNER, "archive", "People's Archive", "A reading room for books and pamphlets", "Education"));
        ours.add (sample_item (Source.CRIMSON_BANNER, "atlas", "Atlas", "Maps that work without the network", "Science"));
        ours.add (sample_item (Source.CRIMSON_BANNER, "news", "News", "The sites you follow, read without being watched", "Network"));
        ours.add (sample_item (Source.CRIMSON_BANNER, "theater", "Theater Mode", "Films, shows, music, pictures and the web from the couch", "AudioVideo"));
        ours.add (sample_item (Source.CRIMSON_BANNER, "weather", "Weather", "Forecasts for the places you follow", "Utility"));
        arch.add (sample_arch ("gimp", "org.gimp.GIMP", "GNU Image Manipulation Program", "Create images and edit photographs", "Graphics",
            { "babl", "gegl", "gtk3", "lcms2", "libmypaint", "poppler-glib", "libheif", "openexr", "libwmf" }));
        arch.add (sample_arch ("inkscape", "org.inkscape.Inkscape", "Inkscape", "Vector drawing", "Graphics", { "gtkmm3", "poppler-glib", "potrace" }));
        arch.add (sample_arch ("libreoffice-fresh", "org.libreoffice.LibreOffice", "LibreOffice", "The office suite: documents, sheets and slides", "Office", { "hunspell", "icu" }, true));
        arch.add (sample_arch ("vlc", "org.videolan.VLC", "VLC", "Plays every kind of film and music", "AudioVideo", { "ffmpeg", "qt6-base" }));
        arch.add (sample_arch ("okular", "org.kde.okular", "Okular", "Read PDFs and e-books", "Office", { "poppler-qt6" }));
        arch.add (sample_arch ("kdenlive", "org.kde.kdenlive", "Kdenlive", "Video editing", "AudioVideo", { "mlt", "ffmpeg" }));
        var gegl = sample_item (Source.ARCH, "gegl", "gegl", "Graph based image processing framework", "Graphics");
        gegl.license = "LGPL-3.0-or-later"; gegl.version = "0.4.62-1"; gegl.size = "9.40 MB";
        foreach (var n in new string[] { "babl", "json-glib", "libraw" }) gegl.needs.add (n);
        arch_packages.add (gegl);
        arch_packages.add (sample_item (Source.ARCH, "babl", "babl", "Dynamic, any to any, pixel format conversion library", "Graphics"));
        arch_packages.add (sample_item (Source.ARCH, "vim", "vim", "Vi Improved, a highly configurable text editor", "Development"));
        arch_packages.add (sample_item (Source.ARCH, "nano", "nano", "Pico editor clone with enhancements", "Development"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.gimp.GIMP", "GIMP", "Edit photos and make pictures", "Graphics"));
        flatpaks.add (sample_item (Source.FLATPAK, "org.kde.krita", "Krita", "Digital painting", "Graphics", true));
        flatpaks.add (sample_item (Source.FLATPAK, "org.blender.Blender", "Blender", "3D modelling and animation", "Graphics"));
        flatpaks.add (sample_item (Source.FLATPAK, "im.riot.Riot", "Element", "Matrix chat, end to end encrypted", "Network", true, true));
        flatpaks.add (sample_item (Source.FLATPAK, "com.zettlr.Zettlr", "Zettlr", "A Markdown editor for long writing", "Office"));
        var closed = sample_item (Source.FLATPAK, "com.example.StudioPro", "Studio Pro", "A sound editor sold by its maker", "AudioVideo");
        closed.license = "LicenseRef-proprietary";
        flatpaks.add (closed);
        appimages.add (sample_item (Source.APPIMAGE, "Kdenlive", "Kdenlive", "Video editing", "AudioVideo"));
        var zet = sample_item (Source.AUR, "zettlr", "zettlr", "A Markdown editor for the 21st century", "Office");
        aur_found.add (zet);
        aur_words = "editor";
        loaded_arch = true;
        loaded_flatpak = true;
        has_yay = true;
        foreach (var n in new string[] { "babl", "gtk3", "lcms2", "poppler-glib" }) pacman_here_set.add (n);
        regroup ();
        foreach (var list in new GenericArray<Item>[] { ours, arch, flatpaks }) foreach (var i in list) if (i.installed) installed.add (i);
        string[] pk = { "archlinux-contrib", "containerd", "expat", "gmic", "graphicsmagick", "guile", "kirigami-addons" };
        string[] from = { "20261025-1", "2.4.2-1", "2.10.0-1", "4.0.8-1", "1.3.49-4", "3.0.11-1", "1.16.1-1" };
        string[] to = { "20261025-2", "2.4.3-1", "2.11.0-1", "4.1.0-1", "1.3.50-1", "3.0.12-1", "1.16.2-1" };
        for (int i = 0; i < pk.length; i++) { var u = new Crimson.Core.PackageUpdate (); u.name = pk[i]; u.installed = from[i]; u.version = to[i]; system.add (u); }
        var w1 = new Crimson.Core.PackageUpdate (); w1.name = "librewolf"; w1.installed = "145.0-1"; w1.version = "145.0.1-1"; aur_waiting.add (w1);
        var w2 = new Crimson.Core.PackageUpdate (); w2.name = "zettlr"; w2.installed = "3.4.3-1"; w2.version = "3.5.0-1"; aur_waiting.add (w2);
        checked_at = new DateTime.local (2026, 12, 3, 18, 51, 0).to_unix () * 1000000;
        system_state = Crimson.Core.UpdateState.FRESH;
        Program? gimp = null;
        foreach (var p in programs) if (p.name == "GIMP") gimp = p;
        if (which == "narrow") { set_default_size (720, 760); which = "program"; }
        switch (which) {
        case "crimson": place = Place.CRIMSON; break;
        case "categories": place = Place.CATEGORIES; break;
        case "category": place = Place.CATEGORIES; category = "Graphics"; break;
        case "installed": place = Place.INSTALLED; break;
        case "updates": case "updating": place = Place.UPDATES; break;
        default: place = Place.EXPLORE; break;
        }
        if (which == "updating") {
            var b = new Busy ();
            b.verb = "Updating";
            foreach (var l in new string[] { ":: Retrieving packages...", "(43/43) checking package integrity", "( 10/43) upgrading expat",
                                             "( 11/43) upgrading graphicsmagick", "( 12/43) upgrading gmic" }) progress_to (b, -1, l);
            b.pct = 58;
            busy.insert (key_of (system_item), b);
        }
        if (which == "program" || which == "detail") detail = gimp;
        if (which == "busy") {
            detail = gimp;
            var b = new Busy ();
            b.verb = "Installing";
            progress_to (b, 42, "downloading gimp-3.0.4-1-x86_64.pkg.tar.zst...");
            busy.insert (key_of (gimp.suggested), b);
        }
        if (which == "package") { detail = gimp; package_page_of = gegl; }
        if (which == "not-free") foreach (var p in programs) if (p.name == "Studio Pro") detail = p;
        if (which == "aur-detail") foreach (var p in programs) if (p.name == "Zettlr") { detail = p; chosen.insert (p.key, p.offers.length - 1); }
        if (which == "review") {
            var rv = new Review (zet, "Installing");
            rv.loading = false;
            var sc = new Script ();
            sc.name = "zettlr"; sc.why = "The program";
            sc.text = "pkgname=zettlr\npkgver=3.5.0\npkgrel=1\npkgdesc='A Markdown editor for the 21st century'\narch=('x86_64')\nurl='https://www.zettlr.com'\nlicense=('GPL-3.0-or-later')\ndepends=('electron37' 'pandoc-cli')\nmakedepends=('git' 'nodejs' 'yarn')\nsource=(\"git+https://github.com/Zettlr/Zettlr.git#tag=v$pkgver\")\n\nbuild() {\n  cd Zettlr\n  yarn install --immutable\n  yarn package:linux-x64\n}\n";
            rv.scripts.add (sc);
            var dep = new Script ();
            dep.name = "electron37-bin"; dep.why = "Needed by zettlr"; dep.text = "pkgname=electron37-bin\n";
            rv.scripts.add (dep);
            review = rv;
        }
        if (which == "search") { search.text = "editor"; return; }
        render ();
    }
}

}
