// SPDX-License-Identifier: GPL-3.0-or-later
// The pictures on the sites' keys. A site on the wall without one is asked for the picture it gives phones and
// browsers: its first page, what that page names, and nothing else, with no cookies. It's set on a plate when it's too
// small or too bare to fill the key, and kept, so each site is asked once.
namespace Theater {

public class SitePictures : Object {
    /// A site's picture is there now.
    public signal void came (string host);

    private Soup.Session session;
    private Queue<Site> waiting = new Queue<Site> ();
    private GenericSet<string> asked = new GenericSet<string> (str_hash, str_equal);
    private int busy;
    private const int AT_ONCE = 3;
    private const int PAGE_MOST = 1024 * 1024;
    private const int PICTURE_MOST = 2 * 1024 * 1024;
    private const int SIDE = 344;                   // twice a key's 172
    private const int64 AGAIN = 3 * 24 * 3600;      // before a site that had none is asked again

    public SitePictures () {
        session = (Soup.Session) Object.new (typeof (Soup.Session), "timeout", 15, "max-conns-per-host", 2);
        // some sites answer only what looks like a browser
        session.user_agent = new WebKit.Settings ().user_agent;
    }

    public static string file_for (string host) {
        return Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "theater", "keys", Checksum.compute_for_string (ChecksumType.MD5, host) + ".png");
    }
    private static bool has (string host) { return FileUtils.test (file_for (host), FileTest.EXISTS); }
    private static bool had_none (string host) {
        Posix.Stat st;
        return Posix.stat (file_for (host) + ".none", out st) == 0 && new DateTime.now_utc ().to_unix () - (int64) st.st_mtime < AGAIN;
    }

    /// Asks the sites that have no picture yet.
    public void look (GenericArray<Site> sites) {
        foreach (var s in sites) {
            var host = site_host (s.url);
            if (host in asked || has (host) || had_none (host)) continue;
            asked.add (host);
            waiting.push_tail (s);
        }
        while (busy < AT_ONCE && !waiting.is_empty ()) work.begin ();
    }

    private async void work () {
        busy++;
        while (!waiting.is_empty ()) yield ask (waiting.pop_head ());
        busy--;
    }

    private async void ask (Site s) {
        var host = site_host (s.url);
        string page, manifest;
        var html = yield get (s.url, PAGE_MOST, out page);
        if (html == null) { asked.remove (host); return; }       // no network, or the site's away: next time
        var icons = icons_in_page (text_of (html), page, out manifest);
        if (manifest != null && (icons.length == 0 || icons[0].size < 144)) {
            string at;
            var m = yield get (manifest, PAGE_MOST, out at);
            if (m != null) foreach (var i in icons_in_manifest (text_of (m), at)) icons.insert (0, i);
        }
        // where they're looked for when a page doesn't say
        foreach (var usual in new string[] { "/apple-touch-icon.png", "/favicon.ico" }) {
            var u = icon_address (page, usual);
            if (u != null) icons.add (new IconLink (u, 0));
        }
        if (!(yield take (host, icons))) {
            DirUtils.create_with_parents (Path.get_dirname (file_for (host)), 0700);
            try { FileUtils.set_contents (file_for (host) + ".none", ""); } catch (Error e) { }
        }
    }

    /// From an open page, which may name its pictures only once it has run.
    public async void from_page (string host, string[] urls) {
        if (has (host)) return;
        asked.add (host);
        var icons = new GenericArray<IconLink> ();
        foreach (var u in urls) if (u.has_prefix ("https://")) icons.add (new IconLink (u, 0));
        yield take (host, icons);
    }

    /// Keeps the first that can be drawn.
    private async bool take (string host, GenericArray<IconLink> icons) {
        for (int i = 0; i < int.min (icons.length, 6); i++) {
            string at;
            var b = yield get (icons[i].url, PICTURE_MOST, out at);
            if (b == null || !(yield draw (b, file_for (host)))) continue;
            FileUtils.unlink (file_for (host) + ".none");
            came (host);
            return true;
        }
        return false;
    }

    private static string text_of (Bytes b) { return ((string) b.get_data ()).substring (0, (long) b.get_size () - 1).make_valid (); }

