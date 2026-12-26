# Signed sites in Crimson Online

A signed site is a folder of web pages in one file that says whose it is. Whoever has the file can read it without a network and pass it on.
It's how the [intranet](../ROADMAP.md#later-work-and-dependencies) works. The files are given by hand or come with the [hub](#the-hub), and nothing
about them goes over a network. Fetching them between computers isn't planned.

## Using them

- **Make one** with **Menu → Signed Sites → Make a Site…**. Choose a folder with an `index.html` in it, and give the site a name. It's signed with your
  Messenger key, so Messenger has to be set up first. The folder isn't changed.
- **About This Site…**, over every page of a site, has the rest: **Give…** saves it as a `.crimsonsite` file to send in any way,
  **New Edition…** makes it again from its folder, and **Remove…** takes it off this computer.
- **Open one** from the Files app, or with **Menu → Signed Sites → Open a Site File…**. Crimson Online says who signed it before keeping it.
- A later edition takes the place of an earlier one. An earlier one can't come back over it.

**Anybody who gets the file can read all of it**, and there's no taking it back. Look through the folder first. Photos can say where and when they
were taken, and documents who wrote them.

## Without writing HTML

[Site Builder](../apps/sitebuilder/README.md), an optional app in Software, makes the folder: you type on the pages and add ready-made
parts. Its **Publish…** opens **Make a Site…** here with the folder and name filled in, or **New Edition…** if the site was made from
that folder before. Another program can do the same with `redstar-online --make-site=FOLDER --site-name=NAME --site-about=WORDS`.
Nothing is signed until you press **Sign and Save**.

## Starting from the homepage template

[`templates/homepage/`](templates/homepage/index.html) is a homepage for a branch or committee: the next meeting, notices, dates, decisions, papers, who
to ask and other sites. It isn't installed with Crimson Online, so take the folder from the source.

1. Copy the folder and open its `index.html` in a text editor. Everything in it is an example, with a note over each part.
2. Copy `agenda.html` for each further page, and put documents in `files/`.
3. Change `--cloth` and `--accent` at the top of `style.css` for other colours. White words have to show on both.
4. Make a site from the folder as above, and a **New Edition…** when the next meeting has passed. A page can't tell what day it is.

It follows light and dark, narrow windows and printing. It asks for high contrast through `prefers-contrast`, which Crimson Online doesn't yet
pass on to pages.

## The hub

[`hub/`](hub/index.html) is the intranet's central site, sponsored by the Workers Party of America: the sites that are listed, by who publishes them, and
how to read, check, make and list one. A banner on its front page is dyed when it has sites, and plain when it has none. It carries a copy of each site it lists, so whoever has the hub can read them all.

It's installed with Crimson Online, and a new tab has it under the pinned sites, with a banner for each part. Those still to be decided say TBD. **Menu → Signed Sites → Intranet Hub** opens it
too. Its address is `crimson-site://hub/`, which no signed site can have. The system's signed packages vouch for it, and a new listing comes with an update.
To change what's installed, list sites in `browser/hub/` itself, as in step 3.

It can also be signed and given as a file, like any other site, to people who don't have the update.

To do that, on the computer whose Messenger key signs it:

1. Copy the folder out of the source, for example to `~/Documents/Hub`, and keep that copy.
2. Write notices in `index.html`, and see that the committee's contact in `publishing.html` is right. Words marked `<mark class="fill">` are still
   to be filled in, and `check` below looks for them.
3. List each site that's sent in. The fingerprint is the one its publisher told you, by some other way than the file came. The tool refuses a file
   signed with another key, or changed after it was signed.

   ```sh
   tools/intranet-hub.py ~/Documents/Hub add hall.crimsonsite --from "Mill Street Branch" --in party --fingerprint "1A2B 3C4D 5E6F 7A8B"
   ```

   The only part so far is `party`. The other four are placeholders that say TBD, open nothing and take no sites. To name one, add it to `SECTIONS` in the
   tool. A newer edition needs only `add` and its file. `remove` takes a site off, by
   its address, and `--no-copy` lists one too big to carry.
