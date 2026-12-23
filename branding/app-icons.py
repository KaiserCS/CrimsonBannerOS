#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The shell's app icons, drawn as objects on the deck's glossy key (DESIGN.md, "Icons"; branding/README.md).

    python3 branding/app-icons.py       writes branding/src/apps/*.svg, app-*.svg and parts/*.svg (committed)
    python3 branding/render.py          then renders them to assets/apps, apps/*/icon.png and utilities/data/parts
    python3 branding/icon-theme.py      and copies them into the icon theme

Each picture is the thing the app is in its restyle (DESIGN.md, "Deck"): Calculator's keypad and red display,
Clock's chrome face, Notes' cream notepad under the accent's leather, Voice Memos' cassette, Terminal's amber screen.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from deck_art import (RED, INK, block, circle, gear, graticule, key, lamp, lift, lines, monitor, page, page_sheet, path, pen,  # noqa: E402
                      rect, reel, screen, segs, tick_ring)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "branding", "src")




APPS = {
    # ───────────── the utilities ─────────────
    "calculator": ("a dark calculator: its keys raised, the red display under glass and the equals key in crimson", lift(
        rect(54, 34, 148, 190, 22, "url(#plastic)", "#000000", 2),
        rect(54, 34, 148, 190, 22, "url(#soft-sheen)"),
        rect(68, 50, 120, 46, 9, "url(#glass)", "#000000", 1.5),
        segs(116, 62, 4), rect(70, 52, 116, 16, 7, "url(#glare)"),
        *[key(68 + c * 31, 108 + r * 28, 25, 22, 6, "url(#porcelain)" if c < 3 else "url(#silver)")
          for r in range(4) for c in range(4) if not (r == 3 and c == 3)],
        key(161, 192, 25, 22, 6, "url(#red)"))),

    "clock": ("a chrome-rimmed clock face under glass, its second hand crimson", lift(
        circle(128, 128, 90, "url(#chrome)", "#000000", 2),
        circle(128, 128, 76, "url(#paper-w)", "#5A5A63", 2),
        tick_ring(128, 128, 70),
        path("M 128 128 L 128 76", "none", INK, 10), path("M 128 128 L 164 146", "none", INK, 10),
        path("M 128 146 L 128 66", "none", RED, 4), circle(128, 128, 8, RED),
        path("M 66 112 A 64 64 0 0 1 190 112 Q 128 92 66 112 Z", "#FFFFFF", extra=' fill-opacity="0.55"'))),

    "notes": ("a cream notepad with blue rules and a red margin, bound in the accent's leather", lift(
        rect(62, 52, 136, 172, 6, "#D8CFB4"), rect(58, 48, 136, 172, 6, "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.35"'),
        *[rect(64, y, 124, 2.5, 1, "#8DB2D8") for y in (102, 124, 146, 168, 190)],
        rect(84, 74, 2.5, 140, 0, "#E0525F"), rect(89, 74, 2.5, 140, 0, "#E0525F"),
        rect(96, 84, 70, 9, 4.5, "#3A3A42"),
        rect(52, 32, 148, 42, 10, "url(#leather)", "#3C0410", 1.5),
        rect(52, 32, 148, 42, 10, "url(#soft-sheen)"),
        path("M 60 44 L 192 44", "none", "#F3C9CF", 2, ' stroke-dasharray="6 5" stroke-opacity="0.7"'),
        path("M 160 70 L 160 150 L 170 140 L 180 150 L 180 70 Z", "url(#red)"))),

    "terminal": ("a monitor's dark bezel round a screen of amber phosphor under curved glass, its power lamp crimson", lift(
        rect(36, 44, 184, 148, 22, "url(#bezel)", "#000000", 2), rect(36, 44, 184, 148, 22, "url(#soft-sheen)"),
        screen(52, 58, 152, 112, 16,
               circle(128, 114, 90, "url(#glow-amber)", extra=' opacity="0.5"')
               + path("M 72 92 L 96 112 L 72 132", "none", "#FFB347", 11)
               + rect(108, 124, 44, 11, 3, "#FFB347")
               + "".join(rect(54, y, 148, 1.5, 0, "#000000", extra=' fill-opacity="0.35"') for y in range(62, 168, 5))),
        rect(100, 192, 56, 14, 0, "url(#steel)"), rect(76, 204, 104, 12, 6, "url(#steel)", "#000000", 1.5),
        lamp(196, 182, 4))),

    "files": ("a porcelain folder with papers in it and a crimson label", lift(
        path("M 44 70 Q 44 58 56 58 L 104 58 L 118 72 L 200 72 Q 212 72 212 84 L 212 200 Q 212 212 200 212 L 56 212 Q 44 212 44 200 Z",
             "url(#steel)", "#000000", 1.5),
        rect(62, 82, 128, 90, 4, "url(#paper)", "#000000", 1, ' stroke-opacity="0.3"'),
        rect(70, 90, 128, 84, 4, "url(#paper-w)", "#000000", 1, ' stroke-opacity="0.3"'),
        path("M 40 112 Q 40 102 50 102 L 206 102 Q 216 102 216 112 L 212 200 Q 212 212 200 212 L 56 212 Q 44 212 44 200 Z",
             "url(#porcelain)", "#000000", 1.5),
        path("M 42 112 Q 42 104 50 104 L 206 104 Q 214 104 214 112 L 213 150 L 43 150 Z", "url(#soft-sheen)"),
        rect(64, 124, 56, 14, 4, "url(#red)", "#5E0614", 1))),

    "voicememos": ("a cassette with a cream label, its tape between two reels and a crimson record stripe", lift(
        rect(34, 62, 188, 132, 14, "url(#plastic)", "#000000", 2), rect(34, 62, 188, 132, 14, "url(#soft-sheen)"),
        rect(50, 74, 156, 82, 8, "url(#paper)"), rect(50, 74, 156, 16, 8, "url(#red)"), rect(50, 84, 156, 6, 0, "url(#red)"),
        rect(78, 104, 100, 40, 20, "#141417", "#000000", 1.5),
        reel(98, 124), reel(158, 124),
        path("M 70 194 L 82 166 L 174 166 L 186 194 Z", "url(#bezel)"),
        circle(102, 182, 5, INK), circle(154, 182, 5, INK))),

    "calendar": ("a desk calendar: a cream pad under the accent's leather on chrome rings, one day ringed in crimson", lift(
        rect(46, 58, 164, 158, 10, "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.35"'),
        *[rect(64 + c * 28, 104 + r * 26, 16, 14, 3, "#B9B2A0" if (r, c) != (1, 2) else "#3A3A42") for r in range(4) for c in range(5)],
        circle(128, 137, 17, "none", RED, 5),
        rect(42, 42, 172, 46, 12, "url(#leather)", "#3C0410", 1.5), rect(42, 42, 172, 46, 12, "url(#soft-sheen)"),
        path("M 52 56 L 204 56", "none", "#F3C9CF", 2, ' stroke-dasharray="6 5" stroke-opacity="0.6"'),
        rect(80, 30, 14, 36, 7, "url(#chrome-h)", "#000000", 1), rect(162, 30, 14, 36, 7, "url(#chrome-h)", "#000000", 1))),

    "camera": ("a camera: chrome top, dark body, a glass lens and a crimson shutter button", lift(
        path("M 92 74 L 104 54 L 152 54 L 164 74 Z", "url(#chrome)", "#000000", 1.5),
        rect(34, 72, 188, 126, 18, "url(#plastic)", "#000000", 2),
        rect(34, 72, 188, 34, 18, "url(#chrome)"), rect(34, 92, 188, 14, 0, "url(#chrome)"),
        rect(34, 72, 188, 126, 18, "none", "#000000", 2),
        *[rect(40 + i * 8, 112, 4, 80, 2, "#000000", extra=' fill-opacity="0.18"') for i in range(23)],
        circle(128, 146, 48, "url(#chrome)", "#000000", 1.5), circle(128, 146, 38, "url(#bezel)"),
        circle(128, 146, 29, "url(#lens)", "#000000", 1.5),
        '<ellipse cx="118" cy="134" rx="10" ry="6" fill="#FFFFFF" fill-opacity="0.55" transform="rotate(-30 118 134)"/>',
        rect(176, 56, 26, 16, 5, "url(#red)", "#4A0410", 1.5), rect(178, 57, 22, 6, 3, "#FFFFFF", extra=' fill-opacity="0.4"'),
        rect(54, 82, 22, 12, 3, "url(#glass)"))),

    "cdplayer": ("a silver disc catching the light, its hub crimson", lift(
        circle(128, 128, 84, "url(#ball)", "#6E6E78", 1.5),
        path("M 128 128 L 72 66 A 84 84 0 0 1 116 45 Z", "#FFFFFF", extra=' fill-opacity="0.6"'),
        path("M 128 128 L 184 190 A 84 84 0 0 1 140 211 Z", "#FFFFFF", extra=' fill-opacity="0.45"'),
        circle(128, 128, 30, "url(#red)", "#5E0614", 1.5), circle(128, 128, 11, "url(#glass)"))),

    "disks": ("an open drive: a chrome platter, its arm and a crimson activity lamp", lift(
        rect(48, 36, 160, 188, 16, "url(#steel)", "#000000", 2), rect(48, 36, 160, 188, 16, "url(#soft-sheen)"),
        circle(128, 112, 62, "url(#chrome)", "#000000", 1.5),
        circle(128, 112, 44, "none", "#FFFFFF", 1, ' stroke-opacity="0.5"'), circle(128, 112, 30, "none", "#000000", 1, ' stroke-opacity="0.2"'),
        circle(128, 112, 13, "url(#steel)", "#000000", 1.5),
        path("M 182 186 L 150 136", "none", "url(#plastic)", 9), circle(184, 190, 11, "url(#steel)", "#000000", 1.5),
        circle(148, 132, 6, "#3A3A42"),
        *[circle(x, y, 4, "#6E6E78") for x, y in ((62, 50), (194, 50), (62, 210), (194, 210))],
        lamp(72, 196, 6))),

    "gems": ("a cut ruby catching the light", lift(
        path("M 80 64 L 176 64 L 216 108 L 128 212 L 40 108 Z", "#7E0A1C", "#3C0410", 2),
        path("M 80 64 L 104 108 L 40 108 Z", "#E8243A"), path("M 176 64 L 152 108 L 216 108 Z", "#9A0B22"),
        path("M 80 64 L 176 64 L 152 108 L 104 108 Z", "url(#red)"),
        path("M 104 108 L 152 108 L 128 212 Z", RED), path("M 40 108 L 104 108 L 128 212 Z", "#E0293F"),
        path("M 152 108 L 216 108 L 128 212 Z", "#8A0A20"),
        path("M 92 70 L 128 70 L 112 96 Z", "#FFFFFF", extra=' fill-opacity="0.75"'),
        circle(72, 98, 4, "#FFFFFF", extra=' fill-opacity="0.9"'))),

    "imageviewer": ("a print on a white mount: sky, grey hills and a crimson sun", lift(
        '<g transform="rotate(-4 128 128)">',
        rect(40, 52, 176, 152, 6, "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        rect(56, 68, 144, 108, 2, "url(#sky)"),
        circle(164, 100, 14, "url(#dome-red)"),
        path("M 56 176 L 56 150 L 96 116 L 132 148 L 156 130 L 200 164 L 200 176 Z", "#6E6E78"),
        path("M 56 176 L 56 162 L 104 140 L 150 162 L 200 154 L 200 176 Z", "#3A3A42"),
        rect(56, 68, 144, 108, 2, "none", "#000000", 1, ' stroke-opacity="0.3"'),
        '</g>')),

    "breaker": ("a silver ball and paddle below two rows of bricks", lift(
        *[key(x, 54, 54, 32, 6, "url(#red)") for x in (40, 101, 162)],
        *[key(x, 94, 54, 32, 6, "url(#steel)") for x in (40, 162)],
        circle(126, 148, 18, "url(#ball)", INK, 1),
        key(54, 182, 148, 24, 12, "url(#red)"),
        rect(74, 182, 108, 24, 2, "url(#steel)"))),

    "minefield": ("a crimson survey flag on a grid of steel keys", lift(
        *[key(x, y, 48, 32, 6, "url(#steel)") for x in (48, 104, 160) for y in (134, 176)],
        rect(92, 46, 10, 126, 5, "url(#porcelain)", INK, 1),
        circle(97, 46, 9, "url(#ball)"),
        path("M 102 52 L 210 84 L 102 118 Z", "url(#red)", "#5E0614", 2),
        path("M 105 56 L 190 83 L 105 75 Z", "url(#soft-sheen)"))),

    "mahjongg": ("two ivory tiles, the front one's circle crimson", lift(
        rect(48, 52, 90, 120, 12, "#C9B98F"), rect(44, 46, 90, 120, 12, "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        circle(72, 76, 11, "#2F6B45"), circle(106, 136, 11, "#2F6B45"), circle(89, 106, 11, "#3A3A42"),
        rect(122, 92, 90, 120, 12, "#C9B98F"), rect(118, 86, 90, 120, 12, "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        circle(163, 146, 30, "url(#red)", "#5E0614", 1.5), circle(163, 146, 16, "url(#paper)"), circle(163, 146, 7, RED),
        rect(119, 87, 88, 40, 11, "url(#soft-sheen)"))),

    "messenger": ("two glossy speech bubbles, yours in crimson", lift(
        path("M 58 50 L 152 50 Q 170 50 170 68 L 170 116 Q 170 134 152 134 L 92 134 L 64 156 L 70 134 L 58 134 Q 40 134 40 116 L 40 68 Q 40 50 58 50 Z",
             "url(#porcelain)", "#000000", 1.5),
        path("M 58 52 L 152 52 Q 168 52 168 68 L 168 90 L 42 90 L 42 68 Q 42 52 58 52 Z", "url(#soft-sheen)"),
        circle(78, 92, 8, "#6E6E78"), circle(105, 92, 8, "#6E6E78"), circle(132, 92, 8, "#6E6E78"),
        path("M 110 118 L 198 118 Q 216 118 216 136 L 216 180 Q 216 198 198 198 L 190 198 L 196 218 L 168 198 L 110 198 Q 92 198 92 180 L 92 136 Q 92 118 110 118 Z",
             "url(#red)", "#5E0614", 1.5),
        path("M 110 120 L 198 120 Q 214 120 214 136 L 214 156 L 94 156 L 94 136 Q 94 120 110 120 Z", "url(#sheen)"))),

    "online": ("a white porcelain globe in a chrome ring (white, as Video's triangle, to read at 26 px), its meridians fine grey, its equator crimson and a small red star on it", lift(
        circle(128, 128, 86, "url(#chrome)", "#000000", 1.5), circle(128, 128, 80, "url(#ball)", "#000000", 1.5),
        path(graticule(128, 128, 80)[0], "none", "#6E6E78", 2.6, ' stroke-opacity="0.8"'),
        path(graticule(128, 128, 80)[1], "none", RED, 4.5),
        circle(128, 138, 14, "url(#glow-red)"),
        path("M 128.0 129.0 L 130.1 135.1 L 136.6 135.2 L 131.4 139.1 L 133.3 145.3 L 128.0 141.6 L 122.7 145.3 L 124.6 139.1 L 119.4 135.2 L 125.9 135.1 Z", RED),  # the red star, marking a place
        path("M 66 100 A 66 66 0 0 1 190 100 Q 128 80 66 100 Z", "#FFFFFF", extra=' fill-opacity="0.18"'))),

    "paint": ("a maple palette with wells of paint and a brush, its paint crimson", lift(
        path("M 128 44 C 190 44 222 82 214 124 C 208 156 172 150 160 168 C 148 188 168 214 124 214 C 70 214 38 176 38 128 C 38 80 76 44 128 44 Z",
             "url(#maple)", "#5A3A1A", 2),
        circle(92, 172, 14, "#1B1B1F"),
        circle(84, 98, 15, "url(#dome-red)"), circle(124, 78, 15, "url(#ball)"), circle(166, 92, 15, "#3A3A42"),
        circle(70, 136, 14, "url(#amber)"),
        pen(196, 64, 120, 148).replace("url(#plastic)", "url(#walnut)").replace("url(#brass)", "url(#chrome)").replace("url(#chrome)\" stroke", "#1B1B1F\" stroke", 1),
        circle(122, 146, 7, RED))),

    "pong": ("an arcade screen with two paddles and a crimson ball", lift(
        rect(36, 44, 184, 168, 22, "url(#bezel)", "#000000", 2), rect(36, 44, 184, 168, 22, "url(#soft-sheen)"),
        screen(52, 60, 152, 136, 16,
               "".join(rect(126, y, 4, 10, 1, "#6E6E78") for y in range(68, 190, 18))
               + rect(66, 90, 10, 44, 3, "#F2F2F5") + rect(180, 120, 10, 44, 3, "#F2F2F5")
               + circle(150, 108, 22, "url(#glow-red)") + rect(143, 101, 14, 14, 3, RED)))),

    "recorder": ("a monitor recording: a lit crimson record lamp on its screen", lift(
        monitor(circle(128, 114, 36, "none", "#F2F2F5", 8, ' stroke-opacity="0.85"') + lamp(128, 114, 20)))),

    "screenshot": ("chrome corner brackets round a print, a crimson sun on it", lift(
        rect(78, 86, 100, 80, 4, "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        rect(86, 94, 84, 56, 2, "url(#sky)"),
        path("M 86 150 L 86 136 L 112 116 L 136 134 L 150 124 L 170 140 L 170 150 Z", "#6E6E78"),
        circle(150, 110, 9, "url(#dome-red)"),
        *[path(d, "none", "url(#chrome-h)", 14) for d in (
            "M 48 88 L 48 56 Q 48 48 56 48 L 88 48", "M 168 48 L 200 48 Q 208 48 208 56 L 208 88",
            "M 208 168 L 208 200 Q 208 208 200 208 L 168 208", "M 88 208 L 56 208 Q 48 208 48 200 L 48 168")])),

    "settings": ("a chrome gear round a crimson enamel dome", lift(
        f'<path d="{gear(128, 128, 88, 68, 9)}" fill="url(#chrome)" stroke="#000000" stroke-width="2" stroke-linejoin="round"/>',
        circle(128, 128, 46, "url(#steel)", "#000000", 1.5), circle(128, 128, 34, "url(#bezel)"),
        circle(128, 128, 24, "url(#dome-red)", "#4A0410", 1.5),
        '<ellipse cx="128" cy="118" rx="12" ry="6" fill="#FFFFFF" fill-opacity="0.7"/>')),

    "taskmgr": ("a gauge: chrome bezel, black face, an amber band and a crimson needle", lift(
        circle(128, 128, 90, "url(#chrome)", "#000000", 2), circle(128, 128, 76, "url(#glass)", "#000000", 1.5),
        '<path d="M 182 182 A 76 76 0 0 0 202 128" fill="none" stroke="#D99A1E" stroke-width="12" transform="rotate(-20 128 128)"/>',
        tick_ring(128, 128, 68, 12, 3, 5, "#DCDCE3"),
        path("M 128 128 L 176 84", "none", RED, 7), circle(128, 128, 12, "url(#chrome)", "#000000", 1.5),
        path("M 64 108 A 66 66 0 0 1 192 108 Q 128 88 64 108 Z", "#FFFFFF", extra=' fill-opacity="0.18"'))),

    "video": ("a white porcelain play triangle on the key (white, not crimson: it reads at the taskbar's 26 px)", lift(
        path("M 100 76 L 182 128 L 100 180 Z", "url(#porcelain)", "#000000", 2),
        path("M 100 76 L 182 128 L 141 128 Z", "#FFFFFF", extra=' fill-opacity="0.35"'))),

    "blocks": ("falling blocks, glossy, the falling piece crimson", lift(
        *[block(x, y) for x, y in ((40, 182), (74, 182), (108, 182), (176, 182), (176, 148), (40, 148), (74, 148))],
        *[block(x, y, "url(#red)") for x, y in ((108, 62), (142, 62), (176, 62), (142, 96))])),

    # ───────────── the office and Software ─────────────
    "writer": ("a page with a crimson heading and a fountain pen across it", lift(
        page_sheet(56, 36, 136, 180),
        rect(76, 62, 66, 12, 6, "url(#red)"), lines(76, [92, 112, 132, 152, 172], [96, 84, 96, 64, 80], 7),
        pen(214, 98, 132, 206))),

    "sheets": ("a sheet of cells, one crimson", lift(
        page_sheet(48, 40, 160, 176),
        rect(48, 40, 160, 28, 6, "url(#silver)"), rect(48, 40, 34, 176, 6, "url(#silver)"),
        *[rect(48, y, 160, 2, 0, "#C4C4CC") for y in range(68, 216, 26)],
        *[rect(x, 40, 2, 176, 0, "#C4C4CC") for x in (82, 124, 166)],
        rect(126, 122, 39, 22, 2, "url(#red)"),
        rect(124, 120, 43, 26, 3, "none", "#7E0A1C", 2))),

    "slides": ("a screen on a chrome tripod showing bars, the tallest crimson", lift(
        rect(48, 32, 160, 12, 6, "url(#chrome)", "#000000", 1.5),
        rect(56, 42, 144, 110, 4, "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        rect(78, 110, 22, 30, 3, "url(#silver)"), rect(110, 92, 22, 48, 3, "url(#silver)"), rect(142, 66, 22, 74, 3, "url(#red)"),
        path("M 128 152 L 128 196 M 128 196 L 94 224 M 128 196 L 162 224", "none", "url(#chrome-h)", 8))),

    "studio": ("three pages fanned: a document, a sheet and a slide, the front one's heading crimson", lift(
        f'<g transform="rotate(-12 128 128)">{page_sheet(64, 44, 120, 160)}{rect(80, 64, 88, 44, 4, "url(#silver)")}</g>',
        f'<g transform="rotate(8 128 128)">{page_sheet(72, 44, 120, 160)}'
        + "".join(rect(72, y, 120, 2, 0, "#C4C4CC") for y in range(70, 200, 22)) + '</g>',
        page_sheet(66, 52, 124, 164),
        rect(84, 74, 60, 12, 6, "url(#red)"), lines(84, [100, 120, 140, 160, 180], [88, 76, 88, 56, 72], 7))),

    "software": ("a porcelain crate with a glossy crimson arrow coming down into it", lift(
        path("M 128 112 L 210 146 L 128 180 L 46 146 Z", "url(#silver)", "#000000", 1.5),
        path("M 46 146 L 128 180 L 128 228 L 46 194 Z", "url(#porcelain)", "#000000", 1.5),
        path("M 210 146 L 128 180 L 128 228 L 210 194 Z", "url(#steel)", "#000000", 1.5),
        path("M 110 30 L 146 30 L 146 96 L 172 96 L 128 150 L 84 96 L 110 96 Z", "url(#red)", "#5E0614", 2),
        path("M 112 32 L 144 32 L 144 60 L 112 60 Z", "#FFFFFF", extra=' fill-opacity="0.35"'))),

    # ───────────── our apps in Software (apps/*) ─────────────
    "app-planner": ("a board of a plan's columns rising to a crimson target line", lift(
        rect(36, 44, 184, 168, 14, "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        key(58, 140, 30, 54, 6, "url(#silver)"), key(102, 112, 30, 82, 6, "url(#silver)"), key(146, 86, 30, 108, 6, "url(#porcelain)"),
        path("M 50 74 L 206 74", "none", RED, 6, ' stroke-dasharray="14 9"'),
        lamp(190, 74, 8))),

    "app-archive": ("an open book with a crimson ribbon", lift(
        path("M 128 72 C 104 56 68 54 36 62 L 36 196 C 68 188 104 190 128 206 Z", "url(#paper)", "#000000", 1.5),
        path("M 128 72 C 152 56 188 54 220 62 L 220 196 C 188 188 152 190 128 206 Z", "url(#paper)", "#000000", 1.5),
        path("M 36 196 L 36 206 C 68 198 104 200 128 214 C 152 200 188 198 220 206 L 220 196 C 188 190 152 192 128 206 C 104 192 68 190 36 196 Z", "url(#leather)"),
        lines(54, [88, 108, 128, 148], [56, 50, 56, 40], 6), lines(146, [88, 108, 128, 148], [56, 50, 56, 40], 6),
        path("M 124 70 L 132 70 L 136 224 L 128 214 L 120 224 Z", "url(#red)"),
        path("M 128 72 L 128 206", "none", "#000000", 2, ' stroke-opacity="0.25"'))),

    "app-atlas": ("a folded map with a road and a river, and a crimson pin", lift(
        path("M 36 72 L 96 52 L 160 72 L 220 52 L 220 184 L 160 204 L 96 184 L 36 204 Z", "url(#paper)", "#000000", 1.5),
        path("M 96 52 L 160 72 L 160 204 L 96 184 Z", "#000000", extra=' fill-opacity="0.08"'),
        path("M 160 72 L 220 52 L 220 184 L 160 204 Z", "#000000", extra=' fill-opacity="0.15"'),
        path("M 40 150 C 80 130 110 170 150 140 S 200 110 216 120", "none", "#7FA6CC", 7),
        path("M 60 196 L 110 100 L 210 76", "none", "#B9B2A0", 6),
        path("M 128 160 C 128 160 98 128 98 104 A 30 30 0 0 1 158 104 C 158 128 128 160 128 160 Z", "url(#red)", "#5E0614", 2),
        circle(128, 104, 10, "url(#ball)"))),

    "app-news": ("a newspaper with a crimson masthead", lift(
        rect(48, 44, 160, 172, 6, "#D8D2BE"), rect(40, 36, 160, 172, 6, "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        rect(54, 50, 132, 24, 3, "url(#red)"), rect(54, 82, 132, 3, 0, "#3A3A42"),
        rect(54, 94, 62, 46, 3, "url(#steel)"), lines(124, [96, 110, 124, 138], [62, 54, 62, 48], 6),
        lines(54, [152, 166, 180, 194], [132, 120, 132, 96], 6))),

    "app-weather": ("a crimson sun behind a porcelain cloud", lift(
        circle(98, 98, 60, "url(#glow-red)"), circle(98, 98, 40, "url(#dome-red)", "#5E0614", 1.5),
        path("M 70 196 A 32 32 0 0 1 82 134 A 46 46 0 0 1 168 118 A 40 40 0 0 1 196 196 Z", "url(#porcelain)", "#000000", 1.5),
        path("M 84 136 A 46 46 0 0 1 166 120 A 40 40 0 0 1 200 160 L 60 160 A 32 32 0 0 1 84 136 Z", "url(#soft-sheen)"))),

    "app-theater": ("a lit marquee with black letters over crimson curtains, drawn back from the screen", lift(
        rect(48, 112, 160, 100, 4, "url(#glass)", "#000000", 1.5), rect(84, 122, 88, 74, 2, "url(#sky)"),
        path("M 48 112 L 118 112 C 112 156 88 180 74 212 L 48 212 Z", "url(#red)", "#5E0614", 1.5),
        path("M 208 112 L 138 112 C 144 156 168 180 182 212 L 208 212 Z", "url(#red)", "#5E0614", 1.5),
        path("M 70 114 C 70 150 62 180 58 210 M 94 114 C 92 146 78 176 66 210 M 186 114 C 186 150 194 180 198 210 M 162 114 C 164 146 178 176 190 210",
             "none", "#5E0614", 4, ' stroke-opacity="0.55"'),
        rect(30, 44, 196, 76, 10, "url(#bezel)", "#000000", 1.5), rect(38, 52, 180, 60, 4, "url(#porcelain)"),
        *[rect(x, 62, w, 24, 2, "#141416") for x, w in ((50, 18), (74, 18), (98, 8), (112, 18), (136, 18))],
        rect(50, 96, 96, 7, 2, "url(#red)"), rect(38, 89, 180, 2, 0, "#000000", extra=' fill-opacity="0.3"'))),

    "app-models": ("a processor on its pins, the core under its lid lit crimson", lift(
        *[rect(x, y, 14, 30, 4, "url(#brass)", "#000000", 1) for x in (81, 121, 161) for y in (38, 188)],
        *[rect(x, y, 30, 14, 4, "url(#brass)", "#000000", 1) for x in (38, 188) for y in (81, 121, 161)],
        key(56, 56, 144, 144, 20, "url(#steel)"),
        rect(80, 80, 96, 96, 14, "url(#glass)", "#000000", 1.5),
        key(98, 98, 60, 60, 10, "url(#red)"))),

    "app-assistant": ("a chrome microphone in a ring lit crimson, the taskbar's button while it listens", lift(
        circle(128, 128, 88, "url(#glass)", "#000000", 2), circle(128, 128, 80, "none", "url(#red)", 12),
        path("M 90 118 A 38 38 0 0 0 166 118", "none", "url(#silver)", 9),
        rect(123, 156, 10, 22, 0, "url(#steel)"), rect(102, 174, 52, 11, 5.5, "url(#steel)", "#000000", 1),
        rect(104, 66, 48, 80, 24, "url(#chrome-h)", "#000000", 1.5),
        *[rect(110, y, 36, 4, 2, "#000000", extra=' fill-opacity="0.4"') for y in (86, 98, 110)])),

    "app-resources": ("boxes on walnut shelves, one crimson", lift(
        rect(36, 104, 184, 12, 3, "url(#walnut)", "#2A160A", 1.5), rect(36, 196, 184, 12, 3, "url(#walnut)", "#2A160A", 1.5),
        key(56, 62, 40, 42, 6, "url(#steel)"), key(104, 52, 48, 52, 6, "url(#red)"),
        key(60, 152, 40, 44, 6, "url(#steel)"), key(108, 140, 50, 56, 6, "url(#porcelain)"), key(166, 160, 36, 36, 6, "url(#steel)"),
        *[rect(x, y, 12, 6, 2, "#000000", extra=' fill-opacity="0.35"') for x, y in ((70, 70), (122, 60), (74, 160), (127, 148), (178, 168))])),

    "app-council": ("a walnut table seen from above, seats round it and a crimson hand raised", lift(
        '<ellipse cx="128" cy="138" rx="66" ry="42" fill="url(#walnut)" stroke="#2A160A" stroke-width="2"/>',
        '<ellipse cx="128" cy="130" rx="56" ry="28" fill="#FFFFFF" fill-opacity="0.12"/>',
        *[circle(x, y, 13, "url(#ball)", "#000000", 1) for x, y in ((50, 138), (206, 138), (84, 196), (128, 204), (172, 196), (84, 82), (172, 82))],
        rect(120, 36, 16, 34, 8, "url(#red)", "#5E0614", 1.5), circle(128, 80, 15, "url(#dome-red)", "#4A0410", 1.5))),

    "app-quizzes": ("a stack of cream question cards, the top one's right answer ringed crimson", lift(
        rect(70, 46, 134, 150, 10, "#CFC5A8", "#000000", 1), rect(60, 54, 134, 150, 10, "#E0D7BD", "#000000", 1),
        rect(50, 62, 134, 150, 10, "url(#paper)", "#000000", 1.5),
        rect(66, 80, 102, 12, 6, "#3A3A42"), rect(66, 100, 66, 12, 6, "#3A3A42"),
        *[circle(78, y, 9, "none", "#6A6A74", 4) for y in (134, 190)],
        circle(78, 162, 11, "url(#dome-red)", "#5E0614", 1.5),
        *[rect(98, y, w, 9, 4.5, "#8A8A94") for y, w in ((130, 62), (186, 54))], rect(98, 157, 70, 10, 5, RED))),

    "app-lessons": ("an open cream book on a walnut lectern, a crimson ribbon down its fold", lift(
        path("M 44 176 L 212 176 L 224 206 L 32 206 Z", "url(#walnut)", "#2A160A", 1.5),
        path("M 128 74 C 104 56 68 54 42 62 L 42 176 C 70 168 104 170 128 186 Z", "url(#paper)", "#000000", 1.5),
        path("M 128 74 C 152 56 188 54 214 62 L 214 176 C 186 168 152 170 128 186 Z", "url(#paper)", "#000000", 1.5),
        *[rect(x, y, w, 8, 4, "#8A8A94") for x, y, w in ((60, 104, 48), (60, 124, 52), (60, 144, 40), (150, 124, 48), (150, 144, 40))],
        rect(60, 82, 40, 10, 5, "#3A3A42"), rect(150, 86, 46, 26, 5, "url(#sky)", "#5A5A63", 1),
        path("M 121 70 L 121 212 L 128 203 L 135 212 L 135 70 Z", "url(#red)", "#5E0614", 1))),
    "app-whiteboard": ("a white board on walnut legs, a crimson arrow drawn on it and a pen in its tray", lift(
        path("M 84 184 L 60 226 L 76 226 L 100 184 Z", "url(#walnut)", "#2A160A", 1.5),
        path("M 172 184 L 196 226 L 180 226 L 156 184 Z", "url(#walnut)", "#2A160A", 1.5),
        rect(34, 46, 188, 134, 10, "url(#walnut)", "#2A160A", 1.5),
        rect(44, 56, 168, 114, 5, "url(#paper)", "#000000", 1),
        path("M 62 142 C 84 90 104 90 116 118 S 150 142 184 88", "none", "#C8102E", 9),
        path("M 160 88 L 186 84 L 190 110", "none", "#C8102E", 9),
        rect(58, 72, 52, 8, 4, "#3A3A42"),
        rect(52, 178, 152, 11, 4, "#5A5A63", "#2A2A2E", 1), rect(120, 171, 58, 9, 4, "url(#red)", "#5E0614", 1))),
}

# Task Manager's Specifications: the parts of a computer. Storage is Disks' picture, and System the mark on its tile
PARTS = {
    "computer": ("a computer's silver case: its drive bays, a grille of slots and a crimson power lamp", lift(
        rect(82, 214, 22, 12, 4, "url(#steel)", "#000000", 1.5), rect(152, 214, 22, 12, 4, "url(#steel)", "#000000", 1.5),
        rect(70, 32, 116, 186, 14, "url(#silver)", "#000000", 2), rect(70, 32, 116, 186, 14, "url(#soft-sheen)"),
        rect(82, 46, 92, 24, 5, "url(#bezel)", "#000000", 1.5), rect(90, 56, 58, 5, 2.5, "#0C0C0E"), circle(162, 58, 4, "url(#chrome)"),
        rect(82, 76, 92, 24, 5, "url(#bezel)", "#000000", 1.5), rect(90, 86, 58, 5, 2.5, "#0C0C0E"), circle(162, 88, 4, "url(#chrome)"),
        lamp(128, 124, 11),
        *[rect(88, y, 80, 7, 3.5, "#2A2A2F") for y in (150, 163, 176, 189)])),

    "processor": ("a processor: a chrome lid on its board, gold contacts round it and a crimson corner mark", lift(
        *[rect(x, 38, 10, 180, 3, "url(#brass)", "#4A3208", 1) for x in range(67, 188, 22)],
        *[rect(38, y, 180, 10, 3, "url(#brass)", "#4A3208", 1) for y in range(67, 188, 22)],
        rect(52, 52, 152, 152, 12, "url(#felt)", "#000000", 2), rect(52, 52, 152, 152, 12, "url(#soft-sheen)"),
        rect(74, 74, 108, 108, 12, "url(#chrome)", "#000000", 1.5),
        rect(82, 82, 92, 92, 8, "url(#silver)", "#FFFFFF", 1.5, ' stroke-opacity="0.6"'),
        rect(82, 82, 92, 46, 8, "url(#soft-sheen)"),
        path("M 90 166 L 90 144 L 112 166 Z", "url(#red)", "#5E0614", 1))),

    "memory": ("two memory sticks: dark chips on a green board, gold contacts and a crimson heat spreader", lift(
        *[part for y, fill in ((52, "url(#felt)"), (134, "url(#felt)")) for part in (
            rect(28, y, 200, 62, 6, fill, "#000000", 2), rect(28, y, 200, 62, 6, "url(#soft-sheen)"),
            *[rect(x, y + 60, 9, 14, 2, "url(#brass)", "#4A3208", 1) for x in (*range(36, 116, 14), *range(136, 216, 14))])],
        *[rect(x, 64, 34, 38, 4, "url(#plastic)", "#000000", 1.5) for x in (39, 87, 135, 183)],
        rect(28, 134, 200, 44, 8, "url(#red)", "#4A0410", 1.5), rect(28, 134, 200, 44, 8, "url(#soft-sheen)"),
        *[rect(x, 142, 6, 28, 3, "#5E0614") for x in range(48, 208, 22)])),

    "graphics": ("a graphics card: two fans in a dark shroud, its steel bracket, gold edge and a crimson lamp", lift(
        rect(78, 178, 96, 18, 3, "url(#brass)", "#4A3208", 1.5),
        *[rect(x, 180, 2, 16, 0, "#4A3208") for x in range(90, 170, 12)],
        rect(30, 56, 14, 156, 4, "url(#steel)", "#000000", 1.5),
        rect(40, 70, 192, 110, 14, "url(#plastic)", "#000000", 2), rect(40, 70, 192, 110, 14, "url(#soft-sheen)"),
        *[part for cx in (90, 178) for part in (
            circle(cx, 124, 41, "url(#chrome)", "#000000", 1.5), circle(cx, 124, 35, "url(#glass)"),
            *[f'<path d="M {cx} 124 Q {cx + 4} 100 {cx + 22} 100 Q {cx + 20} 116 {cx} 124 Z" fill="url(#steel)" '
              f'transform="rotate({a} {cx} 124)"/>' for a in range(0, 360, 60)],
            circle(cx, 124, 10, "url(#silver)", "#000000", 1))],
        lamp(134, 166, 5))),
}


def main():
    os.makedirs(os.path.join(SRC, "parts"), exist_ok=True)
    for name, (what, body) in PARTS.items():
        with open(os.path.join(SRC, "parts", name + ".svg"), "w") as f:
            f.write(page(body, what, who=f"Specifications' {name}", src="branding/app-icons.py"))
    for name, (what, body) in APPS.items():
        out = os.path.join(SRC, name + ".svg") if name.startswith("app-") else os.path.join(SRC, "apps", name + ".svg")
        with open(out, "w") as f:
            f.write(page(body, what, who=f"The app icon {name.removeprefix('app-')}", src="branding/app-icons.py"))
    print(f"branding/src: {len(APPS)} app icons, {len(PARTS)} computer parts")

if __name__ == "__main__":
    main()
