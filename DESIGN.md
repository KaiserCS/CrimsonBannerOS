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
| Taskbar | `#101014` at 60% (light smoked glass; Settings → Desktop & Taskbar → Taskbar opacity sets 30–100% and Taskbar tint any colour, deepened to keep white labels at 4.5:1; solid black in high contrast) with a faint frost, a sheen from the top, one faint reflection leaning across it every 220 px, white 30% top edge, 48 px | the taskbar, always dark |
| Start, sidebar and notification pop-up | the taskbar's glass and tint, halfway from its opacity to solid (60% gives 80%), lit from above with reflections leaning across it as on glass title bars; white text, cards a lighter pane, keys raised glass, wells sunk (`window.crimson-panel.glass`, `window.crimson-toast .toast`, `.start-panel`); solid in high contrast | Start, the sidebar (notifications and Quick Settings), the clipboard history, Ctrl+Alt+Delete's menu and the pop-up, always dark like the taskbar |
| LCD readout | `#F02028` digits on `#0C0C0E` glass (`lcd_glass`, `lcd_edge`, `lcd_label`, `lcd_digit`, `lcd_text`), the same in both themes | figures that matter (sizes, counts, totals) |
| Warning | `#D99A1E` (`#A86A00` on light) | something to look at soon, never the accent: a drive nearly full, a copy under way |
| Tag colours | rose `#D65DB1`, amber, green, blue, violet, orange, teal (`tag_rose` … `tag_teal`, darker on light) | the person's own tags in Files; none is the default accent, so a tag never reads as selected |

The person can swap the accent for Blue `#0078D4`, Green `#107C10`, Orange `#D83B01`, Purple `#744DA9`, Teal `#00828A` or Gray `#5D5A58`, or for a theme pack's own colour ([theme packs](crimson-gtk/THEME-PACKS.md)). A pack's colour must keep white text on it at 4.5:1 and show against the dark backdrop at 2:1, as the listed accents do. Design so any of them works: never write "red" or "crimson" in a label, and keep the brand mark on `RedStarBrush`.

Rules:

- One filled accent element per view: the primary button (on the deck, the glossy accent key), or today, or the active tile. Others that are on are pressed in with an accent edge, or use the soft accent with an accent hairline off the deck. Two kinds of small fill are exempt because they report state rather than ask for a press: status lamps (the taskbar's run lamps, Welcome's steps, a REC light) and your own messages in Messenger.
- Text on the accent is white. Text on graphite is the default foreground, or `ShellMutedBrush` when secondary.
- Errors use words and `ShellDangerBrush` for the destructive action, not the accent; with a crimson accent the two must not be confused.
- The compositor receives the accent too (snap previews, active title bars): don't hard-code crimson in C either. Two places keep crimson on purpose: the installer, which runs before anyone has chosen an accent, and Crimson Online's toolbar, whose C sheet has no accent token yet.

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
| Fields, drop-downs, buttons off the deck | 8 | 14, 7 |
| Word keys on the deck (a button with a label) | 999 (pills) | 14–18, 4–7 |
| Icon keys on the deck | round, or 8 on a toolbar | 6–8 |
| Sidebar items (`Button.nav`) | 10 | 12, 9 |
| Cards and panels | 12 | 14 (card), 18, 16 (panel) |
| Menus, flyouts and dialogs | 12 | 4–8 |
| The shell's flyouts (Start, Quick Settings, clock) | 14 | 16–18 |
| Pills, badges, status wells | 999 (fully round) | 14, 6 (pill), 8, 1 (badge) |
| App icon tiles | 54 on 240 (22.5% of the side) | the picture sits in 40–216 of 256 |
| Small selections (desktop icons, list rows) | 6 | 2–6 |
| The snap preview | 10, inset 6 from the zone | none |

