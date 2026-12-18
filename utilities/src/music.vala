// SPDX-License-Identifier: GPL-3.0-or-later
// Music, as agreed on the design canvas: your music first (albums from the Music folder, and podcasts), with the
// deck's faceplate along the bottom; an album opens with its disc out of the case; the faceplate's disc opens the
// deck itself, the disc spinning in its case, the faceplate and the booklet; a mini deck for beside other work.
// Sound through GStreamer; MPRIS for the shell and media keys; podcasts as KDE's Kasts keeps them.
//   crimson-music [FILE…] [--sample [shelf|album|deck|podcasts|add|mini]] [--screenshot FILE] [--light]
using Utility;

int main (string[] args) {
    string page = "shelf";
    string[] rest = {};
    bool sample = false;
    for (int i = 0; i < args.length; i++) {
        if (args[i] == "--sample") {
            sample = true;
            rest += args[i];
            if (i + 1 < args.length && !args[i + 1].has_prefix ("-")) page = args[++i];
            continue;
        }
        rest += args[i];
    }
    if (!sample) {
        unowned string[] gst_args = rest;
        Gst.init (ref gst_args);
    }
    return Utility.run ("org.redstaros.Music", rest, (app, s) => {
        var w = new MusicWindow (app, s, page);
        if (s && page == "add") return w.add_window (true);
        if (s && page == "mini") return w.mini_window ();
        return w;
    });
}

delegate void Act ();

class MusicWindow : Gtk.ApplicationWindow, ManyOpener, Deck {
    private bool sample;
    private MusicPlayer? player;
    private Mpris? mpris;
    private PlayQueue queue = new PlayQueue ();
    private GenericArray<Album> albums = new GenericArray<Album> ();
    private Album? album_now;               // what's on the deck
    private Album? album_view;              // what's open on the album page
    private PodcastStore pods = new PodcastStore (PodcastStore.default_file ());
    private CoverLoader covers = new CoverLoader ();
    private Soup.Session? soup;
    private string memory_file = Path.build_filename (Environment.get_user_config_dir (), "redstaros", "music.json");
    private int volume_pct = 80;
    private bool muted;
    private string last_album = "";
    private string? status_text;
    private string back_to = "shelf";

