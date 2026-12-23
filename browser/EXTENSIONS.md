# Extensions in Crimson Online

Crimson Online runs extensions written in the standard WebExtensions format that Safari, Firefox and Chrome share.
WebKitGTK can read that format but offers browsers no way to run it yet, so the runner is our own. It keeps to the
standard's names and behaviour, so that WebKit's can replace it later without changes to the extensions.

None ships with the system yet. What may be listed, and who reviews it, is for the committee head to decide. Anyone may
run their own in developer mode, and ones made for Firefox and Chrome with them.

## Where they are

Each extension is a folder in `/usr/share/crimson-online/extensions/`, named in small letters, digits and hyphens. They
arrive with system updates. The browser never downloads one. A person turns one on in the menu, under **Extensions…**,
and then allows sites one at a time or all at once. Their own can be in any folder (see [developer mode](#developer-mode)).

| Kept in | What |
|---|---|
| `~/.config/redstaros/online-extensions.json` | which are on, the sites allowed, what was agreed to, and developer mode with its folders |
| `~/.local/share/redstaros/online-extensions/` | what each one stores. Removing it deletes this |
| `~/.local/share/redstaros/online-extensions/packages/` | the ones opened from a file. Removing one deletes it |

If a new version asks for more than was agreed to, it stays off until the person agrees again.

## What an extension can use

Manifest version 3, and version 2 as Firefox still takes it. What it asks for that isn't here is listed before it's added,
and the calls are there but fail, saying so. One that can't do its job without the missing part (a proxy, a debugger) is refused.

| Part | Available |
|---|---|
| Page scripts and styles | `content_scripts` with `matches`, `exclude_matches`, `all_frames`, `run_at` and `world` |
| Background | `service_worker` (with `importScripts`), `scripts` or `page`. It runs as an ordinary page that stays open |
| `runtime` | messages, ports (`connect`), `getURL`, `getManifest`, `openOptionsPage`, `onInstalled`, `onStartup`, `lastError` |
| `storage` | `local` and `session`. `sync` works but stays on the computer. `managed` is empty |
| `tabs`, `windows` | `query`, `get`, `create`, `update`, `reload`, `remove`, `sendMessage`, `connect` and four events. `windows` can look |
| `scripting`, `userScripts` | run scripts and styles in the page itself, in either world, and keep a list of them. Version 2's `tabs.executeScript` and `contentScripts` too |
| `action` | a popup, a badge, a title and `onClicked`. Version 2's `browserAction` and `pageAction` are the same button |
| `contextMenus`, `menus` | entries in the menu over a page |
| `webNavigation`, `notifications`, `offscreen` | the page itself, not its frames. Notifications can't be clicked |
| `alarms`, `i18n`, `permissions` | the usual calls. `permissions.request` asks the person, once |
| `declarativeNetRequest` | rules that block or allow, from the package or added later. Others are left out, and counted in the log |
| `cookies` | those of the sites it's allowed on, and never a private window's. No `onChanged` |
| `webRequest` | stop a request, send it elsewhere or change the headers sent. What comes back can be looked at, not changed |
| `web_accessible_resources` | files for pages, and the extension's own pages in frames |

Not available: programs on the computer, downloads, bookmarks, history, keyboard shortcuts, a panel at the side, sign-in windows,
messages between extensions, `getBackgroundPage`, and code from the internet. Messages to a tab reach the page, not its frames.
`webRequest` doesn't see WebSockets.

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
| `src/ext-requests.vala`, `src/request-watch.c` | requests: the browser's side, and the side in the page's process |
| `src/extension-pages.vala` | its windows |
| `data/ext-shim.js` | the API as scripts see it |

## Developer mode

At the end of the Extensions window, off by default. It needs no administrator and covers only that person's account.
Once it's on, **Load a folder…** takes any folder with a `manifest.json`, and **Open a file…** takes what Firefox (`.xpi`)
and Chrome (`.crx`, `.zip`) use.

- A file is unpacked into the browser's own folder. Nothing checks who made it: the signature Firefox or Chrome would look at
  isn't checked. It isn't kept up to date either. Open a newer file to replace it, which asks first.
- An extension is told it's in the browser it was made for, in its own pages only. Many look, to choose how they work.

- The extension runs inside the same walls and asks for the same consent. The window marks it as not reviewed.
- **Reload** reads the folder again after a change. If it now asks for more, it waits until that's agreed to.
- **Inspect Background** opens the developer tools on its background page.
- Turning developer mode off stops all of them. Turning it on again brings them back as they were.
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

`test/extensions/` holds three for the tests. `notes` uses the common parts of the API. `visitor` is written the older way and uses
ports, frames, cookies and requests. `climber` tries to get past each wall, and the
self-test fails if any attempt succeeds. Add an attempt there with every new part of the API.
