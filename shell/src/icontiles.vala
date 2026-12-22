// SPDX-License-Identifier: GPL-3.0-or-later
// Programs with a brand of their own (Firefox, Steam, Discord…) set on the icon theme's glossy key, in the person's
// copy of the theme (session/icontiles.vala says which and where): each one's own icon, from the other installed
// themes, drawn at 32, 48, 64 and 128 on the key Icons.key draws, the picture in 40–216 of 256 as ours are.
// A few seconds after the desktop starts, and again when the installed programs change; only while Crimson Banner
// is the icon theme in use. Nothing leaves the computer. Then our own pictures in the person's accent, when it isn't
// crimson (crimson-theme icons).
namespace Shell {

public class IconTiles : Object {
    private unowned Desk desk;
    private uint later = 0;

    public IconTiles (Desk desk) {
        this.desk = desk;
        desk.apps.changed.connect (() => soon (5));
    }

    /// Makes the tiles <seconds> from now (again, if it was waiting).
    public void soon (uint seconds) {
        if (later != 0) Source.remove (later);
        later = Timeout.add_seconds (seconds, () => { later = 0; run (); return Source.REMOVE; });
    }

    private void run () {
        if (Session.LookAndFeel.icon_theme (desk.settings) != Session.LookAndFeel.OUR_THEME) return;
        var system = Session.IconTiles.system_dir ();
        if (system == null) return;
        var dir = Session.IconTiles.user_dir ();
        var kept = Session.IconTiles.prepare (dir, system);
        if (kept == null) { warning ("icon tiles: %s can't be made ready", dir); return; }
        var wanted = Session.IconTiles.wanted (desk.apps.all (), system);
        Session.IconTiles.remove_unwanted (dir, kept, wanted);
        // the copy is ours from here on, even if this run stops part way: what's kept, then what's made
        string[] still = {};
        foreach (var n in kept) if (n in wanted) still += n;
        try { FileUtils.set_contents (Path.build_filename (dir, Session.IconTiles.STAMP), Session.IconTiles.stamp_text (still)); }
        catch (FileError e) { warning ("icon tiles: %s", e.message); return; }
        // each program's own icon, as the other themes have it (not our copy, which is being made)
        var theirs = new Gtk.IconTheme ();
        theirs.theme_name = "hicolor";
        string[] made = {};
        foreach (var name in wanted) {
            if (!theirs.has_icon (name)) continue;
            bool all = true;
            foreach (var s in Session.IconTiles.SIZES) {
                var path = Session.IconTiles.tile_path (dir, name, s);
                if (name in kept && FileUtils.test (path, FileTest.EXISTS)) continue;
                if (!draw (theirs, name, s, path)) { all = false; break; }
            }
            if (all) made += name;
            else foreach (var s in Session.IconTiles.SIZES) FileUtils.unlink (Session.IconTiles.tile_path (dir, name, s));
        }
        try { FileUtils.set_contents (Path.build_filename (dir, Session.IconTiles.STAMP), Session.IconTiles.stamp_text (made)); }
        catch (FileError e) { warning ("icon tiles: %s", e.message); }
        accent_pictures (dir, system);
    }

    /// Has GTK read the icon theme's folders again, the person's own (~/.local/share/icons) first and last. GTK 4 lets
    /// the last folder with a picture win, so the installed crimson pictures would hide the copy's in the accent; first
    /// too, for a GTK that takes the first, and for the copy's index. GTK would otherwise look again only when something
    /// new is asked for, and the folders and files on the desktop are shown already.
    public static void reload () {
        var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
        var own = Path.build_filename (Environment.get_user_data_dir (), "icons");
        string[] path = { own };
        foreach (var d in theme.search_path) if (d != own) path += d;
        path += own;
        theme.search_path = path;
    }

    private Subprocess? painting = null;

    /// The shell's own pictures of its apps (Icons.app, Icons.glyph) from the copy while it's in this accent.
    private static void show_pictures (string dir, string accent) {
        bool ready = Session.IconTiles.accent_of (dir) == accent.up ();
        Icons.accent_pictures_dir = ready ? dir : null;
        Icons.accent_pictures_in = ready ? accent.up () : null;
    }

    /// Our own pictures in the person's accent (a theme pack's, or one chosen in Settings), drawn by crimson-theme in
    /// the copy beside the tiles; taken away again for crimson, the installed theme's own colour.
    private void accent_pictures (string dir, string system) {
        var accent = desk.settings.accent;
        show_pictures (dir, accent);
        if (painting != null || !Session.IconTiles.accent_wanted (dir, accent, system)) return;
        if (Environment.find_program_in_path ("crimson-theme") == null) return;
        try {
            painting = new Subprocess.newv ({ "crimson-theme", "icons", system, dir, accent }, SubprocessFlags.STDOUT_SILENCE);
        } catch (Error e) { warning ("icons in the accent: %s", e.message); return; }
        painting.wait_check_async.begin (null, (o, res) => {
            try { painting.wait_check_async.end (res); }
            catch (Error e) { warning ("icons in the accent: %s", e.message); }
            painting = null;
            var now = desk.settings.accent;
            show_pictures (dir, now);
            reload ();
            if (desk.desktop != null) desk.desktop.pictures_changed ();
            // the accent changed again while they were drawn
            if (now.up () != accent.up ()) soon (2);
        });
    }

    /// One tile: the key, and on it the program's own icon at the size of our pictures (176 of 256), centred.
    public static bool draw (Gtk.IconTheme theirs, string name, int size, string path) {
        int inner = (int) Math.round (size * 176.0 / 256);
        // asked for at twice the size, so a PNG-only icon comes from its largest picture
        var icon = theirs.lookup_icon (name, null, inner * 2, 1, Gtk.TextDirection.NONE, 0);
        var file = icon.file;
        if (file == null || file.get_path () == null) return false;
        Gdk.Pixbuf picture;
        try { picture = new Gdk.Pixbuf.from_file_at_scale (file.get_path (), inner, inner, true); }
        catch (Error e) { return false; }
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, size, size);
        var cr = new Cairo.Context (surface);
        // the key's short shadow under it, then the key
        double k = size / 256.0;
        Icons.rounded (cr, 8 * k, 11 * k, 240 * k, 240 * k, 54 * k);
        cr.set_source_rgba (0, 0, 0, 0.35);
        cr.fill ();
        Icons.key (cr, size);
        Gdk.cairo_set_source_pixbuf (cr, picture, (size - picture.width) / 2.0, (size - picture.height) / 2.0);
        cr.paint ();
        surface.flush ();
        return surface.write_to_png (path + ".part") == Cairo.Status.SUCCESS && FileUtils.rename (path + ".part", path) == 0;
    }
}

}
