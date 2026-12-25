// SPDX-License-Identifier: GPL-3.0-or-later
// The window: the places along the top, the marquee, the walls under it, and what comes over them (a film, a site,
// pictures, a list, the keyboard). Every press, from a keyboard, a remote or a gamepad, comes through act ().
namespace Theater {

public enum Place { HOME, FILMS, SHOWS, MUSIC, PICTURES, WEB, SETTINGS }
private const string[] PLACE_NAMES = { "Home", "Films", "Shows", "Music", "Pictures", "Web" };

public class TheaterWindow : Gtk.ApplicationWindow, Deck {
    public Library library = new Library ();
    public GenericArray<Utility.Album> albums = new GenericArray<Utility.Album> ();
    public GenericArray<PictureFolder> picture_folders = new GenericArray<PictureFolder> ();
    public GenericArray<SiteGroup> directory = new GenericArray<SiteGroup> ();
    public Choices choices;
    public Couch couch;
    public SitePictures site_pictures = new SitePictures ();
    public Utility.DiscWatch drives = new Utility.DiscWatch ();
    public bool sample;
    /// The folders are being read.
    public bool looking;

    private Pages pages;
    private Gtk.Stack screens = new Gtk.Stack ();            // front, film, pictures, web
    private Gtk.Overlay over = new Gtk.Overlay ();
    private Gtk.Box places = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private GenericArray<Gtk.Button> place_keys = new GenericArray<Gtk.Button> ();
    private Gtk.Label clock = new Gtk.Label ("");
    private Gtk.Label playing_words = new Gtk.Label ("");
    private Marquee marquee = new Marquee ();
    private Room room;                                      // the lit wall behind the front
    private Frost? frost;                                   // what's seen through a list's or the keyboard's glass
    private Gtk.Stack walls = new Gtk.Stack ();
    private Gtk.Box legend = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Label toast = new Gtk.Label ("");
    private uint toast_hide;
    private Gtk.Box dark = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);   // the house lights, going down
    private FilmScreen film = new FilmScreen ();
    private PictureScreen pictures = new PictureScreen ();

    private GenericArray<Page> trail = new GenericArray<Page> ();       // the place, then the pages gone into
    private Place here = Place.HOME;
    private HashTable<string, int> left_rows = new HashTable<string, int> (str_hash, str_equal);
    private HashTable<string, int> left_tiles = new HashTable<string, int> (str_hash, str_equal);
    private Sheet? sheet;
    private Gtk.Widget? before_sheet;
    private bool pad_used;
    private Gamepads pads;

    private Player? player;
    private Mpris? mpris;
    private Utility.VideoMemory memory = new Utility.VideoMemory (Utility.VideoMemory.default_file ());
    private string? film_path;
    private string film_title = "";
    private Show? film_show;
    private Utility.PlayQueue queue = new Utility.PlayQueue ();
    private Utility.Album? album;
    private uint awake;

    public Utility.Track? song { get { return film_path == null && album != null ? queue.playing : null; } }

    public TheaterWindow (Gtk.Application app, Choices choices, bool sample) {
        Object (application: app, title: "Theater Mode");
        this.choices = choices;
        this.sample = sample;
        pages = new Pages (this);
        notify["focus-widget"].connect (move_ring);
        add_css_class ("theater");
        add_css_class ("deck-look");
        set_default_size (1280, 720);
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        // a dark room, whatever the theme
        Crimson.Theme.apply_mode (Crimson.Mode.DARK, accent);
        if (!sample) Crimson.Theme.follow ();
        Crimson.Theme.set_high_contrast (Crimson.Theme.high_contrast_from_settings ());
        marquee.set_ink (accent);
        Crimson.Theme.follower.accent_changed.connect (() => {
            marquee.set_ink (Crimson.Theme.accent);
            couch.accent = Crimson.Theme.accent;
        });
        try { directory = read_directory ((string) resources_lookup_data ("/org/redstaros/Theater/sites.json", ResourceLookupFlags.NONE).get_data ()); }
        catch (Error e) { warning ("theater: the directory of sites: %s", e.message); }
        if (!sample) {
            memory.load ();
            if (!choices.load ()) choices.start_wall (directory);
        }

        couch = new Couch (sample);
        couch.page_size = choices.page_size;
        couch.accent = accent;
        couch.left.connect (() => { show_front (); refresh (); });
        couch.sites_changed.connect (() => { if (showing_front ()) refresh (); });
        couch.cursor = choices.cursor;
        couch.steer_chosen.connect (steer_with);
        couch.pictured.connect ((host, urls) => { if (choices.site_pictures) site_pictures.from_page.begin (host, urls); });
        choices.added.connect (ask_for_pictures);
        couch.notice.connect ((w) => notice (w));
        couch.ask_options.connect ((t, b, o, at) => ask_list (t, b, o, at));
        couch.ask_text.connect ((a) => ask_text (a));
        couch.address_wanted.connect ((then) => ask_address ("Go to", "Go", (t) => then.call (t)));
        couch.on_wall.connect ((url) => choices.on_wall (url) != null);
        couch.on_wall_host.connect ((host) => { foreach (var s in choices.sites) if (site_host (s.url) == host) return true; return false; });
        couch.wall_toggled.connect ((s) => choices.toggle (choices.on_wall (s.url) ?? s));
        couch.size_chosen.connect ((s) => { choices.page_size = s; choices.save (); });

        build (accent);
        if (!sample) start_player ();
        film.pressed.connect ((x, y) => { if (in_disc_menu ()) player.dvd.point_on (film.picture, x, y, true); else act (Action.OK); });
        film.pointed.connect ((x, y) => { if (in_disc_menu ()) player.dvd.point_on (film.picture, x, y, false); });
        drives.changed.connect (discs_changed);
        if (!sample) drives.start.begin ();
        film.seek_to.connect ((ms) => { if (player != null) player.seek_to (ms); });
        pictures.changed.connect ((on) => keep_awake (on));

        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect (key);
        keys.key_released.connect ((value) => couch.hold (arrow_of (value), false));
        ((Gtk.Widget) this).add_controller (keys);
        notify["is-active"].connect (() => { if (!is_active) couch.let_go (); });
        pads = new Gamepads ((a) => { if (is_active) { saw_pad (true); act (a); } }, stick);
        pads.stick_points_now.connect (() => pointing);
        if (!sample) pads.start ();
        Timeout.add (1000, () => { tick (); return Source.CONTINUE; });
        close_request.connect (() => { stop_film (false); choices.save (); drives.stop (); if (player != null) player.stop (); return false; });
    }

