// SPDX-License-Identifier: GPL-3.0-or-later
// An article in a real WebKit: its title and contents, links and other names followed, a link to the web handed over
// rather than opened; and a page that tries to run a script and fetch from a server, which must hear nothing.
using Encyclopedia;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAILED", what); if (!ok) failed++; }

int main (string[] args) {
    if (!Gtk.init_check ()) {
        if (Environment.get_variable ("CRIMSON_GTK_REQUIRE_DISPLAY") == "1") { printerr ("no display\n"); return 1; }
        return 77;      // skipped
    }
    int asked = 0;
    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, (s, msg, path, query) => { asked++; printerr ("asked for %s\n", path); msg.set_status (200, null); });
    string file, dir;
    Book book;
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
        var at = "http://127.0.0.1:%d".printf (server.get_uris ().data.get_port ());
        var page = """<!DOCTYPE html><html><head><title>Test page</title><meta http-equiv="refresh" content="1;url=%s/refresh"><link rel="preconnect" href="%s"><link rel="stylesheet" href="%s/x.css"><link rel="stylesheet" href="../style.css">
            <style>@import url("%s/import.css"); body { background: url("%s/back.png"); }</style><script>document.title = "ran"; fetch ("%s/fetch")</script></head>
            <body onload="document.title = 'ran'"><h2 id="a" class="mark">First</h2><img src="%s/x.png"><img src="x" onerror="document.title = 'ran'"><iframe src="%s/frame"></iframe>
            <video src="%s/film" autoplay></video><object data="%s/object"></object><img src="../pictures/books.svg"></body></html>""".replace ("%s", at);
        dir = DirUtils.make_tmp ("encyclopedia-view-XXXXXX");
        file = Path.build_filename (dir, "example.zim");
        Example.write (file, page, false);
        book = new Book (file);
    } catch (Error e) { printerr ("%s\n", e.message); return 1; }

    ArticleView.style (true, "#E17C8C", "#C8102E", "#C8102E", false);
    var view = new ArticleView ();
    var win = new Gtk.Window ();
    win.set_default_size (800, 600);
    win.child = view;
    win.present ();
    var loop = new MainLoop ();
    int step = 0;
    string outside = "", trouble = "";
    bool sheet = false;
    view.web.resource_load_started.connect ((r, q) => { if (q.get_uri ().has_suffix ("books.svg?sheet")) sheet = true; });
    view.outside.connect ((u) => outside = u);
    view.trouble.connect ((t) => { trouble = t; printerr ("trouble: %s\n", t); });
    view.contents_read.connect ((list) => {
        step++;
        if (step == 1) {
            // asked for by another name
            check (view.title == "Encyclopedia" && view.address == "Encyclopedia", "an article by another name: " + view.title);
            check (list.length == 4 && list[0].text == "Printed encyclopedias" && list[2].level == 3, "its contents");
            view.show_article (book, "Test/Page");
        } else if (step == 2) {
            // time for the page to try what it can
            Timeout.add (2500, () => {
                check (view.web.title == "Test page", "no script ran: " + (view.web.title ?? ""));
                check (view.address == "Test/Page", "and it stayed where it was");
                check (sheet, "its own style sheet is used");
                check (asked == 0, "nothing was fetched from a server");
                view.web.load_uri (ArticleView.uri_of (book, "Loaf"));      // as a link to a redirect does
                return Source.REMOVE;
            });
        } else {
            check (view.address == "Bread", "a link to another name leads to the article");
            check (view.web.can_go_back (), "and back is there");
            check (trouble == "", "no trouble");
            view.show_article (book, "Nothing");
            check (trouble != "", "an article that isn't there says so");
            loop.quit ();
        }
    });
    view.show_article (book, "Encyclopaedia");
    Timeout.add_seconds (40, () => { check (false, "it took too long, at step %d".printf (step)); loop.quit (); return Source.REMOVE; });
    loop.run ();
    try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    return failed == 0 ? 0 : 1;
}
