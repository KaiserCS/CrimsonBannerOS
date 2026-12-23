// SPDX-License-Identifier: GPL-3.0-or-later
// What's on each wall: Home, Films, Shows, Music, Pictures, Web, and the pages they lead to. A page is made each time
// it's come to, from what the library and the choices hold then.
namespace Theater {

/// A page: its walls, and what the marquee says over it while nothing on them is chosen.
public class Page : Object {
    public string id;               // where it was left is kept by this
    public Gtk.Widget widget;
    public Wall wall = new Wall ();
    public string title;
    public string line = "";
    public Page (string id, string title) { this.id = id; this.title = title; widget = wall; }
}

public class Pages : Object {
    private unowned TheaterWindow win;
    public Pages (TheaterWindow win) { this.win = win; }

    private const int POSTER_W = 214;
    private const int POSTER_H = 321;
    private const int STILL_W = 400;
    private const int STILL_H = 225;

    public static string enamel (string words) { return ENAMELS[words.hash () % ENAMELS.length]; }

    // ── tiles ──

    private Tile film_tile (Film f, bool wide = false) {
        var left = win.left_at (f.path);
        var facts = f.facts ();
        var t = wide ? new PictureTile (f.title, left ?? "", facts, STILL_W, STILL_H, "still") : new PictureTile (f.title, facts, left ?? "", POSTER_W, POSTER_H, "poster");
        if (wide) {
            t.icon ("video-x-generic-symbolic");
            if (f.still != null) t.picture_from (f.still); else t.still_from (f.path);
        } else {
            t.lettered (f.title, f.year > 0 ? f.year.to_string () : null, enamel (f.title));
            if (f.poster != null) t.picture_from (f.poster);
        }
        t.lamp = f.still != null ? new Lamp.from_file (f.still) : f.poster != null ? new Lamp.from_file (f.poster) : new Lamp.from_video (f.path, enamel (f.title));
        double share = win.share_seen (f.path);
        if (share > 0) t.done (share);
        t.clicked.connect (() => win.play_film (f.path, f.title, facts));
        t.has_options = true;
        t.options.connect (() => film_options (f));
        return t;
    }

    /// A DVD in a drive. No still: its first picture is its menu, or a warning.
    private Tile disc_tile (Utility.DvdDisc d) {
        var t = new PictureTile (d.title, "DVD", "", STILL_W, STILL_H, "still");
        t.lettered (d.title, "DVD", enamel (d.title));
        t.lamp = new Lamp.from_colour (enamel (d.title));
        t.clicked.connect (() => win.play_film (d.device, d.title, "DVD"));
        t.has_options = true;
        t.options.connect (() => {
            var list = new GenericArray<Option> ();
            list.add (new Option ("Play", () => win.play_film (d.device, d.title, "DVD")));
            list.add (new Option ("Take the disc out", () => win.eject.begin (d.device)));
            win.ask_list (d.title, null, list);
        });
        return t;
    }

    private void film_options (Film f) {
        var list = new GenericArray<Option> ();
        list.add (new Option (win.left_at (f.path) != null ? "Carry on" : "Play", () => win.play_film (f.path, f.title, f.facts ())));
        if (win.left_at (f.path) != null) {
            list.add (new Option ("Play from the beginning", () => win.play_film (f.path, f.title, f.facts (), true)));
            list.add (new Option ("Forget where I was", () => win.forget (f.path)));
        }
        win.ask_list (f.title, f.plot != "" ? f.plot : f.facts (), list);
    }

    private Tile show_tile (Show s) {
        var t = new PictureTile (s.title, s.facts (), s.year > 0 ? s.year.to_string () : "", POSTER_W, POSTER_H, "poster");
        t.lettered (s.title, null, enamel (s.title));
        if (s.poster != null) t.picture_from (s.poster);
        var first = s.episodes.length > 0 ? s.episodes[0] : null;
        if (first != null) t.lamp = first.still != null ? new Lamp.from_file (first.still) : new Lamp.from_video (first.path, enamel (s.title));
        if (s.poster != null) t.lamp = new Lamp.from_file (s.poster);
        t.clicked.connect (() => win.go (show_page (s)));
        t.has_options = true;
        t.options.connect (() => {
            var list = new GenericArray<Option> ();
            list.add (new Option ("Open", () => win.go (show_page (s))));
            win.ask_list (s.title, s.plot != "" ? s.plot : s.facts (), list);
        });
        return t;
    }

