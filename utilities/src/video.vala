// SPDX-License-Identifier: GPL-3.0-or-later
// Video: films, recordings and clips, on GStreamer (playbin): the picture, then the deck's faceplate under it (the
// seek bar; Open and the deck's display; previous, play and next; the volume; speed, repeat, subtitles, the sound's
// language, the playlist and full screen). The playlist opens beside the picture; with nothing open, a place to drop
// videos and "Carry on watching", where each was left. Both show each video's thumbnail (videothumbs.vala). In full
// screen the controls fade away during playback when the pointer rests. The picture comes through GTK 4's own video
// sink when it's installed (gst-plugin-gtk4), else as frames copied from an appsink. A DVD, in the drive, as an image
// or as a folder, plays from its menu (dvdplayer.vala).
//   crimson-video [FILE…] [--sample [playing|playlist|empty|fullscreen]] [--screenshot FILE]
//   crimson-video --thumbnail VIDEO      its thumbnail made, for the window (videothumbs.vala)
using Utility;

int main (string[] args) {
    if (args.length == 3 && args[1] == "--thumbnail") return make_video_thumbnail (args[2]);
    string page = "playing";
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
    return Utility.run ("org.redstaros.Video", rest, (app, s) => new VideoWindow (app, s, page));
}

class VideoWindow : Gtk.ApplicationWindow, ManyOpener {
    private bool sample;
    private Player? player;
    private VideoList list = new VideoList ();
    private VideoMemory memory = new VideoMemory (VideoMemory.default_file ());
    private VideoThumbs thumbs = new VideoThumbs ();
    private DiscWatch drives = new DiscWatch ();
    private uint notice_off;
    private string? subtitle_file_for;          // the video the loaded subtitle file goes with
    private string? subtitle_path;

