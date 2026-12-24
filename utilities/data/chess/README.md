# Chess

Open **Start → Games → Chess**. Play White against the computer, or choose
**New game** to change sides, switch difficulty or play with someone at the
same computer. Easy sometimes picks a random move. Normal considers the
opponent's immediate replies. No engine download, network or account is needed.

Click a piece and its destination, drag it, or use the arrow keys and Enter.
Move the king two squares to castle. A pawn reaching the far rank opens a
choice of pieces, shown as pictures. The game
automatically draws on threefold repetition or 100 half-moves without a
capture or pawn move. Undo takes back a turn including a computer reply.

The column beside the board has both players, the pieces each has taken, whose
turn it is and the moves in standard notation (Nf3, exd5, O-O). The result
appears there too. In a small window a line under the board takes the column's
place, and **Moves** opens the list. High contrast draws a flat board.

| Key | Action |
| --- | --- |
| F2 | New game |
| Ctrl+Z | Undo |
| H | Hint |
| F | Flip the board |
| M | Go to the moves, or open them in a small window |
| Ctrl+C | Copy the moves |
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
The projected square centres and inverse hit test live in src/chess.vala, the
column beside the board in src/chesspanel.vala.
The piece pictures are rendered from pieces.py with Blender 5.1 Cycles.
To regenerate them, run these commands from this directory in a working copy.

```sh
blender -b -P pieces.py
for p in [wb]?.png; do
    magick "$p" -resize 240x360 -depth 8 "$p"
done
```

board.png is the same wood seen from higher up: the board of 27.1.0's first
builds (commit ec7bd41), its perspective changed with ImageMagick to the one in
src/chess.vala and its colours reduced with pngquant.

```sh
git show ec7bd41:./board.png > old-board.png
magick old-board.png -virtual-pixel transparent \
    -define distort:viewport=1605x1335+0+0 -distort Perspective \
    '343.05,114.50 274.33,108.93  1366.95,114.50 1330.67,108.93  1579.64,943.01 1496.94,1197.06  130.36,943.01 108.06,1197.06' \
    +repage -depth 8 -strip board.png
pngquant --speed 1 --quality 80-100 --force --output board.png board.png
```

The game embeds the finished assets. Building and running Chess requires
none of these tools.
