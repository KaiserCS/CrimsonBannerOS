// SPDX-License-Identifier: GPL-3.0-or-later
// Where WebKit's player gets the sound and video of a signed site (sites.vala), and of one being made in Site Builder, which has a copy
// of this file. The player takes nothing from a scheme of ours, and a long film is too much to put in the page. So it's read a piece at a
// time over HTTP, from an address on this computer alone. The address has 32 figures nobody can guess, new each time the program runs:
// without them a page of the web, or somebody else on this computer, gets the same "not found" for everything. It opens only once a site
// with sound or video is shown (`address`).
namespace MediaDoor {

public class Door : Object {
    private Soup.Server? server;
    private string secret = "";
    private string at = "";

    /// One was asked for: its site and its path there, both as in the page's address. `give` or `refuse` answers, now or later.
    public signal void asked (string site, string path, Soup.ServerMessage by);

    /// What a page of a site puts before "site/path", and what its policy has to allow. "" when it couldn't be opened.
    public string address () {
        if (server != null) return at;
        try {
            uint8[] dice = new uint8[16];
            size_t got;
            File.new_for_path ("/dev/urandom").read ().read_all (dice, out got);
            if (got != dice.length) return "";
            secret = "";
            foreach (var d in dice) secret += "%02x".printf (d);
            var s = (Soup.Server) Object.new (typeof (Soup.Server));
            s.add_handler (null, (srv, msg, path) => handle (msg, path));
            s.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
            at = "http://127.0.0.1:%u/%s/".printf (s.get_uris ().nth_data (0).get_port (), secret);
            server = s;
        } catch (Error e) { printerr ("sound and video: %s\n", e.message); at = ""; }
        return at;
    }

    private void handle (Soup.ServerMessage by, string path) {
        // /secret/site/path
        var bits = path.split ("/", 4);
        if (by.get_method () != "GET" && by.get_method () != "HEAD" || bits.length != 4 || bits[1] != secret) { refuse (by); return; }
        by.pause ();
        asked (bits[2], "/" + bits[3], by);
    }

    public static void refuse (Soup.ServerMessage by) {
        by.set_status (404, null);
        by.unpause ();
    }

    /// The piece of it that was asked for, or all of it.
    public static void give (Soup.ServerMessage by, Bytes all, string type) {
        int64 size = all.get_size (), from = 0, to = size - 1;
        var h = by.get_response_headers ();
        h.replace ("Accept-Ranges", "bytes");
        h.replace ("Cache-Control", "no-store");
        h.replace ("X-Content-Type-Options", "nosniff");
        h.set_content_type (type, null);
        bool some = piece (by.get_request_headers ().get_one ("Range"), size, ref from, ref to);
        if (some && from > to) {
            h.replace ("Content-Range", "bytes */%lld".printf (size));
            by.set_status (416, null);
            by.unpause ();
            return;
        }
        if (some) h.replace ("Content-Range", "bytes %lld-%lld/%lld".printf (from, to, size));
        // (libsoup would cut several pieces out of a 200 by itself. Nobody needs that, and all of it is a right answer too)
        else by.get_request_headers ().remove ("Range");
        by.set_status (some ? 206 : 200, null);
        if (by.get_method () == "HEAD") h.set_content_length (to - from + 1);
        else by.get_response_body ().append_bytes (all.slice ((size_t) from, (size_t) (to + 1)));
        by.unpause ();
    }

    /// The one piece a Range header asks for. False when it asks for none, or in a way that may be passed over. From after to: there's no such piece.
    public static bool piece (string? range, int64 size, ref int64 from, ref int64 to) {
        MatchInfo m;
        if (range == null) return false;
        try { new Regex ("^bytes=(\\d{0,18})-(\\d{0,18})$").match (range, 0, out m); } catch (RegexError e) { return false; }
        if (!m.matches ()) return false;
        string a = m.fetch (1) ?? "", b = m.fetch (2) ?? "";
        if (a == "" && b == "") return false;
        if (a == "") {              // the last so many
            int64 last = int64.parse (b);
            from = last > 0 ? int64.max (0, size - last) : size;
            to = size - 1;
            return true;
        }
        if (b != "" && int64.parse (b) < int64.parse (a)) return false;
        from = int64.parse (a);
        to = b != "" ? int64.min (int64.parse (b), size - 1) : size - 1;
        return true;
    }
}

}
