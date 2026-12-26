# Site Builder

Make a [signed site](../../browser/SITES.md) for the intranet by typing on its pages. You don't need to know any HTML. It's in
Software's Crimson Banner tab (`crimson-sitebuilder`) and works offline. Signing needs Crimson Online and a name in Messenger.

## Using it

1. **Start a site.** Give it a name, and choose a homepage for a branch or committee, a bulletin or an empty page.
2. **Write on it.** Press any words on the page and type. The form on the right has the same words, and days, links and pictures.
   What's in grey italics is a hint, and readers never see it.
3. **Add a part** for each thing the page should have. **Add a page** makes another page, and the banner links to it.
4. **Try it** shows the pages as readers will see them, with links that work.
5. **Publish…** looks the site over and hands it to Crimson Online, which shows what it will sign and asks first. After a change, publish
   again for a new edition.

| Part | What it's for |
| --- | --- |
| Words | A heading and paragraphs |
| Next meeting | A day on a calendar leaf, the place, and a button |
| Notices | News that opens to show the rest |
| Dates | A short calendar |
| Decisions | What was decided and what comes of it |
| Papers | Documents to save and pages to read |
| Numbered list | An agenda, or how to do something |
| Who to ask | Which post to go to about what |
| Other sites | Signed sites and web pages |
| Picture | A photo or drawing, and what it shows |
| Sound | A recording to listen to, and what's said in it |
| Video | A film with captions, what it shows and what's said in it |

A part stands across the page or in one of two columns. **Name and colours** has the site's name, the banner's star and two colours,
each of which keeps white words readable.

In longer texts, leave an empty line between paragraphs. The keys under the box make bold words, lists and links. They write
`**bold**`, `- ` before a line and `[words](address)`, which you can type yourself too.

| Keys | Action |
| --- | --- |
| F6 | From the list to the page, to the form, and round again |
| Alt+Up, Alt+Down | Move the part |
| Ctrl+Z, Ctrl+Shift+Z | Undo, redo |
| Ctrl+E | Try it, and back to writing |
| Ctrl+Enter | Publish |
| Escape, on the page | Done with these words |

Everything the page does can be done from the list and the forms, so none of it needs a pointer.

## Before it goes out

Publish… lists what it found, and **Show** goes there. These have to be put right first: a link that goes nowhere, a picture that
doesn't say what it shows, sound or video without its words, an empty front page, a missing name, or more than a site can hold. It also points out empty parts, a meeting
that has passed, and what looks like an email address or a phone number. It can't find everything: **anybody who gets the site can read
all of it**, so read it through yourself.

- **Pictures** are drawn again at up to 1,600 pixels, without where and when they were taken.
- **Sound and video** are made again too, smaller and without what a phone writes in them: video as WebM (VP8 and Opus) at up to 1,280
  pixels and about 10 MB a minute at most, sound as Ogg (Opus), well under 1 MB a minute. A site can hold 2 GB, but a small one is easier to pass on. It takes about half as
  long as the film lasts on a computer with four cores. Films from phones need `gst-libav`, which comes with Crimson Banner OS.
- **Captions** are a `.srt` or `.vtt` file that a subtitle program made. Only their times and words are kept, and they fill in **What's
  said** when that's empty. Nothing plays until the reader starts it.
- **Documents** go as they are, and may say who wrote them.
- **What you take off** the pages is moved out of the site, into the hidden `.unused` folder, so that Undo can bring it back. It isn't
  published. Delete that folder when you no longer need it.

## The folder

A site is a folder in `Documents/Sites`, saved as you write, and it's an ordinary folder of web pages. Crimson Online's
**Make a Site…** takes it as it is.

| In it | What it is |
| --- | --- |
| `index.html` and the other pages, `style.css`, `stitch.svg` | the site, written again at each change. Changes made to these by hand are lost |
| `pictures/`, `media/`, `files/` | what you added |
| `.crimson-site.json` | what the pages are made from. Hidden, so it's never published. Keep it to be able to go on |
| `.unused/` | pictures, recordings and documents no page shows now |

Site Builder deletes only pages it wrote and moves only files it added. Other files you put in the folder stay, and are published
with the rest.

`.crimson-site.json` is JSON in UTF-8: `format` (`crimson-site-draft`), `version` (1), `name`, `about`, `cloth`, `accent`, `star`, and
`pages`. A page has its `file`, `title`, `menu` and `parts`. A part has its `kind`, its `place` (`left`, `right` or none), its fields
and its `entries`. The kinds and their fields are in [`src/kinds.vala`](src/kinds.vala). A higher `version` is refused.

## Limits

- Its own few words on the pages, such as "Homepage" and the months, are in English, and pages are marked as English.
- It doesn't take in pages made by other means.
- It doesn't write captions or what's said by itself, record, or cut a film.
- Sound and video play in Crimson Online from this version on. An earlier one shows the page, with a player that doesn't start, and refuses a site over 100 MB.
- It has been tried with a simulated pointer and keyboard. Orca and a real desktop are still to come ([roadmap](../../ROADMAP.md)).

## Building

```bash
sudo pacman -S --needed vala gtk4 webkitgtk-6.0 json-glib gst-plugins-good meson ninja
apps/sitebuilder/build.sh && meson test -C apps/sitebuilder/build     # build and test
apps/sitebuilder/test/run.sh                                          # type on a page in the real window (--here: on your screen)
apps/sitebuilder/build/crimson-sitebuilder --example                  # a made-up branch; its folder is deleted at the end
tools/publish-app.sh apps/sitebuilder                                 # build, sign and publish it to Software
```

| File | What it is |
| --- | --- |
| `src/kinds.vala` | the parts, and what's asked for each. The forms, the pages and the file all follow it |
| `src/model.vala` | the site, its folder and undo |
| `src/writer.vala`, `data/more.css` | the pages, in the look of the [homepage template](../../browser/templates/homepage/index.html), whose style sheet is built in |
| `src/review.vala` | the look over a site before it's published |
| `src/picture.vala`, `src/recording.vala`, `src/starts.vala` | adding a picture; sound, video and captions; what a new site starts with |
| `src/canvas.vala`, `data/edit.js`, `data/edit.css` | the page that's typed on, shut in as Crimson Online shuts a site in |
| `src/forms.vala`, `src/links.vala`, `src/bring.vala`, `src/publish.vala`, `src/window.vala`, `src/main.vala` | the forms, choosing a link, adding a recording, publishing, the window |
| `test/unit.vala`, `test/editing.vala` | tests of everything but the window, and of the window |
