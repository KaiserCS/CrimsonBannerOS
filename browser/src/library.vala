// SPDX-License-Identifier: GPL-3.0-or-later
// Keeping a page in the Library (library-model.vala): the page as it is now is copied by data/keep.js, and its pictures, styles and
// fonts are put inside the copy from what WebKit has already loaded, so nothing is asked for again. A kept page opens from its file with
// no scripts and no network: its own policy, the first thing in it, forbids both.
namespace Online {

public class Library : Object {
    public LibraryShelf shelf { get; private set; }
    public Films films { get; private set; }
    private unowned App app;
    /// All that goes into one page. Past it, pictures are left out.
    private const int MOST = 80 * 1024 * 1024;
    private const string WORLD = "crimson-library";

    public Library (App app, string data) {
        this.app = app;
        shelf = new LibraryShelf (Path.build_filename (data, "redstaros", "online-library"));
    }

    /// Once the App has its library, and before the first page: a page's process sees nothing of the person's files, but it's the one
    /// that reads a video's. It may read those, and nothing else of the Library.
    public void open () {
        DirUtils.create_with_parents (shelf.videos, 0700);
        WebKit.WebContext.get_default ().add_path_to_sandbox (shelf.videos, true);
        films = new Films (app);
    }

    /// Takes a page out, with what's still coming for it.
    public void remove (Kept k) {
        films.forget (k.id);
        shelf.remove (k);
    }

    /// `asked`: by the person, who is then told if it can't be. A bookmark is a bookmark without a copy.
    public async void keep (Tab t, bool asked) {
        if (!t.can_keep || t.keeping) return;
        t.keeping = true;
        app.kept_changed ();
        string? why = null;
        bool stays = true;
        string[] videos = {};
        try { stays = yield copy (t, out videos); } catch (Error e) { why = e.message; }
        t.keeping = false;
        app.kept_changed ();
        if (why == null && stays && asked && videos.length > 0 && app.store.settings ().keep_videos) {
            var k = shelf.of (t.view.uri);
            if (k != null && !t.gone) films.begin (k, videos, t.view.network_session);
        }
        app.happened ("kept");
        if (why == null && stays && !t.gone) ((BrowserWindow) t.window).say ("Kept in the Library");
        if (t.gone || !asked || app.self_test) { if (why != null) printerr ("online: keeping a page: %s\n", why); return; }
        if (why != null) Crimson.tell.begin (t.window, "This page couldn't be kept", why);
        else if (!stays) Crimson.tell.begin (t.window, "This page wasn't kept", "It went on to another page before the copy was done.");
    }

    /// Pictures that load when they're scrolled to are asked for, and given a few seconds.
    public async void pictures_come (Tab t) throws Error { yield ask (t, "wait", "{}"); }

    private async bool copy (Tab t, out string[] videos) throws Error {
        videos = {};
        var url = t.view.uri;
        yield pictures_come (t);
        var sheets = new Json.Object ();
        Json.Object? got = null;
        for (int i = 0; i < 8; i++) {
            if (t.gone || t.view.uri != url) return false;
            var p = new Json.Parser ();
            p.load_from_data (yield ask (t, "copy", in_words (sheets)));
            var o = p.get_root ().dup_object ();
            if (!o.has_member ("need")) { got = o; break; }
            // the sheets those ask for in turn come next time round
            var need = o.get_array_member ("need");
            for (uint k = 0; k < need.get_length (); k++) {
                var at = need.get_string_element (k);
                var bytes = yield t.loaded (at);
                var text = bytes != null ? ((string) bytes).make_valid (bytes.length - 1) : null;
                if (text != null && i < 6) sheets.set_string_member (at, text); else sheets.set_null_member (at);
            }
        }
        if (got == null) throw new IOError.FAILED ("Its styles never came to an end.");
        var picture = yield seen (t);
        var site = t.view.get_favicon () as Gdk.Texture;
        string icon = "";
        if (site != null) icon = "data:image/png;base64," + Base64.encode (site.save_to_png_bytes ().get_data ());

        var urls = got.get_array_member ("urls");
        var inside = new string[urls.get_length ()];
        int64 all = 0;
        for (int i = 0; i < inside.length; i++) {
            if (t.gone || t.view.uri != url) return false;
            var bytes = yield t.loaded (urls.get_string_element (i));
            inside[i] = "data:,";
            if (bytes == null) continue;
            unowned uint8[] data = bytes;
            data.length--;              // the 0 at the end
            var kind = kind_of (data);
            all += data.length;
            if (kind != "" && all < MOST) inside[i] = "data:" + kind + ";base64," + Base64.encode (data);
        }
        if (picture == "") {                // it had loaded, but wasn't drawn yet. The copy is whole without it
            Timeout.add (700, copy.callback);
            yield;
            if (!t.gone && t.view.uri == url) picture = yield seen (t);
        }
        var html = got.get_string_member ("html");
        var title = got.get_string_member ("title");
        shelf.add (url, title != "" ? title : t.shown_title, got.get_string_member ("about"), filled (html, inside),
            got.get_string_member ("words"), picture, icon);
        string[] found = {};
        got.get_array_member ("films").foreach_element ((a, i, n) => { found += n.get_string (); });
        videos = found;
        return true;
    }

