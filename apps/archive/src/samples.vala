// SPDX-License-Identifier: GPL-3.0-or-later
// Writes EPUBs: ProleWiki's texts (prolewiki.vala), and small ones for the tests and the screenshots, made here so neither
// needs the network: the openings of three
// public-domain books (the 1888 English Manifesto, Pride and Prejudice, The Iron Heel).
namespace PeoplesArchive.Samples {

/// Writes an EPUB 3: its chapters (title, XHTML body, in turn), a navigation document, and a cover if given.
public void write_epub (string file, string title, string author, string[] chapters, string language = "en", Bytes? cover_png = null, string source = "",
                        string rights = "Public domain") throws Error {
    FileUtils.remove (file);
    var zip = new Archive.Write ();
    zip.set_format_zip ();
    if (zip.open_filename (file) != Archive.Result.OK) throw new IOError.FAILED ("%s couldn't be written: %s", file, zip.error_string ());
    // the mimetype first, as EPUB asks
    put (zip, "mimetype", "application/epub+zip".data);
    put (zip, "META-INF/container.xml", """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
""".data);
    var manifest = new StringBuilder ();
    var spine = new StringBuilder ();
    var nav = new StringBuilder ();
    for (int i = 0; i + 1 < chapters.length; i += 2) {
        int n = i / 2 + 1;
        var ct = Markup.escape_text (chapters[i]);
        var name = "text/chapter-%d.xhtml".printf (n);
        put (zip, "OEBPS/" + name, ("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="%s">
<head><title>%s</title></head>
<body><section id="c%d"><h2>%s</h2>
%s
</section></body></html>
""").printf (language, ct, n, ct, chapters[i + 1]).data);
        manifest.append ("<item id=\"c%d\" href=\"%s\" media-type=\"application/xhtml+xml\"/>\n".printf (n, name));
        spine.append ("<itemref idref=\"c%d\"/>\n".printf (n));
        nav.append ("<li><a href=\"%s\">%s</a></li>\n".printf (name, ct));
    }
    put (zip, "OEBPS/nav.xhtml", ("""<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Contents</title></head>
<body><nav epub:type="toc"><ol>
%s</ol></nav></body></html>
""").printf (nav.str).data);
    if (cover_png != null) {
        put (zip, "OEBPS/images/cover.png", cover_png.get_data ());
        manifest.append ("<item id=\"cover\" href=\"images/cover.png\" media-type=\"image/png\" properties=\"cover-image\"/>\n");
    }
    var t = Markup.escape_text (title);
    put (zip, "OEBPS/content.opf", ("""<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">%s</dc:identifier>
    <dc:title>%s</dc:title>
    <dc:creator>%s</dc:creator>
    <dc:language>%s</dc:language>
    <dc:rights>%s</dc:rights>%s
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
%s  </manifest>
  <spine>
%s  </spine>
</package>
""").printf (source != "" ? Markup.escape_text (source) : "urn:peoples-archive:sample:" + t, t, Markup.escape_text (author), language, Markup.escape_text (rights), source != "" ? "<dc:source>" + Markup.escape_text (source) + "</dc:source>" : "", manifest.str, spine.str).data);
    if (zip.close () != Archive.Result.OK) throw new IOError.FAILED ("%s couldn't be finished: %s", file, zip.error_string ());
}

public void put (Archive.Write zip, string path, uint8[] data) throws Error {
    var e = new Archive.Entry ();
    e.set_pathname (path);
    e.set_size (data.length);
    e.set_filetype (Archive.FileType.IFREG);
    e.set_perm ((Archive.FileMode) 420);    // 0644
    if (zip.write_header (e) != Archive.Result.OK) throw new IOError.FAILED ("%s: %s", path, zip.error_string ());
    if (data.length > 0 && zip.write_data (data) < 0) throw new IOError.FAILED ("%s: %s", path, zip.error_string ());
}

    const string PREAMBLE = """<p>A spectre is haunting Europe — the spectre of communism. All the powers of old Europe have entered into a holy alliance to exorcise this spectre: Pope and Tsar, Metternich and Guizot, French Radicals and German police-spies.</p>
<p>Where is the party in opposition that has not been decried as communistic by its opponents in power? Where is the opposition that has not hurled back the branding reproach of communism, against the more advanced opposition parties, as well as against its reactionary adversaries?</p>
<p>Two things result from this fact:</p>
<ol><li>Communism is already acknowledged by all European powers to be itself a power.</li>
<li>It is high time that Communists should openly, in the face of the whole world, publish their views, their aims, their tendencies, and meet this nursery tale of the spectre of communism with a manifesto of the party itself.</li></ol>""";

    const string BOURGEOIS = """<p>The history of all hitherto existing society is the history of class struggles.</p>
<p>Freeman and slave, patrician and plebeian, lord and serf, guild-master and journeyman, in a word, oppressor and oppressed, stood in constant opposition to one another, carried on an uninterrupted, now hidden, now open fight, a fight that each time ended, either in a revolutionary reconstitution of society at large, or in the common ruin of the contending classes.</p>
<p>In the earlier epochs of history, we find almost everywhere a complicated arrangement of society into various orders, a manifold gradation of social rank. In ancient Rome we have patricians, knights, plebeians, slaves; in the Middle Ages, feudal lords, vassals, guild-masters, journeymen, apprentices, serfs; in almost all of these classes, again, subordinate gradations.</p>
<blockquote><p>The modern bourgeois society that has sprouted from the ruins of feudal society has not done away with class antagonisms. It has but established new classes, new conditions of oppression, new forms of struggle in place of the old ones.</p></blockquote>""";

    const string CHAPTER_I = """<p>It is a truth universally acknowledged, that a single man in possession of a good fortune must be in want of a wife.</p>
<p>However little known the feelings or views of such a man may be on his first entering a neighbourhood, this truth is so well fixed in the minds of the surrounding families, that he is considered as the rightful property of some one or other of their daughters.</p>
<p>“My dear Mr. Bennet,” said his lady to him one day, “have you heard that Netherfield Park is let at last?”</p>""";

    const string FOREWORD = """<p>It cannot be said that the Everhard Manuscript is an important historical document. To the historian it bristles with errors — not errors of fact, but errors of interpretation.</p>""";

/// A shelf of three books in a folder (for the screenshots), one of them part-read.
public Library shelf (string folder) throws Error {
    DirUtils.create_with_parents (folder, 0755);
    var lib = new Library (folder);
    lib.load ();
    var tmp = Path.build_filename (folder, ".making");
    DirUtils.create_with_parents (tmp, 0755);
    make (lib, tmp, "Manifesto of the Communist Party", "Karl Marx, Friedrich Engels", "Marxists Internet Archive",
        "https://www.marxists.org/ebooks/marx/manifesto.epub", "Free to read and share, as the Marxists Internet Archive marks each work",
        { "Preamble", PREAMBLE, "I. Bourgeois and Proletarians", BOURGEOIS });
    make (lib, tmp, "Pride and Prejudice", "Jane Austen", "Project Gutenberg", "https://www.gutenberg.org/ebooks/1342",
        "Public domain in the USA (check your country's law), under Project Gutenberg's terms",
        { "Chapter I", CHAPTER_I });
    make (lib, tmp, "The Iron Heel", "Jack London", "Wikisource", "https://en.wikisource.org/wiki/The_Iron_Heel",
        "Public domain or CC BY-SA, as marked on Wikisource",
        { "Foreword", FOREWORD });
    DirUtils.remove (tmp);
    for (int i = 0; i < lib.books.length; i++)
        if (lib.books[i].title.has_prefix ("Manifesto")) {
            var m = lib.books[i];
            m.chapter = 1; m.position = 0.4; m.last_read = new DateTime.now_utc ();
        }
    lib.save ();
    return lib;
}

private void make (Library lib, string tmp, string title, string author, string source, string url, string licence, string[] chapters) throws Error {
    var f = Path.build_filename (tmp, Library.safe (title) + ".epub");
    write_epub (f, title, author, chapters);
    lib.add (f, source, url, licence);
    FileUtils.remove (f);
}

}
