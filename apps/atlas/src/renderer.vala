// SPDX-License-Identifier: GPL-3.0-or-later
// Draws a map tile from a Mapsforge file with cairo: land and sea, land cover, water, buildings, roads (casing, then
// fill, by importance), railways and boundaries, sized for the zoom. Thread-safe: each call draws its own surface.
namespace Atlas {

public struct Rgb {
    public uint8 r;
    public uint8 g;
    public uint8 b;
    public Rgb (uint32 hex) { r = (uint8) (hex >> 16); g = (uint8) (hex >> 8); b = (uint8) hex; }
}

/// A map's colours: Day, after OpenStreetMap's own, muted; Night, on the deck's graphite.
public class Palette : Object {
    public string name;
    public Rgb outside; public Rgb land; public Rgb sea; public Rgb water; public Rgb forest; public Rgb park; public Rgb grass;
    public Rgb farm; public Rgb residential; public Rgb industrial; public Rgb sand; public Rgb wetland; public Rgb ice;
    public Rgb building; public Rgb building_line; public Rgb motorway; public Rgb motorway_case; public Rgb trunk;
    public Rgb primary; public Rgb secondary; public Rgb tertiary; public Rgb minor; public Rgb casing; public Rgb path;
    public Rgb rail; public Rgb boundary; public Rgb runway;
    /// Names and their halo (with alpha), and water's names.
    public uint32 label_argb;
    public uint32 halo_argb;
    public uint32 water_label_argb;

    private static Palette? day_;
    private static Palette? night_;

    public static Palette day {
        get {
            if (day_ == null) {
                var p = new Palette ();
                p.name = "day";
                p.outside = Rgb (0xDDDDDF); p.land = Rgb (0xF2EFE9); p.sea = Rgb (0xAAD3DF); p.water = Rgb (0xAAD3DF);
                p.forest = Rgb (0xADD19E); p.park = Rgb (0xC8FACC); p.grass = Rgb (0xCDEBB0); p.farm = Rgb (0xEEF0D5);
                p.residential = Rgb (0xE0DFDF); p.industrial = Rgb (0xEBDBE8); p.sand = Rgb (0xF5E9C6); p.wetland = Rgb (0xD6E7D9);
                p.ice = Rgb (0xF6FBFF); p.building = Rgb (0xD9D0C9); p.building_line = Rgb (0xC4B6AB);
                p.motorway = Rgb (0xF0A95C); p.motorway_case = Rgb (0xB8702A); p.trunk = Rgb (0xF6C27E); p.primary = Rgb (0xFADDA6);
                p.secondary = Rgb (0xF7FABF); p.tertiary = Rgb (0xFFFFFF); p.minor = Rgb (0xFFFFFF); p.casing = Rgb (0xB8B4AE);
                p.path = Rgb (0xA88468); p.rail = Rgb (0x707074); p.boundary = Rgb (0x9E7CA8); p.runway = Rgb (0xBBBBCC);
                p.label_argb = (uint32) 0xFF1D1D1F; p.halo_argb = (uint32) 0xE6FFFFFF; p.water_label_argb = (uint32) 0xFF2E6A8C;
                day_ = p;
            }
            return day_;
        }
    }

    public static Palette night {
        get {
            if (night_ == null) {
                var p = new Palette ();
                p.name = "night";
                p.outside = Rgb (0x0B0B0D); p.land = Rgb (0x1C1C1F); p.sea = Rgb (0x0E2433); p.water = Rgb (0x122C3D);
                p.forest = Rgb (0x1C2B20); p.park = Rgb (0x1F3022); p.grass = Rgb (0x222E20); p.farm = Rgb (0x242620);
                p.residential = Rgb (0x26262A); p.industrial = Rgb (0x2A242A); p.sand = Rgb (0x332E24); p.wetland = Rgb (0x1E2A2A);
                p.ice = Rgb (0x30343A); p.building = Rgb (0x33333A); p.building_line = Rgb (0x404048);
                p.motorway = Rgb (0xB5803C); p.motorway_case = Rgb (0x4A3214); p.trunk = Rgb (0x94703F); p.primary = Rgb (0x7A6444);
                p.secondary = Rgb (0x625C4C); p.tertiary = Rgb (0x55555C); p.minor = Rgb (0x44444A); p.casing = Rgb (0x101012);
                p.path = Rgb (0x6E5A4C); p.rail = Rgb (0x606068); p.boundary = Rgb (0x8A6096); p.runway = Rgb (0x444450);
                p.label_argb = (uint32) 0xFFE6E6EA; p.halo_argb = (uint32) 0xD0101012; p.water_label_argb = (uint32) 0xFF7FB0D0;
                night_ = p;
            }
            return night_;
        }
    }

