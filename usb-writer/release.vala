// SPDX-License-Identifier: GPL-3.0-or-later
namespace Writer {
// Only metadata comes from the API. Construct the download URLs from a
// restricted stable version and the repository's own image naming scheme.
public class Release : Object {
    public string name;
    public string base_url;
    public string[] files;
    public int64[] sizes;
    public int64 total;

    public Release (string metadata) throws Error {
        var parser = new Json.Parser ();
        parser.load_from_data (metadata);
        if (parser.get_root ().get_node_type () != Json.NodeType.OBJECT) throw new IOError.INVALID_DATA ("Invalid release metadata.");
        var root = parser.get_root ().get_object ();
        var tag = root.get_string_member_with_default ("tag_name", "");
        if (!Regex.match_simple ("^v[0-9]+[.][0-9]+[.][0-9]+$", tag) ||
            root.get_boolean_member_with_default ("draft", true) || root.get_boolean_member_with_default ("prerelease", true) ||
            !root.has_member ("assets") || root.get_member ("assets").get_node_type () != Json.NodeType.ARRAY)
            throw new IOError.INVALID_DATA ("No stable Crimson Banner release found.");
        name = "crimson-banner-" + tag.substring (1) + "-x86_64.iso";
        base_url = "https://github.com/KaiserCS/CrimsonBannerOS/releases/download/" + tag + "/";
        var assets = root.get_array_member ("assets");
        var lengths = new HashTable<string, int64?> (str_hash, str_equal);
        for (uint i = 0; i < assets.get_length (); i++) {
            if (assets.get_element (i).get_node_type () != Json.NodeType.OBJECT) continue;
            var asset = assets.get_object_element (i);
            var key = asset.get_string_member_with_default ("name", "");
            int64 size = asset.get_int_member_with_default ("size", 0);
            if (size > 0) lengths[key] = size;
        }
        if (!lengths.contains (name + ".sha256")) throw new IOError.INVALID_DATA ("No matching release checksum.");
        string[] parts = {};
        if (lengths.contains (name)) parts += name;
        else {
            for (int i = 1; i <= 99; i++) {
                string part = "%s.part%02d".printf (name, i);
                if (!lengths.contains (part)) break;
                parts += part;
            }
        }
        files = (owned) parts;
        sizes = new int64[files.length];
        int index = 0;
        if (files.length == 0) throw new IOError.INVALID_DATA ("The Linux installer isn't available.");
        foreach (var file in files) {
            int64 size = lengths[file];
            if (size > Image.MAX_SIZE - total) throw new IOError.INVALID_DATA ("The installer exceeds 16 GiB.");
            sizes[index++] = size;
            total += size;
        }
    }
}

private InputStream fetch (Soup.Session session, string url, Cancellable cancel) throws Error {
    var request = new Soup.Message ("GET", url);
    var stream = session.send (request, cancel);
    if (request.status_code != Soup.Status.OK || request.uri.get_scheme () != "https")
        throw new IOError.FAILED ("GitHub download failed (HTTP %u). Try a local ISO.", request.status_code);
    return stream;
}

public Image latest (Cancellable cancel, Report report) throws Error {
    var session = new Soup.Session ();
    session.user_agent = "Crimson-Banner-USB-Writer";
    session.timeout = 60;
    var data = fetch (session, "https://api.github.com/repos/KaiserCS/CrimsonBannerOS/releases/latest", cancel);
    var text = small_text (data, cancel, 2 * 1024 * 1024);
    var release = new Release (text);
    var side = fetch (session, release.base_url + release.name + ".sha256", cancel);
    var expected = digest_line (small_text (side, cancel), release.name);
    var image = new Image (release.name);
    for (int i = 0; i < release.files.length; i++) {
        var stream = fetch (session, release.base_url + release.files[i], cancel);
        image.append (stream, release.sizes[i], release.total, cancel, (phase, fraction) => {
            report ("Downloading and checking " + release.name, fraction);
        });
    }
    image.finish (expected);
    return image;
}
}
