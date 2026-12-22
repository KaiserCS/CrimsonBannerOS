# SPDX-License-Identifier: GPL-3.0-or-later
"""Folders, the Trash and files for the icon theme (DESIGN.md, "Icons"): what sits on the desktop beside the apps'
keys. branding/icon-theme.py writes them into icons/CrimsonBanner.

These are objects, not programs, so they stand on their own rather than on a key. All are made of the same smoked
and clear glass, lit from above: a folder is a graphite back with papers in it behind a pane of clear glass, a
document is a sheet of paper under a glossy cover, a picture, a song, a film or a program is a sheet of smoked glass,
and the Trash is a glass bin. Each has one crimson signal, as the apps have.
"""
from deck_art import DEFS, RED, _lin, circle, lift, lines, path, rect

FILE_DEFS = "".join([
    _lin("pane", [(0, "#FFFFFF", 0.50), (0.12, "#EDEEF4", 0.30), (0.5, "#C2C4D0", 0.16), (1, "#8C8E9C", 0.30)]),
    _lin("pane-gloss", [(0, "#FFFFFF", 0.55), (1, "#FFFFFF", 0.10)]),
    _lin("pane-edge", [(0, "#FFFFFF", 0.95), (0.25, "#FFFFFF", 0.45), (1, "#FFFFFF", 0.22)]),
    _lin("back", [(0, "#6A6A75"), (0.4, "#3C3C44"), (1, "#1A1A1E")]),
    _lin("smoke", [(0, "#5C5C68"), (0.5, "#2C2C33"), (1, "#131316")]),
    _lin("cover", [(0, "#FFFFFF", 0.75), (1, "#FFFFFF", 0.12)]),
    _lin("smoke-gloss", [(0, "#FFFFFF", 0.34), (1, "#FFFFFF", 0.05)]),
    _lin("bin", [(0, "#FFFFFF", 0.52), (0.2, "#C9CBD6", 0.30), (0.5, "#9FA1B0", 0.22), (0.8, "#C9CBD6", 0.32),
                 (1, "#FFFFFF", 0.46)], 'x1="0" y1="0" x2="1" y2="0"'),
])


def stand(body, what):
    """A whole icon with no key under it: the object alone."""
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!-- SPDX-License-Identifier: GPL-3.0-or-later  Crimson Banner icon theme: {what}. branding/file_art.py -->
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 256 256" width="256" height="256">
  <defs>{DEFS}{FILE_DEFS}</defs>
  {body.strip()}
