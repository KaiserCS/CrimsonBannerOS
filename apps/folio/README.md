# Folio

Read, comment on, fill in, sign, redact and arrange PDFs. It's in Software's Crimson Banner tab (`crimson-folio`), works
offline and needs no account.

## Using it

The keys at the top choose what to do with a PDF. The foot of the window has undo, the page, finding and zoom.

- **Read** shows the pages one under the other or two side by side. Beside them (F9) are small pages, the bookmarks or the
  comments. Words can be chosen and copied, also with the right button.
- **Comment** highlights, underlines or strikes through words, and puts notes, text, drawing, lines, arrows, boxes, ovals
  and stamps on a page. Click a mark to move or resize it, or to give it another colour. Double-click it to write about it
  or answer it. Shift keeps a line at a neat angle and a box square.
- **Fill and sign** fills in a PDF's form. Tab goes from field to field. Where there's no form, write or tick anywhere on
  the page. **Signature** takes one you draw, type or choose as a picture, kept for next time only if you ask.
- **Pages** shows them all. Drag them into order, or turn, duplicate, extract or delete those chosen. **Add** puts in other
  PDFs and pictures.
- **Redact** marks words or areas, or every place a word is found. Nothing is taken out until you press **Redact**.
- **More** prints, saves a smaller copy or one with its marks fixed in place, extracts and splits, saves pages as pictures or
  words as text, sets a password, and shows the details, such as the title and author.

From **Home**, open a PDF, combine several files into one, or make one from pictures or an empty page.

A PDF is saved only when you say so, and then as a whole: an interrupted save leaves the old file. Undo goes back 200 steps.

| Keys | Action |
| --- | --- |
| Ctrl+O, Ctrl+S, Ctrl+Shift+S, Ctrl+P, Ctrl+W | Open, save, save as, print, close |
| Ctrl+F, Ctrl+G, Ctrl+Shift+G | Find, the next, the one before |
| Ctrl+Z, Ctrl+Shift+Z | Undo, redo |
| Ctrl+C, Ctrl+A | Copy the words chosen, choose the page's words (or all pages, in Pages) |
| Ctrl+D, F9 | Bookmark the page, show or hide what's beside it |
| Page Up, Page Down, Home, End, Space | Go through the pages |
| Ctrl++, Ctrl+−, Ctrl+0, Ctrl+9, Ctrl+1 | Larger, smaller, as wide as the window, whole page, actual size |
| V, H, U, K, N, T, P, L, A, B, O, E | Choose, highlight, underline, strike through, note, text, pen, line, arrow, box, oval, rubber (in Comment) |
| T, M, X | Write, tick, cross (in Fill and sign) |
| Arrows, Delete, Enter | Move, delete or open the mark chosen; with Shift, move further |
| Alt+Left, Alt+Right | Move the chosen pages (in Pages) |
| F11, Escape | Full screen, and out of it |

Reading, finding, copying, forms, bookmarks and arranging pages work from the keyboard, and a screen reader is given the
words of the page being read. Placing a mark on a page needs a pointer, except on words chosen with Ctrl+A.

## What it doesn't do

- **Change the words a PDF was made with.** Text goes on top. Cover or redact what's wrong and write beside it, or change
  the document it was made from.
- **Read words out of a scan** (OCR). A scan can be read, marked and redacted by area, but its words can't be found.
- **Sign with a certificate.** Its signature looks like one on paper and doesn't prove who signed. Folio says whether a
  certificate signature already on a PDF still matches it, and warns before saving over one. It doesn't check whose
  certificate it is.
- **Run what's inside a PDF:** scripts, films, sound and XFA forms.

## Redaction

A page with something redacted is made again as a picture at 200 dots an inch, with black painted over what was marked. The
new PDF holds only that picture, so nothing can be uncovered, and words on that page can't be found or copied any more. The
file is put together afresh: attachments, scripts and older versions inside it are left out, and the title, author and other
details are cleared. Folio saves it as a new file and leaves the one you opened alone.

Read the result before passing it on. A comment, a bookmark, a form answer or another page may still say what you took out.

## Privacy and safety

- **Nothing is sent anywhere.** Folio has no network code. A link in a PDF opens in the browser only after you're shown where
  it goes.
- **A PDF can come from anyone,** so it's never read in Folio's own process. A separate reader draws the pages, and qpdf writes the
  files. Both run inside bubblewrap with no network, no environment and only a private copy of the document. Folio opens nothing
  if bubblewrap isn't there.
- **Working copies** are kept in `~/.cache/crimson-folio`, readable by you alone. They go when the window closes, or the
  next time Folio starts if it was killed.
- **Your name** isn't put on comments unless you give one, under More.
- **Kept signatures** are in `~/.local/share/crimson-folio/signatures`, readable by you alone. Delete one from the Signature menu.
- **What an author asks** (no printing, no copying) is shown under Details and left to you.

## How it's built

| File | What it has |
| --- | --- |
| `src/reader-main.vala` | The reader: Poppler, answering questions over a pipe. The only part that links it |
| `src/tools.vala` | Starts the reader and qpdf inside bubblewrap, and the working folder |
| `src/objects.vala`, `src/source.vala` | A file's objects as qpdf gives them (JSON), its pages, words, form and marks |
| `src/model.vala` | The document being worked on: pages, marks, answers, bookmarks and undo. The files under it never change |
| `src/drawing.vala` | How each mark looks, on the screen and in the file |
| `src/writer.vala`, `src/make.vala` | Saving, and pages made here: blank, from pictures, redacted |
| `src/view.vala`, `src/thumbs.vala`, `src/sidebar.vala` | The pages on the screen, large and small, and what's beside them |
| `src/document.vala`, `src/window.vala`, `src/dialogs.vala` | The window, its tools and its questions |

Marks are saved as ordinary PDF annotations with their own drawing. A `/CrimsonFolio` entry beside it keeps how ours were
made, so they can be changed again later. Other programs' marks are kept as they are until you change them.

```bash
apps/folio/build.sh && meson test -C apps/folio/build     # build and test
apps/folio/build/crimson-folio --example                  # a made-up handbook with a form; it's saved only where you say
tools/publish-app.sh apps/folio                           # build, sign and publish it to Software
```

It needs Vala, GTK 4, json-glib, poppler-glib, qpdf 11 or later and bubblewrap. On a developer's machine or container that
allows no user namespaces, `CRIMSON_FOLIO_SANDBOX=off` runs the reader and qpdf without bubblewrap. The tests do so by
themselves there and say so.
