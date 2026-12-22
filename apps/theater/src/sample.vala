// SPDX-License-Identifier: GPL-3.0-or-later
// An example library, for the tests' pictures: films out of copyright under posters drawn here, in a folder of its own
// that goes when the program does. Nothing of the person's is read.
namespace Theater {

public class Sample : Object {
    private static string? dir;

    private const string[] FILMS = {
        "Metropolis|1927|153|Fritz Lang", "Battleship Potemkin|1925|75|Sergei Eisenstein", "Salt of the Earth|1954|94|Herbert J. Biberman",
        "Man with a Movie Camera|1929|68|Dziga Vertov", "Nosferatu|1922|94|F. W. Murnau", "The General|1926|78|Buster Keaton and Clyde Bruckman",
        "A Trip to the Moon|1902|13|Georges Méliès", "Night of the Living Dead|1968|96|George A. Romero", "Sherlock Jr.|1924|45|Buster Keaton",
        "The Cabinet of Dr. Caligari|1920|74|Robert Wiene", "Strike|1925|82|Sergei Eisenstein", "Charade|1963|113|Stanley Donen",
        "Häxan|1922|105|Benjamin Christensen", "His Girl Friday|1940|92|Howard Hawks" };

    public static void fill (TheaterWindow w) throws Error {
        dir = DirUtils.make_tmp ("crimson-theater-XXXXXX");
        foreach (var g in w.directory) foreach (var s in g.sites)
            if (s.title in new string[] { "Internet Archive", "Means TV", "PeerTube", "Blender Films", "NASA+", "SomaFM", "Wikipedia", "ARTE", "Lichess", "LibriVox", "CCC Media", "Democracy Now!", "Libreflix", "YouTube", "Wikimedia Commons" }) w.choices.sites.add (s);
        int i = 0;
        foreach (var line in FILMS) {
            var p = line.split ("|");
            var f = new Film ();
            f.title = p[0];
            f.year = int.parse (p[1]);
            f.minutes = int.parse (p[2]);
            f.director = p[3];
            f.path = Path.build_filename (dir, f.title + ".mkv");
            f.added = 1000 - i;
            f.known = true;
            f.plot = i == 0 ? "In a city of towers, the owners live in the light and the workers keep its machines running below ground. The son of the city's master follows a teacher named Maria down to them and sees what the towers stand on." : "";
            // some without, to show the lettered card
            if (i != 5 && i != 8 && i != 11) f.poster = draw (i, 428, 642, false);
            f.still = draw (i, 800, 450, true);
            w.library.films.add (f);
            i++;
        }
        for (int n = 0; n < 5; n++) {
            var s = new Show ();
            s.title = new string[] { "One Step Beyond", "The Beverly Hillbillies", "Adventures of Robin Hood", "Decoy", "Flash Gordon" }[n];
            s.poster = n == 1 || n == 3 ? null : draw (20 + n, 428, 642, false);
            for (int season = 1; season <= (n == 0 ? 2 : 1); season++) for (int e = 1; e <= 8; e++) {
                var x = new Episode ();
                x.show = s.title;
                x.season = season;
                x.number = e;
                if (n == 0) x.title = new string[] { "The Bride Possessed", "Night of April 14th", "Emergency Only", "The Dark Room", "Twelve Hours to Live", "Epilogue", "The Dream", "Premonition" }[e - 1];
                x.path = Path.build_filename (dir, "%d-%d-%d.mkv".printf (n, season, e));
                x.still = draw (30 + n * 7 + e + season * 3, 800, 450, true);
                s.episodes.add (x);
            }
            w.library.shows.add (s);
        }
        w.sample_begun (w.library.films[4].path, 22 * 60000, 94 * 60000);
        w.sample_begun (w.library.shows[0].episodes[2].path, 16 * 60000, 25 * 60000);
        w.sample_begun (w.library.films[3].path, 50 * 60000, 68 * 60000);
        w.sample_begun (w.library.films[0].path, 41 * 60000, 153 * 60000);
        for (int n = 0; n < 9; n++) {
            var a = new Utility.Album ();
            a.title = new string[] { "Little Red Songbook", "Dust Bowl Ballads", "Songs of the Miners", "Rags and Waltzes", "St. Louis Blues", "Symphony No. 7", "Work Songs", "Sacred Harp", "Bread and Roses" }[n];
            a.artist = new string[] { "Joe Hill", "Woody Guthrie", "Aunt Molly Jackson", "Scott Joplin", "Bessie Smith", "Dmitri Shostakovich", "Various artists", "Various artists", "Lawrence Choir" }[n];
            a.key = "sample %d".printf (n);
            if (n % 3 != 1) a.cover = draw (60 + n, 500, 500, false);
            string[] songs = { "The Preacher and the Slave", "There Is Power in a Union", "Casey Jones, the Union Scab", "The Rebel Girl", "Workers of the World, Awaken!", "Mr. Block", "The Tramp", "Where the River Shannon Flows" };
            for (int t = 0; t < songs.length; t++) {
                var x = new Utility.Track ();
                x.title = songs[t];
                x.artist = a.artist;
                x.number = t + 1;
                x.length = (150 + 17 * t) * 1000;
                x.path = "/sample/%d/%d".printf (n, t);
                a.tracks.add (x);
            }
            w.albums.add (a);
        }
        for (int n = 0; n < 6; n++) {
            var f = new PictureFolder ();
            f.title = new string[] { "May Day 2026", "Garden", "Lake Michigan", "Convention", "Grandmother's albums", "Workshop" }[n];
            string[] files = {};
            for (int k = 0; k < 5; k++) files += draw (80 + n * 6 + k, 800, 450, true);
            f.files = files;
            w.picture_folders.add (f);
        }
    }