    /// What's at an address, with a 0 after it, and where it was in the end; null when it didn't come or is over `most`.
    private async Bytes? get (string url, int most, out string at) {
        at = url;
        try {
            var m = new Soup.Message ("GET", url);
            if (m == null) return null;
            var from = yield session.send_async (m, Priority.LOW, null);
            at = m.uri.to_string ();
            if (m.status_code != 200) return null;
            var all = new ByteArray ();
            while (true) {
                var b = yield from.read_bytes_async (65536, Priority.LOW, null);
                if (b.get_size () == 0) break;
                all.append (b.get_data ());
                if (all.len > most) return null;
            }
            all.append ({ 0 });
            return ByteArray.free_to_bytes ((owned) all);
        } catch (Error e) { return null; }
    }

    private static async bool draw (Bytes b, string file) {
        bool ok = false;
        new Thread<void> ("key", () => {
            ok = key_picture (b, file);
            Idle.add (draw.callback);
        });
        yield;
        return ok;
    }

    private static bool key_picture (Bytes b, string file) {
        try {
            var loader = new Gdk.PixbufLoader ();
            // a drawing is asked for at the size it's wanted, and nothing is unpacked larger
            loader.size_prepared.connect ((w, h) => {
                if (w < 1 || h < 1) return;
                double s = (double) SIDE / int.max (w, h);
                bool drawing = loader.get_format () != null && loader.get_format ().is_scalable ();
                if (drawing || s < 1) loader.set_size (int.max (1, (int) (w * s)), int.max (1, (int) (h * s)));
            });
            try { loader.write_bytes (new Bytes.from_bytes (b, 0, b.get_size () - 1)); }
            catch (Error e) { try { loader.close (); } catch (Error e2) { } return false; }
            loader.close ();
            var p = loader.get_pixbuf ();
            if (p == null || int.max (p.width, p.height) < 24) return false;
            var key = plate (p);
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            key.save (file + ".part", "png");
            return FileUtils.rename (file + ".part", file) == 0;
        } catch (Error e) { return false; }
    }

    /// The whole key when the picture is square, solid and large enough; else in the middle of a white or a dark plate,
    /// whichever it shows on.
    private static Gdk.Pixbuf plate (Gdk.Pixbuf p) {
        double light, clear;
        weigh (p, out light, out clear);
        bool fills = clear < 0.02 && int.min (p.width, p.height) >= 96 && (p.width - p.height).abs () * 20 < p.width;
        var key = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, SIDE, SIDE);
        key.fill ((uint32) (light > 0.7 && clear >= 0.02 ? 0x26262Bff : 0xF4F4F1ff));
        double most = fills ? SIDE : SIDE * 0.62;
        double k = most / (fills ? int.min (p.width, p.height) : int.max (p.width, p.height));
        if (!fills) k = double.min (k, 4);          // a tab's little picture isn't blown up to a blur
        double x = (SIDE - p.width * k) / 2, y = (SIDE - p.height * k) / 2;
        int left = int.max (0, (int) x), top = int.max (0, (int) y);
        int right = int.min (SIDE, (int) Math.ceil (x + p.width * k)), foot = int.min (SIDE, (int) Math.ceil (y + p.height * k));
        p.composite (key, left, top, right - left, foot - top, x, y, k, k, Gdk.InterpType.BILINEAR, 255);
        return key;
    }

    /// How light what's drawn is, 0 to 1, and how much of it is see-through.
    private static void weigh (Gdk.Pixbuf p, out double light, out double clear) {
        light = clear = 0;
        unowned uint8[] px = p.get_pixels ();
        double seen = 0;
        for (int y = 0; y < p.height; y++) for (int x = 0; x < p.width; x++) {
            int at = y * p.rowstride + x * p.n_channels;
            double a = p.has_alpha ? px[at + 3] / 255.0 : 1;
            light += a * (0.2126 * px[at] + 0.7152 * px[at + 1] + 0.0722 * px[at + 2]) / 255.0;
            seen += a;
        }
        if (seen > 0) light /= seen;
        clear = 1 - seen / (p.width * p.height);
    }
}

}