4. Run `tools/intranet-hub.py ~/Documents/Hub check`. It says what's missing or doesn't match.
5. Make a site from the folder, and a **New Edition…** after each change.

The listing names the organisation, not the person whose key signed. That person's Messenger name is still in the site's file, for whoever opens it.

## Whose it is

| What it says | What's known |
|---|---|
| Signed by you | It was signed with the key in your Messenger |
| Signed by *name*, who is in the members' directory | The committee's signed directory has that key, and the name is from there |
| Signed by somebody who goes by "*name*" | Only that one key signed it. The name is what they wrote. Compare the fingerprint with them, as in [Messenger](../MESSENGER.md) |

It also warns when the directory has that name with another key. The directory is Messenger's copy, whose signature Messenger checks when it takes it
in. A site whose pages, name or list of files were changed after it was signed is refused.

A signature says who published a site. It doesn't say that what's in it is true, or that the committee approved it.

## What a site can do

Pages, styles, pictures, fonts, sound and video from its own file. Other files, such as documents, can be saved.

Sound and video can be `.webm`, `.ogv`, `.mp4`, `.m4v`, `.ogg`, `.oga`, `.opus`, `.mp3`, `.m4a`, `.flac` or `.wav`. Captions are a `.vtt` file in a
`<track>`, and show from the start when it says `default`. WebKit's player can't read a site's file itself, so Crimson Online hands it out piece by piece on `127.0.0.1`,
which only this computer reaches, under a secret address that's new each time the browser runs (`src/media-door.vala`, `data/site-media.js`). It opens
when a site with sound or video is first shown.

It can't:

- run scripts, send forms or hold frames. Script files are left out when a site is made;
- load anything from the web, or call a server ahead of time. Links to the web are followed only when they're pressed;
- be looked for by pages of the web, which can't tell what sites are on the computer.

A site can have up to 2,000 files and 2 GB, so video and sound fit. A big site takes a while to sign and to take in, as every byte is checked, and
needs its size free on the disk. A USB stick formatted as FAT32 holds one too.

## What's in the file

A zip that stores its files as they are, so any program that opens zips can read one:

- `pages/`, the folder as it was, without hidden files, links to elsewhere and scripts.
- `site.json`: `Format` (1), `Site`, `Key` and `Signature`. `Site` is JSON as text: the site's number (`Id`), `Name`, `About`, `By`, when this edition was
  `Made`, and each file's `Path`, `Size` and `Sha256`. The signature (Ed25519) is of the line `Crimson Banner site 1` and that text.

A site's address, `crimson-site://` and 40 figures, is made of its publisher's key and its number (SHA-256, its first 160 bits). So whoever hands a site on,
its address proves which publisher it's from. An edition with no files is one its publisher took down. The format has it and Crimson Online
honours it. There's no button to make one, as by hand it would reach few.

**A new Messenger key means new addresses.** Readers have to be given the site again.

They're kept in `~/.local/share/redstaros/online-sites/`, readable only by their owner, as the files they came in. `mine.json` there has the folders your own
are made from.

## The code

| File | What |
|---|---|
| `src/site-model.vala` | the file, its signature, who's in the directory, and the folder they're in |
| `src/sites.vala` | showing, making, giving and taking in |
| `src/zip-read.vala` | reading a zip nobody has checked, shared with [extensions](EXTENSIONS.md) |
| `src/softkey.c` | the signing, through OpenSSL |
| `templates/homepage/` | the homepage template |
| `hub/` | the hub's pages, with its listing in `listing.json`. `$REDSTAR_ONLINE_HUB` shows another folder in its place |
| `../tools/intranet-hub.py` | checking a site and listing it in the hub |

A site's pages are shown under a content policy that allows only its own parts. WebKit calls a server named by `<link rel=preconnect>` in spite
of such a policy, so a tab that shows a site also has that turned off, and scripts in pages with it. It's told again whenever such a tab arrives
somewhere, as Back and Forward can bring up a process that missed the change.

`test/site-test.vala` checks the file, which edition stays, and that the template makes a whole site. `test/run-selftest.sh` makes a site full of ways to reach the web, and checks that none does.
`tools/test-intranet-hub.py` checks the hub's listing.