    public static void clear () {
        if (dir == null) return;
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) FileUtils.unlink (Path.build_filename (dir, n));
        } catch (Error e) { }
        DirUtils.remove (dir);
    }

    public static Gdk.Texture? scene () {
        try { return Gdk.Texture.from_filename (draw (0, 1920, 1080, true)); } catch (Error e) { return null; }
    }

    private const uint32[] INKS = { 0xB5261E, 0xE3B23C, 0x23425F, 0xE8DFC8, 0x2F6B5E, 0xD8703A, 0x7A8CA3, 0x4B2E4A };

    private static void ink (Cairo.Context cr, uint32 c, double a = 1) {
        cr.set_source_rgba (((c >> 16) & 255) / 255.0, ((c >> 8) & 255) / 255.0, (c & 255) / 255.0, a);
    }

    /// A picture of cut paper: towers, a wheel, a beam of light, a sun and sea, each from its number.
    private static string draw (int n, int w, int h, bool scene) {
        var s = new Cairo.ImageSurface (Cairo.Format.RGB24, w, h);
        var cr = new Cairo.Context (s);
        var r = new Rand.with_seed (n + 11);
        uint32 ground = INKS[(n * 3 + 2) % 8], first = INKS[(n * 3 + 5) % 8], second = INKS[(n * 5 + 3) % 8];
        if (first == ground) first = INKS[(n * 3 + 6) % 8];
        if (second == ground || second == first) second = INKS[(n * 5 + 4) % 8];
        ink (cr, ground);
        cr.paint ();
        double m = double.min (w, h);
        switch (n % 5) {
        case 0:                                 // towers under a searchlight
            ink (cr, second, 0.85);
            cr.move_to (w * 0.12, h);
            cr.line_to (w * 0.62, 0);
            cr.line_to (w * 0.98, 0);
            cr.close_path ();
            cr.fill ();
            double x = 0;
            while (x < w) {
                double tw = w * r.double_range (0.08, 0.17), th = h * r.double_range (0.25, 0.72);
                ink (cr, 0x141416);
                cr.rectangle (x, h - th, tw, th);
                cr.fill ();
                ink (cr, first, 0.9);
                for (double wy = h - th + m * 0.04; wy < h - m * 0.05; wy += m * 0.05) for (double wx = x + tw * 0.18; wx < x + tw * 0.8; wx += tw * 0.28)
                    if (r.next_double () < 0.45) { cr.rectangle (wx, wy, tw * 0.14, m * 0.022); cr.fill (); }
                x += tw * 0.92;
            }
            break;
        case 1:                                 // a ship's bows and the sea
            ink (cr, first);
            cr.arc (w * 0.66, h * 0.30, m * 0.24, 0, 7);
            cr.fill ();
            ink (cr, 0x141416);
            cr.move_to (w * 0.05, h * 0.36);
            cr.line_to (w * 0.94, h * 0.52);
            cr.line_to (w * 0.70, h * 0.92);
            cr.line_to (0, h * 0.92);
            cr.close_path ();
            cr.fill ();
            for (int i = 0; i < 5; i++) {
                ink (cr, i % 2 == 0 ? second : ground);
                double y = h * (0.80 + i * 0.05);
                cr.move_to (0, h);
                cr.line_to (0, y);
                for (int k = 0; k < 8; k++) cr.curve_to (w * (k + 0.3) / 8, y - m * 0.05, w * (k + 0.7) / 8, y - m * 0.05, w * (k + 1) / 8.0, y);
                cr.line_to (w, h);
                cr.close_path ();
                cr.fill ();
            }
            break;
        case 2:                                 // hills, and people on the road
            ink (cr, first);
            cr.rectangle (0, 0, w, h * 0.42);
            cr.fill ();
            ink (cr, second);
            cr.move_to (0, h * 0.52);
            cr.curve_to (w * 0.3, h * 0.25, w * 0.5, h * 0.62, w, h * 0.36);
            cr.line_to (w, h);
            cr.line_to (0, h);
            cr.fill ();
            ink (cr, 0x141416);
            for (int i = 0; i < 9; i++) {
                double px = w * (0.10 + i * 0.10), k = m * (0.05 + 0.004 * i), py = h * (0.66 + 0.012 * i);
                cr.arc (px, py, k * 0.5, 0, 7);
                cr.fill ();
                cr.rectangle (px - k * 0.6, py + k * 0.6, k * 1.2, h);
                cr.fill ();
            }
            break;
        case 3:                                 // a lens
            for (int i = 0; i < 6; i++) {
                ink (cr, i == 5 ? 0xE8DFC8 : i % 2 == 0 ? 0x141416 : i == 1 ? first : second);
                cr.arc (w / 2.0, h * 0.46, m * (0.42 - i * 0.07), 0, 7);
                cr.fill ();
            }
            ink (cr, 0x141416);
            for (int i = 0; i < 3; i++) { cr.move_to (w / 2.0 - m * 0.04, h * 0.8); cr.line_to (w * (0.2 + i * 0.3), h); cr.line_to (w * (0.24 + i * 0.3), h); cr.line_to (w / 2.0 + m * 0.04, h * 0.8); cr.fill (); }
            break;
        default:                                // a shadow on the stairs
            ink (cr, first);
            for (int i = 0; i < 9; i++) { cr.rectangle (w * i / 9.0, h * (0.95 - i * 0.085), w, h * 0.04); cr.fill (); }
            ink (cr, 0x141416);
            cr.arc (w * 0.44, h * 0.24, m * 0.11, 0, 7);
            cr.fill ();
            cr.move_to (w * 0.36, h * 0.33);
            cr.line_to (w * 0.54, h * 0.33);
            cr.line_to (w * 0.66, h);
            cr.line_to (w * 0.20, h);
            cr.fill ();
            cr.set_line_width (m * 0.035);
            cr.move_to (w * 0.52, h * 0.38);
            cr.line_to (w * 0.80, h * 0.26);
            cr.stroke ();
            break;
        }
        var file = Path.build_filename (dir, "%d-%d.png".printf (n, w));
        s.write_to_png (file);
        return file;
    }
}

}