    private Gtk.Overlay stage = new Gtk.Overlay ();
    private Gtk.Box bezel = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);     // the set's case round the screen
    private Gtk.Box glass = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);     // the screen's curve and sheen, over the picture
    private Gtk.Picture picture = new Gtk.Picture ();
    private Gtk.Box empty_view = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 28);
    private Gtk.Box recent_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box recent_list = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Label notice = new Gtk.Label ("");
    private Gtk.Label sample_caption = new Gtk.Label ("");
    private Gtk.Revealer fs_controls = new Gtk.Revealer ();
    private Gtk.Box fs_top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Label fs_title = new Gtk.Label ("");
    private Gtk.Label fs_sub = new Gtk.Label ("");
    private Gtk.Box fs_slot = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box face_slot = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box face = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Revealer list_reveal = new Gtk.Revealer ();
    private Gtk.ListBox list_box = new Gtk.ListBox ();
    private Gtk.Label list_summary = new Gtk.Label ("");

    private Gtk.Label time_now = new Gtk.Label ("0:00");
    private Gtk.Label time_all = new Gtk.Label ("0:00");
    private Gtk.Scale seek = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1000, 1);
    private Gtk.Label lcd_label;
    private Gtk.Label lcd_track = new Gtk.Label ("--/--");
    private Gtk.Label lcd_time = new Gtk.Label ("0:00");
    private Gtk.Label flag_play = new Gtk.Label ("PLAY");
    private Gtk.Label flag_pause = new Gtk.Label ("PAUSE");
    private Gtk.Label flag_repeat = new Gtk.Label ("REPEAT");
    private Gtk.Box face_left = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Box fs_left = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Button play_key = new Gtk.Button ();
    private Gtk.Button back_key;
    private Gtk.Button prev_key;
    private Gtk.Button next_key;
    private Gtk.Button ahead_key;
    private Gtk.Button mute_key = new Gtk.Button ();
    private Gtk.Scale volume = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 1);
    private Gtk.Label volume_pct = new Gtk.Label ("80%");
    private Gtk.Box pills = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.MenuButton speed_pill = new Gtk.MenuButton ();
    private Gtk.MenuButton speed_pill_fs = new Gtk.MenuButton ();
    private Gtk.Button repeat_pill;
    private Gtk.MenuButton subs_pill = new Gtk.MenuButton ();
    private Gtk.MenuButton subs_pill_fs = new Gtk.MenuButton ();
    private Gtk.MenuButton audio_pill = new Gtk.MenuButton ();
    private Gtk.Button list_pill;
    private Gtk.Button disc_pill;               // play the DVD in the drive; its menu, once it's playing
    private Gtk.Button disc_open;
    private Gtk.Button full_pill;
    private GLib.Menu speed_menu = new GLib.Menu ();
    private GLib.Menu subs_menu = new GLib.Menu ();
    private GLib.Menu audio_menu = new GLib.Menu ();

    private bool full;
    private int64 hide_at;
    private VideoPointer pointer_motion = new VideoPointer ();
    private bool pointer_down;
    private bool context_open;
    private bool was_playing;
    private uint idle_cookie;
    private uint tick;
    private bool dragging;
    private int64 last_saved;
    private bool syncing;

    private static bool css_added;

    public VideoWindow (Gtk.Application app, bool sample, string page) {
        Object (application: app, title: "Video");
        this.sample = sample;
        set_default_size (1040, 660);
        video_css ();
        // the picture's room stays dark, whatever the theme
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        Crimson.Theme.apply_mode (Crimson.Mode.DARK, accent);
        if (!sample) Crimson.Theme.follow ();
        add_css_class ("video-window");
        Crimson.glass_window (this);
        Crimson.on_glass (face_slot);
        if (!sample) memory.load ();
        else { memory.volume = 80; memory.subtitles = true; }
        thumbs.sample = sample;

        build_stage ();
        build_face ();
        build_list ();
        build_actions ();
        var middle = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        middle.vexpand = true;
        bezel.add_css_class ("video-bezel");
        bezel.append (stage);
        middle.append (bezel);
        middle.append (list_reveal);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (middle);
        face_slot.append (face);
        root.append (face_slot);
        child = root;

        if (!sample) {
            player = new Player ();
            if (player.problem != null) notice_say (player.problem);
            if (player.paintable != null) picture.paintable = player.paintable;
            player.frame.connect ((t) => picture.paintable = t);
            player.ended.connect (on_ended);
            player.failed.connect ((why) => notice_say (player.dvd != null ? "This DVD can't be played: " + why : "This video can't be played: %s. If it says a plugin or decoder is missing, install gst-libav and gst-plugins-good from Software.".printf (why)));
            player.changed.connect (refresh);
            player.tracks.connect (() => { fill_track_menus (); refresh_disc (); });
            player.lacking.connect ((what) => { notice_say (what); notice_off = Timeout.add_seconds (12, () => { notice_off = 0; notice.visible = false; return Source.REMOVE; }); });
            drives.changed.connect (discs_changed);
            drives.start.begin ();
            player.set_volume (memory.volume, memory.muted);
            player.rate = memory.speed;
            tick = Timeout.add (250, () => { update_time (); return GLib.Source.CONTINUE; });
        }

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        // (the window's: the button that opened a video goes away with the focus, and the keys should still be heard)
        ((Gtk.Widget) this).add_controller (keys);
        // a DVD's menu has the arrows and Enter before whichever button has the focus, unless one of ours is open
        var disc_keys = new Gtk.EventControllerKey ();
        disc_keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        disc_keys.key_pressed.connect ((k, code, mods) => in_disc_menu () && (get_focus () == null || get_focus ().get_ancestor (typeof (Gtk.Popover)) == null) && disc_key (k));
        ((Gtk.Widget) this).add_controller (disc_keys);
        // Observe input before the sliders, buttons and menus handle it, without claiming it.
        var activity = new Gtk.EventControllerLegacy ();
        activity.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        activity.event.connect (on_activity);
        ((Gtk.Widget) root).add_controller (activity);
        close_request.connect (() => { drives.stop (); remember_place (); memory.save (); if (player != null) player.stop (); if (tick > 0) Source.remove (tick); return false; });

        refresh_settings ();
        list_reveal.reveal_child = memory.show_list;
        if (sample) fill_sample (page);
        refresh ();
    }

    private static void video_css () {
        if (css_added) return;
        css_added = true;
        var p = new Gtk.CssProvider ();
        p.load_from_string ("""
            .video-stage { background-color: #000000; border-radius: 10px; }
            /* the set stands in the window's glass: its case is dark metal round the screen */
            .video-bezel { margin: 8px 8px 6px; padding: 12px; border-radius: 16px; background-color: #1B1B1E;
                background-image: linear-gradient(to bottom, #2C2C31, #17171A 60%, #111113);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px rgba(0, 0, 0, 0.62), 0 2px rgba(255, 255, 255, 0.16); }
            .video-bezel > .video-stage { box-shadow: 0 0 0 1px #000000, 0 0 0 3px #26262B, 0 1px 0 3px rgba(255, 255, 255, 0.08); }
            .video-bezel.full { margin: 0; padding: 0; background: none; box-shadow: none; }
            .video-bezel.full > .video-stage { border-radius: 0; box-shadow: none; }
            .video-glass { border-radius: 10px;
                background-image: linear-gradient(160deg, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 38%);
                box-shadow: inset 0 0 28px rgba(0, 0, 0, 0.55), inset 0 2px 6px rgba(0, 0, 0, 0.6); }
            .video-face { padding: 4px 16px 14px; }
            .video-face.floating { background-color: rgba(20, 20, 23, 0.88); border: 1px solid rgba(255, 255, 255, 0.12); border-radius: 14px; padding: 12px 18px 14px; }
            .video-time { font-size: 12px; color: @muted; font-feature-settings: "tnum"; }
            .video-lcd { border-radius: 8px; padding: 4px 12px; }
            .video-lcd .lcd-label { font-size: 9px; color: @muted; text-shadow: none; }
            .video-lcd .lcd-digits { font-size: 18px; }
            .video-flag { font-size: 9px; font-weight: bold; letter-spacing: 0.6px; color: #3A2A2C; }
            .video-flag.on { color: @lcd_digit; }
            button.deck-key { min-width: 46px; min-height: 40px; padding: 0; border-radius: 10px; border: none;
                              background-image: linear-gradient(#3A3A40, #26262B 55%, #1C1C20); color: #DCDCE3;
                              box-shadow: inset 0 1px rgba(255, 255, 255, 0.16), 0 0 0 1px #000000, 0 2px #000000, 0 3px 7px rgba(0, 0, 0, 0.55); }
            button.deck-key:hover { background-image: linear-gradient(#44444B, #2C2C31 55%, #202024); }
            button.deck-key:active { background-image: linear-gradient(#18181B, #222226); transform: translateY(1px);
                              box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.7), 0 0 0 1px #000000, 0 1px rgba(255, 255, 255, 0.06); }
            button.deck-key.small { min-width: 40px; min-height: 34px; border-radius: 9px; font-size: 11px; font-weight: bold; }
            button.deck-key.main { min-width: 58px; min-height: 48px; border-radius: 12px; border: none; background-color: @accent; color: #FFFFFF;
                              background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 55%, rgba(0, 0, 0, 0.22));
                              box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.45), 0 2px shade(@accent, 0.40), 0 3px 9px alpha(@accent, 0.40); }
            button.deck-key.main:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.22), rgba(0, 0, 0, 0.05));
                              box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), 0 0 0 1px shade(@accent, 0.45), 0 0 10px alpha(@accent, 0.55); }
            .high-contrast .video-bezel, .high-contrast .video-face { background: black; box-shadow: none; }
            .high-contrast .video-bezel > .video-stage { box-shadow: 0 0 0 1px white; }
            .high-contrast .video-glass { background: none; box-shadow: none; }
            .high-contrast button.deck-key { background: black; border: 1px solid white; box-shadow: none; transform: none; }
            .high-contrast button.deck-key.main { border: 2px solid white; }
            menubutton.pill > button { background-color: @card; border: 1px solid @border; border-radius: 999px; padding: 5px 12px; min-height: 16px; font-size: 11px; font-weight: bold; }
            menubutton.pill > button:hover { background-color: @hover; }
            menubutton.pill.on > button { background-color: @accent_soft; border-color: @accent; color: @accent_text; }
            .video-face button.pill { padding: 5px 12px; font-size: 11px; }
            .video-list list { background: none; }
            .video-list row { padding: 7px 8px; border-radius: 6px; margin: 1px 6px; }
            .video-list row.now { background-color: @accent_soft; box-shadow: inset 0 0 0 1px @accent; }
            .video-list row:selected { background-color: @hover; }
            .video-list row.now:selected { background-color: @accent_soft; }
            button.deck-key:disabled { opacity: 0.45; }
            .video-thumb { border-radius: 4px; background-color: #24242A; min-width: 64px; min-height: 36px; color: #6E6E78; }
            .video-drop { border: 2px dashed @border; border-radius: 12px; padding: 24px; }
            .video-drop.over { border-color: @accent; background-color: @accent_soft; }
            .video-recent { background-color: @panel; border: 1px solid @panel_border; border-radius: 12px; padding: 16px 14px; }
            .video-recent button { padding: 6px 4px; border-radius: 6px; }
            .video-bar { min-height: 3px; border-radius: 2px; background-color: rgba(255, 255, 255, 0.15); }
            .video-bar > trough, .video-bar > trough > progress { min-height: 3px; border-radius: 2px; }
            progressbar.video-bar > trough > progress { background-color: @accent; }
            .video-caption { background-color: rgba(0, 0, 0, 0.6); color: #FFFFFF; padding: 3px 10px; border-radius: 4px; font-size: 17px; }
            .video-fs-top { background-image: linear-gradient(rgba(0, 0, 0, 0.7), rgba(0, 0, 0, 0)); padding: 22px 24px 40px 28px; }
            .video-fs-title { font-size: 18px; font-weight: 600; color: #FFFFFF; }
            .video-notice { background-color: rgba(20, 20, 23, 0.9); border: 1px solid @panel_border; border-radius: 12px; padding: 14px 18px; color: #FFFFFF; }
            scale.video-seek trough, scale.video-volume trough { min-height: 4px; border-radius: 2px; background-color: rgba(255, 255, 255, 0.15); }
            scale.video-seek highlight { background-color: @accent; border-radius: 2px; }
            scale.video-volume highlight { background-color: #DCDCE3; border-radius: 2px; }
            scale.video-seek slider, scale.video-volume slider { min-width: 14px; min-height: 14px; margin: -5px; border-radius: 7px; background-color: #FFFFFF; border: none; box-shadow: none; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    // ── building ──

    private static Gtk.Image glyph (string name) {
        var i = new Gtk.Image.from_icon_name (name);
        i.pixel_size = 18;
        return i;
    }

    private Gtk.Button key (string icon, string tip, string? css = null) {
        var b = new Gtk.Button ();
        b.child = glyph (icon);
        b.add_css_class ("deck-key");
        if (css != null) b.add_css_class (css);
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.valign = Gtk.Align.CENTER;
        return b;
    }

    private void build_stage () {
        stage.add_css_class ("video-stage");
        stage.hexpand = true;
        stage.vexpand = true;
        picture.content_fit = Gtk.ContentFit.CONTAIN;
        picture.can_shrink = true;
        stage.child = picture;
        stage.overflow = Gtk.Overflow.HIDDEN;
        glass.add_css_class ("video-glass");
        glass.can_target = false;
        stage.add_overlay (glass);

        // nothing open: the place to drop videos, and where each was left
        empty_view.halign = Gtk.Align.CENTER;
        empty_view.valign = Gtk.Align.CENTER;
        var drop = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        drop.add_css_class ("video-drop");
        drop.set_size_request (400, 300);
        drop.valign = Gtk.Align.CENTER;
        var icon = new Gtk.Image.from_icon_name ("video-x-generic-symbolic");
        icon.pixel_size = 34;
        icon.add_css_class ("dim-label");
        icon.margin_top = 40;
        drop.append (icon);
        var t = new Gtk.Label ("Drop videos here");
        t.add_css_class ("heading");
        drop.append (t);
        var d = Crimson.muted ("Films, recordings and clips of any common kind: MP4, MKV, WebM, AVI. They play in the order you drop them.");
        d.wrap = true;
        d.justify = Gtk.Justification.CENTER;
        d.max_width_chars = 40;
        drop.append (d);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.halign = Gtk.Align.CENTER;
        row.margin_top = 6;
        var open = Crimson.pill ("Open videos…", true);
        open.clicked.connect (() => open_files.begin ());
        row.append (open);
        var folder = Crimson.pill ("Open a folder…");
        folder.clicked.connect (() => open_folder.begin ());
        row.append (folder);
        disc_open = Crimson.pill ("Play the DVD");
        disc_open.visible = false;
        disc_open.halign = Gtk.Align.CENTER;
        disc_open.clicked.connect (play_disc);
        drop.append (row);
        drop.append (disc_open);
        empty_view.append (drop);
        recent_box.add_css_class ("video-recent");
        recent_box.width_request = 360;
        recent_box.valign = Gtk.Align.CENTER;
        var k = Crimson.kicker ("Carry on watching");
        k.margin_start = 4;
        recent_box.append (k);
        recent_box.append (recent_list);
        var foot = Crimson.muted ("Video remembers where you stopped, on this computer only. Right-click one to forget it.");
        foot.wrap = true;
        foot.xalign = 0;
        foot.max_width_chars = 44;
        foot.margin_start = 4;
        foot.add_css_class ("caption");
        recent_box.append (foot);
        empty_view.append (recent_box);
        stage.add_overlay (empty_view);

        sample_caption.add_css_class ("video-caption");
        sample_caption.halign = Gtk.Align.CENTER;
        sample_caption.valign = Gtk.Align.END;
        sample_caption.margin_bottom = 14;
        sample_caption.visible = false;
        stage.add_overlay (sample_caption);

        notice.add_css_class ("video-notice");
        notice.wrap = true;
        notice.max_width_chars = 60;
        notice.halign = Gtk.Align.CENTER;
        notice.valign = Gtk.Align.CENTER;
        notice.visible = false;
        stage.add_overlay (notice);

        // full screen: the title on top, the controls floating at the bottom
        fs_top.add_css_class ("video-fs-top");
        fs_top.valign = Gtk.Align.START;
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        names.hexpand = true;
        fs_title.add_css_class ("video-fs-title");
        fs_title.xalign = 0;
        fs_sub.xalign = 0;
        fs_sub.add_css_class ("caption");
        names.append (fs_title);
        names.append (fs_sub);
        fs_top.append (names);
        var exit = Crimson.pill ("Exit full screen (Esc)");
        exit.valign = Gtk.Align.START;
        exit.clicked.connect (() => set_full (false));
        fs_top.append (exit);
        var bars = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        bars.append (fs_top);
        fs_slot.vexpand = true;
        fs_slot.valign = Gtk.Align.END;
        fs_slot.margin_start = 120; fs_slot.margin_end = 120; fs_slot.margin_bottom = 28;
        bars.append (fs_slot);
        fs_controls.child = bars;
        fs_controls.transition_type = Gtk.RevealerTransitionType.CROSSFADE;
        fs_controls.visible = false;
        stage.add_overlay (fs_controls);

        // dropping videos (and a subtitle file) on it
        var target = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        target.enter.connect ((x, y) => { drop.add_css_class ("over"); return Gdk.DragAction.COPY; });
        target.leave.connect (() => drop.remove_css_class ("over"));
        target.drop.connect ((v, x, y) => {
            drop.remove_css_class ("over");
            var files = (Gdk.FileList) v.get_boxed ();
            string[] videos = {};
            foreach (var f in files.get_files ()) {
                var p = f.get_path ();
                if (p == null) continue;
                if (subtitle_file (p) && list.current != null) { use_subtitles (p); continue; }
                if (dvd_at (p)) videos += p;
                else if (FileUtils.test (p, FileTest.IS_DIR)) { foreach (var x2 in videos_in (p)) videos += x2; }
                else if (video_file (p)) videos += p;
            }
            if (videos.length > 0) add_and_play (videos);
            return true;
        });
        stage.add_controller (target);
        var clicks = new Gtk.GestureClick ();
        clicks.button = 0;
        clicks.pressed.connect ((n, x, y) => {
            var b = clicks.get_current_button ();
            if (b == Gdk.BUTTON_SECONDARY && list.current != null) { stage_menu (x, y); return; }
            if (b == Gdk.BUTTON_PRIMARY && in_disc_menu ()) { player.dvd.point_on (picture, x, y, true); return; }
            if (b == Gdk.BUTTON_PRIMARY && n == 2 && list.current != null) set_full (!full);
        });
        stage.add_controller (clicks);
        var over = new Gtk.EventControllerMotion ();
        over.motion.connect ((x, y) => { if (in_disc_menu ()) player.dvd.point_on (picture, x, y, false); });
        stage.add_controller (over);
    }

    private void stage_menu (double x, double y) {
        var m = new GLib.Menu ();
        bool drive = list.current.has_prefix ("/dev/");
        if (!drive) {
            m.append ("Open with another program…", "win.external");
            m.append ("Show in Files", "win.reveal");
        }
        if (playing_dvd ()) m.append ("The disc's menu", "win.disc-menu"); else m.append ("Load a subtitle file…", "win.load-subtitles");
        if (drive) m.append ("Take the disc out", "win.eject");
        var pop = new Gtk.PopoverMenu.from_model (m);
        pop.set_parent (stage);
        pop.pointing_to = { (int) x, (int) y, 1, 1 };
        pop.has_arrow = false;
        context_open = true;
        pop.closed.connect (() => {
            context_open = false;
            menu_changed ();
            Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; });
        });
        pop.popup ();
    }

    private void build_face () {
        face.add_css_class ("video-face");
        // the seek bar
        var seek_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        time_now.add_css_class ("video-time");
        time_now.width_chars = 7;
        time_now.xalign = 0;
        time_all.add_css_class ("video-time");
        time_all.width_chars = 7;
        time_all.xalign = 1;
        seek.add_css_class ("video-seek");
        seek.draw_value = false;
        seek.hexpand = true;
        seek.update_property (Gtk.AccessibleProperty.LABEL, "Where in the video", -1);
        seek.change_value.connect ((scroll, v) => {
            if (player != null && player.length_ms > 0) player.seek_to ((int64) (v / 1000.0 * player.length_ms));
            return false;
        });
        seek_row.append (time_now);
        seek_row.append (seek);
        seek_row.append (time_all);
        face.append (seek_row);

        // Open and the deck's display | previous, play, next | the volume
        var row = new Gtk.CenterBox ();
        var open = Crimson.pill ("Open…");
        open.tooltip_text = "Open videos (O)";
        open.valign = Gtk.Align.CENTER;
        open.clicked.connect (() => open_files.begin ());
        face_left.append (open);
        var lcd = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        lcd.add_css_class ("lcd-glass");
        lcd.add_css_class ("video-lcd");
        lcd.valign = Gtk.Align.CENTER;
        var track = lcd_column ("Track", lcd_track);
        lcd_label = (Gtk.Label) track.get_first_child ();
        lcd.append (track);
        var flags = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        flags.valign = Gtk.Align.END;
        flags.margin_bottom = 4;
        foreach (var f in new Gtk.Label[] { flag_play, flag_pause, flag_repeat }) { f.add_css_class ("video-flag"); flags.append (f); }
        lcd.append (flags);
        lcd.append (lcd_column ("Time", lcd_time));
        face_left.append (lcd);
        var left = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        left.append (face_left);
        speed_pill_fs.add_css_class ("pill");
        subs_pill_fs.add_css_class ("pill");
        speed_pill_fs.menu_model = speed_menu;
        subs_pill_fs.menu_model = subs_menu;
        speed_pill_fs.notify["active"].connect (menu_changed);
        subs_pill_fs.notify["active"].connect (menu_changed);
        speed_pill_fs.valign = Gtk.Align.CENTER; subs_pill_fs.valign = Gtk.Align.CENTER;
        fs_left.append (speed_pill_fs);
        fs_left.append (subs_pill_fs);
        fs_left.visible = false;
        left.append (fs_left);
        row.start_widget = left;

        var transport = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        transport.margin_start = 12; transport.margin_end = 12;
        back_key = new Gtk.Button.with_label ("−10");
        back_key.add_css_class ("deck-key"); back_key.add_css_class ("small");
        back_key.tooltip_text = "Back 10 seconds (←)";
        back_key.valign = Gtk.Align.CENTER;
        back_key.clicked.connect (() => skip (-10000));
        back_key.visible = false;
        transport.append (back_key);
        prev_key = key ("media-skip-backward-symbolic", "Previous (Page Up)");
        prev_key.clicked.connect (() => step (-1));
        transport.append (prev_key);
        play_key.add_css_class ("deck-key");
        play_key.add_css_class ("main");
        play_key.add_css_class ("accent");
        play_key.valign = Gtk.Align.CENTER;
        play_key.clicked.connect (play_pause);
        transport.append (play_key);
        next_key = key ("media-skip-forward-symbolic", "Next (Page Down)");
        next_key.clicked.connect (() => step (1));
        transport.append (next_key);
        ahead_key = new Gtk.Button.with_label ("+10");
        ahead_key.add_css_class ("deck-key"); ahead_key.add_css_class ("small");
        ahead_key.tooltip_text = "Forward 10 seconds (→)";
        ahead_key.valign = Gtk.Align.CENTER;
        ahead_key.clicked.connect (() => skip (10000));
        ahead_key.visible = false;
        transport.append (ahead_key);
        row.center_widget = transport;

        var vol = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        mute_key.add_css_class ("deck-key");
        mute_key.add_css_class ("small");
        mute_key.valign = Gtk.Align.CENTER;
        mute_key.clicked.connect (() => { memory.muted = !memory.muted; apply_volume (); });
        vol.append (mute_key);
        volume.add_css_class ("video-volume");
        volume.draw_value = false;
        volume.width_request = 110;
        volume.valign = Gtk.Align.CENTER;
        volume.update_property (Gtk.AccessibleProperty.LABEL, "Volume", -1);
        volume.value_changed.connect (() => { if (syncing) return; memory.volume = (int) volume.get_value (); memory.muted = false; apply_volume (); });
        vol.append (volume);
        volume_pct.add_css_class ("video-time");
        volume_pct.width_chars = 4;
        vol.append (volume_pct);
        row.end_widget = vol;
        face.append (row);

        // speed, repeat, subtitles, the sound, the playlist, full screen
        pills.halign = Gtk.Align.CENTER;
        speed_pill.add_css_class ("pill");
        speed_pill.menu_model = speed_menu;
        speed_pill.tooltip_text = "Speed (, and .)";
        pills.append (speed_pill);
        repeat_pill = Crimson.pill ("Repeat: off");
        repeat_pill.tooltip_text = "Repeat: off, all, this one (R)";
        repeat_pill.clicked.connect (() => { memory.repeat = video_next_repeat (memory.repeat); refresh_settings (); });
        pills.append (repeat_pill);
        subs_pill.add_css_class ("pill");
        subs_pill.menu_model = subs_menu;
        subs_pill.tooltip_text = "Subtitles (V shows or hides them, S loads a file)";
        pills.append (subs_pill);
        audio_pill.add_css_class ("pill");
        audio_pill.menu_model = audio_menu;
        audio_pill.tooltip_text = "The sound's language";
        pills.append (audio_pill);
        disc_pill = Crimson.pill ("Play the DVD");
        disc_pill.clicked.connect (() => { if (playing_dvd ()) player.dvd.menu (); else play_disc (); });
        pills.append (disc_pill);
        list_pill = Crimson.pill ("Playlist");
        list_pill.tooltip_text = "Show or hide the playlist (L)";
        list_pill.clicked.connect (toggle_list);
        pills.append (list_pill);
        full_pill = Crimson.pill ("Full screen");
        full_pill.tooltip_text = "Full screen (F, or double-click the picture)";
        full_pill.clicked.connect (() => set_full (!full));
        pills.append (full_pill);
        face.append (pills);
    }

    private static Gtk.Box lcd_column (string label, Gtk.Label value) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var l = new Gtk.Label (label.up ());
        l.add_css_class ("lcd-label");
        l.xalign = 0;
        value.add_css_class ("lcd-digits");
        value.xalign = 0;
        col.append (l);
        col.append (value);
        return col;
    }

    private void build_list () {
        var panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        panel.add_css_class ("video-list");
        Crimson.on_glass (panel);
        panel.width_request = 300;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        head.margin_start = 14; head.margin_end = 14; head.margin_top = 14; head.margin_bottom = 8;
        var k = Crimson.kicker ("Playlist");
        k.xalign = 0;
        head.append (k);
        list_summary.add_css_class ("caption");
        list_summary.xalign = 0;
        list_summary.wrap = true;
        head.append (list_summary);
        panel.append (head);
        list_box.selection_mode = Gtk.SelectionMode.SINGLE;
        list_box.row_activated.connect ((r) => play_index (r.get_index ()));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = list_box;
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        panel.append (scroll);
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        foot.margin_start = 12; foot.margin_end = 12; foot.margin_top = 10; foot.margin_bottom = 10;
        var add = Crimson.pill ("Add…");
        add.clicked.connect (() => open_files.begin (false));
        foot.append (add);
        var remove = Crimson.pill ("Remove");
        remove.clicked.connect (remove_selected);
        foot.append (remove);
        var clear = Crimson.pill ("Clear");
        clear.clicked.connect (() => { remember_place (); if (player != null) player.stop (); list.clear (); refresh (); });
        foot.append (clear);
        panel.append (foot);
        list_reveal.child = panel;
        list_reveal.transition_type = Gtk.RevealerTransitionType.SLIDE_LEFT;
        list_reveal.transition_duration = 150;
    }

    private void build_actions () {
        for (int i = 0; i < VIDEO_SPEEDS.length; i++)
            speed_menu.append (VIDEO_SPEEDS[i] == 1.0 ? "1× (normal)" : video_speed_text (VIDEO_SPEEDS[i]), "win.speed(%d)".printf (i));
        var speed = new SimpleAction.stateful ("speed", VariantType.INT32, new Variant.int32 (3));
        speed.activate.connect ((a, v) => set_speed (VIDEO_SPEEDS[clamp_int (v.get_int32 (), 0, VIDEO_SPEEDS.length - 1)]));
        add_action (speed);
        var sub = new SimpleAction ("subtitle", VariantType.INT32);
        sub.activate.connect ((a, v) => choose_subtitle (v.get_int32 ()));
        add_action (sub);
        var aud = new SimpleAction ("audio", VariantType.INT32);
        aud.activate.connect ((a, v) => { if (player != null) player.choose ("audio", v.get_int32 ()); fill_track_menus (); });
        add_action (aud);
        var load = new SimpleAction ("load-subtitles", null);
        load.activate.connect (() => load_subtitles.begin ());
        add_action (load);
        var ext = new SimpleAction ("external", null);
        ext.activate.connect (() => {
            if (list.current == null || sample) return;
            var l = new Gtk.FileLauncher (File.new_for_path (list.current));
            l.always_ask = true;
            if (player != null && player.playing) player.play_pause ();
            l.launch.begin (this, null);
        });
        add_action (ext);
        var reveal = new SimpleAction ("reveal", null);
        reveal.activate.connect (() => { if (list.current != null && !sample) show_folder (this, Path.get_dirname (list.current)); });
        add_action (reveal);
        var disc_menu = new SimpleAction ("disc-menu", null);
        disc_menu.activate.connect (() => { if (playing_dvd ()) player.dvd.menu (); });
        add_action (disc_menu);
        var eject = new SimpleAction ("eject", null);
        eject.activate.connect (() => take_out.begin ());
        add_action (eject);
        fill_track_menus ();
    }

    // ── opening ──

    public void open_paths (string[] paths) {
        string[] videos = {};
        foreach (var p in paths) {
            if (dvd_at (p)) videos += p;
            else if (FileUtils.test (p, FileTest.IS_DIR)) { foreach (var v in videos_in (p)) videos += v; }
            else if (subtitle_file (p) && list.current != null) use_subtitles (p);
            else videos += p;
        }
        if (videos.length > 0) add_and_play (videos);
    }

    private void add_and_play (string[] videos) {
        int first = list.add (videos);
        if (first >= 0) play_index (first);
    }

    private Gtk.FileFilter video_filter () {
        var f = new Gtk.FileFilter ();
        f.name = "Videos";
        foreach (var e in VIDEO_EXTENSIONS) f.add_suffix (e.substring (1));
        f.add_mime_type ("video/*");
        f.add_suffix ("iso");                   // a DVD's image
        return f;
    }

    private async void open_files (bool play = true) {
        var d = new Gtk.FileDialog ();
        d.title = play ? "Open videos" : "Add videos to the playlist";
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (video_filter ());
        d.filters = filters;
        var videos_dir = Environment.get_user_special_dir (UserDirectory.VIDEOS);
        if (videos_dir != null) d.initial_folder = File.new_for_path (videos_dir);
        try {
            var files = yield d.open_multiple (this, null);
            string[] paths = {};
            for (uint i = 0; i < files.get_n_items (); i++) {
                var f = (File) files.get_item (i);
                if (f.get_path () != null) paths += f.get_path ();
            }
            if (paths.length == 0) return;
            if (play) add_and_play (paths);
            else { list.add (paths); if (list.index < 0) play_index (0); else refresh (); }
        } catch (Error e) { }
    }

    private async void open_folder () {
        var d = new Gtk.FileDialog ();
        d.title = "Open a folder of videos";
        try {
            var f = yield d.select_folder (this, null);
            if (f == null || f.get_path () == null) return;
            if (dvd_folder (f.get_path ()) != null) { add_and_play ({ f.get_path () }); return; }
            var videos = videos_in (f.get_path ());
            if (videos.length == 0) { notice_say ("There are no videos in %s.".printf (f.get_basename ())); return; }
            add_and_play (videos);
        } catch (Error e) { }
    }

    private async void load_subtitles () {
        if (list.current == null) return;
        var d = new Gtk.FileDialog ();
        d.title = "Load a subtitle file";
        var f = new Gtk.FileFilter ();
        f.name = "Subtitles (SRT, VTT, ASS)";
        foreach (var e in SUBTITLE_EXTENSIONS) f.add_suffix (e.substring (1));
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        d.initial_folder = File.new_for_path (Path.get_dirname (list.current));
        try {
            var file = yield d.open (this, null);
            if (file != null && file.get_path () != null) use_subtitles (file.get_path ());
        } catch (Error e) { }
    }

    // ── DVDs ──

    private bool playing_dvd () { return player != null && player.dvd != null && list.current != null; }
    private bool in_disc_menu () { return playing_dvd () && player.dvd.in_menu; }

    /// What to call a video, or a DVD.
    private string called (string path) {
        foreach (var d in drives.discs) if (d.device == path) return d.title;
        if (path.has_prefix ("/dev/")) return "DVD";
        if (!video_file (path) && dvd_at (path)) return dvd_name (path);
        return Path.get_basename (path);
    }
    private string titled (string path) { return video_file (path) ? video_title (path) : called (path); }

    private void play_disc () { if (drives.discs.length > 0) add_and_play ({ drives.discs[0].device }); }

    /// One's been put in or taken out: a disc that's gone isn't left in the playlist.
    private void discs_changed () {
        for (int i = list.count - 1; i >= 0; i--) {
            if (!list.paths[i].has_prefix ("/dev/")) continue;
            bool there = false;
            foreach (var d in drives.discs) if (d.device == list.paths[i]) there = true;
            if (there) continue;
            if (i == list.index) { player.stop (); notice.visible = false; list.remove_at (i); list.index = -1; } else list.remove_at (i);
        }
        refresh ();
    }

    private async void take_out () {
        var device = list.current;
        if (device == null || !device.has_prefix ("/dev/")) return;
        player.stop ();
        try { yield drives.eject (device); } catch (Error e) { notice_say ("The disc couldn't be taken out: %s".printf (e.message)); }
    }

    /// Previous and next: a DVD's chapters, else the playlist's videos.
    private void step (int by) {
        if (playing_dvd ()) { if (!player.dvd.in_menu) player.dvd.step_chapter (by); wake (); }
        else play_index (by > 0 ? list.next (memory.repeat) : list.previous (memory.repeat));
    }

    /// What a DVD changes on the deck.
    private void refresh_disc () {
        bool dvd = playing_dvd (), menu = in_disc_menu ();
        bool ready = drives.discs.length > 0 && (list.current == null || list.current != drives.discs[0].device);
        disc_open.visible = drives.discs.length > 0;
        disc_pill.visible = dvd || ready;
        disc_pill.label = dvd ? "Disc menu" : "Play the DVD";
        disc_pill.tooltip_text = dvd ? "The DVD's own menu (D)" : "Play the DVD in the drive (D)";
        if (ready) disc_open.label = drives.discs[0].title == "DVD" ? "Play the DVD" : "Play the DVD: " + drives.discs[0].title;
        speed_pill.sensitive = speed_pill_fs.sensitive = !dvd;
        speed_pill.label = speed_pill_fs.label = "Speed " + video_speed_text (dvd ? 1.0 : memory.speed);
        seek.sensitive = list.current != null && !menu;
        prev_key.sensitive = next_key.sensitive = dvd ? !menu && player.dvd.chapters > 1 : list.current != null && list.count > 1;
        prev_key.tooltip_text = dvd ? "Previous chapter (Page Up)" : "Previous (Page Up)";
        next_key.tooltip_text = dvd ? "Next chapter (Page Down)" : "Next (Page Down)";
        lcd_label.label = dvd ? "CHAPTER" : "TRACK";
        if (!dvd) lcd_track.label = list.track_text ();
        else if (menu || player.dvd.chapters == 0) { lcd_track.label = "--/--"; fs_sub.label = menu ? "The disc's menu" : ""; }
        else {
            lcd_track.label = "%02d/%02d".printf (player.dvd.chapter, player.dvd.chapters);
            fs_sub.label = "Chapter %d of %d".printf (player.dvd.chapter, player.dvd.chapters);
        }
    }

    /// The disc has the arrows and Enter while its menu's up.
    private bool disc_key (uint k) {
        switch (k) {
        case Gdk.Key.Up: case Gdk.Key.KP_Up: player.dvd.press (Gst.Video.NavigationCommand.UP); return true;
        case Gdk.Key.Down: case Gdk.Key.KP_Down: player.dvd.press (Gst.Video.NavigationCommand.DOWN); return true;
        case Gdk.Key.Left: case Gdk.Key.KP_Left: player.dvd.press (Gst.Video.NavigationCommand.LEFT); return true;
        case Gdk.Key.Right: case Gdk.Key.KP_Right: player.dvd.press (Gst.Video.NavigationCommand.RIGHT); return true;
        case Gdk.Key.Return: case Gdk.Key.KP_Enter: player.dvd.press (Gst.Video.NavigationCommand.ACTIVATE); return true;
        default: return false;
        }
    }

    private void use_subtitles (string path) {
        if (list.current == null || player == null || player.dvd != null) return;
        subtitle_file_for = list.current;
        subtitle_path = path;
        memory.subtitles = true;
        var at = player.position_ms ();
        player.open (list.current, at, path);
        player.subtitles_on = true;
    }

    private void play_index (int i) {
        if (i < 0 || i >= list.count) return;
        remember_place ();
        list.index = i;
        notice.visible = false;
        var path = list.current;
        if (sample) { refresh (); return; }
        if (player == null || player.bin == null) { refresh (); return; }
        picture.paintable = player.paintable;
        player.rate = memory.speed;             // (a DVD played at 1×)
        player.open (path, memory.start_at (path), subtitle_file_for == path ? subtitle_path : null);
        if (player.dvd == null) player.subtitles_on = memory.subtitles;      // (a DVD starts as it says itself)
        refresh ();
    }

    private void on_ended () {
        if (list.current != null) memory.forget (list.current);
        int n = list.after_end (memory.repeat);
        if (n < 0) { player.stop (); player.seek_to (0); refresh (); return; }
        if (n == list.index && player != null) { player.open (list.current, 0, subtitle_file_for == list.current ? subtitle_path : null); return; }
        play_index (n);
    }

    private void remember_place () {
        if (sample || player == null || list.current == null || player.dvd != null) return;
        memory.remember (list.current, player.position_ms (), player.length_ms, new DateTime.now_utc ().to_unix ());
        memory.save ();
    }

    // ── controls ──

    private void play_pause () {
        if (list.current == null) { open_files.begin (); return; }
        if (player != null) player.play_pause ();
        wake ();
    }

    private void skip (int64 ms) { if (player != null) player.seek_to (player.position_ms () + ms); wake (); }

    private void set_speed (double s) {
        memory.speed = s;
        if (player != null) player.set_rate (s);
        refresh_settings ();
    }

    private void apply_volume () {
        if (player != null) player.set_volume (memory.volume, memory.muted);
        refresh_settings ();
    }

    private void toggle_list () {
        memory.show_list = !memory.show_list;
        list_reveal.reveal_child = memory.show_list && !full;
        refresh_settings ();
    }

    private void choose_subtitle (int i) {
        if (i == -2) { load_subtitles.begin (); return; }
        if (player == null || player.dvd == null) memory.subtitles = i >= 0;
        if (player != null) {
            player.subtitles_on = i >= 0;
            if (i >= 0) player.choose ("text", i);
        }
        fill_track_menus ();
    }

    private void remove_selected () {
        var r = list_box.get_selected_row ();
        if (r == null) return;
        int i = r.get_index ();
        bool was_playing = i == list.index;
        list.remove_at (i);
        if (was_playing) {
            if (list.index >= 0) play_index (list.index);
            else if (player != null) player.stop ();
        }
        refresh ();
    }

    private void set_full (bool on) {
        if (on == full) return;
        full = on;
        if (!sample) { if (on) fullscreen (); else unfullscreen (); }
        // the same controls: under the picture, or floating over it
        face.unparent ();
        if (on) fs_slot.append (face); else face_slot.append (face);
        if (on) face.add_css_class ("floating"); else face.remove_css_class ("floating");
        fs_controls.visible = on;
        pointer_down = false;
        set_cursor (null);
        face_slot.visible = !on;
        if (on) bezel.add_css_class ("full"); else bezel.remove_css_class ("full");
        glass.visible = !on;
        pills.visible = !on;
        face_left.visible = !on;
        fs_left.visible = on;
        sample_caption.margin_bottom = on ? 150 : 14;       // above the floating controls
        back_key.visible = on; ahead_key.visible = on;
        list_reveal.reveal_child = memory.show_list && !on;
        stage.focusable = on;
        if (on) stage.grab_focus ();
        wake ();
    }

    private void menu_changed () {
        // A popover can take the button release that follows the press on the video.
        pointer_down = false;
        wake ();
    }

    private bool on_activity (Gdk.Event event) {
        if (!full) return false;
        switch (event.get_event_type ()) {
        case Gdk.EventType.BUTTON_PRESS:
        case Gdk.EventType.TOUCH_BEGIN:
            pointer_down = true;
            break;
        case Gdk.EventType.BUTTON_RELEASE:
        case Gdk.EventType.TOUCH_END:
        case Gdk.EventType.TOUCH_CANCEL:
        case Gdk.EventType.GRAB_BROKEN:
            pointer_down = false;
            break;
        case Gdk.EventType.MOTION_NOTIFY:
            double x, y;
            if (!event.get_position (out x, out y) || !pointer_motion.moved (x, y)) return false;
            break;
        case Gdk.EventType.SCROLL:
        case Gdk.EventType.KEY_PRESS:
            break;
        default: return false;
        }
        wake ();
        return false;
    }

    /// Restore both bars immediately, even if a fade is still in progress.
    private void wake () {
        if (!full) return;
        hide_at = get_monotonic_time () + 2500 * TimeSpan.MILLISECOND;
        if (fs_controls.reveal_child) return;
        fs_controls.transition_duration = 0;
        fs_controls.reveal_child = true;
        fs_controls.can_target = true;
        set_cursor (null);
    }

    /// Share the playback clock so pointer motion only moves the deadline.
    private void fade_if_idle () {
        if (!full || !fs_controls.reveal_child || get_monotonic_time () < hide_at) return;
        if (pointer_down || context_open || speed_pill_fs.active || subs_pill_fs.active || !player.playing) return;
        // Keep shortcuts on the picture when the focused control disappears.
        stage.grab_focus ();
        fs_controls.transition_duration = Environment.get_variable ("REDSTAR_REDUCE_MOTION") == "1" ? 0 : 220;
        fs_controls.can_target = false;
        fs_controls.reveal_child = false;
        set_cursor_from_name ("none");
    }

    private bool on_key (uint k, uint code, Gdk.ModifierType mods) {
        bool shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0;
        if (ctrl) return false;
        int64 jump = shift ? 30000 : (full ? 10000 : 5000);
        switch (k) {
        case Gdk.Key.space: case Gdk.Key.k: play_pause (); return true;
        case Gdk.Key.Left: skip (-jump); return true;
        case Gdk.Key.Right: skip (jump); return true;
        case Gdk.Key.Up: volume.set_value (clamp_int (memory.volume + 5, 0, 100)); return true;
        case Gdk.Key.Down: volume.set_value (clamp_int (memory.volume - 5, 0, 100)); return true;
        case Gdk.Key.m: memory.muted = !memory.muted; apply_volume (); return true;
        case Gdk.Key.f: case Gdk.Key.F11: if (list.current != null) set_full (!full); return true;
        case Gdk.Key.Escape: if (full) { set_full (false); return true; } return false;
        case Gdk.Key.comma: set_speed (video_step_speed (memory.speed, -1)); return true;
        case Gdk.Key.period: set_speed (video_step_speed (memory.speed, 1)); return true;
        case Gdk.Key.Page_Up: step (-1); return true;
        case Gdk.Key.Page_Down: step (1); return true;
        case Gdk.Key.d: if (playing_dvd ()) player.dvd.menu (); else play_disc (); return true;
        case Gdk.Key.o: open_files.begin (); return true;
        case Gdk.Key.s: load_subtitles.begin (); return true;
        case Gdk.Key.v: choose_subtitle ((playing_dvd () ? player.subtitles_on : memory.subtitles) ? -1 : (player != null ? int.max (0, player.current ("text")) : 0)); return true;
        case Gdk.Key.l: toggle_list (); return true;
        case Gdk.Key.r: memory.repeat = video_next_repeat (memory.repeat); refresh_settings (); return true;
        case Gdk.Key.Delete: if (list_box.has_focus || list_box.get_focus_child () != null) { remove_selected (); return true; } return false;
        default:
            if (k >= Gdk.Key.@0 && k <= Gdk.Key.@9 && player != null && player.length_ms > 0) {
                player.seek_to (player.length_ms * (k - Gdk.Key.@0) / 10);
                return true;
            }
            return false;
        }
    }

    // ── showing it ──

    private void notice_say (string text) {
        if (notice_off != 0) { Source.remove (notice_off); notice_off = 0; }
        notice.label = text;
        notice.visible = true;
    }

    private void update_time () {
        if (player == null || list.current == null) return;
        fade_if_idle ();
        if (player.dvd != null) player.dvd.look ();
        int64 pos = player.position_ms (), len = player.length_ms;
        if (in_disc_menu ()) pos = len = 0;     // a menu goes round and round
        if (len > 0 && player.dvd == null && list.lengths.lookup (list.current) == null) { list.lengths.insert (list.current, len); fill_list (); }
        time_now.label = video_time_text (pos);
        time_all.label = video_time_text (len);
        lcd_time.label = video_time_text (pos);
        if (!dragging) seek.set_value (len > 0 ? pos * 1000.0 / len : 0);
        // where it is, now and then, so a crash or a closed laptop loses little
        int64 now = new DateTime.now_utc ().to_unix ();
        if (now - last_saved > 15 && player.playing) { last_saved = now; remember_place (); }
    }

    private void refresh () {
        bool open = list.current != null;
        bool playing = sample ? open : (player != null && player.playing);
        if (!sample && playing && idle_cookie == 0)
            idle_cookie = application.inhibit (this, Gtk.ApplicationInhibitFlags.IDLE, "Playing a video");
        else if (!playing && idle_cookie != 0) {
            application.uninhibit (idle_cookie);
            idle_cookie = 0;
        }
        if (playing != was_playing) { was_playing = playing; wake (); }
        empty_view.visible = !open;
        if (!open) { picture.paintable = null; fill_recent (); }
        sample_caption.visible = sample && open && sample_caption.label != "";
        lcd_track.label = list.track_text ();
        flag_play.remove_css_class ("on"); flag_pause.remove_css_class ("on");
        if (open) (playing ? flag_play : flag_pause).add_css_class ("on");
        play_key.child = glyph (playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic");
        play_key.tooltip_text = playing ? "Pause (Space)" : "Play (Space)";
        if (!open) { time_now.label = "0:00"; time_all.label = "0:00"; lcd_time.label = "0:00"; seek.set_value (0); }
        title = open ? "Video — " + called (list.current) : "Video";
        fs_title.label = open ? titled (list.current) : "";
        var next = list.next ("off");
        fs_sub.label = open ? "%d of %d in the playlist%s".printf (list.index + 1, list.count,
            next != list.index && next >= 0 ? " · next: " + titled (list.paths[next]) : "") : "";
        fill_track_menus ();
        fill_list ();
        refresh_settings ();
    }

    private void refresh_settings () {
        var speed = lookup_action ("speed") as SimpleAction;
        for (int i = 0; i < VIDEO_SPEEDS.length; i++) if (Math.fabs (VIDEO_SPEEDS[i] - memory.speed) < 0.001 && speed != null) speed.set_state (new Variant.int32 (i));
        repeat_pill.label = "Repeat: " + (memory.repeat == "one" ? "this one" : memory.repeat);
        if (memory.repeat != "off") { repeat_pill.add_css_class ("on"); flag_repeat.add_css_class ("on"); }
        else { repeat_pill.remove_css_class ("on"); flag_repeat.remove_css_class ("on"); }
        if (memory.show_list) list_pill.add_css_class ("on"); else list_pill.remove_css_class ("on");
        syncing = true;
        volume.set_value (memory.volume);
        syncing = false;
        volume_pct.label = memory.muted ? "Muted" : "%d%%".printf (memory.volume);
        mute_key.child = glyph (memory.muted || memory.volume == 0 ? "audio-volume-muted-symbolic" : memory.volume < 50 ? "audio-volume-low-symbolic" : "audio-volume-high-symbolic");
        mute_key.tooltip_text = memory.muted ? "Unmute (M)" : "Mute (M)";
        refresh_disc ();
        if (!sample) memory.save ();
    }

    /// The subtitles' and the sound's menus, from the tracks the video has.
    private void fill_track_menus () {
        subs_menu.remove_all ();
        audio_menu.remove_all ();
        bool open = list.current != null;
        int n_text = !open ? 0 : player != null ? player.count ("text") : (sample ? 2 : 0);
        int n_audio = !open ? 0 : player != null ? player.count ("audio") : (sample ? 2 : 0);
        int cur_text = player != null ? player.current ("text") : 0;
        int cur_audio = player != null ? player.current ("audio") : 0;
        bool on = (playing_dvd () ? player.subtitles_on : memory.subtitles) && n_text > 0;
        var tracks = new GLib.Menu ();
        tracks.append (on ? "Off" : "✓ Off", "win.subtitle(-1)");
        string chosen = "off";
        for (int i = 0; i < n_text; i++) {
            var name = player != null ? player.track_name ("text", i) : (i == 0 ? "English" : "Spanish");
            bool this_one = on && i == cur_text;
            if (this_one) chosen = name;
            tracks.append ((this_one ? "✓ " : "") + name, "win.subtitle(%d)".printf (i));
        }
        subs_menu.append_section (null, tracks);
        var more = new GLib.Menu ();
        if (!playing_dvd ()) more.append ("Load a subtitle file…", "win.subtitle(-2)");
        subs_menu.append_section (null, more);
        subs_pill.label = "Subtitles: " + chosen; subs_pill_fs.label = "Subtitles: " + chosen;
        if (on) { subs_pill.add_css_class ("on"); subs_pill_fs.add_css_class ("on"); }
        else { subs_pill.remove_css_class ("on"); subs_pill_fs.remove_css_class ("on"); }
        string sound = "—";
        for (int i = 0; i < n_audio; i++) {
            var name = player != null ? player.track_name ("audio", i) : (i == 0 ? "English" : "French");
            if (i == cur_audio) sound = name;
            audio_menu.append ((i == cur_audio ? "✓ " : "") + name, "win.audio(%d)".printf (i));
        }
        audio_pill.label = "Audio: " + sound;
        audio_pill.visible = n_audio > 1;
    }

    private void fill_list () {
        var c = list_box.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); list_box.remove (c); c = n; }
        for (int i = 0; i < list.count; i++) {
            var p = list.paths[i];
            var r = new Gtk.ListBoxRow ();
            var h = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            h.append (new VideoThumb (thumbs, p, 64, 36));
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            v.hexpand = true;
            var name = new Gtk.Label (called (p));
            name.xalign = 0;
            name.ellipsize = Pango.EllipsizeMode.END;
            if (i == list.index) name.add_css_class ("heading");
            v.append (name);
            var len = list.lengths.lookup (p);
            string meta = len != null ? video_time_text (len) : "";
            if (i == list.index) meta += (meta != "" ? " · " : "") + "playing";
            else if (memory.start_at (p) > 0) meta += (meta != "" ? " · " : "") + "left at " + video_time_text (memory.start_at (p) + 5000);
            var m = new Gtk.Label (meta);
            m.add_css_class ("caption");
            m.xalign = 0;
            v.append (m);
            h.append (v);
            r.child = h;
            r.tooltip_text = p;
            if (i == list.index) r.add_css_class ("now");
            list_box.append (r);
        }
        // the one playing is the one marked: no other row selected
        var now_row = list.index >= 0 ? list_box.get_row_at_index (list.index) : null;
        if (now_row != null) list_box.select_row (now_row); else list_box.unselect_all ();
        list_summary.label = list.summary () + (list.count > 1 && list.next ("off") != list.index ? " · next: " + titled (list.paths[list.next ("off")]) : "");
    }

    private void fill_recent () {
        var c = recent_list.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); recent_list.remove (c); c = n; }
        var places = memory.recent ();
        recent_box.visible = places.length > 0;
        int64 now = new DateTime.now_utc ().to_unix ();
        foreach (var x in places) {
            var b = new Gtk.Button ();
            b.add_css_class ("flat");
            var h = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            h.append (new VideoThumb (thumbs, x.path, 72, 40));
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            v.hexpand = true;
            var name = new Gtk.Label (Path.get_basename (x.path));
            name.xalign = 0;
            name.ellipsize = Pango.EllipsizeMode.END;
            v.append (name);
            var meta = new Gtk.Label ("%s%s · %s".printf (video_time_text (x.position), x.length > 0 ? " of " + video_time_text (x.length) : "", video_when_text (x.when, now)));
            meta.add_css_class ("caption");
            meta.xalign = 0;
            v.append (meta);
            var bar = new Gtk.ProgressBar ();
            bar.add_css_class ("video-bar");
            bar.fraction = x.length > 0 ? (double) x.position / x.length : 0;
            v.append (bar);
            h.append (v);
            b.child = h;
            var path = x.path;
            b.clicked.connect (() => add_and_play ({ path }));
            var forget = new Gtk.GestureClick ();
            forget.button = Gdk.BUTTON_SECONDARY;
            forget.pressed.connect (() => { memory.forget (path); memory.save (); fill_recent (); });
            b.add_controller (forget);
            b.tooltip_text = "Carry on from %s (right-click to forget it)".printf (video_time_text (x.position));
            recent_list.append (b);
        }
    }

    // ── the samples CI draws (no media) ──

    private void fill_sample (string page) {
        var dir = Path.build_filename (Environment.get_tmp_dir (), "crimson-video-sample");
        DirUtils.create_with_parents (dir, 0755);
        string[] names = { "Meeting of the tenants’ union.mp4", "Harbour at dusk.mkv", "The long strike (1979).mkv",
                           "Workshop - printing leaflets.webm", "Councils, part 2.mp4" };
        int64[] lengths = { 2292000, 2606000, 3891000, 1300000, 785000 };
        double[] hues = { 0.08, 0.75, 0.0, 0.35, 0.55 };       // the second, playing, as the picture
        string[] paths = {};
        for (int i = 0; i < names.length; i++) {
            var p = Path.build_filename (dir, names[i]);
            try { FileUtils.set_contents (p, ""); } catch (Error e) { }
            paths += p;
            thumbs.put (p, Gdk.Texture.for_pixbuf (sample_picture (256, 144, hues[i])));
        }
        memory.file = Path.build_filename (dir, "video.json");
        int64 now = new DateTime.now_utc ().to_unix ();
        if (page == "empty") {
            memory.remember (paths[1], 724000, 2606000, now - 86400);
            memory.remember (paths[2], 3070000, 3891000, now - 3 * 86400);
            memory.remember (paths[4], 135000, 785000, now - 8 * 86400);
            var tmp = memory.places[0]; memory.places[0] = memory.places[2]; memory.places[2] = tmp;   // most recent first
            refresh ();
            return;
        }
        list.add (paths);
        for (int i = 0; i < paths.length; i++) list.lengths.insert (paths[i], lengths[i]);
        list.index = 1;
        memory.remember (paths[3], 400000, 1300000, now - 7200);
        picture.paintable = Gdk.Texture.for_pixbuf (sample_picture (1280, 720, 0.75));
        sample_caption.label = "The boats come in after dark now.";
        time_now.label = "12:04"; lcd_time.label = "12:04";
        time_all.label = "43:26";
        seek.set_value (278);
        if (page == "playlist") { memory.show_list = true; memory.repeat = "all"; memory.subtitles = false; list_reveal.reveal_child = true; }
        fill_track_menus ();
        refresh ();
        if (page == "fullscreen") set_full (true);
    }
}
