// SPDX-License-Identifier: GPL-3.0-or-later
// Atlas's model: Mapsforge files written and read back, tiles drawn, places found, and the download server's lists
// and resumed downloads through a stand-in server on this computer (no network in tests).
using Atlas;

string dir;
string self_path;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) { if (!ok) error ("%s", what); }

void near (double got, double want, double tol, string what) {
    if (Math.fabs (got - want) > tol) error ("%s: got %.9f, expected %.9f", what, got, want);
}

string sample () {
    try { return SampleMap.write (dir); } catch (Error e) { error (e.message); }
}

MapFile open_map (string f) {
    try { return new MapFile (f); } catch (Error e) { error ("%s: %s", f, e.message); }
}

TileData read_tile (MapFile m, int z, int x, int y) {
    try { return m.read (z, x, y); } catch (Error e) { error (e.message); }
}

bool rgb_is (uint8[] bgr, Rgb c) { return bgr[0] == c.b && bgr[1] == c.g && bgr[2] == c.r; }

uint8[] pixel (TileImage img, double lat, double lon) {
    int px = (int) (Mercator.lon_to_x (lon, img.zoom) - img.x * 256.0), py = (int) (Mercator.lat_to_y (lat, img.zoom) - img.y * 256.0);
    yes (px >= 0 && px < 256 && py >= 0 && py < 256, "the point is in the tile");
    return img.bgr (px, py);
}

Route route_of (MapFile m, Travel by, double lat0, double lon0, double lat1, double lon1) {
    try { return Router.find (m, by, lat0, lon0, lat1, lon1); } catch (Error e) { error ("no route: %s", e.message); }
}

string route_error (MapFile m, Travel by, double lat0, double lon0, double lat1, double lon1) {
    try { Router.find (m, by, lat0, lon0, lat1, lon1); return "a route"; }
    catch (RouteError.NO_START e) { return "no start"; }
    catch (RouteError.NO_END e) { return "no end"; }
    catch (RouteError.NO_WAY e) { return "no way"; }
    catch (Error e) { return e.message; }
}

string steps_of (Route r) {
    string[] s = {};
    for (int i = 0; i < r.steps.length; i++) s += r.steps[i].text;
    return string.joinv (" | ", s);
}

/// A map like Mapsforge's own: zooms 0 to 7 from one list, 8 to 21 from another that begins the same (so their tags are
/// numbered alike), made by joining two files of one interval each.
string two_intervals (string name, GenericArray<Feature> low, GenericArray<Feature> next, double min_lat, double min_lon, double max_lat, double max_lon) {
    var file = Path.build_filename (dir, name);
    uint8[] a, b;
    try {
        MapWriter.write (file, low, min_lat, min_lon, max_lat, max_lon, 5, 0, 7);
        FileUtils.get_data (file, out a);
        MapWriter.write (file, next, min_lat, min_lon, max_lat, max_lon, 10, 8, 21);
        FileUtils.get_data (file, out b);
        // after the magic and its size, a header ends with the number of intervals and one interval of 19 bytes
        int head_a = 24 + MapFile.big_int (a, 20), head_b = 24 + MapFile.big_int (b, 20);
        int sub_a = a.length - head_a, sub_b = b.length - head_b;
        var o = new MapWriter.Out ();
        o.append (b[0:20]);
        o.i32 (head_b - 24 + 19);
        o.append (b[24:head_b - 20]);
        o.u8 (2);
        o.u8 (5); o.u8 (0); o.u8 (7); o.i64 (head_b + 19); o.i64 (sub_a);
        o.u8 (10); o.u8 (8); o.u8 (21); o.i64 (head_b + 19 + sub_a); o.i64 (sub_b);
        o.append (a[head_a:a.length]);
        o.append (b[head_b:b.length]);
        FileUtils.set_data (file, o.data);
    } catch (Error e) { error (e.message); }
    return file;
}

/// A server on this computer answering in place of the Mapsforge servers; it notes what was asked.
class Stand : Object {
    public delegate void Answer (string path, Soup.ServerMessage msg);
    public Soup.Server server;
    public GenericArray<string> asked = new GenericArray<string> ();
    public GenericArray<string> agents = new GenericArray<string> ();
    public GenericArray<string> ranges = new GenericArray<string> ();
    private Answer answer;
    public string base_url;

    public Stand (owned Answer answer) {
        this.answer = (owned) answer;
        server = (Soup.Server) Object.new (typeof (Soup.Server));
        server.add_handler (null, (s, msg, path, query) => {
            asked.add (path);
            agents.add (msg.get_request_headers ().get_one ("User-Agent") ?? "");
            ranges.add (msg.get_request_headers ().get_one ("Range") ?? "");
            this.answer (path, msg);
        });
        try { server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY); }
        catch (Error e) { error ("the stand-in server: %s", e.message); }
        base_url = "http://127.0.0.1:%d".printf (server.get_uris ().data.get_port ());
    }

    public static void reply (Soup.ServerMessage msg, uint code, string type = "text/html", uint8[]? body = null) {
        msg.set_status (code, null);
        if (body != null) msg.set_response (type, Soup.MemoryUse.COPY, body);
    }
}

