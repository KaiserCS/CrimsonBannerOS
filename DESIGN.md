# Crimson Banner OS design guideline

Crimson Banner OS looks like one well-made piece of equipment: graphite decks set into panes of smoked glass, lit from above, with a single crimson signal. It is quiet until it needs your attention, and written in plain words.

This file is the only copy of the guideline. Change it in the same change as the design it describes.

## Principles

The deck is the equipment you work on. The glass is what holds it: the desktop's own surfaces and every app's window. Both sit under the same light and carry the same accent, so they read as one object. Six rules decide between options.

1. **Graphite is the room, the accent is the signal.** Backdrops and panels are near-neutral dark greys. The accent (crimson unless the person picks another) marks only what is on, chosen, or the one action to take.
2. **Deck to work on, glass around it.** An app's window is one pane of the person's glass. What steers the app sits on the pane, and the work is on a sheet of solid deck set into it. Nothing a person reads or writes for a while is on glass. [Materials](#materials) says which to use.
3. **Quiet until needed.** Hover, focus and selection show; everything else rests. A border, label, reflection or colour that carries no information is removed or kept faint.
4. **One construction everywhere.** Every program of ours (the desktop, the login screen, the utilities, Software and our apps) shares `crimson-gtk/`: the tokens (`data/dark.css`, `data/light.css`) and the classes (`data/base.css`) in GTK CSS. Apps use the classes; they don't restyle controls. A token changes in both in the same change.
5. **Plain words.** Sentence case, the action on the button, numbers with units, no emoji.
6. **Works for everyone, everywhere.** Dark and light, high contrast, reduced motion, keyboard only, and without the network.

## Materials

Pick the material by what the thing does, not by how it would look.

| Material | Use it for | Follows |
| --- | --- | --- |
| **Deck**: solid graphite, raised keys, sunk trays ([Deck](#deck)) | the sheet an app's or a dialog's work is on, everything a person works in for a while | light and dark, and the accent |
| **Desktop glass**: a tinted pane that shows what is behind it ([Glass](#glass)) | the desktop's own surfaces that lie over windows or the wallpaper, every menu, drop-down and flyout, every app's window round its work ([an app's window](#an-apps-window)), Weather's panes over its sky and Atlas's over its map | the person's glass tint and opacity; the same in light and dark |
| **Fixed smoked glass**: dark, nearly solid, never tinted ([Glass](#glass)) | surfaces shown for a moment or before anyone has signed in: Alt+Tab, signs, tooltips, the lock and login screens | nothing; always dark |
| **Display glass**: a solid dark face with a sheen | figures and pictures behind a cover: LCD readouts, dials, Terminal's and Video's screens | the accent, in its digits and needles; the glass keeps its colours |
| **Paper, wood, metal and leather** | a few apps whose object is made of them: Notes, Calendar, Paint, Music | nothing; they keep their colours |

What holds them together:

- **One light.** It comes from above. Every raised thing has a lit top edge, a dark outline and a short shadow below. Every sunk thing has its shadow inside the top and a lit lip below.
- **One set of states.** A key presses in, a chosen thing carries the accent, and focus is a ring, on deck and glass alike ([states](#components)).
- **One accent, one tint.** The accent marks. The glass tint only colours the pane. They may be the same colour, and the marks must still show when they are.
- **One set of shapes.** Pills for keys with words, rounds for keys with icons, 12 to 14 for panels ([shapes](#space-shape-and-depth)).
- **Two materials meet at an edge.** Set one into the other, as an app's sheet of deck and Start's brushed graphite foot are set into their glass, rather than fading between them. Don't stack a see-through pane on another; what sits on glass is a lighter part of the same pane.

## Colour

Use the tokens by name (`@accent`, `@fg` and the rest in GTK CSS), never a raw hex in a view: they follow dark and light, the chosen accent and high contrast. The dark theme is the default; values below are the dark theme's (alpha first, `#AARRGGBB`).

| Token | Value | Use it for |
| --- | --- | --- |
| `@backdrop_top` → `@backdrop_bottom` | `#1C1C1F` → `#09090A`, top to bottom | the sheet of deck in every window |
| `@panel` | white at 5.5% (`#0EFFFFFF`) | panels and cards lifted off the backdrop |
| `@panel_border` | white at 9% (`#18FFFFFF`) | the hairline round a panel |
| `@card` | white at 7% (`#12FFFFFF`) | pills, badges, pressed panels |
| `@hover` | white at 10% (`#1AFFFFFF`) | anything under the pointer |
| `@border` | white at 15% (`#26FFFFFF`) | dividers, menu edges, pill outlines |
| `@field` | black at 30% (`#4D000000`) | text fields and status wells, sunk into the panel |
| `@muted` | `#969AA0` | captions, secondary text, kickers |
| `@accent` | `#C8102E` (crimson) by default | the selected thing, the primary action, today |
| `@accent_soft` | the accent at 23% | a selected row, a pill that is on, a drop target |
| `@accent_text` | the accent mixed 45% with white on dark (crimson: `#E17C8C`); the accent on light | small text in the accent: links, accent kickers, pills that are on |
| `@brand` | `#C8102E`, always | the brand mark only, whatever the accent |
| `@danger` | `#E81123` | destructive actions, a window's close button on hover |
| Menus and flyouts (`@menu`) | `#1C1C20` at 96%, white 15% edge | other programs' menus; ours are [glass](#menus) |
| Glass tint | `#101014`, the smoked glass, unless the person picks the accent or any other colour; a pale one is deepened | the [desktop glass](#glass) |
| Taskbar | the glass tint at 60% (the person's choice, 30–100%) | the taskbar and glass title bars |
| Start, sidebar and notification pop-up | the glass tint halfway from the taskbar's opacity to solid (60% gives 80%) | glass that holds text: also the clipboard history, Ctrl+Alt+Delete's menu, window previews and Voice Assistant's pop-up |
| LCD readout | the accent lit up (`lcd_digit`, made by `Crimson.Theme.lit`: its hue at full brightness, paler where needed for 4.5:1; `#F02028` for crimson) on `#0C0C0E` glass (`lcd_glass`, `lcd_edge`, `lcd_label`, `lcd_text`), the same in both themes | figures that matter (sizes, counts, totals) |
| Warning (`@warning`) | `#D99A1E` (`#A86A00` on light) | something to look at soon, never the accent: a drive nearly full, a copy under way |
| Tag colours | rose `#D65DB1`, amber, green, blue, violet, orange, teal (`tag_rose` … `tag_teal`, darker on light) | the person's own tags in Files; none is the default accent, so a tag never reads as selected |

The person can swap the accent for Blue `#0078D4`, Green `#107C10`, Orange `#D83B01`, Purple `#744DA9`, Teal `#00828A` or Gray `#5D5A58`, or for a theme pack's own colour ([theme packs](crimson-gtk/THEME-PACKS.md)). A pack's colour must keep white text on it at 4.5:1 and show against the dark backdrop at 2:1, as the listed accents do. Design so any of them works: never write "red" or "crimson" in a label, and keep the brand mark on `@brand`.

Rules:

- One filled accent element per view: the primary button (in our own programs, the key with the accent's line), or today, or the active tile. Others that are on are pressed in with an accent edge, or use the soft accent with an accent hairline off the deck. Three kinds of fill are exempt because they report state rather than ask for a press: status lamps (Welcome's steps, a REC light, the light at the foot of the taskbar's button in front), progress and your own messages in Messenger.
- Text on the accent is white. Text on graphite is the default foreground, or `@muted` when secondary. Text on desktop glass is white in both themes, or white at 72–74% when secondary (84% in an app's window, which holds more small words), with a short dark shadow; a glass title bar is the one exception, with dark letters on a white glow.
- The accent on glass is an edge, a wash of about 30% with white text on it, or a lamp. Accent-coloured text (`@accent_text`) stays on the deck, because a tint can be any colour.
- Errors use words and `@danger` for the destructive action, not the accent; with a crimson accent the two must not be confused.
- The compositor receives the accent too (snap previews, active title bars): don't hard-code crimson in C either. Open windows take a new accent as it's chosen (`Theme.follower`; draw with `Theme.accent_rgba ()`, never a copy kept from the start). A lamp that says recording stays red. One place keeps crimson on purpose: the installer, which runs before anyone has chosen an accent.

## Type

One sans family for the interface, a serif for long reading and a monospace for readouts and code. All three ship with the OS (`noto-fonts`, `ttf-dejavu`), so nothing is fetched.

| Role | Family | Size (pt) | Weight | Where |
| --- | --- | --- | --- | --- |
| Clock | system sans (Noto Sans) | 40, seconds 20 at 45% | Light | the clock panel |
| Display | system sans | 30 | Bold | an app page's title (`.display`) |
| Window or panel title | system sans | 15–21 | SemiBold or Bold | the top of a panel, an app's name in its sidebar |
| Body | system sans | 13–14 | Regular | most text |
| Caption | system sans | 12 | Regular, `@muted` | dates, sizes, hints (`.caption`) |
| Kicker | system sans | 11, letter spacing 0.8 | Bold, muted or accent | a section's label, written in capitals (`.kicker`) |
| Badge | system sans | 10, letter spacing 0.5 | Bold | a status word in capitals (`.badge`) |
| LCD digits | DejaVu Sans Mono | 26 (label 10) | Bold | readouts (`.lcd`) |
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
| Sidebar items (`button.nav`) | 10 | 12, 9 |
| Cards and panels | 12 | 14 (card), 18, 16 (panel) |
| Menus, flyouts and dialogs | 12 | 4–8 |
| The desktop's glass panels (Start, the sidebar) | 14 | 16–18 |
| A pane of glass inside a window (`.weather-glass`, `.atlas-glass`) | 10–12 | 16, 10 |
| Window corners | 10 metal, 8 glass, square when maximised | none |
| Pills, badges, status wells | 999 (fully round) | 14, 6 (pill), 8, 1 (badge) |
| App icon tiles | 54 on 240 (22.5% of the side) | the picture sits in 40–216 of 256 |
| Desktop icons | 10 | 2–6 |
| Small selections (list rows) | 6 | 2–6 |
| The snap preview | 10, inset 6 from the zone | none |

Depth is the same on both materials: things you can press are raised and lit from above, things that hold content are raised panels, and places to type or that hold a set of keys are sunk. A panel off the deck is still the backdrop plus 5.5% white with a 1-point white 9% edge, and a sunk area goes darker (`@field`). On glass a card is the pane plus 7% white, a key is the pane plus 10% white, and a well is 28% black. The compositor adds a soft shadow under whole windows (Settings → Desktop & Taskbar can turn it off).

## Icons

There are three kinds, and no emoji anywhere in the interface. [Emoji](#emoji) are for what people write.

**App icons** stand for an app wherever it appears: Start menu, taskbar, switcher, notifications, Settings, Software. Each is an object standing on one of the deck's raised keys (see [Deck](#deck)): the thing the app is in its restyle, made of the deck's materials.

- The key: graphite from `#404047` through `#2A2A2F` to `#0C0C0E`, a gloss over its upper half, a 1-point light rim inside a dark edge and a short shadow under it; corners of 54 on a 240 tile in a 256 canvas.
- The object: one thing, lit from above with a sheen across its top and a soft shadow on the key, in a few materials: porcelain and chrome, cream paper, dark glass with a curved glare, the LCD's red, walnut and maple, brass, the accent's leather. Calculator is its keypad and red display, Clock a chrome face, Notes the notepad, Voice Memos a cassette, Terminal an amber screen.
- One crimson signal (`#C8102E`) per icon, usually glossy or lit: the lamp, the needle, today, the ribbon, the equals key.
- It must still read at 20 px: no text, one object of a few large parts, details that can vanish at small sizes without the object changing.
- **Software's own apps** (Planner, Atlas, Weather and the rest of its Crimson Banner page) are shown side by side, so they're one set: a white porcelain object seen from the front, filling 44 to 212 of the 256 canvas in its longer direction, its details in one grey (`#A4A4AE`) and one part in crimson. No wood, cream paper, brass or second colour. Build a new one from `white ()`, `SOFT` and `RED_EDGE` in `branding/app-icons.py`.
- Sources: `branding/app-icons.py` draws them with the materials in `branding/deck_art.py` into `branding/src/apps/*.svg` (Software's apps into `branding/src/app-*.svg`); `branding/render.py` renders them to `assets/apps/{id}.png` at 128 px and `apps/*/icon.png`.
- An app without a picture gets its line icon, or its initial, white on the same key (`Icons.plate` in `shell/src/look.vala`).
- **Other programs** follow the same rules through the **Crimson Banner icon theme** (`icons/CrimsonBanner`, `branding/icon-theme.py`): a program with a general job gets a drawing of it on the key; a program with a brand keeps its own mark. Never redraw another project's logo.
- **Firefox** takes the house look through a theme of its own (`packaging/firefox`): the key's graphite and the taskbar's sheen on the tab strip when dark, soft grey and white when light. It names its accent keys as `AccentColor` and `AccentColorText`, so Firefox uses the one chosen in Settings, which reaches it through GTK.

**Folders, the Trash and files** are objects rather than programs, so they stand on their own with no key under them. They're made of the same glass (`branding/file_art.py`, in the icon theme's `places` and `mimetypes`), and other programs show them too.

- A folder is a graphite back with papers in it behind a pane of clear glass, its label crimson. Home and the usual folders have a mark cut into the pane.
- The Trash is a glass bin with a chrome rim and a crimson band; paper stands in it when it's full.
- What you read or edit is paper under a glossy cover (text, documents, sheets, slides, PDFs, web pages, fonts, archives). What you look at, hear or run is a sheet of smoked glass (pictures, sound, film, scripts, programs, anything unknown).
- All are lit from above with a short shadow and a light rim, so they show on a dark wallpaper and on a pale one, and each has one crimson signal that follows the accent.

**Line icons** label actions, menu items, settings and file kinds: the icon theme's symbolic icons, and our own drawn on the same grid where one is missing.

- A 24 grid; everything drawn inside 2.5–21.5.
- 2-unit strokes, round caps and joins; corners rounded at radius 2 (2.5–3 on large boxes); circles as true arcs.
- They take the colour of the text around them: white on the accent, muted when the label is muted.
- Sizes: 16 in menus and lists, 18 in toolbars and panels, 20–22 in navigation.
- A new icon is drawn with the same construction and a plain name (`chevron-left`, `bell-off`). Draw it next to its neighbours at 16 and 24 before committing.

### Emoji

Emoji belong to what people write, so they appear in their text and in the panel they pick them from (Super+.), and the interface itself still has none. The everyday ones are our own drawings, like enamel pins: they are lit from above, have a fine rim, and use the deck's materials.

- **Faces** are brass in a gold rim, with a gloss over the forehead, ink-brown features and a crimson mouth. Only the angriest is crimson.
- **Hands** start in the same brass and come in Unicode's five skin tones, with a crimson cuff.
- **Hearts and signs** are glossy enamel. **Things** are porcelain, chrome, brass and paper, as on the app icons, with one crimson part where it suits them.
- Each must read at 20 px and stand on a dark page and a pale one, so each has a dark outline of its own.
- Every one is a standard Unicode emoji and keeps its meaning. Don't draw one that would be read differently elsewhere. The hammer and sickle (☭) is the exception: Unicode has it as a plain symbol, so other systems show it in black, and here it is drawn in colour everywhere.
- Sources: `branding/emoji_art.py` draws them into `assets/emoji`. `branding/emoji-font.py` puts them into a copy of Noto Color Emoji, called Crimson Emoji, which draws the rest.

## Components

Reach for these before making anything new; they are classes in `crimson-gtk/data/base.css` or helpers in `crimson-gtk/theme.vala`, under the names below.

| Component | Class or helper | Looks | Use it for |
| --- | --- | --- | --- |
| Primary button | `button.primary`; on the deck `.raised-key.accent`, `button.pill.accent` | a [glass and chrome key](#glass-and-chrome-keys) with a line of the accent inside its rim (flat accent, radius 8, off the deck) | the one main action of a dialog or page |
| Flat button | `button.flat` | no fill until hovered | toolbars, secondary actions, icon buttons |
| Pill | `button.pill`, `Crimson.pill` (`.accent`, `.on`, `.large`) | fully round, 11.5 bold, glass and chrome | actions in an app's pages; `.on` for a choice that is set, and `Crimson.pill_choice` for one of several |
| Sidebar item | `button.nav` (`.on`) | radius 10; the one in use is a [glass and chrome key](#glass-and-chrome-keys), lit from its foot | an app's pages, Settings' sections |
| Panel and card | `.panel`, `.card`, `Crimson.panel` | 5.5% white, hairline, radius 12 | a group of related content |
| Quick tile | `button.tile` (`.on`) | accent fill when on | Quick Settings toggles |
| Kicker | `.kicker`, `Crimson.kicker` | 11 bold capitals, spaced | a section's label above its content |
| Badge | `.badge` (`.accent`) | round, 10 bold capitals | a state word: OPEN, EXAMPLE, ON THIS COMPUTER |
| LCD readout | `.lcd`, `Crimson.lcd` | dark glass, digits in the accent lit up | figures that matter: counts, sizes, totals |
| Menus and flyouts | GTK's popovers, restyled (`crimson-gtk/data/glass-menus.css`; `popovers.css` for other programs) | [glass](#menus) in our programs, graphite at 96% in others, radius 12, a 16 px line icon on each item | context menus, drop-downs, the shell's panels |
| Toast | `.toast` | graphite card, app icon, title, one line | notifications |
| Field | `entry.pill-field` and the default `entry` | sunk (`@field`), radius 8 | text input, search |
| Tabs | `.deck-seg` round pills, or `stackswitcher.deck-tabs` | pill keys in a tray of brushed graphite, the chosen one pressed in and lit from its foot | a window's two or three views (Clock, Messenger, Start) |
| App header | `Crimson.app_header`, `.app-header` | the app's picture at 30, its name 17 semibold; the app's own actions on the right | the top of a small app: Calculator, Clock, Calendar, Camera, Notes, Voice Memos, Screenshot, Screen Recorder, Disks |
| Empty state | a centred stack: line icon at 22–28 (55%), a semibold line, a caption | quiet, inside the panel it stands for | an empty list or preview: say what goes here and how to put it there |
| Notepad | `RuledPage`, `NoteRibbon` (`utilities/src/notepaper.vala`), `.notepad` and `.note-cards` (`utilities/src/common.vala`) | skeuomorphic: cream paper with blue rules under each laid-out line and a double red margin, the first line set as a bold serif heading, under a stitched binding in the accent's leather (`shade(@accent)`), a few sheets' edges and a shadow below; a ribbon in the accent hangs from the binding while the note is pinned; the list is paper index cards, the open one marked by an accent edge. The paper keeps its colours in both themes, as the LCD's glass does; high contrast turns it black with white edges | Notes only |
| Deck keys | `.raised-key` (`.accent`, `.latched`, `.fn`), `.key-tray`, `.lcd-glass`, `.lit-pill` (`.on`), `list.till-roll`, `list.cassette-labels`, (`utilities/src/common.vala`); for a whole window `window.deck-look` with `.deck-seg`, `.deck-sunk`, `.deck-raised`, `.deck-dome`, `button.deck-key` (`crimson-gtk/data/deck.css`, in every program's own sheet but not GTK 4's theme folder) | [glass and chrome keys](#glass-and-chrome-keys), graphite trays, LCD glass, lit pills, domes; see [Deck](#deck) | every restyled app and the desktop |
| Capture deck | `CaptureDeck` (`utilities/src/capturedeck.vala`) | the stage (the take, the camera or a list of takes) with its actions and the status under it and the newest takes below; a column of 232 on the right with the readout (`.lcd`), the one main button, what to capture as `.on` pills and the options; under 640 wide the column moves under the stage | apps that capture something: Screenshot, Screen Recorder, Voice Memos, Camera |

**Button order.** The action comes first and Cancel last, at the right of the row: `Save`, `Cancel`; `Erase and format`, `Cancel`. The main action is `button.primary` (or `.danger` when it destroys something), Cancel is plain and answers Esc. Close-only dialogs have one button, Close.

A [glass and chrome key](#glass-and-chrome-keys) shows its states with light, as described there. For everything else that can be pressed, such as list rows and cards, they are:

| State | On the deck | On glass |
| --- | --- | --- |
| Hover | background +10% white (`@hover`) | +10% white |
| Pressed | an inner shadow, down a point | an inner shadow over 22% black |
| Selected or on | pressed in with a 1-point accent edge and a faint glow, text in `@accent_text` | a 26–30% accent wash with a 1-point accent edge and a faint glow, text white |
| Keyboard focus | a 2-point accent ring, 2 outside the control, only after Tab | the same ring; on the taskbar and in Start it is white and 3 inside |
| Disabled | 45% opacity, no hover | the same |

Off the deck, in a plain GTK window, pressed is 7% white (or the accent at 75%) and selected is the soft accent fill with an accent hairline. There the single main action is filled with the accent; in our own programs it has the accent's line instead.

### Glass and chrome keys

The look chosen for buttons on 26 December 2026. Every program of ours has it, and so do Start, the panels, the lock and login screens and the installer. Where the notes on an app below speak of raised keys, they are made of this. So are drop-down fields and a window's title-bar buttons. What isn't a button borrows its parts, below.

- **One material.** Every key is dark glass in a chrome rim, with the same graphite gradient, reflection and faint light at its foot as Back and Forward. It is the same in dark and light. The main action has it too, and is never filled with the accent.
- **The accent is a light, not a fill.** It glows from the key's foot under the pointer, and stays lit while the key is chosen or its menu is open: a glow always means on, or about to be pressed. A chosen or pressed key is also darker, as if pushed in. On a long key the light stays in the middle, no wider than on a short one. With nothing to do, the light goes out and the chrome dulls.
- **A line for the main action.** The main one of several (Move here, Rename) has a thin line of the accent just inside its rim, one that destroys something has it in `@danger`, and a tag in the tag's own colour. It doesn't glow at rest, so it isn't taken for a chosen one.
- **Two levels.** Navigation, the open tab, the main action and a panel's own actions have the full chrome. An extra has a thin, dull rim that turns to chrome under the pointer: a bookmark, a tab that isn't in front, a choice that isn't chosen, a small key in a row, the way out at a panel's foot. Such a key at a panel's foot is as wide as its words.
- **Keep the layout and the icons.** Restyling changes what a button is made of, not its shape or place. Pills stay pills in their tray, a square menu key stays a tile with corners of 9, and line icons stay. Only Back and Forward, and Crimson Online's and Encyclopedia's toolbars, are rounds with solid signs.
- **Metal holds what belongs together.** Back and Forward are set in one plate of brushed graphite, the larger one first. A row of pills has a tray of the same metal: views, filters, the Shelf's keys. Words on a dialog, in the details or in a line of text stand without one, 28 high, or 24 beside small text (`.mini`).
- **Size to the place.** The large plate is for a window's own toolbar. A preview, a dialog or the foot of a panel takes the small tray: keys 24 high, in a tray of 30.
- **Line them up.** Keys side by side have rims of one height on one centre line, so a single key beside a tray has a small tray of its own. Words are centred by their capitals, on the middle of the icons beside them.
- **On a light sheet** a key stands in a silver recess 2 wide, shaded above and lit below. A tray is its own recess, and dark glass needs none.
- **Switches** beside these keys are of the same glass: a dark groove in a chrome rim, lit in the accent while on, with a knob of turned metal.
- **What isn't a button** has the same parts, so nothing beside a key looks like another system's. The place in use in a sidebar is a key lit from its foot, and the other places stay bare. Sliders and progress bars are the switch's groove, and a slider's knob its turned metal. A tick box is a small well in a chrome rim, lit while ticked; on a light sheet an empty one is pale, since a dark one would look ticked. A chosen card (a theme, a drive) keeps its own ground, with the rim round it and the light at its foot. The plate of the app in front on the taskbar has the rim too. Rows of a list, paper and pictures have none of it.
- **High contrast** has no glass or metal: black, a white edge, and #FFD700 round the chosen one.

| Key | Helper (`crimson-gtk/navkeys.vala`) | Use it for |
|---|---|---|
| Round | `Crimson.nav_key`, `Crimson.nav_menu`, with `Crimson.NavPlate` for the pair | Back and Forward |
| Pill with an icon | `Crimson.icon_key` in a `Crimson.KeyTray` (`.small`) | views, previous and next |
| Pill with words | `Crimson.word_key` in a `Crimson.KeyTray` (`.small`) | an action, the main one too |
| Pill with a menu | `Crimson.word_menu` | Open with, a search's date and size |
| Key with buttons on it | `Crimson.KeyBox` | a tab, with its cross |
| Tile | `Crimson.icon_menu` with a corner of 9 | a window's menu |
| Round what's on it | `Crimson.key_round`, with a corner of 10 for a tile | a name that may be cut short, an icon over its name, a colour to choose |
| Extra | the class `quiet` on any of them, or `mini` in a row | bookmarks, Open Downloads folder |
| Switch | none: every `Gtk.Switch` has it | a setting that is on or off |
| On a page of Crimson Online's own | `.key` (`.main`) in `browser/data/keys.css` | Home, the Library, the Extension Store, a page that didn't load |

Most buttons need no helper. `crimson-gtk/data/keys.css` gives the material to every ordinary button: `Crimson.pill`, `.primary`, `.deck-key`, `.raised-key`, a dialog's buttons and a button with no class at all. It loads above an app's own sheet, which sets a key's size and corners but not its material. There `.accent` or `.primary` is the main action, `.danger` one that destroys, `.on` or `:checked` the chosen one, and `quiet` an extra. `flat` leaves the material out, for a button that is only its words or icon. The helpers above draw the same faces for a window's own toolbar.

`KeyFace.chosen` keeps a key lit, the class `main` gives it the accent's line, and `risky` that of `@danger`. A program that calls `Crimson.glass_pills ()` as it starts gets these keys from every `Crimson.pill ()`, its questions' (`Crimson.ask`) among them, and in its print prompt. `Crimson.glass_key` makes one of a button that has words or an icon already. These keep their own look: the path, column headings, and the bare cross on a tab or a card.

## Deck

The deck is what the work in every program of ours is built from: a piece of equipment made of the theme's own backdrop, so it follows dark and light, lit from above. In a window it is a sheet set into the [glass](#an-apps-window).

| Part | How it's made | Class |
| --- | --- | --- |
| Raised key | a [glass and chrome key](#glass-and-chrome-keys) | `.raised-key`, `button.pill` and `button.deck-key` in `.deck-look` |
| Main key | the same with a line of the accent inside its rim; the one main action | `.accent` |
| Latched key | pressed in, and lit from its foot while something runs (Record, Play, Shuffle) | `.latched` |
| On or chosen | a key is pressed in and lit from its foot, its words white; a place or a row has a 1-point accent edge and a faint glow, its text in `@accent_text` | `.on`, `:checked`, `.lit-pill.on` |
| Tray and well | a tray for a set of keys is brushed graphite with a lit lip; a well for a list or a field is darker, with an inner shadow from the top and a light lip below | `.key-tray`, `.deck-seg`, `.deck-sunk`, `stackswitcher.deck-tabs` |
| Sheet | the work's ground: the backdrop's gradient with corners of 10, a dark outline and a lit lip, set into the window's glass | `.deck-sheet`, `Crimson.deck_sheet ()` |
| Open documents | raised pills side by side, the one in front pressed in as a chosen key is; each is one key, so its label has no face of its own and its close button only a round under the pointer | `.deck-tab`, `.on` |
| Raised panel | a panel or card lifted the same way as a key, without the press | `.deck-raised`, panels and cards in `.deck-look` |
| Slider | a round knob of turned metal in a dark groove with a chrome rim, the part up to it lit in the accent | `scale` in `.deck-look` |
| Glossy dome | a round with a highlight across its top: avatars, counts, lamps | `.deck-dome` |
| Display glass | lit digits, a dial or a screen under a cover: an inner shadow and a sheen over a solid dark face | `.lcd-glass`, `Gauge`, `.term-glass` |
| Paper | cream paper that keeps its colours in both themes: Notes' notepad, the till roll, cassette labels, Calendar's pad | `RuledPage`, `list.till-roll`, `list.cassette-labels` |

Shapes: a key with words is a pill; a key with only an icon is round, or a rounded square of 8 on a toolbar; trays round their keys' shape.

Where the classes live: the keys, trays, LCD glass, lit pills and paper for the utilities in `utilities/src/common.vala`; a whole window with `window.deck-look` and `.deck-seg`, `.deck-sunk`, `.deck-raised`, `.deck-dome`, `button.deck-key` in `crimson-gtk/data/deck.css`, which every program's own sheet includes but GTK 4's theme folder for other programs leaves out. In a `.deck-look` window the panels and cards are raised, the sidebar's place in use pressed in, the fields sunk and the pills raised keys (sentence case kept as each app has it). An app's own stylesheet must leave those properties alone, since it sits above the shared one. What sits on a window's glass is in `crimson-gtk/data/glass.css`, which loads above every app's own sheet.

High contrast flattens all of it, whichever theme is chosen: no gradients, shadows or glow, black with white edges, and a 2-point `#FFD700` edge on whatever is on, chosen or latched.

## Glass

Glass is the system's own material: the desktop's surfaces and the frame of every app are panes of it. It lets the person's wallpaper and windows show through, so the desktop feels laid over their work rather than in front of it. It is smoked, tinted and lightly frosted: what is behind it is a little out of focus, and the light is the deck's.

### How a pane is made

From the back to the front:

1. **What's behind it, softened**: redstar-comp puts a blurred picture of the screen under each pane, so words and edges behind it don't run into the words on it. The tint lies over it, so a more solid pane shows less of it. The compositor adds it to app windows, glass frames, the taskbar, Start, window previews, our programs' menus, the sidebar, notifications and the on-screen keyboard by itself, and a view does nothing for it. A pane an app lays over a picture of its own (Weather's, Atlas's) has none, and other compositors draw none, so a pane has to read without it.
2. **The tint** at the pane's opacity: `Crimson.Theme.taskbar_tint ()` gives the colour, and `Crimson.Theme.glass_from_settings ()` the colour and opacity together.
3. **A frost**: a white wash of 5–6%, so it reads as a pane and not a hole. Start has a faint graphite gradient instead.
4. **The light from above**: a white sheen that is strongest at the top edge and gone by about the middle.
5. **Reflections**: one or two wide, soft streaks leaning across the pane, 3% white on the taskbar, title bars, sidebar and pop-ups, at most 4.5% on Start and 7% on Weather's small panes. They never move, and they stay put when the pane is resized. Anything stronger shimmers on a long bar.
6. **The edges**: a dark line outside (55–62% black) and a lit line inside (16% white or more, brightest along the top).

### Tint, opacity and blur

The person sets one glass for the whole desktop in Settings → Appearance → Glass, or takes it from a [theme pack](crimson-gtk/THEME-PACKS.md).

| Setting | Values | What it does |
| --- | --- | --- |
| Taskbar tint, or Glass tint (`TaskbarTint`) | unset for the smoked `#101014`, `accent`, or any `#RRGGBB` | colours every pane; a pale colour is deepened in its own hue until white text would keep 4.5:1 on the solid colour, and Settings shows that deeper shade |
| Taskbar opacity, or Glass opacity (`TaskbarOpacity`) | 30–100%, 60% at first | sets the taskbar; the rest follow it, below |
| Glass blur (`GlassBlur`) | 0–100%, 50% at first | how soft what's behind every pane is; at 0% the glass is clear and no blur is drawn. Theme packs leave it as it is |
| Window title bars (`WindowChrome`) | `metal` (the default) or `glass` | whether windows are framed in the same glass |

| Surface | How opaque | At 30% | At 60% |
| --- | --- | --- | --- |
| Taskbar, and the frame of the window in use | as set | 30% | 60% |
| Frames of the other windows | three quarters of that, at least 20% | 23% | 45% |
| Start, the sidebar, the clipboard history, Ctrl+Alt+Delete's menu, notifications, window previews, Voice Assistant's pop-up | halfway from that to solid (`Panels.glass_alpha ()`) | 65% | 80% |
| Weather's panes and the coming hours on its large tile | as set, at least 50%; with a coloured tint, a deeper shade of it and at least 76% (`glass_colour ()`) | 50% or 76% | 60% or 76% |
| An app's window, every menu, drop-down and flyout, and the on-screen keyboard | as Start, at least 76%; with a coloured tint, a deeper shade of it and at least 88% (`window_glass_colour ()`) | 76% or 88% | 80% or 88% |
| Theater Mode's panes over its lit wall, `.pane` | as Weather's | 50% or 76% | 60% or 76% |
| Theater Mode's lists, keyboard, film controls and signs, `.pane.solid` | as an app's window | 76% or 88% | 80% or 88% |
| Atlas's panes over its map | as Start, at least 90%, since the map under them has words of its own | 90% | 90% |

The more words a pane holds, the more solid it is. A new surface takes one of these six rules rather than an opacity of its own.

### An app's window

Every window and dialog of ours is built the same way, so a person who knows one knows the rest:

- **The pane is the window** (`Crimson.glass_window ()`). It is one piece of glass from edge to edge, the same in light and dark, and it follows the tint and opacity while the window is open.
- **What steers the app sits straight on the pane** (`Crimson.on_glass ()`): the places on the left, the title and its keys along the top, open documents, the status and a dialog's buttons along the foot. These have no ground or border of their own.
- **The work is on one sheet of deck** (`Crimson.deck_sheet ()`), which follows light and dark. Say what it is next to (`under-bar`, `over-foot`, `beside`), so the strip of glass round it is 8 points wide wherever there's no bar. Full screen has the work alone, `bare`.
- **A simple window or dialog** hands its box to `Crimson.glass_page ()`, which leaves the head and the foot on the glass and moves the rest onto the sheet.
- **An object keeps its own ground** where it is the work: Terminal's screens, Video's set and the game cabinets are set into the glass where the sheet would be.

### Menus

Right-click menus, drop-downs and flyouts are panes of the same glass, in the desktop and in every program of ours. The words are white in both themes, and a drop-down's chosen item has its tick. GTK makes many of them itself, so every popover is styled and a view does nothing for it. One with a pane of its own (Start, the window previews, the taskbar's names) has the class `.own-glass`. A button in a menu that shows a colour sets it above the glass's sheet, at `APPLICATION + 11`. Other programs keep the solid graphite or white menus of the GTK theme.

### What sits on glass

Parts on a pane are made of the same glass, lit the same way:

| Part | How it's made |
| --- | --- |
| Card or tile | 7% white with a gloss over its upper half, a lit top edge and a dark outline |
| Raised key | a [glass and chrome key](#glass-and-chrome-keys), as on the deck |
| Well, search or field | 28% black with an inner shadow and a lit lip below; the accent edge while typing |
| Chosen row or key that is on | dark, and lit from its foot in the accent, with a thin silver edge |
| Rule | a dark hairline with a light one beside it |
| Set-in metal | brushed graphite, for a strip of keys such as Start's foot |

### Fixed smoked glass

Alt+Tab's panel, Task View's wall, the desktop's name, volume and keyboard light signs, the taskbar's tooltips, the lock screen's field and the login card are smoked glass with colours of their own. They are always dark and take no tint: 92–96% opaque over windows, and about 60–80% over the lock and login screens' darkened wallpaper. They show for a moment over anything, or before anyone has signed in and chosen one. They have the lit top edge, dark outline and shadow of every pane, and no reflections.

### Rules for glass

- Use it for the desktop's surfaces and for an app's window as [above](#an-apps-window). Panels, cards, lists and pages are deck, on the sheet. An app may lay glass over a picture of its own, as Weather does over its sky, Atlas over its map and Theater Mode over its lit wall. It is never a decoration for a plain panel.
- Take the tint and opacity from the settings through the helpers above. Never write a glass colour into a view.
- Design every pane over a white window, a dark window and a busy photo, with the smoked glass, the accent and a pale tint, at 30%, 60% and 100%.
- Keep paragraphs off the taskbar and title bars. Long text goes in a more solid pane, a well or the deck.
- Keep it cheap. Title bars are redrawn on the thread that moves the pointer, and `compositor/test/titlebar-shot.c` fails a glass bar that takes over 20 ms.
- The blur is drawn again only when something behind a pane changes, and `compositor/test/blurtest.c` checks that it is.
- High contrast has no glass. Panes go solid black with white edges, title bars go back to metal, and what is on or chosen gets a 2-point `#FFD700` edge.

### Where glass lives

| Code | Draws |
| --- | --- |
| `Crimson.Theme.taskbar_tint ()`, `glass_from_settings ()` in `crimson-gtk/theme.vala` | the tint and opacity, for everyone |
| `Look.taskbar_glass ()` in `shell/src/look.vala` | the taskbar, Start, notifications and window previews |
| `panel_glass ()` in `utilities/src/panels.vala` | the sidebar, the clipboard history, the emoji and Ctrl+Alt+Delete's menu, `window.crimson-panel.glass` |
| `Crimson.glass_css ()`, `Crimson.glass_colour ()` in `crimson-gtk/theme.vala` | panes an app lays over a picture of its own: Weather's, `.weather-glass`, and its Start tile's hours, `.live-hours`; Atlas's, `.atlas-glass`; Theater Mode's, `.pane` (`Look.glass ()`) |
| `Crimson.glass_window ()`, `on_glass ()`, `deck_sheet ()`, `glass_page ()` and `window_glass_colour ()` in `crimson-gtk/theme.vala`, `data/glass.css` | an app's window and what sits on its glass |
| `Crimson.Theme.glass_sheet ()`, `data/glass-menus.css` | menus, drop-downs and flyouts, and what sits on them |
| `view_glass ()`, `popup_glass ()` in `compositor/redstar-comp.c`, `compositor/glassblur.c` | the softened background, and which windows get them |
| `glass_paint ()`, `titlebar_glass_side ()` in `compositor/titlebar.c` | glass window frames |

## Where it's used

### The apps

Every app is a pane of glass with its work on a sheet of deck ([an app's window](#an-apps-window)). These notes say what each adds to it.

- **Calculator**: keypad in a tray, the display, 2nd and hyp, its history on a till roll.
- **Clock**: the stopwatch and the timer on the display, raised keys, laps on a till roll.
- **Voice Memos**: the time on the display, a Record key that stays down while recording, a cassette in a sunk deck under it drawn in Cairo (`Cassette`, `utilities/src/cassette.vala`, `.cassette-well`) labelled like the memo list with the chosen memo, whose REC lamp lights in the LCD's red and whose tape winds from reel to reel while recording, hubs turning while recording or playing unless motion is reduced, raised take keys with Play down while playing, memos as cassette labels.
- **Calendar**: a desk calendar: the month on a cream pad under a binding in the accent's leather, the chosen day ringed in the accent as with a pen and busy days washed in it; the day as a block calendar's tear-off page, its month on an accent band; the events on a ruled agenda page with a red margin; Today and Add as raised keys; `.desk-calendar`, `.day-page`, `.agenda-paper`, `list.agenda-page`.
- **Camera**: the viewfinder in a metal bezel with corner brackets and a focus circle over the picture, the time under glass, the shutter as the main key, which stays down while a video records, Photo and Video as lit pills, the recent photos as white-bordered prints; `.camera-bezel`, its prints `.capture-prints`.
- **Screenshot and Screen Recorder**: the shared capture deck: the time under glass, the start key a raised key that stays down while running (`CaptureDeck.running`), modes as lit pills, recent captures as prints (`.capture-prints`), recordings as cassette labels.
- **Task Manager**: an instrument panel: CPU, memory and, where the driver tells it, graphics memory on dials drawn in Cairo (`Gauge`, `utilities/src/gauge.vala`, a chrome bezel, black face, amber band past `warn_from` and the accent's needle, plain in high contrast) with their figures under LCD glass, processes on a till roll, End task as the main key. Specifications, the second of its deck tabs, has a panel for each part of the computer, its picture at the end: the part itself on the deck's key, as [app icons](#icons) are drawn.
- **Disks**: the size and free space under LCD glass, the partition bar in a key tray, a FULL dial for a mounted partition, raised keys.
- **Backup**: a DRIVE dial and USED readout for the backup drive's room, raised keys from `raised_key ()` in sentence case, marked `.word-key`.
- **Image Viewer**: a fitted picture as a print on a white mount over dark felt, not in full screen; the thumbnails on a film strip with sprocket holes; the zoom under LCD glass.
- **Video**: the picture in a set's case with a rounded screen under a curved glass sheen, both dropped in full screen; raised dark transport keys, Play the main key; the deck's display under LCD glass.
- **The games**: in `play.vala`: `game_key ()` for raised keys, `score_lcd ()` for the score under LCD glass, `cabinet ()` setting the board in an arcade bezel, `.game-cabinet`; Blocks, Gems and Ping Pong in the cabinet, Chess with a walnut board seen from high enough that no piece hides another's square, and beside it a column with both players, what they've taken on baize, `.chess-tray`, and the moves on a till roll (`utilities/src/chesspanel.vala`); in high contrast its board is flat, black and grey, Mahjongg's tiles on green baize, `.game-baize`.
- **Music**: always dark, like Video: albums on the shelf in jewel cases with a hinge and a sheen, `.jewel-case`; the deck's faceplate as a hi-fi unit with a screw in each corner, `.hifi`; the booklet as cream liner notes with a serif title, `.liner-notes`; raised dark transport keys that stay down while Shuffle or Repeat is on, Play the main key; the display under LCD glass.
- **Terminal**: each pane a screen with rounded corners under curved glass, `.term-glass`, in a monitor's bezel made of the theme's own backdrop, the split between panes part of the bezel. After cool-retro-term but legible: a new profile starts on the Amber Phosphor scheme (Green Phosphor beside it), each ANSI colour drawn 45% of the way to the phosphor so the hues still tell apart, with faint scan lines and the phosphor's glow under the glass and no curvature, flicker, noise or burn-in; a saved profile keeps its scheme, and other schemes get the glass alone.
- **Wallpapers**: each wallpaper a print in a wooden frame on a cream mat, its size on a brass plaque, the chosen one ringed in the accent, the preview framed the same way, the colour swatches glossy drops of paint. The nebulae, Folds, Ember, Threads and Porcelain are shown in the person's accent, here and on the desktop (`crimson-gtk/accentpicture.vala`); a plaque under each says so. Those with the emblem on them stay crimson.
- **Paint** uses a walnut tool cabinet (`.paint-taboret-wood`) beside a canvas on dark felt (`.paint-desk`). The ivory keys in the recessed tray (`.paint-tray`) pair coloured illustrations with short labels. The three rows group painting tools, selections and sampling with text, then lines and shapes. The active key presses in and shows its settings below. High contrast uses symbolic icons and a gold outline. The magnifier sits on the top bar beside the file and history controls. The maple palette (`.paint-palette`) holds two colour wells with selectable hex codes, a swap key, eight presets, a colour wheel and a brightness slider. Click a well to open the chooser. On the wheel and canvas picker, left-click sets colour 1 and right-click sets colour 2. The wheel also supports the arrow keys and Enter. The cabinet scrolls in short windows.
- **Files** (scoped to `window.files-window`): every button is a [glass and chrome key](#glass-and-chrome-keys); the tabs are pills of it, the open one pressed in and lit in the accent; Back and Forward are Crimson Online's keys; the view keys are pills of the same glass and chrome in a tray of the plate's brushed graphite, and Menu a tile of it, with line icons; the view in use is pressed in and lit from below in the accent (in high contrast, a #FFD700 edge); the kind filters are a small tray of pills, the chosen one lit; the place in use lit from its foot; in the grid files as raised cards, pictures as prints, and folders as the [glass folders](#icons) of the desktop, as in the details and the large preview; drive usage and transfer progress in the same sunk groove with the same glossy accent, amber only for a drive over 85% full; the Shelf an actual shelf, apart from the status: a recessed back wall and a ledge along its foot that its files, as raised cards, stand on, casting shadows, with its keys in a small tray, Move here lit; the status under glass in a dark bezel; in the details the preview in a sunk well. Space opens the preview large, the same well filling a window of its own over the file's name, its facts and a small tray of the same pills to the files beside it, and Open the same pill in a tray of its own; files under a selection box look selected while it's drawn.
  In a narrow window, keep the filename and its extension in view. In search results, keep the containing folder before the size. Details waits for a selection in a search. In a narrow or split view, F9 opens Details over the list and leaves the Shelf and transfer controls in reach.
  When space runs short, Search takes the place of the path while in use. More holds the extra filters. The Shelf's count opens the same cards above the ledge. The transfer strip keeps the destination, progress, percentage and Stop key together. In high contrast both bars use the shared flat black and white treatment.
- **Messenger** (`.deck-look`): the pages as keys in a sunk tray, the people in a sunk well with the chosen one pressed in, the conversation on a raised panel with its messages as glossy raised bubbles, yours in the accent; avatars, the unread count and the network lamp as glossy domes; the box to write in sunk; each Network card a raised panel.
- **Studio** (`.deck-look`): the three new-file cards as large raised keys that press in, the recent files in a sunk well, `.studio-well`.
- **Writer, Sheets and Slides** (`.deck-look`, from `office.vala` and Writer's own sheet): the tools as small raised keys on a raised bar, a format that is on pressed in and lit from its foot, separators cut into the bar, the contextual strip and the side list sunk with the chosen row pressed in, the title, the open documents' tabs and the status line on the glass.
- **Settings** (`.deck-look`, `data/settings.css`): the sidebar's page in use pressed in, the search sunk, each group a raised panel, the theme miniatures as raised keys that press in when chosen, the menus as raised keys, the accent colours as drops of glossy enamel drawn in Cairo. A setting is one row everywhere (`settings_labelled_row`): its name, a line on what it does where the name isn't enough, its control at the right, and a hairline before the next. Word keys sit side by side under the rows (`settings_key`). Four pages have a drawing that works (`utilities/src/settings-pictures.vala`): Displays has the screens to drag beside each other, Sound a row of lamps for the microphone, Power the battery, and Mouse a place to try the buttons and wheel. No setting can be changed only in a drawing.
- **Software** (its own sheet, `window.sw-window`, since it builds apart from the utilities): the programs' cards, sources, chips and pills as raised keys, the chosen place, category or filter lit from its foot, the featured app a raised panel and the search sunk. The letter icons are glossy tiles. A program has one key for what it can do now; the rest is in a menu or on its page.
- **Welcome** (`.deck-look`): the themes as raised keys pressed in when chosen, the accent colours as round glossy enamel, the steps as lamps lit in the accent, the shortcuts as raised keycaps.
- **Weather** (`.deck-look`, `apps/weather/src/station.vala`): a weather station. The conditions now are written on a pane of glass with the sky behind it, painted as on Start's Weather tile (`SkyArt` and `sky_css ()` in `apps/weather/src/skyart.vala`, shared with the shell), reflections leaning across it, `.sky-window`. Laid over the sky are two panes of the desktop's [glass](#glass), `.weather-glass`, with a harder-edged gloss than the desktop's own. One frames the display with today's high, low and chance of rain. The other holds six instruments drawn in Cairo with their figures beneath: wind on a compass, pressure, humidity and the UV index on dials (`Dial`), the day's light on a 24-hour face, and rain in a glass gauge. The next 24 hours are on a recorder's chart paper in a sunk tray (`HourChart`, `.weather-chart`): the temperature a line in the accent's ink, the chance of rain blue bars, the night shaded. The week's days and the sidebar's places have small panes of their skies, `.sky-small`, and each day's range is a filled tube. Under 1100 wide the instruments stand three to a row; under 820 the display moves under the sky and the places fold behind a key. Official alerts stand above the station on a raised panel, each with a warning sign, its name, how grave it is in a badge and a red edge, so nothing rests on the colour alone; with none in force there is only a line of small text.
- **Atlas** (`.deck-look`, its own parts in `apps/atlas/src/window.vala`): a chart under glass. The map fills the window, set in a raised metal bezel, `.chart-bezel`. Panes of the desktop's [glass](#glass) lie over it, `.atlas-glass`: finding a place, with Route and Measure as raised glass keys; the route's panel in its place, each step with an arrow bent the way to turn (`StepArrow`); what's shown and its colours; and round keys to zoom. The position, a route's time and distance and a measured distance are under LCD glass. The maps on this computer are in the sidebar, each with a small print of itself (`MapThumb`). On the map, roads are amber and sand so that the accent marks only the route, the pin and what's measured. Under 900 wide the sidebar gives way to a Menu key.
- **Theater Mode** (`apps/theater`, its own sheet, `data/theater.css`): a dark cinema for a television seen from three metres, so it's always dark. The one bright thing is the marquee (`Marquee`, `apps/theater/src/marquee.vala`): a lit milk-glass sign on rails, black condensed capitals on clear plates, naming what the arrows point at, with a line under it that begins in the accent. It goes out as a film starts. The wall round it is lit by whatever is chosen (`Room`, `src/room.vala`): its picture far out of focus, or a site's colour, never lighter than 9.5% of white's luminance, so quiet words keep 4.5:1 (`wall_lit_by ()`, `src/light.vala`, which the tests measure). It changes over 0.4 s once the ring has settled, and at once with motion reduced. What steers and what holds words are panes of the desktop's glass over that wall: the places, the sites' tray, an album's songs, the directory's cards. A list or the keyboard has what's behind it blurred through the pane (`Frost`). Pictures stand on a glass shelf that shows their feet again, each behind glazing of its own. A film without a poster is lettered on enamel in a tag colour, and websites are glossy enamel keys, which take the site's own picture once it comes. What's chosen has a white ring inside an accent one, which shows on any picture. Measures are in `u`, 1/1080 of the screen's height, and no words are under 21u. Capitals are for the marquee alone. High contrast turns the marquee black with a white edge and the ring gold, and leaves out the lit wall, the glass and the reflections.
- **Site Builder** (`apps/sitebuilder`): the pages and parts on the glass, the page being written on a sheet in the middle and its form on
  another beside it. The page keeps the look its readers get, from the homepage template; only the picked part's outline and keys are the
  app's. Under 1000 wide the three show one at a time
- **Daily Quotes** (`.deck-look`, its own parts in `apps/quotes/src/window.vala`): a tear-off block, `.day-block`. The day's leaf is cream paper under a binding in the accent, with the edges of the leaves below it. The date is printed as on a tear-off calendar, its number at 58 points in the accent over a double rule. The quotation is in Noto Serif, as large as the leaf has room for from 15 to 40 points, with who said it and where under a thin rule. The paper keeps its colours in both themes; high contrast turns it black with white edges. Its Start tile (`day_leaf ()` in `shell/src/tileart.vala`) is the same leaf: the quotation, as large as fits, over who said it, with the date and the work when large.
- **Planner, Council, Resources, News, People's Archive and Models**: `.deck-look` alone.
- **The password prompt** (`.deck-look`): the lock a glossy dome, Authenticate the main key.

### The desktop

All in `shell/src/look.vala` unless named.

- **Icons on the desktop** (`src/desktop.vala`, `.desktop-icon`): [folders, the Trash and files](#icons) in glass beside the apps' keys, and pictures as prints on a white mount with a sheen (`Icons.print`). The one under the pointer sits on a small pane of smoked glass, a chosen one's pane is washed in the accent, both with the hard-edged gloss and lit top edge of a raised glass key, and the box dragged round them is a thin pane of the same. In high contrast the panes are black, edged white under the pointer and #FFD700 when chosen.
- **Taskbar**: 48 px of [glass](#glass) (64 px in [tablet mode](#tablet-mode)), with a sheen along its top and one faint reflection every 220 px. A running app's icon stands on a plate of glass, and the one in front has a chrome rim and the accent's light at its foot. An app that isn't running has no plate. A pin being dragged is a raised key of the glass over a well sunk where it will settle. Task View's glyph sits on a glazed plate like the apps' icons. The window previews above it are panes of the same glass, the window in front's card washed in the accent. A button also glows in its icon's colour and shows progress, as described under [Taskbar buttons](#taskbar-buttons).
- **Start's banner**: a white star on crimson cloth with a gold stitch inside its edge. With the taskbar at the foot it rises 3 px (`Taskbar.OVERHANG`) above the bar, over the windows' edge, with no rod, and Start opens that much higher; redstar-comp makes the taskbar that much taller than the space it keeps, and the strip beside the banner takes no clicks. On the other edges it hangs from a short rod along the bar's edge.
- **Start**: a pane of glass with its search, tabs and Recent sunk into it, the chosen row washed in the accent, its tiles glazed graphite with a name too long for one line on two, the Weather tile's sky with the same leaning reflections as Weather's window and its coming hours on the same pane of glass (`.live-hours`), fine rules and folding arrows at group headings, and a brushed graphite strip with the account, Settings and Power keys.
- **The sidebar, the clipboard history, the emoji and Ctrl+Alt+Delete's menu**: panes of glass. Each tile is a lighter card, the toggles raised glass keys pressed in with an accent edge while on, today and the count glossy domes, the cover sunk, the player's keys round.
- **Notifications**: a small pane of the same glass, its buttons raised glass keys.
- **Task View, Alt+Tab and Snap Assist** (`src/taskview.vala`, `src/switcher.vala`, `src/windowcard.vala`, `src/desktoptray.vala`): a monitor wall, dark in both themes because it shows other windows. Each window is a monitor, its picture in a raised graphite bezel over a label strip with the program's icon and title; the window that was in front when Task View opened has a lit tally lamp beside its title. The wall picks one to five columns so every window fits without scrolling (`Switching.wall_columns`, cards at most 460 px wide). Below it a line of keycaps names what the keys do, and the desktops are raised keys in a sunk tray, the one shown pressed in with an accent edge and the one in use with a lit lamp; resting on a desktop's key for 250 ms, or moving onto it with the keyboard, shows its windows on the wall. Alt+Tab is one row of the same monitors in a raised panel, scrolling with the chosen one centred and faded at the ends, over a readout with the chosen window's name, its desktop (when Alt+Tab shows every desktop) and "3 of 8". Settings → Windows & desktops → "Alt+Tab shows windows as" offers **A stack** (`AltTabStyle`): the windows in perspective, leaning back towards the left, the chosen one in front and taking up most of the screen (its picture fitted into 58% of the screen's width and 55% of its height, `Switching.stack_picture`) with an accent top edge and the rest darker the further back they are; the readout is a pill below. Stack needs the GPU renderer and falls back to the row with Cairo. In high contrast the wall is black with white edges, and the lit lamps, the shown desktop, the chosen window and focus are #FFD700.
- **Lock screen**: the field sunk glass, its keys round glossy domes 40 px across, the account picture (here and in Start) under a dome's highlight. With Crimson Banner's login screen installed, a **Switch user** pill key in the same glass sits bottom left, opposite Restart and Shut down. Start's Power menu offers Switch user after Lock.
- **Login screen** (`greeter/src/window.vala`), to match the lock screen: its card raised smoked glass, the fields sunk glass, Sign in the main key, the picture and letters glossy domes, and Sleep, Restart, Shut down and the desktop's menu raised glass keys. The people sit in a sunk tray. A tile lifts to a raised key under the pointer, and the chosen person is pressed in with an accent edge. Someone already signed in has a status lamp lit on their dome, cut out by a dark ring so it reads on a crimson letter, with "Signed in" under their name. Their card replaces the password with "Signed in since 9:14 AM" and a **Switch to …** key, and states that switching shows their lock screen. After a desktop's Switch user, a raised glass **Back to …** key sits top right, opposite the computer's name, and Esc does the same. In high contrast the tray has a white edge, and the chosen tile and the lamps are #FFD700.
- **Installer** (`installer/src/window.vala`, a file for each page, its own parts in `installer/data/installer.css`): always dark, with the banner and the foot on the glass. The banner is Start's cloth, large (`Rail`): folds, a gold stitch and a metal rod, its steps written on it. The crimson comes down it a step at a time, and while the system is copied it goes on down with the progress, to the foot when it's installed. Region has the world as dots under display glass, without borders, a lamp on the chosen time zone's city and the time there (`WorldMap`); pressing it picks the nearest city, and the menu under it does the same. Disk has each drive as a raised card with a drawing of its kind, the ways to use it as raised cards, the chosen ones pressed in, and the disk drawn now and after installing as glossy bars in sunk troughs (`DiskBar`): the system crimson, free room hollow, what is formatted hatched, each named in words above. Encryption and the file system follow, since few change them. Account fills in a tile, as on the login screen, while the person types. Installing has its figures under glass, its steps in a sunk well and the tips on a raised panel. In high contrast the bars are outlines and the lamp, the chosen cards and the progress are #FFD700.
- **Crimson Online** (`browser/src/window.vala`, `browser/data/online.css`): one pane of the person's glass, laid out as a radio is. The address is a tuner on display glass, dark in both themes (`browser/src/tuner.vala`): a scale runs under it, and a needle in the LCD's red crosses it while a page loads, then rests down on the scale. Dragged back, the scale is the day instead (`browser/src/dial.vala`): hours over their ticks, a red mark wherever the tabs changed, the time where the address was, and the tabs open then on a panel under it ([the dial](browser/DIAL.md)). Back, Forward, Reload, Home and Menu have faces of their own (`crimson-gtk/navkeys.vala`): Back and the smaller Forward are dark glass in chrome rims, set together in one plate of brushed graphite, Reload and Home are the same keys standing on the glass, and Menu is a knob of turned metal. Under the pointer they light from below in the accent, and Menu stays lit while it is open. With nowhere to go, Back and Forward lose their light and their chrome goes dull. In high contrast they are plain outlined rounds. Every other button is a [glass and chrome key](#glass-and-chrome-keys) too: those on the display glass are small rounds, lit while the page is bookmarked, kept or has a feed to follow; the extensions' icons share a tray of the plate's graphite with the Extensions key; the bookmarks across the top are pills. The bookmarks in the rack stay a list of places. Encyclopedia and [Files](#the-apps) have the same keys, Encyclopedia with more signs and Files with pills beside them. A key at the end of the glass [passes the page on](browser/PASSING-ON.md) to the desktop's other apps, and lights when the page has a feed to follow. A local model's [explanation or translation](browser/EXPLAINING.md) is on a panel beside the page, on the same sheet, in the serif that every app sets a model's words in. Under 900 points it goes under the page. The tabs are a rack of the same keys down the left (`browser/src/rack.vala`), 12 points round, the one in front pressed in and lit from its foot, with a lit lamp, with the bookmarks under them. A key above the rack (F4) folds it to the sites' pictures at any width and is remembered; under 640 points it is always folded. With **Open Folded Tabs on Hover** (Settings in the menu, off at first) it opens while the pointer rests on it: the page's sheet draws back from its left edge (`browser/src/slide.vala`) and the tabs' names are on the window's glass where it was, each beside its picture. Every key stays where it was, and the page is neither moved nor laid out again. It takes 170 ms, or none with reduced motion. A right click on a tab, or Shift+F10, has a menu for that tab (`browser/src/tab-menu.vala`). **Tabs Across the Top** in the menu's Settings puts them in a row of pills of the same glass instead. A new tab opens Home (`browser/data/home.css`, `home.js`), and so does the Home button (Alt+Home) in the tab in front: the bookmarks, then the pages visited last, are record sleeves in a row that turns to face you one at a time, over their reflections, with a dial like the tuner's to find the rest. The sleeves are printed in five inks and six shapes from the site's name, or made of what the page says of itself (`browser/src/covers.vala`). Two panes of glass below lead to the Library and the Extension Store, which flip in the same way. The Library's sleeves are pictures of how each kept page looked ([Library](browser/LIBRARY.md)). The first nine bookmarks are numbered (Alt+1 to Alt+9). Without a graphics driver, and in high contrast, the sleeves overlap flat. The page is the sheet set into the glass. A private window is the one pane that doesn't take the person's tint: it is violet, made and as see-through as any app's window (`window_glass_colour ()`), with a **Private** badge beside the address, so it can't be taken for an ordinary window. In high contrast there is no violet and the badge alone says it.

### Taskbar buttons

What a taskbar button tells the person, borrowed from the glass desktops of 2009. The plates are in `shell/src/look.vala`, and the glow and progress in `shell/src/tasklight.vala`.

**A plate for what's running.** There is no dot or bar under an icon: the button itself shows its state.

| State | The button |
| --- | --- |
| Not running | the icon alone |
| Running | a faint plate of glass with a lit top edge |
| Several windows | the edge of a second plate behind it, on the right |
| In front | brighter glass, with the accent's light at its foot |

**A glow under the pointer.** The button becomes a glass key lit from below in its icon's own colour, so the pointer's place shows at a glance. A curved reflection lies over its top half, and its edge carries the light up from the foot.

- The colour is the strongest one in the icon's picture, leaving out greys, black and white: amber for Terminal, red for Calculator, a browser's own blue. An icon with no colour of its own glows white. It is worked out once for each picture and kept.
- The glow stays under the middle of the button and doesn't follow the pointer. It comes and goes at once.
- It only means "pointed at". Running, in front and keyboard focus keep their plate, brighter glass and ring.

**Progress.** While a program does long work the person started, such as a copy, a download or an export, its button fills with it: lit glass in a channel sunk into the bar, with the glow's reflection over it.

| State | On the button | In words, in its tooltip and preview |
| --- | --- | --- |
| Under way | accent glass from the left edge, as far as the work has got, with a bright line and a little spilled light at its end | "Copying 2 of 5, 64%" |
| Paused or waiting for the person | the glass turns `@warning` and its end goes dim, with an enamel pause sign on the icon's corner | "Paused at 64%" |
| Failed | the glass turns `@danger` and its end goes dim, with an enamel exclamation mark on the icon's corner | what went wrong |
| How long isn't known | no wash and nothing that loops | what is happening |

- It shows once the work has taken 2 seconds and goes when the work ends. Finishing is a notification's job.
- A failure shows at once and stays until the person looks at the program.
- The sign on the corner tells the states apart when the accent is red or colours can't be told apart. The button never flashes.
- With several jobs in one program, a failed one comes first, then a paused one, then the one with the most left to do. Crimson Online adds its downloads up and shows them as one.
- On a taskbar at the side of the screen the wash still runs from left to right.
- Files' copies and Crimson Online's downloads show it. A program of ours sends it with `Crimson.TaskProgress` (`crimson-gtk/taskprogress.vala`), and others through `com.canonical.Unity.LauncherEntry`, the D-Bus signal many Linux programs already send.
- The words never name a file or a site, because any program in the session can read them.
- Orca reads the words. The wash is only progress, so background work nobody asked for, such as indexing, never shows.

In high contrast there is no glass, glow or wash: a running app has a white outline, the one in front a yellow one and the button under the pointer a grey fill, and progress is a solid white bar along the foot.

### Tablet mode

The same desktop with room for fingers, when a computer's keyboard is folded back or taken off, or when the person turns it on (Settings → Tablet mode, or the sidebar's key). Nothing gets a second look: colours, materials and places stay, only sizes and what fills the screen change.

- **Sizes** (`crimson-gtk/data/touch.css`): what can be pressed in an app is 44 pt high, or the row it sits in is. The sheet holds sizes only, never a colour, and comes before an app's own, so a piano's keys and a board's squares stay as drawn. The taskbar is 64 px deep instead of 48 (`Taskbar.TABLET_HEIGHT`) with buttons of 54, and title bars are a quarter larger.
- **The on-screen keyboard** (Squeekboard, `crimson-gtk/data/squeekboard/`): a pane of the person's [glass](#glass) along the foot of the screen, with what's behind it softened. Letters are dark glass in dull chrome rims, Shift, 123 and Backspace a shade darker, and Enter has a line of the accent inside its rim. A key under a finger presses in and lights in the accent, and Shift stays lit while it's on. The letters keep 4.5:1 over a white wallpaper.
- **Filling the screen**: ordinary windows open maximised and Start covers the work area. Dialogs keep their size. Windows that tablet mode filled go back to their size and place when it ends.
- **Swipes**: a finger that starts within 14 px of an edge and travels 48 px inwards opens Task View (left), Quick Settings (right), Start (bottom) or the desktop (top). A finger that rests there or moves along the edge is an ordinary touch, passed to the window under it. Each edge can open something else or nothing, and everything a swipe opens has a key or a button too.
- **Holding a finger** on something opens the menu a right click does.
- **Its Settings page** (`utilities/src/settings-tablet.vala`): a tablet in a graphite bezel shows the person's wallpaper and taskbar, with a lamp along each edge, lit in the accent while that edge opens something. The choice for an edge sits beside its lamp. This is the page's one drawn object, and the rest is ordinary panels. In high contrast the bezel is a white line and the lamps are yellow bars.

## Window title bars

A window's title bar (redstar-comp, drawn by `compositor/titlebar.c`, which `compositor/test/titlebar-shot.c` draws to a picture without wlroots): 38 points of brushed metal lit from above, dark or light with the theme (the shell sends `theme\tlight|dark`), the sides and foot of the frame the bar's foot colour; its top corners rounded 10 points unless it's maximised; the accent's 2-point rule along the top of the active window, glossy towards the middle; the red star on the left in `@brand`'s red with a shadow under it (dimmed by half when the window isn't active), then the title in Noto Sans semibold 13, engraved; the buttons [glass and chrome keys](#glass-and-chrome-keys), 28 by 22 in 32-point slots 8 points in from the right, lit from the foot in the accent while the pointer is on one, Close in the danger red, their chrome dull on a window that isn't in use. GTK programs' own controls (`crimson-gtk/`) follow the deck look.

Glass title bars (Settings → Appearance → Window title bars → Glass) frame the whole window in one pane of the desktop's [glass](#glass), in the spirit of the mid-2000s glass desktops. They look the same in the light and dark themes. The shell sends `chrome\tglass\t#RRGGBB\t<percent>`, or `chrome\tmetal`.

- **The frame.** The bar is 38 points as in metal, and the sides and foot are 7 points instead of 3. All of it is one pane, with the reflections running on from the bar down the sides every 260 points and a fine dark line round the window inside. The side pieces stop above the foot so no corner is painted twice.
- **The title.** Near-black Noto Sans semibold 13 on a soft white glow, so it reads on whatever shows through. The red star has a glow too. There is no accent rule along the top.
- **The buttons.** One strip of glass in the window's own tint, so it follows the accent when the glass does, in a chrome rim, hanging just inside the top edge, 6 points in from the right, its lower corners rounded. Minimise and Maximise are 27 points wide and Close 46.
- **Under the pointer.** A button lights from below: a bright core along its foot, a glow filling it, and a soft one that spills onto the glass under the strip. Minimise glows amber (`#FFB830`), Maximise and Restore emerald (`#32D583`), and Close crimson (`#E31837`).

## Motion and feedback

Things move only because the person did something, and they answer at once. Glass keeps still: its reflections don't follow the pointer or the window. Nothing loops except progress and a slideshow the person started.

| Moment | Timing |
| --- | --- |
| Hover, press, selection | immediate, no transition |
| Progress on a taskbar button | shows once the work has taken 2 s; moves only as the work does |
| Taskbar preview | appears after the pointer rests 450 ms; closes 280 ms after it leaves both the button and the preview |
| Peek (resting on Show desktop) | after 500 ms; ends the moment the pointer leaves |
| Tooltips | the default; 900 ms on desktop icons so they don't pop up while dragging |
| Snap preview | shows as soon as the pointer reaches an edge or corner, goes on release |
| Dragging a pinned taskbar button | lifts once it moves past the drag threshold; the other pins slide aside in 150 ms; let go and it settles in 200 ms; Esc puts it back |
| A press that confirms a choice (a calendar day) | scales to 94% while held |
| Task View, resting on a desktop's key | shows that desktop's windows after 250 ms |
| Holding a finger on something | its menu opens after 500 ms, or sooner if the desktop's long-press time is shorter |
| Alt+Tab as a stack, moving to the next window | the stack rolls forward in 200 ms (cubic ease out); the window leaving the front goes to the back |

"Reduce motion" in Settings turns off every animation; build anything that moves so it can be switched off without losing information. When work takes time, say what is happening in words ("Asking the Mapsforge server what it has…") and show progress with figures, not a spinner alone.

## Writing

Words are part of the design: short, plain, and from the person's side of the screen.

- **Names.** The system is Crimson Banner OS; apps go by their plain names (Files, Atlas, Calendar, Crimson Online). Internal names (`redstar-*`, `RedStarOS`) never appear on screen. The party is the Workers' Party of America, with its apostrophe (owner, 31 Dec 2026).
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
| LCD digits (`#F02028`, or another accent lit up) on their glass | 4.5:1 or more | passes |
| Crimson text (`#C8102E`) on the backdrop | 2.89:1 | fails for text: the accent itself is a fill, a ring or an icon; small text uses the accent-text token |
| Accent text (`@accent_text`: crimson mixed 45% with white, `#E17C8C`) on a panel | 5.22:1 | passes; every accent choice comes out at 5.2:1 or better |

On desktop glass the contrast depends on what is behind it. These are worked out from the tint, the opacity and a 5% frost, without the sheen or the text's shadow, over the worst case of a pure white window:

| White text on | Smoked glass | Crimson tint | Deepened yellow tint |
| --- | --- | --- | --- |
| The taskbar at 30% | 1.9:1 | 1.7:1 | 1.4:1 |
| The taskbar at 60% | 4.5:1 | 2.9:1 | 2.2:1 |
| Start, the sidebar and pop-ups with the taskbar at 60% (80%) | 8.9:1 | 4.2:1 | 3.0:1 |
| Any of them at 100% | 17.0:1 | 5.6:1 | 4.2:1 |

An app's window has its own rule, because it holds more words. White and the muted white (84%) on it, over the same white window:

| On an app's window | Smoked glass | Crimson tint | Deepened yellow tint |
| --- | --- | --- | --- |
| With the taskbar at 30% | 7.7:1, muted 6.1:1 | 8.8:1, muted 6.7:1 | 7.8:1, muted 6.1:1 |
| With the taskbar at 60% | 8.9:1, muted 6.9:1 | 8.8:1, muted 6.7:1 | 7.8:1, muted 6.1:1 |
| With the taskbar at 100% | 17.0:1, muted 12.2:1 | 11.8:1, muted 8.7:1 | 11.3:1, muted 8.5:1 |

`crimson-gtk/test/css.vala` checks that every tint and opacity keeps 4.5:1 there with the sheen counted too.

On the desktop's own surfaces, the smoked glass at its first setting passes. Coloured or fainter glass can fall short of 4.5:1 over a white window, because deepening a tint only accounts for the solid colour and not for the frost or for what shows through. Until that is closed, keep the first settings as they are, keep the shadow under text on glass, and treat a more solid pane or high contrast as the way out.

Both gaps found on the deck are closed: muted text is now `#969AA0`, and small accent-coloured text (links, `.kicker.accent`, pills that are on) uses `@accent_text`, the accent mixed 45% with white on dark and the accent itself on light.

Also:

- Colour never carries meaning alone: Gems' stones differ in shape, today is bold as well as filled, errors are written out.
- Every action has a keyboard path; Tab shows the focus ring, on the focused widget only (GTK 4 also marks every widget round it `:focus-visible`, so write focus rings as `:focus:focus-visible`); games read their keys before any button can take them.
- Targets are at least 28 points (taskbar buttons 40, calendar days 36).
- High contrast (Settings) reaches every window of every program: `crimson-gtk`'s `Theme.apply ()` reads it and marks each window `.high-contrast` as it opens. It swaps the focus ring to yellow `#FFD700` and flattens the deck and the glass (see [Deck](#deck) and [Glass](#glass)). The class sits on the window itself, so write rules as `window.high-contrast …` or `.high-contrast button`, never `.high-contrast window.…`, which matches nothing. Reduce motion turns off animation.

Before a screen ships:

- [ ] The right [material](#materials): the window a pane of glass, the work on one sheet of deck, nothing long to read on the glass
- [ ] Only `crimson-gtk` classes and tokens; no new colours or raw hex in views
- [ ] At most one filled accent element in view (status lamps, progress and your own messages aside)
- [ ] Line icons on the grid above, or the app pictures; no emoji (but the ones a person picks or writes)
- [ ] Looks right dark and light, with another accent, and in high contrast
- [ ] Glass takes its tint and opacity from the settings, and was looked at over white, dark and a photo, with a pale tint, at 30%, 60% and 100%
- [ ] Works with the keyboard alone, focus visible
- [ ] Text passes the contrast table above; small accent-coloured text uses `@accent_text`
- [ ] Words: sentence case, the action on the button, errors say what to do
- [ ] A picture of it drawn headless in CI (`crimson-gtk/test/headless.sh`, kept in the run's `screens-PART` artifacts), looked at