    // ── building ──

    /// The ring goes to what has the window's focus, and the marquee names it. (Not GTK's :focus or has-focus: those go
    /// out while another window is in front, and a remote's next press should still show where it starts.)
    private weak Gtk.Widget? ringed;
    private void move_ring () {
        var w = focus_widget;
        if (w == ringed) return;
        if (ringed != null) ringed.remove_css_class ("here");
        ringed = w;
        if (w == null) return;
        w.add_css_class ("here");
        for (int i = 0; i < place_keys.length; i++) if (place_keys[i] == w) {
            if (i < PLACE_NAMES.length) place_words (i); else say (w.tooltip_text, "", "");
            return;
        }
        var wall = (Wall?) w.get_ancestor (typeof (Wall));
        if (wall != null && w is Tile) wall.pointed ((Tile) w);
    }

    private void build (string accent) {
        var front = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        front.add_css_class ("front");
        var head = new Gtk.CenterBox ();
        head.add_css_class ("head");
        places.add_css_class ("places");
        places.add_css_class ("pane");
        foreach (var n in PLACE_NAMES) {
            var k = new Gtk.Button.with_label (n);
            k.add_css_class ("place");
            int i = (int) place_keys.length;
            k.clicked.connect (() => { place ((Place) i); enter_wall (); });
            place_keys.add (k);
            places.append (k);
        }
        head.start_widget = places;
        var right = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        right.add_css_class ("head-right");
        var tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        tools.add_css_class ("places");
        tools.add_css_class ("pane");
        playing_words.add_css_class ("playing-words");
        playing_words.ellipsize = Pango.EllipsizeMode.END;
        playing_words.max_width_chars = 26;
        right.append (playing_words);
        add_icon_key (tools, "system-search-symbolic", "Search", () => search ());
        add_icon_key (tools, "emblem-system-symbolic", "Settings", () => { place (Place.SETTINGS); enter_wall (); });
        add_icon_key (tools, "system-shutdown-symbolic", "Leave Theater Mode", () => leaving ());
        clock.add_css_class ("head-clock");
        tools.append (clock);
        right.append (tools);
        head.end_widget = right;
        front.append (head);
        marquee.add_css_class ("over-door");
        front.append (marquee);
        walls.vexpand = true;
        front.append (walls);
        legend.add_css_class ("legend");
        front.append (legend);

        room = new Room (front);
        room.light (new Lamp.from_colour (accent));
        screens.add_named (room, "front");
        screens.add_named (film, "film");
        screens.add_named (pictures, "pictures");
        screens.add_named (couch, "web");
        over.child = screens;
        dark.add_css_class ("dark");
        dark.can_target = false;
        dark.opacity = 0;
        over.add_overlay (dark);
        toast.add_css_class ("toast-line");
        toast.add_css_class ("pane");
        toast.add_css_class ("solid");
        toast.halign = Gtk.Align.CENTER;
        toast.valign = Gtk.Align.END;
        toast.visible = false;
        toast.can_target = false;
        toast.accessible_role = Gtk.AccessibleRole.ALERT;
        over.add_overlay (toast);
        child = over;
        lay_legend ();
    }

    private void add_icon_key (Gtk.Box box, string icon, string name, owned Done then) {
        var k = new Gtk.Button ();
        var i = new Gtk.Image.from_icon_name (icon);
        i.add_css_class ("place-icon");
        k.child = i;
        k.add_css_class ("place");
        k.add_css_class ("round");
        k.tooltip_text = name;
        k.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        Done act = (owned) then;
        k.clicked.connect (() => act ());
        place_keys.add (k);
        box.append (k);
    }

    /// The measures are the screen's: made again when that changes.
    protected override void size_allocate (int w, int h, int baseline) {
        base.size_allocate (w, h, baseline);
        int sw = w, sh = h;
        if (sw == seen_w && sh == seen_h) return;
        seen_w = sw;
        seen_h = sh;
        Idle.add (() => {
            if (Look.fit (seen_w, seen_h)) { lay_legend (); marquee.queue_resize (); couch.sized (); if (trail.length > 0) refresh (); }
            return Source.REMOVE;
        });
    }
    private int seen_w;
    private int seen_h;

    /// What the keys do, with the names of the one in the person's hand.
    private void lay_legend () {
        var t = trail.length > 0 ? trail[trail.length - 1].wall.chosen : null;
        var back = trail.length > 1 ? "Back" : "Places";
        string[,] open = { { pad_used ? "A" : "Enter", "Open" }, { pad_used ? "B" : "Esc", back }, { pad_used ? "LB RB" : "Page up, Page down", "Next place" } };
        string[,] more = { { open[0, 0], open[0, 1] }, { open[1, 0], open[1, 1] }, { pad_used ? "☰" : "Menu", "Options" }, { open[2, 0], open[2, 1] } };
        lay_caps (legend, t != null && t.has_options ? more : open);
    }

    private void saw_pad (bool pad) { if (pad == pad_used) return; pad_used = pad; lay_legend (); if (sheet is KeyboardSheet) ((KeyboardSheet) sheet).hints (pad); }

    private void say (string title, string line, string detail) { marquee.show_words (title, line, detail); }

    private void place_words (int i) {
        string line = "";
        switch (i) {
        case Place.FILMS: line = count (library.films.length + library.others.length, "film", "films"); break;
        case Place.SHOWS: line = count (library.shows.length, "show", "shows"); break;
        case Place.MUSIC: line = count (albums.length, "album", "albums"); break;
        case Place.PICTURES: line = count (picture_folders.length, "folder", "folders"); break;
        case Place.WEB: line = count (choices.sites.length, "site", "sites") + " on the wall"; break;
        default: break;
        }
        say (i == 0 ? "Theater Mode" : PLACE_NAMES[i], line, "");
    }
    private static string count (int n, string one, string many) { return n == 0 ? "No %s yet".printf (many) : how_many (n, one, many); }

