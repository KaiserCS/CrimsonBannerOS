// SPDX-License-Identifier: GPL-3.0-or-later
// The useful places a map file marks (hospitals, stations, shops…): what each is called, the group it's shown and
// hidden with, its symbol, and the zoom it shows from.
namespace Atlas {

/// A kind of useful place.
public class UsefulKind : Object {
    public string tag;          // as the map file has it: "amenity=hospital"
    public string text;
    public string group;
    public string symbol;       // symbols.vala
    public int from;
    public int rank;            // lower first when there isn't room for all

    public UsefulKind (string tag, string text, string group, string symbol, int from, int rank) {
        this.tag = tag; this.text = text; this.group = group; this.symbol = symbol; this.from = from; this.rank = rank;
    }
}

/// A useful place on the map: where, in pixels at the tile's zoom.
public class Mark : Object {
    public UsefulKind kind;
    public string? name;
    public double world_x;
    public double world_y;

    public Mark (UsefulKind kind, string? name, double x, double y) {
        this.kind = kind; this.name = name; world_x = x; world_y = y;
    }
}

namespace Useful {
    /// The groups, id and name, in the order they're listed.
    public const string[] GROUPS = {
        "health", "Health", "transport", "Transport", "services", "Public services", "food", "Food and shops", "visit", "Sights and stays"
    };

    // tag, name, group, symbol, the zoom it shows from; the most important first
    private const string[] KINDS = {
        "amenity=hospital", "Hospital", "health", "cross", "13",
        "aeroway=aerodrome", "Airfield", "transport", "plane", "12",
        "railway=station", "Railway station", "transport", "train", "13",
        "railway=halt", "Railway halt", "transport", "train", "14",
        "amenity=bus_station", "Bus station", "transport", "bus", "14",
        "amenity=ferry_terminal", "Ferry terminal", "transport", "boat", "13",
        "amenity=clinic", "Clinic", "health", "cross", "15",
        "amenity=doctors", "Doctor", "health", "cross", "15",
        "amenity=pharmacy", "Pharmacy", "health", "cross", "15",
        "amenity=dentist", "Dentist", "health", "cross", "16",
        "amenity=police", "Police", "services", "shield", "15",
        "amenity=fire_station", "Fire station", "services", "flame", "15",
        "amenity=townhall", "Town hall", "services", "columns", "15",
        "amenity=university", "University", "services", "cap", "14",
        "amenity=college", "College", "services", "cap", "15",
        "amenity=library", "Library", "services", "book", "15",
        "amenity=school", "School", "services", "cap", "15",
        "amenity=post_office", "Post office", "services", "post", "15",
        "amenity=kindergarten", "Kindergarten", "services", "cap", "16",
        "tourism=museum", "Museum", "visit", "columns", "15",
        "shop=supermarket", "Supermarket", "food", "bag", "15",
        "shop=mall", "Shopping centre", "food", "bag", "15",
        "amenity=fuel", "Fuel", "transport", "pump", "15",
        "amenity=charging_station", "Charging station", "transport", "bolt", "16",
        "amenity=theatre", "Theatre", "visit", "star", "16",
        "amenity=cinema", "Cinema", "visit", "star", "16",
        "tourism=attraction", "Sight", "visit", "star", "15",
        "tourism=zoo", "Zoo", "visit", "star", "15",
        "historic=castle", "Castle", "visit", "star", "15",
        "historic=monument", "Monument", "visit", "star", "16",
        "tourism=viewpoint", "Viewpoint", "visit", "star", "15",
        "tourism=hotel", "Hotel", "visit", "bed", "16",
        "tourism=hostel", "Hostel", "visit", "bed", "16",
        "tourism=alpine_hut", "Mountain hut", "visit", "bed", "14",
        "tourism=camp_site", "Camp site", "visit", "tent", "15",
        "tourism=caravan_site", "Caravan site", "visit", "tent", "16",
        "railway=tram_stop", "Tram stop", "transport", "train", "16",
        "amenity=marketplace", "Market", "food", "bag", "16",
        "shop=bakery", "Bakery", "food", "bag", "16",
        "amenity=restaurant", "Restaurant", "food", "fork", "16",
        "amenity=cafe", "Café", "food", "cup", "16",
        "amenity=fast_food", "Fast food", "food", "fork", "16",
        "amenity=pub", "Pub", "food", "cup", "16",
        "amenity=bar", "Bar", "food", "cup", "17",
        "amenity=bank", "Bank", "food", "columns", "16",
        "shop=laundry", "Laundry", "food", "bag", "17",
        "shop=bicycle", "Bicycle shop", "food", "bag", "17",
        "shop=hairdresser", "Hairdresser", "food", "bag", "17",
        "amenity=drinking_water", "Drinking water", "services", "drop", "16",
        "amenity=toilets", "Toilets", "services", "wc", "17",
        "highway=bus_stop", "Bus stop", "transport", "bus", "17",
        "amenity=bicycle_rental", "Bicycle hire", "transport", "bus", "17",
        "amenity=parking", "Parking", "transport", "parking", "17"
    };

