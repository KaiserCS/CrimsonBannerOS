# Crimson Banner OS design guideline

Every screen in Crimson Banner OS is graphite with one crimson accent, quiet until it needs your attention, and written in plain words.

This file is the guideline in the repository; the shared copy is a Claude doc kept in step with it. When the two differ, change both in the same change.

## Principles

The look is a piece of equipment: a graphite deck with one crimson signal. Five rules decide between options.

1. **Graphite is the room, the accent is the signal.** Backdrops and panels are near-neutral dark greys. The accent (crimson unless the person picks another) marks only what is on, chosen, or the one action to take.
2. **Quiet until needed.** Hover, focus and selection show; everything else rests. A border, label or colour that carries no information is removed.
3. **One construction everywhere.** Every program of ours (the desktop, the login screen, the utilities, Software and our apps) shares `crimson-gtk/`: the tokens (`data/dark.css`, `data/light.css`) and the classes (`data/base.css`) in GTK CSS, with the names the C# shell's `Shell.axaml` gave them. Apps use the classes; they don't restyle controls. A token changes in both in the same change.
4. **Plain words.** Sentence case, the action on the button, numbers with units, no emoji.
5. **Works for everyone, everywhere.** Dark and light, high contrast, reduced motion, keyboard only, and without the network.

## Colour

Use the tokens by name (`@accent`, `@fg` and the rest in GTK CSS), never a raw hex in a view: they follow dark and light, the chosen accent and high contrast. The dark theme is the default; values below are the dark theme's (alpha first, `#AARRGGBB`).

| Token | Value | Use it for |
| --- | --- | --- |
| `ShellBackdropBrush` | `#1C1C1F` → `#09090A`, top to bottom | every window's background |
| `ShellPanelBrush` | white at 5.5% (`#0EFFFFFF`) | panels and cards lifted off the backdrop |
| `ShellPanelBorderBrush` | white at 9% (`#18FFFFFF`) | the hairline round a panel |
| `ShellCardBrush` | white at 7% (`#12FFFFFF`) | pills, badges, pressed panels |
| `ShellHoverBrush` | white at 10% (`#1AFFFFFF`) | anything under the pointer |
| `ShellBorderBrush` | white at 15% (`#26FFFFFF`) | dividers, menu edges, pill outlines |
| `ShellFieldBrush` | black at 30% (`#4D000000`) | text fields and status wells, sunk into the panel |
| `ShellMutedBrush` | `#969AA0` | captions, secondary text, kickers |
| `ShellAccentBrush` | `#C8102E` (crimson) by default | the selected thing, the primary action, today |
| `ShellAccentSoftBrush` | the accent at 23% | a selected row, a pill that is on, a drop target |
| `ShellAccentTextBrush` | the accent mixed 45% with white on dark (crimson: `#E17C8C`); the accent on light | small text in the accent: links, accent kickers, pills that are on |
| `RedStarBrush` | `#C8102E`, always | the brand mark only, whatever the accent |
| `ShellDangerBrush` | `#E81123` | destructive actions, a window's close button on hover |
| Menus and flyouts | `#1C1C20` at 96%, white 15% edge | every menu, drop-down and flyout |
| Taskbar | `#16161A` at 92%, white 18% top edge | the taskbar, always dark |
| LCD readout | `#F02028` digits on `#0C0C0E` glass (`lcd_glass`, `lcd_edge`, `lcd_label`, `lcd_digit`, `lcd_text`), the same in both themes | figures that matter (sizes, counts, totals) |
| Warning | `#D99A1E` (`#A86A00` on light) | something to look at soon, never the accent: a drive nearly full, a copy under way |
| Tag colours | rose `#D65DB1`, amber, green, blue, violet, orange, teal (`tag_rose` … `tag_teal`, darker on light) | the person's own tags in Files; none is the default accent, so a tag never reads as selected |

The person can swap the accent for Blue `#0078D4`, Green `#107C10`, Orange `#D83B01`, Purple `#744DA9`, Teal `#00828A` or Gray `#5D5A58`. Design so any of them works: never write "red" or "crimson" in a label, and keep the brand mark on `RedStarBrush`.

Rules:

