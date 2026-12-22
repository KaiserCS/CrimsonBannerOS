#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The Crimson Banner icon theme: Linux programs' app icons drawn like ours (branding/README.md, "The icon theme").

    python3 branding/icon-theme.py      writes icons/CrimsonBanner (committed; run again after changing a drawing)

Every picture is an object on the deck's glossy graphite key, lit from above, with one crimson signal, as the
shell's own app icons are (branding/deck_art.py, DESIGN.md "Icons"). Programs with a general job (a file manager,
a terminal, a PDF viewer...) get a drawing for that job; where the shell has its own app for the job, its picture.
Programs with a brand of their own (Firefox, Steam, LibreOffice...) aren't redrawn: they keep the mark people know
them by.

Folders, the Trash and files are glass objects without a key (branding/file_art.py), under places and mimetypes.

Needs rsvg-convert (librsvg). Aliases are symbolic links, as in other icon themes.
"""
import os
import re
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from deck_art import RED, INK, circle, key, lamp, lift, lines, monitor, page, page_sheet, path, rect, screen  # noqa: E402
from file_art import KIND_NAMES, KINDS, PLACE_NAMES, PLACES, stand  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPS = os.path.join(ROOT, "branding", "src", "apps")
OUT = os.path.join(ROOT, "icons", "CrimsonBanner")
SIZES = [32, 48, 64, 128]          # PNGs for programs (and the shell) that don't read SVG; GTK and Qt draw the SVGs


def book(x, cover="url(#leather)"):
    """A closed hardback standing face on: its cover, a page edge and a spine band."""
    return (rect(x + 6, 46, 124, 172, 10, "url(#paper)", "#000000", 1.5)
            + rect(x, 38, 124, 172, 10, cover, "#000000", 1.5) + rect(x, 38, 124, 172, 10, "url(#soft-sheen)")
            + rect(x + 14, 38, 6, 172, 0, "#000000", extra=' fill-opacity="0.25"'))


# ───────────── drawings for jobs the shell has no app of its own for ─────────────
DRAWN = {
    "text-editor": ("a page of text with a crimson caret", lift(
        page_sheet(60, 36, 136, 184),
        lines(80, [66, 90, 114, 138, 162], [96, 80, 96, 64, 40], 8, "#8E8E98"),
        rect(124, 156, 6, 22, 2, RED), circle(127, 167, 16, "url(#glow-red)"))),

    "document-viewer": ("a page with a folded corner, a crimson heading and a chrome magnifier", lift(
        path("M 60 44 Q 60 36 68 36 L 156 36 L 196 76 L 196 212 Q 196 220 188 220 L 68 220 Q 60 220 60 212 Z",
             "url(#paper-w)", "#000000", 1.5),
        path("M 156 36 L 156 70 Q 156 76 162 76 L 196 76 Z", "url(#silver)", "#000000", 1),
        rect(78, 64, 60, 12, 6, "url(#red)"), lines(78, [92, 112, 132], [96, 80, 60], 7, "#8E8E98"),
        circle(150, 162, 30, "url(#glass)", "url(#chrome)", 10), circle(150, 162, 30, "url(#glare)"),
        path("M 172 184 L 200 212", "none", "url(#plastic)", 16))),

    "archive": ("a crate with a crimson zip down its lid", lift(
        rect(48, 100, 160, 112, 10, "url(#steel)", "#000000", 1.5),
        rect(40, 64, 176, 46, 10, "url(#porcelain)", "#000000", 1.5), rect(40, 64, 176, 46, 10, "url(#soft-sheen)"),
        rect(118, 64, 20, 96, 3, "url(#red)", "#5E0614", 1),
        *[rect(118, y, 20, 3, 0, "#5E0614", extra=' fill-opacity="0.6"') for y in range(70, 156, 8)],
        key(110, 150, 36, 28, 7, "url(#chrome)"))),

    "music": ("two beamed notes in chrome, the beam crimson", lift(
        '<ellipse cx="88" cy="182" rx="30" ry="22" fill="url(#chrome)" stroke="#000000" stroke-width="1.5" transform="rotate(-20 88 182)"/>',
        '<ellipse cx="172" cy="164" rx="30" ry="22" fill="url(#chrome)" stroke="#000000" stroke-width="1.5" transform="rotate(-20 172 164)"/>',
        rect(104, 70, 12, 110, 4, "url(#chrome-h)", "#000000", 1), rect(188, 52, 12, 110, 4, "url(#chrome-h)", "#000000", 1),
        path("M 104 66 L 200 46 L 200 80 L 104 100 Z", "url(#red)", "#5E0614", 1.5))),

    "mail": ("an envelope sealed with crimson wax", lift(
        rect(32, 62, 192, 136, 12, "url(#paper)", "#000000", 1.5),
        path("M 34 196 L 108 132 M 222 196 L 148 132", "none", "#B9B2A0", 4),
        path("M 34 66 L 128 142 L 222 66 L 222 74 Q 222 64 212 64 L 44 64 Q 34 64 34 74 Z", "url(#paper)", "#000000", 1.5),
        path("M 34 66 L 128 142 L 222 66", "none", "#000000", 2, ' stroke-opacity="0.25"'),
        circle(128, 140, 20, "url(#dome-red)", "#4A0410", 1.5), circle(128, 140, 10, "none", "#7E0A1C", 3))),

    "contacts": ("an address card in a chrome stand, a person on it and a crimson name", lift(
        rect(36, 56, 184, 136, 14, "url(#paper)", "#000000", 1.5),
        circle(88, 108, 24, "url(#ball)", "#000000", 1), path("M 52 170 A 36 32 0 0 1 124 170 Z", "url(#ball)", "#000000", 1),
        rect(140, 96, 58, 12, 6, "url(#red)"), lines(140, [122, 142], [50, 36], 8, "#B9B2A0"),
        rect(60, 188, 136, 26, 8, "url(#chrome)", "#000000", 1.5))),

    "maps": ("a folded map with a crimson pin", lift(
        path("M 36 72 L 96 52 L 160 72 L 220 52 L 220 184 L 160 204 L 96 184 L 36 204 Z", "url(#paper)", "#000000", 1.5),
        path("M 96 52 L 160 72 L 160 204 L 96 184 Z", "#000000", extra=' fill-opacity="0.08"'),
        path("M 160 72 L 220 52 L 220 184 L 160 204 Z", "#000000", extra=' fill-opacity="0.15"'),
        path("M 40 150 C 80 130 110 170 150 140 S 200 110 216 120", "none", "#7FA6CC", 7),
        path("M 128 160 C 128 160 98 128 98 104 A 30 30 0 0 1 158 104 C 158 128 128 160 128 160 Z", "url(#red)", "#5E0614", 2),
        circle(128, 104, 10, "url(#ball)"))),

    "weather": ("a crimson sun behind a porcelain cloud", lift(
        circle(98, 98, 60, "url(#glow-red)"), circle(98, 98, 40, "url(#dome-red)", "#5E0614", 1.5),
        path("M 70 196 A 32 32 0 0 1 82 134 A 46 46 0 0 1 168 118 A 40 40 0 0 1 196 196 Z", "url(#porcelain)", "#000000", 1.5),
        path("M 84 136 A 46 46 0 0 1 166 120 A 40 40 0 0 1 200 160 L 60 160 A 32 32 0 0 1 84 136 Z", "url(#soft-sheen)"))),

    "help": ("a lifebuoy with crimson bands", lift(
        circle(128, 128, 64, "none", "url(#porcelain)", 40),
        circle(128, 128, 64, "none", "url(#red)", 40, ' stroke-dasharray="50.3 50.3" transform="rotate(-24 128 128)"'),
        circle(128, 128, 84, "none", "#000000", 1.5, ' stroke-opacity="0.5"'), circle(128, 128, 44, "none", "#000000", 1.5, ' stroke-opacity="0.5"'),
        path("M 62 104 A 70 70 0 0 1 194 104", "none", "#FFFFFF", 8, ' stroke-opacity="0.45"'))),

    "fonts": ("a type block in walnut with a chrome A, a crimson a beside it", lift(
        rect(36, 50, 120, 156, 12, "url(#walnut)", "#000000", 1.5), rect(36, 50, 120, 156, 12, "url(#soft-sheen)"),
        path("M 52 186 L 86 72 L 108 72 L 142 186 L 120 186 L 112 160 L 82 160 L 74 186 Z M 88 140 L 106 140 L 97 108 Z",
             "url(#chrome)", "#000000", 1.5, ' fill-rule="evenodd"'),
        circle(188, 170, 22, "none", "url(#red)", 14), rect(204, 140, 14, 54, 7, "url(#red)"))),

    "characters": ("a tray of type keys, one crimson", lift(
        rect(40, 40, 176, 176, 18, "url(#glass)", "#000000", 1.5),
        *[key(52 + 56 * c, 52 + 56 * r, 40, 40, 9, "url(#red)" if (r, c) == (1, 1) else "url(#porcelain)")
          for r in range(3) for c in range(3)])),

    "backup": ("a clock inside a turning chrome arrow, one hand crimson", lift(
        path("M 75 82 A 70 70 0 1 1 64 156", "none", "url(#chrome)", 20),
        path("M 40 64 L 96 64 L 76 116 Z", "url(#chrome)", "#000000", 1.5),
        circle(132, 128, 44, "url(#paper-w)", "#000000", 1.5),
        path("M 132 128 L 132 98", "none", INK, 9), path("M 132 128 L 154 142", "none", RED, 9),
        circle(132, 128, 6, INK))),

    "passwords": ("a brass key with a crimson bow", lift(
        circle(84, 128, 44, "url(#red)", "#5E0614", 2), circle(84, 128, 16, "#1B1B1F", "#000000", 1.5),
        path("M 56 104 A 36 36 0 0 1 112 104", "none", "#FFFFFF", 6, ' stroke-opacity="0.45"'),
        rect(124, 116, 100, 24, 6, "url(#brass)", "#5A3A10", 1.5),
        rect(190, 136, 16, 36, 4, "url(#brass)", "#5A3A10", 1.5), rect(160, 136, 14, 26, 4, "url(#brass)", "#5A3A10", 1.5))),

    "remote-desktop": ("a monitor reaching another, a crimson pointer on it", lift(
        rect(30, 40, 120, 92, 12, "url(#bezel)", "#000000", 1.5), screen(40, 50, 100, 72, 8),
        rect(90, 92, 136, 104, 14, "url(#bezel)", "#000000", 2), screen(102, 104, 112, 80, 9),
        rect(140, 196, 36, 12, 0, "url(#steel)"), rect(120, 206, 76, 10, 5, "url(#steel)", "#000000", 1.5),
        path("M 146 118 L 146 166 L 158 154 L 168 174 L 178 169 L 168 150 L 184 148 Z", "url(#red)", "#3C0410", 1.5))),

    "virtual-machines": ("a monitor with a second computer's window inside it", lift(
        monitor(rect(74, 80, 108, 72, 8, "url(#bezel)", "#000000", 1.5) + rect(74, 80, 108, 14, 6, "url(#red)")
                + rect(82, 100, 92, 44, 4, "url(#glass)")))),

    "logs": ("a till roll of entries, one marked crimson", lift(
        rect(52, 50, 152, 168, 4, "url(#paper)", "#000000", 1.5),
        path("M 52 218 L 64 210 L 76 218 L 88 210 L 100 218 L 112 210 L 124 218 L 136 210 L 148 218 L 160 210 L 172 218 L 184 210 L 196 218 L 204 212 L 204 200 L 52 200 Z", "url(#paper)"),
        rect(44, 34, 168, 30, 15, "url(#chrome)", "#000000", 1.5),
        *[circle(76, y + 4, 7, RED if y == 120 else "#8E8E98") for y in (80, 100, 120, 140, 160, 180)],
        lines(92, [80, 100, 120, 140, 160, 180], [88, 64, 92, 72, 56, 80], 8, "#B9B2A0"))),

    "disk-usage": ("a ring chart in porcelain and chrome, its crimson share raised", lift(
        circle(128, 128, 66, "none", "url(#bezel)", 40),
        circle(128, 128, 66, "none", "url(#porcelain)", 40, ' stroke-dasharray="186 300" transform="rotate(-90 128 128)"'),
        circle(128, 128, 66, "none", "url(#red)", 40, ' stroke-dasharray="104 400" transform="rotate(72 128 128)"'),
        circle(128, 128, 86, "none", "#000000", 1.5, ' stroke-opacity="0.5"'), circle(128, 128, 46, "none", "#000000", 1.5, ' stroke-opacity="0.5"'))),

    "scanner": ("a flatbed scanner, its glass lit by a crimson line", lift(
        rect(32, 110, 192, 84, 16, "url(#steel)", "#000000", 1.5),
        rect(46, 120, 164, 40, 4, "url(#glass)"), rect(46, 136, 164, 8, 2, RED), rect(46, 128, 164, 24, 0, "url(#glow-red)"),
        path("M 36 106 L 204 70 Q 216 68 218 80 L 220 96 L 36 114 Z", "url(#porcelain)", "#000000", 1.5),
        circle(196, 178, 6, "#3A3A42"))),

    "printer": ("a printer with a page coming out and a crimson lamp", lift(
        rect(72, 40, 112, 60, 4, "url(#paper-w)", "#000000", 1.5),
        rect(32, 90, 192, 90, 16, "url(#steel)", "#000000", 1.5), rect(32, 90, 192, 90, 16, "url(#soft-sheen)"),
        rect(60, 150, 136, 12, 4, "url(#glass)"),
        rect(72, 156, 112, 62, 4, "url(#paper-w)", "#000000", 1.5), lines(88, [174, 192], [80, 56], 7, "#8E8E98"),
        lamp(198, 114, 6))),

    "bluetooth": ("the Bluetooth rune on a glossy crimson dome", lift(
        circle(128, 128, 82, "url(#dome-red)", "#4A0410", 2),
        path("M 96 96 L 160 152 L 128 182 L 128 74 L 160 104 L 96 160", "none", "#FFFFFF", 14),
        '<ellipse cx="128" cy="82" rx="50" ry="26" fill="#FFFFFF" fill-opacity="0.3"/>')),

    "network": ("signal bars as raised keys, the first crimson", lift(
        *[key(46 + 44 * i, 200 - h, 32, h, 8, "url(#red)" if i == 0 else "url(#porcelain)")
          for i, h in enumerate([44, 82, 120, 158])])),

    "sound": ("a speaker cabinet in walnut, its cone chrome and a crimson dust cap", lift(
        rect(56, 32, 144, 192, 16, "url(#walnut)", "#000000", 1.5), rect(56, 32, 144, 192, 16, "url(#soft-sheen)"),
        circle(128, 74, 22, "url(#bezel)", "#000000", 1.5), circle(128, 74, 10, "url(#chrome)"),
        circle(128, 156, 50, "url(#bezel)", "#000000", 1.5), circle(128, 156, 40, "url(#lens)"),
        circle(128, 156, 18, "url(#dome-red)", "#4A0410", 1.5))),

    "power": ("a battery under glass, filled in crimson", lift(
        rect(36, 78, 168, 100, 18, "url(#chrome)", "#000000", 1.5), rect(48, 90, 144, 76, 10, "url(#glass)"),
        rect(56, 98, 82, 60, 6, "url(#red)"), rect(56, 98, 82, 60, 6, "url(#sheen)"),
        rect(204, 110, 18, 36, 5, "url(#chrome)", "#000000", 1.5),
        rect(50, 92, 140, 30, 9, "url(#glare)"))),

    "code": ("a dark screen with chrome angle brackets round a crimson slash", lift(
        rect(36, 48, 184, 160, 18, "url(#bezel)", "#000000", 2),
        screen(48, 60, 160, 136, 12,
               path("M 102 92 L 70 128 L 102 164", "none", "#DCDCE3", 14)
               + path("M 154 92 L 186 128 L 154 164", "none", "#DCDCE3", 14)
               + path("M 138 84 L 118 172", "none", RED, 14)))),

    "firewall": ("a chrome shield with a crimson tick", lift(
        path("M 128 34 L 206 62 L 206 122 C 206 170 174 204 128 222 C 82 204 50 170 50 122 L 50 62 Z", "url(#chrome)", "#000000", 2),
        path("M 128 52 L 190 74 L 190 122 C 190 160 164 188 128 204 C 92 188 66 160 66 122 L 66 74 Z", "url(#bezel)"),
        path("M 94 128 L 120 154 L 166 104", "none", "url(#red)", 18))),

    "downloads": ("a crimson arrow into a chrome tray", lift(
        path("M 40 150 L 40 190 Q 40 206 56 206 L 200 206 Q 216 206 216 190 L 216 150 L 186 150 L 186 176 L 70 176 L 70 150 Z",
             "url(#chrome)", "#000000", 1.5),
        path("M 110 40 L 146 40 L 146 106 L 174 106 L 128 160 L 82 106 L 110 106 Z", "url(#red)", "#5E0614", 2),
        rect(112, 42, 32, 26, 4, "#FFFFFF", extra=' fill-opacity="0.3"'))),

    "books": ("a hardback in the accent's leather with a crimson ribbon", lift(
        book(66), rect(100, 80, 56, 8, 4, "url(#brass)"), rect(100, 96, 40, 6, 3, "url(#brass)"),
        path("M 158 206 L 158 230 L 166 222 L 174 230 L 174 206 Z", "url(#red)"))),

    "system-info": ("an i in a porcelain dome, its dot crimson", lift(
        circle(128, 128, 82, "url(#ball)", "#000000", 1.5),
        circle(128, 84, 15, "url(#dome-red)", "#4A0410", 1),
        rect(115, 112, 26, 80, 13, "url(#plastic)"))),

    "tweaks": ("three sliders in sunk grooves, one knob crimson", lift(
        rect(36, 40, 184, 176, 16, "url(#bezel)", "#000000", 1.5),
        *[rect(56, y, 144, 10, 5, "#050506") for y in (73, 123, 173)],
        circle(92, 78, 18, "url(#ball)", "#000000", 1.5), circle(168, 128, 18, "url(#dome-red)", "#4A0410", 1.5),
        circle(116, 178, 18, "url(#ball)", "#000000", 1.5))),

    "extensions": ("a porcelain puzzle piece with a crimson knob", lift(
        rect(60, 84, 112, 112, 16, "url(#porcelain)", "#000000", 1.5), circle(116, 80, 24, "url(#porcelain)", "#000000", 1.5),
        rect(62, 86, 108, 50, 14, "url(#soft-sheen)"), circle(178, 140, 24, "url(#dome-red)", "#4A0410", 1.5))),

    "tasks": ("a checklist on a clipboard, the first ticked in crimson", lift(
        rect(48, 40, 160, 180, 14, "url(#maple)", "#000000", 1.5),
        page_sheet(62, 58, 132, 152), rect(98, 30, 60, 26, 8, "url(#chrome)", "#000000", 1.5),
        path("M 78 92 L 90 104 L 112 80", "none", RED, 10),
        rect(78, 126, 26, 26, 6, "none", "#8E8E98", 6), rect(78, 170, 26, 26, 6, "none", "#8E8E98", 6),
        lines(122, [88, 134, 178], [58, 52, 46], 8, "#8E8E98"))),

    "dictionary": ("a thick book with a crimson A on its cover", lift(
        book(66, "url(#bezel)"),
        path("M 104 170 L 128 92 L 146 92 L 170 170 L 152 170 L 147 152 L 127 152 L 122 170 Z M 131 138 L 143 138 L 137 116 Z",
             "url(#red)", "#5E0614", 1, ' fill-rule="evenodd"'))),

    "games": ("a game controller with crimson buttons", lift(
        path("M 84 84 L 172 84 C 204 84 222 116 226 156 C 230 190 204 200 186 178 L 170 158 L 86 158 L 70 178 C 52 200 26 190 30 156 C 34 116 52 84 84 84 Z",
             "url(#plastic)", "#000000", 2),
        path("M 84 86 L 172 86 C 196 86 212 104 218 126 L 38 126 C 44 104 60 86 84 86 Z", "url(#soft-sheen)"),
        rect(64, 112, 44, 14, 4, "url(#silver)"), rect(79, 97, 14, 44, 4, "url(#silver)"),
        circle(170, 106, 10, "url(#dome-red)"), circle(190, 126, 10, "url(#dome-red)"),
        circle(150, 126, 10, "url(#ball)"), circle(170, 146, 10, "url(#ball)"))),
}

# ───────────── more common jobs ─────────────
MORE = {
    "chess": ("a porcelain rook on a crimson base", lift(
        path("M 78 52 L 100 52 L 100 70 L 118 70 L 118 52 L 138 52 L 138 70 L 156 70 L 156 52 L 178 52 L 178 96 L 160 110 "
             "L 164 168 L 92 168 L 96 110 L 78 96 Z", "url(#porcelain)", "#000000", 2),
        path("M 80 54 L 98 54 L 98 72 L 120 72 L 120 54 L 136 54 L 136 72 L 158 72 L 158 54 L 176 54 L 176 80 L 80 80 Z", "url(#soft-sheen)"),
        rect(84, 166, 88, 18, 6, "url(#silver)", "#000000", 1.5),
        rect(68, 182, 120, 30, 12, "url(#red)", "#5E0614", 2), rect(70, 184, 116, 12, 8, "#FFFFFF", extra=' fill-opacity="0.3"'))),

    "cards": ("two playing cards fanned, the front one with a crimson heart", lift(
        '<g transform="rotate(-14 128 150)">' + rect(58, 50, 104, 150, 12, "url(#red)", "#5E0614", 2)
        + rect(68, 60, 84, 130, 8, "none", "#F3C9CF", 3, ' stroke-opacity="0.6"') + '</g>',
        '<g transform="rotate(10 128 150)">' + rect(98, 52, 104, 150, 12, "url(#paper-w)", "#000000", 2)
        + path("M 150 152 C 116 126 120 96 140 96 C 147 96 150 102 150 106 C 150 102 153 96 160 96 C 180 96 184 126 150 152 Z", "url(#red)")
        + '</g>')),

    "mines": ("a mine with its spikes and a glint, and a crimson flag beside it", lift(
        *[f'<rect x="120" y="52" width="16" height="152" rx="6" fill="url(#chrome-h)" stroke="#000000" stroke-width="1.5" transform="rotate({a} 128 128)"/>'
          for a in (0, 45, 90, 135)],
        circle(128, 128, 52, "url(#plastic)", "#000000", 2), circle(128, 128, 50, "none", "#FFFFFF", 1.5, ' stroke-opacity="0.25"'),
        '<ellipse cx="112" cy="110" rx="14" ry="9" fill="#FFFFFF" fill-opacity="0.55" transform="rotate(-35 112 110)"/>',
        rect(186, 146, 6, 74, 3, "url(#chrome-h)", "#000000", 1), path("M 192 148 L 226 162 L 192 176 Z", "url(#red)", "#5E0614", 1.5))),

    "sudoku": ("a puzzle grid on paper, one square filled crimson", lift(
        rect(40, 40, 176, 176, 10, "url(#paper)", "#000000", 1.5),
        *[rect(56 + c * 50, 56 + r * 50, 44, 44, 4, "url(#red)" if (r, c) == (1, 1) else "#FFFFFF", "#B9B2A0", 1.5)
          for r in range(3) for c in range(3)],
        *[rect(70 + c * 50, 70 + r * 50, 16, 16, 3, "#6E6E78") for r, c in ((0, 0), (0, 2), (2, 1), (1, 2))])),

    "keyboard": ("a dark keyboard with porcelain keys, Enter crimson", lift(
        rect(28, 72, 200, 112, 16, "url(#plastic)", "#000000", 2), rect(28, 72, 200, 112, 16, "url(#soft-sheen)"),
        *[key(40 + c * 30 + (r % 2) * 8, 84 + r * 30, 24, 24, 5) for r in range(2) for c in range(6)],
        key(40, 144, 24, 24, 5), key(70, 144, 96, 24, 5), key(172, 144, 24, 24, 5),
        key(202, 84, 16, 84, 5, "url(#red)"))),

    "display": ("a monitor showing a crimson sun of brightness", lift(
        monitor(circle(128, 114, 50, "url(#glow-red)")
                + "".join(f'<rect x="125" y="70" width="6" height="14" rx="3" fill="#F3C9CF" transform="rotate({a} 128 114)"/>'
                          for a in range(0, 360, 45))
                + circle(128, 114, 20, "url(#dome-red)")))),

    "users": ("two people as porcelain busts, the front one crimson", lift(
        circle(96, 92, 26, "url(#ball)", "#000000", 1.5), path("M 52 176 A 44 42 0 0 1 140 176 Z", "url(#ball)", "#000000", 1.5),
        circle(158, 112, 30, "url(#dome-red)", "#4A0410", 1.5), path("M 106 210 A 52 50 0 0 1 210 210 Z", "url(#red)", "#5E0614", 1.5))),

    "accessibility": ("the figure of universal access, white on a glossy crimson dome", lift(
        circle(128, 128, 84, "url(#dome-red)", "#4A0410", 2),
        circle(128, 76, 14, "#FFFFFF"),
        path("M 76 102 L 128 112 L 180 102 M 128 112 L 128 146 M 128 146 L 104 194 M 128 146 L 152 194", "none", "#FFFFFF", 16),
        '<ellipse cx="128" cy="78" rx="52" ry="26" fill="#FFFFFF" fill-opacity="0.22"/>')),

    "colour-picker": ("an eyedropper: a glass tube of crimson under a dark bulb", lift(
        '<g transform="rotate(45 128 128)">',
        rect(110, 28, 36, 56, 18, "url(#plastic)", "#000000", 2), rect(112, 30, 32, 22, 16, "url(#soft-sheen)"),
        rect(104, 80, 48, 16, 6, "url(#chrome)", "#000000", 1.5),
        path("M 114 96 L 142 96 L 140 186 L 132 214 L 124 214 L 116 186 Z", "#FFFFFF", "#000000", 1.5, ' fill-opacity="0.25"'),
        path("M 116 140 L 140 140 L 140 186 L 132 214 L 124 214 L 116 186 Z", "url(#red)"),
        rect(118, 98, 6, 110, 3, "#FFFFFF", extra=' fill-opacity="0.5"'),
        '</g>')),

    "usb-writer": ("a USB stick with a chrome plug and a crimson lamp", lift(
        '<g transform="rotate(-35 128 128)">',
        rect(108, 34, 40, 46, 4, "url(#chrome-h)", "#000000", 1.5), rect(116, 44, 8, 8, 1, "#1B1B1F"), rect(132, 44, 8, 8, 1, "#1B1B1F"),
        rect(96, 76, 64, 140, 16, "url(#porcelain)", "#000000", 2), rect(98, 78, 30, 136, 14, "url(#soft-sheen)"),
        lamp(128, 190, 7),
        '</g>')),

    "diff": ("two pages side by side, the changed lines marked crimson", lift(
        page_sheet(34, 46, 88, 164), page_sheet(134, 46, 88, 164),
        lines(46, [70, 90, 130, 150, 170], [64, 52, 64, 44, 58], 7, "#8E8E98"), rect(42, 106, 72, 14, 4, "url(#red)"),
        lines(146, [70, 90, 130, 150, 170], [64, 52, 64, 44, 58], 7, "#8E8E98"), rect(142, 106, 72, 14, 4, "url(#red)"),
        path("M 104 128 L 152 128", "none", "#6E6E78", 6, ' stroke-dasharray="2 10"'))),

    "hex-editor": ("a dark screen of bytes in pairs, one pair crimson", lift(
        rect(36, 48, 184, 160, 18, "url(#bezel)", "#000000", 2),
        screen(48, 60, 160, 136, 12, "".join(
            rect(62 + c * 36, 78 + r * 26, 12, 14, 2, RED if (r, c) == (2, 2) else "#9EA2AA")
            + rect(77 + c * 36, 78 + r * 26, 12, 14, 2, RED if (r, c) == (2, 2) else "#9EA2AA")
            for r in range(4) for c in range(4))))),

    "feeds": ("the feed mark in crimson on a porcelain plate", lift(
        rect(44, 44, 168, 168, 30, "url(#porcelain)", "#000000", 2), rect(46, 46, 164, 76, 28, "url(#soft-sheen)"),
        circle(86, 170, 15, "url(#red)"),
        path("M 74 124 A 58 58 0 0 1 132 182", "none", "url(#red)", 18), path("M 74 80 A 102 102 0 0 1 176 182", "none", "url(#red)", 18))),

    "podcasts": ("a studio microphone: a chrome grille on its stand, the on-air lamp crimson", lift(
        rect(92, 32, 72, 116, 36, "url(#chrome-h)", "#000000", 2),
        *[rect(98, y, 60, 3, 1.5, "#000000", extra=' fill-opacity="0.35"') for y in range(50, 134, 10)],
        path("M 74 116 A 54 54 0 0 0 182 116", "none", "url(#steel)", 10),
        rect(122, 168, 12, 30, 4, "url(#steel)"), rect(84, 194, 88, 18, 9, "url(#plastic)", "#000000", 1.5),
        lamp(128, 158, 6))),

    "clipboard": ("a clipboard holding a pasted slip, its tab crimson", lift(
        rect(52, 44, 152, 176, 14, "url(#maple)", "#000000", 1.5),
        page_sheet(66, 64, 124, 140), lines(82, [88, 108, 128], [88, 72, 88], 7, "#B9B2A0"),
        rect(78, 144, 110, 48, 6, "url(#paper)", "#000000", 1.5), rect(78, 144, 22, 48, 6, "url(#red)"),
        lines(110, [156, 172], [64, 48], 7, "#B9B2A0"),
        rect(98, 32, 60, 28, 8, "url(#chrome)", "#000000", 1.5))),

    "magnifier": ("a chrome magnifier over a crimson point, made large", lift(
        path("M 158 158 L 204 204", "none", "url(#plastic)", 26),
        circle(110, 110, 64, "url(#glass)", "url(#chrome)", 14),
        circle(110, 110, 26, "url(#dome-red)"),
        circle(110, 110, 57, "url(#glare)"))),
}
DRAWN.update(MORE)

# ───────────── the shell's own pictures (branding/src/apps), for programs that do the same job ─────────────
OURS = ["files", "terminal", "calculator", "calendar", "camera", "clock", "disks", "imageviewer", "notes",
        "screenshot", "recorder", "settings", "software", "taskmgr", "video", "voicememos", "paint", "messenger",
        "online", "cdplayer", "writer", "sheets", "slides"]

# ───────────── icon names (as programs' .desktop Icon= give them) → picture ─────────────
# Only programs whose own icon is a picture of their job, not a brand: those keep their mark, on the tile (adaptive).
NAMES = {
    "files": "org.gnome.Nautilus nautilus system-file-manager file-manager org.kde.dolphin dolphin thunar org.xfce.thunar "
             "nemo pcmanfm pcmanfm-qt caja org.gnome.Files",
    "terminal": "org.gnome.Terminal gnome-terminal utilities-terminal org.gnome.Console kgx org.gnome.Ptyxis konsole "
                "org.kde.konsole kitty Alacritty xterm foot xfce4-terminal org.xfce.terminal terminator tilix "
                "com.gexperts.Tilix lxterminal qterminal terminal mate-terminal",
    "calculator": "org.gnome.Calculator gnome-calculator accessories-calculator kcalc org.kde.kcalc galculator "
                  "org.kde.kalk qalculate qalculate-gtk mate-calc",
    "calendar": "org.gnome.Calendar gnome-calendar x-office-calendar office-calendar korganizer org.kde.korganizer "
                "org.kde.merkuro.calendar",
    "camera": "org.gnome.Snapshot org.gnome.Cheese cheese kamoso org.kde.kamoso",
    "clock": "org.gnome.clocks gnome-clocks preferences-system-time org.kde.kclock",
    "disks": "org.gnome.DiskUtility gnome-disks gparted org.kde.partitionmanager partitionmanager",
    "imageviewer": "org.gnome.Loupe org.gnome.eog eog org.kde.gwenview gwenview ristretto org.xfce.ristretto gthumb "
                   "org.gnome.gThumb image-viewer viewnior gpicview lximage-qt shotwell org.gnome.Shotwell "
                   "org.gnome.Photos gnome-photos eom",
    "notes": "org.gnome.Notes bijiben gnote org.gnome.Gnote xpad knotes org.kde.knotes",
    "screenshot": "org.gnome.Screenshot gnome-screenshot applets-screenshooter spectacle org.kde.spectacle "
                  "xfce4-screenshooter org.xfce.screenshooter",
    "recorder": "io.github.seadve.Kooha kooha",
    "settings": "org.gnome.Settings gnome-control-center preferences-system preferences-desktop systemsettings "
                "org.kde.systemsettings xfce4-settings-manager org.xfce.settings.manager lxqt-config "
                "cinnamon-settings mate-control-center",
    "software": "org.gnome.Software gnome-software plasmadiscover org.kde.discover system-software-install "
                "system-software-update pamac pamac-manager octopi",
    "taskmgr": "org.gnome.SystemMonitor gnome-system-monitor utilities-system-monitor ksysguard "
               "org.kde.plasma-systemmonitor plasma-systemmonitor xfce4-taskmanager org.xfce.taskmanager htop btop "
               "lxtask qps org.gnome.Usage",
    "video": "org.gnome.Totem totem org.gnome.Showtime mpv io.mpv.Mpv celluloid io.github.celluloid_player.Celluloid "
             "haruna org.kde.haruna parole org.xfce.parole dragonplayer org.kde.dragonplayer multimedia-video-player",
    "voicememos": "org.gnome.SoundRecorder gnome-sound-recorder audio-recorder",
    "paint": "drawing com.github.maoschanz.drawing kolourpaint org.kde.kolourpaint mtpaint",
    "messenger": "org.gnome.Polari polari empathy konversation org.kde.konversation internet-chat",
    "online": "web-browser org.gnome.Epiphany epiphany falkon org.kde.falkon konqueror org.kde.konqueror",
    "cdplayer": "org.gnome.SoundJuicer sound-juicer brasero org.gnome.Brasero",
    "text-editor": "org.gnome.TextEditor gnome-text-editor org.gnome.gedit gedit accessories-text-editor kate "
                   "org.kde.kate kwrite org.kde.kwrite mousepad org.xfce.mousepad pluma xed featherpad leafpad "
                   "l3afpad text-editor",
    "document-viewer": "org.gnome.Evince evince org.gnome.Papers okular org.kde.okular atril zathura xreader "
                       "qpdfview document-viewer epdfview",
    "archive": "org.gnome.FileRoller file-roller ark org.kde.ark xarchiver engrampa utilities-file-archiver "
               "lxqt-archiver",
    "music": "org.gnome.Music gnome-music rhythmbox org.gnome.Rhythmbox3 lollypop org.gnome.Lollypop elisa "
             "org.kde.elisa juk org.kde.juk multimedia-audio-player audio-player",
    "mail": "org.gnome.Geary geary kmail org.kde.kmail2 kmail2 mail-client internet-mail",
    "contacts": "org.gnome.Contacts gnome-contacts x-office-address-book kaddressbook org.kde.kaddressbook",
    "maps": "org.gnome.Maps gnome-maps marble org.kde.marble",
    "weather": "org.gnome.Weather gnome-weather org.kde.kweather",
    "help": "org.gnome.Yelp yelp help-browser khelpcenter org.kde.khelpcenter system-help",
    "fonts": "org.gnome.font-viewer gnome-font-viewer font-manager org.gnome.FontManager preferences-desktop-font "
             "kfontview",
    "characters": "org.gnome.Characters gnome-characters accessories-character-map gucharmap kcharselect "
                  "org.kde.kcharselect",
    "backup": "org.gnome.DejaDup deja-dup timeshift kbackup org.kde.kbackup backintime",
    "passwords": "org.gnome.seahorse.Application seahorse kwalletmanager org.kde.kwalletmanager5 "
                 "org.kde.kwalletmanager org.gnome.World.Secrets",
    "remote-desktop": "org.gnome.Connections gnome-connections krdc org.kde.krdc vinagre "
                      "preferences-desktop-remote-desktop",
    "virtual-machines": "org.gnome.Boxes gnome-boxes virt-manager",
    "logs": "org.gnome.Logs gnome-logs ksystemlog org.kde.ksystemlog",
    "disk-usage": "org.gnome.baobab baobab filelight org.kde.filelight",
    "scanner": "org.gnome.SimpleScan simple-scan skanlite org.kde.skanlite skanpage org.kde.skanpage xsane",
    "printer": "system-config-printer printer-settings",
    "bluetooth": "blueman blueman-manager preferences-system-bluetooth",
    "network": "nm-connection-editor preferences-system-network",
    "sound": "pavucontrol org.pulseaudio.pavucontrol pavucontrol-qt multimedia-volume-control "
             "org.pipewire.Helvum helvum",
    "power": "org.gnome.PowerStats gnome-power-statistics xfce4-power-manager org.xfce.powermanager "
             "preferences-system-power",
    "code": "org.gnome.Builder gnome-builder kdevelop org.kde.kdevelop",
    "firewall": "firewall-config gufw",
    "downloads": "ktorrent org.kde.ktorrent de.haeckerfelix.Fragments fragments",
    "books": "com.github.johnfactotum.Foliate foliate org.gnome.Books gnome-books",
    "system-info": "kinfocenter org.kde.kinfocenter hardinfo hardinfo2",
    "tweaks": "org.gnome.tweaks gnome-tweaks",
    "extensions": "org.gnome.Extensions org.gnome.Shell.Extensions",
    "tasks": "org.gnome.Todo gnome-todo",
    "dictionary": "org.gnome.Dictionary gnome-dictionary accessories-dictionary",
    "games": "applications-games",
    "chess": "org.gnome.Chess gnome-chess knights org.kde.knights",
    "cards": "org.gnome.Aisleriot gnome-aisleriot sol kpat org.kde.kpat",
    "mines": "org.gnome.Mines gnome-mines kmines org.kde.kmines",
    "sudoku": "org.gnome.Sudoku gnome-sudoku ksudoku org.kde.ksudoku",
    "keyboard": "preferences-desktop-keyboard input-keyboard onboard ibus-setup",
    "display": "preferences-desktop-display arandr lxrandr nwg-displays",
    "users": "system-users preferences-system-users config-users users-admin",
    "accessibility": "preferences-desktop-accessibility orca",
    "colour-picker": "gpick kcolorchooser org.kde.kcolorchooser gcolor3 nl.hjdskes.gcolor3 com.github.finefindus.eyedropper",
    "usb-writer": "org.gnome.MultiWriter gnome-multi-writer com.system76.Popsicle isoimagewriter org.kde.isoimagewriter "
                  "usb-creator-gtk mintstick io.gitlab.adhami3310.Impression",
    "diff": "kompare org.kde.kompare diffuse",
    "hex-editor": "org.gnome.GHex ghex okteta org.kde.okteta",
    "feeds": "liferea akregator org.kde.akregator io.gitlab.news_flash.NewsFlash",
    "podcasts": "org.gnome.Podcasts gnome-podcasts kasts org.kde.kasts",
    "clipboard": "parcellite clipit diodon klipper org.kde.klipper",
    "magnifier": "kmag org.kde.kmag",
}

INDEX = """[Icon Theme]
Name=Crimson Banner
Comment=Crimson Banner OS's icons: every program as an object on the deck's glossy graphite key, folders and files in glass
Inherits=Adwaita,breeze,hicolor
Example=org.gnome.Nautilus
Directories={dirs}
"""
CONTEXTS = {"apps": "Applications", "places": "Places", "mimetypes": "MimeTypes"}


def render(svg_path, size, png_path):
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", png_path, svg_path], check=True)


def index():
    dirs = [f"{size}/{c}" for c in CONTEXTS for size in ["scalable"] + [f"{s}x{s}" for s in SIZES]]
    text = INDEX.format(dirs=",".join(dirs))
    for c, context in CONTEXTS.items():
        text += f"\n[scalable/{c}]\nSize=256\nMinSize=16\nMaxSize=512\nType=Scalable\nContext={context}\n"
        text += "".join(f"\n[{s}x{s}/{c}]\nSize={s}\nType=Fixed\nContext={context}\n" for s in SIZES)
    return dirs, text


def write(context, pictures, names, prefix="crimson-"):
    """One file per picture (<prefix><picture>) in a context's folders, and every icon name a link to its picture."""
    for picture, svg in pictures.items():
        base = prefix + picture
        svg_path = os.path.join(OUT, "scalable", context, base + ".svg")
        with open(svg_path, "w") as f:
            f.write(svg)
        for s in SIZES:
            render(svg_path, s, os.path.join(OUT, f"{s}x{s}", context, base + ".png"))
    for n, picture in sorted(names.items()):
        os.symlink(f"{prefix}{picture}.svg", os.path.join(OUT, "scalable", context, n + ".svg"))
        for s in SIZES:
            os.symlink(f"{prefix}{picture}.png", os.path.join(OUT, f"{s}x{s}", context, n + ".png"))