    private async string ask (Tab t, string step, string texts) throws Error {
        var script = (string) resources_lookup_data ("/org/redstaros/Online/keep.js", ResourceLookupFlags.NONE).get_data ();
        var args = new VariantDict ();
        args.insert_value ("step", new Variant.string (step));
        args.insert_value ("texts", new Variant.string (texts));
        return (yield t.view.call_async_javascript_function (script, -1, args.end (), WORLD, null, null)).to_string ();
    }

    private static string in_words (Json.Object o) {
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        return Json.to_string (n, false);
    }

    /// keep.js's crimson-copy:N: turned into what's at the Nth address.
    public static string filled (string html, string[] inside) {
        const string MARK = "crimson-copy:";
        var out = new StringBuilder.sized (html.length + 1024);
        int from = 0, at;
        while ((at = html.index_of (MARK, from)) >= 0) {
            out.append_len (html.offset (from), at - from);
            int end = at + MARK.length, n = 0, digits = 0;
            while (html[end].isdigit () && digits < 7) { n = n * 10 + (html[end] - '0'); end++; digits++; }
            if (digits > 0 && html[end] == ':' && n < inside.length) { out.append (inside[n]); from = end + 1; }
            else { out.append (MARK); from = at + MARK.length; }
        }
        out.append (html.offset (from));
        return out.str;
    }

    /// What a file is by how it begins: only pictures and fonts go into a page.
    public static string kind_of (uint8[] b) {
        if (b.length < 12) return "";
        if (b[0] == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G') return "image/png";
        if (b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) return "image/jpeg";
        if (b[0] == 'G' && b[1] == 'I' && b[2] == 'F' && b[3] == '8') return "image/gif";
        if (b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' && b[8] == 'W' && b[9] == 'E') return "image/webp";
        if (b[4] == 'f' && b[5] == 't' && b[6] == 'y' && b[7] == 'p') return b[8] == 'a' && b[9] == 'v' ? "image/avif" : b[8] == 'h' || b[8] == 'm' ? "image/heic" : "";
        if (b[0] == 0xff && b[1] == 0x0a || b[4] == 'J' && b[5] == 'X' && b[6] == 'L') return "image/jxl";
        if (b[0] == 'B' && b[1] == 'M') return "image/bmp";
        if (b[0] == 0 && b[1] == 0 && b[2] == 1 && b[3] == 0) return "image/x-icon";
        if (b[0] == 'w' && b[1] == 'O' && b[2] == 'F') return b[3] == '2' ? "font/woff2" : "font/woff";
        if (b[0] == 'O' && b[1] == 'T' && b[2] == 'T' && b[3] == 'O') return "font/otf";
        if (b[0] == 0 && b[1] == 1 && b[2] == 0 && b[3] == 0 || b[0] == 't' && b[1] == 'r' && b[2] == 'u' && b[3] == 'e') return "font/ttf";
        var start = new StringBuilder ();
        for (int i = 0; i < b.length && i < 1000; i++) if (b[i] != 0) start.append_c ((char) b[i]);
        return start.str.contains ("<svg") ? "image/svg+xml" : "";
    }

    /// The top of the page as it's shown now, small, for its cover; "" when there's nothing in it.
    private async string seen (Tab t) {
        const int W = 600, H = 400;
        try {
            var shot = yield t.view.get_snapshot (WebKit.SnapshotRegion.VISIBLE, WebKit.SnapshotOptions.NONE, null);
            var p = Gdk.pixbuf_get_from_texture (shot);
            if (p == null || p.width < 100 || p.height < 60) return "";
            int tall = int.min (p.height, p.width * H / W), wide = tall * W / H;
            var cut = new Gdk.Pixbuf.subpixbuf (p, int.max (0, (p.width - wide) / 2), 0, int.min (wide, p.width), tall).scale_simple (W, H, Gdk.InterpType.BILINEAR);
            // a page with no ground of its own is on white
            cut = cut.composite_color_simple (W, H, Gdk.InterpType.NEAREST, 255, 8, 0xffffff, 0xffffff);
            if (blank (cut)) return "";
            uint8[] jpeg;
            cut.save_to_buffer (out jpeg, "jpeg", "quality", "82");
            return "data:image/jpeg;base64," + Base64.encode (jpeg);
        } catch (Error e) { return ""; }
    }

    /// All of it the one colour.
    private static bool blank (Gdk.Pixbuf p) {
        unowned uint8[] all = p.get_pixels ();
        for (int y = 0; y < p.height; y += 3) for (int x = 0; x < p.width; x += 3) for (int c = 0; c < 3; c++)
            if (all[y * p.rowstride + x * p.n_channels + c] != all[c]) return false;
        return true;
    }
}

}
