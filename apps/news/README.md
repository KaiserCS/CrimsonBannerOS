# News

Crimson Banner OS's news reader, in Software's Crimson Banner tab (`crimson-news`). It follows the feeds sites
publish for reading apps (RSS and Atom), keeps their articles on your computer and shows them as text.

## Front Page

Once you follow a feed, News opens on Front Page. The newest unread article leads, or the newest article if
you have read them all. The next two spaces go to other feeds when possible. The remaining headlines run newest
first, up to ten stories in total. Choose any story to open it in All articles. The woodcut in the
masthead comes with News. No pictures are fetched.

At narrower widths, use the menu to reach your feeds. In a single pane, **Articles** takes you back to the list.
The arrows above the reader move between articles. Reading mode hides the other panes until you press Esc or
choose the restore button.

## Feeds

News comes with no feeds: you choose them. In **Manage feeds**, give a site's address (`example.org`) and News reads
its page for the feed it names (`<link rel="alternate">`), or give the feed's own address. RSS 2.0, RSS 1.0 (RDF) and
Atom all work. A list of feeds from another reader (OPML) can be imported, and yours exported, from the same page.

Articles from every feed come together, newest first, under **Unread**, **All articles**, **Saved** and each feed's
own name, with a search over titles, summaries, authors and feed names (case and accents aside). A newly added
feed's articles older than a week come in as read, so a new feed doesn't bury the rest.

In Crimson Online, the key beside the address has **Follow in News** when a page names a feed
([Passing a page on](../../browser/PASSING-ON.md)). It starts `crimson-news --follow ADDRESS`, which adds the feed in the window
that's open, or in a new one.

## What leaves the computer

| When | What |
|---|---|
| You add a feed | The address you gave, and the feed its page names |
| You press **Check now** (Ctrl+R) | Each feed, one after another |
| News opens, if the last check was over half an hour ago, and every hour while it's open | The same, unless **Check my feeds when News opens…** is off |

Each request goes straight to the feed's own site, with no account, no index and no service in between. It says it
comes from News (`CrimsonNews/1.0`) and nothing about you; cookies aren't kept or sent. It sends back the site's
`ETag` and `Last-Modified`, so a feed that hasn't changed answers "not modified" and nothing is downloaded again.
Nothing is checked while News is closed. A feed larger than 8 MB is refused, as is one that takes over five minutes.

Articles are read as text. Pictures, styles, scripts, frames and the sites' own pages aren't loaded, so a site can't
tell when you read; a picture's description is shown in its place, and an expandable note counts the hidden pictures.
**Open on the site** (Ctrl+O) and a click on a link open the original in your browser, when you ask.

## Using it

- Choose an article to read it; it's marked read. **Save** (Ctrl+D) keeps it in Saved, even after its feed lets it
  go; **Mark unread** (Ctrl+U) puts it back. **Mark all as read** applies to the list shown.
- Alt+↓ and Alt+↑ move to the next and previous article in the article list. Ctrl+F searches.
- The text is set in a book face (Noto Serif) at a size you choose: A− and A+, or Ctrl and + − 0.
  Open **Aa** to set the text size, line spacing, column width and page colour (System, Paper, Sepia or Dark).
- A feed that couldn't be checked says why, in words, in Manage feeds and at the top of its list; the others carry on.

## News on Start

Pin News to Start and right-click its tile to choose a size. Small shows a newspaper without reading your feeds.
Medium shows the source and newest unread headline. Wide adds the unread count, and Large adds the article summary
when available. Start reads the local copy when it opens and every 30 seconds while open. It never checks the sites.
Choose **Turn live tile off** to hide the preview and stop Start reading the file.

## What's kept, and where

Everything is in one file, `~/.local/share/crimson-news/news.json` (readable by you only): the feeds, their articles
(read, saved, the HTML each feed gave), each feed's last check and its trouble, and the settings for checking and reading.
It's written whole to a new file that then takes the old one's place, so a failed write leaves the last good
copy. A file that can't be read, or that a newer News wrote (`"version"` above 1), is put aside beside it as
`news.json.unreadable-<date>`, never written over.

Articles a feed no longer lists are let go a month after it last listed them; no feed keeps more than its newest 500.
Saved articles are kept until you take them out, and removing a feed removes its articles.

Other programs may read the file (the desktop's widgets, for instance): each feed has `url`, `title`, `site`,
`checked` and `articles`; each article `id`, `title`, `link`, `summary`, `published` and `found` (Unix seconds),
and `read` and `saved` when they're true. The top level's `checked` is the last check of every feed.

## The masthead's picture

Printers at a hand press: one pulls the bar, one holds the ink balls and one sets type. It's adapted from
[Early printing press](https://openclipart.org/detail/272404), drawn by Firkin for Openclipart from a picture in Henry
Dulcken's *The Illustrated History of England* (1888) and given under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). News crops it, cuts away the room and prints a crimson
sheet on the press.

## Building

News is Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`), like People's Archive and Atlas. It reads
feeds and articles with libxml2 and reaches feeds through [crimson-core's client](../../crimson-core/README.md#downloads)
(libsoup); nothing else is needed.

| File | What it is |
|---|---|
| `src/feed.vala` | feeds and articles: RSS 2.0, RSS 1.0 and Atom read with libxml2, dates, a page's feed, OPML lists |
| `src/article.vala` | an article's HTML as blocks of text (its walker follows People's Archive's), without pictures |
| `src/store.vala` | what's kept: merging each check, letting old articles go, and `news.json` |
| `src/fetch.vala` | the network (crimson-core): one feed at a time, not-modified answers, refusals in plain words |
| `src/samples.vala` | three made-up feeds from the planning examples' town of Ashford, one per format, on example.org |
| `src/edition.vala` | Front Page, its headlines and the masthead's press |
| `data/press-dark.png`, `data/press-light.png` | the press for the dark and the light theme, made by `branding/news-press.py` |
| `src/reader.vala`, `src/window.vala`, `src/main.vala` | the article, the window (the lists, Manage feeds) |
| `test/unit.vala` | the model's tests: the three formats, dates, articles as text, a page's feed, OPML, what's kept and its file, and the network through a stand-in server on this computer, so no test goes online |

```bash
sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 meson ninja
apps/news/build.sh && meson test -C apps/news/build     # build and test
apps/news/build/crimson-news --sample unread              # made-up feeds; nothing fetched or saved
tools/publish-app.sh apps/news                            # build, sign and publish it to Software
```

`--sample` takes `front`, `unread`, `all`, `saved`, `feeds` or `empty`; with `--screenshot FILE` (and `--light`) it draws the
window to a picture and closes, as CI does (`tools/ci-part.sh news`).
