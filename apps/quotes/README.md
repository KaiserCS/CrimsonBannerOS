# Daily Quotes

A quotation a day from the Marxist-Leninist tradition, in Software's Crimson Banner tab (`crimson-quotes`). It opens
when you sign in, on the day's leaf of a tear-off block, with who said it, the work it's from and the year.

## Using it

- **The day's quotation** is the same for everyone on the same date. Each of the 194 comes once before any comes
  again, and the same person never has two days running. Left open overnight, it turns the leaf itself.
- **The days before:** ← and → (or the keys at the top) turn back and forward again, and **Today** (Home) returns.
- **Copy** (Ctrl+C) takes the quotation with its author, work, year and address, or only the words you've selected.
- **Read the source** opens the page it's from in your browser.
- **Open when I sign in** is on once it's installed. Turning it off here is the same as turning off Daily Quotes in
  **Settings → Apps → Startup**. Escape closes the window.

Daily Quotes never goes online itself. Only **Read the source** does, by handing the page's address to your browser.
It keeps no record of what you've read.

## Daily Quotes on Start

Pin Daily Quotes to Start and right-click its tile to choose a size. Medium and Wide show the day's quotation and who
said it, and Large adds the date and the work. A quotation too long for the tile ends in an ellipsis: open Daily Quotes
to read the rest. Small shows only a quotation mark. Start reads the quotations this app installed, picks the day's as
the app does, and turns the leaf at midnight. Choose **Turn live tile off** for a plain icon.

## The quotations

They're in [`data/quotes.json`](data/quotes.json): the people, then each work with its year, the page it's on and the
quotations from it. Every one was found word for word on that page of the
[Marxists Internet Archive](https://www.marxists.org), a volunteer-run library. Sayings that couldn't be traced to a text
were left out, however well known.

- A quotation may begin or end partway through a sentence. It then gets a capital or a full stop. Nothing is left out
  in the middle.
- Wording, spelling and old terms are the translation's own.
- Titles are shortened where they're long. The year is when it was written, spoken or first published, and is left out for a text
  made of pieces from several years.
- The works belong to their authors, translators and publishers, under the terms on each page. They're quoted here
  briefly and with their source, and aren't covered by this program's licence.

To add one, put it under its work (or add the work, and the person if they're new), then run

```bash
apps/quotes/check-sources.py          # or with one person's key, such as: check-sources.py luxemburg
```

It fetches each page and reports any quotation that isn't there word for word. It goes online, so `./check.sh` and CI
leave it out. A change to the number of quotations changes which one falls on a day.

## Files

| File | What it holds |
|---|---|
| `/etc/xdg/autostart/crimson-quotes.desktop` | opens Daily Quotes at sign-in; part of the package |
| `/usr/share/crimson-quotes/quotes.json` | the quotations, for Start's live tile; part of the package |
| `~/.config/autostart/crimson-quotes.desktop` | written only when you turn that off, here or in Settings |

## Building

| File | What it is |
|---|---|
| `src/quotes.vala` | the quotations read from the file, their order and the day's choice; Start's tile is built with this file too |
| `src/signin.vala` | opening at sign-in, on and off |
| `src/window.vala`, `src/main.vala` | the window |
| `check-sources.py` | checks the quotations against their pages |
| `test/unit.vala` | the tests: the file, a whole round of days, copying, and opening at sign-in |

```bash
sudo pacman -S --needed vala gtk4 json-glib meson ninja
apps/quotes/build.sh && meson test -C apps/quotes/build --print-errorlogs
apps/quotes/build/crimson-quotes --date 2027-01-09     # as if it were that day
tools/publish-app.sh apps/quotes                       # build, sign and publish it to Software
```

`--screenshot FILE` draws the window to a PNG and closes, `--light` draws it light, and `--size 400x620` sets its size.
