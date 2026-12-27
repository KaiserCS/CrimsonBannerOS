# Theater Mode

Theater Mode fills a television with the films, shows, music and pictures on this computer, and with the websites you
choose. You work it from the couch with a remote, a keyboard's arrows or a gamepad. It does the job Kodi does, and its
wall of websites follows Jolicloud, the web desktop of the late Joli OS.

It's in Software's Crimson Banner tab (`crimson-theater`) and in Start once installed. It opens over the whole screen.
**F11** puts it in a window. **Settings → Open Theater Mode when I sign in** suits a computer that lives under a
television.

## Getting around

| | Keyboard or remote | Gamepad |
| --- | --- | --- |
| Move | arrows | direction pad or left stick |
| Open, play | Enter | A |
| Back, then the places along the top | Esc, Back | B |
| Options for what's chosen | Menu, F10 | Menu (☰) |
| Next and previous place; a film's or song's neighbours; a DVD's chapters | Page Up, Page Down, the media keys | LB, RB |
| Pause and play | Space, Play | X |
| Search | `/`, Search | Y, View |
| Home | Home | Guide |

The on-screen keyboard has [keys of its own](#typing).

Infrared and HDMI-CEC remotes work when the system presents them as a keyboard. The mouse works throughout.

The marquee at the top names what you point at, so posters need no captions. It goes out while a film plays. The wall
round it takes its light from the chosen picture, and the panes over it are the desktop's glass, in the tint and
opacity set in Settings.

## Typing

An on-screen keyboard comes up wherever there's something to type: a search, an address, or a box on a web page. The
arrows go from key to key, starting in the middle, and Enter types. Going past one end of a row comes out at the other.

- **Whole answers are offered above the keys** when you search or type an address: titles and artists in your library,
  the sites on your wall, those in the directory, and your bookmarks. They come from this computer; nothing you type is
  sent anywhere until you finish, and nothing typed into a web page is kept.
- **The keys suit the box.** An email has `@`, an address has `/` and `.org`, and numbers and dates have a number pad.
  **áé** has accented letters and **!?#** the other signs. Shift pressed once makes one capital, twice keeps them on.
- **‹** and **›** move through what's typed, to change something in the middle. **Clear** takes all of it away.
- **A password shows as dots** until you press **Show**.
- **Next** goes on to the form's next box, as from a name to its password.

| | Keyboard or remote | Gamepad |
| --- | --- | --- |
| Finish | Menu, F10 | Menu (☰) |
| Give up | Esc, Back | B |
| Move through what's typed | Page Up, Page Down | LB, RB |
| Delete, space | Backspace, Space | X, Y |

A real keyboard types into it too, with Home, End and Delete, and Shift+Enter for a new line. On a web page it also comes
up when a mouse clicks a box, when pressing a button puts the page's focus in one, and with the first letter typed on a
real keyboard when a page has a box ready.

## Films and shows

Theater Mode reads your Videos folder and any others you add under **Settings → Folders for films and shows**. It
understands the names media centers use:

- `Metropolis (1927).mkv`, or any name in a folder called `Metropolis (1927)`
- `Show Name/Season 1/Show Name S01E02 The Title.mkv`, or `1x02`

If Kodi, Jellyfin or another program has left `.nfo` files, `poster.jpg`, `fanart.jpg` or `film name-poster.jpg` beside
the files, Theater Mode uses them for titles, plots and pictures. A film without a poster gets a lettered card. Other
videos, such as your own recordings, are under **Other videos**. Theater Mode writes nothing to these folders and looks
nothing up online.

A film stopped partway is under **Carry on**. Video keeps the same list, so either can
carry on where the other stopped. The next episode follows by itself.

### DVDs

A DVD put in the drive is at the top of **Home**, under **In the drive**. It opens on its own menu, which the arrows and
Enter work. During the film, Page Up and Page Down go between chapters, and Menu has **Disc menu**, the languages and
subtitles, and **Take the disc out**. DVDs kept in your films' folders, as `.iso` images or as folders with `VIDEO_TS` in
them, are among your films. Theater Mode doesn't keep your place in a DVD. Finding the one in the drive takes `udisks2`.

Most DVDs sold in shops are copy-protected. `libdvdcss`, which is installed with Theater Mode, reads them. Some countries
restrict such software, the United States among them.

Music comes from your Music folder, an album for each folder, and pictures from your Pictures folder.

## The web

**Web** holds a wall of websites, each a key. **Add a site** has a directory that says what each site is and who runs
it, your bookmarks from Crimson Online, and a place to type any other address.

A key carries the site's own picture. Until that comes, or when a site has none, it has a letter.

A site opens over the whole screen with a cursor, which the arrows move: a tap is a small step, and holding one crosses
the screen in about a second. What Enter would press has a ring round it, and past the top or the foot the page scrolls.
**Settings → Arrows on web pages**, or a page's options, has the arrows go from link to link instead. Pressing a box to
type in brings up the [keyboard](#typing), which names the site you're typing on. The gamepad's left stick moves the cursor too, and its right
stick scrolls. A press that starts a video, with its sound on, also has it fill the screen, as does pressing one that's playing; Back makes it small
again, and a page's options have **Fill the screen with the video**. Then left and right skip ten seconds and Enter pauses.

Going **Back** from a site's first page, or pressing **Home**, returns to the wall and leaves the site open under **Open now**. A site's
options have its address, the size of its text and pictures (150% to begin with), and **Open in Crimson Online** for
whatever needs a desk. Crimson Online passes a page with a video the other way, with **Play in Theater Mode**
(`crimson-theater --site ADDRESS`). Theater Mode keeps sign-ins of its own.

Some things don't work from the couch:

- Services that need DRM, such as Netflix. WebKitGTK has no Widevine, as in Crimson Online.
- Downloads, sending files, and sites that ask for the camera, microphone, location or notifications. All are refused.
- A part of a page that belongs to another site, such as an embedded player, can't be moved around in. Pressing it opens
  it by itself.

[Cordon](../../browser/blocker/README.md), the blocker that comes with Crimson Online, works here too, with the filters and settings you
gave it there and off on the same sites. It starts with the first site you open, which takes a few seconds longer for it. A page that's
on its lists isn't opened. Without Crimson Online, or if you took Cordon off there, the simpler blocker built on WebKit's filters works.

## What leaves the computer, and when

- **The sites you open.**
- **The sites on your wall, for their pictures**, when you open **Web** or add one. Each is asked once for its first page
  and the picture that page names, without cookies, and again after three days if it had none. **Settings → Ask sites
  for their pictures** turns this off.
- **The ad blocker's lists**, after you open the first site and when they're some days old. [Cordon's page](../../browser/blocker/README.md#what-it-fetches)
  says where from. This follows Crimson Online's setting: with **Block Ads and Trackers** off there, Theater Mode doesn't block or fetch lists either.

There's no telemetry, no account and no history of the pages you visit. Cookies and sign-ins are Theater Mode's own,
apart from Crimson Online's, so signing out of one doesn't sign you out of the other. Local films, shows, music and
pictures never cause a request.

## Files

| Path | Holds |
| --- | --- |
| `~/.config/redstaros/theater.json` | the folders you added, the wall, the page size and how the arrows work on pages |
| `~/.config/redstaros/video.json` | where films were stopped, shared with Video |
| `~/.config/redstaros/browser-data.json` | Crimson Online's bookmarks and settings, only read |
| `~/.local/share/redstaros/theater` | the sites' cookies and storage |
| `~/.config/redstaros/online-extensions.json` | whether Cordon is on in Crimson Online, only read |
| `~/.local/share/redstaros/theater-extensions` | Cordon's settings and lists, copied from Crimson Online's when those change |
| `~/.cache/redstaros/theater` | the sites' cache and pictures, and the ad blocker's lists |
| `~/.config/autostart/crimson-theater.desktop` | there while it opens at sign-in |

## Building and testing

`./build.sh` builds it into `build/`. It's compiled with parts of the tree: the theme (`crimson-gtk/`), Video's player
and Music's media keys (`utilities/src/videoplayer.vala`, `dvdplayer.vala`, `dvd.vala`, `mpris.vala`), and Crimson Online's ad blockers
with the part that runs extensions (`browser/src`). To try Cordon from a build, `REDSTAR_ONLINE_EXTENSIONS` is the folder that `browser/blocker/build.sh` made it in,
and `REDSTAR_ONLINE_MODULES` is `browser/build`.

```sh
meson setup apps/theater/build-model apps/theater -Dapp=false   # the model alone, without GTK
meson test -C apps/theater/build                                # and couch.js in a real page, when there's a display
apps/theater/test/navigate.sh                                   # the walls gone round, inside redstar-comp
apps/theater/build/crimson-theater --sample home                # an example library; nothing is read or saved
./check.sh --app theater                                        # all of it
```

| Source | What it does |
| --- | --- |
| `src/library.vala`, `src/store.vala`, `src/remote.vala` | names, `.nfo` files, the choices kept, and buttons as actions; no GTK |
| `src/room.vala`, `src/light.vala` | the wall lit by what's chosen, how light it may get, and what's seen through a list's glass |
| `src/marquee.vala`, `src/wall.vala`, `src/look.vala` | the marquee, tiles and rows, and sizes in 1/1080ths of the screen's height |
| `src/pages.vala`, `src/window.vala` | each place's page, and moving, playing and gamepads |
| `src/pictures.vala`, `src/icons.vala` | the pictures on the sites' keys: which a page names, asking for them, and drawing the key |
| `src/keyboard.vala`, `src/keys.vala` | the on-screen keyboard, and its keys, editing and offers without GTK |
| `src/couch.vala`, `data/couch.js` | the websites, and moving around inside a page |
| `src/cordon.vala` | Cordon here: the tabs and windows that the browser's code for extensions expects, and following Crimson Online's choice |
| `data/sites.json` | the directory |
| `data/fonts/` | the marquee's typeface, Noto Sans ExtraCondensed Bold, under the SIL Open Font License |

Not yet tried: a real television, an infrared or HDMI-CEC remote, a gamepad, a real DVD drive, and Orca.