    private Tile episode_tile (Show s, Episode e) {
        var t = new PictureTile (e.label (), e.place (), s.title, STILL_W, STILL_H, "still");
        t.icon ("video-x-generic-symbolic");
        if (e.still != null) t.picture_from (e.still); else t.still_from (e.path);
        t.lamp = e.still != null ? new Lamp.from_file (e.still) : new Lamp.from_video (e.path, enamel (s.title));
        double share = win.share_seen (e.path);
        if (share > 0) t.done (share);
        t.clicked.connect (() => win.play_episode (s, e));
        t.has_options = true;
        t.options.connect (() => {
            var list = new GenericArray<Option> ();
            list.add (new Option (win.left_at (e.path) != null ? "Carry on" : "Play", () => win.play_episode (s, e)));
            if (win.left_at (e.path) != null) {
                list.add (new Option ("Play from the beginning", () => win.play_episode (s, e, true)));
                list.add (new Option ("Forget where I was", () => win.forget (e.path)));
            }
            list.add (new Option ("All of " + s.title, () => win.go (show_page (s))));
            win.ask_list (e.label (), e.plot != "" ? e.plot : e.place (), list);
        });
        return t;
    }

    private Tile site_tile (Site s) {
        var host = site_host (s.url);
        var t = new SiteTile (s.title, host, host, s.title.get_char (0).totitle ().to_string (), s.colour);
        t.lamp = Lamp.of_enamel (s.colour);
        if (!win.sample) {
            t.wanted.connect (() => t.picture_came (host));
            win.site_pictures.came.connect (t.picture_came);
        }
        t.clicked.connect (() => win.open_site (s));
        t.has_options = true;
        t.options.connect (() => {
            var list = new GenericArray<Option> ();
            list.add (new Option ("Open", () => win.open_site (s)));
            list.add (new Option ("Move to the front", () => { win.choices.move_first (s); win.refresh (); }));
            list.add (new Option ("Take off the wall", () => { win.choices.toggle (s); win.refresh (); }));
            win.ask_list (s.title, host, list);
        });
        return t;
    }

    private static Lamp? lamp_of (Utility.Album a) { return a.cover != null ? new Lamp.from_file (a.cover) : Lamp.of_enamel (enamel (a.title)); }

    private Tile album_tile (Utility.Album a) {
        var t = new PictureTile (a.title, a.artist, a.year > 0 ? a.year.to_string () : album_facts (a), 250, 250, "album");
        t.lettered (a.title, a.artist, enamel (a.title));
        if (a.cover != null) t.picture_from (a.cover);
        t.lamp = lamp_of (a);
        t.clicked.connect (() => win.go (album_page (a)));
        t.has_options = true;
        t.options.connect (() => {
            var list = new GenericArray<Option> ();
            list.add (new Option ("Play", () => win.play_album (a, 0)));
            list.add (new Option ("Shuffle", () => win.play_album (a, -1)));
            list.add (new Option ("Open", () => win.go (album_page (a))));
            win.ask_list (a.title, a.artist, list);
        });
        return t;
    }

    /// A row of its own for each `across` tiles, made as they're come to.
    private delegate Tile Maker (int i);
    private void grid (Wall wall, string? heading, int count, int across, int gap, owned Maker make) {
        int next = 0;
        wall.add_later (() => {
            if (next >= count) return null;
            var r = new Row (next == 0 ? heading : null, gap);
            for (int i = 0; i < across && next < count; i++) r.add (make (next++));
            return r;
        });
    }

    // ── Home ──

