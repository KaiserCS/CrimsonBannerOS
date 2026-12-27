# Turning back the dial

The scale under Crimson Online's address is also the day. Drag the needle back, and the tabs that were open then are listed under
it, to open again one at a time or all together.

## Using it

- Drag or click the scale under the address, press **Ctrl+Shift+H**, or choose **Menu → History → Turn Back the Dial**.
- The scale runs from the hour of the day's first tabs to now. A red mark is a time the tabs changed, and the needle stops at those.
- Click a tab in the list to open it, or to go to it if it's still open. A middle click opens it behind, and the dial stays.
- **Open All in a New Window** opens them in a window of their own. The tabs open now stay as they are.
- The arrows at the top of the list go to the day before and the day after.
- **Back to Now**, **Escape**, or clicking anywhere else leaves it.

| Key | |
| --- | --- |
| Left, Right | The change before, or after, on into the day before or after |
| Page Up, Page Down | An hour back, or on |
| Home, End | The day's first change, or its last |
| Down, Tab | Into the list |
| Enter | Open them all in a new window |

It brings back addresses, not what was typed in a page or how far down it was. A page that has changed since opens as it is now. For
one that shouldn't change or go away, there's the [Library](LIBRARY.md).

## What's remembered

The addresses and titles of the ordinary windows' tabs, each time they change (noted about two seconds after), for a week and at most
2,000 changes. They're in `~/.local/share/redstaros/online-dial.json`, which only the person's own account can read, and are never sent
anywhere. The file isn't encrypted, like the history.

- A private window has no dial, and nothing of it is remembered.
- With **Remember History** off, nothing more is remembered.
- **Clear History** deletes it. Clearing browsing history in Settings → Crimson Online takes out the same stretch of time as it does from the
  history (`shell/session/browserdata.vala`).
- What's older than a week goes when the browser starts and as it's used.
- An address over 4,096 bytes long, such as a page written into its own address, is left out.

## The file

```json
{"Format":1,"Pages":[["https://example.org/","Example"]],"Moments":[[1766500000,0]]}
```

Each moment is a time in seconds and the places of its tabs in `Pages`, counted from 0. A `null` page is one that was cleared.

## Checking it

`browser/test/dial-test.vala` (with `meson test`) checks what's remembered, for how long, and damaged files. The self-test
(`browser/test/run-selftest.sh`) turns the dial in the real browser. The [shell browser tests](../shell/test/browser-unit.vala)
check clearing from Settings.