- One filled accent element per view: the primary button, or today, or the active tile. Others that are on use the soft accent with an accent hairline.
- Text on the accent is white. Text on graphite is the default foreground, or `ShellMutedBrush` when secondary.
- Errors use words and `ShellDangerBrush` for the destructive action, not the accent; with a crimson accent the two must not be confused.
- The compositor receives the accent too (snap previews, active title bars): don't hard-code crimson in C either.
- A window's title bar (redstar-comp, drawn by `compositor/titlebar.c`, which `compositor/test/titlebar-shot.c` draws to a picture without wlroots): 38 points of brushed metal lit from above, dark or light with the theme (the shell sends `theme\tlight|dark`), the sides and foot of the frame the bar's foot colour; its top corners rounded 10 points unless it's maximised; the accent's 2-point rule along the top of the active window, glossy towards the middle; the red star on the left in `RedStarBrush`'s red with a shadow under it (dimmed by half when the window isn't active), then the title in Noto Sans semibold 13, engraved; the buttons raised keycaps, 28 by 22 in 32-point slots 8 points in from the right, lighter while the pointer is on one, Close then in the danger red. GTK programs' own controls (`crimson-gtk/`) follow the deck look.

## Type

One sans family for the interface, a serif for long reading and a monospace for readouts and code. All three ship with the OS (`noto-fonts`, `ttf-dejavu`), so nothing is fetched.

| Role | Family | Size (pt) | Weight | Where |
| --- | --- | --- | --- | --- |
| Clock | system sans (Noto Sans) | 40, seconds 20 at 45% | Light | the clock panel |
| Display | system sans | 30 | Bold | an app page's title (`TextBlock.display`) |
| Window or panel title | system sans | 15–21 | SemiBold or Bold | the top of a panel, an app's name in its sidebar |
| Body | system sans | 13–14 | Regular | most text |
| Caption | system sans | 12 | Regular, `ShellMutedBrush` | dates, sizes, hints (`TextBlock.caption`) |
| Kicker | system sans | 11, letter spacing 0.8 | Bold, muted or accent | a section's label, written in capitals (`TextBlock.kicker`) |
| Badge | system sans | 10, letter spacing 0.5 | Bold | a status word in capitals (`Border.badge`) |
| LCD digits | DejaVu Sans Mono | 26 (label 10) | Bold | readouts (`Border.lcd`) |
| Reading | Noto Serif | 12–34, the reader's choice | Regular | People's Archive's reading room |
| Code and Terminal | DejaVu Sans Mono | 12–13 | Regular | Terminal, code views |

Rules:

- Sentence case everywhere. Capitals only in kickers, badges and LCD labels, which are styled for them.
- Lines of reading text stay under 80 characters; paragraphs under three sentences in the interface.
- Hierarchy comes from size and weight, not colour: one bold step between a title and its body is enough.
- Numbers that are compared or that change (sizes, counts, time) use the LCD readout or tabular digits, so they don't jump.

## Space, shape and depth

Spacing runs on 2-point steps: 2, 4, 6, 8, 10, 12, 14, 16, 18, 24. Inside a panel use 8–14 between items; between panels 10–18.

| Element | Corner radius | Padding (h, v) |
| --- | --- | --- |
| Buttons, fields, drop-downs | 8 | 14, 7 |
| Sidebar items (`Button.nav`) | 10 | 12, 9 |
| Cards and panels | 12 | 14 (card), 18, 16 (panel) |
| Menus, flyouts and dialogs | 12 | 4–8 |
| The shell's flyouts (Start, Quick Settings, clock) | 14 | 16–18 |
| Pills, badges, status wells | 999 (fully round) | 14, 6 (pill), 8, 1 (badge) |
| App icon tiles | 54 on 240 (22.5% of the side) | the picture sits in 40–216 of 256 |
| Small selections (desktop icons, list rows) | 6 | 2–6 |
| The snap preview | 10, inset 6 from the zone | none |

Depth comes from lighter plastic and a hairline, not shadows. A panel is the backdrop plus 5.5% white with a 1-point white 9% edge; a pressed or sunk area goes darker (`ShellFieldBrush`). The compositor adds a soft shadow under whole windows (Settings → Desktop & Taskbar can turn it off); nothing inside a window casts one, except the deliberately skeuomorphic pieces: the Weather tile's painted sky, Notes' notepad and the deck keys and paper of Calculator, Clock, Voice Memos, Calendar, Camera, Screenshot, Screen Recorder, Task Manager, Disks, Backup, Image Viewer, Video, Music, Terminal, Wallpapers, Paint, Files, Messenger, Studio, Writer, Sheets, Slides, Settings, Software, Welcome, the shell's panels, the password prompt, Planner, Council, Resources, Atlas, News, Weather, People's Archive, Models, the taskbar, Start, the lock screen, the login screen, the installer, Crimson Online's toolbar and the games (Components). Translucent overlays (Snap Assist, flyouts) fall back to solid graphite when there is no compositor or "Opaque popups" is on.