    public Page home () {
        var p = new Page ("home", "Theater Mode");
        if (win.drives.discs.length > 0) {
            var drive = new Row ("In the drive");
            foreach (var d in win.drives.discs) drive.add (disc_tile (d));
            p.wall.add_row (drive);
        }
        var carry = new Row ("Carry on");
        foreach (var r in win.begun (12)) {
            Show? s;
            var e = win.library.episode_at (r.path, out s);
            if (e != null) { carry.add (episode_tile (s, e)); continue; }
            var f = win.library.film_at (r.path);
            if (f == null) { f = new Film (); f.path = r.path; f.title = Utility.video_title (r.path); }
            carry.add (film_tile (f, true));
        }
        if (carry.tiles.length > 0) p.wall.add_row (carry);
        if (win.choices.sites.length > 0) {
            var web = new Row ("On the web", 40, "sites");
            for (int i = 0; i < int.min (win.choices.sites.length, 16); i++) web.add (site_tile (win.choices.sites[i]));
            p.wall.add_tray ({ web });
        }
        // what came last, films and shows together
        var recent = new GenericArray<Object> ();
        var when = new HashTable<Object, int64?> (direct_hash, direct_equal);
        foreach (var f in win.library.films) { recent.add (f); when.insert (f, f.added); }
        foreach (var s in win.library.shows) {
            int64 t = 0;
            foreach (var e in s.episodes) t = int64.max (t, e.added);
            recent.add (s);
            when.insert (s, t);
        }
        recent.sort_with_data ((a, b) => { int64 x = when.lookup (a), y = when.lookup (b); return x > y ? -1 : (x < y ? 1 : 0); });
        if (recent.length > 0) {
            var row = new Row ("Newest on this computer");
            for (int i = 0; i < int.min (recent.length, 16); i++) row.add ((recent[i] is Film) ? film_tile ((Film) recent[i]) : show_tile ((Show) recent[i]));
            p.wall.add_row (row);
        }
        if (win.library.films.length == 0 && win.library.shows.length == 0 && !win.looking) p.wall.add_row (how_to_begin ("Films and shows go here", "video-x-generic-symbolic",
            "Put them in %s, or choose the folder they're in.".printf (short_path (home_folder (UserDirectory.VIDEOS, "Videos")))));
        return p;
    }

    private Row how_to_begin (string title, string icon, string words, bool folder = true) {
        var r = new Row (null);
        r.add_css_class ("begin");
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, u (8));
        var h = new Gtk.Label (title);
        h.add_css_class ("begin-title");
        h.xalign = 0;
        b.append (h);
        var l = new Gtk.Label (words);
        l.add_css_class ("begin-words");
        l.xalign = 0;
        l.wrap = true;
        b.append (l);
        r.prepend (b);
        if (folder) {
            var k = word_key ("Choose a folder", true);
            k.clicked.connect (() => win.go (folder_page (Environment.get_home_dir ())));
            r.add (k);
        }
        return r;
    }

    // ── Films and Shows ──

    public Page films () {
        var p = new Page ("films", "Films");
        var l = win.library;
        p.line = l.films.length > 0 ? how_many (l.films.length, "film", "films") : "";
        if (l.films.length > 0) grid (p.wall, null, l.films.length, 7, 31, (i) => film_tile (l.films[i]));
        if (l.others.length > 0) grid (p.wall, "Other videos", l.others.length, 4, 40, (i) => film_tile (l.others[i], true));
        if (p.wall.empty) p.wall.add_row (win.looking ? new Row ("Looking through your folders…") : how_to_begin ("No films yet", "video-x-generic-symbolic",
            "Theater Mode shows what's in %s. A year in a film's name, such as “Metropolis (1927)”, and a poster.jpg beside it are picked up.".printf (folders_said ())));
        return p;
    }

    public Page shows () {
        var p = new Page ("shows", "Shows");
        var l = win.library;
        p.line = l.shows.length > 0 ? how_many (l.shows.length, "show", "shows") : "";
        if (l.shows.length > 0) grid (p.wall, null, l.shows.length, 7, 31, (i) => show_tile (l.shows[i]));
        else p.wall.add_row (win.looking ? new Row ("Looking through your folders…") : how_to_begin ("No shows yet", "video-x-generic-symbolic",
            "Give each show a folder in %s, and its episodes names with S01E02 or 1x02 in them.".printf (folders_said ())));
        return p;
    }

