// SPDX-License-Identifier: GPL-3.0-or-later
// With a file's name, also writes the book there, for other programs to read (test/epub.sh).
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAIL", what); if (!ok) failed++; }

int main (string[] args) {
    check (ZipStore.crc ("123456789".data) == 0xcbf43926U, "the sum is the one zips use");
    check (ArticleBook.xml ("a<b>&\"\x01 c") == "a&lt;b&gt;&amp;&quot;  c", "text is made safe for XML");
    var b = new ArticleBook ();
    b.title = "Bread & <Roses>";
    b.author = "Ana “Red” Ortiz";
    b.site = "Example";
    b.url = "https://example.org/a?b=1&c=2";
    b.language = "en";
    b.date = "2026-12-23";
    b.body = "<div xmlns=\"http://www.w3.org/1999/xhtml\"><p>One.</p><img src=\"crimson-copy:0:\" alt=\"A loaf\" /><img src=\"crimson-copy:1:\" alt=\"Lost &amp; gone\" /><img src=\"crimson-copy:2:\" alt=\"\" /><p>Two.</p></div>";
    b.add_picture (Base64.decode ("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="), "image/png");
    b.add_picture (null, "");
    b.add_picture ({ 1, 2, 3 }, "font/woff");
    var book = b.make ("2026-12-23T18:00:00Z", "23 December 2026");
    unowned uint8[] all = book.get_data ();
    check (all[0] == 'P' && all[1] == 'K' && Memory.cmp (&all[30], "mimetypeapplication/epub+zip", 28) == 0, "it says what it is where EPUB asks");
    var text = new StringBuilder ();
    foreach (var c in all) if (c != 0) text.append_c ((char) c);
    check (text.str.contains ("<img src=\"pictures/1.png\" alt=\"A loaf\"/><em>[Lost &amp; gone]</em><p>Two."), "a picture that didn't come leaves its words");
    check (text.str.contains ("<dc:source>https://example.org/a?b=1&amp;c=2</dc:source>") && text.str.contains ("Bread &amp; &lt;Roses&gt;"), "where it's from, and its title");
    if (args.length > 1) try { FileUtils.set_data (args[1], all); } catch (Error e) { check (false, e.message); }
    return failed > 0 ? 1 : 0;
}
