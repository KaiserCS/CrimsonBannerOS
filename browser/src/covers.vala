// SPDX-License-Identifier: GPL-3.0-or-later
// What the home page's covers are made of. When a page has loaded, what it says of itself in its head (data/cover.js) is kept:
// its site's name, a line about it, its colour, and the small icon WebKit has fetched already. For a page that's bookmarked or
// pinned its picture and a bigger icon are fetched as well, without cookies. Only pages on the home page are kept, each
// in a file under the cache, nothing from a private window, and nothing at all when it's turned off.
//
// The pictures are strangers' files, so the browser itself never opens one: a page in a process of its own, with no part in the
// person's session, draws each again, small (`Painter`).
namespace Online {

/// Colours and pictures for one cover. Each may be null, and the cover does without.
public class Look : Object {
    public string? paper;
    public string? shape;
    public string? icon;            // data:
    public string? picture;         // data:
    public bool plate;              // the icon was made for a white ground
    public string? over;            // the small words over the name
    public string? under;           // and under it
    public string about = "";

    public static bool is_colour (string? s) { return s != null && Regex.match_simple ("^#[0-9a-f]{6}$", s); }
    /// A picture as `Painter` gives them, and nothing that could end an attribute.
    public static bool is_picture (string? s) {
        if (s == null) return false;
        int at = -1;
        foreach (unowned string kind in new string[] { "png", "jpeg" }) if (s.has_prefix ("data:image/" + kind + ";base64,")) at = kind.length + 19;
        if (at < 0 || s.length == at) return false;
        for (int i = at; i < s.length; i++) if (!s[i].isalnum () && s[i] != '+' && s[i] != '/' && s[i] != '=') return false;
        return true;
    }
}

/// Draws strangers' pictures again.
private class Painter : Object {
    private WebKit.WebView? view;
    private uint idle;

    /// `address` drawn to fill `width` × `height`, or all of it within that; null when it can't be.
    public async string? draw (string address, int width, int height, bool fill) {
        if (idle != 0) { Source.remove (idle); idle = 0; }
        if (view == null) {
            var s = new WebKit.Settings ();
            s.enable_media = false;
            view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", new WebKit.NetworkSession.ephemeral (), "settings", s);
        }
        var v = view;
        string? got = null;
        // the empty page has the picture's own address, so that it may read what it has drawn. Nothing of the site's is in it
        bool there = false;
        uint late = 0;
        SourceFunc go = draw.callback;
        ulong h = v.load_changed.connect ((ev) => { if (ev == WebKit.LoadEvent.FINISHED && !there) { there = true; Idle.add ((owned) go); } });
        late = Timeout.add_seconds (15, () => { late = 0; if (!there) { there = true; Idle.add ((owned) go); } return Source.REMOVE; });
        v.load_html ("<!doctype html><meta name=referrer content=no-referrer><meta http-equiv=Content-Security-Policy content=\"default-src 'none'; img-src http: https:\">", address);
        yield;
        v.disconnect (h);
        if (late != 0) Source.remove (late);
        try {
            var args = new VariantDict ();
            args.insert_value ("from", new Variant.string (address));
            args.insert_value ("w", new Variant.int32 (width));
            args.insert_value ("h", new Variant.int32 (height));
            args.insert_value ("fill", new Variant.string (fill ? "yes" : ""));
            var r = yield v.call_async_javascript_function (DRAW, -1, args.end (), null, null, null);
            var text = r.to_string ();
            if (text.length < 400000 && Look.is_picture (text)) got = text;
        } catch (Error e) { }           // it isn't there, isn't a picture, or belongs to another site
        idle = Timeout.add_seconds (30, () => { idle = 0; view = null; return Source.REMOVE; });
        return got;
    }

    private const string DRAW = """
        const i = new Image(); i.src = from;
        await Promise.race([i.decode(), new Promise((_, no) => setTimeout(() => no(new Error('slow')), 12000))]);
        const iw = i.naturalWidth || w, ih = i.naturalHeight || h;
        if (fill && (iw < 200 || ih < 100)) return '';
        const by = fill ? Math.max(w / iw, h / ih) : Math.min(w / iw, h / ih), c = document.createElement('canvas');
        c.width = w; c.height = h;
        const pen = c.getContext('2d');
        pen.imageSmoothingQuality = 'high';
        if (fill) { pen.fillStyle = '#fff'; pen.fillRect(0, 0, w, h); }
        pen.drawImage(i, (w - iw * by) / 2, fill ? (h - ih * by) / 3 : (h - ih * by) / 2, iw * by, ih * by);
        return fill ? c.toDataURL('image/jpeg', .82) : c.toDataURL('image/png');""";
}

public class Covers : Object {
    /// How long before a page's picture is fetched again.
    private const int64 FRESH = 30 * 24 * 3600;
    private unowned App app;
    private string dir;
    private Painter painter = new Painter ();
    private GenericArray<Json.Object> waiting = new GenericArray<Json.Object> ();
    private bool drawing;

    public Covers (App app, string cache) {
        this.app = app;
        dir = Path.build_filename (cache, "covers");
    }