    private string folders_said () {
        string[] f = {};
        foreach (var d in win.choices.folders ()) f += short_path (d);
        return string.joinv (", ", f);
    }

    public static string short_path (string path) {
        var home = Environment.get_home_dir ();
        if (path == home) return "Home";
        return path.has_prefix (home + "/") ? path.substring (home.length + 1) : path;
    }

    public Page show_page (Show s) {
        var p = new Page ("show " + s.title, s.title);
        p.line = s.facts ();
        // it opens at the episode begun last
        int row = 0, at = 0, r = 0;
        int64 latest = 0;
        foreach (var season in s.seasons ()) {
            var line = new Row (season == 0 ? "Specials" : "Season %d".printf (season));
            int n = 0;
            foreach (var e in s.episodes) {
                if (e.season != season) continue;
                line.add (episode_tile (s, e));
                int64 w = win.begun_when (e.path);
                if (w > latest) { latest = w; row = r; at = n; }
                n++;
            }
            line.at = 0;
            p.wall.add_row (line);
            r++;
        }
        win.start_at (p, row, at);
        return p;
    }

    // ── Music ──

    public Page music () {
        var p = new Page ("music", "Music");
        var a = win.albums;
        p.line = a.length > 0 ? how_many (a.length, "album", "albums") : "";
        if (a.length > 0) grid (p.wall, null, a.length, 6, 45, (i) => album_tile (a[i]));
        else p.wall.add_row (win.looking ? new Row ("Looking through your folders…") : how_to_begin ("No music yet", "audio-x-generic-symbolic",
            "Albums in %s show here, one for each folder.".printf (short_path (Utility.music_folder ())), false));
        return p;
    }

    public Page album_page (Utility.Album a) {
        var p = new Page ("album " + a.key, a.title);
        p.line = a.artist;
        var side = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        var sleeve = new PictureTile (a.title, a.artist, "", 460, 460, "album");
        sleeve.add_css_class ("sleeve");
        sleeve.can_focus = false;
        sleeve.can_target = false;
        sleeve.lettered (a.title, a.artist, enamel (a.title));
        if (a.cover != null) { sleeve.picture_from (a.cover); sleeve.want (); }
        side.append (sleeve);
        // the songs on a pane of glass beside it
        var songs = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        songs.add_css_class ("songs");
        songs.add_css_class ("pane");
        songs.overflow = Gtk.Overflow.HIDDEN;
        songs.append (p.wall);
        side.append (songs);
        p.widget = side;
        var keys = new Row (null, 20, "keys");
        var play = word_key ("Play", true, a.title, a.artist, album_facts (a));
        play.clicked.connect (() => win.play_album (a, 0));
        keys.add (play);
        var mix = word_key ("Shuffle", false, a.title, a.artist, album_facts (a));
        mix.clicked.connect (() => win.play_album (a, -1));
        keys.add (mix);
        play.lamp = mix.lamp = lamp_of (a);
        p.wall.add_row (keys);
        bool discs = false;
        foreach (var t in a.tracks) if (t.disc > 1) discs = true;
        int next = 0;
        p.wall.add_later (() => {
            if (next >= a.tracks.length) return null;
            int i = next++;
            var t = a.tracks[i];
            var r = new Row (null, 0, "lines");
            var l = new LineTile (t.title, Utility.track_label (t, i, discs), t.length > 0 ? Utility.video_time_text (t.length) : "", t.artist != "" ? t.artist : a.artist, a.title);
            if (win.song != null && win.song.path == t.path) l.add_css_class ("on");
            l.clicked.connect (() => win.play_album (a, i));
            r.add (l);
            return r;
        });
        return p;
    }

    private static string album_facts (Utility.Album a) {
        var songs = how_many (a.tracks.length, "song", "songs");
        return a.lengths_known () ? songs + ", " + Utility.video_total_text (a.length ()) : songs;
    }

    // ── Pictures ──

