# Encyclopedia

Wikipedia and its sister projects on your own computer: download a copy once, then search and read it without a network. It's
in Software's Crimson Banner tab (`crimson-encyclopedia`) and needs no account.

The copies are ZIM files made by the [Kiwix](https://kiwix.org) project. Encyclopedia reads them with a reader of its own.

## Using it

- **Get and manage** shows the encyclopedias on this computer. **Show what there is** asks Kiwix for its list. Choose a
  project and a language, then a size: introductions only, without pictures, or with everything. A download that stops is
  carried on from where it was.
- **Add a file** opens a `.zim` file from a disk or another person where it is, without copying it. Double-clicking one in
  Files does the same.
- **Search** finds articles by name as you type, also by their other names, then by the words in them.
- **In an article,** links lead to other articles. The keys at the top show its sections, save it and change the size of the
  letters. A link to a website is opened in the browser only after you're shown where it goes.
- **Saved articles** keeps the ones you starred, from every encyclopedia.

| Keys | Action |
| --- | --- |
| Ctrl+L or Ctrl+K | Search the encyclopedia |
| Down, Enter | Go into what was found, open it |
| Ctrl+F | Find words in this article |
| Ctrl+D | Save this article, or take it out |
| Alt+Left, Alt+Right, Alt+Home | Back, forward, the encyclopedia's first page |
| Ctrl++, Ctrl+−, Ctrl+0 | Larger, smaller, the usual size of letters |

## How much room it takes

The whole English Wikipedia was 14 GB with introductions only, 53 GB without pictures and 127 GB with them in December 2026.
Selections on one subject start at about 14 MB. Downloads go to `~/.local/share/crimson-encyclopedia`, unless you change the
folder. Backup copies that folder with the rest of your files. To leave encyclopedias out of a backup, keep them in a folder
that isn't backed up.

## What it doesn't do

- **Update by itself.** An article is as old as the copy. Download a newer one, then delete the old one.
- **Search inside articles without an index.** Most files carry one. For the others, articles are found by name only.
- **Read every ZIM file.** Files packed with xz (most from before 2021) and files split into parts (`.zimaa`) can't
  be opened.
- **Run scripts.** Copies of interactive sites may show little or nothing. Films and sounds aren't played.
- **Edit articles.** That's done on the projects' own websites.

## Privacy and safety

- **The network** is used only when you ask for the list or a download. Kiwix's server and the mirror it names then see this
  computer's address and what was asked for, as any website does. Searching and reading use no network.
- **What you read isn't recorded.** Only saved articles, the list of files and your choices are kept, in
  `~/.config/crimson-encyclopedia/settings.json`.
- **A page is shut in.** WebKit shows it with scripts off and a policy that lets it load only from the same file. It has no way
  to the network even if both failed.
- **A download is checked** against the SHA-256 on Kiwix's own server, also when it came from a mirror. That shows it's the
  file Kiwix made. It doesn't check the articles, which anyone may have written.
- **A damaged or hostile file** is met by a reader that checks every length and position. Its index is read by Xapian in the
  same process, so take files from people you trust.

## How it's built

| File | What it has |
| --- | --- |
| `src/zim.vala` | The ZIM reader: entries, names, unpacking |
| `src/index.cpp` | Xapian, for searching the index inside a file |
| `src/search.vala` | One encyclopedia, and looking for something in it |
| `src/page.vala`, `data/article.css` | An article's HTML and how it's made to look |
| `src/library.vala` | The files on this computer, saved articles and settings |
| `src/kiwix.vala` | Kiwix's list, and downloads |
| `src/article.vala` | The article on the screen, in WebKit |
| `src/window.vala`, `src/getpage.vala` | The window and its pages |

```bash
apps/encyclopedia/build.sh && meson test -C apps/encyclopedia/build     # build and test
apps/encyclopedia/build/make-example example.zim                        # eight short articles of our own to try it with
apps/encyclopedia/build/crimson-encyclopedia example.zim
tools/publish-app.sh apps/encyclopedia                                  # build, sign and publish it to Software
```

It needs Vala, GTK 4, WebKitGTK 6.0, json-glib, libsoup 3, Zstandard and Xapian. The tests write their own encyclopedia and
use no network. The one that shows an article needs a display, and is skipped without one.

## Whose work it shows

Articles belong to their authors. Wikipedia's text is under CC BY-SA 4.0, and each picture has its own licence, named on its
page on the project's website. The screenshots show Wikipedia's "Sheet bend" and a search among its articles on knots
(CC BY-SA 4.0, by its contributors) with a photo by Markus Bärlocher (public domain).
