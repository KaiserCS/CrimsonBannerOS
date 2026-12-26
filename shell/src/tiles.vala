// SPDX-License-Identifier: GPL-3.0-or-later
// Start's tiles (session/tiles.vala keeps them): the pinned apps in named groups, as graphite tiles of four sizes, the
// groups in as many columns as Start is wide. Live tiles say what's new without opening the app: Calendar the next
// events, Files the last file opened, Notes the newest note, CD Player what's playing (any player that tells the
// session bus, MPRIS), Weather its last forecast, Task Manager the memory in use, Disks the home folder's free space,
// Screenshot and Camera the newest picture as the tile, Screen Recorder and Voice Memos the newest recording, Writer,
// Sheets and Slides the document opened last, Image Viewer the picture opened last; and every tile its app's
// notifications as a count. What they say comes from session/live.vala. Drag a tile to move it (onto another to go
// before it, onto a group's heading to go at its end, onto "New group" to start one); its right button resizes it,
// turns it live or not, moves it to a new group, or unpins it. A group's heading renames it when clicked.
namespace Shell {

namespace Icons {
    private HashTable<string, Gdk.Texture>? glyphs = null;

    /// An app's picture for a tile: ours without the graphite plate they're drawn on (the tile is that plate), others
    /// as they are.
    public Gtk.Image glyph (Session.App? program, int size) {
        unowned Session.App? app = program;
        if (app != null && app.builtin != "") {
            // in the person's accent when the icon theme's copy has it (accent_picture), else the compiled-in one
            var tinted = accent_picture (app.builtin);
            var res = "/org/redstaros/shell/apps/" + app.builtin + ".png";
            if (glyphs == null) glyphs = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
            var key = tinted != null ? tinted + (accent_pictures_in ?? "") : res;
            var tex = glyphs.lookup (key);
            if (tex == null && (tinted != null || has_resource (res))) {
                try {
                    var source = tinted != null ? new Gdk.Pixbuf.from_file (tinted) : new Gdk.Pixbuf.from_resource (res);
                    tex = Gdk.Texture.for_pixbuf (lift (source));
                    glyphs.insert (key, tex);
                } catch (Error e) { }
            }
            if (tex != null) {
                var img = new Gtk.Image.from_paintable (tex);
                img.pixel_size = size;
                return img;
            }
        }
        return Icons.app (app, size);
    }

    /// The plate's own colours (dark greys) made clear, softly at their edge: what's left is the picture on it.
    private Gdk.Pixbuf lift (Gdk.Pixbuf source) {
        var pb = source.has_alpha ? source.copy () : source.add_alpha (false, 0, 0, 0);
        unowned uint8[] px = pb.get_pixels_with_length ();
        int stride = pb.rowstride, w = pb.width, h = pb.height;
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                int i = y * stride + x * 4;
                // The key's bright outer rim lies outside the artwork (40–216 of 256).
                if (x < w / 10 || y < h / 10 || x >= w - w / 10 || y >= h - h / 10) {
                    px[i + 3] = 0;
                    continue;
                }
                int r = px[i], g = px[i + 1], b = px[i + 2];
                int hi = int.max (r, int.max (g, b)), lo = int.min (r, int.min (g, b));
                int lum = (r + g + b) / 3;
                if (hi - lo >= 18) continue;
                if (lum < 75) px[i + 3] = 0;
                else if (lum < 110) px[i + 3] = (uint8) (px[i + 3] * (lum - 75) / 35);
            }
        }
        return pb;
    }
}

/// What's playing, from any media player on the session bus (MPRIS), the one playing first.
public class NowPlaying : Object {
    public string title = "";
    public string artist = "";
    public double progress = -1;            // 0–1, or -1 when the player doesn't say
    public signal void changed ();

    public bool paused = false;
    private bool busy = false;

    public async void refresh () {
        if (busy) return;
        busy = true;
        string t = "", a = "", status = "";
        double p = -1;
        try {
            var bus = yield Bus.get (BusType.SESSION);
            var listed = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames",
                                         null, new VariantType ("(as)"), DBusCallFlags.NONE, 2000, null);
            foreach (var n in listed.get_child_value (0).get_strv ()) {
                if (!n.has_prefix ("org.mpris.MediaPlayer2.")) continue;
                try {
                    var all = yield bus.call (n, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "GetAll",
                                              new Variant ("(s)", "org.mpris.MediaPlayer2.Player"), new VariantType ("(a{sv})"),
                                              DBusCallFlags.NONE, 1000, null);
                    var props = all.get_child_value (0);
                    var st = props.lookup_value ("PlaybackStatus", VariantType.STRING);
                    string s = st != null ? st.get_string () : "Stopped";
                    if (s == "Stopped" || (t != "" && status == "Playing")) continue;
                    var md = props.lookup_value ("Metadata", new VariantType ("a{sv}"));
                    if (md == null) continue;
                    var tv = md.lookup_value ("xesam:title", VariantType.STRING);
                    if (tv == null || tv.get_string () == "") continue;
                    t = tv.get_string ();
                    var av = md.lookup_value ("xesam:artist", VariantType.STRING_ARRAY);
                    a = av != null ? string.joinv (", ", av.get_strv ()) : "";
                    var lv = md.lookup_value ("mpris:length", VariantType.INT64);
                    var pv = props.lookup_value ("Position", VariantType.INT64);
                    p = lv != null && pv != null && lv.get_int64 () > 0 ? (double) pv.get_int64 () / lv.get_int64 () : -1;
                    status = s;
                } catch (Error e) { }
            }
        } catch (Error e) { }
        busy = false;
        if (t != title || a != artist || p != progress || paused != (status == "Paused")) {
            paused = status == "Paused";
            title = t;
            artist = a;
            progress = p;
            changed ();
        }
    }
}

