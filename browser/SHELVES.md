# Shelves in Crimson Online

A shelf is a few pages somebody picked, in an order, with a note on why each is there. It can be signed and given to others as a file.
Nothing about it goes through a server.

## Using them

- **Make one** with **Menu → Shelves → Make a Shelf…**, or the key on the Library's page. Pages come from the Library and the bookmarks.
  Type a few words and press Enter to add the first one found, then write why it's there.
- It opens on a page of its own, and has a row on the home page. The note on the page in front is under the covers.
- **Give…** on its page saves it as a `.cbshelf` file, to send in any way. A `.crimsonshelf` file from before still opens.
- **Open one** from the Files app, or with **Menu → Shelves → Open a Shelf File…**. Crimson Online says who it's from before keeping it.

## What's in the file

The addresses, the titles, the notes, the name of the shelf, what it's about, the day it was last changed, and the name it's signed with.
No copies of the pages, and nothing about the computer. It's text (JSON), so anybody can read it without Crimson Online.

## What the signature says

- That the shelf hasn't been changed since it was signed. One that has is refused.
- That two shelves are by **the same hand**. A newer one takes the place of an older one only when they are.
- It doesn't say whose hand it is: the name is only what they wrote. Each hand has a short **sign**, such as `44C0 AF94`. Ask the person,
  by some other way than the file came, whether it's theirs. The sign is short enough that somebody with a lot of computing power could
  make a key that matches it, so it isn't proof where much depends on it.
- The key to sign with is made the first time a shelf is given, and is in the desktop's keyring. Without a keyring a shelf can be given
  unsigned, and then says so.

A shelf opens nothing but pages on the web, and fetches nothing until one is opened.

The council's own records are signed with GnuPG ([exchange](../apps/exchange/README.md)), which needs keys agreed on beforehand. Shelves
are for passing on reading, and aren't a record of anything.

## The code

| File | What |
|---|---|
| `src/shelf-model.vala` | the file, its signature, and the folder they're in (`~/.local/share/redstaros/online-shelves/`) |
| `src/shelves.vala` | making, giving and taking in |
| `src/pages.vala`, `data/shelf.js` | a shelf's page, and its row on the home page |
| `src/softkey.c` | the signing, through OpenSSL, as for [passkeys](SECURITY-KEYS.md) |

`test/shelf-test.vala` checks the file and who may replace what. `test/run-selftest.sh` makes one, gives it and takes it in.
