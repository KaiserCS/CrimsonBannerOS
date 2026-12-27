# Cordon

The blocker that comes with Crimson Online, and the first extension that comes with the system. It's
[uBlock Origin](https://github.com/gorhill/uBlock) with our name, icon and a small part that fits it to this browser. Its
engine and its filter lists are theirs, unchanged, so what they fix reaches us with each new version we take.

On 23 December 2026 the owner chose this over a deeper fork. The name and icon are ours because theirs stand for what they
make and support.

On 26 December 2026 the owner decided that Cordon blocks by default in place of the blocker built on WebKit's own filters, in
Crimson Online and in [Theater Mode](../../apps/theater/README.md#the-web). See [As the blocker everyone starts with](#as-the-blocker-everyone-starts-with).

| File | What |
|---|---|
| `build.sh` | builds the extension's folder: `browser/blocker/build.sh OUT` |
| `make.py` | our changes. It stops if uBlock Origin has something else where a change goes |
| `layer.js` | what this browser can't do and Firefox can, added to uBlock Origin's own file for Firefox |
| `early.js` | has a site's scriptlets there before its first page is, added to its file that puts them in pages |
| `../src/cordon.vala` | what the browser asks and tells it as its own blocker |
| `../src/cordon-panel.vala` | its panel in the browser, in place of uBlock Origin's popup |
| `../src/cordon-sites.vala` | the sites a page reached, in that panel |
| `about.html`, `support.html`, `icon.svg` | our pages and icon |
| `../../packaging/arch/PKGBUILD` | the files it's made from, at fixed versions with their SHA-256. `build.sh` reads them from there |

The package `crimson-online` puts it in `/usr/share/crimson-online/extensions/blocker`. The folder's name is its id for good:
what people set in it is kept under that name.

## What differs from uBlock Origin

- The name in its pages and messages. Its wiki, its lists and its own messages about them keep theirs.
- About says who made it and what was changed. Support sends people to us. Its button for reporting a page is gone: that goes to
  uBlock Origin's makers, who don't support this version.
- Settings that can't work here are hidden or greyed out: pre-fetching, hyperlink auditing and uncloaking names.
- No keyboard shortcuts and no side panel, which Crimson Online doesn't offer to extensions.
- A page waits until the scriptlets for its site are registered. uBlock Origin puts them in the first page of a site once that has begun,
  which is too late here: YouTube's player had read its adverts by then, and waited on a black picture for what was blocked until
  the page was loaded again.

## Its panel

Its icon on the bar opens a panel of the browser's own for Cordon: what it did on the page, its switch for the site, the two ways to
hide something, and five things it may do there. So does **Open** in the Extensions button's list. What's switched there is kept for that site.

**Sites This Page Reaches** names each site the page asked for something:

- What it was for, where a list knows: adverts, tracking, or known to be harmful. "Not on the lists" means only that. Beside it is what
  was asked for, such as scripts or pictures.
- What came of it. Those the lists stopped say so.
- A switch to stop one here. It writes a filter such as `||example.org^$important,domain=news.example` under **My filters**, where it can be
  seen and changed, and covers all of that site's addresses on this one only. Letting one through again has the lists read again, which
  takes a moment. A page can stop working without a site it needs.

Sites can't be stopped from a private window, because which ones are is saved. To say what a site was for, the browser remembers a few of the
page's requests to each until the next page, in memory only, and asks Cordon's lists on this computer.

The panel asks Cordon what uBlock Origin's popup asks, in the same way, so the engine doesn't know the difference. For the list of sites it uses the engine's own modules. `make.py` checks
that all it asks for is still there. That popup has one thing the panel hasn't, rules for each site a page reaches. People who turn on
"I am an advanced user" in the settings get a button for it.

## What works

Tried on 23 December 2026 in the real browser, on a test page with one rule of each kind, over plain HTTP:

| Kind of rule | Works |
|---|---|
| Blocking requests, and sending them to a harmless stand-in | yes |
| Hiding parts of a page, by its own rules, general ones and `:has-text` | yes, in frames too |
| Scriptlets, and taking tracking words out of addresses (`removeparam`) | yes |
| The panel, the element picker, the settings | yes |
| Changing a page's HTML before it's read (`##^`, `replace=`) | no |
| Adding a content security policy (`csp=`, `permissions=`) | no |

WebKitGTK doesn't let a browser change what a site sends back, so the last two wait for it. The engine is told that it can't
filter HTML, and its lists have other rules for such browsers. `webRequest` doesn't see WebSockets either.

WebKit doesn't say what a request is for on sites without a secure connection. There Crimson Online guesses from the request
(`guess_type` in `src/ext-model.vala`), so a script with an address that doesn't end in `.js` can get past a rule for scripts.

YouTube turns the test computer away. On 25 December 2026 its scriptlets were tried on a stand-in with its address and its rules for
scripts: they come before the page's first script by a link, by a redirect and as the first page after the browser starts.

Not tried yet: YouTube itself and other big sites, long use, and slow computers. In the test, 300 small requests took 0.7 to 0.8 seconds
with it on.

## As the blocker everyone starts with

Cordon is on from the first start, on every site, in rooms and in private windows. That happens once, also for people who had the
browser before. If they take it off or change where it works, it stays that way. Someone who already had it on keeps the choices they made.

- **Block Ads and Trackers**, in the browser's menu and in Settings, stops Cordon altogether and starts it again. It keeps its settings.
- **Block on This Site**, in the same menu, and the switch at the top of its panel do the same thing. The browser keeps its own list of
  the sites where blocking is off as well, for the blocker that stands by. Sites that were on it before are told to Cordon once.
- **In a private window** nothing is written about a site: the switch for the site, **Always Hide** and the rules for each site can't be
  used there, and the other switches last until the browser closes. The scriptlets Cordon registers for a site are kept in memory only.

Two blockers at once get in each other's way: one stops a request that the other would have answered with a stand-in. So the
built-in one (`../src/filters.c`) stands by, and its lists are neither loaded nor fetched. It works where Cordon doesn't:

- when Cordon was taken off, isn't installed, or is allowed on single sites only
- in private windows, when Cordon isn't allowed there
- when Cordon has crashed four times, until the browser starts again
- when a new version of Cordon asks for more than was agreed to, until the person agrees

A page that opens as the browser starts waits for Cordon to be ready, five seconds at most. On the test computer, which draws without a graphics
card, the first page took about 3 seconds on the very first start and 1.7 on later ones, against 0.3 with the built-in blocker.
Pages after that took as long as before.

**Theater Mode** runs Cordon with the browser's own code (`../../apps/theater/src/cordon.vala`), from the first site opened there. It
follows what was chosen in Crimson Online. Both may be open at once, so it has a copy of Cordon's settings, filters and lists, taken
again whenever they have changed. There's no panel in Theater Mode: Cordon is set up at the desk.

## What it fetches

It fetches its lists when it starts for the first time and then every few days, as uBlock
Origin does, from `ublockorigin.github.io`, `cdn.jsdelivr.net`, `pgl.yoyo.org`, `publicsuffix.org`, `raw.githubusercontent.com`,
`malware-filter.gitlab.io` and their mirrors. They see the computer's address and which list was asked for, and get nothing about
the pages a person opens. Without a network it uses the lists in the package, which is all but Peter Lowe's. **Auto-update filter lists**, under Filter lists in
its settings, turns this off, and so does turning off **Block Ads and Trackers**.

## Taking a new version

1. In `packaging/arch/PKGBUILD` set `_ublock` to the commit of the new release's tag, and `_lists` and `_listsmain` to the newest
   commits of `gh-pages` and `master` in [uAssets](https://github.com/uBlockOrigin/uAssets). Put in the new SHA-256 of each file.
   Correct the version and date in the comment above them.
2. Read what changed upstream since the last one, above all in `platform/` and in what it asks for in its manifest.
3. Run `browser/blocker/build.sh /tmp/cordon/blocker`. If `make.py` stops, look at what it names and correct the change.
4. Try it: `REDSTAR_ONLINE_EXTENSIONS=/tmp/cordon redstar-online`. Look at the panel, the picker, every page of its settings, and a
   few sites.

Do this before each release, and at once for a security fix. If uBlock Origin ever stops, this is a complete copy to go on from.

## Licence

GPL-3.0-or-later, as uBlock Origin is, copyright Raymond Hill and contributors. Of the lists in the package, uAssets' own are GPL-3.0,
EasyList and EasyPrivacy GPL-3.0-or-later or CC BY-SA 3.0-or-later, URLhaus's filter CC0 and MIT, and Mozilla's Public Suffix List
MPL-2.0. Peter Lowe's list isn't in the package: his site's licence doesn't let anyone pass his work on for money, so Cordon
fetches it from him, as the built-in blocker does.