    public Page pictures () {
        var p = new Page ("pictures", "Pictures");
        var f = win.picture_folders;
        p.line = f.length > 0 ? how_many (f.length, "folder", "folders") : "";
        if (f.length > 0) grid (p.wall, null, f.length, 4, 40, (i) => {
            var d = f[i];
            var t = new PictureTile (d.title, how_many (d.files.length, "picture", "pictures"), "", STILL_W, STILL_H, "still");
            t.icon ("image-x-generic-symbolic");
            t.picture_from (d.files[0]);
            t.lamp = new Lamp.from_file (d.files[0]);
            t.clicked.connect (() => win.go (folder_of_pictures (d)));
            t.has_options = true;
            t.options.connect (() => {
                var list = new GenericArray<Option> ();
                list.add (new Option ("Open", () => win.go (folder_of_pictures (d))));
                list.add (new Option ("Slideshow", () => win.open_pictures (d.files, 0, true)));
                win.ask_list (d.title, null, list);
            });
            return t;
        });
        else p.wall.add_row (win.looking ? new Row ("Looking through your folders…") : how_to_begin ("No pictures yet", "image-x-generic-symbolic",
            "What's in %s shows here, a tile for each folder.".printf (short_path (home_folder (UserDirectory.PICTURES, "Pictures"))), false));
        return p;
    }

    private Page folder_of_pictures (PictureFolder d) {
        var p = new Page ("pictures " + d.title, d.title);
        grid (p.wall, null, d.files.length, 5, 28, (i) => {
            var t = new PictureTile (Path.get_basename (d.files[i]), "%d of %d".printf (i + 1, d.files.length), "", 322, 215, "still");
            t.icon ("image-x-generic-symbolic");
            t.picture_from (d.files[i]);
            t.lamp = new Lamp.from_file (d.files[i]);
            t.clicked.connect (() => win.open_pictures (d.files, i, false));
            return t;
        });
        return p;
    }

    // ── Web ──

    public const int ACROSS = 6;

    public Page web () {
        var p = new Page ("web", "Web");
        p.line = "Your sites, on one wall";
        win.ask_for_pictures ();
        if (win.couch.open_sites.length > 0) {
            var now = new Row ("Open now", 28, "open-now");
            foreach (var o in win.couch.open_sites) {
                var site = o;
                var t = new PictureTile (o.name, "Open now", o.host, 320, 180, "still");
                t.icon ("web-browser-symbolic");
                t.paint (o.shot);
                t.clicked.connect (() => win.bring_site (site));
                t.has_options = true;
                t.options.connect (() => {
                    var list = new GenericArray<Option> ();
                    list.add (new Option ("Go back to it", () => win.bring_site (site)));
                    list.add (new Option ("Close", () => win.couch.close_site (site)));
                    win.ask_list (site.name, site.host, list);
                });
                now.add (t);
            }
            p.wall.add_row (now);
        }
        // the wall: pages of two rows, turned sideways, as many as there are sites for; the key that adds one is last
        var tiles = new GenericArray<Tile> ();
        foreach (var s in win.choices.sites) tiles.add (site_tile (s));
        var add = new SiteTile ("Add a site", "", "Choose from the directory, or type an address", "+", "add");
        add.clicked.connect (() => win.go (directory ()));
        tiles.add (add);
        int per = 2 * ACROSS, pages = (tiles.length + per - 1) / per;
        var upper = new Row (win.couch.open_sites.length > 0 ? "On the wall" : null, 52, "launcher");
        var lower = new Row (null, 52, "launcher");
        for (int i = 0; i < tiles.length; i++) (i % per < ACROSS ? upper : lower).add (tiles[i]);
        foreach (var r in new Row[] { upper, lower }) {
            r.across = ACROSS;
            r.fill (pages * ACROSS);
        }
        upper.twin = lower;
        lower.twin = upper;
        var dots = new Dots (pages);
        upper.turned.connect ((n) => dots.turn (n));
        lower.turned.connect ((n) => dots.turn (n));
        Row[] both = { upper };
        if (lower.tiles.length > 0) both += lower;
        p.wall.add_tray (both, dots);
        return p;
    }