def by_name(names, pictures, seen):
    """{icon name: picture}, each name under one picture only (<seen> holds every context's)."""
    out = {}
    for picture, words in names.items():
        assert picture in pictures, picture
        for n in words.split():
            assert n not in seen, f"{n} is under both {seen[n]} and {picture}"
            seen[n] = out[n] = picture
    return out


def main():
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    dirs, text = index()
    for d in dirs:
        os.makedirs(os.path.join(OUT, d))
    with open(os.path.join(OUT, "index.theme"), "w") as f:
        f.write(text)

    pictures = {}
    for name, (what, body) in DRAWN.items():
        pictures[name] = page(body, what)
    for app in OURS:
        with open(os.path.join(APPS, app + ".svg")) as f:
            src = f.read()
        pictures[app] = re.sub(r"branding/app-icons\.py -->", "branding/app-icons.py; in the icon theme by branding/icon-theme.py -->", src, count=1)

    seen = {}
    apps = by_name(NAMES, pictures, seen)
    write("apps", pictures, apps)
    with open(os.path.join(OUT, "names.txt"), "w") as f:      # for the shell: which programs' names the theme draws
        f.write("".join(f"{n}\n" for n in sorted(apps)))
    for context, drawn, names in (("places", PLACES, PLACE_NAMES), ("mimetypes", KINDS, KIND_NAMES)):
        write(context, {n: stand(body, what) for n, (what, body) in drawn.items()}, by_name(names, drawn, seen),
              "crimson-place-" if context == "places" else "crimson-file-")
    unused = sorted(set(pictures) - set(NAMES))
    print(f"icons/CrimsonBanner: {len(pictures)} app pictures for {len(apps)} program names, {len(PLACES)} of places, "
          f"{len(KINDS)} of files, {len(SIZES)} PNG sizes" + (f"; not used yet: {', '.join(unused)}" if unused else ""))


if __name__ == "__main__":
    main()