    // ── going about ──

    public void begin () { place (Place.HOME); enter_wall (); }

    private Page page_of (Place p) {
        switch (p) {
        case Place.FILMS: return pages.films ();
        case Place.SHOWS: return pages.shows ();
        case Place.MUSIC: return pages.music ();
        case Place.PICTURES: return pages.pictures ();
        case Place.WEB: return pages.web ();
        case Place.SETTINGS: return pages.settings ();
        default: return pages.home ();
        }
    }

    public void place (Place p) {
        keep_place ();
        here = p;
        trail = new GenericArray<Page> ();
        for (int i = 0; i < place_keys.length; i++) if (i == (p == Place.SETTINGS ? 7 : (int) p)) place_keys[i].add_css_class ("on"); else place_keys[i].remove_css_class ("on");
        show_page (page_of (p));
    }

    /// Into a page from another.
    public void go (Page p) { keep_place (); show_page (p); enter_wall (); }

    private void show_page (Page p) {
        trail.add (p);
        say (p.title, p.line, "");      // (first: the ring may already be on one of its tiles once it's up)
        put_up (p);
    }

    private void put_up (Page p) {
        p.wall.choice.connect ((t) => {
            say (t.title, t.line, t.detail);
            if (t.lamp != null) room.light (t.lamp);
            lay_legend ();
        });
        var was = walls.visible_child;
        walls.add_child (p.widget);
        walls.visible_child = p.widget;
        if (was != null) walls.remove (was);
        lay_legend ();
    }

    /// Notes where a page was left, so going back to it is going back there.
    private void keep_place () {
        if (trail.length == 0) return;
        var p = trail[trail.length - 1];
        if (p.wall.chosen == null) return;
        int r, t;
        p.wall.place (out r, out t);
        left_rows.insert (p.id, r);
        left_tiles.insert (p.id, t);
    }
    /// Where a page starts, when it hasn't been to before.
    public void start_at (Page p, int row, int tile) { if (!left_rows.contains (p.id)) { left_rows.insert (p.id, row); left_tiles.insert (p.id, tile); } }

    private bool enter_wall () {
        if (trail.length == 0) return false;
        var p = trail[trail.length - 1];
        bool ok = left_rows.contains (p.id) ? p.wall.enter (left_rows.lookup (p.id), left_tiles.lookup (p.id)) : p.wall.enter (0, -1);
        if (!ok) enter_places ();
        return ok;
    }
    private void enter_places () { place_keys[here == Place.SETTINGS ? 7 : (int) here].grab_focus (); }
    private bool in_places () { foreach (var k in place_keys) if (k == ringed) return true; return false; }

    /// The page again, with what's changed.
    public void refresh () {
        if (trail.length == 0) return;
        bool top = in_places ();
        keep_place ();
        var now = trail[trail.length - 1];
        Page? again = null;
        if (trail.length == 1) again = page_of (here);
        else if (now.id == "directory") again = null;
        else if (now.id == "folders") again = pages.folders ();
        else if (now.id.has_prefix ("show ")) { foreach (var s in library.shows) if ("show " + s.title == now.id) again = pages.show_page (s); }
        else if (now.id.has_prefix ("album ")) { foreach (var a in albums) if ("album " + a.key == now.id) again = pages.album_page (a); }
        else if (now.id.has_prefix ("found ")) again = pages.found (now.id.substring (6));
        if (again == null) return;
        trail[trail.length - 1] = again;
        put_up (again);
        if (sheet != null || !showing_front ()) { pending_enter = !top; return; }
        if (!top) enter_wall ();
    }
    private bool pending_enter;

    private bool back () {
        if (trail.length <= 1) return false;
        trail.remove_index (trail.length - 1);
        var id = trail[trail.length - 1].id;
        // made again: what was done on the page left may show on it
        if (trail.length == 1) trail[0] = page_of (here);
        var p = trail[trail.length - 1];
        put_up (p);
        say (p.title, p.line, "");
        p.id = id;
        enter_wall ();
        return true;
    }

    private bool showing_front () { return screens.visible_child_name == "front"; }

    private void show_front () {
        screens.visible_child_name = "front";
        dark.opacity = 0;
        marquee.light = 1;
        set_cursor (null);
        pending_enter = false;
        enter_wall ();
    }

    // ── presses ──

    private bool key (uint value, uint code, Gdk.ModifierType state) {
        bool control = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
        if (control && value == Gdk.Key.q) { close (); return true; }
        if (value == Gdk.Key.F11) { if (is_fullscreen ()) unfullscreen (); else fullscreen (); return true; }
        saw_pad (false);
        if (sheet is KeyboardSheet && ((KeyboardSheet) sheet).key (value, state)) return true;
        bool page = screens.visible_child_name == "web" && sheet == null;
        if (page && (control || (state & Gdk.ModifierType.ALT_MASK) != 0)) return false;
        // someone typing on a real keyboard into a box the page has ready; the arrows and the rest stay the couch's
        if (page && couch.in_box) {
            unichar c = Gdk.keyval_to_unicode (value);
            if (value == Gdk.Key.BackSpace) { couch.write ("\b"); return true; }
            if (c > 0x20 && c != 0x7f) { couch.write (c.to_string ()); return true; }
        }
        var a = arrow_of (value);
        if (page && a != Action.NONE && couch.cursor) { couch.hold (a, true); return true; }
        switch (value) {
        case Gdk.Key.Return: case Gdk.Key.KP_Enter: case Gdk.Key.Select: a = Action.OK; break;
        case Gdk.Key.Escape: case Gdk.Key.Back: case Gdk.Key.Cancel: a = Action.BACK; break;
        case Gdk.Key.BackSpace: if (!page) a = Action.BACK; break;
        case Gdk.Key.Menu: case Gdk.Key.F10: a = Action.OPTIONS; break;
        case Gdk.Key.Home: case Gdk.Key.HomePage: a = Action.HOME; break;
        case Gdk.Key.space: a = showing_front () && player_idle () ? Action.OK : Action.PLAY; break;
        case Gdk.Key.AudioPlay: case Gdk.Key.AudioPause: a = Action.PLAY; break;
        case Gdk.Key.Page_Up: case Gdk.Key.AudioPrev: a = Action.PREVIOUS; break;
        case Gdk.Key.Page_Down: case Gdk.Key.AudioNext: a = Action.NEXT; break;
        case Gdk.Key.Search: case Gdk.Key.slash: a = Action.SEARCH; break;
        default: break;
        }
        if (a == Action.NONE) return false;
        act (a);
        return true;
    }

