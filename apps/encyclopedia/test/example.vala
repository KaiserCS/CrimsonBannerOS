// SPDX-License-Identifier: GPL-3.0-or-later
// A small encyclopedia for the tests and the pictures CI draws: eight short articles of our own, written into a real
// ZIM file with its own small writer, so no test needs the network or anybody else's file.
namespace Encyclopedia {

/// Writes ZIM files of the newer layout (version 6.1: every page and picture in the part 'C').
public class ZimWriter : Object {
    private class Piece {
        public char space; public string path; public string title; public string mime = "";
        public uint8[] data; public bool packed; public string to = "";
        public uint32 cluster; public uint32 blob;
    }
    private GenericArray<Piece> pieces = new GenericArray<Piece> ();
    public string main = "";

    public void add (char space, string path, string title, string mime, uint8[] data, bool packed = true) {
        pieces.add (new Piece () { space = space, path = path, title = title, mime = mime, data = data, packed = packed });
    }
    public void redirect (string path, string title, string to) {
        pieces.add (new Piece () { space = 'C', path = path, title = title, to = to });
    }

    private static void p16 (ByteArray b, uint v) { b.append ({ (uint8) v, (uint8) (v >> 8) }); }
    private static void p32 (ByteArray b, uint32 v) { p16 (b, v & 0xffff); p16 (b, v >> 16); }
    private static void p64 (ByteArray b, uint64 v) { p32 (b, (uint32) v); p32 (b, (uint32) (v >> 32)); }
    private static void put (ByteArray b, string s) { b.append (s.data); b.append ({ 0 }); }

    private uint32 number_of (char space, string path) {
        for (int i = 0; i < pieces.length; i++) if (pieces[i].space == space && pieces[i].path == path) return i;
        error ("no entry %c/%s", space, path);
    }

    private static uint8[] cluster (GenericArray<Piece> list, bool packed) {
        var body = new ByteArray ();
        uint32 at = (list.length + 1) * 4;
        for (int i = 0; i < list.length; i++) { p32 (body, at); at += list[i].data.length; }
        p32 (body, at);
        for (int i = 0; i < list.length; i++) body.append (list[i].data);
        var o = new ByteArray ();
        if (!packed) { o.append ({ 1 }); o.append (body.data); return o.steal (); }
        o.append ({ 5 });
        var room = new uint8[Zstd.bound (body.len)];
        var n = Zstd.compress (room, room.length, body.data, body.len, 9);
        o.append (room[0 : n]);
        return o.steal ();
    }

    public void write (string file) throws Error {
        pieces.sort ((a, b) => a.space != b.space ? (int) a.space - (int) b.space : strcmp (a.path, b.path));
        // the list of articles, by title, names entries by number, so it's made once they're in order; it goes last but one
        add ('X', "listing/titleOrdered/v1", "", "application/octet-stream+zimlisting", {}, false);
        pieces.sort ((a, b) => a.space != b.space ? (int) a.space - (int) b.space : strcmp (a.path, b.path));
        var pages = new GenericArray<Piece> ();
        for (int i = 0; i < pieces.length; i++) if (pieces[i].space == 'C' && (pieces[i].to != "" || pieces[i].mime == "text/html")) pages.add (pieces[i]);
        pages.sort ((a, b) => strcmp (a.title, b.title));
        var listing = new ByteArray ();
        for (int i = 0; i < pages.length; i++) p32 (listing, number_of ('C', pages[i].path));
        pieces[(int) number_of ('X', "listing/titleOrdered/v1")].data = listing.steal ();

        var mimes = new GenericArray<string> ();
        var packed = new GenericArray<Piece> ();
        var plain = new GenericArray<Piece> ();
        for (int i = 0; i < pieces.length; i++) {
            var p = pieces[i];
            if (p.to != "") continue;
            if (!mimes.find_with_equal_func (p.mime, str_equal)) mimes.add (p.mime);
            var into = p.packed ? packed : plain;
            p.cluster = p.packed ? 0 : 1;
            p.blob = into.length;
            into.add (p);
        }
        var kinds = new ByteArray ();
        for (int i = 0; i < mimes.length; i++) put (kinds, mimes[i]);
        kinds.append ({ 0 });
        var entries = new ByteArray ();
        uint64[] at = {};
        for (int i = 0; i < pieces.length; i++) {
            var p = pieces[i];
            at += 80 + kinds.len + entries.len;
            uint kind = 0;
            if (p.to == "") mimes.find_with_equal_func (p.mime, str_equal, out kind);
            p16 (entries, p.to != "" ? 0xffff : kind);
            entries.append ({ 0, (uint8) p.space });
            p32 (entries, 0);
            if (p.to != "") p32 (entries, number_of ('C', p.to)); else { p32 (entries, p.cluster); p32 (entries, p.blob); }
            put (entries, p.path);
            put (entries, p.title == p.path ? "" : p.title);
        }
        uint8[] a = cluster (packed, true), b = cluster (plain, false);
        uint64 paths = 80 + kinds.len + entries.len, clusters = paths + 8 * pieces.length, body = clusters + 16;
        var o = new ByteArray ();
        p32 (o, 72173914); p16 (o, 6); p16 (o, 1);
        for (int i = 0; i < 16; i++) o.append ({ (uint8) (i * 7 + 1) });
        p32 (o, pieces.length); p32 (o, 2);
        p64 (o, paths); p64 (o, uint64.MAX); p64 (o, clusters); p64 (o, 80);
        p32 (o, main != "" ? number_of ('C', main) : 0xffffffffu); p32 (o, 0xffffffffu);
        p64 (o, body + a.length + b.length);
        o.append (kinds.data); o.append (entries.data);
        foreach (var x in at) p64 (o, x);
        p64 (o, body); p64 (o, body + a.length);
        o.append (a); o.append (b);
        var sum = new Checksum (ChecksumType.MD5);
        sum.update (o.data, o.len);
        uint8 digest[16];
        size_t n = 16;
        sum.get_digest (digest, ref n);
        o.append (digest);
        FileUtils.set_data (file, o.data);
    }
}

namespace Example {
    private class Article { public string title; public string[] others = {}; public string body; }

