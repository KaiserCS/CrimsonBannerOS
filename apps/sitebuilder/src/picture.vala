// SPDX-License-Identifier: GPL-3.0-or-later
// A picture for the site: drawn again at a size pages use, so that where and when a photo was taken doesn't go along.
namespace SiteBuilder {

public class Picture : Object {
    public const int MOST = 1600;

    /// Puts a picture in the site's folder. Its name there, and its size as "800x600".
    public static string add (Site s, string folder, string path, out string size) throws Error {
        int w, h;
        if (Gdk.Pixbuf.get_file_info (path, out w, out h) == null) throw new Trouble.UNREADABLE ("It isn't a picture this computer can read");
        // (a picture says its size before it's unpacked: one far too large for memory isn't)
        if ((int64) w * h > 200000000) throw new Trouble.NOT_ALLOWED ("It's too large, %d by %d".printf (w, h));
        var p = new Gdk.Pixbuf.from_file (path).apply_embedded_orientation ();
        if (int.max (p.width, p.height) > MOST) {
            double by = (double) MOST / int.max (p.width, p.height);
            p = p.scale_simple (int.max (1, (int) (p.width * by + 0.5)), int.max (1, (int) (p.height * by + 0.5)), Gdk.InterpType.HYPER);
        }
        // a drawing stays sharp as PNG; a photo is far smaller as JPEG
        bool drawing = p.has_alpha || path.down ().has_suffix (".png") || path.down ().has_suffix (".gif") || path.down ().has_suffix (".svg");
        var clean = strip (p);
        uint8[] data;
        if (drawing) clean.save_to_bufferv (out data, "png", {}, {}); else clean.save_to_bufferv (out data, "jpeg", { "quality" }, { "85" });
        var stem = Path.get_basename (path);
        int dot = stem.last_index_of_char ('.');
        var to = s.free_media ("pictures", (dot > 0 ? stem.substring (0, dot) : stem) + (drawing ? ".png" : ".jpg"), folder);
        DirUtils.create_with_parents (Path.build_filename (folder, "pictures"), 0755);
        FileUtils.set_data (Path.build_filename (folder, to), data);
        s.media.add (to);
        size = "%dx%d".printf (p.width, p.height);
        return to;
    }

    /// The dots alone, without anything the file said about them.
    private static Gdk.Pixbuf strip (Gdk.Pixbuf p) {
        var q = new Gdk.Pixbuf (Gdk.Colorspace.RGB, p.has_alpha, 8, p.width, p.height);
        p.copy_area (0, 0, p.width, p.height, q, 0, 0);
        return q;
    }
}

}