    private static Action arrow_of (uint value) {
        switch (value) {
        case Gdk.Key.Up: case Gdk.Key.KP_Up: return Action.UP;
        case Gdk.Key.Down: case Gdk.Key.KP_Down: return Action.DOWN;
        case Gdk.Key.Left: case Gdk.Key.KP_Left: return Action.LEFT;
        case Gdk.Key.Right: case Gdk.Key.KP_Right: return Action.RIGHT;
        default: return Action.NONE;
        }
    }

    /// The sticks, thirty times a second while they're pushed.
    private void stick (Pad pad) {
        if (!is_active) return;
        saw_pad (true);
        if (screens.visible_child_name == "web" && sheet == null) {
            if (pad.left_x != 0 || pad.left_y != 0) couch.point (pad.left_x * 26, pad.left_y * 26);
            if (pad.right_y != 0) couch.scroll (pad.right_y * 40);
        }
    }

    public bool pointing { get { return screens.visible_child_name == "web" && sheet == null; } }

    public void act (Action a) {
        if (sheet != null) { sheet.act (a); return; }
        switch (screens.visible_child_name) {
        case "film": act_film (a); return;
        case "pictures":
            switch (a) {
            case Action.LEFT: case Action.PREVIOUS: pictures.step (-1); break;
            case Action.RIGHT: case Action.NEXT: pictures.step (1); break;
            case Action.OK: case Action.PLAY: pictures.set_slideshow (!pictures.slideshow); break;
            case Action.BACK: case Action.HOME: pictures.close (); show_front (); break;
            default: break;
            }
            return;
        case "web": couch.act (a); return;
        }
        var p = trail[trail.length - 1];
        bool top = in_places ();
        if (top) {
            int i = 0;
            while (i < place_keys.length && place_keys[i] != ringed) i++;
            switch (a) {
            case Action.LEFT: if (i > 0) place_keys[i - 1].grab_focus (); return;
            case Action.RIGHT: if (i + 1 < place_keys.length) place_keys[i + 1].grab_focus (); return;
            case Action.OK: place_keys[i].clicked (); return;
            case Action.DOWN: if (i < PLACE_NAMES.length && i != here) place_keys[i].clicked (); else enter_wall (); return;
            case Action.BACK: if (here != Place.HOME) { place (Place.HOME); place_keys[0].grab_focus (); } else leaving (); return;
            default: break;
            }
        }
        switch (a) {
        case Action.UP: if (!p.wall.move (a)) { keep_place (); enter_places (); } break;
        case Action.DOWN: case Action.LEFT: case Action.RIGHT: p.wall.move (a); break;
        case Action.OK: if (p.wall.chosen != null) p.wall.chosen.clicked (); break;
        case Action.OPTIONS: if (p.wall.chosen != null && p.wall.chosen.has_options) p.wall.chosen.options (); break;
        case Action.BACK: if (!back ()) { keep_place (); enter_places (); } break;
        case Action.HOME: place (Place.HOME); enter_wall (); break;
        case Action.PLAY: if (song != null) player.play_pause (); else if (p.wall.chosen != null) p.wall.chosen.clicked (); break;
        case Action.PREVIOUS: case Action.NEXT:
            int n = PLACE_NAMES.length, now = here == Place.SETTINGS ? 0 : (int) here;
            place ((Place) ((now + (a == Action.NEXT ? 1 : n - 1)) % n));
            enter_wall ();
            break;
        case Action.SEARCH: search (); break;
        default: break;
        }
    }

    // ── what comes over ──

    private void put_over (Sheet s) {
        if (sheet != null) take_down ();
        couch.let_go ();
        before_sheet = focus_widget;
        sheet = s;
        couch.covered = true;
        frost = new Frost (screens, s);
        over.add_overlay (frost);
        over.add_overlay (s);
        s.gone.connect (() => { if (sheet == s) take_down (); });
    }
    private void take_down () {
        var s = sheet;
        sheet = null;
        couch.covered = false;
        over.remove_overlay (s);
        over.remove_overlay (frost);
        frost = null;
        couch.options_gone ();
        if (pending_enter && showing_front ()) { pending_enter = false; enter_wall (); }
        else if (before_sheet != null && before_sheet.get_root () != null) before_sheet.grab_focus ();
        else if (showing_front ()) enter_wall ();
        before_sheet = null;
    }

    public void ask_list (string title, string? body, GenericArray<Option> options, int at = 0) { put_over (new ListSheet (title, body, options, at)); }
    public void ask_text (Asked a) { put_over (new KeyboardSheet (a, pad_used)); }

    /// An address, or words to search the web for: the sites already known are offered.
    public void ask_address (string prompt, string done_word, owned Typed then) {
        var a = new Asked (prompt, done_word, (owned) then);
        a.kind = Kind.ADDRESS;
        a.hint = "example.org";
        a.guesses = new Guesses ();
        a.guesses.at_once = true;
        foreach (var o in couch.open_sites) a.guesses.add (o.name, o.site.url, o.host);
        foreach (var s in choices.sites) a.guesses.add (s.title, s.url, site_host (s.url));
        foreach (var g in directory) foreach (var s in g.sites) a.guesses.add (s.title, s.url, site_host (s.url));
        if (!sample) {
            couch.online.refresh ();
            foreach (unowned var l in couch.online.bookmarks ()) if (l.url != null && web_address (l.url)) a.guesses.add (l.title ?? "", l.url, site_host (l.url));
        }
        ask_text (a);
    }

