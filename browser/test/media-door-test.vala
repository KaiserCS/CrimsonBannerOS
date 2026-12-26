// SPDX-License-Identifier: GPL-3.0-or-later
// Where the player gets a site's sound and video (src/media-door.vala): only with its secret, and only the piece that's asked for.
string got (string url, string? range, out uint status, string method = "GET") {
    var s = new Soup.Session ();
    s.proxy_resolver = null;
    var m = new Soup.Message (method, url);
    if (range != null) m.get_request_headers ().append ("Range", range);
    var loop = new MainLoop ();
    var words = "";
    s.send_and_read_async.begin (m, Priority.DEFAULT, null, (o, r) => {
        try { var b = s.send_and_read_async.end (r); if (b.get_size () > 0) words = ((string) b.get_data ()).substring (0, (long) b.get_size ()); } catch (Error e) { words = e.message; }
        loop.quit ();
    });
    loop.run ();
    status = m.get_status ();
    var h = m.get_response_headers ();
    return "%s|%s|%s".printf (words, h.get_one ("Content-Range") ?? "", h.get_one ("Content-Length") ?? "");
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/door", () => {
        var door = new MediaDoor.Door ();
        var asked = "";
        door.asked.connect ((site, path, by) => {
            asked += site + path + " ";
            if (path != "/media/a film.webm") { MediaDoor.Door.refuse (by); return; }
            // (later, as a large file whose checksum is looked through first)
            Timeout.add (20, () => { MediaDoor.Door.give (by, new Bytes ("0123456789".data), "video/webm"); return Source.REMOVE; });
        });
        var at = door.address ();
        assert (Regex.match_simple ("^http://127\\.0\\.0\\.1:\\d+/[0-9a-f]{32}/$", at) && door.address () == at && new MediaDoor.Door ().address () != at);
        uint n;
        var film = at + "abc/media/a%20film.webm";
        assert (got (film, null, out n) == "0123456789||10" && n == 200);
        assert (got (film, "bytes=0-", out n) == "0123456789|bytes 0-9/10|10" && n == 206);
        assert (got (film, "bytes=2-4", out n) == "234|bytes 2-4/10|3" && n == 206);
        assert (got (film, "bytes=7-99", out n) == "789|bytes 7-9/10|3" && n == 206);
        assert (got (film, "bytes=-2", out n) == "89|bytes 8-9/10|2" && n == 206);
        assert (got (film, "bytes=10-", out n).has_prefix ("|bytes */10|") && n == 416);
        assert (got (film, "bytes=1-2,4-5", out n) == "0123456789||10" && n == 200);
        assert (got (film, null, out n, "HEAD") == "||10" && n == 200);
        assert (asked.split ("abc/media/a film.webm ").length == 9);
        // without the secret nobody is asked, and nothing tells one wrong address from another
        asked = "";
        var bare = at.substring (0, at.length - 33);
        foreach (var wrong in new string[] { "", "abc/media/a%20film.webm", string.nfill (32, '0') + "/abc/media/a%20film.webm" }) assert (got (bare + wrong, null, out n) == "||0" && n == 404);
        assert (got (film, null, out n, "POST") == "||0" && n == 404 && asked == "");
        assert (got (at + "abc/else", null, out n) == "||0" && n == 404 && asked == "abc/else ");
    });
    return Test.run ();
}
