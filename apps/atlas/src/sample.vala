// SPDX-License-Identifier: GPL-3.0-or-later
// An invented island in the South Atlantic, written as a Mapsforge file: the map Atlas opens before any map is
// downloaded, and the one its tests and screenshots use, so they need no network.
namespace Atlas.SampleMap {
    public const string FILE_NAME = "Example Island.map";
    public const double MIN_LAT = -30.56;
    public const double MIN_LON = -20.46;
    public const double MAX_LAT = -30.24;
    public const double MAX_LON = -19.94;
    public const double PORT_LAT = -30.452;
    public const double PORT_LON = -20.258;

    public string write (string folder) throws Error {
        DirUtils.create_with_parents (folder, 0755);
        var file = Path.build_filename (folder, FILE_NAME);
        MapWriter.write (file, features (), MIN_LAT, MIN_LON, MAX_LAT, MAX_LON, 12, 0, 21, { PORT_LAT, PORT_LON });
        return file;
    }

    /// The island's coast: an irregular oval around its middle, as a closed ring.
    public double[] coast () {
        const double C_LAT = -30.40;
        const double C_LON = -20.20;
        double[] ring = {};
        for (int i = 0; i < 96; i++) {
            double a = i * 2 * Math.PI / 96;
            double r = 1 + 0.13 * Math.sin (3 * a + 0.4) + 0.07 * Math.cos (5 * a) + 0.04 * Math.sin (11 * a + 1.3);
            ring += C_LAT + 0.105 * r * Math.sin (a);
            ring += C_LON + 0.175 * r * Math.cos (a);
        }
        ring += ring[0]; ring += ring[1];
        return ring;
    }

    private double[] blob (double lat, double lon, double d_lat, double d_lon, int seed, int n = 28) {
        double[] ring = {};
        for (int i = 0; i < n; i++) {
            double a = i * 2 * Math.PI / n;
            double r = 1 + 0.18 * Math.sin (2 * a + seed) + 0.1 * Math.cos (3 * a + seed * 0.7);
            ring += lat + d_lat * r * Math.sin (a);
            ring += lon + d_lon * r * Math.cos (a);
        }
        ring += ring[0]; ring += ring[1];
        return ring;
    }