    public void notice (string words) {
        toast.label = words;
        toast.visible = true;
        if (toast_hide != 0) Source.remove (toast_hide);
        toast_hide = Timeout.add (4500, () => { toast_hide = 0; toast.visible = false; return Source.REMOVE; });
    }

    public void search () {
        var a = new Asked ("Search films, shows, music and sites", "Search", (t) => {
            if (t == null || t.strip () == "") return;
            keep_place ();
            if (!showing_front ()) show_front ();
            go (pages.found (t.strip ()));
        });
        a.guesses = new Guesses ();
        foreach (var f in library.films) a.guesses.add (f.title, f.title);
        foreach (var s in library.shows) a.guesses.add (s.title, s.title);
        foreach (var m in albums) { a.guesses.add (m.title, m.title); a.guesses.add (m.artist, m.artist); }
        foreach (var s in choices.sites) a.guesses.add (s.title, s.title);
        foreach (var f in library.others) a.guesses.add (f.title, f.title);
        ask_text (a);
    }

    private void leaving () {
        var list = new GenericArray<Option> ();
        list.add (new Option ("Leave Theater Mode", () => close (), "To the desktop"));
        list.add (new Option ("Sleep", () => power ("suspend")));
        list.add (new Option ("Shut down", () => {
            var sure = new GenericArray<Option> ();
            sure.add (new Option ("Shut down", () => power ("poweroff")));
            sure.add (new Option ("Cancel", () => { }));
            ask_list ("Shut down this computer?", "Anything open on the desktop closes, saved or not.", sure, 1);
        }));
        list.add (new Option ("Stay", () => { }));
        ask_list ("Theater Mode", null, list);
    }
    private void power (string what) {
        if (sample) return;
        if (what == "suspend" && player != null && player.playing) player.play_pause ();
        try { new Subprocess (SubprocessFlags.NONE, "systemctl", what); } catch (Error e) { notice ("This computer wouldn't do that: %s".printf (e.message)); }
    }

    // ── the folders ──

    public void look_again () {
        if (looking || sample) return;
        looking = true;
        var folders = choices.folders ();
        new Thread<void> ("library", () => {
            var l = Library.read (folders);
            var a = Utility.group_albums (Utility.music_files_in (Utility.music_folder ()));
            var p = PictureFolder.read (home_folder (UserDirectory.PICTURES, "Pictures"));
            Idle.add (() => {
                looking = false;
                library = l;
                albums = a;
                picture_folders = p;
                refresh ();
                return Source.REMOVE;
            });
        });
        if (trail.length > 0) refresh ();
    }

    // ── where films were left: Video's own notes (video.json) ──

    private Utility.Resume? resume (string path) { foreach (var r in memory.places) if (r.path == path) return r; return null; }
    public GenericArray<Utility.Resume> begun (int most) { return sample ? memory.places : memory.recent (most); }
    public int64 begun_when (string path) { var r = resume (path); return r != null ? r.when : 0; }
    public double share_seen (string path) { var r = resume (path); return r != null && r.length > 0 ? (double) r.position / r.length : 0; }
    /// "41 min in, 1 h 52 min left".
    public string? left_at (string path) {
        var r = resume (path);
        if (r == null) return null;
        return r.length > 0 ? Utility.video_total_text (r.length - r.position) + " left" : Utility.video_total_text (r.position) + " in";
    }
    public void sample_begun (string path, int64 position, int64 length) { memory.remember (path, position, length, 1797689700); }

    /// Video may have written there since, so it's read again before each change.
    private void change_memory (Done change) {
        if (!sample) { memory = new Utility.VideoMemory (memory.file); memory.load (); }
        change ();
        if (!sample) memory.save ();
    }
    public void forget (string path) { change_memory (() => memory.forget (path)); refresh (); }

    // ── films ──

    private void start_player () {
        player = new Player ();
        if (player.problem != null) { notice (player.problem); return; }
        if (player.paintable != null) film.picture.paintable = player.paintable;
        player.frame.connect ((t) => { if (film_path != null) film.picture.paintable = t; });
        player.ended.connect (ended);
        player.failed.connect ((why) => {
            if (film_path != null) {
                bool dvd = player.dvd != null;
                stop_film (false);
                notice ("This %s can't be played: %s".printf (dvd ? "DVD" : "film", why));
            } else if (album != null) { var t = queue.after_failure (); if (t != null) play_song (t); else stop_music (); }
        });
        player.changed.connect (() => { tick (); if (player.playing) queue.played (); });
        player.tracks.connect (() => { if (player.dvd == null) player.subtitles_on = memory.subtitles; else disc_moved (); });
        player.lacking.connect ((what) => notice (what));
        player.set_volume (volume, false);
        mpris = new Mpris (this, "Theater Mode", "crimson-theater");
    }

    public void play_episode (Show s, Episode e, bool from_start = false) {
        play_film (e.path, e.label (), "%s, %s".printf (s.title, e.place ().down ()), from_start);
        film_show = s;
    }

    public void play_film (string path, string title, string sub, bool from_start = false) {
        if (sample) return;
        if (player == null || player.problem != null) { notice (player != null ? player.problem : "GStreamer isn't installed."); return; }
        if (!FileUtils.test (path, FileTest.EXISTS)) { notice ("%s isn't there any more. Is its drive connected?".printf (title)); return; }
        change_memory (() => { });
        stop_music ();
        couch.hush ();
        keep_place ();
        film_path = path;
        film_title = title;
        film_show = null;
        offered = false;
        film.begin (title, sub);
        if (player.paintable == null) film.picture.paintable = null;
        player.rate = 1.0;
        player.pictures = true;
        player.open (path, from_start ? 0 : memory.start_at (path));
        keep_awake (true);
        lights_down ();
    }

    /// The marquee goes out, then the room, then the film is there. The one thing that moves by itself.
    private void lights_down () {
        if (!Look.moves () || !showing_front ()) { screens.visible_child_name = "film"; dark.opacity = 0; return; }
        int64 began = 0;
        add_tick_callback ((w, c) => {
            if (began == 0) began = c.get_frame_time ();
            double t = (c.get_frame_time () - began) / 1000000.0;
            if (film_path == null) { dark.opacity = 0; marquee.light = 1; return Source.REMOVE; }
            marquee.light = double.max (0, 1 - t / 0.35);
            dark.opacity = t < 0.6 ? ((t - 0.2) / 0.4).clamp (0, 1) : (1 - (t - 0.7) / 0.4).clamp (0, 1);
            if (t >= 0.6 && showing_front ()) screens.visible_child_name = "film";
            return t < 1.1 ? Source.CONTINUE : Source.REMOVE;
        });
    }

