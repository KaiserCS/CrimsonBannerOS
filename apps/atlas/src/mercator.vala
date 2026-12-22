// SPDX-License-Identifier: GPL-3.0-or-later
// Web Mercator, as OpenStreetMap's tiles and Mapsforge's files use it: degrees to tiles and pixels.
namespace Atlas.Mercator {
    public const int TILE_SIZE = 256;
    public const double MAX_LATITUDE = 85.05112877980659;

    public double map_size (double zoom) { return TILE_SIZE * Math.pow (2, zoom); }

    public double lon_to_x (double lon, double zoom) { return (lon + 180) / 360 * map_size (zoom); }

    public double lat_to_y (double lat, double zoom) {
        var l = lat.clamp (-MAX_LATITUDE, MAX_LATITUDE);
        var r = l * Math.PI / 180;
        return (1 - Math.log (Math.tan (r) + 1 / Math.cos (r)) / Math.PI) / 2 * map_size (zoom);
    }

    public double x_to_lon (double x, double zoom) { return x / map_size (zoom) * 360 - 180; }

    public double y_to_lat (double y, double zoom) {
        var n = Math.PI * (1 - 2 * y / map_size (zoom));
        return Math.atan (Math.sinh (n)) * 180 / Math.PI;
    }

    public int lon_to_tile_x (double lon, int zoom) { return ((int) Math.floor (lon_to_x (lon, zoom) / TILE_SIZE)).clamp (0, (1 << zoom) - 1); }
    public int lat_to_tile_y (double lat, int zoom) { return ((int) Math.floor (lat_to_y (lat, zoom) / TILE_SIZE)).clamp (0, (1 << zoom) - 1); }
    public double tile_x_to_lon (int64 x, int zoom) { return x_to_lon (x * (double) TILE_SIZE, zoom); }
    public double tile_y_to_lat (int64 y, int zoom) { return y_to_lat (y * (double) TILE_SIZE, zoom); }

    /// Metres between two points, near enough for a map's search (as if the ground between them were flat).
    public double metres (double lat0, double lon0, double lat1, double lon1) {
        double k = Math.cos ((lat0 + lat1) / 2 * Math.PI / 180);
        return Math.hypot (lat1 - lat0, (lon1 - lon0) * k) * Math.PI / 180 * 6371000;
    }

    /// Metres a pixel covers at a latitude and zoom.
    public double metres_per_pixel (double lat, double zoom) {
        return Math.cos (lat * Math.PI / 180) * 2 * Math.PI * 6378137 / map_size (zoom);
    }
}