    /// The directory, after Jolicloud's: what each site is, who runs it, and one press to put it on the wall.
    public Page directory () {
        var p = new Page ("directory", "Add a site");
        p.line = "One press puts it on the wall";
        var keys = new Row (null, 20, "keys");
        var type = word_key ("Type an address", true, "Type an address", "Any site can go on the wall", "");
        type.clicked.connect (() => win.ask_text ("Put on the wall", "", false, true, "Add", (t) => {
            if (t == null) return;
            var url = Online.url_from_input (t, "");
            if (url == null || !web_address (url) || !("." in site_host (url))) { win.notice ("“%s” isn't a site's address.".printf (t)); return; }
            if (win.choices.on_wall (url) == null) win.choices.toggle (new Site (site_host (url), url));
            win.notice ("%s is on the wall.".printf (site_host (url)));
        }));
        keys.add (type);
        p.wall.add_row (keys);
        foreach (var g in win.directory) {
            var r = new Row (g.title, 28, "cards");
            foreach (var s in g.sites) r.add (card (s, s.about, "Run by " + s.by));
            p.wall.add_row (r);
        }
        var marks = new Row ("From your bookmarks in Crimson Online", 28, "cards");
        if (!win.sample) {
            win.couch.online.refresh ();
            var b = win.couch.online.bookmarks ();
            for (int i = 0; i < int.min (b.length, 40); i++) {
                unowned var l = b[i];
                if (l.url == null || !web_address (l.url)) continue;
                var s = new Site (l.title != null && l.title != "" ? l.title : site_host (l.url), l.url);
                marks.add (card (s, site_host (s.url), ""));
            }
        }
        if (marks.tiles.length > 0) p.wall.add_row (marks);
        return p;
    }