const string APACHE = """<html><head><title>Index of /pub/Mirrors/download.mapsforge.org/maps/v5/europe</title></head><body>
<h1>Index of /pub/Mirrors/download.mapsforge.org/maps/v5/europe</h1><table>
<tr><th><a href="?C=N;O=D">Name</a></th><th><a href="?C=M;O=A">Last modified</a></th><th><a href="?C=S;O=A">Size</a></th></tr>
<tr><td><a href="/pub/Mirrors/download.mapsforge.org/maps/v5/">Parent Directory</a></td><td>&nbsp;</td><td align="right">  - </td></tr>
<tr><td><a href="albania.map">albania.map</a></td><td align="right">2026-11-02 04:17  </td><td align="right"> 23M</td></tr>
<tr><td><a href="france/">france/</a></td><td align="right">2026-11-02 06:40  </td><td align="right">  - </td></tr>
<tr><td><a href="germany.map">germany.map</a></td><td align="right">2026-11-02 08:12  </td><td align="right">3.3G</td></tr>
<tr><td><a href="ireland-and-northern-ireland.map">ireland-and-northern-ireland.map</a></td><td align="right">2026-11-02 05:01  </td><td align="right">240M</td></tr>
<tr><td><a href="readme.txt">readme.txt</a></td><td align="right">2020-01-01 00:00  </td><td align="right">1.2K</td></tr>
</table></body></html>""";

const string NGINX = """<html><head><title>Index of /maps/v5/</title></head><body><h1>Index of /maps/v5/</h1><hr><pre><a href="../">../</a>
<a href="africa/">africa/</a>                                            02-Nov-2026 04:00                   -
<a href="world/">world/</a>                                             02-Nov-2026 04:00                   -
<a href="saint-helena.map">saint-helena.map</a>                         02-Nov-2026 04:00              354304
</pre><hr></body></html>""";

string names (GenericArray<Region> list) {
    var sb = new StringBuilder ();
    for (int i = 0; i < list.length; i++) { if (i > 0) sb.append (" | "); sb.append (list[i].name); }
    return sb.str;
}

async void list_test () throws Error {
    var stand = new Stand ((path, msg) => {
        if (path.has_prefix ("/esslingen/")) Stand.reply (msg, 503);
        else Stand.reply (msg, 200, "text/html", APACHE.data);
    });
    var mirror = new Mirror ({ stand.base_url + "/esslingen/maps/v5/", stand.base_url + "/mapsforge/maps/v5/" });
    var list = yield mirror.list ("europe/");
    yes (list.length == 4, "four maps and folders: " + names (list));
    yes (stand.asked.length == 2 && stand.asked[0].has_prefix ("/esslingen/") && stand.asked[1].has_prefix ("/mapsforge/"), "the mirror, then the project");
    yes (stand.asked[1].has_suffix ("/maps/v5/europe/"), stand.asked[1]);
    yes (stand.agents[0].contains ("CrimsonAtlas/1.0"), "it says who is asking");

    var down = new Stand ((path, msg) => Stand.reply (msg, 429));
    var busy = new Mirror ({ down.base_url + "/a/", down.base_url + "/b/" });
    try {
        yield busy.list ("");
        error ("a refusal was taken as a list");
    } catch (NetError e) { yes (e.message.contains ("(429)"), e.message); }
}

async void download_test () throws Error {
    uint8[] whole;
    FileUtils.get_data (sample (), out whole);
    var folder = Path.build_filename (dir, "maps");
    DirUtils.create_with_parents (folder, 0755);
    // a third came last time
    int third = whole.length / 3;
    FileUtils.set_data (Path.build_filename (folder, "Saint Helena.map.part"), whole[0:third]);
    var stand = new Stand ((path, msg) => {
        if (!path.has_suffix (".map")) { Stand.reply (msg, 200, "text/html", "<!DOCTYPE html><html>Busy</html>".data); return; }
        var range = msg.get_request_headers ().get_one ("Range");
        int from = 0;
        if (range != null && range.has_prefix ("bytes=")) from = int.parse (range.substring (6));
        if (from > 0) {
            msg.set_status (206, null);
            msg.get_response_headers ().set_content_range (from, whole.length - 1, whole.length);
            msg.set_response ("application/octet-stream", Soup.MemoryUse.COPY, whole[from:whole.length]);
        } else Stand.reply (msg, 200, "application/octet-stream", whole);
    });
    var mirror = new Mirror ({ stand.base_url + "/maps/v5/" });
    var store = new MapStore (folder);
    var region = new Region ("Saint Helena", "africa/saint-helena.map", false, whole.length);
    yes (store.partial (region) == third, "a third is here");
    yes (!store.has (region), "not yet on this computer");
    debug ("test: downloading");
    var got = yield mirror.download (region.path, folder);
    debug ("test: downloaded");
    eq (got, Path.build_filename (folder, "Saint Helena.map"), "the map's name");
    uint8[] back;
    FileUtils.get_data (got, out back);
    yes (back.length == whole.length && Memory.cmp (back, whole, whole.length) == 0, "the whole map, as sent");
    eq (stand.ranges[0], "bytes=%d-".printf (third), "carried on from where it stopped");
    yes (store.has (region), "on this computer");
    yes (store.partial (region) == -1, "no part left");
    var maps = store.maps ();
    eq ("%s|%s".printf (Path.get_basename (maps[0]), Path.get_basename (maps[1])), "Saint Helena.map|" + SampleMap.FILE_NAME, "the maps, the example last");

    debug ("test: the maps listed");
    // a web page in the map's place is refused and not kept
    var busy = new Stand ((path, msg) => Stand.reply (msg, 200, "text/html", "<!DOCTYPE html><html>Busy</html>".data));
    var bad = new Mirror ({ busy.base_url + "/maps/v5/" });
    try {
        yield bad.download ("europe/albania.map", folder);
        error ("a web page was taken as a map");
    } catch (NetError e) { yes (e is NetError.NOT_A_MAP, e.message); }
    yes (!FileUtils.test (Path.build_filename (folder, "Albania.map"), FileTest.EXISTS), "no map kept");
    yes (!FileUtils.test (Path.build_filename (folder, "Albania.map.part"), FileTest.EXISTS), "no part kept");
    store.remove_map (got);
    yes (!FileUtils.test (got, FileTest.EXISTS), "removed");
}