    public static Palette named (string? n) { return n == "day" ? day : night; }
}

/// A name to put on the map: where, how important, and from which zoom.
public class MapLabel : Object {
    public string text;
    public double world_x;
    public double world_y;
    public int rank;
    public string kind;
    public MapLabel (string text, double x, double y, int rank, string kind) {
        this.text = text; world_x = x; world_y = y; this.rank = rank; this.kind = kind;
    }
}

/// A drawn tile: its pixels (cairo's ARGB32: premultiplied, B G R A in memory here) and the names on it.
public class TileImage : Object {
    public int zoom;
    public int x;
    public int y;
    public int size;
    public Cairo.ImageSurface surface;
    public GenericArray<MapLabel> labels;
    public GenericArray<LineName> line_names = new GenericArray<LineName> ();
    public GenericArray<Mark> marks = new GenericArray<Mark> ();

    /// A pixel's blue, green and red (for the tests).
    public uint8[] bgr (int px, int py) {
        surface.flush ();
        unowned uint8[] d = surface.get_data ();
        int i = py * surface.get_stride () + px * 4;
        uint8[] px3 = { d[i], d[i + 1], d[i + 2] };
        return px3;
    }
}

namespace Renderer {
    private class Shape : Object {
        public int layer;
        public int order;
        public Way way;
        public bool fill;
        public Rgb colour;
        public double alpha = 1;
        public double width;
        public double[]? dash;
        public bool has_outline;
        public Rgb outline;
    }

    private struct Ctx {
        public int z;
        public double ox;
        public double oy;
        public double scale;
    }

    /// A tile; zoomed far out, detail false leaves out the water and woods that take longer to read (overview.vala).
    public TileImage render (MapFile map, int z, int x, int y, Palette th, double scale = 1, bool detail = true) {
        int size = (int) Math.round (Mercator.TILE_SIZE * scale);
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, size, size);
        var cr = new Cairo.Context (surface);
        set (cr, th.outside);
        cr.paint ();
        var labels = new GenericArray<MapLabel> ();
        var img = new TileImage ();
        img.zoom = z; img.x = x; img.y = y; img.size = size; img.surface = surface; img.labels = labels;
        Ctx c = { z, x * (double) Mercator.TILE_SIZE, y * (double) Mercator.TILE_SIZE, scale };

        // the part of the tile the map covers
        double ax, ay, bx, by;
        point (c, map.max_lat, map.min_lon, out ax, out ay);
        point (c, map.min_lat, map.max_lon, out bx, out by);
        if (bx < 0 || by < 0 || ax > size || ay > size) { surface.flush (); return img; }
        cr.save ();
        cr.rectangle (ax, ay, bx - ax, by - ay);
        cr.clip ();
        TileData data;
        var far = map.overview != null && map.overview.covers (z) ? map.overview : null;
        try { data = far != null ? far.read (z, x, y, detail) : map.read (z, x, y); }
        catch (Error e) { cr.restore (); surface.flush (); return img; }
        set (cr, data.water ? th.sea : th.land);
        cr.rectangle (ax, ay, bx - ax, by - ay);
        cr.fill ();

