// SPDX-License-Identifier: GPL-3.0-or-later
// Files that extensions save (`downloads`). They go in the Downloads folder and the browser's own list like any other, and the row
// says whose they are. An extension sees only its own, can't write over a file, and can't open one: the person does that.
namespace Online.Ext {

/// One file, from when it's asked for.
private class Saving : Object {
    public int number;
    public Extension ext;
    public string url = "";
    public string began = "";
    public string ended = "";
    public string was = "";             // how it stood when the extension was last told
    public bool was_paused;
    public string was_at = "";
    public DownloadRow? row;            // null before it's on the browser's list, and once it's off it
    public bool gone;

    public string state { get { return row == null ? (gone ? "interrupted" : "in_progress") : row.now == "stopped" ? "interrupted" : row.now == "done" ? "complete" : "in_progress"; } }
    public bool paused { get { return row != null && row.now == "stopped" && row.what.can_resume; } }

    public Json.Object told () {
        var o = new Json.Object ();
        o.set_int_member ("id", number);
        o.set_string_member ("url", url);
        o.set_string_member ("filename", row != null ? row.what.path : was_at);
        o.set_string_member ("mime", row != null ? row.what.kind : "");
        o.set_string_member ("state", state);
        o.set_boolean_member ("paused", paused);
        o.set_boolean_member ("canResume", row != null && row.now == "stopped" && row.what.can_restart);
        if (state == "interrupted") o.set_string_member ("error", row != null && row.failed ? "NETWORK_FAILED" : "USER_CANCELED");
        o.set_string_member ("startTime", began);
        if (ended != "") o.set_string_member ("endTime", ended);
        int64 all = row != null && row.what.total > 0 ? row.what.total : -1, have = row != null ? row.come : 0;
        if (state == "complete" && have > 0) all = have;
        o.set_int_member ("bytesReceived", have);
        o.set_int_member ("totalBytes", all);
        o.set_int_member ("fileSize", all);
        o.set_boolean_member ("exists", state == "complete" && FileUtils.test (row.what.path, FileTest.EXISTS));
        o.set_string_member ("danger", "safe");
        o.set_boolean_member ("incognito", false);
        o.set_string_member ("byExtensionId", ext.id);
        o.set_string_member ("byExtensionName", ext.name);
        return o;
    }
}

private class Saves : Object {
    private unowned App app;
    private unowned Runner runner;
    private GenericArray<Saving> all = new GenericArray<Saving> ();
    private int count;

    public Saves (App app, Runner runner) { this.app = app; this.runner = runner; }

    public async string? act (Extension x, string name, Args a) throws Error {
        switch (name) {
        case "downloads.start": {
            var url = a.text (0) ?? "";
            if (!url.has_prefix ("https://") && !url.has_prefix ("http://")) throw new IOError.INVALID_ARGUMENT ("Only files on the web can be downloaded");
            var wish = wanted (x, a.object (1));
            var s = begin_one (x, url);
            var dl = app.session.download_uri (url);
            wish.row_made.connect ((row) => follow (s, (DownloadRow) row));
            dl.set_data<Wish> ("wish", wish);
            return s.number.to_string ();
        }
        case "downloads.put": {
            var wish = wanted (x, a.object (1));
            var s = begin_one (x, Manifest.member_text (a.object (1), "url") ?? "");
            follow (s, yield app.downloads.save_bytes (wish, Base64.decode (a.text (0) ?? "")));
            return s.number.to_string ();
        }
        case "downloads.all": {
            var list = new Json.Array ();
            for (int i = 0; i < all.length; i++) if (all[i].ext == x) list.add_object_element (all[i].told ());
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (list);
            return Json.to_string (n, false);
        }
        case "downloads.show":              // (its folder and the file are the person's to open, from the list)
            var w = app.browsers.data;
            if (w != null) w.show_downloads (true);
            return null;
        }
        var it = find (x, a.number (0));
        if (it == null) throw new IOError.NOT_FOUND ("Invalid download id %d", a.number (0));
        switch (name) {
        case "downloads.pause":
        case "downloads.cancel":
            if (it.row != null && it.row.now == "going") it.row.pause ();
            return null;
        case "downloads.resume":
            if (it.row == null || !it.row.what.can_restart || it.row.now == "done") throw new IOError.FAILED ("It can't go on");
            it.row.carry_on ();
            return null;
        case "downloads.erase":             // off its own list. The person's keeps it
            all.remove (it);
            runner.tell (x, "downloads.erased", "[%d]".printf (it.number));
            return null;
        case "downloads.remove":
            if (it.state != "complete") throw new IOError.FAILED ("It isn't finished");
            FileUtils.unlink (it.row.what.path);
            return null;
        }
        throw new IOError.NOT_SUPPORTED ("Crimson Online doesn't offer %s", name);
    }