void wait_list_test () {
    var loop = new MainLoop ();
    list_test.begin ((o, r) => { try { list_test.end (r); } catch (Error e) { error ("%s", e.message); } loop.quit (); });
    loop.run ();
}

void wait_download_test () {
    var loop = new MainLoop ();
    download_test.begin ((o, r) => { try { download_test.end (r); } catch (Error e) { error ("%s", e.message); } loop.quit (); });
    loop.run ();
}

int main (string[] args) {
    Test.init (ref args);
    self_path = args[0];
    try { dir = DirUtils.make_tmp ("atlas-test-XXXXXX"); } catch (Error e) { error (e.message); }

    Test.add_func ("/numbers", () => {
        int64[] values = { 0, 63, 64, -64, 127, -1, 1234567, -98765432, 4000000000 };
        foreach (var v in values) {
            var o = new MapWriter.Out ();
            o.vbe_s (v);
            if (v >= 0) o.vbe_u (v);
            var r = new MapFile.Reader (o.data);
            try {
                yes (r.vbe_s () == v, "signed %lld".printf (v));
                if (v >= 0) yes (r.vbe_u () == v, "unsigned %lld".printf (v));
            } catch (Error e) { error (e.message); }
            yes (r.pos == r.length, "all read");
        }
        // 300 = 0b10_0101100: 0xAC 0x02; −5 in the signed form: 0x45
        var o = new MapWriter.Out ();
        o.vbe_u (300); o.vbe_s (-5); o.vbe_s (100);
        uint8[] want = { 0xAC, 0x02, 0x45, 0xE4, 0x00 };
        yes (o.length == 5 && Memory.cmp (o.data, want, 5) == 0, "as the specification says");
    });

    Test.add_func ("/island", () => {
        var m = open_map (sample ());
        yes (m.version == 5, "version 5");
        yes (m.min_lat == SampleMap.MIN_LAT && m.min_lon == SampleMap.MIN_LON && m.max_lat == SampleMap.MAX_LAT && m.max_lon == SampleMap.MAX_LON, "its bounds");
        yes (m.has_start && m.start_lat == SampleMap.PORT_LAT && m.start_lon == SampleMap.PORT_LON, "its start");
        eq (m.projection, "Mercator", "projection");
        yes (m.created_by.contains ("MapWriter"), "made by");
        try {
            var size = File.new_for_path (m.path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size ();
            yes (size == m.file_size, "file size");
        } catch (Error e) { error (e.message); }
        yes (m.intervals.length == 1, "one interval");
        var iv = m.intervals[0];
        yes (iv.base_zoom == 12 && iv.min == 0 && iv.max == 21, "its zooms");
        yes (MapFile.is_map_file (m.path), "a map");
        yes (!MapFile.is_map_file (self_path), "not a map");

        // the port's tile at zoom 12
        int x = Mercator.lon_to_tile_x (SampleMap.PORT_LON, 12), y = Mercator.lat_to_tile_y (SampleMap.PORT_LAT, 12);
        var t = read_tile (m, 12, x, y);
        Poi? city = null;
        for (int i = 0; i < t.pois.length; i++) if (t.pois[i].name == "Port Solidarity") city = t.pois[i];
        yes (city != null, "the city");
        eq (city.tags.lookup ("place"), "city", "a city");
        near (city.lat, SampleMap.PORT_LAT, 1e-6, "its latitude");
        near (city.lon, SampleMap.PORT_LON, 1e-6, "its longitude");
        Way? road = null;
        bool sea = false, building = false;
        for (int i = 0; i < t.ways.length; i++) {
            var w = t.ways[i];
            if (w.name == "Harvest Road") road = w;
            if (w.tag ("natural") == "sea" && w.closed) sea = true;
            if (w.tag ("building") == "yes") building = true;
        }
        yes (road != null && road.tag ("highway") == "primary" && !road.closed, "Harvest Road");
        yes (sea, "the sea, closed");
        yes (building, "buildings");
        yes (!t.water, "not all water");

        // the peak, with its height, is in another tile
        Poi? peak = null;
        for (int ty = iv.top; ty <= iv.bottom; ty++)
            for (int tx = iv.left; tx <= iv.right; tx++) {
                var d = read_tile (m, 12, tx, ty);
                for (int i = 0; i < d.pois.length; i++) if (d.pois[i].name == "Mount Unity") peak = d.pois[i];
            }
        yes (peak != null && peak.has_elevation && peak.elevation == 812, "Mount Unity, 812 m");
    });

    Test.add_func ("/layers", () => {
        var file = Path.build_filename (dir, "dd.map");
        double[] pts = { 10.0, 20.0, 10.001, 20.002, 10.0035, 20.0031, 10.0021, 20.0099 };
        var line = Feature.line ("Bridge", pts).tag ("highway", "primary").tag ("bridge", "yes");
        line.layer = 1;
        var under = Feature.line (null, { 10.002, 20.0, 10.002, 20.01 }).tag ("railway", "rail");
        under.layer = -1;
        int wx = Mercator.lon_to_tile_x (20.03, 12), wy = Mercator.lat_to_tile_y (10.0, 12);
        var water = new GenericSet<string> (str_hash, str_equal);
        water.add ("%d,%d".printf (wx, wy));
        var list = new GenericArray<Feature> ();
        list.add (line); list.add (under);
        try { MapWriter.write (file, list, 9.99, 19.99, 10.01, 20.04, 12, 0, 21, null, water, true); } catch (Error e) { error (e.message); }
        var m = open_map (file);
        var t = read_tile (m, 12, Mercator.lon_to_tile_x (20.0, 12), Mercator.lat_to_tile_y (10.0, 12));
        Way? bridge = null, rail = null;
        for (int i = 0; i < t.ways.length; i++) {
            if (t.ways[i].name == "Bridge") bridge = t.ways[i];
            if (t.ways[i].tag ("railway") != null) rail = t.ways[i];
        }
        yes (bridge != null && bridge.layer == 1, "the bridge, above");
        yes (rail != null && rail.layer == -1, "the railway, below");
        yes (bridge.rings.length == 1 && bridge.rings[0].count == 4, "four points");
        for (int i = 0; i < 4; i++) {
            near (bridge.rings[0].lat (i), pts[2 * i], 2e-6, "latitude %d".printf (i));
            near (bridge.rings[0].lon (i), pts[2 * i + 1], 2e-6, "longitude %d".printf (i));
        }
        yes (read_tile (m, 12, wx, wy).water, "the water tile");
    });

    Test.add_func ("/damaged", () => {
        var bad = Path.build_filename (dir, "bad.map");
        try {
            FileUtils.set_contents (bad, "<!DOCTYPE html><html>Busy</html>");
            new MapFile (bad);
            error ("a web page was read as a map");
        } catch (Error e) { yes (e.message.contains ("isn't a Mapsforge map"), e.message); }
        // a map cut short (a download stopped) reads as far as it goes, and then says so
        var cut = Path.build_filename (dir, "cut.map");
        uint8[] whole;
        try {
            FileUtils.get_data (sample (), out whole);
            FileUtils.set_data (cut, whole[0:whole.length / 2]);
        } catch (Error e) { error (e.message); }
        var m = open_map (cut);
        var iv = m.intervals[0];
        bool failed = false;
        for (int ty = iv.top; ty <= iv.bottom && !failed; ty++)
            for (int tx = iv.left; tx <= iv.right && !failed; tx++) {
                try { m.read (12, tx, ty); } catch (Error e) { failed = true; }
            }
        yes (failed, "a cut map says so");
    });

    Test.add_func ("/tiles", () => {
        var m = open_map (sample ());
        // zoom 10: the whole island in one or two tiles
        double sea_lat = -30.55, sea_lon = -20.44, land_lat = -30.40, land_lon = -20.20, out_lat = -30.60, out_lon = -20.50;
        var a = Renderer.render (m, 10, Mercator.lon_to_tile_x (sea_lon, 10), Mercator.lat_to_tile_y (sea_lat, 10), Palette.day);
        yes (a.size == 256, "256 pixels");
        yes (rgb_is (pixel (a, sea_lat, sea_lon), Palette.day.sea), "the sea");
        var b = Renderer.render (m, 10, Mercator.lon_to_tile_x (land_lon, 10), Mercator.lat_to_tile_y (land_lat, 10), Palette.day);
        yes (rgb_is (pixel (b, land_lat, land_lon), Palette.day.land), "the land");
        var c = Renderer.render (m, 10, Mercator.lon_to_tile_x (out_lon, 10), Mercator.lat_to_tile_y (out_lat, 10), Palette.night);
        yes (rgb_is (pixel (c, out_lat, out_lon), Palette.night.outside), "outside the map");

        // the port up close: its name, roads in their colours, and twice the pixels on a high-density screen
        int x = Mercator.lon_to_tile_x (SampleMap.PORT_LON, 13), y = Mercator.lat_to_tile_y (SampleMap.PORT_LAT, 13);
        var port = Renderer.render (m, 13, x, y, Palette.day, 2);
        yes (port.size == 512 && port.surface.get_width () == 512, "512 pixels");
        MapLabel? name = null;
        int names = 0;
        for (int i = 0; i < port.labels.length; i++) if (port.labels[i].text == "Port Solidarity") { name = port.labels[i]; names++; }
        yes (names == 1 && name.rank == 1 && name.kind == "city", "the city's name");
        bool primary = false, residential = false;
        for (int py = 0; py < 512 && !(primary && residential); py++)
            for (int px = 0; px < 512; px++) {
                var p = port.bgr (px, py);
                if (rgb_is (p, Palette.day.primary)) primary = true;
                if (rgb_is (p, Palette.day.residential)) residential = true;
            }
        yes (primary, "a primary road's colour");
        yes (residential, "a residential area's colour");

        // villages only from zoom 11, the peak with its height from 12
        var far = Renderer.render (m, 10, Mercator.lon_to_tile_x (-20.16, 10), Mercator.lat_to_tile_y (-30.338, 10), Palette.day);
        for (int i = 0; i < far.labels.length; i++) yes (far.labels[i].text != "Ironvale", "no village at zoom 10");
        var hill = Renderer.render (m, 12, Mercator.lon_to_tile_x (-20.215, 12), Mercator.lat_to_tile_y (-30.36, 12), Palette.day);
        bool peak = false;
        for (int i = 0; i < hill.labels.length; i++) if (hill.labels[i].text == "Mount Unity (812 m)" && hill.labels[i].kind == "peak") peak = true;
        yes (peak, "the peak, with its height");
    });

    Test.add_func ("/zoomed-out", () => {
        // as in Mapsforge's maps, the lowest interval has the motorway and the next one the lake, the wood and a pond
        var low = new GenericArray<Feature> (), next = new GenericArray<Feature> ();
        var road = Feature.line (null, { 41.0, -93.0, 41.0, -87.0 }).tag ("highway", "motorway");
        var slip = Feature.line (null, { 41.5, -93.0, 41.5, -87.0 }).tag ("highway", "motorway_link");
        low.add (road); low.add (slip); next.add (road); next.add (slip);
        next.add (Feature.area (null, { 42.0, -92.0, 44.0, -92.0, 44.0, -90.0, 42.0, -90.0 }).tag ("natural", "water"));
        next.add (Feature.area (null, { 42.0, -89.0, 44.0, -89.0, 44.0, -87.0, 42.0, -87.0 }).tag ("natural", "wood"));
        next.add (Feature.area (null, { 40.5, -90.001, 40.501, -90.001, 40.501, -90.0, 40.5, -90.0 }).tag ("natural", "water"));
        next.add (Feature.line (null, { 40.2, -93.0, 40.2, -87.0 }).tag ("highway", "primary"));
        var m = open_map (two_intervals ("region.map", low, next, 40.0, -94.0, 45.0, -86.0));
        yes (m.intervals.length == 2 && m.overview != null, "two intervals, and an overview");
        yes (m.overview.covers (7) && !m.overview.covers (8), "up to zoom 7");

        for (int z = 7; z >= 3; z--) {
            int x = Mercator.lon_to_tile_x (-91.0, z), y = Mercator.lat_to_tile_y (43.0, z);
            if (z == 7) {
                yes (!m.overview.ready (z, x, y), "not read yet");
                var quick = Renderer.render (m, z, x, y, Palette.day, 1, false);
                yes (rgb_is (pixel (quick, 43.0, -91.0), Palette.day.land), "the lake left for later");
            }
            var lake = Renderer.render (m, z, x, y, Palette.day);
            yes (m.overview.ready (z, x, y), "read");
            yes (rgb_is (pixel (lake, 43.0, -91.0), Palette.day.water), "the lake at zoom %d".printf (z));
            var wood = Renderer.render (m, z, Mercator.lon_to_tile_x (-88.0, z), y, Palette.day);
            yes (rgb_is (pixel (wood, 43.0, -88.0), Palette.day.forest), "the wood at zoom %d".printf (z));
            if (z < 4) continue;
            var motorway = Renderer.render (m, z, x, Mercator.lat_to_tile_y (41.0, z), Palette.day);
            yes (!rgb_is (pixel (motorway, 41.0, -91.0), Palette.day.land), "the motorway at zoom %d".printf (z));
        }
        // only what can be seen, and only water and woods, comes from the next interval
        TileData d;
        try { d = m.overview.read (6, Mercator.lon_to_tile_x (-90.0, 6), Mercator.lat_to_tile_y (40.5, 6)); } catch (Error e) { error (e.message); }
        for (int i = 0; i < d.ways.length; i++) {
            yes (d.ways[i].tag ("highway") != "primary", "no primary road");
            yes (d.ways[i].tag ("natural") != "water" || d.ways[i].extent > 0.01, "no pond");
        }
        // a map of one interval has everything there already
        yes (open_map (sample ()).overview == null, "the island has no overview");
    });

    Test.add_func ("/languages", () => {
        eq (MapFile.display ("Wien"), "Wien", "one name");
        eq (MapFile.display ("Wien\ren\bVienna"), "Wien", "the local one");
        eq (MapFile.display ("en\bVienna\rfr\bVienne"), "Vienna", "none local");
        eq (MapFile.display ("\ren\bVienna"), "Vienna", "an empty one");
    });

    Test.add_func ("/line-names", () => {
        // a street in three pieces, one drawn the other way: joined, and named once in its middle
        var parts = new GenericArray<Feature> ();
        parts.add (Feature.line ("Long Street", { 10.0, 20.000, 10.0, 20.004 }).tag ("highway", "residential"));
        parts.add (Feature.line ("Long Street", { 10.0, 20.008, 10.0, 20.004 }).tag ("highway", "residential"));
        parts.add (Feature.line ("Long Street", { 10.0, 20.008, 10.0, 20.012 }).tag ("highway", "residential"));
        // too short for its name, and one with a sharp corner in the middle of each stretch
        parts.add (Feature.line ("An Alley with a Long Name", { 10.004, 20.000, 10.004, 20.0004 }).tag ("highway", "residential"));
        double[] zigzag = {};
        for (int i = 0; i < 20; i++) { zigzag += 10.006 + (i % 2) * 0.0006; zigzag += 20.0 + i * 0.0006; }
        parts.add (Feature.line ("Switchback Road", zigzag).tag ("highway", "residential"));
        // runs west and down: its name still reads left to right
        parts.add (Feature.line ("Hill Street", { 9.999, 20.012, 9.990, 20.003 }).tag ("highway", "primary").numbered ("7;8"));
        var file = Path.build_filename (dir, "streets.map");
        try { MapWriter.write (file, parts, 9.98, 19.99, 10.02, 20.03, 14); } catch (Error e) { error (e.message); }
        var m = open_map (file);
        int streets = 0, hills = 0, numbers = 0;
        for (int y = Mercator.lat_to_tile_y (10.02, 16); y <= Mercator.lat_to_tile_y (9.98, 16); y++)
            for (int x = Mercator.lon_to_tile_x (19.99, 16); x <= Mercator.lon_to_tile_x (20.03, 16); x++) {
                var t = Renderer.render (m, 16, x, y, Palette.day);
                for (int i = 0; i < t.line_names.length; i++) {
                    var l = t.line_names[i];
                    yes (l.text != "An Alley with a Long Name", "no room for it");
                    yes (l.text != "Switchback Road", "too crooked");
                    if (l.text == "Long Street") {
                        streets++;
                        near (Mercator.x_to_lon (l.world_x, 16), 20.006, 1e-5, "its middle");
                        near (l.angle, 0, 1e-6, "level");
                    }
                    if (l.text == "Hill Street") { hills++; yes (l.angle < 0 && l.angle > -Math.PI / 2, "left to right, rising"); }
                    if (l.kind == "ref") { numbers++; eq (l.text, "7", "the first number"); yes (l.angle == 0, "level"); }
                }
            }
        yes (streets == 1, "Long Street once: %d".printf (streets));
        yes (hills >= 1 && numbers >= 1, "Hill Street and its number");
    });

    Test.add_func ("/useful-places", () => {
        var m = open_map (sample ());
        int hospitals = 0, stops = 0;
        for (int z = 15; z <= 17; z += 2)
            for (int y = Mercator.lat_to_tile_y (-30.440, z); y <= Mercator.lat_to_tile_y (-30.456, z); y++)
                for (int x = Mercator.lon_to_tile_x (-20.275, z); x <= Mercator.lon_to_tile_x (-20.240, z); x++) {
                    var t = Renderer.render (m, z, x, y, Palette.day);
                    for (int i = 0; i < t.marks.length; i++) {
                        if (t.marks[i].kind.tag == "highway=bus_stop") { yes (z == 17, "bus stops only up close"); stops++; }
                        if (t.marks[i].kind.tag != "amenity=hospital") continue;
                        hospitals++;
                        eq (t.marks[i].name, "Port Solidarity Hospital", "its name");
                        eq (t.marks[i].kind.group, "health", "its group");
                        near (Mercator.y_to_lat (t.marks[i].world_y, z), -30.4486, 1e-5, "in the middle of its grounds");
                    }
                }
        yes (hospitals == 2 && stops == 1, "each in one tile only: %d, %d".printf (hospitals, stops));

        Nearby n;
        try { n = new Nearby (m, SampleMap.PORT_LAT, SampleMap.PORT_LON); } catch (Error e) { error (e.message); }
        var found = n.search ("may day");
        yes (found.length == 2 && (found[0].kind == "street" || found[1].kind == "street"), "the street and its stop");
        found = n.search ("PHARMACY");
        yes (found.length == 1, "by its kind");
        eq (found[0].name, "People's Pharmacy", "the pharmacy");
        yes (found[0].kind_text.has_prefix ("Pharmacy · ") && found[0].kind_text.has_suffix (" m"), found[0].kind_text);
        eq (n.search ("drinking")[0].name, "Drinking water", "one with no name goes by its kind");
        yes (n.search ("atlantis").length == 0 && n.search ("p").length == 0, "nothing");
        yes (n.serves (m.path, -30.46, -20.26) && !n.serves (m.path, -30.2, -20.26) && !n.serves ("other.map", -30.46, -20.26), "while the view is near");
        eq (Nearby.distance (12), "50 m", "near"); eq (Nearby.distance (1234), "1.2 km", "km"); eq (Nearby.distance (14600), "15 km", "far");
    });

    Test.add_func ("/places", () => {
        var m = open_map (sample ());
        GenericArray<Place> list;
        try { list = Places.for_map (m); } catch (Error e) { error (e.message); }
        yes (FileUtils.test (Places.index_file (m.path), FileTest.EXISTS), "the index is kept");
        eq (list[0].name, "Port Solidarity", "the city first");
        bool peak = false;
        for (int i = 0; i < list.length; i++) if (list[i].name == "Mount Unity" && list[i].kind == "peak") peak = true;
        yes (peak, "the peak");
        yes (list.length == 7, "seven places: %d".printf (list.length));
        GenericArray<Place> again;
        try { again = Places.for_map (m); } catch (Error e) { error (e.message); }
        yes (again.length == 7, "read back from the index");
        for (int i = 0; i < 7; i++) yes (again[i].name == list[i].name && again[i].kind == list[i].kind && again[i].lat == list[i].lat, "the same, in order");

        eq (Places.search (list, "port")[0].name, "Port Solidarity", "port");
        eq (Places.search (list, "HARV")[0].name, "Harvest", "HARV");
        eq (Places.search (list, "field")[0].name, "Long Field", "the start of a word");
        yes (Places.search (list, "atlantis").length == 0, "nothing");
        yes (Places.search (list, "  ").length == 0, "nothing asked");
        eq (Places.fold ("Łódź"), "lodz", "Łódź");
        eq (Places.fold ("Zürich"), "zurich", "Zürich");
        eq (Places.fold ("São Tomé"), "sao tome", "São Tomé");
        var accented = new GenericArray<Place> ();
        accented.add (new Place ("Kraków", "city", 50, 19, "pl"));
        accented.add (new Place ("Krakowiec", "village", 50, 23, "pl"));
        eq (Places.search (accented, "krakow")[0].name, "Kraków", "Kraków");
    });

    Test.add_func ("/routes", () => {
        // the example island: from the port up the road that turns off to Ironvale, over many tiles
        var m = open_map (sample ());
        Route r = route_of (m, Travel.CAR, SampleMap.PORT_LAT, SampleMap.PORT_LON, -30.338, -20.160);
        yes (r.metres > 17000 && r.metres < 19000, "some 18 km: %.0f".printf (r.metres));
        eq (steps_of (r), "Head east along Harvest Road (1) | Turn left onto Ironvale Road | Arrive", "the way to Ironvale");
        near (r.pts[0], SampleMap.PORT_LAT, 1e-9, "it starts at the start");
        near (r.pts[r.pts.length - 1], -20.160, 1e-9, "and ends at the end");
        double length = 0;
        for (int i = 2; i < r.pts.length; i += 2) {
            double d = Mercator.metres (r.pts[i - 2], r.pts[i - 1], r.pts[i], r.pts[i + 1]);
            length += d;
            yes (d < 6000, "no jump between tiles");
        }
        yes (Math.fabs (length - r.metres) < 700, "the line is as long as it says");
        Route walk = route_of (m, Travel.FOOT, SampleMap.PORT_LAT, SampleMap.PORT_LON, -30.338, -20.160);
        yes (walk.seconds > r.seconds * 5, "walking takes longer");
        eq (Route.time_of (59 * 60 + 40), "1 h", "an hour");
        eq (Route.time_of (3 * 3600 + 125), "3 h 2 min", "hours and minutes");
        eq (Route.time_of (3), "1 min", "at least a minute");
        // no road at sea
        eq (route_error (m, Travel.CAR, SampleMap.PORT_LAT, SampleMap.PORT_LON, -30.27, -19.97), "no end", "at sea");
        eq (route_error (m, Travel.CAR, -30.27, -19.97, SampleMap.PORT_LAT, SampleMap.PORT_LON), "no start", "from the sea");
        var c = new Cancellable ();
        c.cancel ();
        try { Router.find (m, Travel.CAR, SampleMap.PORT_LAT, SampleMap.PORT_LON, -30.338, -20.160, c); error ("it wasn't cancelled"); }
        catch (Error e) { yes (e is IOError.CANCELLED, "cancelled: " + e.message); }
    });

    Test.add_func ("/route-rules", () => {
        // a square of streets: the south side is one way, eastward; the east side is closed to motor vehicles
        var f = new GenericArray<Feature> ();
        f.add (Feature.line ("South Street", { 10.000, 20.000, 10.000, 20.010 }).tag ("highway", "residential").tag ("oneway", "yes"));
        f.add (Feature.line ("East Street", { 10.000, 20.010, 10.010, 20.010 }).tag ("highway", "residential").tag ("motor_vehicle", "no"));
        f.add (Feature.line ("North Street", { 10.010, 20.010, 10.010, 20.000 }).tag ("highway", "residential"));
        f.add (Feature.line ("West Street", { 10.010, 20.000, 10.000, 20.000 }).tag ("highway", "residential"));
        f.add (Feature.line (null, { 10.010, 20.010, 10.010, 20.020 }).tag ("highway", "steps"));
        f.add (Feature.line ("Far Street", { 10.010, 20.020, 10.010, 20.030 }).tag ("highway", "residential"));
        // a bridge over North Street, which doesn't join it
        f.add (Feature.line ("High Road", { 10.008, 20.005, 10.012, 20.005 }).tag ("highway", "motorway").tag ("oneway", "no"));
        // an island, and its ferry
        f.add (Feature.line ("Harbour Ferry", { 10.000, 20.000, 10.000, 19.950 }).tag ("route", "ferry"));
        f.add (Feature.line ("Quay", { 10.000, 19.950, 10.005, 19.950 }).tag ("highway", "residential"));
        var file = Path.build_filename (dir, "rules.map");
        try { MapWriter.write (file, f, 9.98, 19.93, 10.03, 20.05, 14); } catch (Error e) { error (e.message); }
        var m = open_map (file);
        eq (steps_of (route_of (m, Travel.CAR, 10.000, 20.002, 10.000, 20.008)), "Head east along South Street | Arrive", "along the one way");
        eq (route_error (m, Travel.CAR, 10.000, 20.008, 10.000, 20.002), "no way", "a car can't turn back in it, nor go on");
        eq (steps_of (route_of (m, Travel.BICYCLE, 10.000, 20.008, 10.000, 20.002)),
            "Head east along South Street | Turn left onto East Street | Turn left onto North Street | Turn left onto West Street | Turn left onto South Street | Arrive", "a bicycle goes round");
        eq (steps_of (route_of (m, Travel.FOOT, 10.000, 20.008, 10.000, 20.002)), "Head west along South Street | Arrive", "walkers may go against it");
        eq (route_error (m, Travel.CAR, 10.010, 20.002, 10.010, 20.028), "no way", "no car on steps");
        eq (steps_of (route_of (m, Travel.FOOT, 10.010, 20.002, 10.010, 20.028)), "Head east along North Street | Take the steps | Carry on along Far Street | Arrive", "on foot, up the steps");
        var over = route_of (m, Travel.CAR, 10.005, 20.000, 10.004, 19.950);
        yes (over.ferry, "it takes the ferry");
        eq (steps_of (over), "Head south along West Street | Take the ferry: Harbour Ferry | Turn right onto Quay | Arrive", "to the island");
    });

    Test.add_func ("/measure", () => {
        near (Measure.between (0, 0, 0, 1), 111195.08, 0.1, "a degree along the equator");
        near (Measure.between (60, 0, 60, 180) , 60 * 111195.08, 10, "over the pole");
        near (Measure.between (51.4700, -0.4543, 40.6413, -73.7781), 5540000, 5000, "London to New York, by their airports");
        near (Measure.between (-17, 179.9, -17, -179.9), Measure.between (-17, 0, -17, 0.2), 0.01, "across the date line");
        var m = new Measure ();
        near (m.metres (), 0, 0, "nothing yet");
        m.add (0, 0); m.add (0, 1); m.add (1, 1);
        near (m.metres (), 2 * 111195.08, 0.2, "two parts");
        m.undo ();
        yes (m.count == 2, "one taken away");
        near (m.metres (), 111195.08, 0.1, "one part");
        m.undo (); m.undo (); m.undo ();
        yes (m.count == 0, "none left to take away");
        // a long line is the great circle's: north of a level one, and as long as measured
        var line = Measure.line (50, 0, 50, 90);
        yes (line[line.length / 4 * 2] > 58, "it curves north");
        double all = 0;
        for (int i = 2; i < line.length; i += 2) all += Measure.between (line[i - 2], line[i - 1], line[i], line[i + 1]);
        near (all, Measure.between (50, 0, 50, 90), 1, "as long as measured");
        yes (Measure.line (50, 0, 50.1, 0).length == 4, "a short one is straight");
        eq (Measure.text (0), "0 m", "0"); eq (Measure.text (999.7), "1.00 km", "a kilometre");
        eq (Measure.text (12340), "12.3 km", "12 km"); eq (Measure.text (537200), "537 km", "far");
    });

    Test.add_func ("/listing", () => {
        var eu = Mirror.parse_listing (APACHE, "europe/");
        eq (names (eu), "Albania | France | Germany | Ireland and Northern Ireland", "Europe");
        Region? de = null, fr = null;
        for (int i = 0; i < eu.length; i++) { if (eu[i].name == "Germany") de = eu[i]; if (eu[i].name == "France") fr = eu[i]; }
        yes (de.path == "europe/germany.map" && !de.is_folder && de.date == "2026-11-02", "Germany");
        yes (de.size == (int64) (3.3 * 1024 * 1024 * 1024), "3.3G");
        eq (de.size_text, "3.3 GB", "its size");
        yes (eu[0].size == 23L * 1024 * 1024, "23M");
        yes (fr.path == "europe/france/" && fr.is_folder && fr.size == -1, "France, a folder");

        var top = Mirror.parse_listing (NGINX, "");
        eq (names (top), "Africa | Saint Helena | World", "the world");
        yes (top[1].size == 354304, "bytes");
        eq (top[1].size_text, "346 KB", "in KB");

        eq (Mirror.pretty ("us"), "US", "us");
        eq (Mirror.pretty ("north-america"), "North America", "north-america");
        eq (Mirror.pretty ("bosnia-herzegovina"), "Bosnia Herzegovina", "bosnia-herzegovina");
    });

    Test.add_func ("/mirror-list", () => { wait_list_test (); });
    Test.add_func ("/download", () => { wait_download_test (); });

    Test.add_func ("/mercator", () => {
        double[] points = { 0, 0, 51.5, -0.12, -33.9, 151.2, 64.1, -21.9 };
        for (int i = 0; i < points.length; i += 2)
            for (int z = 0; z <= 18; z += 6) {
                near (Mercator.y_to_lat (Mercator.lat_to_y (points[i], z), z), points[i], 1e-9, "latitude");
                near (Mercator.x_to_lon (Mercator.lon_to_x (points[i + 1], z), z), points[i + 1], 1e-9, "longitude");
            }
        yes (Mercator.lon_to_tile_x (-180, 0) == 0 && Mercator.lat_to_tile_y (85, 0) == 0, "the first tile");
        yes (Mercator.lon_to_tile_x (0, 12) - 1 == 2047, "the middle");
        near (Mercator.metres_per_pixel (0, 0), 156543.03, 0.1, "metres a pixel");
    });

    var r = Test.run ();
    try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    return r;
}