</svg>
"""


# ───────────── folders ─────────────

def folder(mark=""):
    """A graphite folder with papers in it, its front a pane of clear glass with <mark> set into it."""
    back = "M 16 58 Q 16 40 34 40 L 92 40 Q 102 40 108 48 L 116 58 L 222 58 Q 240 58 240 76 L 240 200 Q 240 218 222 218 L 34 218 Q 16 218 16 200 Z"
    front = "M 12 114 Q 12 98 28 98 L 228 98 Q 244 98 244 114 L 240 204 Q 239 222 222 222 L 34 222 Q 17 222 16 204 Z"
    return lift(
        path(back, "url(#back)", "#000000", 2, ' stroke-opacity="0.7"'),
        path("M 20 60 Q 20 44 36 44 L 91 44 Q 99 44 104 51 L 112 62 L 221 62 Q 236 62 236 76", "none", "#FFFFFF", 2.5, ' stroke-opacity="0.45"'),
        rect(34, 50, 48, 9, 4.5, "url(#red)"),
        rect(38, 70, 180, 120, 5, "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.35"'),
        rect(30, 80, 196, 120, 5, "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.35"'),
        path(front, "#2A2A33", extra=' fill-opacity="0.50"'),
        path(front, "url(#pane)", "#000000", 2, ' stroke-opacity="0.6"'),
        mark,
        path("M 16 114 Q 16 102 28 102 L 228 102 Q 240 102 240 114 L 239 142 Q 128 172 17 142 Z", "url(#pane-gloss)"),
        path("M 15.5 114 Q 15.5 101.5 28 101.5 L 228 101.5 Q 240.5 101.5 240.5 114 L 236.5 203 Q 235.5 218.5 222 218.5 L 34 218.5 Q 20.5 218.5 19.5 203 Z",
             "none", "url(#pane-edge)", 3))


def etched(*parts):
    """A mark cut into the pane: dark, with a lit lip below."""
    d = "".join(parts)
    return (f'<g transform="translate(0 3)" stroke="#FFFFFF" fill="#FFFFFF" opacity="0.55">{d}</g>'
            f'<g stroke="#17171B" fill="#17171B">{d}</g>')


def cut(d, fill=False, w=11):
    return (f'<path d="{d}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"'
            + ("" if fill else ' fill="none"') + "/>")


FOLDERS = {
    "folder": ("a folder of papers behind a pane of glass, its label crimson", folder()),
    "folder-home": ("a glass-fronted folder marked with a house", folder(etched(
        cut("M 92 164 L 128 134 L 164 164"), cut("M 102 164 L 102 198 L 154 198 L 154 164")))),
    "folder-documents": ("a glass-fronted folder marked with a page", folder(etched(
        cut("M 106 132 L 138 132 L 152 146 L 152 200 L 106 200 Z", w=10), cut("M 120 166 L 138 166 M 120 182 L 138 182", w=8)))),
    "folder-download": ("a glass-fronted folder marked with an arrow into a tray", folder(etched(
        cut("M 128 130 L 128 176 M 108 158 L 128 178 L 148 158"), cut("M 96 200 L 160 200")))),
    "folder-pictures": ("a glass-fronted folder marked with a landscape", folder(etched(
        cut("M 92 134 L 164 134 L 164 200 L 92 200 Z", w=10), cut("M 98 194 L 120 168 L 134 182 L 144 172 L 158 192", w=9),
        '<circle cx="144" cy="153" r="6" stroke="none"/>'))),
    "folder-music": ("a glass-fronted folder marked with a note", folder(etched(
        cut("M 116 188 L 116 140 L 154 132 L 154 180", w=10),
        '<circle cx="106" cy="190" r="12" stroke="none"/><circle cx="144" cy="182" r="12" stroke="none"/>'))),
    "folder-videos": ("a glass-fronted folder marked with a play sign", folder(etched(
        cut("M 112 140 L 152 166 L 112 192 Z", True, 9)))),
}


# ───────────── the Trash ─────────────

def trash(full=False):
    """A glass bin with a chrome rim and a crimson band; papers stand in it when it's full."""
    body = "M 44 74 L 212 74 L 196 214 Q 194 230 178 230 L 78 230 Q 62 230 60 214 Z"
    papers = "".join([
        path("M 62 86 L 78 34 L 124 46 L 118 96 Z", "url(#paper)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        path("M 146 92 L 142 40 L 186 30 L 200 88 Z", "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        path("M 92 92 L 104 26 L 128 20 L 156 36 L 164 92 Z", "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        path("M 104 26 L 122 58 L 156 36 M 122 58 L 116 90", "none", "#9A9AA6", 3),
        path("M 58 80 L 198 80 L 188 200 Q 160 214 128 206 T 70 202 Z", "url(#paper-w)", "#000000", 1.5, ' stroke-opacity="0.4"'),
        path("M 62 112 L 104 90 L 128 134 L 176 98 L 192 128 M 74 172 L 128 134 L 184 176", "none", "#A6A6B2", 4),
    ]) if full else ""
    return lift(
        path("M 44 74 Q 128 48 212 74 L 206 86 L 50 86 Z", "#0E0E11", "#000000", 2, ' fill-opacity="0.8"'),
        path(body, "#1B1B20", extra=' fill-opacity="0.62"'),
        papers,
        path(body, "url(#bin)", "#000000", 2, ' stroke-opacity="0.7"'),
        *[path(f"M {a} 124 L {b} 218", "none", "#FFFFFF", 5, ' stroke-opacity="0.32"') for a, b in ((92, 98), (128, 128), (164, 158))],
        path("M 49.5 100 L 206.5 100 L 204.5 118 L 51.5 118 Z", "url(#red)", "#5E0614", 1.5),
        path("M 52 82 L 92 82 L 96 224 L 80 224 Q 68 224 66 212 Z", "url(#cover)", extra=' opacity="0.55"'),
        rect(36, 66, 184, 20, 10, "url(#chrome)", "#000000", 2))


PLACES = {
    **FOLDERS,
    "trash": ("an empty glass bin with a chrome rim and a crimson band", trash()),
    "trash-full": ("a glass bin full of paper, with a chrome rim and a crimson band", trash(True)),
}


# ───────────── files ─────────────

_SHEET = "M 40 30 Q 40 14 56 14 L 158 14 L 216 72 L 216 226 Q 216 242 200 242 L 56 242 Q 40 242 40 226 Z"
_COVER = "M 44 32 Q 44 18 58 18 L 156 18 L 212 74 L 212 104 Q 122 112 44 158 Z"
_INNER = "M 43.5 30 Q 43.5 17.5 56 17.5 L 156.5 17.5 L 212.5 73.5 L 212.5 226 Q 212.5 238.5 200 238.5 L 56 238.5 Q 43.5 238.5 43.5 226 Z"
_FOLD = "M 158 14 L 158 58 Q 158 72 172 72 L 216 72 Z"


def paper(*parts):
    """A document: paper under a glossy cover, its corner turned."""
    return lift(path(_SHEET, "url(#paper-w)", "#000000", 2, ' stroke-opacity="0.6"'), *parts,
                path(_COVER, "url(#cover)", extra=' opacity="0.6"'),
                path(_INNER, "none", "#FFFFFF", 3, ' stroke-opacity="0.9"'),
                path(_FOLD, "url(#silver)", "#000000", 1.5, ' stroke-opacity="0.5"'))


def smoked(*parts):
    """A picture, sound, film or program: a sheet of smoked glass, its corner turned."""
    return lift(path(_SHEET, "url(#smoke)", "#000000", 2, ' stroke-opacity="0.8"'), *parts,
                path(_COVER, "url(#smoke-gloss)"),
                path(_INNER, "none", "url(#pane-edge)", 3),
                path(_FOLD, "url(#steel)", "#000000", 1.5, ' stroke-opacity="0.6"'))


GREY = "#8E8E98"

KINDS = {
    "text": ("a page of text under a glossy cover, its heading crimson", paper(
        rect(64, 92, 76, 14, 7, RED), lines(64, [122, 146, 170, 194], [128, 112, 128, 72], 10, GREY))),
    "document": ("a laid-out page under a glossy cover, its heading crimson", paper(
        rect(64, 88, 100, 16, 8, RED), rect(64, 120, 54, 48, 5, "url(#steel)", "#000000", 1, ' stroke-opacity="0.4"'),
        lines(130, [122, 140, 158], [62, 62, 48], 10, GREY), lines(64, [184, 204], [128, 88], 10, GREY))),
    "spreadsheet": ("a ruled sheet with a chart under a glossy cover, its tallest bar crimson", paper(
        *[rect(62, y, 132, 4, 2, "#C4C4CC") for y in (108, 138, 168)],
        rect(68, 154, 24, 50, 4, "url(#steel)", "#000000", 1), rect(100, 130, 24, 74, 4, "url(#plastic)", "#000000", 1),
        rect(132, 98, 24, 106, 4, "url(#red)", "#5E0614", 1), rect(164, 140, 24, 64, 4, "url(#steel)", "#000000", 1),
        rect(60, 204, 136, 7, 3.5, "#4A4A52"))),
    "presentation": ("a slide on a page under a glossy cover, a slice of its chart crimson", paper(
        rect(58, 96, 140, 100, 8, "url(#bezel)", "#000000", 1.5), circle(100, 146, 32, "url(#porcelain)"),
        path("M 100 146 L 100 114 A 32 32 0 0 1 127.7 162 Z", "url(#red)"),
        lines(146, [126, 146, 164], [38, 38, 26], 9, "#C4C4CC"), rect(98, 208, 60, 9, 4.5, GREY))),
    "pdf": ("a finished page under a glossy cover, tied with a crimson ribbon and seal", paper(
        lines(64, [92, 114, 136], [84, 124, 100], 10, GREY),
        path("M 136 184 L 128 230 L 149 217 L 170 230 L 162 184 Z", "url(#leather)", "#5E0614", 1.5),
        circle(149, 178, 27, "url(#dome-red)", "#4A0410", 1.5), circle(149, 178, 16, "none", "#FFFFFF", 3, ' stroke-opacity="0.55"'))),
    "web": ("a page holding a globe under a glossy cover, its equator crimson", paper(
        circle(128, 154, 52, "url(#ball)", "#4A4A52", 6),
        path("M 128 102 L 128 206 M 128 102 C 92 128 92 180 128 206 C 164 180 164 128 128 102", "none", "#4A4A52", 6),
        path("M 78 154 L 178 154", "none", RED, 10))),
    "picture": ("a landscape on smoked glass under a crimson sun", smoked(
        rect(58, 88, 140, 116, 8, "url(#sky)", "#000000", 1.5), circle(164, 118, 15, "url(#dome-red)"),
        path("M 60 196 L 60 178 L 100 132 L 134 172 L 152 154 L 196 192 L 196 196 Q 196 202 190 202 L 66 202 Q 60 202 60 196 Z", "url(#bezel)"))),
    "audio": ("two chrome notes on smoked glass, their beam crimson", smoked(
        rect(103, 108, 11, 84, 3, "url(#silver)", "#000000", 1), rect(167, 94, 11, 84, 3, "url(#silver)", "#000000", 1),
        circle(94, 194, 21, "url(#ball)", "#000000", 1.5), circle(158, 180, 21, "url(#ball)", "#000000", 1.5),
        path("M 103 106 L 178 90 L 178 116 L 103 132 Z", "url(#red)", "#5E0614", 1.5))),
    "video": ("a strip of film on smoked glass with a crimson play key", smoked(
        *[rect(56, y, 14, 16, 3, "#D6D6DE") for y in (92, 122, 152, 182, 212)],
        *[rect(186, y, 14, 16, 3, "#D6D6DE") for y in (92, 122, 152, 182, 212)],
        circle(128, 160, 42, "url(#dome-red)", "#4A0410", 2), path("M 115 138 L 152 160 L 115 182 Z", "#FFFFFF"))),
    "archive": ("a sheet of paper in a strap with a crimson zip and a chrome pull", paper(
        rect(114, 16, 28, 150, 3, "url(#red)", "#5E0614", 1.5),
        *[rect(114 if i % 2 else 128, 24 + i * 12, 14, 6, 1, "#F4F4F7") for i in range(11)],
        rect(110, 160, 36, 52, 10, "url(#chrome)", "#000000", 1.5), rect(121, 182, 14, 20, 5, "#2A2A2F"))),
    "script": ("a crimson prompt and lines of code on smoked glass", smoked(
        path("M 66 98 L 92 120 L 66 142", "none", RED, 13), rect(106, 136, 50, 12, 6, "#E6E6EC"),
        lines(64, [168, 190, 212], [96, 124, 60], 10, "#A4A4AE"))),
    "program": ("a chrome gear on smoked glass, its hub crimson", smoked(
        *[f'<rect x="116" y="96" width="24" height="120" rx="6" fill="url(#silver)" transform="rotate({a} 128 156)"/>' for a in (0, 45, 90, 135)],
        circle(128, 156, 42, "url(#chrome)", "#000000", 1.5), circle(128, 156, 18, "url(#dome-red)", "#4A0410", 1.5))),
    "font": ("a large letter on a page under a glossy cover, its foot rule crimson", paper(
        path("M 74 188 L 114 90 L 142 90 L 182 188 L 158 188 L 149 164 L 107 164 L 98 188 Z M 114 144 L 142 144 L 128 107 Z",
             "url(#plastic)", extra=' fill-rule="evenodd"'), rect(68, 206, 120, 11, 5.5, RED))),
    "blank": ("a plain sheet of smoked glass with a crimson lamp", smoked(
        circle(128, 160, 34, "url(#glow-red)"), circle(128, 160, 14, "url(#dome-red)", "#4A0410", 1.5))),
}

# ───────────── icon names (freedesktop's) → picture ─────────────
# GTK asks for a file's own kind first (audio-flac), then its general one (audio-x-generic), and looks for all of them
# here before any other theme, so the general names cover every file.
PLACE_NAMES = {
    "folder": "folder folder-open folder-drag-accept folder-visiting inode-directory folder-publicshare folder-templates "
              "folder-remote folder-new folder-saved-search",
    "folder-home": "user-home",
    "folder-documents": "folder-documents",
    "folder-download": "folder-download",
    "folder-pictures": "folder-pictures",
    "folder-music": "folder-music",
    "folder-videos": "folder-videos",
    "trash": "user-trash",
    "trash-full": "user-trash-full",
}
KIND_NAMES = {
    "text": "text-x-generic text-x-generic-template text-plain x-content-text",
    "document": "x-office-document x-office-document-template",
    "spreadsheet": "x-office-spreadsheet x-office-spreadsheet-template",
    "presentation": "x-office-presentation x-office-presentation-template",
    "pdf": "application-pdf",
    "web": "text-html",
    "picture": "image-x-generic x-office-drawing x-office-drawing-template",
    "audio": "audio-x-generic",
    "video": "video-x-generic",
    "archive": "package-x-generic",
    "script": "text-x-script",
    "program": "application-x-executable application-x-sharedlib",
    "font": "font-x-generic",
    "blank": "application-x-generic application-octet-stream unknown",
}