    /// It was taken off: what it began goes on, as the person's.
    public void forget (Extension x) { for (int i = all.length - 1; i >= 0; i--) if (all[i].ext == x) all.remove_index (i); }

    private Wish wanted (Extension x, Json.Object o) throws Error {
        var w = new Wish ();
        w.by = x.name;
        w.name = Wish.clean (Manifest.member_text (o, "filename"));
        w.ask = Manifest.flag (o, "saveAs") && !app.self_test;
        return w;
    }

    private Saving begin_one (Extension x, string url) {
        var s = new Saving ();
        s.number = ++count;
        s.ext = x;
        s.url = url;
        s.was = "in_progress";
        s.began = new DateTime.now_utc ().format ("%Y-%m-%dT%H:%M:%S.000Z");
        all.add (s);
        return s;
    }

    private Saving? find (Extension x, int number) {
        for (int i = 0; i < all.length; i++) if (all[i].number == number && all[i].ext == x) return all[i];
        return null;
    }

    private void follow (Saving s, DownloadRow row) {
        s.row = row;
        s.was_at = row.what.path;
        runner.tell (s.ext, "downloads.created", "[" + object_text (s.told ()) + "]");
        ulong moved = row.moved.connect (() => look (s));
        ulong unwanted = 0;
        unwanted = row.unwanted.connect ((r) => { r.disconnect (moved); r.disconnect (unwanted); s.was_at = r.what.path; s.row = null; s.gone = true; look (s); });
        look (s);
    }

    /// Tells it what's different, if anything.
    private void look (Saving s) {
        var o = new Json.Object ();
        if (s.state != s.was) { change (o, "state", text (s.was), text (s.state)); s.was = s.state; }
        if (s.paused != s.was_paused) { change (o, "paused", yes (s.was_paused), yes (s.paused)); s.was_paused = s.paused; }
        if (s.row != null && s.row.what.path != s.was_at) { change (o, "filename", text (s.was_at), text (s.row.what.path)); s.was_at = s.row.what.path; }
        if (o.get_size () == 0) return;
        s.ended = s.state == "in_progress" ? "" : new DateTime.now_utc ().format ("%Y-%m-%dT%H:%M:%S.000Z");
        if (o.has_member ("state") && s.state == "interrupted") change (o, "error", null, s.told ().dup_member ("error"));
        o.set_int_member ("id", s.number);
        runner.tell (s.ext, "downloads.changed", "[" + object_text (o) + "]");
    }

    private static Json.Node text (string s) { var n = new Json.Node (Json.NodeType.VALUE); n.set_string (s); return n; }
    private static Json.Node yes (bool b) { var n = new Json.Node (Json.NodeType.VALUE); n.set_boolean (b); return n; }
    private static void change (Json.Object o, string name, Json.Node? before, owned Json.Node now) {
        var c = new Json.Object ();
        if (before != null) c.set_member ("previous", before);
        c.set_member ("current", (owned) now);
        o.set_object_member (name, c);
    }
}

}