    private Gtk.Stack pages = new Gtk.Stack ();
    private Gtk.Box faceplate;
    private Gtk.Window? mini;
    private Gtk.FlowBox shelf = new Gtk.FlowBox ();
    private Gtk.Stack shelf_or_empty = new Gtk.Stack ();
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Label shelf_count = new Gtk.Label ("");
    private Gtk.Box album_page = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24);
    private Gtk.ListBox booklet = new Gtk.ListBox ();
    private Gtk.ListBox? album_list;        // the open album's songs
    private Gtk.Label booklet_head = new Gtk.Label ("");
    private Gtk.Label booklet_title = new Gtk.Label ("");
    private Gtk.Label deck_status = new Gtk.Label ("");
    private Gtk.Label deck_source = new Gtk.Label ("");
    private Gtk.ListBox show_list = new Gtk.ListBox ();
    private Gtk.ListBox episode_list = new Gtk.ListBox ();
    private Gtk.Box episode_head = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Box chips = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Label pod_status = new Gtk.Label ("");
    private string episode_filter = "new";
    private int episodes_shown = EPISODES_SHOWN;
    private bool filling_shows;
    private Podcast? show_now;
    private Gtk.Button[] tab_albums = {};
    private Gtk.Button[] tab_pods = {};

    // the controls there are several of (the bottom faceplate, the deck, the mini deck), kept in step
    private GenericArray<Disc> discs = new GenericArray<Disc> ();
    private GenericArray<Gtk.Button> play_keys = new GenericArray<Gtk.Button> ();
    private GenericArray<Gtk.Button> shuffle_keys = new GenericArray<Gtk.Button> ();
    private GenericArray<Gtk.Button> repeat_keys = new GenericArray<Gtk.Button> ();
    private GenericArray<Gtk.Label> titles = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Label> artists = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Label> elapsed = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Label> totals = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Label> lcd_tracks = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Label> lcd_times = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Label> flags = new GenericArray<Gtk.Label> ();   // name in data "flag"
    private GenericArray<Gtk.Scale> seeks = new GenericArray<Gtk.Scale> ();
    private GenericArray<Gtk.Scale> volumes = new GenericArray<Gtk.Scale> ();
    private GenericArray<Gtk.Label> volume_texts = new GenericArray<Gtk.Label> ();
    private GenericArray<Gtk.Button> mute_keys = new GenericArray<Gtk.Button> ();
    private bool syncing;
    private int64 sample_time = 102000;
    private int64 last_saved;

    // downloads
    private HashTable<Episode, double?> progress = new HashTable<Episode, double?> (direct_hash, direct_equal);
    private HashTable<Episode, Cancellable> downloading = new HashTable<Episode, Cancellable> (direct_hash, direct_equal);
    private HashTable<string, string> image_files = new HashTable<string, string> (str_hash, str_equal);
    private bool checking;

    private static bool css_added;

    public MusicWindow (Gtk.Application app, bool sample, string page) {
        Object (application: app, title: "Music");
        this.sample = sample;
        set_default_size (1180, 720);    // room for the deck's three columns; narrower puts the case away, then the booklet
        add_css_class ("music-window");
        // the deck is dark, whatever the theme, as it always was
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        Crimson.Theme.apply_mode (Crimson.Mode.DARK, accent);
        music_css ();
        if (!sample) { load_memory (); pods.load (); }
        episode_actions ();

        pages.add_named (build_shelf (), "shelf");
        pages.add_named (build_album_page (), "album");
        pages.add_named (build_deck (), "deck");
        pages.add_named (build_podcasts (), "podcasts");
        pages.vexpand = true;
        pages.hhomogeneous = false;     // the window as narrow as the page showing allows, not the widest page
        pages.transition_type = Gtk.StackTransitionType.CROSSFADE;
        pages.transition_duration = 120;
        faceplate = build_faceplate ();
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (pages);
        root.append (faceplate);
        child = root;

        covers.ready.connect ((f, t) => { refresh_covers (); });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) root).add_controller (keys);
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((v, x, y) => {
            string[] paths = {};
            foreach (var f in ((Gdk.FileList) v.get_boxed ()).get_files ()) if (f.get_path () != null) paths += f.get_path ();
            open_paths (paths);
            return true;
        });
        ((Gtk.Widget) root).add_controller (drop);
        close_request.connect (() => {
            save_place ();
            save_memory ();
            if (mini != null) mini.destroy ();
            if (player != null) player.stop ();
            return false;
        });

        if (sample) fill_sample (page);
        else {
            player = new MusicPlayer ();
            if (player.problem != null) status_text = player.problem;
            player.ended.connect (on_ended);
            player.failed.connect (on_failed);
            player.changed.connect (() => {
                var t = queue.playing;
                if (t != null && player.length_ms > 0) t.length = player.length_ms;
                if (player.playing) queue.played ();
                refresh ();
                // playing, paused and stopped, for the shell, media keys and remotes that listen rather than ask
                if (mpris != null) mpris.changed ();
            });
            player.tags.connect (on_tags);
            player.set_volume (volume_pct, muted);
            mpris = new Mpris (this);
            Timeout.add (250, () => { tick (); return GLib.Source.CONTINUE; });
            load_library.begin ();
            // feeds once a day while Music runs, as the Add a podcast window says: soon after it starts, then hourly
            Timeout.add_seconds (8, () => { check_when_due (); return GLib.Source.REMOVE; });
            Timeout.add_seconds (3600, () => { check_when_due (); return GLib.Source.CONTINUE; });
            foreach (var p in pods.podcasts) if (p.image != "") fetch_image.begin (p.image);
            show_page ("shelf");
        }
        refresh ();
    }

    private static void music_css () {
        if (css_added) return;
        css_added = true;
        var p = new Gtk.CssProvider ();
        p.load_from_string ("""
            window.music-window { background-color: #121214; }
            .music-face { background-color: #141417; border-top: 1px solid #000000; padding: 10px 20px 12px;
                background-image: linear-gradient(to bottom, #1F1F23, #121215); box-shadow: inset 0 1px rgba(255, 255, 255, 0.07); }
            .music-card.hifi { border: none; border-radius: 14px; background-color: #1B1B1E;
                background-image: radial-gradient(circle, #9A9AA2 0px, #4A4A50 2px, #26262A 4px, rgba(0, 0, 0, 0) 5px),
                    radial-gradient(circle, #9A9AA2 0px, #4A4A50 2px, #26262A 4px, rgba(0, 0, 0, 0) 5px),
                    radial-gradient(circle, #9A9AA2 0px, #4A4A50 2px, #26262A 4px, rgba(0, 0, 0, 0) 5px),
                    radial-gradient(circle, #9A9AA2 0px, #4A4A50 2px, #26262A 4px, rgba(0, 0, 0, 0) 5px),
                    linear-gradient(to bottom, #2B2B30, #1A1A1D 45%, #141417);
                background-size: 12px 12px, 12px 12px, 12px 12px, 12px 12px, 100% 100%;
                background-position: 0 0, 100% 0, 0 100%, 100% 100%, 0 0; padding: 8px;
                background-origin: content-box, content-box, content-box, content-box, border-box;
                background-repeat: no-repeat;
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.12), 0 0 0 1px #000000, 0 4px 14px rgba(0, 0, 0, 0.5); }
            .music-card.liner-notes { border: none; border-radius: 3px; background-color: #F6F1E3;
                background-image: linear-gradient(to right, rgba(60, 40, 10, 0.16), rgba(60, 40, 10, 0) 14px);
                box-shadow: 0 1px 1px rgba(0, 0, 0, 0.4), 0 6px 16px rgba(0, 0, 0, 0.45); }
            .liner-notes label { color: #2A2620; }
            window.music-window .liner-notes button.pill { background-color: #FBF7EC; color: #2A2620;
                              background-image: linear-gradient(to bottom, #FFFDF6, #EFE7D2);
                              font-family: "DejaVu Serif", "Liberation Serif", serif; font-weight: bold; letter-spacing: 0.4px;
                              box-shadow: inset 0 1px #FFFFFF, 0 0 0 1px rgba(70, 55, 30, 0.38), 0 1px 2px rgba(60, 40, 10, 0.25); }
            window.music-window .liner-notes button.pill:hover { background-image: linear-gradient(to bottom, #FFFFFA, #F3ECDA); }
            window.music-window .liner-notes button.pill:active { background-image: linear-gradient(to bottom, #E6DCC3, #EFE7D2);
                              box-shadow: inset 0 1px 3px rgba(60, 40, 10, 0.35), 0 0 0 1px rgba(70, 55, 30, 0.45); }
            .liner-notes button.pill label { color: #2A2620; }
            .liner-notes .music-kicker, .liner-notes .dim-label { color: #7A6E58; opacity: 1; }
            .liner-notes .heading { font-family: "DejaVu Serif", "Liberation Serif", serif; font-size: 17px; }
            .liner-notes .music-list row { border-bottom: 1px solid rgba(70, 55, 30, 0.12); border-radius: 0; }
            .liner-notes .music-list row.now { background-color: rgba(70, 50, 20, 0.08); box-shadow: inset 3px 0 @accent; }
            .liner-notes .music-list row:hover { background-color: rgba(70, 50, 20, 0.05); }
            .jewel-case { border-radius: 5px; border: 1px solid rgba(255, 255, 255, 0.22); border-left: 7px solid #2C2C31;
                box-shadow: inset 1px 0 rgba(255, 255, 255, 0.25), 0 2px 3px rgba(0, 0, 0, 0.5), 0 8px 16px rgba(0, 0, 0, 0.45); }
            .jewel-case .cover { border-radius: 0; }
            .case-sheen { background-image: linear-gradient(125deg, rgba(255, 255, 255, 0.24), rgba(255, 255, 255, 0.05) 38%,
                rgba(255, 255, 255, 0) 39%, rgba(255, 255, 255, 0) 70%, rgba(255, 255, 255, 0.07)); }
            button.album-tile:hover .case-sheen { background-color: rgba(255, 255, 255, 0.06); }
            .music-card { background-color: #1A1A1D; border: 1px solid @panel_border; border-radius: 12px; }
            .music-seg { background-color: #1A1A1D; border: 1px solid @border; border-radius: 999px; padding: 3px; }
            .music-seg button { border: none; background: none; border-radius: 999px; padding: 4px 14px; min-height: 0; color: @muted; font-weight: 600; }
            .music-seg button.on { background-color: rgba(255, 255, 255, 0.12); color: #FFFFFF; }
            .jewel { border: 1px solid rgba(255, 255, 255, 0.16); border-left: 6px solid rgba(255, 255, 255, 0.18); border-radius: 6px;
                     background-color: rgba(255, 255, 255, 0.05); padding: 14px; }
            .cover { border-radius: 6px; }
            .cover-case { border: 1px solid rgba(255, 255, 255, 0.18); border-left: 6px solid rgba(255, 255, 255, 0.2); border-radius: 6px;
                          box-shadow: 8px 0 18px rgba(0, 0, 0, 0.45); }
            button.album-tile { padding: 0; background: none; border: none; border-radius: 8px; }
            button.album-tile:hover picture { opacity: 0.88; }
            .album-tile-title { font-weight: 600; }
            .music-lcd { border-radius: 8px; padding: 4px 12px; }
            .music-lcd .lcd-label { font-size: 9px; color: @muted; text-shadow: none; }
            .music-lcd .lcd-digits { font-size: 22px; }
            .music-lcd.small { padding: 2px 10px; }
            .music-lcd.small .lcd-digits { font-size: 15px; }
            .music-flag { font-size: 9px; font-weight: bold; letter-spacing: 0.6px; color: #3A2A2C; }
            .music-flag.on { color: #F02028; }
            button.deck-key { min-width: 44px; min-height: 38px; padding: 0; border-radius: 10px; border: none;
                              background-image: linear-gradient(#3A3A40, #26262B 55%, #1C1C20); color: #DCDCE3;
                              box-shadow: inset 0 1px rgba(255, 255, 255, 0.16), 0 0 0 1px #000000, 0 2px #000000, 0 3px 7px rgba(0, 0, 0, 0.55); }
            button.deck-key:hover { background-image: linear-gradient(#44444B, #2C2C31 55%, #202024); }
            button.deck-key:active, button.deck-key.on { background-image: linear-gradient(#18181B, #222226); transform: translateY(1px);
                              box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.7), 0 0 0 1px #000000, 0 1px rgba(255, 255, 255, 0.06); }
            button.deck-key.on { color: #FFFFFF; box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.7), 0 0 0 1px #000000, inset 0 0 0 1px alpha(@accent, 0.7), 0 0 8px alpha(@accent, 0.35); }
            button.deck-key.main { min-width: 56px; min-height: 46px; border-radius: 12px; border: none; background-color: @accent; color: #FFFFFF;
                              background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 55%, rgba(0, 0, 0, 0.22));
                              box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.45), 0 2px shade(@accent, 0.40), 0 3px 9px alpha(@accent, 0.40); }
            button.deck-key.main:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.22), rgba(0, 0, 0, 0.05));
                              box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), 0 0 0 1px shade(@accent, 0.45), 0 0 10px alpha(@accent, 0.55); }
            window.music-window button.pill { border: none; background-color: #26262B; color: #DCDCE3;
                              background-image: linear-gradient(#3A3A40, #26262B 55%, #1C1C20);
                              box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px #000000, 0 2px #000000; }
            window.music-window button.pill:hover { background-image: linear-gradient(#44444B, #2C2C31 55%, #202024); }
            window.music-window button.pill:active { background-image: linear-gradient(#18181B, #222226); transform: translateY(1px);
                              box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.7), 0 0 0 1px #000000; }
            window.music-window button.pill.accent { background-color: @accent; color: #FFFFFF;
                              background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 55%, rgba(0, 0, 0, 0.22));
                              box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.45), 0 2px shade(@accent, 0.40); }
            .high-contrast .music-face, .high-contrast .music-card.hifi { background: black; box-shadow: none; border: 1px solid white; }
            .high-contrast .music-card.liner-notes { background: black; box-shadow: none; border: 1px solid white; }
            .high-contrast .liner-notes label, .high-contrast .liner-notes .dim-label { color: white; }
            .high-contrast .jewel-case { box-shadow: none; border: 1px solid white; }
            .high-contrast .case-sheen { background: none; }
            .high-contrast button.deck-key, .high-contrast window.music-window button.pill, .high-contrast window.music-window .liner-notes button.pill { background: black; border: 1px solid white; box-shadow: none; transform: none; }
            .high-contrast button.deck-key.on { border: 2px solid #FFD700; }
            .high-contrast button.deck-key.main { border: 2px solid white; }
            button.deck-key.small { min-width: 36px; min-height: 30px; border-radius: 8px; }
            button.deck-key.small.main { min-width: 44px; min-height: 32px; border-radius: 9px; }
            button.case-button { padding: 4px; border-radius: 8px; background: none; border: none; }
            button.case-button:hover { background-color: @hover; }
            .music-kicker { font-size: 10.5px; font-weight: bold; letter-spacing: 0.8px; color: @muted; }
            .music-status { background-color: rgba(255, 255, 255, 0.06); border: 1px solid @border; border-radius: 999px; padding: 3px 12px; font-size: 12px; }
            .now-title { font-size: 26px; font-weight: bold; }
            .music-hint { font-size: 10.5px; color: #7C7F87; }
            .music-list { background: none; }
            .music-list row { border-radius: 6px; padding: 6px 8px; margin: 0 4px; }
            .music-list row.now { background-color: rgba(255, 255, 255, 0.07); box-shadow: inset 3px 0 @accent; font-weight: 600; }
            .music-list row:selected { background-color: rgba(255, 255, 255, 0.09); color: @fg; }
            .episode { background-color: #1A1A1D; border: 1px solid @panel_border; border-radius: 10px; padding: 10px 12px; }
            .chip { border-radius: 999px; padding: 4px 12px; min-height: 0; font-weight: 600; font-size: 12px;
                    background-color: rgba(255, 255, 255, 0.06); border: 1px solid @border; color: #DCDCE3; }
            .chip.on { background-color: rgba(255, 255, 255, 0.12); border-color: rgba(255, 255, 255, 0.35); color: #FFFFFF; }
            .fresh-badge { background-color: rgba(255, 255, 255, 0.10); color: #FFFFFF; border-radius: 999px; padding: 0 7px; font-size: 11px; font-weight: bold; }
            .thin-bar, .thin-bar > trough, .thin-bar > trough > progress { min-height: 3px; border-radius: 2px; }
            progressbar.thin-bar > trough { background-color: rgba(255, 255, 255, 0.12); }
            progressbar.thin-bar > trough > progress { background-color: @accent; }
            scale.music-seek trough, scale.music-volume trough { min-height: 4px; border-radius: 2px; background-color: rgba(255, 255, 255, 0.15); }
            scale.music-seek highlight { background-color: @accent; border-radius: 2px; }
            scale.music-volume highlight { background-color: #DCDCE3; border-radius: 2px; }
            scale.music-seek slider, scale.music-volume slider { min-width: 12px; min-height: 12px; margin: -4px; border-radius: 6px; background-color: #FFFFFF; border: none; box-shadow: none; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    // ── small builders ──

    private static Gtk.Label text (string t, string? css = null, float x = 0) {
        var l = new Gtk.Label (t);
        l.xalign = x;
        if (css != null) foreach (var c in css.split (" ")) l.add_css_class (c);
        return l;
    }

    private static Gtk.Image glyph (string name, int px = 18) {
        var i = new Gtk.Image.from_icon_name (name);
        i.pixel_size = px;
        return i;
    }

    private Gtk.Button key (string icon, string tip, owned Act act, bool small = false, bool main = false) {
        var b = new Gtk.Button ();
        b.child = glyph (icon, small ? 15 : 18);
        b.add_css_class ("deck-key");
        if (small) b.add_css_class ("small");
        if (main) b.add_css_class ("main");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.valign = Gtk.Align.CENTER;
        b.clicked.connect (() => act ());
        return b;
    }

    private Gtk.Box transport (bool small, bool with_modes) {
        var t = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        t.halign = Gtk.Align.CENTER;
        if (with_modes) {
            var sh = key ("media-playlist-shuffle-symbolic", "Shuffle (X)", toggle_shuffle, small);
            shuffle_keys.add (sh);
            t.append (sh);
        }
        t.append (key ("media-skip-backward-symbolic", "Previous (J)", previous, small));
        var play = key ("media-playback-start-symbolic", "Play or pause (Space)", play_pause, small, true);
        play_keys.add (play);
        t.append (play);
        t.append (key ("media-skip-forward-symbolic", "Next (L)", next, small));
        if (with_modes) {
            var rp = key ("media-playlist-repeat-symbolic", "Repeat: off, all, this one (R)", cycle_repeat, small);
            repeat_keys.add (rp);
            t.append (rp);
        }
        return t;
    }

    private Gtk.Box seek_row (bool small) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var b = text ("0:00", "caption dim-label", 1);
        b.width_chars = 5;
        var s = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1000, 1);
        s.add_css_class ("music-seek");
        s.draw_value = false;
        s.hexpand = true;
        s.update_property (Gtk.AccessibleProperty.LABEL, "Where in the song", -1);
        s.change_value.connect ((scroll, v) => {
            var len = deck_length ();
            if (len > 0) deck_seek ((int64) (v / 1000.0 * len));
            return false;
        });
        totals.add (b);
        seeks.add (s);
        row.append (s);
        row.append (b);
        return row;
    }

    private Gtk.Box lcd (bool small) {
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, small ? 10 : 14);
        box.add_css_class ("lcd-glass");
        box.add_css_class ("music-lcd");
        if (small) box.add_css_class ("small");
        box.valign = Gtk.Align.CENTER;
        var tr = text ("--/--", "lcd-digits");
        var tm = text ("00:00", "lcd-digits");
        lcd_tracks.add (tr);
        lcd_times.add (tm);
        if (!small) {
            var c1 = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            c1.append (text ("TRACK", "lcd-label"));
            c1.append (tr);
            box.append (c1);
        } else box.append (tr);
        var fl = new Gtk.Box (Gtk.Orientation.HORIZONTAL, small ? 5 : 8);
        fl.valign = Gtk.Align.END;
        fl.margin_bottom = small ? 2 : 5;
        fl.hexpand = !small;
        fl.halign = Gtk.Align.CENTER;
        string[] names = { "PLAY", "PAUSE", "SHUFFLE", "REPEAT", "1" };
        if (small) names = { "PLAY", "SHUFFLE" };
        foreach (var f in names) {
            var l = text (f, "music-flag");
            l.set_data<string> ("flag", f);
            flags.add (l);
            fl.append (l);
        }
        box.append (fl);
        if (!small) {
            var c2 = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            var tl = text ("TIME", "lcd-label", 1);
            c2.append (tl);
            tm.xalign = 1;
            c2.append (tm);
            box.append (c2);
        } else box.append (tm);
        return box;
    }

    private Gtk.Box volume_row (int width) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var m = new Gtk.Button ();
        m.add_css_class ("flat");
        m.child = glyph ("audio-volume-high-symbolic", 16);
        m.clicked.connect (toggle_mute);
        m.valign = Gtk.Align.CENTER;
        mute_keys.add (m);
        row.append (m);
        var v = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 1);
        v.add_css_class ("music-volume");
        v.draw_value = false;
        v.width_request = width;
        v.valign = Gtk.Align.CENTER;
        v.update_property (Gtk.AccessibleProperty.LABEL, "Volume", -1);
        v.value_changed.connect (() => {
            if (syncing) return;
            deck_set_volume ((int) v.get_value ());
        });
        volumes.add (v);
        row.append (v);
        var pct = text ("80%", "caption dim-label");
        pct.width_chars = 5;
        volume_texts.add (pct);
        row.append (pct);
        return row;
    }

    private GenericArray<Gtk.Image> case_covers = new GenericArray<Gtk.Image> ();

    /// The album's case and its disc: the cover on the square, the disc (plain, no art on it) half out to the right.
    /// For one album, or (of == null) whatever's on the deck.
    private Gtk.Widget case_and_disc (Album? of, int cover, int disc_size, int out_by) {
        var o = new Gtk.Overlay ();
        var room = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        room.set_size_request (out_by + disc_size, int.max (cover, disc_size));
        o.child = room;
        var d = disc (disc_size);
        d.halign = Gtk.Align.START;
        d.valign = Gtk.Align.CENTER;
        d.margin_start = out_by;
        if (of != null) d.set_data<Album> ("album", of);
        o.add_overlay (d);
        var pic = new Gtk.Image.from_paintable (cover_of (of));
        pic.pixel_size = cover;
        pic.halign = Gtk.Align.START;
        pic.valign = Gtk.Align.CENTER;
        pic.add_css_class (cover > 100 ? "cover-case" : "cover");
        pic.overflow = Gtk.Overflow.HIDDEN;
        if (of != null) pic.set_data<Album> ("album", of);
        case_covers.add (pic);
        o.add_overlay (pic);
        o.can_target = false;
        return o;
    }

    // the deck page's own discs, drawn for its zoom
    private GenericArray<Disc> deck_discs = new GenericArray<Disc> ();

    private Disc disc (int size) {
        var d = new Disc (size);
        discs.add (d);
        return d;
    }

    private Gtk.Box tabs (bool albums_on) {
        var seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        seg.add_css_class ("music-seg");
        seg.valign = Gtk.Align.CENTER;
        var a = new Gtk.Button.with_label ("Albums");
        var p = new Gtk.Button.with_label ("Podcasts");
        a.clicked.connect (() => show_page ("shelf"));
        p.clicked.connect (() => show_page ("podcasts"));
        if (albums_on) a.add_css_class ("on"); else p.add_css_class ("on");
        tab_albums += a;
        tab_pods += p;
        seg.append (a);
        seg.append (p);
        return seg;
    }

    private bool has_cd_drive () { return FileUtils.test ("/dev/sr0", FileTest.EXISTS); }

    // ── the shelf ──

    private Gtk.Widget build_shelf () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        page.margin_start = 20; page.margin_end = 20; page.margin_top = 14;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        head.append (tabs (true));
        search.placeholder_text = "Find an album, artist or song";
        search.width_request = 220;
        search.search_changed.connect (() => shelf.invalidate_filter ());
        head.append (search);
        shelf_count.add_css_class ("caption");
        shelf_count.add_css_class ("dim-label");
        shelf_count.hexpand = true;
        shelf_count.xalign = 0;
        shelf_count.ellipsize = Pango.EllipsizeMode.END;
        head.append (shelf_count);
        if (has_cd_drive () || sample) {
            var cd = Crimson.pill ("Audio CD");
            cd.tooltip_text = "Play the CD in the drive";
            cd.clicked.connect (() => load_cd.begin ());
            head.append (cd);
        }
        var open = Crimson.pill ("Open…");
        open.tooltip_text = "Open songs or a folder (Ctrl+O)";
        open.clicked.connect (() => open_files.begin ());
        head.append (open);
        page.append (head);

        shelf.selection_mode = Gtk.SelectionMode.NONE;
        shelf.homogeneous = true;
        shelf.min_children_per_line = 2;
        shelf.max_children_per_line = 10;
        shelf.column_spacing = 16;
        shelf.row_spacing = 18;
        shelf.valign = Gtk.Align.START;
        shelf.set_filter_func ((child) => {
            var a = child.child.get_data<Album> ("album");
            return a == null || album_matches (a, search.text);
        });
        var scroll = new Gtk.ScrolledWindow ();
        var watch = new WidthWatch ();
        watch.set_child (shelf);
        watch.width_changed.connect (size_tiles);
        scroll.child = watch;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        shelf_or_empty.add_named (scroll, "albums");
        var empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        empty.valign = Gtk.Align.CENTER;
        empty.append (Crimson.empty_state ("folder-music-symbolic", "No music here yet",
            "Music shows the albums in your Music folder: one folder an album, its songs inside. Drop songs here, or open them."));
        var again = Crimson.pill ("Look again");
        again.halign = Gtk.Align.CENTER;
        again.clicked.connect (() => load_library.begin ());
        empty.append (again);
        shelf_or_empty.add_named (empty, "empty");
        var loading = new Gtk.Spinner ();
        loading.spinning = true;
        loading.halign = Gtk.Align.CENTER;
        loading.valign = Gtk.Align.CENTER;
        loading.set_size_request (32, 32);
        shelf_or_empty.add_named (loading, "loading");
        shelf_or_empty.vexpand = true;
        page.append (shelf_or_empty);
        return page;
    }

    private Gdk.Texture cover_of (Album? a) {
        if (a == null) return made_cover ("none");
        if (a.cover != null) {
            var t = covers.get (a.cover);
            if (t != null) return t;
            if (!sample) covers.want (a.cover);
        }
        var inside = a.get_data<Gdk.Texture> ("embedded");
        if (inside != null) return inside;
        var cached = a.get_data<Gdk.Texture> ("made");
        if (cached != null) return cached;
        var m = made_cover (a.key);
        a.set_data<Gdk.Texture> ("made", m);
        return m;
    }

    /// The picture a song carries inside it (its cover), made small.
    private static Gdk.Texture? art_in (Gst.TagList tags) {
        Gst.Sample? img = null;
        if (!tags.get_sample (Gst.Tags.IMAGE, out img) || img == null) {
            img = null;
            if (!tags.get_sample (Gst.Tags.PREVIEW_IMAGE, out img) || img == null) return null;
        }
        var buf = img.get_buffer ();
        if (buf == null) return null;
        Gst.MapInfo map;
        if (!buf.map (out map, Gst.MapFlags.READ)) return null;
        Gdk.Texture? t = null;
        try {
            var bytes = new Bytes (map.data);
            var pb = new Gdk.Pixbuf.from_stream_at_scale (new MemoryInputStream.from_bytes (bytes), 400, 400, true);
            t = Gdk.Texture.for_pixbuf (pb);
        } catch (Error e) { }
        buf.unmap (map);
        return t;
    }

    /// Covers inside the songs, for albums with none beside them: the first song of each, read in turn.
    private async void find_inside_covers () {
        if (sample) return;
        var want = new GenericArray<Album> ();
        foreach (var a in albums) if (a.cover == null && a.tracks.length > 0 && a.tracks[0].path.has_prefix ("/")) want.add (a);
        if (want.length == 0) return;
        Gst.PbUtils.Discoverer? reader = null;
        try { reader = new Gst.PbUtils.Discoverer (5 * Gst.SECOND); } catch (Error e) { return; }
        var by_uri = new HashTable<string, Album> (str_hash, str_equal);
        foreach (var a in want) by_uri.insert (File.new_for_path (a.tracks[0].path).get_uri (), a);
        SourceFunc back = find_inside_covers.callback;
        bool waiting = true;
        int found = 0;
        reader.discovered.connect ((info, err) => {
            var a = by_uri.lookup (info.get_uri ());
            var tags = info.get_tags ();
            if (a != null && tags != null && a.get_data<Gdk.Texture> ("embedded") == null) {
                var art = art_in (tags);
                if (art != null) { a.set_data<Gdk.Texture> ("embedded", art); found++; }
                if (found % 12 == 0) refresh_covers ();
            }
        });
        reader.finished.connect (() => { if (waiting) { waiting = false; Idle.add ((owned) back); } });
        reader.start ();
        foreach (var u in by_uri.get_keys ()) reader.discover_uri_async (u);
        yield;
        reader.stop ();
        refresh_covers ();
    }

    private GenericArray<Gtk.Image> tile_pics = new GenericArray<Gtk.Image> ();
    private GenericArray<Gtk.Label> tile_names = new GenericArray<Gtk.Label> ();
    private int tile_size = 156;

    /// As many columns as fit at 150 px or more, the covers grown to fill the width.
    private void size_tiles (int width) {
        const int GAP = 16;
        if (width <= 0) return;
        int cols = int.max (2, (width + GAP) / (150 + GAP));
        int size = (width - (cols - 1) * GAP) / cols - 18;   // the tile is wider than its cover by the case and its hinge
        // only the most: a fixed least would make the shelf's minimum width grow the window, which grows it again
        shelf.max_children_per_line = cols;
        if (size == tile_size) return;
        tile_size = size;
        foreach (var p in tile_pics) p.pixel_size = size;
        foreach (var l in tile_names) l.width_request = size;
    }

    private void fill_shelf () {
        tile_pics = new GenericArray<Gtk.Image> ();
        tile_names = new GenericArray<Gtk.Label> ();
        var c = shelf.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); shelf.remove (c); c = n; }
        int songs = 0;
        int64 len = 0;
        foreach (var a in albums) {
            songs += a.tracks.length;
            len += a.length ();
            var b = new Gtk.Button ();
            b.add_css_class ("album-tile");
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            // an image at a fixed size: a picture would grow to its texture's own size
            var pic = new Gtk.Image.from_paintable (cover_of (a));
            pic.pixel_size = tile_size;
            tile_pics.add (pic);
            pic.halign = Gtk.Align.START;
            pic.add_css_class ("cover");
            pic.overflow = Gtk.Overflow.HIDDEN;
            pic.set_data<Album> ("album", a);
            // in its jewel case: the hinge down the left, and the light on the plastic over the cover
            var jewel = new Gtk.Overlay ();
            jewel.halign = Gtk.Align.START;
            jewel.add_css_class ("jewel-case");
            jewel.child = pic;
            var sheen = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            sheen.add_css_class ("case-sheen");
            sheen.can_target = false;
            jewel.add_overlay (sheen);
            v.append (jewel);
            var t = text (a.title, "album-tile-title");
            t.ellipsize = Pango.EllipsizeMode.END;
            t.max_width_chars = 16;
            t.width_request = tile_size;
            tile_names.add (t);
            v.append (t);
            var ar = text (a.artist, "caption dim-label");
            ar.ellipsize = Pango.EllipsizeMode.END;
            ar.max_width_chars = 16;
            v.append (ar);
            b.child = v;
            b.set_data<Album> ("album", a);
            b.set_data<Gtk.Label> ("title", t);
            b.set_data<Gtk.Label> ("artist", ar);
            b.tooltip_text = "%s — %s · %s".printf (a.title, a.artist, a.summary ());
            var album = a;
            b.clicked.connect (() => open_album (album));
            shelf.append (b);
        }
        shelf_count.label = albums.length == 0 ? "" : "%d albums · %d songs%s".printf (albums.length, songs, len > 0 ? " · " + video_total_text (len) : "");
        shelf_or_empty.visible_child_name = albums.length > 0 ? "albums" : "empty";
    }

    /// An album's tile once its tags are read: their title and artist in place of the folder's.
    private void refresh_tile (Album a) {
        for (var c = shelf.get_first_child (); c != null; c = c.get_next_sibling ()) {
            var b = ((Gtk.FlowBoxChild) c).child;
            if (b.get_data<Album> ("album") != a) continue;
            var t = b.get_data<Gtk.Label> ("title");
            var ar = b.get_data<Gtk.Label> ("artist");
            if (t != null) t.label = a.title;
            if (ar != null) ar.label = a.artist;
            b.tooltip_text = "%s — %s · %s".printf (a.title, a.artist, a.summary ());
            break;
        }
        shelf.invalidate_filter ();
    }

    /// Covers that arrived: on the tiles, the album page and the discs.
    private void refresh_covers () {
        var c = shelf.get_first_child ();
        while (c != null) {
            var b = ((Gtk.FlowBoxChild) c).child;
            var a = b.get_data<Album> ("album");
            var v = b as Gtk.Button;
            if (a != null && v != null) {
                var pic = ((Gtk.Box) v.child).get_first_child () as Gtk.Image;
                if (pic != null) pic.paintable = cover_of (a);
            }
            c = c.get_next_sibling ();
        }
        if (album_view != null && pages.visible_child_name == "album") fill_album_page ();
        refresh_discs ();
        if (pages.visible_child_name == "podcasts") fill_shows ();
    }

    private async void load_library () {
        if (sample) return;
        shelf_or_empty.visible_child_name = "loading";
        var root = music_folder ();
        GenericArray<Album>? found = null;
        bool cut = false;
        SourceFunc back = load_library.callback;
        new Thread<void*> ("library", () => {
            var files = music_files_in (root);
            cut = files.length >= MUSIC_MAX_FILES;
            found = group_albums (files);
            Idle.add ((owned) back);
            return null;
        });
        yield;
        albums = found ?? new GenericArray<Album> ();
        fill_shelf ();
        if (cut) shelf_count.label += " · the first %s songs of your Music folder".printf (MUSIC_MAX_FILES.to_string ());
        find_inside_covers.begin ();
        // the album last on the deck, ready where it was
        if (album_now == null && last_album != "") {
            foreach (var a in albums) if (a.key == last_album) { load_album (a, 0, false); break; }
        }
    }

    // ── an album open ──

    private Gtk.Widget build_album_page () {
        album_page.margin_start = 24; album_page.margin_end = 24; album_page.margin_top = 16; album_page.margin_bottom = 14;
        return album_page;
    }

    private void open_album (Album a) {
        album_view = a;
        fill_album_page ();
        show_page ("album");
        read_tags.begin (a);
    }

    private void fill_album_page () {
        var a = album_view;
        // the old page's case and disc go from the lists kept in step
        for (int i = discs.length - 1; i >= 0; i--) if (discs[i].get_data<Album> ("album") != null) discs.remove_index (i);
        for (int i = case_covers.length - 1; i >= 0; i--) if (case_covers[i].get_data<Album> ("album") != null) case_covers.remove_index (i);
        var c = album_page.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); album_page.remove (c); c = n; }
        album_list = null;
        if (a == null) return;
        var left = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        left.width_request = 380;
        var back = new Gtk.Button.with_label ("← Albums");
        back.add_css_class ("flat");
        back.halign = Gtk.Align.START;
        back.clicked.connect (() => show_page ("shelf"));
        left.append (back);
        // the case, the disc halfway out of it (spinning when it's this album playing)
        left.append (case_and_disc (a, 280, 260, 110));
        var t = text (a.title, "title-2");
        t.wrap = true;
        t.margin_top = 10;
        left.append (t);
        left.append (text (a.artist));
        left.append (text (a.summary () + (a.year > 0 ? " · %d".printf (a.year) : ""), "caption dim-label"));
        var acts = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        acts.margin_top = 10;
        var play = Crimson.pill ("Play", true);
        play.clicked.connect (() => { set_shuffle (false); load_album (a, 0, true); });
        acts.append (play);
        var sh = Crimson.pill ("Shuffle");
        sh.clicked.connect (() => { set_shuffle (true); load_album (a, Random.int_range (0, int.max (1, a.tracks.length)), true); });
        acts.append (sh);
        var nx = Crimson.pill ("Play next");
        nx.tooltip_text = "Its songs after the one playing";
        nx.clicked.connect (() => {
            for (int i = a.tracks.length - 1; i >= 0; i--) queue.put_next (a.tracks[i]);
            if (queue.playing == null) next ();
            status_text = "“%s” plays next.".printf (a.title);
            refresh ();
        });
        acts.append (nx);
        left.append (acts);
        album_page.append (left);

        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        right.hexpand = true;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        head.margin_top = 36;
        head.margin_start = 12; head.margin_end = 12; head.margin_bottom = 6;
        var h1 = text ("#", "music-kicker");
        h1.width_chars = 3;
        head.append (h1);
        var h2 = text ("SONG", "music-kicker");
        h2.hexpand = true;
        head.append (h2);
        head.append (text ("LENGTH", "music-kicker", 1));
        right.append (head);
        right.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var list = new Gtk.ListBox ();
        list.add_css_class ("music-list");
        list.selection_mode = Gtk.SelectionMode.NONE;
        album_list = list;
        for (int i = 0; i < a.tracks.length; i++) list.append (track_row (a, i, true));
        list.row_activated.connect ((r) => load_album (a, r.get_index (), true));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = list;
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        right.append (scroll);
        album_page.append (right);
        refresh_discs ();
    }

    private Gtk.ListBoxRow track_row (Album a, int i, bool numbers) {
        var t = a.tracks[i];
        var r = new Gtk.ListBoxRow ();
        var h = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var n = text (track_label (t, i, a.multi_disc ()), "dim-label");
        n.width_chars = 4;
        h.append (n);
        var name = text (t.title);
        name.hexpand = true;
        name.ellipsize = Pango.EllipsizeMode.END;
        h.append (name);
        h.append (text (t.length > 0 ? video_time_text (t.length) : "", "dim-label", 1));
        r.child = h;
        if (album_now == a && queue.playing == t) r.add_css_class ("now");
        row_menu (r, t);
        r.tooltip_text = "Click to play it; right-click, or press the Menu key, to play it next";
        return r;
    }

    /// A row's menu, by right-click, the Menu key or Shift+F10: Play next for a song, Mark as heard for an episode.
    private void row_menu (Gtk.Widget row, Object item) {
        var click = new Gtk.GestureClick ();
        click.button = Gdk.BUTTON_SECONDARY;
        click.pressed.connect ((n, x, y) => show_menu (row, item, (int) x, (int) y));
        row.add_controller (click);
        var keys = new Gtk.ShortcutController ();
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("Menu|<Shift>F10"),
            new Gtk.CallbackAction ((w, args) => { show_menu (row, item, w.get_width () / 2, w.get_height () / 2); return true; })));
        row.add_controller (keys);
    }

    private void show_menu (Gtk.Widget row, Object item, int x, int y) {
        var m = new GLib.Menu ();
        var ep = item as Episode;
        if (item is Track) {
            m.append ("Play next", "win.track-next");
            m.append ("Add to Up next", "win.track-last");
        } else if (ep != null) {
            m.append (ep.heard ? "Mark as not heard" : "Mark as heard", "win.ep-heard");
            if (ep.file != null) m.append ("Delete the downloaded file", "win.ep-delete");
        }
        set_data<Object> ("menu-item", item);
        // one menu a row, kept until the row goes: taking a closed menu off its row right away can crash GTK
        // (gdk_surface_request_motion, seen on GTK 4.14 under X11)
        var pop = row.get_data<Gtk.PopoverMenu> ("menu");
        if (pop == null) {
            pop = new Gtk.PopoverMenu.from_model (m);
            pop.set_parent (row);
            pop.has_arrow = false;
            row.set_data<Gtk.PopoverMenu> ("menu", pop);
            unowned Gtk.PopoverMenu kept = pop;
            row.destroy.connect (() => kept.unparent ());
        } else pop.menu_model = m;
        pop.pointing_to = { x, y, 1, 1 };
        pop.popup ();
    }

    /// Titles, artists, numbers and lengths from the songs' own tags, read by GStreamer's discoverer.
    private async void read_tags (Album a) {
        if (sample || a.get_data<bool> ("tagged")) return;
        a.set_data<bool> ("tagged", true);
        Gst.PbUtils.Discoverer? disc_reader = null;
        try { disc_reader = new Gst.PbUtils.Discoverer (5 * Gst.SECOND); } catch (Error e) { return; }
        var by_uri = new HashTable<string, Track> (str_hash, str_equal);
        foreach (var t in a.tracks) if (t.path.has_prefix ("/")) by_uri.insert (File.new_for_path (t.path).get_uri (), t);
        if (by_uri.size () == 0) return;
        var album_artists = new HashTable<Track, string> (direct_hash, direct_equal);
        SourceFunc back = read_tags.callback;
        bool waiting = true;
        disc_reader.discovered.connect ((info, err) => {
            var t = by_uri.lookup (info.get_uri ());
            if (t != null && err == null) {
                var d = info.get_duration ();
                if (d != Gst.CLOCK_TIME_NONE && d > 0) t.length = (int64) (d / 1000000);
                var tags = info.get_tags ();
                if (tags != null) {
                    string s;
                    uint n;
                    if (tags.get_string (Gst.Tags.TITLE, out s) && s.strip () != "") t.title = s.strip ();
                    if (tags.get_string (Gst.Tags.ARTIST, out s) && s.strip () != "") t.artist = s.strip ();
                    if (tags.get_string (Gst.Tags.ALBUM, out s) && s.strip () != "") t.album = s.strip ();
                    if (tags.get_uint (Gst.Tags.TRACK_NUMBER, out n) && n > 0 && n < 1000) t.number = (int) n;
                    if (tags.get_uint (Gst.Tags.ALBUM_VOLUME_NUMBER, out n) && n > 0 && n < 100) t.disc = (int) n;
                    if (tags.get_string (Gst.Tags.ALBUM_ARTIST, out s) && s.strip () != "") album_artists.insert (t, s.strip ());
                    Gst.DateTime? dt = null;
                    if (tags.get_date_time (Gst.Tags.DATE_TIME, out dt) && dt != null && dt.has_year ()) a.year = dt.get_year ();
                    if (a.cover == null && a.get_data<Gdk.Texture> ("embedded") == null) {
                        var art = art_in (tags);
                        if (art != null) a.set_data<Gdk.Texture> ("embedded", art);
                    }
                }
            }
        });
        disc_reader.finished.connect (() => { if (waiting) { waiting = false; Idle.add ((owned) back); } });
        disc_reader.start ();
        foreach (var u in by_uri.get_keys ()) disc_reader.discover_uri_async (u);
        yield;
        disc_reader.stop ();
        // the album's name and artist from the tags, when they agree
        string? album_tag = a.tracks.length > 0 ? a.tracks[0].album : null;
        string? artist_tag = a.tracks.length > 0 ? a.tracks[0].artist : null;
        foreach (var t in a.tracks) { if (t.album != album_tag) album_tag = null; if (t.artist != artist_tag) artist_tag = null; }
        if (album_tag != null && album_tag != LOOSE_TRACKS) a.title = album_tag;
        // the album artist tag, when the songs carry one and agree (a guest on one song leaves the album its artist's)
        string? album_artist = null;
        bool agree = true;
        foreach (var t in a.tracks) {
            var v = album_artists.lookup (t);
            if (v == null) continue;
            if (album_artist == null) album_artist = v; else if (v != album_artist) agree = false;
        }
        if (album_artist != null && agree) a.artist = album_artist;
        else if (artist_tag != null) a.artist = artist_tag;
        if (folder_album (a)) put_in_order (a);
        refresh_tile (a);
        if (album_view == a && pages.visible_child_name == "album") fill_album_page ();
        if (album_now == a) fill_booklet ();
        refresh_covers ();
        refresh ();
    }

    /// An album from a folder (not files opened together, a CD or a podcast), whose songs go in their tagged order.
    private static bool folder_album (Album a) {
        return !a.key.has_prefix ("loaded:") && a.key != "cdda" && !a.key.has_prefix ("podcast:") && !a.key.has_prefix ("sample-");
    }

    /// The album's songs by disc and number now their tags are read. On the deck, what plays next follows the new
    /// order; a disc started from its start a moment ago starts again from its real first song.
    private void put_in_order (Album a) {
        if (album_now != a || queue.tracks != a.tracks) { sort_tracks (a.tracks); return; }
        var was = queue.playing;
        bool from_start = !queue.shuffle && queue.pos == 0 && was != null && was == queue.current;
        queue.sort_tracks ();
        if (!from_start || a.tracks.length == 0 || a.tracks[0] == was || queue.playing != was) return;
        if (!deck_loaded ()) { queue.jump (0); return; }
        if (deck_position () < 10000) { queue.jump (0); start (queue.playing, 0); }
    }

    // ── the deck ──

    // the deck as designed, for the window's first size (1180 × 720); in a larger window it's drawn larger, up to twice
    private const int DECK_BASE_WIDTH = 1180;
    private const int DECK_BASE_HEIGHT = 720;
    private const double DECK_MAX_ZOOM = 2.0;

    private Gtk.Widget build_deck () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        page.margin_start = 20; page.margin_end = 20; page.margin_top = 14; page.margin_bottom = 10;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        deck_status.add_css_class ("music-status");
        deck_status.valign = Gtk.Align.CENTER;
        deck_status.ellipsize = Pango.EllipsizeMode.END;
        deck_status.max_width_chars = 60;
        head.append (deck_status);
        var name = text ("MUSIC", "music-kicker");
        name.hexpand = true;
        head.append (name);
        var back = Crimson.pill ("← Your music");
        back.tooltip_text = "Back to the shelf (Esc)";
        back.clicked.connect (() => show_page (back_to));
        head.append (back);
        var m = Crimson.pill ("Mini deck");
        m.tooltip_text = "A small deck, for beside other work (M)";
        m.clicked.connect (show_mini);
        head.append (m);
        if (has_cd_drive () || sample) {
            var cd = Crimson.pill ("Audio CD");
            cd.clicked.connect (() => load_cd.begin ());
            head.append (cd);
        }
        var open = Crimson.pill ("Open…");
        open.clicked.connect (() => open_files.begin ());
        head.append (open);
        page.append (head);

        // the disc in its case
        var left = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        left.width_request = 330;
        left.valign = Gtk.Align.CENTER;
        uint discs_before = discs.length;
        var deck_case = case_and_disc (null, 230, 214, 112);
        for (uint i = discs_before; i < discs.length; i++) deck_discs.add (discs[i]);
        deck_case.halign = Gtk.Align.CENTER;
        left.append (deck_case);
        var ct = text ("", "heading", 0.5f);
        ct.margin_top = 14;
        ct.ellipsize = Pango.EllipsizeMode.END;
        ct.max_width_chars = 30;
        ct.set_data<string> ("what", "album");
        titles.add (ct);
        left.append (ct);
        var ca = text ("", "caption dim-label", 0.5f);
        ca.set_data<string> ("what", "album-artist");
        artists.add (ca);
        left.append (ca);
        // the faceplate
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        card.add_css_class ("music-card");
        card.add_css_class ("hifi");
        card.hexpand = true;
        var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        inner.vexpand = true;
        inner.valign = Gtk.Align.CENTER;
        inner.margin_start = 26; inner.margin_end = 26; inner.margin_top = 22; inner.margin_bottom = 22;
        inner.append (text ("NOW PLAYING", "music-kicker"));
        var nt = text ("", "now-title");
        nt.margin_top = 6;
        nt.ellipsize = Pango.EllipsizeMode.END;
        titles.add (nt);
        inner.append (nt);
        var na = text ("");
        na.ellipsize = Pango.EllipsizeMode.END;
        artists.add (na);
        inner.append (na);
        deck_source.xalign = 0;
        deck_source.add_css_class ("dim-label");
        deck_source.margin_top = 6;
        deck_source.margin_bottom = 14;
        deck_source.ellipsize = Pango.EllipsizeMode.END;
        inner.append (deck_source);
        inner.append (seek_row (false));
        var l = lcd (false);
        l.margin_top = 12;
        l.margin_bottom = 16;
        inner.append (l);
        inner.append (transport (false, true));
        var bottom = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bottom.margin_top = 18;
        var vol = volume_row (130);
        vol.hexpand = true;
        bottom.append (vol);
        bottom.append (key ("media-eject-symbolic", "Open the tray: stop, and take the disc out (E)", eject, true));
        inner.append (bottom);
        card.append (inner);
        // the booklet
        var book = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        book.add_css_class ("music-card");
        book.add_css_class ("liner-notes");
        book.width_request = 300;
        var bh = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        bh.margin_start = 14; bh.margin_end = 14; bh.margin_top = 14; bh.margin_bottom = 8;
        booklet_head.add_css_class ("music-kicker");
        booklet_head.xalign = 0;
        bh.append (booklet_head);
        booklet_title.add_css_class ("heading");
        booklet_title.xalign = 0;
        booklet_title.ellipsize = Pango.EllipsizeMode.END;
        bh.append (booklet_title);
        book.append (bh);
        booklet.add_css_class ("music-list");
        booklet.selection_mode = Gtk.SelectionMode.NONE;
        booklet.row_activated.connect ((r) => { if (album_now != null) load_album (album_now, r.get_index (), true); });
        var bs = new Gtk.ScrolledWindow ();
        bs.child = booklet;
        bs.vexpand = true;
        bs.hscrollbar_policy = Gtk.PolicyType.NEVER;
        book.append (bs);
        var acts = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        acts.margin_start = 10; acts.margin_end = 10; acts.margin_top = 8; acts.margin_bottom = 12;
        var nd = Crimson.pill ("Next disc");
        nd.tooltip_text = "The next album on the shelf (D)";
        nd.clicked.connect (next_disc);
        acts.append (nd);
        var up = Crimson.pill ("Up next");
        up.tooltip_text = "What plays after this one";
        var up_pop = new Gtk.Popover ();
        up_pop.set_parent (up);
        up.clicked.connect (() => { fill_up_next (up_pop); up_pop.popup (); });
        up.destroy.connect (() => up_pop.unparent ());
        acts.append (up);
        var cl = Crimson.pill ("Clear");
        cl.clicked.connect (eject);
        acts.append (cl);
        book.append (acts);
        // in a narrow window the case goes first, then the booklet
        var cols = new SideColumns (left, card, book, 18, false);
        cols.vexpand = true;
        page.append (cols);
        // in a large or maximised window the whole deck grows with it, rather than the faceplate stretching
        var zoom = new DeckZoom (page, DECK_BASE_WIDTH, DECK_BASE_HEIGHT, DECK_MAX_ZOOM);
        zoom.notify["zoom"].connect (() => { foreach (var d in deck_discs) d.zoom = zoom.zoom; });
        return zoom;
    }

    private void fill_booklet () {
        var c = booklet.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); booklet.remove (c); c = n; }
        var a = album_now;
        if (a == null) { booklet_head.label = "THE BOOKLET"; booklet_title.label = "No disc in the deck"; return; }
        booklet_head.label = "THE BOOKLET · " + a.summary ().up ();
        booklet_title.label = a.title;
        for (int i = 0; i < a.tracks.length; i++) booklet.append (track_row (a, i, true));
    }

    private void fill_up_next (Gtk.Popover pop) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        box.margin_start = 10; box.margin_end = 10; box.margin_top = 10; box.margin_bottom = 10;
        box.append (text ("UP NEXT", "music-kicker"));
        int shown = 0;
        foreach (var t in queue.next_up) { if (shown++ < 12) box.append (text ("%s — %s".printf (t.title, t.artist))); }
        for (int p = queue.pos + 1; p < queue.order.length && shown < 12; p++, shown++) {
            var t = queue.tracks[queue.order[p]];
            box.append (text ("%s — %s".printf (t.title, t.artist), "dim-label"));
        }
        if (shown == 0) box.append (text ("Nothing after this one.", "dim-label"));
        box.append (text ("Right-click a song in the booklet or an album, or press the Menu key on it, to put it next.", "caption dim-label"));
        pop.child = box;
    }

    // ── the bottom faceplate ──

    private Gtk.Box build_faceplate () {
        var left = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        left.width_request = 300;
        var db = new Gtk.Button ();
        db.add_css_class ("case-button");
        db.child = case_and_disc (null, 54, 50, 26);
        db.tooltip_text = "Open the deck: the disc spinning in its case";
        db.valign = Gtk.Align.CENTER;
        db.clicked.connect (() => show_page ("deck"));
        left.append (db);
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        names.valign = Gtk.Align.CENTER;
        var t = text ("", "heading");
        t.ellipsize = Pango.EllipsizeMode.END;
        t.max_width_chars = 30;
        titles.add (t);
        names.append (t);
        var a = text ("", "caption dim-label");
        a.ellipsize = Pango.EllipsizeMode.END;
        a.max_width_chars = 38;
        a.set_data<string> ("what", "artist-album");
        artists.add (a);
        names.append (a);
        left.append (names);
        var mid = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        mid.hexpand = true;
        mid.append (transport (true, true));
        mid.append (seek_row (true));
        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        right.width_request = 220;
        right.valign = Gtk.Align.CENTER;
        var l = lcd (true);
        l.halign = Gtk.Align.END;
        right.append (l);
        var v = volume_row (110);
        v.halign = Gtk.Align.END;
        right.append (v);
        // in a narrow window the display and volume go first (the deck has them), then the song's name
        var cols = new SideColumns (left, mid, right, 20, true);
        var f = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        f.add_css_class ("music-face");
        cols.hexpand = true;
        f.append (cols);
        return f;
    }

    // ── the mini deck ──

    public Gtk.Window mini_window () {
        if (mini != null) return mini;
        var w = new Gtk.Window ();
        w.application = application;
        w.title = "Music";
        w.set_default_size (420, 120);
        w.resizable = false;
        w.add_css_class ("music-window");
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        box.margin_start = 14; box.margin_end = 14; box.margin_top = 12; box.margin_bottom = 12;
        var db = new Gtk.Button ();
        db.add_css_class ("case-button");
        db.child = case_and_disc (null, 76, 70, 36);
        db.tooltip_text = "Back to the full window";
        db.valign = Gtk.Align.CENTER;
        db.clicked.connect (show_full);
        box.append (db);
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        col.hexpand = true;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var t = text ("", "heading");
        t.hexpand = true;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.max_width_chars = 22;
        titles.add (t);
        top.append (t);
        var tm = text ("00:00", "lcd-digits");
        lcd_times.add (tm);
        top.append (tm);
        col.append (top);
        var a = text ("", "caption dim-label");
        a.ellipsize = Pango.EllipsizeMode.END;
        artists.add (a);
        col.append (a);
        var s = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1000, 1);
        s.add_css_class ("music-seek");
        s.draw_value = false;
        s.change_value.connect ((scroll, val) => { var len = deck_length (); if (len > 0) deck_seek ((int64) (val / 1000.0 * len)); return false; });
        seeks.add (s);
        col.append (s);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.append (transport (true, false));
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        row.append (gap);
        var mv = volume_row (100);
        mv.get_last_child ().visible = false;
        row.append (mv);
        col.append (row);
        box.append (col);
        w.child = box;
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) box).add_controller (keys);
        w.close_request.connect (() => { show_full (); return true; });
        mini = w;
        refresh ();
        return w;
    }

    private void show_mini () {
        var w = mini_window ();
        w.present ();
        if (!sample) hide ();
    }

    private void show_full () {
        if (mini != null) mini.hide ();
        present ();
    }

    // ── podcasts ──

    private Gtk.Widget build_podcasts () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        page.margin_start = 20; page.margin_end = 20; page.margin_top = 14; page.margin_bottom = 12;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        head.append (tabs (false));
        pod_status.add_css_class ("caption");
        pod_status.add_css_class ("dim-label");
        pod_status.hexpand = true;
        pod_status.xalign = 0;
        pod_status.ellipsize = Pango.EllipsizeMode.END;
        head.append (pod_status);
        var check = Crimson.pill ("Check for new");
        check.clicked.connect (() => check_all.begin ());
        head.append (check);
        var add = Crimson.pill ("Add a podcast…", true);
        add.clicked.connect (() => add_window (false).present ());
        head.append (add);
        page.append (head);
        var body = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        body.vexpand = true;
        var left = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        left.add_css_class ("music-card");
        left.width_request = 250;
        var k = text ("YOUR PODCASTS", "music-kicker");
        k.margin_start = 16; k.margin_top = 12; k.margin_bottom = 6;
        left.append (k);
        show_list.add_css_class ("music-list");
        show_list.selection_mode = Gtk.SelectionMode.SINGLE;
        show_list.row_selected.connect ((r) => {
            if (r == null || filling_shows) return;
            show_now = r.get_data<Podcast> ("podcast");
            episodes_shown = EPISODES_SHOWN;
            fill_episodes ();
        });
        var ss = new Gtk.ScrolledWindow ();
        ss.child = show_list;
        ss.vexpand = true;
        ss.hscrollbar_policy = Gtk.PolicyType.NEVER;
        left.append (ss);
        body.append (left);
        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        right.hexpand = true;
        right.append (episode_head);
        var chead = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var et = text ("Episodes", "heading");
        et.hexpand = true;
        chead.append (et);
        chead.append (chips);
        right.append (chead);
        episode_list.add_css_class ("music-list");
        episode_list.selection_mode = Gtk.SelectionMode.NONE;
        var es = new Gtk.ScrolledWindow ();
        es.child = episode_list;
        es.vexpand = true;
        es.hscrollbar_policy = Gtk.PolicyType.NEVER;
        right.append (es);
        body.append (right);
        page.append (body);
        return page;
    }

    private Gdk.Texture? image_of (Podcast p) {
        var f = image_files.lookup (p.image);
        if (f != null) { var t = covers.get (f); if (t != null) return t; covers.want (f); }
        return null;
    }

    private Gtk.Widget small_cover (Podcast? p, int size) {
        Gdk.Texture? t = p != null ? image_of (p) : null;
        var pic = new Gtk.Image.from_paintable (t ?? made_cover (p != null ? p.feed : "all"));
        pic.pixel_size = size;
        pic.add_css_class ("cover");
        pic.overflow = Gtk.Overflow.HIDDEN;
        pic.valign = Gtk.Align.CENTER;
        return pic;
    }

    private void fill_shows () {
        var c = show_list.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); show_list.remove (c); c = n; }
        Gtk.ListBoxRow? pick = null;
        var all = new Gtk.ListBoxRow ();
        var ah = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        ah.append (glyph ("view-list-symbolic", 20));
        ah.append (text ("All podcasts"));
        all.child = ah;
        show_list.append (all);
        if (show_now == null) pick = all;
        foreach (var p in pods.podcasts) {
            var r = new Gtk.ListBoxRow ();
            var h = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            h.append (small_cover (p, 32));
            var n = text (p.title);
            n.hexpand = true;
            n.ellipsize = Pango.EllipsizeMode.END;
            h.append (n);
            int f = p.fresh_count ();
            if (f > 0) { var b = new Gtk.Label (f.to_string ()); b.add_css_class ("fresh-badge"); b.valign = Gtk.Align.CENTER; h.append (b); }
            r.child = h;
            r.set_data<Podcast> ("podcast", p);
            show_list.append (r);
            if (p == show_now) pick = r;
        }
        filling_shows = true;
        if (pick != null) show_list.select_row (pick);
        filling_shows = false;
        int total = pods.fresh_total ();
        foreach (var b in tab_pods) b.label = total > 0 ? "Podcasts · %d new".printf (total) : "Podcasts";
        if (!checking) pod_status.label = pods.podcasts.length == 0 ? "" :
            "%d podcasts%s".printf (pods.podcasts.length, pods.checked > 0 ? " · checked " + video_when_text (pods.checked, new DateTime.now_utc ().to_unix ()) : "");
        fill_episodes ();
    }

    private void fill_episodes () {
        var c = episode_head.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); episode_head.remove (c); c = n; }
        c = chips.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); chips.remove (c); c = n; }
        c = episode_list.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); episode_list.remove (c); c = n; }
        if (pods.podcasts.length == 0) {
            var e = Crimson.empty_state ("audio-x-generic-symbolic", "No podcasts yet",
                "Add one by its feed's address, find one in the podcast index, or bring your list from another podcast app (OPML).");
            e.vexpand = true;
            episode_list.append (e);
            return;
        }
        // one podcast: what it is, and how its episodes come
        var p = show_now;
        if (p != null) {
            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            box.add_css_class ("episode");
            box.append (small_cover (p, 64));
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            v.hexpand = true;
            v.append (text (p.title, "heading"));
            var d = text (p.description != "" ? p.description : (p.author != "" ? p.author : p.feed), "caption dim-label");
            d.wrap = true;
            d.lines = 2;
            d.ellipsize = Pango.EllipsizeMode.END;
            v.append (d);
            var auto = new Gtk.CheckButton.with_label ("Download the newest %d episodes by themselves".printf (AUTO_KEEP));
            auto.active = p.auto_download;
            var pod = p;
            auto.toggled.connect (() => { pod.auto_download = auto.active; pods.save (); if (auto.active) auto_downloads (pod); });
            v.append (auto);
            box.append (v);
            var un = Crimson.pill ("Unsubscribe");
            un.valign = Gtk.Align.START;
            un.clicked.connect (() => unsubscribe.begin (pod));
            box.append (un);
            episode_head.append (box);
        }
        var counts = new int[] { 0, 0, 0, 0 };
        var list = new GenericArray<Episode> ();
        int more = 0;
        foreach (var e in pods.episodes_of (p)) {
            counts[3]++;
            if (e.fresh && !e.heard) counts[0]++;
            if (e.in_progress) counts[1]++;
            if (e.file != null) counts[2]++;
            bool keep = episode_filter == "all" || (episode_filter == "new" && e.fresh && !e.heard) ||
                        (episode_filter == "progress" && e.in_progress) || (episode_filter == "downloaded" && e.file != null);
            if (!keep) continue;
            if (list.length < episodes_shown) list.add (e); else more++;
        }
        string[] ids = { "new", "progress", "downloaded", "all" };
        string[] names = { "New", "In progress", "Downloaded", "All" };
        for (int i = 0; i < 4; i++) {
            var b = new Gtk.Button.with_label (i < 3 ? "%s %d".printf (names[i], counts[i]) : names[i]);
            b.add_css_class ("chip");
            if (episode_filter == ids[i]) b.add_css_class ("on");
            var id = ids[i];
            b.clicked.connect (() => { episode_filter = id; episodes_shown = EPISODES_SHOWN; fill_episodes (); });
            chips.append (b);
        }
        if (list.length == 0) {
            var none = text (episode_filter == "new" ? "Nothing new. Check for new, or look at All." : "None here.", "dim-label");
            none.margin_top = 20;
            none.xalign = 0.5f;
            episode_list.append (none);
        }
        int64 now = new DateTime.now_utc ().to_unix ();
        var owners = pods.owners ();
        dl_rows.remove_all ();
        foreach (var e in list) episode_list.append (episode_row (e, owners.lookup (e), now));
        if (more > 0) {
            var b = Crimson.pill ("Show %d more".printf (int.min (more, EPISODES_SHOWN)));
            b.halign = Gtk.Align.CENTER;
            b.margin_top = 4; b.margin_bottom = 10;
            b.clicked.connect (() => { episodes_shown += EPISODES_SHOWN; fill_episodes (); });
            episode_list.append (b);
        }
    }

    /// A downloading episode's row, so its progress moves without the list being made again (which would also take
    /// the keyboard's focus away from it).
    private class DownloadRow : Object {
        public Gtk.Label meta;
        public Gtk.ProgressBar bar;
        public string before;           // the line's words before "downloading n%"
    }
    private HashTable<Episode, DownloadRow> dl_rows = new HashTable<Episode, DownloadRow> (direct_hash, direct_equal);

    private Gtk.Widget episode_row (Episode e, Podcast? p, int64 now) {
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        box.add_css_class ("episode");
        box.margin_bottom = 6;
        box.append (small_cover (p, 52));
        var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        v.hexpand = true;
        var t = text (e.title, "heading");
        t.ellipsize = Pango.EllipsizeMode.END;
        v.append (t);
        var bits = new StringBuilder (p != null ? p.title : "");
        var day = episode_day (e.date, now);
        if (day != "") bits.append (" · " + day);
        if (e.length > 0) bits.append (" · " + video_total_text (e.length));
        var dl = progress.lookup (e);
        double got = dl != null ? (double) dl : -1;
        var before = bits.str;
        if (dl != null) bits.append (got >= 0 ? " · downloading %d%%".printf ((int) (got * 100)) : " · downloading");
        else if (e.heard) bits.append (" · heard");
        else if (e.in_progress) bits.append (" · left at " + video_time_text (e.position));
        else if (e.fresh) bits.append (" · new");
        if (e.file != null && dl == null) bits.append (" · downloaded");
        var meta = text (bits.str, "caption dim-label");
        meta.ellipsize = Pango.EllipsizeMode.END;
        v.append (meta);
        if (e.description != "") {
            var about = text (e.description, "caption");
            about.wrap = true;
            about.lines = 2;
            about.ellipsize = Pango.EllipsizeMode.END;
            about.opacity = 0.8;
            about.margin_top = 2;
            v.append (about);
        }
        var bar = new Gtk.ProgressBar ();
        bar.add_css_class ("thin-bar");
        bar.width_request = 220;
        bar.halign = Gtk.Align.START;
        bar.fraction = dl != null ? double.max (0, got) : (e.length > 0 ? (double) e.position / e.length : 0.0);
        bar.visible = dl != null || e.in_progress;
        v.append (bar);
        if (dl != null) { var d = new DownloadRow (); d.meta = meta; d.bar = bar; d.before = before; dl_rows.insert (e, d); }
        box.append (v);
        var acts = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        acts.valign = Gtk.Align.CENTER;
        var ep = e;
        if (dl != null) {
            var cancel = Crimson.pill ("Cancel");
            cancel.clicked.connect (() => { var cc = downloading.lookup (ep); if (cc != null) cc.cancel (); });
            acts.append (cancel);
        } else if (e.file == null && !sample) {
            var down = Crimson.pill ("Download");
            down.clicked.connect (() => download.begin (ep));
            acts.append (down);
        }
        var play = Crimson.pill (e.in_progress ? "Carry on" : "Play", e.file != null || e.in_progress);
        play.tooltip_text = e.file != null ? "Play it from this computer" : "Play it from the podcast's site, without downloading";
        play.clicked.connect (() => play_episode (ep));
        acts.append (play);
        box.append (acts);
        // right-click, the Menu key or Shift+F10: mark it, or delete its file
        var row = new Gtk.ListBoxRow ();
        row.activatable = false;
        row.child = box;
        row_menu (row, ep);
        return row;
    }

    private void episode_actions () {
        var next_one = new SimpleAction ("track-next", null);
        next_one.activate.connect (() => {
            var t = get_data<Object> ("menu-item") as Track;
            if (t == null) return;
            queue.put_next (t);
            status_text = "“%s” plays next.".printf (t.title);
            refresh ();
        });
        add_action (next_one);
        var last_one = new SimpleAction ("track-last", null);
        last_one.activate.connect (() => {
            var t = get_data<Object> ("menu-item") as Track;
            if (t == null) return;
            queue.put_last (t);
            status_text = "“%s” is in Up next.".printf (t.title);
            refresh ();
        });
        add_action (last_one);
        var heard = new SimpleAction ("ep-heard", null);
        heard.activate.connect (() => {
            var e = get_data<Object> ("menu-item") as Episode;
            if (e == null) return;
            e.heard = !e.heard;
            e.fresh = false;
            if (e.heard) e.position = 0;
            pods.save ();
            fill_shows ();
        });
        add_action (heard);
        var del = new SimpleAction ("ep-delete", null);
        del.activate.connect (() => {
            var e = get_data<Object> ("menu-item") as Episode;
            if (e == null || e.file == null) return;
            FileUtils.remove (e.file);
            e.file = null;
            pods.save ();
            fill_episodes ();
        });
        add_action (del);
    }

    private Soup.Session session () {
        if (soup == null) {
            soup = new Soup.Session ();
            soup.user_agent = "CrimsonBanner-Music";
            soup.timeout = 30;
        }
        return soup;
    }

    private async string? fetch_text (string url, Cancellable? cancel = null) throws Error {
        var msg = new Soup.Message ("GET", url);
        if (msg == null) throw new IOError.INVALID_ARGUMENT ("that isn't a web address");
        var bytes = yield session ().send_and_read_async (msg, Priority.DEFAULT, cancel);
        if (msg.status_code < 200 || msg.status_code >= 300) throw new IOError.FAILED ("the site answered %u %s", msg.status_code, msg.reason_phrase ?? "");
        unowned uint8[] data = bytes.get_data ();
        var s = new StringBuilder.sized (data.length + 1);
        s.append_len ((string) data, data.length);
        return s.str;
    }

    /// A podcast's picture, kept in ~/.cache/redstaros/music.
    private async void fetch_image (string url) {
        if (url == "" || image_files.lookup (url) != null) return;
        var dir = Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "music");
        var file = Path.build_filename (dir, Checksum.compute_for_string (ChecksumType.SHA1, url) + ".img");
        if (!FileUtils.test (file, FileTest.EXISTS)) {
            try {
                var msg = new Soup.Message ("GET", url);
                if (msg == null) return;
                var bytes = yield session ().send_and_read_async (msg, Priority.LOW, null);
                if (msg.status_code < 200 || msg.status_code >= 300) return;
                DirUtils.create_with_parents (dir, 0700);
                FileUtils.set_data (file, bytes.get_data ());
            } catch (Error e) { return; }
        }
        image_files.insert (url, file);
        covers.want (file);
    }

    public async string? subscribe (string feed_url, bool auto) {
        var url = feed_url.strip ();
        if (!(url.has_prefix ("https://") || url.has_prefix ("http://"))) return "That isn't a web address (it should start with https://).";
        if (pods.find (url) != null) return "You already have that podcast.";
        string text;
        try { text = yield fetch_text (url); } catch (Error e) { return "Couldn't get the feed: " + e.message + "."; }
        var fresh = parse_feed (text, url);
        if (fresh == null) return "That address isn't a podcast's feed.";
        var p = new Podcast ();
        p.feed = url;
        p.auto_download = auto;
        merge_feed (p, fresh, true);
        p.checked = new DateTime.now_utc ().to_unix ();
        pods.podcasts.add (p);
        pods.save ();
        yield fetch_image (p.image);
        show_now = p;
        fill_shows ();
        auto_downloads (p);
        return null;
    }

    private async void unsubscribe (Podcast p) {
        var a = yield Crimson.ask (this, "Unsubscribe from %s?".printf (p.title),
            "Its episodes go from the list. Downloaded files stay in Music/Podcasts until you delete them.", { "Cancel", "Unsubscribe" }, 0, 1, true);
        if (a != 1) return;
        pods.podcasts.remove (p);
        if (show_now == p) show_now = null;
        pods.save ();
        fill_shows ();
    }

    private void check_when_due () {
        if (pods.podcasts.length > 0 && new DateTime.now_utc ().to_unix () - pods.checked > 86400) check_all.begin ();
    }

    public async void check_all () {
        if (checking || sample) return;
        checking = true;
        int n = 0, added = 0;
        foreach (var p in pods.podcasts) {
            n++;
            pod_status.label = "Checking %d of %d…".printf (n, pods.podcasts.length);
            try {
                var text = yield fetch_text (p.feed);
                var fresh = parse_feed (text, p.feed);
                if (fresh != null) { added += merge_feed (p, fresh, false); p.checked = new DateTime.now_utc ().to_unix (); }
            } catch (Error e) { }
            fetch_image.begin (p.image);
            auto_downloads (p);
        }
        pods.checked = new DateTime.now_utc ().to_unix ();
        pods.save ();
        checking = false;
        fill_shows ();
        if (added <= 0) pod_status.label = "Nothing new";
        else if (added == 1) pod_status.label = "1 new episode";
        else pod_status.label = "%d new episodes".printf (added);
    }

    private void auto_downloads (Podcast p) {
        if (sample) return;
        foreach (var e in to_download (p)) if (downloading.lookup (e) == null) download.begin (e);
    }

    private async void download (Episode e) {
        var p = pods.podcast_of (e);
        if (p == null || downloading.lookup (e) != null) return;
        var cancel = new Cancellable ();
        downloading.insert (e, cancel);
        progress.insert (e, 0.0);
        fill_episodes ();
        var target = episode_path (p, e, music_folder ());
        try {
            DirUtils.create_with_parents (Path.get_dirname (target), 0755);
            var msg = new Soup.Message ("GET", e.url);
            if (msg == null) throw new IOError.INVALID_ARGUMENT ("not a web address");
            var input = yield session ().send_async (msg, Priority.LOW, cancel);
            if (msg.status_code < 200 || msg.status_code >= 300) throw new IOError.FAILED ("the site answered %u", msg.status_code);
            int64 total = msg.response_headers.get_content_length ();
            if (total <= 0) total = e.size;
            var part = File.new_for_path (target + ".part");
            var output = yield part.replace_async (null, false, FileCreateFlags.REPLACE_DESTINATION, Priority.LOW, cancel);
            int64 done = 0;
            int64 shown = 0;
            if (total <= 0) progress.insert (e, -1.0);      // its size unknown: what has come so far
            while (true) {
                var chunk = yield input.read_bytes_async (65536, Priority.LOW, cancel);
                if (chunk.get_size () == 0) break;
                yield output.write_bytes_async (chunk, Priority.LOW, cancel);
                done += chunk.get_size ();
                if (total > 0) progress.insert (e, (double) done / total);
                var now = get_monotonic_time ();
                if (now - shown > 500000) { shown = now; show_progress (e, done); }
            }
            yield output.close_async (Priority.LOW, null);
            FileUtils.rename (target + ".part", target);
            e.file = target;
        } catch (Error err) {
            FileUtils.remove (target + ".part");
            if (!(err is IOError.CANCELLED)) pod_status.label = "Couldn't download “%s”: %s".printf (e.title, err.message);
        }
        downloading.remove (e);
        progress.remove (e);
        pods.save ();
        fill_episodes ();
    }

    /// A download's progress on its row, if the row is in the list.
    private void show_progress (Episode e, int64 done) {
        var row = dl_rows.lookup (e);
        var got = progress.lookup (e);
        if (row == null || got == null) return;
        double f = (double) got;
        if (f >= 0) {
            row.meta.label = row.before + " · downloading %d%%".printf ((int) (f * 100));
            row.bar.fraction = f;
        } else {
            row.meta.label = row.before + " · downloading, " + format_size ((uint64) done);
            row.bar.pulse ();
        }
    }

    private void play_episode (Episode e) {
        var p = pods.podcast_of (e);
        bool here = e.file != null && FileUtils.test (e.file, FileTest.IS_REGULAR);
        if (!here && !web_address (e.url)) { pod_status.label = "“%s” isn't on the web, so Music won't open it.".printf (e.title); return; }
        var t = new Track ();
        t.path = here ? e.file : e.url;
        t.title = e.title;
        t.artist = p != null ? p.title : "";
        t.album = p != null ? p.title : "";
        t.length = e.length;
        t.podcast = p != null ? p.feed : null;
        t.episode = e.id;
        e.fresh = false;
        var a = new Album ();
        a.key = "podcast:" + (p != null ? p.feed : "");
        a.title = p != null ? p.title : "Podcast";
        a.artist = p != null ? p.author : "";
        if (p != null) { var f = image_files.lookup (p.image); if (f != null) a.cover = f; }
        a.tracks.add (t);
        save_place ();
        album_now = a;
        queue.load (a.tracks, 0);
        fill_booklet ();
        start (t, e.in_progress ? int64.max (0, e.position - 5000) : 0);
        pods.save ();
        fill_shows ();
    }

    private Episode? episode_of (Track? t) {
        if (t == null || t.podcast == null) return null;
        var p = pods.find (t.podcast);
        return p != null ? p.find (t.episode) : null;
    }

    // ── adding a podcast ──

    public Gtk.Window add_window (bool as_main) {
        var w = new Gtk.Window ();
        w.title = "Add a podcast";
        if (as_main) w.application = application; else { w.transient_for = this; w.modal = true; }
        w.set_default_size (580, 680);
        w.add_css_class ("music-window");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = 22; box.margin_end = 22; box.margin_top = 18; box.margin_bottom = 18;
        var find = new Gtk.SearchEntry ();
        find.placeholder_text = "Find a podcast in the index";
        var results = new Gtk.ListBox ();
        results.add_css_class ("music-list");
        results.selection_mode = Gtk.SelectionMode.NONE;
        var rs = new Gtk.ScrolledWindow ();
        rs.child = results;
        rs.vexpand = true;
        rs.min_content_height = 260;
        rs.hscrollbar_policy = Gtk.PolicyType.NEVER;
        var found = text ("", "caption dim-label");
        var auto = new Gtk.CheckButton.with_label ("Download the newest %d episodes by themselves".printf (AUTO_KEEP));
        auto.active = true;
        Act search_now = () => { };
        if (pods.index_on) {
            box.append (text ("Find a podcast", "heading"));
            box.append (find);
            box.append (found);
            box.append (rs);
        }
        box.append (text (pods.index_on ? "Or add one by its feed's address" : "Add a podcast by its feed's address", "heading"));
        var feed_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var feed = new Gtk.Entry ();
        feed.placeholder_text = "https://… (the podcast's RSS feed)";
        feed.hexpand = true;
        feed_row.append (feed);
        var sub = Crimson.pill ("Subscribe", true);
        feed_row.append (sub);
        box.append (feed_row);
        var said = text ("", "caption");
        said.wrap = true;
        box.append (said);
        box.append (auto);
        var index_name = pods.index.replace ("https://", "").replace ("http://", "");
        var note = text (pods.index_on
            ? "Searching asks the podcast index (%s, community-run) for what you type; nothing else. Music reads your podcasts' feeds when you choose Check for new, and once a day while it runs. No account, no listening history.".printf (index_name)
            : "Music reads your podcasts' feeds when you choose Check for new, and once a day while it runs. No account, no listening history.", "caption dim-label");
        note.wrap = true;
        box.append (note);
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var opml = new Gtk.Button.with_label ("Import a list (OPML)…");
        opml.add_css_class ("flat");
        foot.append (opml);
        var export = new Gtk.Button.with_label ("Export…");
        export.add_css_class ("flat");
        export.sensitive = pods.podcasts.length > 0;
        foot.append (export);
        var idx = new Gtk.Button.with_label ("Index…");
        idx.add_css_class ("flat");
        idx.tooltip_text = "Which podcast index to search, or none";
        var ipop = new Gtk.Popover ();
        ipop.set_parent (idx);
        idx.clicked.connect (() => ipop.popup ());
        idx.destroy.connect (() => ipop.unparent ());
        var ib = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        ib.margin_start = 12; ib.margin_end = 12; ib.margin_top = 12; ib.margin_bottom = 12;
        var on = new Gtk.CheckButton.with_label ("Search a podcast index");
        on.active = pods.index_on;
        ib.append (on);
        var server = new Gtk.Entry ();
        server.text = pods.index;
        server.width_chars = 34;
        ib.append (server);
        ib.append (text ("Any server with gpodder.net's API: gpodder.net, or one your organisation runs (mygpo).", "caption dim-label"));
        ipop.child = ib;
        ipop.closed.connect (() => {
            var s = server.text.strip ();
            pods.index_on = on.active;
            if (s.has_prefix ("https://") || s.has_prefix ("http://")) pods.index = s;
            if (!sample) pods.save ();
        });
        foot.append (idx);
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        foot.append (gap);
        var close = Crimson.pill ("Close");
        close.clicked.connect (() => w.close ());
        foot.append (close);
        box.append (foot);
        w.child = box;

        Act subscribe_feed = () => {
            sub.sensitive = false;
            said.label = "Reading the feed…";
            subscribe.begin (feed.text, auto.active, (o, r) => {
                var why = subscribe.end (r);
                sub.sensitive = true;
                if (why == null) { said.label = "Subscribed."; feed.text = ""; show_page ("podcasts"); }
                else said.label = why;
            });
        };
        sub.clicked.connect (() => subscribe_feed ());
        feed.activate.connect (() => subscribe_feed ());
        uint pending = 0;
        Cancellable? asking = null;
        search_now = () => {
            if (sample) return;    // the screenshot's results, no network
            var q = find.text.strip ();
            var c = results.get_first_child ();
            while (c != null) { var n = c.get_next_sibling (); results.remove (c); c = n; }
            if (q.length < 2) { found.label = ""; return; }
            found.label = "Searching…";
            if (asking != null) asking.cancel ();
            var mine = new Cancellable ();
            asking = mine;
            fetch_text.begin (index_search_url (pods.index, q), mine, (o, r) => {
                string? json = null;
                try { json = fetch_text.end (r); } catch (Error e) { if (!mine.is_cancelled ()) found.label = "The index didn't answer: " + e.message + ". You can still add a podcast by its address."; return; }
                if (mine.is_cancelled ()) return;
                var hits = parse_index (json);
                found.label = hits.length == 0 ? "Nothing found." : "";
                for (int i = 0; i < hits.length && i < 30; i++) results.append (hit_row (hits[i], auto, found));
            });
        };
        find.search_changed.connect (() => {
            if (pending != 0) Source.remove (pending);
            pending = Timeout.add (450, () => { pending = 0; search_now (); return GLib.Source.REMOVE; });
        });
        opml.clicked.connect (() => import_opml.begin (w, said));
        export.clicked.connect (() => export_opml.begin (w, said));
        if (sample && as_main) {
            find.text = "tenants";
            var hits = new GenericArray<IndexHit> ();
            string[,] s = { { "Housing Now", "Rent, repairs and the people organising for them, every week." },
                            { "The Organiser’s Hour", "Stories and skills from people building unions where they work and live." },
                            { "Tenants’ Assembly Radio", "From the meetings of a tenants’ assembly: what was decided, and why." } };
            for (int i = 0; i < 3; i++) { var h = new IndexHit (); h.title = s[i, 0]; h.description = s[i, 1]; h.feed = "https://example.org/%d".printf (i); hits.add (h); }
            foreach (var h in hits) results.append (hit_row (h, auto, found));
            found.label = "3 found";
        }
        return w;
    }

    private Gtk.Widget hit_row (IndexHit h, Gtk.CheckButton auto, Gtk.Label said) {
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        box.margin_top = 4; box.margin_bottom = 4;
        var pic = new Gtk.Image.from_paintable (made_cover (h.feed));
        pic.pixel_size = 48;
        pic.add_css_class ("cover");
        pic.overflow = Gtk.Overflow.HIDDEN;
        pic.valign = Gtk.Align.CENTER;
        box.append (pic);
        if (h.logo != "" && !sample) {
            fetch_image.begin (h.logo, (o, r) => {
                fetch_image.end (r);
                var f = image_files.lookup (h.logo);
                if (f != null) { var t = covers.get (f); if (t != null) pic.paintable = t; else covers.ready.connect ((ff, tt) => { if (ff == f) pic.paintable = tt; }); }
            });
        }
        var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        v.hexpand = true;
        var t = text (h.title, "heading");
        t.ellipsize = Pango.EllipsizeMode.END;
        v.append (t);
        var d = text (h.description, "caption dim-label");
        d.wrap = true;
        d.lines = 2;
        d.ellipsize = Pango.EllipsizeMode.END;
        v.append (d);
        box.append (v);
        var have = pods.find (h.feed) != null;
        var b = Crimson.pill (have ? "Subscribed" : "Subscribe", !have);
        b.sensitive = !have;
        b.valign = Gtk.Align.CENTER;
        b.clicked.connect (() => {
            b.sensitive = false;
            b.label = "SUBSCRIBING…";
            subscribe.begin (h.feed, auto.active, (o, r) => {
                var why = subscribe.end (r);
                b.label = why == null ? "SUBSCRIBED" : "SUBSCRIBE";
                b.sensitive = why != null;
                if (why != null) said.label = why;
            });
        });
        box.append (b);
        return box;
    }

    private async void import_opml (Gtk.Window parent, Gtk.Label said) {
        var d = new Gtk.FileDialog ();
        d.title = "Import a list of podcasts";
        var f = new Gtk.FileFilter ();
        f.name = "Podcast lists (OPML)";
        f.add_suffix ("opml");
        f.add_suffix ("xml");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        try {
            var file = yield d.open (parent, null);
            if (file == null || file.get_path () == null) return;
            string text;
            FileUtils.get_contents (file.get_path (), out text);
            var feeds = parse_opml (text);
            int ok = 0, n = 0;
            foreach (var u in feeds) {
                n++;
                said.label = "Adding %d of %d…".printf (n, feeds.length);
                var why = yield subscribe (u, false);
                if (why == null) ok++;
            }
            said.label = feeds.length == 0 ? "That list has no podcasts in it." : "Added %d of %d.".printf (ok, feeds.length);
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED || e is Gtk.DialogError.CANCELLED)) said.label = "Couldn't read that list: %s.".printf (e.message);
        }
    }

    private async void export_opml (Gtk.Window parent, Gtk.Label said) {
        var d = new Gtk.FileDialog ();
        d.title = "Export your podcasts";
        d.initial_name = "podcasts.opml";
        try {
            var file = yield d.save (parent, null);
            if (file == null || file.get_path () == null) return;
            FileUtils.set_contents (file.get_path (), make_opml (pods.podcasts));
            said.label = "Saved your %d podcasts to %s.".printf (pods.podcasts.length, file.get_basename ());
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED || e is Gtk.DialogError.CANCELLED)) said.label = "Couldn't save the list: %s.".printf (e.message);
        }
    }

    // ── playing ──

    private void load_album (Album a, int start_at, bool play) {
        save_place ();
        album_now = a;
        last_album = a.key;
        queue.load (a.tracks, start_at);
        fill_booklet ();
        read_tags.begin (a);
        if (play) start (queue.playing, 0);
        else { status_text = null; refresh (); }
    }

    private void start (Track? t, int64 at) {
        if (t == null) return;
        status_text = null;
        if (sample) { refresh (); return; }
        if (player == null || player.bin == null) { refresh (); return; }
        string uri = t.path.has_prefix ("/") ? File.new_for_path (t.path).get_uri () : t.path;
        player.open (uri, at);
        refresh ();
        if (mpris != null) mpris.changed ();
    }

    private void on_ended () {
        var e = episode_of (queue.playing);
        if (e != null) { e.heard = true; e.position = 0; e.fresh = false; pods.save (); fill_episodes (); }
        var n = queue.after_end ();
        if (n == null) { player.stop (); refresh (); if (mpris != null) mpris.changed (); return; }
        start (n, 0);
    }

    /// A song that can't play (a damaged file, a podcast's site gone) is skipped, said on the deck; Music stops only
    /// once every song, or ten in a row, have failed.
    private void on_failed (string why) {
        var t = queue.playing;
        var name = t != null ? t.title : "this";
        var n = queue.after_failure ();
        if (n == null) {
            status_text = "Can't play “%s”: %s".printf (name, why);
            refresh ();
            if (mpris != null) mpris.changed ();
            return;
        }
        // after the bus message that told it, not inside it
        Idle.add (() => {
            start (n, 0);
            status_text = "Skipped “%s”: %s".printf (name, why);
            refresh ();
            return GLib.Source.REMOVE;
        });
    }

    private void on_tags (Gst.TagList list) {
        var t = queue.playing;
        if (t == null) return;
        string s;
        bool changed = false;
        if (t.path.has_prefix ("cdda://")) return;
        if (t.podcast == null) {
            if (list.get_string (Gst.Tags.TITLE, out s) && s.strip () != "" && s != t.title) { t.title = s.strip (); changed = true; }
            if (list.get_string (Gst.Tags.ARTIST, out s) && s.strip () != "" && s != t.artist) { t.artist = s.strip (); changed = true; }
        }
        // a cover inside the file, for a disc that has none beside it
        if (album_now != null && album_now.cover == null && album_now.get_data<Gdk.Texture> ("embedded") == null) {
            var art = art_in (list);
            if (art != null) { album_now.set_data<Gdk.Texture> ("embedded", art); changed = true; refresh_covers (); }
        }
        if (changed) { refresh (); if (mpris != null) mpris.changed (); }
    }

    private void play_pause () {
        if (queue.playing == null) {
            if (album_now != null && album_now.tracks.length > 0) { queue.load (album_now.tracks, 0); start (queue.playing, 0); }
            else if (albums.length > 0) load_album (albums[0], 0, true);
            else open_files.begin ();
            return;
        }
        if (sample) return;
        if (!player.loaded) { start (queue.playing, current_resume ()); return; }
        if (player.playing) { player.pause (); save_place (); } else player.play ();
        refresh ();
        if (mpris != null) mpris.changed ();
    }

    private int64 current_resume () {
        var e = episode_of (queue.playing);
        return e != null && e.in_progress ? int64.max (0, e.position - 5000) : 0;
    }

    private void next () {
        save_place ();
        var t = queue.next ();
        if (t != null) start (t, 0); else refresh ();
    }

    private void previous () {
        if (player != null && player.position_ms () > 3000) { player.seek_to (0); return; }
        save_place ();
        var t = queue.previous ();
        if (t != null) start (t, 0);
    }

    private void set_shuffle (bool on) { queue.set_shuffle (on); save_memory (); refresh (); }
    private void toggle_shuffle () { set_shuffle (!queue.shuffle); }

    private void cycle_repeat () {
        queue.repeat = video_next_repeat (queue.repeat);
        save_memory ();
        refresh ();
    }

    private void toggle_mute () { muted = !muted; if (player != null) player.set_volume (volume_pct, muted); save_memory (); refresh (); }

    private void next_disc () {
        if (albums.length == 0) return;
        int at = -1;
        for (int i = 0; i < albums.length; i++) if (albums[i] == album_now) at = i;
        load_album (albums[(at + 1) % albums.length], 0, true);
    }

    private void eject () {
        save_place ();
        if (player != null) player.stop ();
        bool was_cd = album_now != null && album_now.key == "cdda";
        album_now = null;
        queue.load (new GenericArray<Track> ());
        fill_booklet ();
        if (was_cd) { try { Process.spawn_command_line_async ("eject /dev/sr0"); } catch (Error e) { } }
        refresh ();
        if (mpris != null) mpris.changed ();
    }

    private async void load_cd () {
        status_text = "Reading the CD…";
        refresh ();
        int n = 12;
        if (!sample) n = yield cd_track_count ("/dev/sr0");
        if (n <= 0) { status_text = "There's no audio CD in the drive."; refresh (); return; }
        var a = new Album ();
        a.key = "cdda";
        a.title = "Audio CD";
        a.artist = "The disc in the drive";
        for (int i = 1; i <= n; i++) {
            var t = new Track ();
            t.path = "cdda://%d".printf (i);
            t.title = "Track %d".printf (i);
            t.artist = "Audio CD";
            t.album = "Audio CD";
            t.number = i;
            a.tracks.add (t);
        }
        load_album (a, 0, true);
        show_page ("deck");
    }

    public void open_paths (string[] paths) {
        string[] files = {};
        foreach (var p in paths) {
            if (FileUtils.test (p, FileTest.IS_DIR)) { foreach (var f in music_files_in (p)) files += f; }
            else if (music_file (p)) files += p;
        }
        if (files.length == 0) { status_text = "Nothing there Music can play."; refresh (); return; }
        load_album (loose_album (files), 0, true);
        show_page ("deck");
    }

    private async void open_files () {
        var d = new Gtk.FileDialog ();
        d.title = "Open songs";
        var f = new Gtk.FileFilter ();
        f.name = "Music";
        foreach (var e in MUSIC_EXTENSIONS) f.add_suffix (e.substring (1));
        f.add_mime_type ("audio/*");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        d.initial_folder = File.new_for_path (music_folder ());
        try {
            var files = yield d.open_multiple (this, null);
            string[] paths = {};
            for (uint i = 0; i < files.get_n_items (); i++) { var x = (File) files.get_item (i); if (x.get_path () != null) paths += x.get_path (); }
            if (paths.length > 0) open_paths (paths);
        } catch (Error e) { }
    }

    /// Where an episode was left, and the deck's place, so little is lost.
    private void save_place () {
        if (sample || player == null) return;
        var e = episode_of (queue.playing);
        if (e != null && player.loaded) {
            var pos = player.position_ms ();
            if (pos > 0 && !e.heard) { e.position = pos; if (player.length_ms > 0) e.length = player.length_ms; pods.save (); }
        }
    }

    private void tick () {
        if (sample || player == null) return;
        update_time ();
        var now = get_monotonic_time () / 1000000;
        if (now - last_saved > 15 && player.playing) { last_saved = now; save_place (); }
    }

    // ── showing it ──

    private void show_page (string name) {
        if (name != "deck") back_to = name;
        pages.visible_child_name = name;
        faceplate.visible = name != "deck";
        foreach (var b in tab_albums) { if (name == "shelf" || name == "album") b.add_css_class ("on"); else b.remove_css_class ("on"); }
        foreach (var b in tab_pods) { if (name == "podcasts") b.add_css_class ("on"); else b.remove_css_class ("on"); }
        if (name == "podcasts") fill_shows ();
        if (name == "deck") fill_booklet ();
        if (name == "podcasts") title = "Music — Podcasts";
        else if (queue.playing != null) title = "Music — " + (album_now != null ? album_now.title : queue.playing.title);
        else title = "Music";
    }

    private void update_time () {
        int64 pos = deck_position (), len = deck_length ();
        syncing = true;
        foreach (var l in elapsed) l.label = video_time_text (pos);
        foreach (var l in totals) l.label = len > 0 ? video_time_text (len) : "0:00";
        foreach (var l in lcd_times) l.label = lcd_time (pos);
        foreach (var s in seeks) { s.sensitive = len > 0; if (len > 0) s.set_value (pos * 1000.0 / len); else s.set_value (0); }
        syncing = false;
    }

    private void refresh_discs () {
        bool playing = deck_playing ();
        foreach (var pic in case_covers) {
            var of = pic.get_data<Album> ("album");
            var a = of ?? album_now;
            pic.paintable = cover_of (a);
            pic.opacity = a != null ? 1 : 0.25;
        }
        foreach (var d in discs) {
            var of = d.get_data<Album> ("album");
            d.spinning = playing && (of == null || of == album_now) && !sample;
        }
    }

    private void refresh () {
        var t = queue.playing;
        bool playing = deck_playing ();
        bool loaded = deck_loaded ();
        foreach (var k in play_keys) {
            k.child = glyph (playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic", k.has_css_class ("small") ? 15 : 18);
            k.tooltip_text = playing ? "Pause (Space)" : "Play (Space)";
        }
        foreach (var k in shuffle_keys) { if (queue.shuffle) k.add_css_class ("on"); else k.remove_css_class ("on"); }
        foreach (var k in repeat_keys) {
            if (queue.repeat != "off") k.add_css_class ("on"); else k.remove_css_class ("on");
            k.tooltip_text = "Repeat: " + (queue.repeat == "one" ? "this one" : queue.repeat) + " (R)";
        }
        foreach (var l in titles) {
            var what = l.get_data<string> ("what");
            if (what == "album") l.label = album_now != null ? album_now.title : "No disc";
            else l.label = t != null ? t.title : (album_now != null ? album_now.title : "Nothing playing");
        }
        foreach (var l in artists) {
            var what = l.get_data<string> ("what");
            if (what == "album-artist") l.label = album_now != null ? album_now.artist + (album_now.year > 0 ? " · %d".printf (album_now.year) : "") : "Open the shelf, or drop songs here";
            else if (what == "artist-album") {
                if (t == null) l.label = "Pick an album, or a podcast";
                else if (t.album != "" && t.album != t.artist) l.label = "%s · %s".printf (t.artist, t.album);
                else l.label = t.artist;
            }
            else l.label = t != null ? t.artist : "";
        }
        foreach (var l in lcd_tracks) l.label = queue.track_text ();
        foreach (var f in flags) {
            var name = f.get_data<string> ("flag");
            bool on = (name == "PLAY" && playing) || (name == "PAUSE" && loaded && !playing) || (name == "SHUFFLE" && queue.shuffle) ||
                      (name == "REPEAT" && queue.repeat != "off") || (name == "1" && queue.repeat == "one");
            if (on) f.add_css_class ("on"); else f.remove_css_class ("on");
        }
        syncing = true;
        foreach (var v in volumes) v.set_value (volume_pct);
        syncing = false;
        foreach (var l in volume_texts) l.label = muted ? "Muted" : "%d%%".printf (volume_pct);
        foreach (var m in mute_keys) {
            ((Gtk.Image) m.child).icon_name = muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic";
            m.tooltip_text = muted ? "Unmute (U)" : "Mute (U)";
            m.update_property (Gtk.AccessibleProperty.LABEL, "Mute", -1);
            m.update_state (Gtk.AccessibleState.PRESSED, muted ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
        }
        deck_status.label = status_text != null ? status_text : "";
        deck_status.visible = status_text != null;
        string source = "";
        if (t != null) {
            if (t.podcast != null) source = episode_of (t) != null && episode_of (t).file != null ? "A podcast episode, downloaded" : "A podcast episode, from its site";
            else if (t.path.has_prefix ("cdda://")) source = "From the CD in the drive";
            else if (t.path.has_prefix (music_folder () + "/") || !t.path.has_prefix ("/")) source = "From your Music folder";
            else source = "From " + Path.get_basename (Path.get_dirname (t.path));
        }
        deck_source.label = source;
        update_time ();
        refresh_discs ();
        // the playing row, wherever a list of the disc shows: the booklet, and the album page when it's that album
        mark_playing (booklet, album_now, t);
        if (album_list != null) mark_playing (album_list, album_view == album_now ? album_view : null, t);
        if (pages.visible_child_name != "podcasts") show_page_title ();
    }

    private void mark_playing (Gtk.ListBox list, Album? a, Track? t) {
        int i = 0;
        for (var c = list.get_first_child (); c != null; c = c.get_next_sibling (), i++) {
            if (a != null && t != null && i < a.tracks.length && a.tracks[i] == t) c.add_css_class ("now"); else c.remove_css_class ("now");
        }
    }

    private void show_page_title () {
        title = queue.playing != null ? "Music — " + (album_now != null ? album_now.title : queue.playing.title) : "Music";
    }

    private bool on_key (uint k, uint code, Gdk.ModifierType mods) {
        var focus = get_focus ();
        bool typing = focus is Gtk.Text || focus is Gtk.Entry || focus is Gtk.SearchEntry;
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0;
        if (ctrl && k == Gdk.Key.o) { open_files.begin (); return true; }
        if (ctrl && k == Gdk.Key.f) { show_page ("shelf"); search.grab_focus (); return true; }
        if (typing || ctrl) return false;
        switch (k) {
        case Gdk.Key.space: play_pause (); return true;
        case Gdk.Key.j: previous (); return true;
        case Gdk.Key.l: next (); return true;
        case Gdk.Key.Left: deck_seek (deck_position () - 5000); return true;
        case Gdk.Key.Right: deck_seek (deck_position () + 5000); return true;
        case Gdk.Key.x: toggle_shuffle (); return true;
        case Gdk.Key.r: cycle_repeat (); return true;
        case Gdk.Key.d: next_disc (); return true;
        case Gdk.Key.u: toggle_mute (); return true;
        case Gdk.Key.e: eject (); return true;
        case Gdk.Key.m: show_mini (); return true;
        case Gdk.Key.Escape:
            if (pages.visible_child_name == "deck") { show_page (back_to); return true; }
            if (pages.visible_child_name == "album") { show_page ("shelf"); return true; }
            return false;
        case Gdk.Key.F5: load_library.begin (); return true;
        default: return false;
        }
    }

    // ── what's kept ──

    private void load_memory () {
        string text;
        try { FileUtils.get_contents (memory_file, out text); } catch (Error e) { return; }
        var o = json_object (text);
        if (o == null) return;
        if (o.has_member ("volume")) volume_pct = clamp_int ((int) o.get_int_member ("volume"), 0, 100);
        muted = o.has_member ("muted") && o.get_boolean_member ("muted");
        queue.shuffle = o.has_member ("shuffle") && o.get_boolean_member ("shuffle");
        var r = jtext (o, "repeat");
        queue.repeat = r == "all" || r == "one" ? r : "off";
        last_album = jtext (o, "album") ?? "";
    }

    private uint save_pending;

    /// Kept a moment after the last change: a volume slider dragged writes the file once, not at every step.
    private void save_memory_soon () {
        if (save_pending != 0) Source.remove (save_pending);
        save_pending = Timeout.add (700, () => { save_pending = 0; save_memory (); return GLib.Source.REMOVE; });
    }

    private void save_memory () {
        if (save_pending != 0) { Source.remove (save_pending); save_pending = 0; }
        if (sample) return;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("volume"); b.add_int_value (volume_pct);
        b.set_member_name ("muted"); b.add_boolean_value (muted);
        b.set_member_name ("shuffle"); b.add_boolean_value (queue.shuffle);
        b.set_member_name ("repeat"); b.add_string_value (queue.repeat);
        b.set_member_name ("album"); b.add_string_value (album_now != null && !album_now.key.has_prefix ("loaded:") && album_now.key != "cdda" && !album_now.key.has_prefix ("podcast:") ? album_now.key : last_album);
        b.end_object ();
        try {
            DirUtils.create_with_parents (Path.get_dirname (memory_file), 0700);
            FileUtils.set_contents (memory_file, json_text (b.get_root (), true));
        } catch (Error e) { }
    }

    // ── Deck (for MPRIS) ──

    public bool deck_playing () { return sample ? queue.playing != null : player != null && player.playing; }
    public bool deck_loaded () { return sample ? queue.playing != null : player != null && player.loaded; }
    public Track? deck_track () { return queue.playing; }
    public string? deck_art () { return album_now != null ? album_now.cover : null; }
    public int64 deck_position () { return sample ? sample_time : player != null ? player.position_ms () : 0; }
    public int64 deck_length () {
        if (sample) return queue.playing != null ? queue.playing.length : 0;
        if (player != null && player.length_ms > 0) return player.length_ms;
        return queue.playing != null ? queue.playing.length : 0;
    }
    public int deck_volume () { return volume_pct; }
    public void deck_set_volume (int pct) {
        volume_pct = clamp_int (pct, 0, 100);
        muted = false;
        if (player != null) player.set_volume (volume_pct, muted);
        save_memory_soon ();
        refresh ();
        if (mpris != null) mpris.changed ();
    }
    public void deck_play_pause () { play_pause (); }
    public void deck_play () { if (!deck_playing ()) play_pause (); }
    public void deck_pause () { if (deck_playing ()) play_pause (); }
    public void deck_stop () { save_place (); if (player != null) player.stop (); refresh (); if (mpris != null) mpris.changed (); }
    public void deck_next () { next (); }
    public void deck_previous () { previous (); }
    public void deck_seek (int64 ms) { if (player != null) { player.seek_to (ms); update_time (); if (mpris != null) mpris.seeked (ms); } }
    public void deck_open (string path) { open_paths ({ path }); }
    public void deck_raise () { show_full (); }
    public void deck_quit () { close (); }

    // ── the samples CI draws (no sound, no network) ──

    private void fill_sample (string page) {
        string[,] list = {
            { "Songs of the Mill Towns", "The Union Hall Band" }, { "Harbour Lights", "Marta Ilić" }, { "Night Train North", "Ola Sund Quartet" },
            { "The Long Strike", "Various artists" }, { "Field Recordings", "Anna Petrov" }, { "Copper Wire", "The Linemen" },
            { "Kitchen Table", "Dee & Ruth" }, { "Slow River", "Joaquín Reyes" }, { "Common Ground", "Hana Sato" },
            { "Brass for the Marchers", "Eastside Brass" }, { "Lullabies for Nights Out", "Ines Mora" }, { "Spring Assembly", "Choir of the 4th Ward" }
        };
        string[] songs = { "Morning Shift", "The Loom Song", "Picket Line in Winter", "Bread and Roses", "Company Town", "Hands of the River",
                           "Night School", "Twelve Hours", "The Last Whistle", "Strike Fund Waltz", "Home by the Mill" };
        int[] lens = { 192, 245, 228, 221, 260, 182, 235, 271, 178, 216, 252 };
        for (int i = 0; i < list.length[0]; i++) {
            var a = new Album ();
            a.key = "sample-" + list[i, 0];
            a.title = list[i, 0];
            a.artist = list[i, 1];
            a.year = 1981 + i;
            for (int j = 0; j < (i == 0 ? 11 : 9); j++) {
                var t = new Track ();
                t.path = Path.build_filename (music_folder (), list[i, 0], "%02d.flac".printf (j + 1));
                t.title = i == 0 ? songs[j] : "Song %d".printf (j + 1);
                t.artist = a.artist;
                t.album = a.title;
                t.number = j + 1;
                t.length = lens[j % lens.length] * 1000;
                a.tracks.add (t);
            }
            albums.add (a);
        }
        fill_shelf ();
        album_now = albums[0];
        queue.shuffle = true;
        queue.load (albums[0].tracks, 3, 7);
        queue.set_shuffle (true, 7);
        volume_pct = 72;
        // podcasts
        string[] shows = { "The Organiser’s Hour", "Housing Now", "Shop Floor Stories", "History from Below", "Night Shift Radio", "Co-op Kitchen" };
        int64 now = new DateTime.now_utc ().to_unix ();
        for (int i = 0; i < shows.length; i++) {
            var p = new Podcast ();
            p.feed = "https://example.org/feed/%d".printf (i);
            p.title = shows[i];
            p.description = "A sample podcast for the screenshots.";
            pods.podcasts.add (p);
        }
        string[,] eps = {
            { "0", "Ep. 112: Building a tenants’ union from one building", "0", "3120", "new" },
            { "0", "Ep. 111: What a strike fund is for", "4", "2820", "down" },
            { "1", "Rent control, explained without the jargon", "1", "2280", "new" },
            { "3", "The mill girls of Lowell", "7", "3840", "progress" },
            { "2", "Night shift at the bakery", "11", "1740", "progress" }
        };
        string[] abouts = {
            "Three neighbours, one leaking roof and a landlord who wouldn't answer: how a single building became a union, and what they'd do differently.",
            "Where the money comes from, who decides how it's spent, and why a fund that's never used can still win a strike.",
            "What rent control does and doesn't do, the arguments against it, and what the cities that have it found.",
            "The women who ran New England's first factories, and the strikes of 1834 and 1836.",
            "A night with the bakers who start work at ten so the city has bread at six."
        };
        for (int i = 0; i < eps.length[0]; i++) {
            var e = new Episode ();
            e.id = "s%d".printf (i);
            e.title = eps[i, 1];
            e.date = now - int.parse (eps[i, 2]) * 86400;
            e.length = int.parse (eps[i, 3]) * 1000;
            e.url = "https://example.org/%d.mp3".printf (i);
            e.fresh = eps[i, 4] == "new";
            e.description = abouts[i];
            if (eps[i, 4] == "down") e.file = "/sample/ep.mp3";
            if (eps[i, 4] == "progress") e.position = e.length * 45 / 100;
            pods.podcasts[int.parse (eps[i, 0])].episodes.add (e);
        }
        pods.checked = now - 1200;
        fill_booklet ();
        refresh ();
        if (page == "album") open_album (albums[0]);
        else if (page == "deck") show_page ("deck");
        else if (page == "podcasts") show_page ("podcasts");
        else show_page ("shelf");
    }
}

/// Holds one widget and says when its width changes (after the layout, so what it sets lands on the next one).
class WidthWatch : Gtk.Widget {
    private Gtk.Widget? kid;
    private int last = -1;
    public signal void width_changed (int width);

    public override Gtk.SizeRequestMode get_request_mode () {
        return kid != null ? kid.get_request_mode () : Gtk.SizeRequestMode.CONSTANT_SIZE;
    }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = 0; nat = 0; min_base = -1; nat_base = -1;
        if (kid != null) kid.measure (o, for_size, out min, out nat, out min_base, out nat_base);
    }

    public void set_child (Gtk.Widget w) {
        kid = w;
        w.set_parent (this);
    }

    public override void size_allocate (int width, int height, int baseline) {
        if (kid != null) kid.allocate (width, height, baseline, null);
        if (width == last) return;
        last = width;
        Idle.add (() => { width_changed (width); return GLib.Source.REMOVE; });
    }

    public override void dispose () {
        if (kid != null) { kid.unparent (); kid = null; }
        base.dispose ();
    }
}
