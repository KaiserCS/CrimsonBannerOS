// SPDX-License-Identifier: GPL-3.0-or-later
// How a file is pictured, shared by Files and the file chooser: its kind's symbol, or a small picture of what's in it.
using Utility;

namespace Utility {

/// A kind's symbolic picture in its colour.
public void show_kind (Gtk.Image img, Entry e) {
    img.icon_name = e.is_link && e.kind == FileKind.OTHER ? "emblem-symbolic-link-symbolic" : kind_icon (e.kind);
    var old = img.get_data<string> ("kind");
    if (old != null) img.remove_css_class (old);
    var k = kind_class (e.kind);
    img.add_css_class (k);
    img.set_data<string> ("kind", k);
}

/// The same for a file shown large, where a folder has its full picture.
public void show_large (Gtk.Image img, Entry e, string home) {
    show_kind (img, e);
    if (e.kind == FileKind.FOLDER) img.gicon = new ThemedIcon.from_names (folder_pictures (e.path, home));
}

private FileMonitor? icons_monitor;
private uint icons_later;

/// The person's own icons (~/.local/share/icons) first and last in GTK's search, as the desktop has them: the shell
/// draws the folders there in the accent, and GTK 4 would show the installed crimson ones over them. Read again when
/// the shell has drawn them in another accent, which it marks in the theme's folder.
public void files_icons () {
    if (icons_monitor == null) {
        try {
            icons_monitor = File.new_build_filename (Environment.get_user_data_dir (), "icons", "CrimsonBanner", ".crimson-accent")
                .monitor_file (FileMonitorFlags.WATCH_MOVES);
            icons_monitor.changed.connect (() => {
                if (icons_later != 0) Source.remove (icons_later);
                icons_later = Timeout.add (500, () => { icons_later = 0; files_icons (); return Source.REMOVE; });
            });
        } catch (Error e) { }       // the folders then change the next time the program starts
    }
    var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
    var own = Path.build_filename (Environment.get_user_data_dir (), "icons");
    string[] path = { own };
    foreach (var d in theme.search_path) if (d != own) path += d;
    path += own;
    theme.search_path = path;
}

/// Pictures of pictures (and of videos and PDFs, when another program has made a freedesktop.org thumbnail), made
/// small on a thread of their own, one at a time.
public class Thumbs : Object {
    private HashTable<string, Gdk.Texture> made = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private GenericSet<string> asked = new GenericSet<string> (str_hash, str_equal);
    private AsyncQueue<string> queue = new AsyncQueue<string> ();
    private bool started;
    private Queue<string> videos = new Queue<string> ();
    private bool making;
    public signal void ready (string path, Gdk.Texture texture);

    private static string key (string path, int64 modified) { return path + ":" + modified.to_string (); }

    public Gdk.Texture? lookup (Entry e) { return made.lookup (key (e.path, e.modified)); }

    public void want (Entry e) {
        if (e.kind != FileKind.PICTURE && e.kind != FileKind.VIDEO && e.kind != FileKind.PDF) return;
        var k = key (e.path, e.modified);
        if (asked.contains (k)) return;
        asked.add (k);
        if (!started) { started = true; new Thread<void*> ("thumbnails", work); }
        queue.push ("%s\n%s\n%s\n%s".printf (e.path, e.modified.to_string (), e.kind == FileKind.PICTURE ? "p" : (e.kind == FileKind.VIDEO ? "v" : "o"), e.size.to_string ()));
    }

    private void* work () {
        while (true) {
            var job = queue.pop ();
            var parts = job.split ("\n");
            if (parts.length < 4) continue;
            var path = parts[0];
            Gdk.Pixbuf? pb = null;
            try {
                var md5 = Checksum.compute_for_string (ChecksumType.MD5, Filename.to_uri (path));
                foreach (var size in new string[] { "x-large", "large", "normal" }) {
                    var f = Path.build_filename (Environment.get_user_cache_dir (), "thumbnails", size, md5 + ".png");
                    if (!FileUtils.test (f, FileTest.EXISTS)) continue;
                    var kept = new Gdk.Pixbuf.from_file (f);
                    // one made before the file last changed shows what it was
                    var when = kept.get_option ("tEXt::Thumb::MTime");
                    if (when == null || when == parts[1]) { pb = kept; break; }
                }
            } catch (Error e) { pb = null; }
            if (pb == null && parts[2] == "p" && int64.parse (parts[3]) < 80 * 1024 * 1024) {
                try {
                    pb = new Gdk.Pixbuf.from_file_at_scale (path, 320, 320, true);
                    var turned = pb.apply_embedded_orientation ();
                    if (turned != null) pb = turned;
                } catch (Error e) { pb = null; }
            }
            if (pb == null && parts[2] == "v") {
                // once only: the job goes back in as "o" when its picture is made
                Idle.add (() => { videos.push_tail (job); if (!making) make_videos.begin (); return GLib.Source.REMOVE; });
            }
            if (pb == null) continue;
            var k = key (path, int64.parse (parts[1]));
            var done = pb;
            Idle.add (() => {
                var t = Gdk.Texture.for_pixbuf (done);
                made.insert (k, t);
                ready (path, t);
                return GLib.Source.REMOVE;
            });
        }
    }

    /// Pictures of videos, made one at a time by Video's own program, which keeps them where every program looks.
    private async void make_videos () {
        making = true;
        var exe = which ("crimson-video");
        while (exe != null && !videos.is_empty ()) {
            var job = videos.pop_head ();
            var parts = job.split ("\n");
            string said;
            if ((yield run_to_end ({ exe, "--thumbnail", parts[0] }, 20, out said)) == 0) queue.push ("%s\n%s\no\n%s".printf (parts[0], parts[1], parts[3]));
        }
        making = false;
    }
}

}
