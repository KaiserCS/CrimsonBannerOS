# People's Archive

Crimson Banner OS's library and reading room, in Software's Crimson Banner tab (`crimson-archive`). It finds free books
in public archives, keeps them on a shelf on your computer, and sets them for reading.

## Sources

| Source | How People's Archive uses it | Run by |
|---|---|---|
| **Project Gutenberg** | As it asks programs to: its catalogue file (`pg_catalog.csv`, public domain, updated weekly) fetched once a week and searched on your computer, and each book from Project Gutenberg's own mirror (`gutenberg.pglaf.org`): the EPUB 3 with pictures, else an older EPUB, else plain text. Its website is for people and turns programs away (503), so People's Archive never asks it. | Project Gutenberg Literary Archive Foundation (non-profit); the mirror is PGLAF's, hosted by ibiblio |
| **Wikisource** | Searched through Wikisource's own API, in a dozen languages. A whole work is downloaded as EPUB 3 through WS Export, Wikimedia's tool that assembles a work from its pages. | Wikimedia Foundation (non-profit) |
| **Marxists Internet Archive** | Its ebook collection's index page (`marxists.org/ebooks/`), fetched when asked, kept for a week, and searched on your computer. | volunteers |
| **ProleWiki** | Its English library, some 1,100 texts. Its `robots.txt` lets programs read pages but not search, so People's Archive reads the library's lists (one for each writer, country, subject and publisher), one page at a time, keeps them for a month and searches them on your computer. See [ProleWiki's library](#prolewikis-library). | ProleWiki's editors (volunteers) |
| **Any OPDS catalogue** | Sources → Add. Libraries and publishers offer these for reading apps. A sign-in is a user name or email (Standard Ebooks' full catalogue is for its patrons). | whoever runs it |

People's Archive goes online only when you search or download. Every request names it (`PeoplesArchive/1.0`), and
books come one at a time. A download has to be an EPUB or plain text; a web page in its place, as a busy source may
send, is refused with a message. The terms each book comes under go on the shelf with it.

WS Export's download address isn't documented in a form People's Archive could check while it was written. If
Wikisource downloads stop working, `WikisourceSource.export_url` in `src/sources.vala` is the one line to change.
A source that's busy or turning programs away is said so in plain words, with its status (503, 429), rather than as an
error.

### ProleWiki's library

- A search reads the lists its words name first (**Karl Marx**, **China**), in a few seconds. For a title it goes through the
  others until it finds one. **More** looks in the rest, about three minutes the first time, and **Stop** keeps
  what was read. **Browse** shows the lists themselves.
- Not every text is on a list. The address of a text's page, pasted in the search box, finds that text.
- **Download** makes an EPUB on your computer from the text's page, or from each of its parts' pages. Notes keep their links.
  Pictures are left out. A last chapter says who wrote it, where ProleWiki took it from, and which parts have no text yet.
- ProleWiki names no licence, and some texts may be under copyright. The app says so before a download, and the
  shelf and the book keep the note. We bundle and publish none of them.
- It reads `robots.txt` before anything else each time the app is used, and asks for nothing that it closes.

## The shelf and the reading room

- Books are kept in `~/Documents/People's Archive`, with `library.json` beside them. Any EPUB or `.txt` file dropped
  in the folder, on the window, or opened with the app joins the shelf. One already open takes it, so only one program
  writes the shelf.
- Crimson Online's **Add to People's Archive** makes a web page's article into a book
  ([Passing a page on](../../browser/PASSING-ON.md)). A page that's on the shelf already is opened rather than added twice.
- The reading room reads EPUB 2 and 3 (spine, contents, pictures, cover) and plain text, including Project
  Gutenberg's headers. A chapter becomes headings, paragraphs, quotes, lists and pictures, set in a book face (Noto
  Serif); the book's own styles are left out.
- Paper, sepia or night, type from 12 to 34 points (A− A+, or Ctrl and + −), ← and → between chapters, and a bookmark.
  The place reached is remembered.
- **Summarise** (Ctrl+Shift+S) has a model on this computer summarise the passage selected, beside the page, with links
  to the paragraphs it refers to. It needs [Models](../models/README.md) with a model in it, llama.cpp and bubblewrap.
  The model is given the passage and nothing else, and the summary isn't saved
  ([Local AI plan](../../LOCAL-AI-PLAN.md#peoples-archive)).
- Its settings are in `~/.config/peoples-archive/`; the index it keeps is in `~/.cache/peoples-archive/`.

## Building

People's Archive 2.0 is Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`), like Council and Planner. It
reads EPUBs with libxml2 and libarchive and reaches its sources with libsoup; the shelf, `library.json` and the
settings are the same as 1.x's, so a shelf carries over.

| File | What it is |
|---|---|
| `src/book.vala`, `src/xhtml.vala` | a book: EPUB 2 and 3 (spine, contents, cover, pictures) and plain text, chapters as blocks |
| `src/library.vala` | the shelf and `library.json` |
| `src/sources.vala` | Project Gutenberg, Wikisource, the Marxists Internet Archive, OPDS catalogues, and the network |
| `src/prolewiki.vala`, `src/wikitext.vala` | ProleWiki's library: its lists, and a page of it as chapters |
| `src/samples.vala` | writes EPUBs, and the sample books the tests and screenshots use (the openings of three public-domain books) |
| `src/window.vala`, `src/reader.vala`, `src/main.vala` | the window (shelf, find, sources) and the reading room |
| `src/passage.vala`, `src/summarypanel.vala` | the passage a model is given and the references in its summary; the panel beside the page |
| `test/unit.vala` | the model's tests: books, the shelf, the sources' feeds, and the network through a stand-in server on this computer, so no test goes online |

```bash
sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 libarchive meson ninja
apps/archive/build.sh && meson test -C apps/archive/build     # build and test
apps/archive/build/crimson-archive --sample shelf               # a sample shelf; nothing fetched or saved
tools/publish-app.sh apps/archive                                # build, sign and publish it to Software
```
