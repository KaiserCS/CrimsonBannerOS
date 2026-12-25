# The Library in Crimson Online

A page kept in the Library stays on the computer as it was, with its pictures, and opens after the site has gone or without a
network. Nothing about it is sent anywhere.

## Using it

- **Keep a page** with Ctrl+Shift+S, the sheet of paper beside the star, or **Keep in the Library** in the menu. The key is lit when there's a
  copy. Pressing it again keeps another, as the page is now.
- **Bookmarking a page keeps it too.** *Settings → Keep Bookmarked Pages* in the menu turns that off. Removing a bookmark leaves the copy.
- **Find it** by typing any words from it in the address. Kept pages come first, with the line the words are in, then
  bookmarks and pages visited. Up and Down choose a row. Enter without choosing one searches the web, as before.
- **When a page doesn't load**, or the site says it's gone (404, 410, 451 or a fault of its own), a line over it offers the copy.
- **The Library** (Ctrl+Shift+L, the home page or the menu) has the last sixty as covers, made of how each page looked, and the rest in a
  list. A page is opened, visited live or removed there. Removing one deletes it for good.

- **Videos come too** when you keep a page yourself. See [below](#videos).

A copy says that it is one, and when it was kept. The address shown is the page's own, so a bookmark or a pin made there is of
the live page.

## What's in a copy

The page as it stood, after its scripts had run: words, styles, pictures, fonts, shadow trees and frames of the same site. Pictures further
down are asked for first, for up to four seconds.

Left out:

- scripts, so menus, maps and the like don't work;
- sound, and videos that couldn't be fetched, except the picture that was showing, where the site lets it be read;
- frames of other sites. A line says where a large one was;
- what's in password and hidden fields, and what was typed in the others;
- pictures past 80 MB in all.

A PDF can't be kept. Download it instead.

**A page you're signed in to is kept as you saw it.** Anyone who can open your account on this computer can read it, as they can your history.

## Videos

The page is kept first, and its videos are fetched after. Each is a row in Downloads, where it can be cancelled or tried again. When it
arrives it plays in the copy, without a network, with the browser's own keys in place of the site's.

- **A video that's a plain file** comes from its site, as a download does, with the site's cookies. Up to twelve on a page.
- **One that only the site's player can put together**, as on YouTube and PeerTube, is left to `yt-dlp`, which comes with the browser. It's given the
  page's address and none of your cookies, so it can't fetch what you have to be signed in for. Only the page's largest video, up to 1080 lines.

Not kept: live video, a page's whole list of videos, one over 4 GB, and one under a lock (DRM). The site can also refuse. The row says why.
Bookmarking a page keeps it without its videos. *Settings → Keep Videos with Pages* turns them off. Closing the browser stops one on its way:
keep the page again to have it. Whether you may copy a video is between you, its maker and the law where you are.

## Where it is

`~/.local/share/redstaros/online-library/`, two files for each page and a folder for the videos, that only the person can read:

| File | What |
|---|---|
| `2026-12-23 The title 1a2b3c4d5e6f.html` | the page, whole. Any browser opens it |
| the same name, `.json` | its address, title, day, words for the search, small picture and icon |
| `videos/`, the same name, `.webm` or `.mp4` | its video. A second one has a 2 before the dot |

Copy the whole folder to back it up or move it. What's put in or taken out is noticed. **Clear History** doesn't touch it.

A private window keeps nothing and can't. It can read the Library, as it can the bookmarks.

## How it works

| Part | Where |
|---|---|
| The folder, finding by words | `src/library-model.vala`, without GTK. Tested by `test/library-test.vala` |
| Making a copy | `src/library.vala` and `data/keep.js` |
| Fetching its videos | `src/films.vala`, tested by the self-test with a stand-in for yt-dlp |
| Rows under the address | `src/finds.vala` |
| The page | `src/pages.vala`, `data/library.js` |
| The line over a page | `src/tab.vala` |

`keep.js` reads the page from a world of its own and builds the copy in a document where nothing loads or runs. The page isn't changed, other
than that its late pictures load. The pictures, styles and fonts come from what WebKit has loaded already (`WebKitWebResource`). Only files that
begin as pictures and fonts do go in.

A script can put things in one another that a file can't hold: a button in a button, a `div` in a `p`, a table's cell in no table. Read back,
the first is ended there and all that follows lands in the wrong place, which is how YouTube's pages came out jumbled. `keep.js` gives one of
the two a name of its own (`kept-button`), with the look the browser gives a button, and adds that name to the page's rules. What isn't
allowed in a page's head is taken out of it, and rules a script added are read from the sheet.

What a player draws over its video is marked, and hidden once the video is there. A video that waits out of sight until it's played, as YouTube's does, is put in its player.

WebKit's sandbox keeps the person's files from the processes that show pages, and those are the ones that read a video's file. So they may read
`videos/`, and nothing else of the Library.

The first thing in a copy is a policy of ours that allows no script, form or request, only what's inside the file and videos on this computer. The self-test
puts scripts and pictures from the network in an open copy and checks that nothing runs and nothing is asked for.

WebKitGTK can save a page as MHTML itself. That was tried first: it loses the page's document type and shadow trees, still
fetches frames when it's opened, and never finishes loading if a picture is missing.

## Not there yet

- YouTube's own videos, from start to end on the test computer: it asked that one to sign in, so its pages were tried there with another video in the place of theirs. PeerTube's were tried whole.
- Videos in frames of other sites, and those behind a sign-in.
- Showing what changed between two copies.
- Words of every page read, not only of those kept. It would be off until asked for.
- Shelves of pages to give to someone else.
- Noticing a page that's gone when its site sends you to another in its place.