    private Tile card (Site s, string about, string by) {
        var t = new Tile (s.title, by, about);
        t.add_css_class ("card-tile");
        t.lamp = Lamp.of_enamel (s.colour);
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (22));
        b.add_css_class ("card");
        b.add_css_class ("pane");
        var key = new Gtk.Label (s.title.get_char (0).totitle ().to_string ());
        key.add_css_class ("card-key");
        key.add_css_class ("enamel-" + s.colour);
        key.valign = Gtk.Align.CENTER;
        key.set_size_request (u (92), u (92));
        b.append (key);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, u (2));
        words.valign = Gtk.Align.CENTER;
        words.hexpand = true;
        var n = new Gtk.Label (s.title);
        n.add_css_class ("card-name");
        n.xalign = 0;
        n.ellipsize = Pango.EllipsizeMode.END;
        words.append (n);
        var a = new Gtk.Label (about);
        a.add_css_class ("card-about");
        a.xalign = 0;
        a.wrap = true;
        a.lines = 2;
        a.max_width_chars = 1;
        a.hexpand = true;
        a.ellipsize = Pango.EllipsizeMode.END;
        words.append (a);
        b.append (words);
        var state = new Gtk.Label ("");
        state.add_css_class ("card-state");
        state.valign = Gtk.Align.CENTER;
        b.append (state);
        t.child = b;
        t.set_size_request (u (600), u (150));
        Done show = () => {
            bool on = win.choices.on_wall (s.url) != null;
            state.label = on ? "Added" : "Add";
            if (on) t.add_css_class ("on"); else t.remove_css_class ("on");
            t.update_property (Gtk.AccessibleProperty.LABEL, "%s, %s, %s".printf (s.title, about, state.label), -1);
        };
        show ();
        t.clicked.connect (() => {
            bool on = win.choices.toggle (s);
            show ();
            win.notice (on ? "%s is on the wall.".printf (s.title) : "%s is off the wall.".printf (s.title));
        });
        return t;
    }

    // ── Search ──

    public Page found (string words) {
        var p = new Page ("found " + words, words);
        int n = 0;
        var films = new Row ("Films");
        foreach (var f in win.library.films) if (finds (words, "%s %s %s".printf (f.title, f.director, f.year.to_string ())) && films.tiles.length < 40) films.add (film_tile (f));
        foreach (var f in win.library.others) if (finds (words, f.title) && films.tiles.length < 40) films.add (film_tile (f));
        var shows = new Row ("Shows");
        var episodes = new Row ("Episodes");
        foreach (var s in win.library.shows) {
            if (finds (words, s.title)) shows.add (show_tile (s));
            foreach (var e in s.episodes) if (e.title != "" && finds (words, e.title) && episodes.tiles.length < 40) episodes.add (episode_tile (s, e));
        }
        var albums = new Row ("Music");
        foreach (var a in win.albums) {
            var all = new StringBuilder (a.title + " " + a.artist);
            foreach (var t in a.tracks) { all.append (" "); all.append (t.title); }
            if (finds (words, all.str) && albums.tiles.length < 40) albums.add (album_tile (a));
        }
        var sites = new Row ("On the web", 40, "sites");
        foreach (var s in win.choices.sites) if (finds (words, s.title + " " + s.url)) sites.add (site_tile (s));
        foreach (var r in new Row[] { films, shows, episodes, albums, sites }) if (r.tiles.length > 0) {
            n += r.tiles.length;
            if (r == sites) p.wall.add_tray ({ r }); else p.wall.add_row (r);
        }
        p.line = n > 0 ? how_many (n, "match", "matches") : "Nothing on this computer matches";
        var on = new Row (null, 20, "keys");
        var web = word_key ("Search the web", n == 0, words, "On " + win.couch.online.settings ().search_engine, "");
        web.clicked.connect (() => {
            var url = win.couch.online.search_template ().replace ("{0}", Uri.escape_string (words));
            win.open_site (new Site (site_host (url), url));
        });
        on.add (web);
        p.wall.add_row (on);
        return p;
    }

    // ── Settings ──

    public Page settings () {
        var p = new Page ("settings", "Settings");
        var c = win.choices;
        line_row (p, "Folders for films and shows", folders_said (), () => win.go (folders ()));
        line_row (p, "Look through the folders again", win.looking ? "Looking…" : "", () => win.look_again ());
        line_row (p, "Text and picture size on web pages", "%d%%".printf ((int) (c.page_size * 100)), () => {
            var list = new GenericArray<Option> ();
            int at = 0;
            foreach (var s in Choices.PAGE_SIZES) {
                bool on = (s - c.page_size).abs () < 0.01;
                if (on) at = (int) list.length;
                double size = s;
                list.add (new Option ("%d%%".printf ((int) (s * 100)), () => { win.couch.page_size = c.page_size = size; c.save (); win.refresh (); }, "", on));
            }
            win.ask_list ("Text and picture size on web pages", null, list, at);
        });
        line_row (p, "Arrows on web pages", c.cursor ? "Move a cursor" : "Go from link to link", () => { win.steer_with (!c.cursor); win.refresh (); });
        line_row (p, "Ask sites for their pictures", c.site_pictures ? "On" : "Off", () => { c.site_pictures = !c.site_pictures; c.save (); win.refresh (); });
        line_row (p, "Open Theater Mode when I sign in", !win.sample && opens_at_sign_in () ? "On" : "Off", () => {
            try { open_at_sign_in (!opens_at_sign_in ()); } catch (Error e) { win.notice ("That couldn't be saved: %s".printf (e.message)); }
            win.refresh ();
        });
        line_row (p, "Sound, screen and everything else", "The desktop's Settings", () => {
            try { new Subprocess (SubprocessFlags.NONE, "crimson-settings"); win.minimize (); } catch (Error e) { win.notice ("Settings isn't installed."); }
        });
        return p;
    }

    private void line_row (Page p, string title, string end, owned Done then) {
        var r = new Row (null, 0, "lines");
        var l = new LineTile (title, "", end, end);
        Done act = (owned) then;
        l.clicked.connect (() => act ());
        r.add (l);
        p.wall.add_row (r);
    }

    public Page folders () {
        var p = new Page ("folders", "Folders");
        p.line = "Where films and shows are kept";
        var keys = new Row (null, 20, "keys");
        var add = word_key ("Add a folder", true);
        add.clicked.connect (() => win.go (folder_page (Environment.get_home_dir ())));
        keys.add (add);
        p.wall.add_row (keys);
        foreach (var f in win.choices.folders ()) {
            var folder = f;
            bool own = f in win.choices.video_folders;
            line_row (p, short_path (f), own ? "Remove" : "Your Videos folder", () => {
                if (!own) { win.notice ("This is your Videos folder, so it's always looked in."); return; }
                var list = new GenericArray<Option> ();
                list.add (new Option ("Stop looking in it", () => {
                    string[] rest = {};
                    foreach (var x in win.choices.video_folders) if (x != folder) rest += x;
                    win.choices.video_folders = rest;
                    win.choices.save ();
                    win.refresh ();
                    win.look_again ();
                }));
                list.add (new Option ("Cancel", () => { }));
                win.ask_list (short_path (folder), "The folder and its files stay as they are.", list);
            });
        }
        return p;
    }

    /// Finding a folder with the arrows alone.
    public Page folder_page (string dir) {
        string title = Path.get_basename (dir);
        if (dir == Environment.get_home_dir ()) title = "Home"; else if (dir == "/") title = "This computer";
        var p = new Page ("folder " + dir, title);
        p.line = dir;
        var keys = new Row (null, 20, "keys");
        var use = word_key ("Look in this folder", true, p.title, dir);
        use.clicked.connect (() => {
            if (!(dir in win.choices.folders ())) {
                string[] all = win.choices.video_folders;
                all += dir;
                win.choices.video_folders = all;
                win.choices.save ();
                win.look_again ();
            }
            win.notice ("Theater Mode looks in %s now.".printf (short_path (dir)));
            win.place (Place.FILMS);
        });
        keys.add (use);
        if (dir == Environment.get_home_dir ()) {
            var drives = word_key ("Other drives", false, "Other drives", "/run/media");
            drives.clicked.connect (() => {
                var media = Path.build_filename ("/run/media", Environment.get_user_name ());
                if (FileUtils.test (media, FileTest.IS_DIR)) win.go (folder_page (media)); else win.notice ("No other drive is connected. Plug one in and try again.");
            });
            keys.add (drives);
        }
        p.wall.add_row (keys);
        string[] names = {};
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) if (!n.has_prefix (".") && FileUtils.test (Path.build_filename (dir, n), FileTest.IS_DIR)) names += n;
        } catch (Error e) { }
        var sorted = new GenericArray<string> ();
        foreach (var n in names) sorted.add (n);
        sorted.sort ((a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ()));
        int next = 0;
        p.wall.add_later (() => {
            if (next >= sorted.length) return null;
            var n = sorted[next++];
            var r = new Row (null, 0, "lines");
            var l = new LineTile (n, "", "", dir);
            l.clicked.connect (() => win.go (folder_page (Path.build_filename (dir, n))));
            r.add (l);
            return r;
        });
        return p;
    }
}