## Icons

There are two kinds, and no emoji anywhere in the interface.

**App icons** stand for an app wherever it appears: Start menu, taskbar, switcher, notifications, Settings, Software. Each is an object standing on one of the deck's raised keys (see [Deck](#deck)): the thing the app is in its restyle, made of the deck's materials.

- The key: graphite from `#404047` through `#2A2A2F` to `#0C0C0E`, a gloss over its upper half, a 1-point light rim inside a dark edge and a short shadow under it; corners of 54 on a 240 tile in a 256 canvas.
- The object: one thing, lit from above with a sheen across its top and a soft shadow on the key, in a few materials: porcelain and chrome, cream paper, dark glass with a curved glare, the LCD's red, walnut and maple, brass, the accent's leather. Calculator is its keypad and red display, Clock a chrome face, Notes the notepad, Voice Memos a cassette, Terminal an amber screen.
- One crimson signal (`#C8102E`) per icon, usually glossy or lit: the lamp, the needle, today, the ribbon, the equals key.
- It must still read at 20 px: no text, one object of a few large parts, details that can vanish at small sizes without the object changing.
- Sources: `branding/app-icons.py` draws them with the materials in `branding/deck_art.py` into `branding/src/apps/*.svg` (Software's apps into `branding/src/app-*.svg`); `branding/render.py` renders them to `assets/apps/{id}.png` at 128 px and `apps/*/icon.png`.
- An app without a picture gets its line icon, or its initial, white on the same key (`Icons.plate` in `shell/src/look.vala`).
- **Other programs** follow the same rules through the **Crimson Banner icon theme** (`icons/CrimsonBanner`, `branding/icon-theme.py`): a program with a general job gets a drawing of it on the key; a program with a brand keeps its own mark. Never redraw another project's logo.

**Line icons** label actions, menu items, settings and file kinds: the icon theme's symbolic icons, and our own drawn on the same grid where one is missing (the C# shell kept about 100 in `Icons.cs`).

- A 24 grid; everything drawn inside 2.5–21.5.
- 2-unit strokes, round caps and joins; corners rounded at radius 2 (2.5–3 on large boxes); circles as true arcs.
- They take the colour of the text around them: white on the accent, muted when the label is muted.
- Sizes: 16 in menus and lists, 18 in toolbars and panels, 20–22 in navigation.
- A new icon is drawn with the same construction and a plain name (`chevron-left`, `bell-off`). Draw it next to its neighbours at 16 and 24 before committing.

## Components

Reach for these before making anything new; they are classes in `crimson-gtk/data/base.css`, under the names below (which are the C# shell's; the widget types are GTK's equivalents).

| Component | Class or helper | Looks | Use it for |
| --- | --- | --- | --- |
| Primary button | `Button.primary` | accent fill, white text, radius 8 | the one main action of a dialog or page |
| Flat button | `Button.flat` | no fill until hovered | toolbars, secondary actions, icon buttons |
| Pill | `Button.pill`, `Deck.Pill` (`.accent`, `.on`, `.large`) | fully round, 11.5 bold | actions in an app's pages; `.on` for a choice that is set |
| Sidebar item | `Button.nav` (`.on`) | radius 10, accent wash when on | an app's pages, Settings' sections |
| Panel and card | `Border.panel`, `Border.card`, `Deck.Panel` | 5.5% white, hairline, radius 12 | a group of related content |
| Quick tile | `Button.tile` (`.on`) | accent fill when on | Quick Settings toggles |
| Kicker | `TextBlock.kicker`, `Deck.Kicker` | 11 bold capitals, spaced | a section's label above its content |
| Badge | `Border.badge` (`.accent`) | round, 10 bold capitals | a state word: OPEN, EXAMPLE, ON THIS COMPUTER |
| LCD readout | `Border.lcd`, `Deck.Lcd` | dark glass, red digits | figures that matter: counts, sizes, totals |
| Menus and flyouts | GTK's popovers, restyled (`crimson-gtk/data/popovers.css`) | graphite at 96%, hairline, radius 12, a 16 px line icon on each item | context menus, drop-downs, the shell's panels |
| Toast | `Border.toast` | graphite card, app icon, title, one line | notifications |
| Field | `TextBox.pill-field` and the default `TextBox` | sunk (`ShellFieldBrush`), radius 8 | text input, search |
| Tabs | GTK's stack switcher, restyled | 14 regular, muted; the chosen one semibold over a 3-point accent bar | a window's two or three views (Clock, Wallpapers) |
| App header | `AppHeader` (`AppId`, `Heading`, `Subtitle`) | the app's picture at 30, its name 17 semibold; the app's own actions on the right | the top of a small app: Calculator, Clock, Calendar, Camera, Notes, Voice Memos, Screenshot, Screen Recorder, Disks |
| Empty state | a centred stack: line icon at 22–28 (55%), a semibold line, a caption | quiet, inside the panel it stands for | an empty list or preview: say what goes here and how to put it there |
| Notepad | `RuledPage`, `NoteRibbon` (`utilities/src/notepaper.vala`), `.notepad` and `.note-cards` (`utilities/src/common.vala`) | skeuomorphic: cream paper with blue rules under each laid-out line and a double red margin, the first line set as a bold serif heading, under a stitched binding in the accent's leather (`shade(@accent)`), a few sheets' edges and a shadow below; a ribbon in the accent hangs from the binding while the note is pinned; the list is paper index cards, the open one marked by an accent edge. The paper keeps its colours in both themes, as the LCD's glass does; high contrast turns it black with white edges | Notes only |
| Deck keys | `.raised-key` (`.accent`, `.latched`, `.fn`), `.key-tray`, `.lcd-glass`, `.lit-pill` (`.on`), `list.till-roll`, `list.cassette-labels`, (`utilities/src/common.vala`); for a whole window `window.deck-look` with `.deck-seg`, `.deck-sunk`, `.deck-raised`, `.deck-dome`, `button.deck-key` (`crimson-gtk/data/deck.css`, in every program's own sheet but not GTK 4's theme folder) | skeuomorphic, for the apps restyled one by one. Raised keys lit from above, made of the theme's own backdrop so they follow dark and light, press in by a point while held; a key that stays down while something runs (Record, Play) is `.latched`; the main one is the accent's glossy key. `.key-tray` sinks a keypad into the window. `.lcd-glass` sets the LCD under glass (an inset shadow and a sheen). `.lit-pill` presses in and lights with an accent edge when on. A window marked `.deck-look` gets its panels and cards raised, its sidebar's place in use pressed in, its fields sunk and all its pills as raised keys (`.accent` the glossy one, `.on` pressed in with an accent edge, sentence case kept as each app has it), `.deck-seg` a sunk tray of keys, `.deck-sunk` a well, `.deck-raised` a raised panel and `.deck-dome` a glossy round for avatars, badges and lamps; an app's own stylesheet must leave those properties alone, since it sits above the shared one. Paper keeps its colours in both themes, as the notepad does: the till roll is monospace with dashed tear lines, the cassette labels are cream cards with an accent band and a blue rule. High contrast flattens all of it to black with white edges | Calculator (keypad in a tray, the display, 2nd and hyp, its history on a till roll); Clock (the stopwatch and the timer on the display, raised keys, laps on a till roll); Voice Memos (the time on the display, a Record key that stays down while recording, a cassette in a sunk deck under it drawn in Cairo (`Cassette`, `utilities/src/cassette.vala`, `.cassette-well`) labelled like the memo list with the chosen memo, whose REC lamp lights in the LCD's red and whose tape winds from reel to reel while recording, hubs turning while recording or playing unless motion is reduced, raised take keys with Play down while playing, memos as cassette labels); Calendar (a desk calendar: the month on a cream pad under a binding in the accent's leather, the chosen day ringed in the accent as with a pen and busy days washed in it; the day as a block calendar's tear-off page, its month on an accent band; the events on a ruled agenda page with a red margin; Today and Add as raised keys; `.desk-calendar`, `.day-page`, `.agenda-paper`, `list.agenda-page`); Camera (the viewfinder in a metal bezel with corner brackets and a focus circle over the picture, the time under glass, the shutter as the glossy key that stays down while a video records, Photo and Video as lit pills, the recent photos as white-bordered prints; `.camera-bezel`, its prints `.capture-prints`); Screenshot and Screen Recorder (the shared capture deck: the time under glass, the start key a raised key that stays down while running (`CaptureDeck.running`), modes as lit pills, recent captures as prints (`.capture-prints`), recordings as cassette labels); Task Manager (an instrument panel: CPU and memory on dials drawn in Cairo (`Gauge`, `utilities/src/gauge.vala`, a chrome bezel, black face, amber band past `warn_from` and the accent's needle, plain in high contrast) with their figures under LCD glass, processes on a till roll, End task as the glossy key); Disks (the size and free space under LCD glass, the partition bar in a key tray, a FULL dial for a mounted partition, raised keys); Backup (a DRIVE dial and USED readout for the backup drive's room, raised keys from `raised_key ()` in sentence case, marked `.word-key`); Image Viewer (a fitted picture as a print on a white mount over dark felt, not in full screen; the thumbnails on a film strip with sprocket holes; the zoom under LCD glass); Video (the picture in a set's case with a rounded screen under a curved glass sheen, both dropped in full screen; raised dark transport keys, Play the glossy accent key; the deck's display under LCD glass); the games (in `play.vala`: `game_key ()` for raised keys, `score_lcd ()` for the score under LCD glass, `cabinet ()` setting the board in an arcade bezel, `.game-cabinet`; Blocks, Gems and Ping Pong in the cabinet, Mahjongg's tiles on green baize, `.game-baize`); Music (always dark, like Video: albums on the shelf in jewel cases with a hinge and a sheen, `.jewel-case`; the deck's faceplate as a hi-fi unit with a screw in each corner, `.hifi`; the booklet as cream liner notes with a serif title, `.liner-notes`; raised dark transport keys that stay down while Shuffle or Repeat is on, Play the glossy accent key; the display under LCD glass); Terminal (each pane a screen with rounded corners under curved glass, `.term-glass`, in a monitor's bezel made of the theme's own backdrop, the split between panes part of the bezel. After cool-retro-term but legible: a new profile starts on the Amber Phosphor scheme (Green Phosphor beside it), each ANSI colour drawn 45% of the way to the phosphor so the hues still tell apart, with faint scan lines and the phosphor's glow under the glass and no curvature, flicker, noise or burn-in; a saved profile keeps its scheme, and other schemes get the glass alone); Wallpapers (each wallpaper a print in a wooden frame on a cream mat, its size on a brass plaque, the chosen one ringed in the accent, the preview framed the same way, the colour swatches glossy drops of paint); Paint (laid out as an artist's taboret: a walnut column beside the canvas, `.paint-taboret-wood`, holding the tools as raised ivory icon keys in a sunk tray, `.paint-tray`, the chosen one pressed in, and the settings' fields and keys in ivory too, so they sit with the wood in both themes; under them the chosen tool's name and settings one above the other; and at its foot a rounded square of maple, `.paint-palette`, carrying the two colours in use as round wells of paint that open the chooser, the swap, and a colour wheel under glass with its brightness slider (`ColourWheel`, `utilities/src/paintwheel.vala`), a click or drag for colour 1 and the right button for colour 2, the arrows and Enter from the keyboard, both following colour 1 when it is chosen another way; the picture a canvas casting a shadow on dark felt, `.paint-desk`; the taboret scrolls in a short window); Files (made of the theme's own backdrop like the other keys, so it follows dark and light, scoped to `window.files-window`: the tabs as raised pills, the open one pressed in with an accent edge; back, forward, the view keys, the menu and the kind filters as raised keys, the view keys in a sunk tray, the chosen ones pressed in with an accent edge and the place in use pressed in the same way; folders and files as raised cards in the grid, a folder's with a tab, and pictures as prints; the Shelf an actual shelf, apart from the status: a recessed back wall and a ledge along its foot that its files, as raised cards, and its keys stand on, casting shadows, Move here the glossy accent key; the status under glass in a dark bezel; in the details the preview in a sunk well and the buttons as raised keys; Messenger (`.deck-look`: the pages as keys in a sunk tray, the people in a sunk well with the chosen one pressed in, the conversation on a raised panel with its messages as glossy raised bubbles, yours in the accent, avatars, the unread count and the network lamp as glossy domes, the box to write in sunk, each Network card a raised panel); Studio (`.deck-look`: the three new-file cards as large raised keys that press in, the recent files in a sunk well, `.studio-well`); Writer, Sheets and Slides (`.deck-look`, from `office.vala` and Writer's own sheet: the tools as small raised keys on a raised bar, a format that is on pressed in with an accent edge, separators cut into the bar, the contextual strip and the side list sunk with the chosen row pressed in, the status line a raised foot, open documents' tabs as raised pills); Settings (`.deck-look`, `data/settings.css`: the sidebar's page in use pressed in, the search sunk, each group a raised panel, the theme miniatures as raised keys that press in when chosen, the menus as raised keys, the accent colours as drops of glossy enamel drawn in Cairo); Software (its own sheet, `window.sw-window`, since it builds apart from the utilities: the programs' cards, sources, chips and pills as raised keys, the chosen place, source or filter pressed in with an accent edge, the hero a raised panel, the search sunk, the letter icons glossy tiles); Welcome (`.deck-look`: the themes as raised keys pressed in when chosen, the accent colours as round glossy enamel, the steps as lamps lit in the accent, the shortcuts as raised keycaps); the shell's panels (each tile a raised panel, the toggles raised keys pressed in with an accent edge while on, today and the count as glossy domes, the cover sunk, the player's keys round raised keys); the password prompt (`.deck-look`: the lock a glossy dome, Authenticate the glossy accent key); Planner, Council, Resources, Atlas, News, Weather, People's Archive and Models (`.deck-look` alone); the desktop (`shell/src/look.vala`: the taskbar 48 px of light smoked glass (60% opaque) with a sheen along its top, Start's banner, at the foot, rising 5 px above the taskbar over the windows' edge with no rod, Start opening that much higher (`Taskbar.OVERHANG`; redstar-comp makes the taskbar that much taller than the space it keeps, and the strip beside the banner takes no clicks), the window in front pressed into it with its run bar a lit bar and every other running app's a glowing lamp in the accent, Task View's glyph on a glazed plate like the apps' icons; Start a raised panel with its search sunk, its tabs as keys in a sunk tray, the chosen row pressed in, its tiles glazed with a name too long for one line on two, Recent with nothing yet a sunk well, and Settings and Power raised keys; the lock screen's field sunk glass and its keys round glossy domes 40 px across; the account picture in Start and on the lock screen under a dome's highlight; the login screen (`greeter/src/window.vala`) to match the lock screen: its card raised smoked glass, the fields sunk glass, Sign in the glossy accent key, the picture and letters glossy domes, and Sleep, Restart, Shut down and the desktop's menu raised glass keys; the installer (`installer/src/window.vala`): Next and Install the glossy accent key, Back and the rest raised dark keys, the fields sunk, the menus raised keys, the choices raised panels with the chosen one pressed in with an accent edge, the file systems keys in a sunk tray, the partition bar, the progress and the strength gauge glossy in sunk troughs, the tips a raised panel and the foot a raised bar; Crimson Online's toolbar (`browser/src/browser.c`, in the window's own colours so it follows light and dark): a raised bar with round raised keys, the address sunk, the tabs and bookmarks raised pills and the open tab pressed in with a crimson edge; the switcher, Task View's pop-ups and the notifications as raised glass)) |
| Capture deck | `CaptureDeck` (`utilities/src/capturedeck.vala`) | the stage (the take, the camera or a list of takes) with its actions and the status under it and the newest takes below; a column of 232 on the right with the readout (`Border.lcd`), the one main button, what to capture as `.on` pills and the options; under 640 wide the column moves under the stage | apps that capture something: Screenshot, Screen Recorder, Voice Memos, Camera |

**Button order.** The action comes first and Cancel last, at the right of the row: `Save`, `Cancel`; `Erase and format`, `Cancel`. The main action is `Button.primary` (or `.danger` when it destroys something), Cancel is plain and answers Esc. Close-only dialogs have one button, Close.

States are the same everywhere:

| State | What changes |
| --- | --- |
| Hover | background +10% white (`ShellHoverBrush`) |
| Pressed | background back to 7% white, or the accent at 75% |
| Selected or on | soft accent fill with an accent hairline; filled accent only for the single main one |
| Keyboard focus | a 2-point accent ring, 2 outside the control, only after Tab |
| Disabled | 45% opacity, no hover |

## Motion and feedback

Things move only because the person did something, and they answer at once. Nothing loops except progress and a slideshow the person started.

| Moment | Timing |
| --- | --- |
| Hover, press, selection | immediate, no transition |
| Taskbar preview | appears after the pointer rests 450 ms; closes 280 ms after it leaves both the button and the preview |
| Peek (resting on Show desktop) | after 500 ms; ends the moment the pointer leaves |
| Tooltips | the default; 900 ms on desktop icons so they don't pop up while dragging |
| Snap preview | shows as soon as the pointer reaches an edge or corner, goes on release |
| Dragging a pinned taskbar button | lifts once it moves past the drag threshold; the other pins slide aside in 150 ms; let go and it settles in 200 ms; Esc puts it back |
| A press that confirms a choice (a calendar day) | scales to 94% while held |

"Reduce motion" in Settings turns off every animation; build anything that moves so it can be switched off without losing information. When work takes time, say what is happening in words ("Asking the Mapsforge server what it has…") and show progress with figures, not a spinner alone.

## Writing

Words are part of the design: short, plain, and from the person's side of the screen.

- **Names.** The system is Crimson Banner OS; apps go by their plain names (Files, Atlas, Calendar, Crimson Online). Internal names (`redstar-*`, `RedStarOS`) never appear on screen.
- **Sentence case** for titles, buttons, menu items and settings: "Open in Terminal", not "Open In Terminal".
- **Buttons say what happens:** Download, Carry on, Remove, Show desktop. The result uses the same word: "Download" leads to "Albania is on this computer."
- **Errors say what went wrong and what to do,** in the interface's voice, with the server's code in brackets when there is one: "The Mapsforge server is busy (503). Try again in a while." No apologies, no "Oops", no exclamation marks.
- **Empty states invite the next step:** "Nothing planned." with an "Add an event" link; "You're all caught up."
- **Specifics over adjectives:** "3.3 GB", "made 2 November 2026", "5 places", not "large" or "recent".
- **Dates and times** follow the person's region; written out, a date reads "Thursday, the 26th of November" (with the year: "… November 2026"; owner, 11 Dec 2026). Times are on a 12-hour clock ("2:00 PM") unless the person turns on the 24-hour clock.
- **Credit what we use** where it is used: maps say "Map data © OpenStreetMap contributors (ODbL)".
- **Settings describe the effect,** as a sentence the person would say: "Peek at the desktop when I point at Show desktop".

## Accessibility and the checklist

The aim is WCAG 2.2 AA: 4.5:1 for text, 3:1 for large text, icons and edges. Measured on the dark theme:

| Pair | Contrast | Verdict |
| --- | --- | --- |
| White text on the backdrop (`#1C1C1F`) | 17.0:1 | passes |
| White text on the crimson accent | 5.88:1 | passes |
| Muted text (`#969AA0`) on the backdrop | 6.01:1 | passes |
| Muted text on a panel (`#28282B`) | 5.20:1 | passes (the token was lightened from `#8A8E94`, which gave 4.46:1) |
| LCD digits (`#F02028`) on their glass | 4.6:1 | passes |
| Crimson text (`#C8102E`) on the backdrop | 2.89:1 | fails for text: the accent itself is a fill, a ring or an icon; small text uses the accent-text token |
| Accent text (`ShellAccentTextBrush`: crimson mixed 45% with white, `#E17C8C`) on a panel | 5.22:1 | passes; every accent choice comes out at 5.2:1 or better |

Both gaps found while writing this are closed: muted text is now `#969AA0`, and small accent-coloured text (`Button.callink`, `TextBlock.kicker.accent`, pills that are on) uses `ShellAccentTextBrush`, the accent mixed 45% with white on dark and the accent itself on light.

Also:

- Colour never carries meaning alone: Gems' stones differ in shape, today is bold as well as filled, errors are written out.
- Every action has a keyboard path; Tab shows the focus ring; games read their keys before any button can take them.
- Targets are at least 28 points (taskbar buttons 40, calendar days 36).
- High contrast (Settings) swaps the focus ring to yellow `#FFD700` on dark; Reduce motion turns off animation.

Before a screen ships:

- [ ] Only `crimson-gtk` classes and tokens; no new colours or raw hex in views
- [ ] At most one filled accent element in view
- [ ] Line icons on the grid above, or the app pictures; no emoji
- [ ] Looks right dark and light, with another accent, and in high contrast
- [ ] Works with the keyboard alone, focus visible
- [ ] Text passes the contrast table above; small accent-coloured text uses `ShellAccentTextBrush`
- [ ] Words: sentence case, the action on the button, errors say what to do
- [ ] A picture of it drawn headless in CI (`crimson-gtk/test/headless.sh`, printed in the log), looked at
