# Extensions in Crimson Online

Crimson Online runs extensions written in the standard WebExtensions format that Safari, Firefox and Chrome share.
WebKitGTK can read that format but offers browsers no way to run it yet, so the runner is our own. It keeps to the
standard's names and behaviour, so that WebKit's can replace it later without changes to the extensions.

None ships with the system yet. What may be listed, and who reviews it, is for the committee head to decide. Anyone may
run their own in developer mode.

## Where they are

Each extension is a folder in `/usr/share/crimson-online/extensions/`, named in small letters, digits and hyphens. They
arrive with system updates. The browser never downloads one. A person turns one on in the menu, under **Extensions…**,
and then allows sites one at a time or all at once. Their own can be in any folder (see [developer mode](#developer-mode)).

| Kept in | What |
|---|---|
| `~/.config/redstaros/online-extensions.json` | which are on, the sites allowed, what was agreed to, and developer mode with its folders |
| `~/.local/share/redstaros/online-extensions/` | what each one stores. Removing it deletes this |

If a new version asks for more than was agreed to, it stays off until the person agrees again.

## What an extension can use

Manifest version 3 only. One that asks for a permission not listed here is refused, with the reason shown.

| Part | Available |
|---|---|
| Page scripts and styles | `content_scripts` with `matches`, `exclude_matches`, `all_frames` and `run_at` |
| Background | `service_worker`, `scripts` or `page`. It runs as an ordinary page that stays open, so `importScripts` isn't there |
| `runtime` | messages, `getURL`, `getManifest`, `openOptionsPage`, `onInstalled`, `onStartup`, `lastError` |
| `storage` | `local` and `session`. `sync` works but stays on the computer |
| `tabs` | `query`, `get`, `create`, `update`, `reload`, `remove`, `sendMessage` and three events |
| `scripting` | `executeScript` and `insertCSS`, in the page itself and the extension's own world |
| `action` | a popup, a badge, a title and `onClicked` |
| `alarms`, `i18n`, `permissions` | the usual calls. `permissions` can look but not ask |
| `declarativeNetRequest` | rules in the package that block or allow. Others are left out, and counted in the log |

Not available: ports (`runtime.connect`), `web_accessible_resources`, scripts in the page's own world, menus, cookies,
`webRequest`, native programs and code from the internet. Messages to a tab reach the page, not its frames.

## How they are kept apart

- Page scripts run in a WebKit script world of their own. The page and other extensions can't see them.
- An extension's own pages open only for that extension, at an address that changes every time the browser starts. They
  don't share the person's cookies, run code only from the package, and fetch only from allowed sites.
- Every request goes through the browser, which knows which extension and tab it came from without being told, and
  checks it against the manifest and the person's choices.
- Private windows have no extensions unless one is allowed there.

An allowed site is one the extension can fully read and change, passwords included. The walls limit where it can go.
They don't make a dishonest extension safe on a site it was given, so review comes first.

The code is in `src/ext-model.vala` (manifests, sites, choices and rules, without GTK), `src/extensions.vala` (the
runner), `src/extension-pages.vala` (its windows) and `data/ext-shim.js` (the API as scripts see it).

## Developer mode

At the end of the Extensions window, off by default. It needs no administrator and covers only that person's account.
Once it's on, **Load a folder…** takes any folder with a `manifest.json`.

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

The second way shows the extensions in that folder instead of the system's, and prints what their own pages log. Quit a running
browser first. Developer Tools work in the popup and settings through their context menu.

`test/extensions/` holds two for the tests. `notes` uses most of the API. `climber` tries to get past each wall, and the
self-test fails if any attempt succeeds. Add an attempt there with every new part of the API.