        var shapes = new GenericArray<Shape> ();
        for (int i = 0; i < data.ways.length; i++) classify (data.ways[i], c, th, shapes, labels);
        shapes.sort ((s, t) => {
            int ks = s.order < 50 ? -10 : s.layer, kt = t.order < 50 ? -10 : t.layer;
            return ks != kt ? ks - kt : s.order - t.order;
        });
        cr.set_line_join (Cairo.LineJoin.ROUND);
        for (int i = 0; i < shapes.length; i++) {
            var s = shapes[i];
            cr.new_path ();
            if (s.fill) {
                cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
                for (int k = 0; k < s.way.rings.length; k++) add_ring (cr, c, s.way.rings[k], true);
                set (cr, s.colour);
                if (s.has_outline) {
                    cr.fill_preserve ();
                    set (cr, s.outline);
                    cr.set_line_width (double.max (0.6, 0.8 * scale));
                    cr.set_dash (null, 0);
                    cr.stroke ();
                } else cr.fill ();
            } else {
                for (int k = 0; k < s.way.rings.length; k++) add_ring (cr, c, s.way.rings[k], false);
                set (cr, s.colour, s.alpha);
                cr.set_line_width (s.width);
                cr.set_line_cap (s.dash == null ? Cairo.LineCap.ROUND : Cairo.LineCap.BUTT);
                cr.set_dash (s.dash, 0);
                cr.stroke ();
            }
        }
        for (int i = 0; i < data.pois.length; i++) label_for (data.pois[i], z, labels);
        if (far == null && z >= 8) img.line_names = LineNames.along (data, z, x, y);
        if (z >= 12) marks_for (data, z, x, y, img.marks);
        cr.restore ();
        surface.flush ();
        return img;
    }

    /// The useful places in a tile that show at its zoom.
    private void marks_for (TileData data, int z, int x, int y, GenericArray<Mark> marks) {
        var found = Useful.among (data);
        for (int i = 0; i < found.length; i++) {
            var f = found[i];
            if (z < f.kind.from + (f.name == null && f.kind.symbol == "parking" ? 1 : 0)) continue;
            double px = Mercator.lon_to_x (f.lon, z), py = Mercator.lat_to_y (f.lat, z);
            if (Math.floor (px / Mercator.TILE_SIZE) != x || Math.floor (py / Mercator.TILE_SIZE) != y) continue;
            marks.add (new Mark (f.kind, f.name, px, py));
        }
    }

    private void set (Cairo.Context cr, Rgb c, double alpha = 1) {
        cr.set_source_rgba (c.r / 255.0, c.g / 255.0, c.b / 255.0, alpha);
    }

    private void point (Ctx c, double lat, double lon, out double px, out double py) {
        px = (Mercator.lon_to_x (lon, c.z) - c.ox) * c.scale;
        py = (Mercator.lat_to_y (lat, c.z) - c.oy) * c.scale;
    }

    private void add_ring (Cairo.Context cr, Ctx c, Ring ring, bool close) {
        if (ring.count == 0) return;
        double px, py;
        point (c, ring.lat (0), ring.lon (0), out px, out py);
        cr.move_to (px, py);
        for (int i = 1; i < ring.count; i++) {
            point (c, ring.lat (i), ring.lon (i), out px, out py);
            cr.line_to (px, py);
        }
        if (close) cr.close_path ();
    }

    /// Place names: cities from zoom 4, towns 8, villages 11, suburbs 12, hamlets 13; peaks 12, with height.
    private void label_for (Poi p, int z, GenericArray<MapLabel> labels) {
        if (p.name == null || p.name.strip ().length == 0) return;
        int rank, from;
        string kind;
        var place = p.tags.lookup ("place");
        var nat = p.tags.lookup ("natural");
        if (place != null) {
            switch (place) {
            case "country": rank = 0; from = 2; break;
            case "state": rank = 1; from = 5; break;
            case "city": rank = 1; from = 4; break;
            case "town": rank = 2; from = 8; break;
            case "island": rank = 3; from = 9; break;
            case "village": rank = 3; from = 11; break;
            case "suburb": rank = 4; from = 12; break;
            case "hamlet": case "locality": case "neighbourhood": case "quarter": rank = 5; from = 13; break;
            default: rank = 6; from = 14; break;
            }
            kind = place;
        } else if (nat == "peak" || nat == "volcano") { rank = 4; from = 12; kind = "peak"; }
        else return;
        if (z < from) return;
        var text = p.name;
        if (kind == "peak" && p.has_elevation) text = "%s (%d m)".printf (p.name, p.elevation);
        else if (kind == "peak" && p.tags.lookup ("ele") != null) text = "%s (%s m)".printf (p.name, p.tags.lookup ("ele"));
        labels.add (new MapLabel (text, Mercator.lon_to_x (p.lon, z), Mercator.lat_to_y (p.lat, z), rank, kind));
    }

