# Chess

Open **Start → Games → Chess**. Play White against the computer, or choose
**New game** to change sides, switch difficulty or play with someone at the
same computer. Easy sometimes picks a random move. Normal considers the
opponent's immediate replies. No engine download, network or account is needed.

Click a piece and its destination, drag it, or use the arrow keys and Enter.
Move the king two squares to castle. A pawn reaching the far rank opens a
choice of pieces. History uses coordinate notation (e2e4, b7a8n). The game
automatically draws on threefold repetition or 100 half-moves without a
capture or pawn move. Undo takes back a turn including a computer reply.

| Key | Action |
| --- | --- |
| F2 | New game |
| Ctrl+Z | Undo |
| H | Hint |
| F | Flip the board |
| M | Move history |
| S | Settings |
| Escape | Clear a selection or dismiss a dialog |
| F11 | Toggle full screen |
| Ctrl+Q | Close Chess |

Opponent, side, move markers, coordinates and sound preferences are stored in
the shared games.ini under the redstaros configuration directory. The game
itself lasts until the window closes. Sound uses GTK's media backend when
available.

## Development

On a [prepared workstation](../../../DEVELOPMENT.md), from the repository root,
run the following commands with a configured utilities build directory.

```sh
meson compile -C utilities/build chess-unit crimson-chess
meson test -C utilities/build 'Chess rules and computer moves'
utilities/build/crimson-chess --sample --screenshot chess.png
```

The shell reads crimson-chess.desktop and uses the theme's porcelain rook
from icons/CrimsonBanner/128x128/apps/crimson-chess.png, copied to
assets/apps/chess.png. The board and pieces are original artwork under
GPL-3.0-or-later. The board is a wood-grain raster with a perspective transform.
The projected square centres and inverse hit test live in src/chess.vala.
The piece pictures are rendered from pieces.py with Blender 4.3 Cycles.
To regenerate them, run these commands from this directory in a working copy.

```sh
blender -b -P pieces.py
for p in [wb]?.png; do
    magick "$p" -resize 240x360 -depth 8 "$p"
done
```

The game embeds the finished assets. Building and running Chess requires
neither Blender nor ImageMagick.