Depth is the deck's (see [Deck](#deck)): things you can press are raised keys lit from above, things that hold content are raised panels, and places to type or that hold a set of keys are sunk. A panel off the deck is still the backdrop plus 5.5% white with a 1-point white 9% edge, and a sunk area goes darker (`ShellFieldBrush`). The compositor adds a soft shadow under whole windows (Settings → Desktop & Taskbar can turn it off). Translucent overlays (Snap Assist, flyouts) fall back to solid graphite when there is no compositor or "Opaque popups" is on.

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
- **Firefox** takes the house look through a theme of its own (`packaging/firefox`): the key's graphite and the taskbar's sheen on the tab strip when dark, soft grey and white when light. It names no accent, so Firefox uses the one chosen in Settings, which reaches it through GTK.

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
| Primary button | `Button.primary`; on the deck `.raised-key.accent`, `button.pill.accent` | the glossy accent key: accent fill, white text, a highlight from the top (flat accent, radius 8, off the deck) | the one main action of a dialog or page |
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
| Tabs | `.deck-seg` round pills, or `stackswitcher.deck-tabs` | pill keys in a sunk tray, the chosen one pressed in with an accent edge | a window's two or three views (Clock, Messenger, Start) |
| App header | `AppHeader` (`AppId`, `Heading`, `Subtitle`) | the app's picture at 30, its name 17 semibold; the app's own actions on the right | the top of a small app: Calculator, Clock, Calendar, Camera, Notes, Voice Memos, Screenshot, Screen Recorder, Disks |
| Empty state | a centred stack: line icon at 22–28 (55%), a semibold line, a caption | quiet, inside the panel it stands for | an empty list or preview: say what goes here and how to put it there |
| Notepad | `RuledPage`, `NoteRibbon` (`utilities/src/notepaper.vala`), `.notepad` and `.note-cards` (`utilities/src/common.vala`) | skeuomorphic: cream paper with blue rules under each laid-out line and a double red margin, the first line set as a bold serif heading, under a stitched binding in the accent's leather (`shade(@accent)`), a few sheets' edges and a shadow below; a ribbon in the accent hangs from the binding while the note is pinned; the list is paper index cards, the open one marked by an accent edge. The paper keeps its colours in both themes, as the LCD's glass does; high contrast turns it black with white edges | Notes only |
| Deck keys | `.raised-key` (`.accent`, `.latched`, `.fn`), `.key-tray`, `.lcd-glass`, `.lit-pill` (`.on`), `list.till-roll`, `list.cassette-labels`, (`utilities/src/common.vala`); for a whole window `window.deck-look` with `.deck-seg`, `.deck-sunk`, `.deck-raised`, `.deck-dome`, `button.deck-key` (`crimson-gtk/data/deck.css`, in every program's own sheet but not GTK 4's theme folder) | raised keys, sunk trays, LCD glass, lit pills, domes; see [Deck](#deck) | every restyled app and the desktop |
| Capture deck | `CaptureDeck` (`utilities/src/capturedeck.vala`) | the stage (the take, the camera or a list of takes) with its actions and the status under it and the newest takes below; a column of 232 on the right with the readout (`Border.lcd`), the one main button, what to capture as `.on` pills and the options; under 640 wide the column moves under the stage | apps that capture something: Screenshot, Screen Recorder, Voice Memos, Camera |

**Button order.** The action comes first and Cancel last, at the right of the row: `Save`, `Cancel`; `Erase and format`, `Cancel`. The main action is `Button.primary` (or `.danger` when it destroys something), Cancel is plain and answers Esc. Close-only dialogs have one button, Close.

States are the same everywhere:

| State | What changes |
| --- | --- |
| Hover | background +10% white (`ShellHoverBrush`) |
| Pressed | on the deck, pressed in: an inner shadow and down a point; elsewhere back to 7% white, or the accent at 75% |
| Selected or on | on the deck, pressed in with an accent edge; elsewhere the soft accent fill with an accent hairline; the filled accent only for the single main one |
| Keyboard focus | a 2-point accent ring, 2 outside the control, only after Tab |
| Disabled | 45% opacity, no hover |

## Deck

The deck is the skeuomorphic look every program of ours now wears: a piece of equipment made of the theme's own backdrop, so it follows dark and light, lit from above.

| Part | How it's made | Class |
| --- | --- | --- |
| Raised key | a gloss from the top, a 1-point inner highlight, a dark outer edge and a short drop shadow; presses in by a point while held | `.raised-key`, `button.pill` and `button.deck-key` in `.deck-look` |
| Glossy accent key | the raised key in the accent with white text; the one main action | `.accent` |
| Latched key | pressed in and held while something runs (Record, Play, Shuffle) | `.latched` |
| On or chosen | pressed in with a 1-point accent edge and a faint accent glow; the text in `ShellAccentTextBrush` | `.on`, `:checked`, `.lit-pill.on` |
| Sunk tray or well | darker, with an inner shadow from the top and a light lip below; holds a set of keys, a list or a field | `.key-tray`, `.deck-seg`, `.deck-sunk`, `stackswitcher.deck-tabs` |
| Raised panel | a panel or card lifted the same way as a key, without the press | `.deck-raised`, panels and cards in `.deck-look` |
| Slider | a raised round knob in a sunk groove, the part up to it lit in the accent | `scale` in `.deck-look` |
| Glossy dome | a round with a highlight across its top: avatars, counts, lamps | `.deck-dome` |
| LCD glass | red digits under glass: an inner shadow and a sheen | `.lcd-glass` |
| Paper | cream paper that keeps its colours in both themes: Notes' notepad, the till roll, cassette labels, Calendar's pad | `RuledPage`, `list.till-roll`, `list.cassette-labels` |

Shapes: a key with words is a pill; a key with only an icon is round, or a rounded square of 8 on a toolbar; trays round their keys' shape.

Where the classes live: the keys, trays, LCD glass, lit pills and paper for the utilities in `utilities/src/common.vala`; a whole window with `window.deck-look` and `.deck-seg`, `.deck-sunk`, `.deck-raised`, `.deck-dome`, `button.deck-key` in `crimson-gtk/data/deck.css`, which every program's own sheet includes but GTK 4's theme folder for other programs leaves out. In a `.deck-look` window the panels and cards are raised, the sidebar's place in use pressed in, the fields sunk and the pills raised keys (sentence case kept as each app has it). An app's own stylesheet must leave those properties alone, since it sits above the shared one.

High contrast flattens all of it: no gradients, shadows or glow, black with white edges, and a 2-point `#FFD700` edge on whatever is on, chosen or latched.

### The apps

- **Calculator**: keypad in a tray, the display, 2nd and hyp, its history on a till roll.
- **Clock**: the stopwatch and the timer on the display, raised keys, laps on a till roll.
- **Voice Memos**: the time on the display, a Record key that stays down while recording, a cassette in a sunk deck under it drawn in Cairo (`Cassette`, `utilities/src/cassette.vala`, `.cassette-well`) labelled like the memo list with the chosen memo, whose REC lamp lights in the LCD's red and whose tape winds from reel to reel while recording, hubs turning while recording or playing unless motion is reduced, raised take keys with Play down while playing, memos as cassette labels.
- **Calendar**: a desk calendar: the month on a cream pad under a binding in the accent's leather, the chosen day ringed in the accent as with a pen and busy days washed in it; the day as a block calendar's tear-off page, its month on an accent band; the events on a ruled agenda page with a red margin; Today and Add as raised keys; `.desk-calendar`, `.day-page`, `.agenda-paper`, `list.agenda-page`.
- **Camera**: the viewfinder in a metal bezel with corner brackets and a focus circle over the picture, the time under glass, the shutter as the glossy key that stays down while a video records, Photo and Video as lit pills, the recent photos as white-bordered prints; `.camera-bezel`, its prints `.capture-prints`.
- **Screenshot and Screen Recorder**: the shared capture deck: the time under glass, the start key a raised key that stays down while running (`CaptureDeck.running`), modes as lit pills, recent captures as prints (`.capture-prints`), recordings as cassette labels.
- **Task Manager**: an instrument panel: CPU and memory on dials drawn in Cairo (`Gauge`, `utilities/src/gauge.vala`, a chrome bezel, black face, amber band past `warn_from` and the accent's needle, plain in high contrast) with their figures under LCD glass, processes on a till roll, End task as the glossy key.
- **Disks**: the size and free space under LCD glass, the partition bar in a key tray, a FULL dial for a mounted partition, raised keys.
- **Backup**: a DRIVE dial and USED readout for the backup drive's room, raised keys from `raised_key ()` in sentence case, marked `.word-key`.
- **Image Viewer**: a fitted picture as a print on a white mount over dark felt, not in full screen; the thumbnails on a film strip with sprocket holes; the zoom under LCD glass.
- **Video**: the picture in a set's case with a rounded screen under a curved glass sheen, both dropped in full screen; raised dark transport keys, Play the glossy accent key; the deck's display under LCD glass.
- **The games**: in `play.vala`: `game_key ()` for raised keys, `score_lcd ()` for the score under LCD glass, `cabinet ()` setting the board in an arcade bezel, `.game-cabinet`; Blocks, Gems and Ping Pong in the cabinet, Chess with a perspective walnut board and rendered pieces, Mahjongg's tiles on green baize, `.game-baize`.
- **Music**: always dark, like Video: albums on the shelf in jewel cases with a hinge and a sheen, `.jewel-case`; the deck's faceplate as a hi-fi unit with a screw in each corner, `.hifi`; the booklet as cream liner notes with a serif title, `.liner-notes`; raised dark transport keys that stay down while Shuffle or Repeat is on, Play the glossy accent key; the display under LCD glass.
- **Terminal**: each pane a screen with rounded corners under curved glass, `.term-glass`, in a monitor's bezel made of the theme's own backdrop, the split between panes part of the bezel. After cool-retro-term but legible: a new profile starts on the Amber Phosphor scheme (Green Phosphor beside it), each ANSI colour drawn 45% of the way to the phosphor so the hues still tell apart, with faint scan lines and the phosphor's glow under the glass and no curvature, flicker, noise or burn-in; a saved profile keeps its scheme, and other schemes get the glass alone.
- **Wallpapers**: each wallpaper a print in a wooden frame on a cream mat, its size on a brass plaque, the chosen one ringed in the accent, the preview framed the same way, the colour swatches glossy drops of paint.
- **Paint** uses a walnut tool cabinet (`.paint-taboret-wood`) beside a canvas on dark felt (`.paint-desk`). The ivory keys in the recessed tray (`.paint-tray`) pair coloured illustrations with short labels. The three rows group painting tools, selections and sampling with text, then lines and shapes. The active key presses in and shows its settings below. High contrast uses symbolic icons and a gold outline. The magnifier sits on the top bar beside the file and history controls. The maple palette (`.paint-palette`) holds two colour wells with selectable hex codes, a swap key, eight presets, a colour wheel and a brightness slider. Click a well to open the chooser. On the wheel and canvas picker, left-click sets colour 1 and right-click sets colour 2. The wheel also supports the arrow keys and Enter. The cabinet scrolls in short windows.
- **Files** (scoped to `window.files-window`): the tabs as raised pills, the open one pressed in with an accent edge; back, forward, the view keys, the menu and the kind filters as raised keys, the view keys in a sunk tray, the chosen ones and the place in use pressed in with an accent edge; folders and files as raised cards in the grid, a folder's with a tab, and pictures as prints; the Shelf an actual shelf, apart from the status: a recessed back wall and a ledge along its foot that its files, as raised cards, and its keys stand on, casting shadows, Move here the glossy accent key; the status under glass in a dark bezel; in the details the preview in a sunk well and the buttons as raised keys.
- **Messenger** (`.deck-look`): the pages as keys in a sunk tray, the people in a sunk well with the chosen one pressed in, the conversation on a raised panel with its messages as glossy raised bubbles, yours in the accent; avatars, the unread count and the network lamp as glossy domes; the box to write in sunk; each Network card a raised panel.
- **Studio** (`.deck-look`): the three new-file cards as large raised keys that press in, the recent files in a sunk well, `.studio-well`.
- **Writer, Sheets and Slides** (`.deck-look`, from `office.vala` and Writer's own sheet): the tools as small raised keys on a raised bar, a format that is on pressed in with an accent edge, separators cut into the bar, the contextual strip and the side list sunk with the chosen row pressed in, the status line a raised foot, open documents' tabs as raised pills.
- **Settings** (`.deck-look`, `data/settings.css`): the sidebar's page in use pressed in, the search sunk, each group a raised panel, the theme miniatures as raised keys that press in when chosen, the menus as raised keys, the accent colours as drops of glossy enamel drawn in Cairo.
- **Software** (its own sheet, `window.sw-window`, since it builds apart from the utilities): the programs' cards, sources, chips and pills as raised keys, the chosen place, source or filter pressed in with an accent edge, the hero a raised panel, the search sunk, the letter icons glossy tiles.
- **Welcome** (`.deck-look`): the themes as raised keys pressed in when chosen, the accent colours as round glossy enamel, the steps as lamps lit in the accent, the shortcuts as raised keycaps.
- **Weather** (`.deck-look`, `apps/weather/src/station.vala`): a weather station. The conditions now are written on a pane of glass with the sky behind it, painted as on Start's Weather tile (`SkyArt` and `sky_css ()` in `apps/weather/src/skyart.vala`, shared with the shell), reflections leaning across it, `.sky-window`. Laid over the sky are two panes of the desktop's glass (`.weather-glass`, `glass_css ()` and `glass_colour ()` in `skyart.vala`: the taskbar's tint and opacity, never under half opaque, a coloured tint deeper and at least 76%; a gloss with a hard edge, a leaning reflection, a dark edge outside and a lit one inside; white text in both themes; solid black in high contrast). One frames the display with today's high, low and chance of rain. The other holds six instruments drawn in Cairo with their figures beneath: wind on a compass, pressure, humidity and the UV index on dials (`Dial`), the day's light on a 24-hour face, and rain in a glass gauge. The next 24 hours are on a recorder's chart paper in a sunk tray (`HourChart`, `.weather-chart`): the temperature a line in the accent's ink, the chance of rain blue bars, the night shaded. The week's days and the sidebar's places have small panes of their skies, `.sky-small`, and each day's range is a filled tube. Under 1100 wide the instruments stand three to a row; under 820 the display moves under the sky and the places fold behind a key. Official alerts stand above the station on a raised panel, each with a warning sign, its name, how grave it is in a badge and a red edge, so nothing rests on the colour alone; with none in force there is only a line of small text.
- **Planner, Council, Resources, Atlas, News, People's Archive and Models**: `.deck-look` alone.
- **The password prompt** (`.deck-look`): the lock a glossy dome, Authenticate the glossy accent key.

### The desktop

All in `shell/src/look.vala` unless named.

- **Taskbar**: 48 px of light smoked glass, 60% opaque unless the person sets Taskbar opacity (30–100%, `TaskbarOpacity`), with a sheen along its top. Taskbar tint (`TaskbarTint`: unset for the smoked glass, `accent`, or any `#RRGGBB`) colours the glass; `Crimson.Theme.taskbar_tint ()` deepens a pale choice in its own hue until the white labels keep 4.5:1, Settings' swatches and position tiles show that deeper shade, and `Look.taskbar_glass ()` applies opacity and tint together. Settings offers the smoked glass, the accent, six deep presets and GTK's colour picker for any other colour. The window in front is pressed into it with its run bar a lit bar; every other running app has a glowing lamp in the accent. Task View's glyph sits on a glazed plate like the apps' icons.
- **Start's banner**: a white star on crimson cloth with a gold stitch inside its edge. With the taskbar at the foot it rises 3 px (`Taskbar.OVERHANG`) above the bar, over the windows' edge, with no rod, and Start opens that much higher; redstar-comp makes the taskbar that much taller than the space it keeps, and the strip beside the banner takes no clicks. On the other edges it hangs from a short rod along the bar's edge.
- **Start**: a raised panel with its search sunk, its tabs as keys in a sunk tray, the chosen row pressed in, its tiles glazed with a name too long for one line on two, Recent in a recessed sidebar, the Weather tile's sky with the same leaning reflections as Weather's window and its coming hours on the same pane of glass (`.live-hours`), fine rules and folding arrows at group headings, and a brushed graphite strip with the account, Settings and Power keys.
- **The shell's panels**: each tile a raised panel, the toggles raised keys pressed in with an accent edge while on, today and the count as glossy domes, the cover sunk, the player's keys round raised keys. Task View's pop-ups and the notifications are raised glass.
- **Task View, Alt+Tab and Snap Assist** (`src/taskview.vala`, `src/switcher.vala`, `src/windowcard.vala`, `src/desktoptray.vala`): a monitor wall, dark in both themes because it shows other windows. Each window is a monitor, its picture in a raised graphite bezel over a label strip with the program's icon and title; the window that was in front when Task View opened has a lit tally lamp beside its title. The wall picks one to five columns so every window fits without scrolling (`Switching.wall_columns`, cards at most 460 px wide). Below it a line of keycaps names what the keys do, and the desktops are raised keys in a sunk tray, the one shown pressed in with an accent edge and the one in use with a lit lamp; resting on a desktop's key for 250 ms, or moving onto it with the keyboard, shows its windows on the wall. Alt+Tab is one row of the same monitors in a raised panel, scrolling with the chosen one centred and faded at the ends, over a readout with the chosen window's name, its desktop (when Alt+Tab shows every desktop) and "3 of 8". Settings → Desktop & Taskbar → "Alt+Tab shows windows as" offers **A stack** (`AltTabStyle`): the windows in perspective, leaning back towards the left, the chosen one in front and taking up most of the screen (its picture fitted into 58% of the screen's width and 55% of its height, `Switching.stack_picture`) with an accent top edge and the rest darker the further back they are; the readout is a pill below. Stack needs the GPU renderer and falls back to the row with Cairo. In high contrast the wall is black with white edges, and the lit lamps, the shown desktop, the chosen window and focus are #FFD700.
- **Lock screen**: the field sunk glass, its keys round glossy domes 40 px across, the account picture (here and in Start) under a dome's highlight. With Crimson Banner's login screen installed, a **Switch user** pill key in the same glass sits bottom left, opposite Restart and Shut down. Start's Power menu offers Switch user after Lock.
- **Login screen** (`greeter/src/window.vala`), to match the lock screen: its card raised smoked glass, the fields sunk glass, Sign in the glossy accent key, the picture and letters glossy domes, and Sleep, Restart, Shut down and the desktop's menu raised glass keys. The people sit in a sunk tray. A tile lifts to a raised key under the pointer, and the chosen person is pressed in with an accent edge. Someone already signed in has a status lamp lit on their dome, cut out by a dark ring so it reads on a crimson letter, with "Signed in" under their name. Their card replaces the password with "Signed in since 9:14 AM" and a **Switch to …** key, and states that switching shows their lock screen. After a desktop's Switch user, a raised glass **Back to …** key sits top right, opposite the computer's name, and Esc does the same. In high contrast the tray has a white edge, and the chosen tile and the lamps are #FFD700.
- **Installer** (`installer/src/window.vala`): Next and Install the glossy accent key, Back and the rest raised dark keys, the fields sunk, the menus raised keys, the choices raised panels with the chosen one pressed in with an accent edge, the file systems keys in a sunk tray, the partition bar, the progress and the strength gauge glossy in sunk troughs, the tips a raised panel and the foot a raised bar.
- **Crimson Online's toolbar** (`browser/src/browser.c`, in the window's own colours so it follows light and dark): a raised bar with round raised keys, the address sunk, the tabs and bookmarks raised pills and the open tab pressed in with a crimson edge.

## Window title bars

A window's title bar (redstar-comp, drawn by `compositor/titlebar.c`, which `compositor/test/titlebar-shot.c` draws to a picture without wlroots): 38 points of brushed metal lit from above, dark or light with the theme (the shell sends `theme\tlight|dark`), the sides and foot of the frame the bar's foot colour; its top corners rounded 10 points unless it's maximised; the accent's 2-point rule along the top of the active window, glossy towards the middle; the red star on the left in `RedStarBrush`'s red with a shadow under it (dimmed by half when the window isn't active), then the title in Noto Sans semibold 13, engraved; the buttons raised keycaps, 28 by 22 in 32-point slots 8 points in from the right, lighter while the pointer is on one, Close then in the danger red. GTK programs' own controls (`crimson-gtk/`) follow the deck look.

Glass chrome (Settings → Desktop & Taskbar → Window title bars → Glass, `WindowChrome`: `metal` or `glass`) is a pane of frosted glass round the whole window, in the spirit of the mid-2000s glass desktops. It uses the glass tint, the same colour as the taskbar (`TaskbarTint`, deepened by `Crimson.Theme.taskbar_tint ()`; the shell sends `chrome\tglass\t#RRGGBB\t<percent>`, or `chrome\tmetal`). It is as opaque as the taskbar: the one slider, labelled Glass opacity once glass title bars are offered (`TaskbarOpacity`, 30–100%, 60% at first), sets the active window's glass, and the others get three quarters of that, but never less than 20%. There is also a 6% white frost so it reads as a pane, not a hole. The sides and foot are 7 points thick instead of metal's 3, and are painted as one pane with the bar (`titlebar_glass_side ()`): the same glass, the reflections running on down them, the dark outer edge and lit inner line all the way round, and a fine dark line round the window inside. The side pieces stop above the foot so no corner is painted twice. The pane is lit from above and has long soft streaks of reflection leaning across it every 260 points, anchored to the left so they stay put on resize. Its edge is dark outside with a lit line inside. The title is near-black Noto Sans semibold 13 on a soft white glow (a stack of soft rounded rectangles behind it and a one-point white halo round the letters; keep any glow this cheap, because bars are redrawn on the thread that moves the pointer, and `test/titlebar-shot.c` fails a glass bar that takes over 20 ms), and the red star has a glow too. The buttons are one glossy strip hanging just inside the top edge (the frame's dark outer edge runs on over it), 6 points in from the right, its lower corners rounded and its upper half glossed with a hard edge. Minimise and Maximise are 27 points of clear glass and Close is 46 points of red glass. Under the pointer a button lights from below: a bright core along its foot, a glow filling it, and a soft elliptical glow that spills out under the strip onto the glass round it. That light is cool blue-white for Minimise and Maximise and hot orange-red for Close. Glass has no accent rule, and it looks the same in the light and dark themes. High contrast keeps the metal. redstar-comp has no blur, so the glass is frosted by a wash rather than blurred.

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
| Task View, resting on a desktop's key | shows that desktop's windows after 250 ms |
| Alt+Tab as a stack, moving to the next window | the stack rolls forward in 200 ms (cubic ease out); the window leaving the front goes to the back |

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
- Every action has a keyboard path; Tab shows the focus ring, on the focused widget only (GTK 4 also marks every widget round it `:focus-visible`, so write focus rings as `:focus:focus-visible`); games read their keys before any button can take them.
- Targets are at least 28 points (taskbar buttons 40, calendar days 36).
- High contrast (Settings) reaches every window of every program: `crimson-gtk`'s `Theme.apply ()` reads it and marks each window `.high-contrast` as it opens. It swaps the focus ring to yellow `#FFD700` and flattens the deck (see [Deck](#deck)). The class sits on the window itself, so write rules as `window.high-contrast …` or `.high-contrast button`, never `.high-contrast window.…`, which matches nothing. Reduce motion turns off animation.

Before a screen ships:

- [ ] Only `crimson-gtk` classes and tokens; no new colours or raw hex in views
- [ ] At most one filled accent element in view (status lamps and your own messages aside)
- [ ] Line icons on the grid above, or the app pictures; no emoji
- [ ] Looks right dark and light, with another accent, and in high contrast
- [ ] Works with the keyboard alone, focus visible
- [ ] Text passes the contrast table above; small accent-coloured text uses `ShellAccentTextBrush`
- [ ] Words: sentence case, the action on the button, errors say what to do
- [ ] A picture of it drawn headless in CI (`crimson-gtk/test/headless.sh`, printed in the log), looked at