    // ── DVDs ──

    private bool in_disc_menu () { return film_path != null && player != null && player.dvd != null && player.dvd.in_menu; }

    /// Into the disc's menu, or out of it.
    private void disc_moved () {
        if (film.menu == player.dvd.in_menu) return;
        film.menu = player.dvd.in_menu;
        film.show_foot ();                  // (which its menu keeps down)
    }

    private void discs_changed () {
        if (film_path != null && film_path.has_prefix ("/dev/")) {
            bool there = false;
            foreach (var d in drives.discs) if (d.device == film_path) there = true;
            if (!there) { stop_film (false); return; }
        }
        if (trail.length > 0 && here == Place.HOME) refresh ();
    }

    public async void eject (string device) {
        if (film_path == device) stop_film (false);
        try { yield drives.eject (device); } catch (Error e) { notice ("The disc couldn't be taken out: %s".printf (e.message)); }
    }

    private void keep_film_place () {
        if (film_path == null || player == null || player.dvd != null) return;
        var path = film_path;
        int64 at = player.position_ms (), all = player.length_ms;
        if (all <= 0) return;
        change_memory (() => memory.remember (path, at, all, new DateTime.now_utc ().to_unix ()));
    }

    private void stop_film (bool finished) {
        if (film_path == null) return;
        if (finished) { var p = film_path; change_memory (() => memory.forget (p)); } else keep_film_place ();
        film_path = null;
        player.stop ();
        keep_awake (false);
        show_front ();
        refresh ();
    }

    private Episode? next_episode () { return film_show != null && film_path != null ? film_show.after (film_path) : null; }

    private void ended () {
        if (film_path != null) {
            var s = film_show;
            var n = next_episode ();
            if (n == null) { stop_film (true); return; }
            var p = film_path;
            change_memory (() => memory.forget (p));
            film_path = null;
            play_episode (s, n);
            return;
        }
        if (album == null) return;
        var t = queue.after_end ();
        if (t != null) play_song (t); else stop_music ();
    }

    private bool offered;

    private void act_film (Action a) {
        if (player.dvd != null && act_dvd (a)) return;
        switch (a) {
        case Action.OK: case Action.PLAY: player.play_pause (); film.show_foot (); break;
        case Action.LEFT: skip (-10); break;
        case Action.RIGHT: skip (10); break;
        case Action.PREVIOUS: skip (-300); break;
        case Action.NEXT: if (next_episode () != null) { var s = film_show; var n = next_episode (); keep_film_place (); play_episode (s, n); } else skip (300); break;
        case Action.UP: film.show_foot (); break;
        case Action.DOWN: if (film.foot_shown) film.hide_foot (); else film.show_foot (); break;
        case Action.OPTIONS: film_options (); break;
        case Action.BACK: case Action.HOME: stop_film (false); break;
        default: break;
        }
    }
    /// What's a DVD's own: its menu's buttons, and its chapters.
    private bool act_dvd (Action a) {
        if (!player.dvd.in_menu) {
            if (a != Action.PREVIOUS && a != Action.NEXT) return false;
            player.dvd.step_chapter (a == Action.NEXT ? 1 : -1);
            film.show_foot ();
            return true;
        }
        switch (a) {
        case Action.UP: player.dvd.press (Gst.Video.NavigationCommand.UP); return true;
        case Action.DOWN: player.dvd.press (Gst.Video.NavigationCommand.DOWN); return true;
        case Action.LEFT: player.dvd.press (Gst.Video.NavigationCommand.LEFT); return true;
        case Action.RIGHT: player.dvd.press (Gst.Video.NavigationCommand.RIGHT); return true;
        case Action.OK: player.dvd.press (Gst.Video.NavigationCommand.ACTIVATE); return true;
        case Action.PREVIOUS: case Action.NEXT: return true;
        default: return false;
        }
    }
    private void skip (int seconds) {
        // presses while a skip is on its way add to it
        int64 from = skip_until > get_monotonic_time () ? skip_to : player.position_ms ();
        skip_to = Utility.clamp_int64 (from + seconds * 1000, 0, int64.max (0, player.length_ms - 1000));
        skip_until = get_monotonic_time () + 700000;
        player.seek_to (skip_to);
        film.progress (skip_to, player.length_ms, player.playing);
        film.show_foot ();
    }
    private int64 skip_to;
    private int64 skip_until;

    private void film_options () {
        var list = new GenericArray<Option> ();
        int subs = player.count ("text"), sounds = player.count ("audio");
        if (player.dvd != null && !player.dvd.in_menu) list.add (new Option ("Disc menu", () => player.dvd.menu (),
            player.dvd.chapters > 1 ? "Chapter %d of %d".printf (player.dvd.chapter, player.dvd.chapters) : ""));
        if (subs > 0) list.add (new Option ("Subtitles", () => {
            var l = new GenericArray<Option> ();
            l.add (new Option ("Off", () => subtitles (-1), "", !player.subtitles_on));
            for (int i = 0; i < subs; i++) { int n = i; l.add (new Option (player.track_name ("text", i), () => subtitles (n), "", player.subtitles_on && player.current ("text") == i)); }
            ask_list ("Subtitles", null, l, player.subtitles_on ? player.current ("text") + 1 : 0);
        }, player.subtitles_on ? player.track_name ("text", int.max (0, player.current ("text"))) : "Off"));
        if (sounds > 1) list.add (new Option ("Language", () => {
            var l = new GenericArray<Option> ();
            for (int i = 0; i < sounds; i++) { int n = i; l.add (new Option (player.track_name ("audio", i), () => player.choose ("audio", n), "", player.current ("audio") == i)); }
            ask_list ("Language", null, l, int.max (0, player.current ("audio")));
        }, player.track_name ("audio", int.max (0, player.current ("audio")))));
        if (player.dvd == null) list.add (new Option ("Speed", () => {
            var l = new GenericArray<Option> ();
            int at = 0;
            foreach (var s in new double[] { 0.75, 1.0, 1.25, 1.5, 2.0 }) {
                bool on = (player.rate - s).abs () < 0.01;
                if (on) at = (int) l.length;
                double r = s;
                l.add (new Option (Utility.video_speed_text (s), () => player.set_rate (r), "", on));
            }
            ask_list ("Speed", null, l, at);
        }, Utility.video_speed_text (player.rate)));
        if (!in_disc_menu ()) list.add (new Option ("From the beginning", () => player.seek_to (0)));
        if (next_episode () != null) list.add (new Option ("Next episode", () => act_film (Action.NEXT)));
        list.add (new Option ("Stop", () => stop_film (false), player.dvd == null ? "It keeps your place" : ""));
        if (film_path.has_prefix ("/dev/")) { var disc = film_path; list.add (new Option ("Take the disc out", () => eject.begin (disc))); }
        ask_list (film_title, null, list);
    }
    private void subtitles (int n) {
        if (n >= 0) player.choose ("text", n);
        if (n < 0 || player.dvd == null) player.subtitles_on = n >= 0;      // (choosing a DVD's turns them on)
        if (player.dvd != null) return;
        change_memory (() => { memory.subtitles = n >= 0; });
    }

