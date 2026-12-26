# Whiteboard

Draw and write with a group on pages without edges. It's in Software's Crimson Banner tab (`crimson-whiteboard`), works
offline and needs no account.

## Using it

- **Draw** with the pen, lines, arrows, boxes and ovals, in five colours and three widths. Hold Shift to keep a line at
  a neat angle, or a box square. The rubber takes away whole marks.
- **Write** with the text tool: click where the words go, or click a text to change it.
- **Choose and move** picks a mark, or several with a box drawn round them or Shift. Drag to move them. A colour or
  width pressed now changes them.
- **Pages** are added and turned at the foot of the window. The middle mouse button moves about a page, and Ctrl with the
  wheel zooms. The percentage key brings everything into view.
- **Timer** counts down over the board in large figures.
- **More** prints, saves a PDF or a copy, deletes a page, and turns on dots or a dark board. Paper is always light.

What you draw is saved as you draw it. Undo goes back 200 steps, until the board is closed.

| Keys | Action |
| --- | --- |
| V, H, P, E, L, A, B, O, T | Choose, move about, pen, rubber, line, arrow, box, oval, text |
| 1 to 5 | Colour |
| `[` and `]` | Choose the mark before or after |
| Arrows | Move what's chosen, or else the page; with Shift, further |
| Enter | Write in view, or change the chosen text |
| Delete | Delete what's chosen |
| Ctrl+Z, Ctrl+Shift+Z | Undo, redo |
| Page Up, Page Down, Ctrl+N | Page before, next page, new page |
| Ctrl++, Ctrl+−, Ctrl+0 | Larger, smaller, the whole page |
| F11, Escape | Full screen, and out of it |
| Ctrl+P, Ctrl+O | Print, open a board |

Words can be placed, moved and changed from the keyboard, and a screen reader is given the words on the page. Drawing
lines and shapes needs a pointer.

## Pen tablets and touchscreens

- **A pen tablet**, such as a Wacom, draws thicker the harder you press. The width chosen is the one at half strength.
- **The pen's other end** rubs marks out, whichever tool is chosen. The pen's lower button held down moves about the
  page.
- **One finger** does what the mouse does. **Two fingers** move the page, and zoom as they part or close.

On Crimson Banner OS these need a desktop whose compositor takes pens and touch. They're tested with a simulated tablet
and touchscreen; real ones are still to be tried ([roadmap](../../ROADMAP.md)).

## The file

A `.cbboard` file is JSON in UTF-8 (`application/x-crimson-board`; `.board` before, which still opens), kept in `Documents/Whiteboards` unless you put it
elsewhere:

```json
{
  "format": "crimson-board", "version": 1, "title": "…", "dark": false, "dots": true,
  "pages": [
    [
      { "kind": "pen", "colour": "ink", "width": "4", "points": "10,20 12.5,24 18,30" },
      { "kind": "arrow", "colour": "red", "width": "4", "points": "40,40 120,40" },
      { "kind": "text", "colour": "blue", "width": "32", "points": "40,60", "text": "Words" }
    ]
  ]
}
```

A page is a list of marks from back to front. `kind` is `pen`, `line`, `arrow`, `box`, `oval` or `text`. Lines and
shapes have two points, a text its top left, and its `width` is the letters' height. Units are a screen's pixels at 100%.
A pen's mark drawn with a tablet also has `pressure`, how hard it was pressed at each point from 0 to 100
(`"0 35 80"`). Without it the line is even, and one that doesn't match the points is ignored. Colours are `ink`, `red`, `blue`, `green` and `orange`, each drawn darker on a light board and lighter on a dark one.

A higher `version` is refused rather than opened with parts missing. A save replaces the file whole, so an interrupted
one leaves the old file.

## Privacy

A board holds what's on it and its title. No names, times or record of who drew what are kept, and nothing is sent
anywhere.

## Building

```bash
sudo pacman -S --needed vala gtk4 json-glib meson ninja
apps/whiteboard/build.sh && meson test -C apps/whiteboard/build     # build and test
apps/whiteboard/build/crimson-whiteboard --example                    # a made-up board; nothing is saved
tools/publish-app.sh apps/whiteboard                                  # build, sign and publish it to Software
```

| File | What it is |
| --- | --- |
| `src/model.vala` | marks, pages, undo and the board's file |
| `src/drawing.vala` | how marks look, on the screen, on paper and in a PDF |
| `src/countdown.vala` | the timer's sums |
| `src/example.vala` | the board for `--example` and the tests |
| `src/canvas.vala` | the board on the screen: the tools, the view and its keys |
| `src/window.vala`, `src/main.vala` | the window, the timer and the list of boards |
| `test/unit.vala` | tests of everything but the windows |