public class TileBoard : Gtk.Box {
    public const int GAP = 4;               // between tiles
    public const int GROUP_GAP = 28;        // between columns of groups
    public delegate Session.App? AppOf (string key);

    /// A tile was clicked (its key).
    public signal void open (string key);
    /// The arrows went past the tiles (up or left).
    public signal void edge (Gtk.DirectionType dir);

    private int _unit = 44;
    /// A small tile's side: bigger in full screen on a big screen.
    public int unit {
        get { return _unit; }
        set { if (value == _unit) return; _unit = value; if (tiles != null) rebuild (); }
    }
    public AppOf app_of;
    private unowned Desk desk;
    private Gtk.Box cols = new Gtk.Box (Gtk.Orientation.HORIZONTAL, GROUP_GAP);
    private Session.Tiles tiles;
    private int width = 0;
    private Gtk.Button[] buttons = {};
    private Gtk.Widget[] new_group_zones = {};
    private NowPlaying playing = new NowPlaying ();
    private HashTable<string, Session.Live.Face> faces = new HashTable<string, Session.Live.Face> (str_hash, str_equal);
    private HashTable<string, Gdk.Texture> pictures = new HashTable<string, Gdk.Texture> (str_hash, str_equal);

    private uint timer;
    private uint tick;
    private Session.RecentFile[] recent = {};
    private GenericSet<string> wanted = new GenericSet<string> (str_hash, str_equal);