    // ── music ──

    /// Plays an album from one of its songs; -1 for all of them shuffled.
    public void play_album (Utility.Album a, int from) {
        if (sample) return;
        if (player == null || player.problem != null) { notice (player != null ? player.problem : "GStreamer isn't installed."); return; }
        couch.hush ();
        album = a;
        queue.shuffle = from < 0;
        queue.load (a.tracks, from < 0 ? Random.int_range (0, int.max (1, a.tracks.length)) : from);
        var t = queue.playing;
        if (t != null) play_song (t);
        refresh ();
    }
    private void play_song (Utility.Track t) {
        player.rate = 1.0;
        player.pictures = false;
        player.open (t.path, 0);
        song_words ();
    }
    private void stop_music () { if (album == null) return; album = null; if (player != null) player.stop (); song_words (); if (mpris != null) mpris.changed (); }
    private void song_words () {
        playing_words.visible = song != null;
        if (song != null) playing_words.label = song.title;
    }
    private bool player_idle () { return song == null; }

    // ── sites and pictures ──

    public void open_site (Site s) {
        if (sample) return;
        keep_place ();
        if (song != null && player.playing) player.play_pause ();
        screens.visible_child_name = "web";
        couch.open (s);
        if (!told) {
            told = true;
            var arrows = couch.cursor ? "The arrows move the cursor" : "The arrows go from link to link";
            notice (pad_used ? arrows + ", A presses, and ☰ has the rest." : arrows + ", Enter presses, and Menu or F10 has the rest.");
        }
    }
    private bool told;

    /// Sites on the wall without a picture are asked for theirs: as the Web page is opened, and as one is added.
    public void ask_for_pictures () { if (!sample && choices.site_pictures) site_pictures.look (choices.sites); }

    public void steer_with (bool cursor) {
        choices.cursor = couch.cursor = cursor;
        choices.save ();
        couch.show_cursor ();
    }
    public void bring_site (OpenSite o) { keep_place (); screens.visible_child_name = "web"; couch.bring (o); }

    public void open_pictures (string[] files, int at, bool slideshow) {
        keep_place ();
        screens.visible_child_name = "pictures";
        pictures.open (files, at);
        if (slideshow) pictures.set_slideshow (true);
    }

    // ── each second ──

    private int seconds;
    private void tick () {
        if (!sample) clock.label = new DateTime.now_local ().format (clock_format ()).strip ();
        if (player == null) return;
        if (film_path != null) {
            if (player.dvd != null) player.dvd.look ();
            int64 at = player.position_ms (), all = player.length_ms;
            if (skip_until < get_monotonic_time ()) film.progress (at, all, player.playing);
            var n = next_episode ();
            bool near = n != null && all > 60000 && all - at < 25000;
            film.up_next (near ? "Next: %s".printf (n.label ()) : null);
            // a power cut shouldn't lose more than a minute of it
            if (++seconds % 60 == 0 && player.playing) keep_film_place ();
        }
        if (mpris != null) mpris.changed ();
    }

    private void keep_awake (bool on) {
        if (on && awake == 0) awake = application.inhibit (this, Gtk.ApplicationInhibitFlags.IDLE, "Playing a film");
        else if (!on && awake != 0) { application.uninhibit (awake); awake = 0; }
    }

    // ── the desktop's player and the media keys (mpris.vala) ──

    public bool deck_playing () { return player != null && player.playing; }
    public bool deck_loaded () { return film_path != null || album != null; }
    public Utility.Track? deck_track () {
        if (film_path == null) return song;
        var t = new Utility.Track ();
        t.path = film_path;
        t.title = film_title;
        t.artist = film_show != null ? film_show.title : "";
        return t;
    }
    public string? deck_art () {
        if (film_path == null) return album != null ? album.cover : null;
        if (film_show != null) return film_show.poster;
        var f = library.film_at (film_path);
        return f != null ? f.poster : null;
    }
    public int64 deck_position () { return player != null ? player.position_ms () : 0; }
    public int64 deck_length () { return player != null ? player.length_ms : 0; }
    /// Full each time it opens, for the desktop's player to turn down: nothing here shows it, so being left at what
    /// Video was, or muted as Video was, would be silence that can't be explained.
    private int volume = 100;
    public int deck_volume () { return volume; }
    public void deck_set_volume (int pct) { volume = pct.clamp (0, 100); player.set_volume (volume, false); }
    public void deck_play_pause () { if (deck_loaded ()) player.play_pause (); else if (screens.visible_child_name == "web") couch.act (Action.PLAY); }
    public void deck_play () { if (deck_loaded () && !player.playing) player.play_pause (); }
    public void deck_pause () { if (deck_loaded () && player.playing) player.play_pause (); }
    public void deck_stop () { if (film_path != null) stop_film (false); else stop_music (); }
    public void deck_next () { if (film_path != null) act_film (Action.NEXT); else if (album != null) { var t = queue.next (); if (t != null) play_song (t); } }
    public void deck_previous () { if (film_path != null) act_film (Action.PREVIOUS); else if (album != null) { var t = queue.previous (); if (t != null) play_song (t); } }
    public void deck_seek (int64 ms) { if (deck_loaded ()) player.seek_to (ms); }
    public void deck_open (string path) { play_film (path, Utility.dvd_at (path) ? Utility.dvd_name (path) : Utility.video_title (path), ""); }
    public void deck_raise () { present (); }
    public void deck_quit () { close (); }

