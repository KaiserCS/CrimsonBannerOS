// SPDX-License-Identifier: GPL-3.0-or-later
// Distances measured on the map: points, and the shortest way over the earth's surface from each to the next.
namespace Atlas {

public class Measure : Object {
    private const double RADIUS = 6371008.8;       // the earth's mean radius, in metres

    /// lat, lon, lat, lon…
    private double[] pts = {};
    public int count { get { return pts.length / 2; } }
    public double lat (int i) { return pts[2 * i]; }
    public double lon (int i) { return pts[2 * i + 1]; }

    public void add (double lat, double lon) { pts += lat; pts += lon; }
    public void undo () { if (pts.length > 0) pts.resize (pts.length - 2); }
    public void clear () { pts = {}; }

    /// All of it, from the first point through each to the last.
    public double metres () {
        double all = 0;
        for (int i = 1; i < count; i++) all += between (lat (i - 1), lon (i - 1), lat (i), lon (i));
        return all;
    }

    /// Metres between two points along the great circle (the haversine formula).
    public static double between (double lat0, double lon0, double lat1, double lon1) {
        double k = Math.PI / 180, a = Math.sin ((lat1 - lat0) * k / 2), b = Math.sin ((lon1 - lon0) * k / 2);
        double h = a * a + Math.cos (lat0 * k) * Math.cos (lat1 * k) * b * b;
        return 2 * RADIUS * Math.asin (Math.sqrt (h.clamp (0, 1)));
    }

    /// The line between two points as the map draws it: on a long way the shortest line is a curve there.
    public static double[] line (double lat0, double lon0, double lat1, double lon1) {
        double angle = between (lat0, lon0, lat1, lon1) / RADIUS, k = Math.PI / 180;
        int n = (int) Math.ceil (angle / k * 2);       // a point every half degree, some 55 km
        if (n < 2 || Math.sin (angle) < 1e-6) return { lat0, lon0, lat1, lon1 };
        double[] line = { lat0, lon0 };
        for (int i = 1; i < n; i++) {
            double a = Math.sin (angle * (n - i) / n) / Math.sin (angle), b = Math.sin (angle * i / n) / Math.sin (angle);
            double x = a * Math.cos (lat0 * k) * Math.cos (lon0 * k) + b * Math.cos (lat1 * k) * Math.cos (lon1 * k);
            double y = a * Math.cos (lat0 * k) * Math.sin (lon0 * k) + b * Math.cos (lat1 * k) * Math.sin (lon1 * k);
            double z = a * Math.sin (lat0 * k) + b * Math.sin (lat1 * k);
            line += Math.atan2 (z, Math.hypot (x, y)) / k;
            line += Math.atan2 (y, x) / k;
        }
        line += lat1; line += lon1;
        return line;
    }

    public static string text (double metres) {
        if (metres < 999.5) return "%.0f m".printf (metres);
        if (metres < 9995) return "%.2f km".printf (metres / 1000);
        return metres < 99950 ? "%.1f km".printf (metres / 1000) : "%.0f km".printf (metres / 1000);
    }
}

}
