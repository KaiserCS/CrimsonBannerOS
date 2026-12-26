// SPDX-License-Identifier: GPL-3.0-or-later
// What Mozilla answers when it's asked whether there's a newer version of an extension: the same question Firefox asks, of the
// same address. Asking and fetching are in ext-shop.vala. No GTK here (test/ext-test.vala).
namespace Online.Ext {

/// A version of an extension that's newer than the one here.
public class Update : Object {
    public string version;
    public string file;             // where it's fetched from
    public string sha256;           // and what it has to be

    /// The newest in `json`, Mozilla's answer about `id`; null when it has nothing newer than `have`. One without a checksum,
    /// or that's anywhere but under `from`, is passed over.
    public static Update? read (string json, string id, string have, string from) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json);
        var whole = Manifest.as_object (p.get_root ());
        if (whole == null) throw new IOError.INVALID_DATA ("Mozilla's answer can't be read.");
        var all = whole.has_member ("addons") ? Manifest.as_object (whole.get_member ("addons")) : null;
        var one = all != null && all.has_member (id) ? Manifest.as_object (all.get_member (id)) : null;
        if (one == null) return null;           // it isn't listed there
        Update? best = null;
        var list = Manifest.objects (one, "updates");
        for (int i = 0; i < list.length; i++) {
            var version = Manifest.member_text (list[i], "version"), file = Manifest.member_text (list[i], "update_link"), sum = Manifest.member_text (list[i], "update_hash");
            if (version == null || file == null || sum == null || !file.has_prefix (from) || !Regex.match_simple ("^sha256:[0-9a-f]{64}$", sum)) continue;
            if (compare_versions (version, best != null ? best.version : have) <= 0) continue;
            best = new Update ();
            best.version = version;
            best.file = file;
            best.sha256 = sum.substring ("sha256:".length);
        }
        return best;
    }
}

/// Below 0 when `a` is older than `b`, 0 when they're the same and above 0 when it's newer, as Firefox counts: number by number, what's
/// missing is 0, and letters after a number come before the number alone (1.0b2 is older than 1.0).
public int compare_versions (string a, string b) {
    var one = a.split ("."), two = b.split (".");
    for (int i = 0; i < int.max (one.length, two.length); i++) {
        unowned string x = i < one.length ? one[i] : "", y = i < two.length ? two[i] : "";
        for (int turn = 0; turn < 2; turn++) {
            int64 n = number (ref x), m = number (ref y);
            if (n != m) return n < m ? -1 : 1;
            string s = letters (ref x), t = letters (ref y);
            if (s == t) continue;
            if (s == "" || t == "") return s == "" ? 1 : -1;
            return strcmp (s, t) < 0 ? -1 : 1;
        }
    }
    return 0;
}

private int64 number (ref unowned string s) {
    int n = 0;
    while (s[n].isdigit ()) n++;
    var part = s.substring (0, n);
    s = s.offset (n);
    return int64.parse (part);
}

private string letters (ref unowned string s) {
    int n = 0;
    while (s[n] != 0 && !s[n].isdigit ()) n++;
    var part = s.substring (0, n);
    s = s.offset (n);
    return part;
}

}