/// A folder with pictures in it.
public class PictureFolder : Object {
    public string title = "";
    public string[] files = {};

    /// The folders under one that hold pictures, the newest first; the loose ones as a folder too.
    public static GenericArray<PictureFolder> read (string root) {
        var all = new GenericArray<PictureFolder> ();
        walk (root, root, 0, all);
        return all;
    }
    private static void walk (string root, string dir, int depth, GenericArray<PictureFolder> all) {
        if (depth > 5 || all.length > 2000) return;
        var pictures = new GenericArray<string> ();
        var folders = new GenericArray<string> ();
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) {
                if (n.has_prefix (".")) continue;
                var p = Path.build_filename (dir, n);
                if (FileUtils.test (p, FileTest.IS_DIR)) { if (!FileUtils.test (p, FileTest.IS_SYMLINK)) folders.add (p); }
                else { var l = n.down (); foreach (var e in new string[] { ".jpg", ".jpeg", ".png", ".webp", ".gif", ".tif", ".tiff", ".bmp" }) if (l.has_suffix (e)) { pictures.add (p); break; } }
            }
        } catch (Error e) { }
        CompareFunc<string> by_name = (a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ());
        pictures.sort (by_name);
        folders.sort (by_name);
        if (pictures.length > 0) {
            var f = new PictureFolder ();
            f.title = Path.get_basename (dir);
            string[] files = {};
            foreach (var p in pictures) files += p;
            f.files = files;
            all.add (f);
        }
        foreach (var f in folders) walk (root, f, depth + 1, all);
    }
}

}