    private Article[] articles () {
        return {
            new Article () { title = "Encyclopedia", others = { "Encyclopaedia", "Encyclopædia" }, body = """
<table class="infobox"><tr><th colspan="2">Encyclopedia</th></tr><tr><td colspan="2"><img src="./pictures/books.svg" width="220" height="140" alt="Three books on a shelf"></td></tr>
<tr><th>Kind</th><td>Reference work</td></tr><tr><th>Arranged</th><td>By name or by subject</td></tr><tr><th>Known early example</th><td><i>Natural History</i>, 1st century</td></tr></table>
<p>An <b>encyclopedia</b> is a work that gathers what is known, about everything or about one subject, into articles a reader can look up. A dictionary explains words. An encyclopedia explains the things the words stand for.</p>
<p>The oldest large one that survives is the <i>Natural History</i> of Pliny the Elder, written in Rome in the 1st century. The <i>Yongle Encyclopedia</i>, finished in China in 1408, filled more than eleven thousand volumes, copied by hand.<sup>[1]</sup></p>
<h2 id="Printed">Printed encyclopedias</h2>
<p>The <a href="Printing_press">printing press</a> made it possible to sell the same work to many readers. The French <i>Encyclopédie</i>, edited by Denis Diderot and Jean le Rond d'Alembert, came out from 1751. It gave the trades as much room as the arts, with plates that showed how things were made.</p>
<h2 id="Shared">Written by everybody</h2>
<p>Wikipedia began in January 2001. Anyone can change its articles, and anyone may copy them under the same licence, which is why whole copies can be kept and read without a network. It is an example of a <a href="Commons">commons</a>.</p>
<h3 id="Copies">Copies</h3><p>A copy is as old as the day it was made.</p>
<h2 id="See">See also</h2><ul><li><a href="Printing_press">Printing press</a></li><li><a href="Commons">Commons</a></li><li><a href="https://www.example.org/">A page on the web</a></li></ul>""" },
            new Article () { title = "Printing press", others = { "Letterpress", "Movable type" }, body = """
<p>A <b>printing press</b> puts ink on paper by pressing the paper against raised letters. Johannes Gutenberg was printing with movable metal type in Mainz by about 1450. Movable type had been used in China and Korea before then.</p>
<h2 id="How">How it works</h2><p>Letters are set by hand into lines, the lines are locked into a frame, the frame is inked, and a sheet is pressed on it. The same letters can be used again for the next page.</p>
<h2 id="Effect">What it changed</h2><p>Books became cheaper, and the same text could reach many readers. Newspapers, pamphlets and the <a href="Encyclopedia">encyclopedia</a> followed.</p>""" },
            new Article () { title = "Eight-hour day", others = { "Eight hour day", "8-hour day" }, body = """
<p>The <b>eight-hour day</b> is the demand, first widely raised in the 19th century, that a day's work should last no more than eight hours. Robert Owen put it as eight hours' labour, eight hours' recreation and eight hours' rest.</p>
<h2 id="Struggle">The struggle for it</h2><p>Stonemasons in Melbourne won it in 1856. On 1 May 1886 workers across the United States struck for it, and May Day is kept in memory of that movement. The first convention of the International Labour Organization, in 1919, set a limit of eight hours a day in industry.</p>""" },
            new Article () { title = "Bread", others = { "Loaf" }, body = """
<p><b>Bread</b> is a food made by baking a dough of flour and water. In many kinds, yeast makes the dough rise: it feeds on sugars in the flour and gives off carbon dioxide, which the dough holds in bubbles.</p>
<h2 id="Making">Making it</h2><ol><li>Mix flour, water, salt and yeast.</li><li>Knead the dough until it stretches.</li><li>Leave it to rise.</li><li>Shape it, let it rise again and bake it.</li></ol>""" },
            new Article () { title = "Bicycle", others = { "Bike", "Push bike" }, body = """
<p>A <b>bicycle</b> is a vehicle with two wheels, one behind the other, moved by its rider's feet on pedals. The safety bicycle of the 1880s, with wheels of the same size and a chain to the rear one, has the shape still used today.</p>
<h2 id="Balance">Balance</h2><p>A moving bicycle can be kept upright by steering into a fall, which brings the wheels back under the rider.</p>""" },
            new Article () { title = "Steam engine", others = { "Steam power" }, body = """
<p>A <b>steam engine</b> turns heat into motion by letting steam push a piston. Thomas Newcomen's engine of 1712 pumped water out of mines. James Watt's separate condenser, patented in 1769, needed far less coal for the same work.</p>
<h2 id="Use">Use</h2><p>Steam drove mills, ships and railways through the 19th century. Most power stations still turn their generators with steam, in turbines.</p>""" },
            new Article () { title = "Commons", others = { "The commons" }, body = """
<p>The <b>commons</b> are things a community holds and looks after together: pasture, water, fishing grounds, and today also software and knowledge that anyone may use and improve. Elinor Ostrom studied how such communities make rules that last.</p>
<h2 id="Knowledge">Knowledge</h2><p>A free licence keeps a work in the commons. An <a href="Encyclopedia">encyclopedia</a> under one can be copied, changed and passed on.</p>""" },
            new Article () { title = "Tide", others = { "High tide", "Low tide" }, body = """
<p>The <b>tide</b> is the rise and fall of the sea caused by the pull of the Moon and the Sun. Most coasts have two high tides and two low ones in a little under 25 hours.</p>
<h2 id="Spring">Spring and neap tides</h2><p>When the Sun and the Moon pull along one line, at new and full moon, the range is largest. When they pull at right angles it is smallest.</p>""" }
        };
    }