    private Shape shape (Way w, int order, Rgb colour, bool fill = false, double width = 0, double[]? dash = null, double alpha = 1) {
        var s = new Shape ();
        s.layer = w.layer; s.order = order; s.way = w; s.fill = fill; s.colour = colour; s.width = width; s.dash = dash; s.alpha = alpha;
        return s;
    }

    private void classify (Way w, Ctx c, Palette th, GenericArray<Shape> shapes, GenericArray<MapLabel> labels) {
        int z = c.z;
        double scale = c.scale;
        bool area = w.closed && w.tag ("area") != "no";
        if (area) {
            bool has = false;
            Rgb fill = th.land;
            int order = 0;
            bool building = false;
            switch (w.tag ("natural") ?? "") {
            case "sea": fill = th.sea; order = 1; has = true; break;
            case "nosea": case "land": fill = th.land; order = 2; has = true; break;
            case "water": fill = th.water; order = 30; has = true; break;
            case "wood": fill = th.forest; order = 10; has = true; break;
            case "grassland": case "heath": case "scrub": fill = th.grass; order = 10; has = true; break;
            case "beach": case "sand": case "bare_rock": case "scree": fill = th.sand; order = 10; has = true; break;
            case "wetland": fill = th.wetland; order = 10; has = true; break;
            case "glacier": fill = th.ice; order = 10; has = true; break;
            default: break;
            }
            if (!has) {
                switch (w.tag ("landuse") ?? "") {
                case "forest": fill = th.forest; order = 10; has = true; break;
                case "grass": case "meadow": case "village_green": case "recreation_ground": fill = th.grass; order = 10; has = true; break;
                case "farmland": case "farmyard": case "orchard": case "vineyard": case "allotments": case "greenhouse_horticulture":
                    fill = th.farm; order = 9; has = true; break;
                case "residential": case "commercial": case "retail": fill = th.residential; order = 8; has = true; break;
                case "industrial": case "railway": case "construction": case "quarry": fill = th.industrial; order = 8; has = true; break;
                case "cemetery": fill = th.grass; order = 11; has = true; break;
                case "reservoir": case "basin": fill = th.water; order = 30; has = true; break;
                default: break;
                }
            }
            var leisure = w.tag ("leisure") ?? "";
            if (!has && (leisure == "park" || leisure == "garden" || leisure == "nature_reserve" || leisure == "pitch" || leisure == "golf_course" || leisure == "playground")) {
                fill = th.park; order = 11; has = true;
            }
            var waterway = w.tag ("waterway") ?? "";
            if (!has && (waterway == "riverbank" || waterway == "dock")) { fill = th.water; order = 30; has = true; }
            if (!has && w.tag ("water") != null) { fill = th.water; order = 30; has = true; }
            if (!has && w.tag ("building") != null && z >= 14) { fill = th.building; order = 40; has = true; building = true; }
            if (!has && w.tag ("aeroway") == "aerodrome") { fill = th.industrial; order = 8; has = true; }
            if (has) {
                var s = shape (w, order, fill, true);
                if (building && z >= 15) { s.has_outline = true; s.outline = th.building_line; }
                // zoomed far out, each area comes in many pieces: its own colour around them hides the seams
                if (z < 8) { s.has_outline = true; s.outline = fill; }
                shapes.add (s);
                if (order == 30 && w.name != null && w.name.strip ().length > 0 && z >= 12 && w.has_label)
                    labels.add (new MapLabel (w.name, Mercator.lon_to_x (w.label_lon, z), Mercator.lat_to_y (w.label_lat, z), 5, "water"));
                return;
            }
        }

        // lines: roads, water, railways, boundaries
        double k = Math.pow (2, z - 15) * scale;
        var tunnel = w.tag ("tunnel") == "yes" || w.tag ("tunnel") == "building_passage";
        var hw = w.tag ("highway");
        if (hw != null) {
            var kind = hw.replace ("_link", "");
            int from = 99, importance = 0;
            double width = 0;
            Rgb colour = th.minor;
            switch (kind) {
            case "motorway": from = 4; width = 12; colour = th.motorway; importance = 9; break;
            case "trunk": from = 5; width = 11; colour = th.trunk; importance = 8; break;
            case "primary": from = 8; width = 10; colour = th.primary; importance = 7; break;
            case "secondary": from = 9; width = 9; colour = th.secondary; importance = 6; break;
            case "tertiary": from = 10; width = 8; colour = th.tertiary; importance = 5; break;
            case "unclassified": case "residential": case "living_street": case "road": case "pedestrian":
                from = 12; width = 6; importance = 4; break;
            case "service": from = 14; width = 3.5; importance = 3; break;
            case "track": from = 14; width = 2; colour = th.path; importance = 2; break;
            case "footway": case "path": case "cycleway": case "bridleway": case "steps":
                from = 15; width = 1.4; colour = th.path; importance = 1; break;
            default: break;
            }
            // zoomed far out, the slip roads are only clutter and the lines are finer
            if (z < from || (z < 8 && kind != hw)) return;
            double w2 = double.max ((importance >= 5 && z > 5 ? 0.9 : 0.6) * scale, width * k);
            bool thin = importance <= 2;
            if (z >= 12 && !thin)
                shapes.add (shape (w, 50 + importance, kind == "motorway" ? th.motorway_case : th.casing, false,
                    w2 + double.max (1.2, 1.6 * scale), tunnel ? new double[] { 4 * scale, 3 * scale } : null));
            shapes.add (shape (w, 60 + importance, colour, false, w2, thin ? new double[] { 3 * scale, 2.5 * scale } : null, tunnel ? 150 / 255.0 : 1));
            return;
        }
        var ww = w.tag ("waterway") ?? "";
        if ((ww == "river" || ww == "canal") && z >= 6) { shapes.add (shape (w, 35, th.water, false, double.max ((z >= 8 ? 0.8 : 0.6) * scale, (ww == "river" ? 6 : 4) * k))); return; }
        if ((ww == "stream" || ww == "ditch" || ww == "drain") && z >= 13) { shapes.add (shape (w, 35, th.water, false, double.max (0.6 * scale, 2 * k))); return; }
        var rw = w.tag ("railway") ?? "";
        if ((rw == "rail" || rw == "light_rail" || rw == "narrow_gauge" || rw == "tram" || rw == "subway") && z >= 10 && !(rw == "subway" && tunnel)) {
            double rw_w = double.max (0.8 * scale, (rw == "tram" ? 2 : 3) * k);
            shapes.add (shape (w, 70, th.rail, false, rw_w));
            if (z >= 13) shapes.add (shape (w, 71, th.land, false, double.max (0.6, rw_w * 0.45), new double[] { 6 * scale, 6 * scale }));
            return;
        }
        if (w.tag ("aeroway") == "runway" && z >= 10) { shapes.add (shape (w, 45, th.runway, false, double.max (1.5 * scale, 40 * k))); return; }
        if (w.tag ("boundary") == "administrative") {
            var lvl = w.tag ("admin_level");
            if (lvl == "2") {
                var s = shape (w, 80, th.boundary, false, double.max (1.2, 1.6 * scale), new double[] { 7 * scale, 3 * scale });
                s.layer = 9;
                shapes.add (s);
            } else if (lvl == "4" && z >= 5) {
                var s = shape (w, 80, th.boundary, false, double.max (0.8, scale), new double[] { 4 * scale, 3 * scale }, 170 / 255.0);
                s.layer = 9;
                shapes.add (s);
            }
        }
    }
}

}