    private string file (string url) { return Path.build_filename (dir, Checksum.compute_for_string (ChecksumType.SHA256, url) + ".json"); }
    private bool kept (string url) { return app.store.is_bookmarked (url) || app.store.is_pinned (url); }

    private Json.Object? read (string url) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (file (url));
            var o = p.get_root ();
            return o != null && o.get_node_type () == Json.NodeType.OBJECT ? o.dup_object () : null;
        } catch (Error e) { return null; }
    }

    private static string text (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }

    public Look? of (string url) {
        if (!app.store.settings ().cover_pictures) return null;
        var o = read (url);
        if (o == null) return null;
        var l = new Look ();
        if (Look.is_colour (text (o, "colour"))) l.paper = text (o, "colour");
        if (Look.is_picture (text (o, "drawnIcon"))) l.icon = text (o, "drawnIcon");
        else if (Look.is_picture (text (o, "favicon"))) l.icon = text (o, "favicon");
        if (Look.is_picture (text (o, "drawnPicture"))) l.picture = text (o, "drawnPicture");
        l.plate = true;
        if (text (o, "site") != "") l.over = text (o, "site");
        l.about = text (o, "about");
        return l;
    }

    /// A page has loaded, or was just bookmarked or pinned.
    public async void look (Tab t) {
        var url = t.view.uri;
        if (t.gone || t.reader || t.for_private || url == null || !(url.has_prefix ("http://") || url.has_prefix ("https://"))) return;
        unowned var s = app.store.settings ();
        if (!s.cover_pictures || !s.save_history && !kept (url)) return;
        Json.Object found;
        try {
            var script = (string) resources_lookup_data ("/org/redstaros/Online/cover.js", ResourceLookupFlags.NONE).get_data ();
            var said = yield t.view.evaluate_javascript (script, -1, "crimson-covers", null);
            if (said.to_string ().length > 16000) return;
            var p = new Json.Parser ();
            p.load_from_data (said.to_string ());
            found = p.get_root ().dup_object ();
        } catch (Error e) { return; }
        if (t.gone || t.view.uri != url) return;            // it has gone on to another
        var icon = t.view.get_favicon () as Gdk.Texture;
        if (icon != null) found.set_string_member ("favicon", "data:image/png;base64," + Base64.encode (icon.save_to_png_bytes ().get_data ()));
        var before = read (url);
        found.set_string_member ("url", url);
        if (before != null) {
            if (icon == null) found.set_string_member ("favicon", text (before, "favicon"));
            // what was drawn stays until the page has another, or a month has gone
            foreach (unowned string name in new string[] { "Icon", "Picture" })
                if (text (before, name.down ()) == text (found, name.down ())) found.set_string_member ("drawn" + name, text (before, "drawn" + name));
            found.set_int_member ("drawn", before.get_int_member_with_default ("drawn", 0));
        }
        bool same = before != null && text (before, "picture") == text (found, "picture") && text (before, "icon") == text (found, "icon");
        write (found);
        tidy (url);
        if (!kept (url) || same && new DateTime.now_utc ().to_unix () - found.get_int_member_with_default ("drawn", 0) < FRESH) return;
        waiting.add (found);
        if (!drawing) yield draw_all ();
    }

    private async void draw_all () {
        drawing = true;
        while (waiting.length > 0) {
            var o = waiting[0];
            waiting.remove_index (0);
            string picture = text (o, "picture"), icon = text (o, "icon"), url = text (o, "url");
            var a = picture != "" ? yield painter.draw (picture, 600, 400, true) : null;
            var b = icon != "" ? yield painter.draw (icon, 180, 180, false) : null;
            if (!app.store.settings ().cover_pictures || !kept (url)) continue;     // changed their mind meanwhile
            if (a != null) o.set_string_member ("drawnPicture", a);
            if (b != null) o.set_string_member ("drawnIcon", b);
            o.set_int_member ("drawn", new DateTime.now_utc ().to_unix ());
            write (o);
        }
        drawing = false;
        app.pins_changed ();
        app.happened ("covers");
    }

    private void write (Json.Object o) {
        DirUtils.create_with_parents (dir, 0700);
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        try { FileUtils.set_contents_full (file (text (o, "url")), Json.to_string (n, false), -1, FileSetContentsFlags.CONSISTENT, 0600); }
        catch (Error e) { printerr ("online: a cover can't be kept: %s\n", e.message); }
    }

    /// Lets go of the pages that aren't on the home page any more. `newest` was opened just now, and its visit may not be
    /// written yet.
    public void tidy (string? newest = null) {
        var stay = new GenericSet<string> (str_hash, str_equal);
        if (app.store.settings ().cover_pictures) {
            if (newest != null) stay.add (Path.get_basename (file (newest)));
            foreach (unowned Link l in app.store.bookmarks ()) stay.add (Path.get_basename (file (l.url)));
            foreach (unowned Link l in app.store.pins ()) stay.add (Path.get_basename (file (l.url)));
            foreach (unowned Link l in app.store.history (Pages.VISITED)) stay.add (Path.get_basename (file (l.url)));
        }
        try {
            var d = Dir.open (dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) if (!stay.contains (n)) FileUtils.unlink (Path.build_filename (dir, n));
        } catch (Error e) { }           // none yet
    }
}

}