    private const string PICTURE = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 220 140"><rect width="220" height="140" fill="#dfe3ea"/><rect x="20" y="112" width="180" height="8" fill="#7a5a3a"/><rect x="50" y="32" width="28" height="80" fill="#8c2f39"/><rect x="82" y="22" width="34" height="90" fill="#2f5d8c"/><rect x="120" y="40" width="24" height="72" fill="#3f7a4d"/></svg>""";
    private const string STYLE = "body{font-family:sans-serif;color:#202122;background:#fff}a{color:#36c}.infobox{float:right;width:260px;margin:0 0 1em 1em;border:1px solid #a2a9b1;background:#f8f9fa}.infobox th{text-align:left;vertical-align:top}";

    /// Writes the example; `more` is another article's HTML, for a test of what a page may do.
    public void write (string file, string more = "", bool indexed = true) throws Error {
        var w = new ZimWriter ();
        string[] paths = {}, titles = {}, texts = {}, names = {}, places = {};
        int n = 0;
        foreach (var a in articles ()) {
            var path = a.title.replace (" ", "_");
            var html = """<!DOCTYPE html><html class="skin-theme-clientpref-os" lang="en"><head><meta charset="utf-8"><title>%s</title><script>document.title = "changed"</script><link rel="stylesheet" href="./style.css"></head><body><h1 id="firstHeading">%s</h1>%s</body></html>""".printf (a.title, a.title, a.body);
            w.add ('C', path, a.title, "text/html", html.data);
            paths += "C/" + path; titles += a.title; texts += Html.reading (html);
            names += a.title; places += "C/" + path;
            foreach (var o in a.others) {
                w.redirect (o.replace (" ", "_"), o, path);
                names += o; places += "C/" + o.replace (" ", "_");
            }
            n++;
        }
        if (more != "") w.add ('C', "Test/Page", "Test page", "text/html", more.data);
        w.add ('C', "style.css", "", "text/css", STYLE.data);
        w.add ('C', "pictures/books.svg", "", "image/svg+xml", PICTURE.data, false);
        w.main = "Encyclopedia";
        w.add ('M', "Name", "", "text/plain", "example_en_all".data);
        w.add ('M', "Title", "", "text/plain", "Example encyclopedia".data);
        w.add ('M', "Description", "", "text/plain", "Eight short articles to try Encyclopedia with".data);
        w.add ('M', "Language", "", "text/plain", "eng".data);
        w.add ('M', "Date", "", "text/plain", "2026-12-01".data);
        w.add ('M', "Publisher", "", "text/plain", "Crimson Banner OS".data);
        w.add ('M', "Flavour", "", "text/plain", "maxi".data);
        w.add ('M', "Counter", "", "text/plain", "image/svg+xml=1;text/css=1;text/html=%d".printf (n).data);
        if (indexed) {
            var tmp = DirUtils.make_tmp ("encyclopedia-index-XXXXXX");
            foreach (var kind in new string[] { "title", "fulltext" }) {
                bool title = kind == "title";
                var whole = Path.build_filename (tmp, kind + ".db");
                if (!make_index (Path.build_filename (tmp, kind), whole, title ? places : paths, title ? names : titles, title ? null : texts, title ? names.length : paths.length))
                    throw new ZimError.DAMAGED ("the example's index couldn't be made");
                uint8[] d;
                FileUtils.get_data (whole, out d);
                w.add ('X', kind + "/xapian", "", "application/octet-stream+xapian", d, false);
            }
            new Subprocess.newv ({ "rm", "-rf", tmp }, SubprocessFlags.NONE).wait ();
        }
        w.write (file);
    }
}

}