    // ── the samples ──

    public void show_sample (string what) {
        clock.label = "9:41 PM";
        switch (what) {
        case "films": place (Place.FILMS); break;
        case "shows": place (Place.SHOWS); break;
        case "show": place (Place.SHOWS); go (pages.show_page (library.shows[0])); break;
        case "music": place (Place.MUSIC); break;
        case "album": place (Place.MUSIC); go (pages.album_page (albums[0])); break;
        case "pictures": place (Place.PICTURES); break;
        case "web": place (Place.WEB); break;
        case "directory": place (Place.WEB); go (pages.directory ()); break;
        case "settings": place (Place.SETTINGS); break;
        case "found": place (Place.HOME); go (pages.found ("the")); break;
        case "empty": place (Place.HOME); break;
        case "options": place (Place.FILMS); enter_wall (); Idle.add (() => { act (Action.OPTIONS); return Source.REMOVE; }); return;
        case "keyboard": place (Place.WEB); enter_wall (); ask_address ("Go to", "Go", (t) => { }); return;
        case "keyboard-search": place (Place.HOME); enter_wall (); search (); return;
        case "film":
            var f = library.films[0];
            screens.visible_child_name = "film";
            film.picture.paintable = Sample.scene ();
            film.begin (f.title, f.facts ());
            film.progress (41 * 60000 + 12000, 153 * 60000, true, new DateTime.local (2026, 12, 19, 21, 41, 0));
            film.show_foot ();
            return;
        default: place (Place.HOME); break;
        }
        enter_wall ();
    }
    /// The things a test presses, one a word: "down right ok".
    public void press_all (string words) {
        foreach (var w in words.split (" ")) {
            var a = w == "up" ? Action.UP : w == "down" ? Action.DOWN : w == "left" ? Action.LEFT : w == "right" ? Action.RIGHT : w == "ok" ? Action.OK
                : w == "back" ? Action.BACK : w == "options" ? Action.OPTIONS : w == "next" ? Action.NEXT : Action.NONE;
            if (a != Action.NONE) act (a);
        }
    }
    public string standing () { return "%s / %s".printf (trail[trail.length - 1].id, in_places () ? "places" : trail[trail.length - 1].wall.chosen != null ? trail[trail.length - 1].wall.chosen.title : "nothing"); }
}

// ── gamepads ──

public delegate void Pressed (Action a);
public delegate void Leaned (Pad pad);

/// Every gamepad that's plugged in, as it's plugged in.
public class Gamepads : Object {
    private Pressed pressed;
    private Leaned leaned;
    private FileMonitor? monitor;
    private HashTable<string, OnePad> open = new HashTable<string, OnePad> (str_hash, str_equal);

    private class OnePad : Object { public Pad pad = new Pad (); public PadFile file; public uint watch; public uint timer; public Action repeating; public int64 since; }

    public Gamepads (owned Pressed pressed, owned Leaned leaned) { this.pressed = (owned) pressed; this.leaned = (owned) leaned; }

    public void start (string dir = "/dev/input") {
        try {
            monitor = File.new_for_path (dir).monitor_directory (FileMonitorFlags.NONE);
            // the system gives the person its use a moment after it appears
            monitor.changed.connect ((f, o, e) => { if (f.get_basename ().has_prefix ("js")) Timeout.add (400, () => { try_open (f.get_path ()); return Source.REMOVE; }); });
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) if (n.has_prefix ("js")) try_open (Path.build_filename (dir, n));
        } catch (Error e) { }
    }

    private void try_open (string path) {
        if (open.contains (path)) return;
        var one = new OnePad ();
        var f = PadFile.open (path);
        if (f == null) return;
        one.file = (owned) f;
        open.insert (path, one);
        one.watch = new IOChannel.unix_new (one.file.fd ()).add_watch (IOCondition.IN | IOCondition.HUP | IOCondition.ERR, () => {
            uint8 type;
            int code;
            int16 value;
            int r;
            while ((r = one.file.read (out type, out code, out value)) > 0) {
                var a = one.pad.report (type, code, value);
                if (a != Action.NONE) { one.repeating = a; one.since = get_monotonic_time (); pressed (a); }
            }
            if (r < 0) {
                if (one.timer != 0) Source.remove (one.timer);
                open.remove (path);
                return Source.REMOVE;
            }
            if (one.timer == 0 && busy (one.pad)) { one.since = get_monotonic_time (); one.timer = Timeout.add (33, () => again (one)); }
            return Source.CONTINUE;
        });
    }
    private static bool busy (Pad p) { return p.held != Action.NONE || p.left_x != 0 || p.left_y != 0 || p.right_y != 0; }

    /// Held arrows go on after 0.4 s, nine a second; the sticks say where they are.
    private bool again (OnePad one) {
        if (!busy (one.pad)) { one.timer = 0; one.repeating = Action.NONE; return Source.REMOVE; }
        leaned (one.pad);
        var a = one.pad.held;
        if (a == Action.NONE && !stick_points ()) a = one.pad.leaning ();
        int64 now = get_monotonic_time ();
        if (a == Action.NONE) { one.repeating = a; return Source.CONTINUE; }
        if (a != one.repeating) { one.repeating = a; one.since = now; if (one.pad.held == Action.NONE) pressed (a); return Source.CONTINUE; }
        if (now - one.since > 400000) { one.since = now - 290000; pressed (a); }
        return Source.CONTINUE;
    }
    public signal bool stick_points_now ();
    private bool stick_points () { return stick_points_now (); }
}

}