    private HashTable<string, UsefulKind>? kinds_;
    private Mutex kinds_lock;

    private unowned HashTable<string, UsefulKind> kinds () {
        kinds_lock.lock ();
        if (kinds_ == null) {
            var t = new HashTable<string, UsefulKind> (str_hash, str_equal);
            for (int i = 0; i < KINDS.length; i += 5)
                t.insert (KINDS[i], new UsefulKind (KINDS[i], KINDS[i + 1], KINDS[i + 2], KINDS[i + 3], int.parse (KINDS[i + 4]), i / 5));
            kinds_ = (owned) t;
        }
        kinds_lock.unlock ();
        return kinds_;
    }

    /// Whether a map file's tag is one a useful place has.
    public bool is_tag (string tag) { return kinds ().lookup (tag) != null; }

    private const string[] KEYS = { "amenity", "railway", "aeroway", "shop", "tourism", "historic", "highway" };

    /// What kind of useful place a map feature's tags make it (null: none).
    public UsefulKind? kind_of (HashTable<string, string> tags) {
        UsefulKind? best = null;
        foreach (unowned string key in KEYS) {
            unowned string? v = tags.lookup (key);
            if (v == null) continue;
            var k = kinds ().lookup (key + "=" + v);
            if (k != null && (best == null || k.rank < best.rank)) best = k;
        }
        return best;
    }

    /// The useful places among what a tile has: its points, and the areas drawn for a building or its grounds, each at
    /// its middle.
    public GenericArray<Found> among (TileData data) {
        var list = new GenericArray<Found> ();
        for (int i = 0; i < data.pois.length; i++) {
            var p = data.pois[i];
            var k = kind_of (p.tags);
            if (k != null) list.add (new Found (k, clean (p.name), p.lat, p.lon));
        }
        int points = list.length;
        for (int i = 0; i < data.ways.length; i++) {
            var w = data.ways[i];
            if (!w.closed) continue;
            var k = kind_of (w.tags);
            if (k == null) continue;
            double lat, lon;
            w.middle (out lat, out lon);
            var f = new Found (k, clean (w.name), lat, lon);
            // drawn as an area and marked with a point too: once
            bool twice = false;
            for (int j = 0; j < points && !twice; j++) twice = list[j].same_as (f);
            if (!twice) list.add (f);
        }
        return list;
    }

    internal string? clean (string? name) {
        if (name == null) return null;
        var s = name.strip ();
        return s.length > 0 ? s : null;
    }

    public class Found : Object {
        public UsefulKind kind;
        public string? name;
        public double lat;
        public double lon;
        public Found (UsefulKind kind, string? name, double lat, double lon) {
            this.kind = kind; this.name = name; this.lat = lat; this.lon = lon;
        }
        /// The same place met twice: the same kind and name, close together.
        public bool same_as (Found o) {
            return o.kind == kind && o.name == name && Mercator.metres (lat, lon, o.lat, o.lon) < (name != null ? 400 : 100);
        }
    }
}

}
