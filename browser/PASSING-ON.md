# Passing a page on

Crimson Online can give a page to the desktop's other apps. The key near the end of the address (**Ctrl+Shift+O**, or
**Menu → Pass On to Another App**) lists what they can do with the page that's open:

| | When | What the app is given |
| --- | --- | --- |
| **Follow in News** | The page names an RSS or Atom feed. The key lights when it does | The feed's address |
| **Add to People's Archive** | The page has a long article | The article as a book (EPUB): words, links, pictures, author, date and address |
| **Play in Theater Mode** | The page has a video | The page's address |

With Models installed, the list also has **Explain or Translate**, which [stays in the browser](EXPLAINING.md).

An app that isn't installed isn't listed, and with none of them there's no key. Nothing is handed over until a row is chosen.
A private window passes nothing on.

- News asks the site for the feed itself, as it does for every feed.
- The book is made from what the browser has already loaded, by the same reading of the page as Reader View. What's round the
  article is left out, and so are scripts. Pictures in formats that books don't have (AVIF, JPEG XL) leave their description. Copies from the
  [Library](LIBRARY.md) can be made into books too. The site's own terms still apply to the text.
- Theater Mode has sign-ins of its own, so a site may ask again there. The video in the browser is paused. Some sites wait for Play to be pressed.

## How it works

`data/offers.js` looks at the page in a world of its own, which the page can't reach. Feeds are looked for once the page has loaded,
and the rest when the key is pressed. `src/offers.vala` starts the app the person chose:

    crimson-news --follow ADDRESS
    crimson-archive FILE.epub
    crimson-theater --site ADDRESS

Only `http` and `https` addresses are passed, each as one argument with no shell between. An app that's open already takes the page in its own window.
Older versions of News and Theater Mode only open. `src/epub.vala` writes the book to the browser's cache, readable by the person alone, and
deletes it two minutes later, when People's Archive has copied it to its shelf.

## Checking it

`browser/test/epub-test.vala` (with `meson test`) checks the book. The self-test (`browser/test/run-selftest.sh`) passes pages to stand-ins for
the three apps. `apps/archive/test/unit.vala` checks that a book's address is read.