    public TileBoard (Desk desk) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.desk = desk;
        add_css_class ("tile-board");
        cols.valign = Gtk.Align.START;
        cols.halign = Gtk.Align.START;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.hexpand = true;
        scroll.child = cols;
        append (scroll);
        playing.changed.connect (() => { if (get_mapped ()) repaint ("cdplayer"); });
        map.connect (() => {
            timer = Timeout.add_seconds (3, () => {
                if (tiles == null) return Source.CONTINUE;
                tick++;
                if (tick % 10 == 0) {
                    // The small calendar still needs to turn at midnight.
                    if (wanted.length == 0) { repaint ("calendar"); return Source.CONTINUE; }
                    read_faces ();
                    repaint ();
                } else {
                    if (wanted.contains ("taskmgr")) {
                        read_face ("taskmgr");
                        repaint ("taskmgr");
                    }
                    if (tick % 2 == 0 && recent.length > 1) {
                        foreach (var id in document_apps) {
                            if (!wanted.contains (id)) continue;
                            read_face (id);
                            repaint (id);
                        }
                    }
                }
                if (tick % 10 != 0 && wanted.contains ("cdplayer")) playing.refresh.begin ();
                return Source.CONTINUE;
            });
        });
        unmap.connect (() => {
            if (timer != 0) Source.remove (timer);
            timer = 0;
        });
        desk.notes.changed.connect (() => { if (get_mapped ()) repaint (); });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => arrow (val));
        add_controller (keys);
    }

    public int group_width { get { return 6 * unit + 5 * GAP; } }

    /// Read the tiles and what the live ones say again, and lay them out <width> pixels wide.
    public void refresh (int width) {
        this.width = width;
        tiles = desk.start_tiles ();
        tick = 0;
        read_faces ();
        rebuild ();
    }

    /// Which live face a program has: ours by name, others (Weather and News) by their .desktop file's.
    private static string face_id (Session.App app) { return app.builtin != "" ? app.builtin : app.file_id; }

    /// What the live tiles that are pinned say, read again from what's on the computer (nothing is fetched).
    private void read_faces () {
        var previous_news = faces.lookup ("crimson-news");
        faces.remove_all ();
        wanted.remove_all ();
        foreach (var g in tiles.groups) foreach (var t in g.tiles) {
            if (!t.live || app_of == null) continue;
            var app = app_of (t.key);
            if (app != null && Session.Live.needs_data (t, face_id (app)))
                wanted.add (face_id (app));
        }
        recent = {};
        foreach (var id in document_apps)
            if (wanted.contains (id)) { recent = StartMenu.recent_files_list (60); break; }
        foreach (var id in wanted.get_values ()) {
            if (id == "crimson-news") {
                if (previous_news != null) faces.insert (id, previous_news);
                read_news ();
            } else read_face (id);
        }
        if (wanted.contains ("cdplayer")) playing.refresh.begin ();
    }

    // The store includes full articles. Never block opening Start on parsing it.
    private bool reading_news;
    private void read_news () {
        if (reading_news) return;
        reading_news = true;
        var path = Path.build_filename (Environment.get_user_data_dir (), "crimson-news", "news.json");
        new Thread<void> ("news-tile", () => {
            var face = Session.Live.news (path);
            Idle.add (() => {
                reading_news = false;
                if (wanted.contains ("crimson-news")) {
                    if (face == null) faces.remove ("crimson-news");
                    else faces.insert ("crimson-news", face);
                    repaint ("crimson-news");
                }
                return Source.REMOVE;
            });
        });
    }

    private const string[] document_apps = { "files", "writer", "sheets", "slides", "imageviewer" };

    private void read_face (string id) {
        var now = new DateTime.now_utc ().to_unix ();
        var config = Session.Paths.config_dir ();
        uint turn = tick / 2;
        Session.Live.Face? f = null;
        switch (id) {
            case "calendar":
                // no events.json (Calendar never used): get_contents leaves it null
                string? json = null;
                try { FileUtils.get_contents (Session.Paths.config_file ("events.json"), out json); } catch (FileError e) { }
                DateTime? page;
                var agenda = Session.Live.agenda (json ?? "", new DateTime.now_local (), desk.settings.clock_24h,
                                                  Holidays.shown (config), out page);
                if (agenda.length < 3) break;
                f = new Session.Live.Face (agenda[0], agenda[1], agenda[2]);
                f.page = page;
                break;
            case "files":
                f = Session.Live.latest_document (recent, {}, now, "Files", false, turn);
                break;
            case "notes":
                var note = Session.Live.latest_note (Path.build_filename (config, "notes"));
                if (note != null) f = new Session.Live.Face ("Notes", "", note);
                break;
            case "crimson-weather":
                string? settings = null;
                var dir = Path.build_filename (Environment.get_user_config_dir (), "crimson-weather");
                try { FileUtils.get_contents (Path.build_filename (dir, "settings.json"), out settings); } catch (FileError e) { }
                f = Session.Live.weather (Path.build_filename (Environment.get_user_cache_dir (), "crimson-weather"), settings,
                                          now, Weather.Units.measurement_locale (), desk.settings.clock_24h);
                break;
            case "crimson-quotes":
                f = Session.Live.quote (Environment.get_system_data_dirs (), new DateTime.now_local ());
                break;
            case "taskmgr":
                string meminfo = "";
                try { FileUtils.get_contents ("/proc/meminfo", out meminfo); } catch (FileError e) { }
                f = Session.Live.memory (meminfo);
                break;
            case "disks":
                try {
                    var info = File.new_for_path (Environment.get_home_dir ()).query_filesystem_info ("filesystem::*");
                    f = Session.Live.free_space ("Home folder", info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE),
                                                 info.get_attribute_uint64 (FileAttribute.FILESYSTEM_SIZE));
                } catch (Error e) { }
                break;
            case "screenshot":
                f = Session.Live.newest_capture ("Screenshot", Path.build_filename (pictures_dir (), "Screenshots"),
                                                 { ".png" }, now, true);
                break;
            case "camera":
                f = Session.Live.newest_capture ("Photo", pictures_dir (), { ".jpg", ".jpeg" }, now, true);
                break;
            case "recorder":
                f = Session.Live.newest_capture ("Recording", Path.build_filename (user_dir (UserDirectory.VIDEOS, "Videos"), "Recordings"),
                                                 { ".mp4", ".webm", ".mkv" }, now);
                break;
            case "voicememos":
                f = Session.Live.newest_capture ("Voice memo", Path.build_filename (Environment.get_home_dir (), "Music", "Voice Memos"),
                                                 { ".ogg", ".opus", ".oga" }, now);
                break;
            case "writer":
                f = Session.Live.latest_document (recent, { ".cbdoc", ".odt", ".docx", ".md", ".markdown" }, now, "Last opened", false, turn);
                break;
            case "sheets":
                f = Session.Live.latest_document (recent, { ".xlsx", ".ods", ".csv", ".tsv" }, now, "Last opened", false, turn);
                break;
            case "slides":
                f = Session.Live.latest_document (recent, { ".cbslides", ".rsslides", ".odp", ".pptx" }, now, "Last opened", false, turn);
                break;
            case "imageviewer":
                f = Session.Live.latest_document (recent, { ".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".tif", ".tiff" }, now,
                                                  "Last viewed", true, turn);
                break;
        }
        if (f != null) faces.insert (id, f);
        else faces.remove (id);
    }

    /// The picture folder where Screenshot and Camera keep theirs (utilities/src/media.vala's user_folder).
    private static string pictures_dir () { return user_dir (UserDirectory.PICTURES, "Pictures"); }

    private static string user_dir (UserDirectory which, string fallback) {
        var d = Environment.get_user_special_dir (which);
        return d != null && d != Environment.get_home_dir () ? d : Path.build_filename (Environment.get_home_dir (), fallback);
    }

    /// A picture for a tile <w> × <h>, scaled down once and kept while the file is unchanged; or null.
    private Gdk.Texture? picture_for (string path, int w, int h) {
        Posix.Stat st;
        if (Posix.stat (path, out st) != 0) return null;
        var key = "%s\t%lld\t%d\t%d".printf (path, (int64) st.st_mtime, w, h);
        var tex = pictures.lookup (key);
        if (tex != null) return tex;
        try {
            // big enough to fill the tile at twice its size (a HiDPI screen), cropped by the Gtk.Picture
            var pb = new Gdk.Pixbuf.from_file_at_scale (path, w * 2 * 3, h * 2, true);
            if (pb.width < w * 2) pb = new Gdk.Pixbuf.from_file_at_scale (path, w * 2, h * 2 * 3, true);
            pb = pb.apply_embedded_orientation () ?? pb;
            tex = Gdk.Texture.for_pixbuf (pb);
        } catch (Error e) { return null; }
        if (pictures.size () > 16) pictures.remove_all ();
        pictures.insert (key, tex);
        return tex;
    }

    /// Lay out again at a new width (Start was resized), without reading anything.
    public void relayout (int width) {
        if (width == this.width || tiles == null) return;
        int before = Session.Tiles.fit_columns (this.width, group_width, GROUP_GAP);
        this.width = width;
        if (Session.Tiles.fit_columns (width, group_width, GROUP_GAP) != before) rebuild ();
    }

    public bool focus_first () {
        foreach (var b in buttons) if (b.is_visible ()) return b.grab_focus ();
        return false;
    }

    private void save () {
        desk.save_tiles (tiles);
        read_faces ();
        rebuild ();
    }

    // ── laying out ──

    private void rebuild () {
        Gtk.Widget? c;
        while ((c = cols.get_first_child ()) != null) cols.remove (c);
        buttons = {};
        new_group_zones = {};
        int n = Session.Tiles.fit_columns (width, group_width, GROUP_GAP);
        // each group's height, to share them out between the columns
        int[] heights = {};
        var packs = new GenericArray<Packed> ();
        foreach (var g in tiles.groups) {
            bool[] installed = {};
            foreach (var t in g.tiles) installed += app_of != null && app_of (t.key) != null;
            var p = new Packed (g, installed);
            packs.add (p);
            heights += p.rows + 2;                // the heading counts for a couple of cells
        }
        var where = Session.Tiles.columns (heights, n);
        var boxes = new Gtk.Box[n];
        int[] tall = new int[n];
        for (int i = 0; i < n; i++) {
            boxes[i] = new Gtk.Box (Gtk.Orientation.VERTICAL, 22);
            boxes[i].set_size_request (group_width, -1);
            cols.append (boxes[i]);
        }
        for (int i = 0; i < packs.length; i++) {
            boxes[where[i]].append (group_widget (i, packs[i]));
            tall[where[i]] += heights[i];
        }
        // where a tile can be dropped to start a group: the bottom of the shortest column, shown while dragging
        int shortest = 0;
        for (int i = 1; i < n; i++) if (tall[i] < tall[shortest]) shortest = i;
        var zone = new_group_zone ();
        boxes[shortest].append (zone);
        if (tiles.groups.length == 0) {
            var hint = new Gtk.Label ("Right-click any app and choose Pin to Start to keep it here as a tile.");
            hint.add_css_class ("caption");
            hint.wrap = true;
            hint.xalign = 0;
            hint.max_width_chars = 40;
            boxes[0].prepend (hint);
        }
    }

    /// A group's tiles packed: those whose app is on this computer (one that isn't keeps its place in the settings,
    /// since it may come back, but takes none on the board).
    private class Packed {
        public Session.TileGroup group;
        public int[] shown = {};            // the tiles' indexes in the group
        public int[] at;                    // and their places, two numbers each
        public int rows;

        public Packed (Session.TileGroup g, bool[] installed) {
            group = g;
            Session.TileSize[] sizes = {};
            for (int i = 0; i < g.tiles.length; i++) if (installed[i]) { shown += i; sizes += g.tiles[i].size; }
            at = Session.Tiles.pack (sizes);
            rows = int.max (2, Session.Tiles.height_of (sizes, at));
        }

        public Session.Tile tile (int k) { return group.tiles[shown[k]]; }
    }

    private int px (int cells) { return cells * unit + (cells - 1) * GAP; }

    private Gtk.Widget group_widget (int gi, Packed p) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var fixed = new Gtk.Fixed ();
        box.append (group_heading (gi, p.group, fixed));
        fixed.set_size_request (group_width, px (p.rows));
        for (int i = 0; i < p.shown.length; i++) {
            var b = tile_widget (p.tile (i));
            fixed.put (b, p.at[2 * i] * (unit + GAP), p.at[2 * i + 1] * (unit + GAP));
            buttons += b;
        }
        // dropped on a tile: before it; elsewhere in the group: at its end
        var drop = new Gtk.DropTarget (typeof (string), Gdk.DragAction.MOVE);
        drop.drop.connect ((v, x, y) => {
            var key = v.get_string ();
            int before = -1;
            for (int i = 0; i < p.shown.length; i++) {
                double tx = p.at[2 * i] * (unit + GAP), ty = p.at[2 * i + 1] * (unit + GAP);
                var s = p.tile (i).size;
                if (x >= tx && x < tx + px (s.cols ()) && y >= ty && y < ty + px (s.rows ())) { before = p.shown[i]; break; }
            }
            if (before >= 0 && p.group.tiles[before].key == key) return true;
            tiles.move (key, gi, before);
            Idle.add (() => { save (); return Source.REMOVE; });
            return true;
        });
        fixed.add_controller (drop);
        box.append (fixed);
        return box;
    }

    /// A group's name: click to rename; the right button to rename or unpin the group.
    private Gtk.Widget group_heading (int gi, Session.TileGroup g, Gtk.Widget contents) {
        var stack = new Gtk.Stack ();
        stack.hhomogeneous = false;
        var name = new Gtk.Button ();
        name.add_css_class ("flat");
        name.add_css_class ("group-name");
        var l = new Gtk.Label (g.name.strip () != "" ? g.name : "Name group");
        l.xalign = 0;
        l.ellipsize = Pango.EllipsizeMode.END;
        if (g.name.strip () == "") l.add_css_class ("dim-label");
        name.child = l;
        name.halign = Gtk.Align.START;
        name.tooltip_text = "Rename this group";
        var entry = new Gtk.Entry ();
        entry.text = g.name;
        entry.placeholder_text = "Name group";
        entry.add_css_class ("group-entry");
        stack.add_named (name, "name");
        stack.add_named (entry, "entry");
        name.clicked.connect (() => { stack.visible_child_name = "entry"; entry.grab_focus (); });
        entry.activate.connect (() => { g.name = entry.text.strip (); save (); });
        var esc = new Gtk.EventControllerKey ();
        esc.key_pressed.connect ((val, code, mods) => {
            if (val != Gdk.Key.Escape) return false;
            stack.visible_child_name = "name";
            name.grab_focus ();
            return true;
        });
        entry.add_controller (esc);
        var menu = new Gtk.GestureClick ();
        menu.button = Gdk.BUTTON_SECONDARY;
        menu.pressed.connect (() => {
            menu.set_state (Gtk.EventSequenceState.CLAIMED);
            popup (name, {
                new Item ("Rename group", () => { stack.visible_child_name = "entry"; entry.grab_focus (); }),
                new Item ("Unpin group from Start", () => { tiles.remove_group (gi); save (); })
            });
        });
        name.add_controller (menu);
        // dropped on the heading: to the end of this group
        var drop = new Gtk.DropTarget (typeof (string), Gdk.DragAction.MOVE);
        drop.drop.connect ((v, x, y) => {
            tiles.move (v.get_string (), gi, -1);
            g.set_data<bool> ("folded", false);
            Idle.add (() => { save (); return Source.REMOVE; });
            return true;
        });
        var heading = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        heading.append (stack);
        var rule = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
        rule.add_css_class ("group-rule");
        rule.valign = Gtk.Align.CENTER;
        rule.hexpand = true;
        heading.append (rule);
        var fold = new Gtk.ToggleButton ();
        fold.add_css_class ("flat");
        fold.add_css_class ("group-fold");
        fold.icon_name = "pan-down-symbolic";
        fold.tooltip_text = "Collapse group";
        fold.update_property (Gtk.AccessibleProperty.LABEL, "Collapse " + l.label, -1);
        fold.toggled.connect (() => {
            // Keep the fold through relayouts for this opening of Start only.
            g.set_data<bool> ("folded", fold.active);
            contents.visible = !fold.active;
            fold.icon_name = fold.active ? "pan-end-symbolic" : "pan-down-symbolic";
            fold.tooltip_text = fold.active ? "Expand group" : "Collapse group";
            fold.update_property (Gtk.AccessibleProperty.LABEL, (fold.active ? "Expand " : "Collapse ") + l.label, -1);
        });
        fold.active = g.get_data<bool> ("folded");
        heading.append (fold);
        heading.add_controller (drop);
        return heading;
    }

    private Gtk.Widget new_group_zone () {
        var zone = new Gtk.Label ("Drop here for a new group");
        zone.add_css_class ("new-group");
        zone.set_size_request (group_width, px (2));
        zone.visible = false;
        var drop = new Gtk.DropTarget (typeof (string), Gdk.DragAction.MOVE);
        drop.drop.connect ((v, x, y) => {
            tiles.move_to_new_group (v.get_string ());
            Idle.add (() => { save (); return Source.REMOVE; });
            return true;
        });
        zone.add_controller (drop);
        new_group_zones += zone;
        return zone;
    }

    // ── a tile ──

    /// What a live tile says, or null.
    private Session.Live.Face? face_of (Session.App? app) {
        if (app == null) return null;
        if (app.builtin == "cdplayer") {
            if (playing.title == "") return null;
            var f = new Session.Live.Face (playing.paused ? "Paused" : "Now playing", playing.title, playing.artist);
            f.progress = playing.progress;
            f.paused = playing.paused;
            return f;
        }
        return faces.lookup (face_id (app));
    }

    /// A large Weather tile's coming hours, along its foot on the same pane of glass as Weather's instruments: each hour, its sky, its temperature.
    /// It takes the corner the app's picture has on other tiles: the sky already says whose tile it is.
    private Gtk.Widget coming_hours (Session.Live.Face face) {
        var well = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        well.add_css_class ("live-hours");
        well.homogeneous = true;
        well.valign = Gtk.Align.END;
        well.margin_start = 8; well.margin_end = 8; well.margin_bottom = 8;
        for (int i = 0; i < face.hours.length; i++) {
            var hour = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            var when = new Gtk.Label (face.hours[i]);
            when.add_css_class ("live-hour");
            hour.append (when);
            hour.append (new Weather.SkyArt (face.hour_codes[i], face.hour_nights[i], 26));
            var temp = new Gtk.Label (face.hour_temps[i]);
            temp.add_css_class ("live-hour-temp");
            hour.append (temp);
            well.append (hour);
        }
        return well;
    }

    private int unread (Session.App? app) {
        if (app == null) return 0;
        int n = 0;
        var name = app.name.casefold ();
        foreach (var note in desk.notes.all ()) if (note.app.casefold () == name) n++;
        return n;
    }

    // Replace only the contents so keyboard focus, drag sources and menus survive.
    private void repaint (string? id = null) {
        foreach (var b in buttons) {
            var t = b.get_data<Session.Tile> ("tile");
            var app = app_of != null ? app_of (t.key) : null;
            if (id != null && (app == null || face_id (app) != id || !t.live)) continue;
            paint (b, t, app);
        }
    }

    private void paint (Gtk.Button b, Session.Tile t, Session.App? app) {
        foreach (var style in b.get_css_classes ())
            if (style == "object-tile" || style == "stationary" || style == "notepad" || style == "sky" || style.has_prefix ("sky-"))
                b.remove_css_class (style);
        var o = new Gtk.Overlay ();
        b.child = o;
        b.overflow = Gtk.Overflow.HIDDEN;
        string id = app != null ? face_id (app) : "";
        bool mini = t.size == Session.TileSize.SMALL;
        var face = app != null && Session.Live.needs_data (t, id) ? face_of (app) : null;
        Gdk.Texture? tex = null;
        if (t.live && app != null && app.builtin == "notes") {
            b.add_css_class ("notepad");
            o.child = NoteTile.build (t.size, face != null ? face.small : app.name);
            b.update_property (Gtk.AccessibleProperty.LABEL, app.name, Gtk.AccessibleProperty.DESCRIPTION,
                               face != null ? face.small : "", -1);
        } else if (t.live && app != null && Session.Live.has_object (id)) {
            b.add_css_class ("object-tile");
            if (face != null && face.picture != null)
                tex = picture_for (face.picture, px (t.size.cols ()), px (t.size.rows ()));
            var art = TileArt.build (t.size, id, app.name, face, tex != null);
            if (tex != null) {
                var photo = new Gtk.Picture.for_paintable (tex);
                photo.content_fit = Gtk.ContentFit.COVER;
                photo.can_shrink = true;
                photo.alternative_text = face.big;
                o.child = photo;
                o.add_overlay (art);
            } else {
                o.child = art;
                if (id == "screenshot" || id == "camera" || id == "imageviewer") {
                    var icon = Icons.glyph (app, mini ? 34 : t.size == Session.TileSize.LARGE ? 105 : 58);
                    icon.halign = icon.valign = Gtk.Align.CENTER;
                    icon.margin_bottom = mini ? 6 : 18;
                    o.add_overlay (icon);
                }
            }
            string description = face != null ? string.join (" ", face.kicker, face.big, face.small).strip () : "";
            if (id == "crimson-news" && face != null) {
                description = string.join (" ", face.kicker, face.big, t.size == Session.TileSize.LARGE ? face.small : "").strip ();
                if (face.unread > 0) description = "%d unread. %s".printf (face.unread, description);
            }
            if (id == "studio") description = "Writer, Sheets and Slides";
            if (mini && id == "calendar") description = Session.Live.long_date (new DateTime.now_local ());
            if (id == "cdplayer" && face != null && face.progress >= 0)
                description += " %.0f%%".printf (100 * face.progress.clamp (0, 1));
            b.update_property (Gtk.AccessibleProperty.LABEL, app.name, Gtk.AccessibleProperty.DESCRIPTION, description, -1);
        } else if (face == null) {
            b.add_css_class ("stationary");
            string name = app != null ? app.name : t.key;
            o.child = StationaryTile.build (app, name, t.size, unit);
            b.update_property (Gtk.AccessibleProperty.LABEL, name, Gtk.AccessibleProperty.DESCRIPTION, "", -1);
        } else {
            // Weather keeps its own sky and hourly forecast.
            var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            col.valign = Gtk.Align.START;
            col.halign = Gtk.Align.FILL;
            var k = new Gtk.Label (face.kicker);
            k.add_css_class ("live-kicker");
            col.append (k);
            if (face.big != "") {
                var big = new Gtk.Label (face.big);
                big.add_css_class ("live-big");
                big.wrap = t.size == Session.TileSize.LARGE;
                big.wrap_mode = Pango.WrapMode.WORD_CHAR;
                big.lines = big.wrap ? 2 : -1;     // (a line count would make Pango wrap an ellipsized one)
                col.append (big);
            }
            if (face.small != "") {
                var small = new Gtk.Label (face.small);
                if (face.big != "") small.margin_end = 22;       // clear of the picture in the corner
                small.add_css_class ("live-small");
                small.wrap = face.big == "" || t.size == Session.TileSize.LARGE;
                small.wrap_mode = Pango.WrapMode.WORD_CHAR;
                small.lines = !small.wrap ? -1 : face.big == "" ? (t.size == Session.TileSize.MEDIUM ? 3 : 5) : 2;
                col.append (small);
            }
            for (var w = col.get_first_child (); w != null; w = w.get_next_sibling ()) {
                var lw = (Gtk.Label) w;
                lw.xalign = 0;
                lw.ellipsize = Pango.EllipsizeMode.END;
                lw.max_width_chars = 1;
                lw.hexpand = true;
            }
            col.set_size_request (px (t.size.cols ()) - 34, -1);
            Gtk.Widget? art = face.sky != "" ? new Weather.SkyArt (face.code, face.night) : null;
            bool hours = false;
            if (art != null) {
                // the sky fills the tile to its edges, so the words keep the tile's padding as margins
                b.add_css_class ("sky");
                b.add_css_class (face.sky);
                o.child = art;
                col.margin_top = 8; col.margin_start = 9; col.margin_end = 9;
                o.add_overlay (col);
                hours = t.size == Session.TileSize.LARGE && face.hours.length > 0;
                if (hours) o.add_overlay (coming_hours (face));
            } else {
                o.child = col;
            }
            var corner = Icons.glyph (app, 20);
            corner.halign = Gtk.Align.END;
            corner.valign = Gtk.Align.END;
            if (art != null) { corner.margin_end = 9; corner.margin_bottom = 6; }
            if (!hours) o.add_overlay (corner);
        }
        int count = unread (app);
        if (count > 0) {
            string shown = "";
            if (t.size != Session.TileSize.SMALL) shown = count > 99 ? "99+" : count.to_string ();
            var badge = new Gtk.Label (shown);
            badge.add_css_class ("tile-badge");
            if (t.size == Session.TileSize.SMALL) badge.add_css_class ("dot");
            badge.halign = Gtk.Align.END;
            badge.valign = Gtk.Align.START;
            o.add_overlay (badge);
        }
    }

    private Gtk.Button tile_widget (Session.Tile t) {
        var app = app_of != null ? app_of (t.key) : null;
        var b = new Gtk.Button ();
        b.add_css_class ("tile");
        b.add_css_class (t.size.to_word ());
        b.set_size_request (px (t.size.cols ()), px (t.size.rows ()));
        b.tooltip_text = app != null ? app.name : t.key;
        b.set_data<string> ("key", t.key);
        b.set_data<Session.Tile> ("tile", t);
        paint (b, t, app);
        b.clicked.connect (() => open (t.key));

        var menu = new Gtk.GestureClick ();
        menu.button = Gdk.BUTTON_SECONDARY;
        menu.pressed.connect (() => { menu.set_state (Gtk.EventSequenceState.CLAIMED); tile_menu (t, app, b); });
        b.add_controller (menu);
        on_hold (b, () => tile_menu (t, app, b));

        var drag = new Gtk.DragSource ();
        drag.actions = Gdk.DragAction.MOVE;
        drag.prepare.connect ((x, y) => new Gdk.ContentProvider.for_value (t.key));
        drag.drag_begin.connect ((d) => {
            drag.set_icon (new Gtk.WidgetPaintable (b), (int) (px (t.size.cols ()) / 2), (int) (px (t.size.rows ()) / 2));
            foreach (var z in new_group_zones) z.visible = true;
        });
        drag.drag_end.connect (() => { foreach (var z in new_group_zones) z.visible = false; });
        b.add_controller (drag);
        return b;
    }

    // ── menus ──

    private delegate void Act ();

    private class Item {
        public string label;
        public Act act;
        public bool check;
        public Item (string label, owned Act act, bool check = false) { this.label = label; this.act = (owned) act; this.check = check; }
    }

    private void popup (Gtk.Widget at, Item[] items) {
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (at);
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return Source.REMOVE; }));
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        foreach (var it in items) {
            if (it.label == "") { box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL)); continue; }
            var b = new Gtk.Button ();
            b.add_css_class ("flat");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var l = new Gtk.Label (it.label);
            l.xalign = 0;
            l.hexpand = true;
            row.append (l);
            if (it.check) row.append (new Gtk.Image.from_icon_name ("object-select-symbolic"));
            b.child = row;
            var item = it;
            b.clicked.connect (() => { pop.popdown (); item.act (); });
            box.append (b);
        }
        pop.child = box;
        pop.popup ();
    }

    private void tile_menu (Session.Tile t, Session.App? app, Gtk.Widget at) {
        var key = t.key;
        Item[] items = { new Item ("Open", () => open (key)), new Item ("", () => {}) };
        foreach (var s in new Session.TileSize[] { Session.TileSize.SMALL, Session.TileSize.MEDIUM, Session.TileSize.WIDE, Session.TileSize.LARGE }) {
            var size = s;
            items += new Item (s.label (), () => { tiles.resize (key, size); save (); }, t.size == s);
        }
        items += new Item ("", () => {});
        if (face_of (app) != null || !t.live || (app != null && (app.builtin == "notes" || Session.Live.has_object (face_id (app)))))
            items += new Item (t.live ? "Turn live tile off" : "Turn live tile on", () => { t.live = !t.live; save (); });
        items += new Item ("Move to a new group", () => { tiles.move_to_new_group (key); save (); });
        if (app != null) {
            var id = app.id;
            items += new Item (desk.is_taskbar_pinned (id) ? "Unpin from taskbar" : "Pin to taskbar", () => desk.toggle_taskbar_pin (id));
        }
        items += new Item ("Unpin from Start", () => { tiles.unpin (key); save (); });
        popup (at, items);
    }

    // ── the keyboard: the arrows go to the nearest tile that way ──

    private bool arrow (uint val) {
        Gtk.DirectionType dir;
        switch (val) {
            case Gdk.Key.Left: dir = Gtk.DirectionType.LEFT; break;
            case Gdk.Key.Right: dir = Gtk.DirectionType.RIGHT; break;
            case Gdk.Key.Up: dir = Gtk.DirectionType.UP; break;
            case Gdk.Key.Down: dir = Gtk.DirectionType.DOWN; break;
            default: return false;
        }
        Gtk.Button? from = null;
        foreach (var b in buttons) if (b.has_focus) from = b;
        if (from == null) return false;
        Graphene.Rect a;
        if (!from.compute_bounds (this, out a)) return false;
        float ax = a.origin.x + a.size.width / 2, ay = a.origin.y + a.size.height / 2;
        Gtk.Button? best = null;
        float best_cost = float.MAX;
        foreach (var b in buttons) {
            if (b == from || !b.is_visible ()) continue;
            Graphene.Rect r;
            if (!b.compute_bounds (this, out r)) continue;
            float bx = r.origin.x + r.size.width / 2, by = r.origin.y + r.size.height / 2;
            float along, across;
            switch (dir) {
                case Gtk.DirectionType.LEFT: along = ax - bx; across = (by - ay).abs (); break;
                case Gtk.DirectionType.RIGHT: along = bx - ax; across = (by - ay).abs (); break;
                case Gtk.DirectionType.UP: along = ay - by; across = (bx - ax).abs (); break;
                default: along = by - ay; across = (bx - ax).abs (); break;
            }
            if (along < 4) continue;
            float cost = along + 2 * across;
            if (cost < best_cost) { best_cost = cost; best = b; }
        }
        if (best != null) best.grab_focus ();
        else edge (dir);
        return true;
    }
}

}
