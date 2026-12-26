# Extensions in Crimson Online

Crimson Online runs extensions written in the standard WebExtensions format that Safari, Firefox and Chrome share.
WebKitGTK can read that format but offers browsers no way to run it yet, so the runner is our own. It keeps to the
standard's names and behaviour, so that WebKit's can replace it later without changes to the extensions.

The [store](#the-store) offers ones made for Firefox that were tried here and ran without faults. One ships with the
system: [Cordon](blocker/README.md), a blocker made from uBlock Origin, off until a person adds it. Nobody has reviewed the
code of those listed or of uBlock Origin: who does is for the committee head to decide. Anyone may
run their own in developer mode, and any made for Firefox and Chrome with them.

## Where they are

Each extension is a folder in `/usr/share/crimson-online/extensions/`, named in small letters, digits and hyphens. They
arrive with system updates. The browser downloads one only when a person asks for it in the store, and then keeps it
[up to date from Mozilla](#newer-versions). A person turns one on in the menu, under **Extensions…**,
and then allows sites one at a time or all at once. Their own can be in any folder (see [developer mode](#developer-mode)).

Each that opens something has a small icon on the bar, next to the Extensions button: in colour where it works, and grey and faint where it
isn't allowed or has nothing to do. Resting on one says which. A right click, or Shift+F10, shows what it may do here. The pin
in the list keeps an icon off the bar. There are five at most, fewer in a small window, and the list always has them all.

What an extension does by a key is listed under it in the Extensions window. Press a key there to choose another, Backspace to
have none, or Escape to leave it. A key that the browser, another extension, or typing and copying already uses can't be
chosen, and an extension that suggests one has none until the person picks (Bitwarden's Ctrl+Shift+L is our Library's).

| Kept in | What |
|---|---|
| `~/.config/redstaros/online-extensions.json` | which are on, the sites allowed, icons kept off the bar, what was agreed to, keys chosen, developer mode with its folders, and whether and when Mozilla was asked for newer versions |
| `~/.local/share/redstaros/online-extensions/` | what each one stores. Removing it deletes this |
| `~/.local/share/redstaros/online-extensions/packages/` | the ones from the store or opened from a file. Removing one deletes it |

If a new version asks for more than was agreed to, it stays off until the person agrees again. One that Mozilla has isn't put in
before that, so the older goes on. The same goes when a new version
of the browser can do something the extension always asked for: it then says so and waits.

## What an extension can use

Manifest version 3, and version 2 as Firefox still takes it. What it asks for that isn't here is listed before it's added,
and the calls are there but fail, saying so. One that can't do its job without the missing part (a proxy, a debugger) is refused.

| Part | Available |
|---|---|
| Page scripts and styles | `content_scripts` with `matches`, `exclude_matches`, `all_frames`, `run_at` and `world` |
| Background | `service_worker` (with `importScripts`), `scripts` or `page`. It runs as an ordinary page that stays open |
| `runtime` | messages, ports (`connect`), `getURL`, `getManifest`, `openOptionsPage`, `onInstalled`, `onStartup`, `lastError` |
| `storage` | `local` and `session`. `sync` works but stays on the computer. `managed` is empty |
| `tabs`, `windows` | `query`, `get`, `create`, `update`, `reload`, `remove`, `move`, `highlight`, `getZoom`, `captureVisibleTab`, `sendMessage` and `connect` (to a frame too, by `frameId`) and four events. `windows` can look, and `create` a popup |
| `scripting`, `userScripts` | run scripts and styles in the page itself, in either world, and keep a list of them. Version 2's `tabs.executeScript` and `contentScripts` too |
| `action` | a popup, a badge, a title and `onClicked`. Version 2's `browserAction` and `pageAction` are the same button |
| `commands` | keys, chosen by the person. Those for a sidebar are left out |
| `contextMenus`, `menus` | entries in the menu over a page |
| `identity` | `launchWebAuthFlow`, in a window that always shows whose page it is, and `getRedirectURL` as Firefox has it |
| `history`, `browsingData` | add a page, take one out or clear all, and clear the cache. Nothing can be read, and nothing else cleared |
| `nativeMessaging` | `connectNative` and `sendNativeMessage`, to [programs on the computer](#programs-on-the-computer) |
| `idle` | whether the screen is locked. It never says a person is away from the keyboard |
| `webNavigation`, `notifications`, `offscreen` | the page itself, not its frames. Notifications can't be clicked |
| `alarms`, `i18n`, `permissions` | the usual calls. The background keeps the alarms, whichever page sets them. `permissions.request` asks the person, once |
| `data_collection_permissions` | what it says it [sends out](#what-it-sends-out), asked about and taken back by Firefox's names |
| `declarativeNetRequest` | rules that block or allow, from the package or added later. Others are left out, and counted in the log |
| `cookies` | those of the sites it's allowed on, and never a private window's or a [room](ROOMS.md)'s. No `onChanged` |
| `webRequest` | stop a request, send it elsewhere or change the headers sent. What comes back can be looked at, not changed |
| `web_accessible_resources` | files for pages, and the extension's own pages in frames |

Not available: downloads, bookmarks, reading the history, a panel at the side, the browser's own colours
(`theme`), messages between extensions, `getBackgroundPage`, and code from the internet.
Styles (`tabs.insertCSS`, `scripting.insertCSS`) can go over a frame, named by the `frameId` its own message came with. Two frames at
the same address count as one. `webRequest` doesn't see WebSockets. On sites without a secure connection it guesses what a request
is for from its address and what it accepts, as WebKit doesn't say. `filterResponseData` isn't there at all, so those that can do
without it know.

### Programs on the computer

On 25 December 2026 the owner decided that any extension may ask to use programs, once the person agrees. It works as in Firefox. A
program leaves a small file in `~/.mozilla/native-messaging-hosts/` or `/usr/lib/mozilla/native-messaging-hosts/`, which names the
extensions that may start it by their names at Mozilla. Ones made for Chrome have no such name, so they can't.

- The extension can start only programs that name it, and can't say with what else to start them. Scripts in pages can't at all.
- A program isn't held by the browser's walls: it can do whatever the person can. The consent says so.
- Anyone can write any name in a manifest. One from the store is the very file we listed, but one opened in developer mode could
  pass for another and be let in by its program. Firefox has Mozilla's signature against that, which we don't check.
- A program is asked to end with the extension, and made to three seconds later.

For Bitwarden's fingerprint unlock, turn on browser integration in its desktop app. The app writes its file only where there's a
`~/.mozilla` folder, so without Firefox make that folder first.

## What it sends out

Extensions made for Firefox say in their manifest what they send to their maker or to others: which pages are opened, what's
typed into a search, and so on. What one always sends is in the consent before it's added. What it may ask to send later is
asked about then, and is listed under it in the Extensions window, where each can be allowed or taken back at any time.

This is the extension's own word. The browser tells it what the person chose, and honest ones keep to it, but it can't see what's in
a request. Older extensions and those made for Chrome say nothing about it.

## How they are kept apart

- Page scripts run in a WebKit script world of their own. The page and other extensions can't see them.
- An extension's own pages open only for that extension, at an address that changes every time the browser starts. They
  don't share the person's cookies, run code only from the package, and fetch only from allowed sites.
- An extension's page in a frame of somebody's page shares that page's process, so it can do only what the extension's
  script there can. It asks with a key made for that one document, which the page around it can't read.
- Cookies and requests are each asked about alone before an extension is added. Both follow the sites it's allowed on: a
  request is shown to it only if the person let it on the page and its manifest names where the request goes.
- `webRequest` works through a small part of the browser that WebKit runs beside each page (`src/request-watch.c`). It
  holds a request while the browser asks the extension. If no answer comes in four seconds, the request goes ahead: a
  blocker that hangs blocks nothing. While no extension watches requests, it asks nothing.
- A site's strict rules (its Content-Security-Policy) stop styles and `import()` that an extension puts in the page. For those the
  runner adds the same style or the extension's own file another way, for the extension's script only. The page's rules stay as
  they were for everything else, and an extension's frame or picture there is still stopped.
- Those rules may also turn away a script file that an extension adds among the page's own, as YouTube's do. Other browsers let it by.
  The runner then runs that file there itself, only if the manifest opens it to that page (`web_accessible_resources`). Modules, and
  scripts added this way in a frame, stay turned away.
- A script can be run in a frame only at a site the person allowed. The page can't see that it was asked for.
- A sign-in window tells the extension one thing: the address the service sent the person back to, and only if it's the extension's
  own. That address is made from its name at Mozilla, and is never fetched.
- Every request goes through the browser, which knows which extension and tab it came from without being told, and
  checks it against the manifest and the person's choices.
- Private windows have no extensions unless one is allowed there.

An allowed site is one the extension can fully read and change, passwords included. The walls limit where it can go.
They don't make a dishonest extension safe on a site it was given, so review comes first.

| Code | What it does |
|---|---|
| `src/ext-model.vala` | manifests, sites, choices and rules, without GTK |
| `src/ext-package.vala` | reading `.xpi`, `.crx` and `.zip` files, without GTK |
| `src/extensions.vala` | the runner |
| `src/ext-ports.vala`, `src/ext-cookies.vala` | lines held open between scripts, and cookies |
| `src/ext-frames.vala`, `src/ext-shortcuts.vala` | messages and scripts for frames, and keys (without GTK) |
| `src/ext-programs.vala` | programs on the computer, without GTK |
| `src/ext-extras.vala`, `src/ext-signin.vala` | keys, history, cache and the lock as extensions see them, and the sign-in window |
| `src/ext-requests.vala`, `src/request-watch.c` | requests: the browser's side, and the side in the page's process |
| `src/extension-pages.vala` | its windows |
| `src/cordon-panel.vala` | Cordon's panel |
| `src/ext-catalogue.vala`, `data/catalogue.json` | the store's list, without GTK |
| `src/ext-shop.vala` | fetching one from the store, adding it, and keeping it up to date |
| `src/ext-updates.vala` | reading what Mozilla says is newer, without GTK |
| `src/pages.vala`, `data/shop.js`, `data/icons/` | the store's page |
| `data/ext-shim.js` | the API as scripts see it |
| `blocker/` | [Cordon](blocker/README.md): how it's made from uBlock Origin |

## The store

A page of the browser's own, `redstar:extensions`, linked from the home page and the menu. Its list is part of the
browser, so looking through it asks nobody anything and works offline.

- **Add** fetches the extension from `addons.mozilla.org`, without cookies. Mozilla sees the computer's address and which
  file was asked for. We pass no copies on.
- The list names one version, its size and its SHA-256. A file that differs in any way isn't used. That's the version tried here,
  and the one a person agrees to. If Mozilla has a newer one, it follows at once.
- It then asks for the same consent as any other, and where the extension may work, as adding Cordon does. Only the experimental ones need
  developer mode.
- Free software comes first and can be shown alone. The licence is the one its maker states at Mozilla. Nobody has checked it.

### Newer versions

On 26 December 2026 the owner decided that extensions get their updates directly from Mozilla, so that a fault fixed there is
fixed here without waiting for a new version of the browser. Once a day, while the browser is open, it asks Mozilla about each and
puts in what's newer.

- It asks `versioncheck.addons.mozilla.org`, as Firefox does, without cookies. Mozilla sees the computer's address and which
  extensions are asked about, one by one.
- A file is used only from `addons.mozilla.org`, only if it has the SHA-256 that Mozilla named, and never if it's older. The signature inside it isn't checked:
  what vouches for it is the secure connection to Mozilla.
- Newer versions weren't tried here. One may work less well than the version in the list.
- One that asks for more than the person agreed to, or that can't be used here, isn't put in. The older one goes on, and the store
  and the Extensions window offer **Update**.
- **Update extensions from Mozilla**, in the Extensions window, turns this off. **Check for Updates** there asks at once.
- Several say they need a later Firefox than the runner passes for (140), yet ran here. So Mozilla is asked for the newest, whichever Firefox it's for.
- If Mozilla takes an extension down, nothing here says so or turns it off. Firefox has a list for that, which isn't read.

| Which | Updated by |
|---|---|
| from the store, the experimental ones too | Mozilla |
| an `.xpi` that has Mozilla's signature in it and names no other place for updates | Mozilla, while developer mode is on |
| an `.xpi` whose maker gives out updates (`update_url`), or without a signature | the person, with a newer file. Mozilla's could be another edition |
| a `.crx` or `.zip` made for Chrome | the person: they aren't at Mozilla |
| a folder of the person's own | the person. It's never written to |
| [Cordon](blocker/README.md) | the system's updates, as it's our own build of uBlock Origin. It fetches its lists itself |

Only the browser's own pages can use its keys (`redstar:get?…`, `redstar:pin?…`), and only when pressed. A web page that opens
such an address gets nothing.

### What may be listed

On 23 December 2026 the owner asked for the ones that ran without faults. Of the 119 tried that day, 81 did. 43 of them
are listed for everyone. Left out are:

- ones tried only as made for Chrome, whose store keeps no fixed address for one version;
- ones whose main work needed what wasn't here: a program on the computer, saving files, a proxy, a search engine or theme of
  their own, or a panel in the developer tools;
- AdBlocker Ultimate, DuckDuckGo and Ghostery, which started without faults but weren't seen to block anything on the test page.

Running without faults means that it loaded, its popup and settings opened, a page opened with it on, and it logged no errors
of its own. It doesn't mean that every part works or that it's safe.

### Experimental ones

The same day the owner asked for more in developer mode. While that's on, the store also lists 10 that have known faults or limits
but were seen at their main job: Absolute Enable Right Click & Copy, Adblock Plus, Bitwarden, Dark Background and Light Text,
Dark Reader, JSON Lite, Link Gopher, Stylebot, Stylus and Web Developer.

On 25 December 2026 the owner asked what each needs to work fully. Most of it was the runner's to add:

| Extension | What it lacked, there now | What's still missing |
|---|---|---|
| Absolute Enable Right Click & Copy | nothing: both its modes work, in frames too | |
| Adblock Plus | its settings in a tab | blocking by what a server answers, which WebKit doesn't offer |
| Bitwarden | filling in frames, keys, `idle`, its desktop app, `Symbol.dispose` (without it, signing in stopped after the two-step code), alarms set from its popup | a fingerprint reader to try it with. Signing in was tried with an authenticator app, on a server of our own. Its suggestions inside boxes are a frame, which strict sites stop |
| Dark Background and Light Text | keys, strict sites | |
| Dark Reader | keys, strict sites, frames | the browser's own colours, left to the desktop. It's off by default there |
| JSON Lite | nothing: a file of 30,000 rows opens | |
| Link Gopher | its list in a tab | |
| Return YouTube Dislike | the sign-in window, its scripts among YouTube's own, asking to send data | signing in to it wasn't tried. It shows no counts until it's let send out which videos are opened |
| Stylebot | keys, strict sites, `import()`, its command-line tool (not tried) | its code editor on strict sites, a frame. Syncing needs an account |
| Stylus | its manager and editor in tabs, keys, strict sites | |
| Unhook | nothing: it hides the videos at the side | its other choices weren't tried |
| Web Developer | clearing the history and the cache, its lists in a tab | most of its many tools weren't tried |

They stay experimental until the owner says otherwise.

- In `data/catalogue.json` an entry with a `fault` is experimental. The fault is said in the store, before it's added and in the
  Extensions window.
- They need developer mode and stop when it's turned off, like the person's own.
- They come last, are marked on their covers, and can be shown alone.
- Tried and left out, as their main job wasn't seen to work: AdGuard, AdBlocker Ultimate, DuckDuckGo, Ghostery, CanvasBlocker, ColorZilla,
  DeepL, JSONView, LeechBlock, Read Aloud, Redirector, RSSPreview, Skip Redirect, User-Agent Switcher, Vimium, Web Archives and
  screenshot tools. That was before keys, frames and `tabs.captureVisibleTab` were here, so some may do better now.
- Return YouTube Dislike and Unhook are listed too, at the owner's request. Both were seen at their main job on YouTube on
  25 December 2026.

One moves to the list for everyone when its `fault` is taken out, once it runs without any.

### Adding to the list

To add one or take a newer version, try it first in developer mode as above. Then put it in `data/catalogue.json` with your own
words for what it does, saying so if it needs an account or sends away what the person does. `tools/catalogue.py ID` fills in the
newest version, size, checksum and icon, and without an ID says which are behind. The list decides only what's added first, but
keep it recent: it's what was tried.

### Its covers

Each cover has the extension's icon, two of its colours, its kind, and its rating and number of users at Mozilla on the day the
list was last brought up to date. All of it is part of the browser. The icons in `data/icons/` come from the packages of the
free ones, under each one's own licence as the list gives it, and stay their makers' marks. We may not pass on the icons of
the rest, so those have a letter in the icon's colours until the extension is added and brings its own.

## Developer mode

At the end of the Extensions window, off by default. It needs no administrator and covers only that person's account.
Once it's on, **Load a folder…** takes any folder with a `manifest.json`, and **Open a file…** takes what Firefox (`.xpi`)
and Chrome (`.crx`, `.zip`) use.

- A file is unpacked into the browser's own folder. Nothing checks who made it: the signature Firefox or Chrome would look at
  isn't checked. Those signed by Mozilla are [kept up to date](#newer-versions). For the rest, open a newer file to replace it, which asks first.
- An extension is told it's in the browser it was made for, in its own pages only. Many look, to choose how they work.

- The extension runs inside the same walls and asks for the same consent. The window marks it as not reviewed.
- **Reload** reads the folder again after a change. If it now asks for more, it waits until that's agreed to.
- **Inspect Background** opens the developer tools on its background page.
- The store lists [experimental ones](#experimental-ones) too.
- Turning developer mode off stops all of these, but not the rest from the store. Turning it on again brings them back as they were.
- **Remove** deletes what the extension stored. The folder is left alone.

An extension in a folder can be changed by anything that can write there. Keep the folder somewhere private.

## Writing and testing one

Use developer mode, or start the browser on a whole folder of extensions:

```sh
REDSTAR_ONLINE_EXTENSIONS=/path/to/a/folder/of/extensions redstar-online
```

From a build that isn't installed, set `REDSTAR_ONLINE_MODULES` to its build folder as well, or extensions can't watch requests.

The second way shows the extensions in that folder instead of the system's, and prints what their own pages log. Quit a running
browser first. Developer Tools work in the popup and settings through their context menu.

`test/extensions/` holds five for the tests. `blocker` stands in for Cordon, whose id it has: it checks styles in frames and that the
built-in blocker makes way. `notes` uses the common parts of the API. `visitor` is written the older way and uses
ports, frames, cookies and requests. `traveller` goes where others don't: frames, strict pages, tabs, keys, programs and signing in. `climber` tries to get past each wall, and the
self-test fails if any attempt succeeds. Add an attempt there with every new part of the API.