    public GenericArray<Feature> features () {
        var f = new GenericArray<Feature> ();
        f.add (Feature.area (null, { MAX_LAT, MIN_LON, MAX_LAT, MAX_LON, MIN_LAT, MAX_LON, MIN_LAT, MIN_LON }).tag ("natural", "sea"));
        f.add (Feature.area (null, coast ()).tag ("natural", "nosea"));
        f.add (Feature.area (null, blob (-30.355, -20.135, 0.035, 0.07, 1)).tag ("natural", "wood"));
        f.add (Feature.area (null, blob (-30.335, -20.300, 0.025, 0.05, 4)).tag ("landuse", "forest"));
        f.add (Feature.area (null, blob (-30.430, -20.120, 0.022, 0.045, 2)).tag ("landuse", "farmland"));
        f.add (Feature.area (null, blob (-30.405, -20.330, 0.018, 0.035, 5)).tag ("landuse", "farmland"));
        f.add (Feature.area (null, blob (-30.449, -20.255, 0.012, 0.022, 3)).tag ("landuse", "residential"));
        f.add (Feature.area (null, blob (-30.441, -20.214, 0.006, 0.012, 6)).tag ("landuse", "industrial"));
        f.add (Feature.area (null, blob (-30.445, -20.268, 0.0028, 0.004, 7, 16)).tag ("leisure", "park"));
        f.add (Feature.area ("Lake Concord", blob (-30.385, -20.215, 0.010, 0.022, 8)).tag ("natural", "water"));
        f.add (Feature.area (null, blob (-30.497, -20.160, 0.004, 0.02, 9, 20)).tag ("natural", "beach"));

        f.add (Feature.line ("Concord River", { -30.394, -20.215, -30.405, -20.222, -30.418, -20.236, -30.431, -20.240,
            -30.444, -20.243, -30.458, -20.246, -30.470, -20.244 }).tag ("waterway", "river"));
        f.add (Feature.line (null, { -30.34, -20.20, -30.36, -20.205, -30.374, -20.214, -30.383, -20.215 }).tag ("waterway", "stream"));

        f.add (Feature.line ("Harvest Road", { -30.452, -20.258, -30.444, -20.230, -30.437, -20.190, -30.425, -20.150,
            -30.410, -20.115, -30.395, -20.090 }).tag ("highway", "primary").numbered ("1"));
        f.add (Feature.line ("Coast Road", { -30.452, -20.258, -30.440, -20.300, -30.420, -20.340, -30.395, -20.360,
            -30.360, -20.350, -30.330, -20.310 }).tag ("highway", "secondary").numbered ("12"));
        f.add (Feature.line ("Ironvale Road", { -30.437, -20.190, -30.410, -20.185, -30.385, -20.170, -30.360, -20.165,
            -30.335, -20.160 }).tag ("highway", "tertiary"));
        f.add (Feature.line (null, { -30.425, -20.150, -30.440, -20.135, -30.452, -20.120 }).tag ("highway", "unclassified"));
        f.add (Feature.line (null, { -30.360, -20.165, -30.345, -20.140, -30.333, -20.130 }).tag ("highway", "track"));
        f.add (Feature.line (null, { -30.383, -20.170, -30.372, -20.150, -30.362, -20.142 }).tag ("highway", "path"));

        f.add (Feature.line (null, { -30.441, -20.214, -30.430, -20.180, -30.418, -20.150, -30.404, -20.118,
            -30.398, -20.098 }).tag ("railway", "rail"));
        f.add (Feature.line (null, { -30.4535, -20.282, -30.4535, -20.230 }).tag ("highway", "service"));

        f.add (Feature.point (-30.452, -20.258, "Port Solidarity").tag ("place", "city"));
        f.add (Feature.point (-30.396, -20.092, "Harvest").tag ("place", "town"));
        f.add (Feature.point (-30.338, -20.160, "Ironvale").tag ("place", "village"));
        f.add (Feature.point (-30.335, -20.310, "Long Field").tag ("place", "hamlet"));
        f.add (Feature.point (-30.442, -20.267, "Old Harbour").tag ("place", "suburb"));
        f.add (Feature.point (-30.258, -20.400, "Gull Rock").tag ("place", "island"));
        var peak = Feature.point (-30.360, -20.215, "Mount Unity").tag ("natural", "peak");
        peak.has_elevation = true;
        peak.elevation = 812;
        f.add (peak);

        // useful places: most a point, the hospital its grounds
        f.add (Feature.area ("Port Solidarity Hospital", { -30.4478, -20.2496, -30.4478, -20.2474, -30.4494, -20.2474, -30.4494, -20.2496 }).tag ("amenity", "hospital"));
        f.add (Feature.point (-30.4420, -20.2145, "Port Solidarity Central").tag ("railway", "station"));
        f.add (Feature.point (-30.4482, -20.2598, "Dockers' Library").tag ("amenity", "library"));
        f.add (Feature.point (-30.4507, -20.2546, "People's Pharmacy").tag ("amenity", "pharmacy"));
        f.add (Feature.point (-30.4532, -20.2606, "Harbour Canteen").tag ("amenity", "restaurant"));
        f.add (Feature.point (-30.4508, -20.2646, "Co-operative Store").tag ("shop", "supermarket"));
        f.add (Feature.point (-30.4457, -20.2560, "Fire Station").tag ("amenity", "fire_station"));
        f.add (Feature.point (-30.4531, -20.2521, null).tag ("amenity", "drinking_water"));
        f.add (Feature.point (-30.4495, -20.2585, "May Day Street").tag ("highway", "bus_stop"));

        // the port's streets and buildings
        for (int i = 0; i < 5; i++) {
            double lat = -30.4445 - i * 0.0025;
            f.add (Feature.line (i == 2 ? "May Day Street" : null, { lat, -20.274, lat, -20.240 }).tag ("highway", "residential"));
        }
        for (int j = 0; j < 7; j++) {
            double lon = -20.272 + j * 0.005;
            f.add (Feature.line (j == 3 ? "Dockers' Avenue" : null, { -30.4440, lon, -30.4560, lon }).tag ("highway", "residential"));
        }
        for (int i = 0; i < 4; i++)
            for (int j = 0; j < 6; j++) {
                if (i == 1 && (j == 0 || j == 1)) continue;                 // the park
                double lat = -30.4452 - i * 0.0025, lon = -20.2712 + j * 0.005;
                for (int b = 0; b < 3; b++) {
                    double l0 = lon + 0.0004 + b * 0.0015, a0 = lat - 0.0003;
                    f.add (Feature.area (null, { a0, l0, a0, l0 + 0.0011, a0 - 0.0016, l0 + 0.0011, a0 - 0.0016, l0 }).tag ("building", "yes"));
                }
            }
        f.add (Feature.line (null, { MAX_LAT - 0.001, -20.0, MIN_LAT + 0.001, -20.0 }).tag ("boundary", "administrative").tag ("admin_level", "2"));
        return f;
    }
}
