#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Rebuild AeroGlass with Python and Pillow. Coordinates use a 24 px grid."""
from pathlib import Path
from struct import pack
from math import sin, cos, tau
from PIL import Image, ImageDraw, ImageChops, ImageFilter

ROOT = Path(__file__).resolve().parents[1] / "icons" / "AeroGlass" / "cursors"
ROOT.mkdir(parents=True, exist_ok=True)
SIZES = (24, 32, 40, 48, 64, 96)
INK, RIM, RED = "#202329", "#fffdfa", "#ed2044"
S = 16
TYPE = 0xfffd0002


def words(*values):
    return pack("<" + "I" * len(values), *values)


def gradient(stops):
    strip = Image.new("RGB", (1, 24*S))
    for (y0, a), (y1, b) in zip(stops, stops[1:]):
        for y in range(round(y0*S), round(y1*S)):
            t = (y/S-y0)/(y1-y0)
            strip.putpixel((0, y), tuple(round(i+(j-i)*t) for i, j in zip(a, b)))
    return strip.resize((24*S, 24*S))


def shadow(image):
    result = canvas()
    alpha = image.getchannel("A").filter(ImageFilter.GaussianBlur(S*.55))
    result.paste((4, 6, 11, 135), (0, S//2, 24*S, 24*S+S//2), alpha)
    result.alpha_composite(image)
    return result


def frost(image):
    """Translucent bevel with the desktop glass's angled reflection."""
    mask = image.getchannel("A")
    pane = gradient([(0, (51, 52, 57)), (10, (21, 22, 26)),
                     (15, (6, 7, 9)), (24, (38, 39, 43))])
    pane.putalpha(mask.point(lambda a: a*0.86))
    shine = canvas()
    d = ImageDraw.Draw(shine)
    d.polygon([(0, 0), (21*S, 0), (0, 17*S)], (255, 255, 255, 57))
    d.polygon([(18*S, 0), (21*S, 0), (9*S, 24*S), (6*S, 24*S)], (255, 255, 255, 33))
    shine.putalpha(ImageChops.multiply(shine.getchannel("A"), mask))
    pane.alpha_composite(shine)
    # Keep a dark keyline on white surfaces and a fine halo on dark ones.
    for width, colour in [(19, "#8c8d92"), (14, "#f6f6f7"), (4, "#090a0c")]:
        edge = ImageChops.subtract(mask, mask.filter(ImageFilter.MinFilter(2*width+1)))
        pane.paste(colour, (0, 0, 24*S, 24*S), edge)
    return shadow(pane)


def bubble(image, centre, radius, warning=False):
    x, y = centre
    d = ImageDraw.Draw(image)
    def bounds(r):
        return tuple(round(v*S) for v in (x-r, y-r, x+r, y+r))

    for scale, colour in [(1, "#fff5f6"), (.94, "#380918"), (.83, "#ff8ca2")]:
        d.ellipse(bounds(radius*scale), colour)
    r = radius*.79
    face = bounds(r)
    colours = ([(255, 121, 126), (156, 2, 24), (255, 63, 81)] if warning else
               [(255, 64, 94), (143, 0, 28), (255, 44, 78)])
    strip = gradient([(0, colours[0]), (14, colours[1]), (24, colours[2])])
    mask = Image.new("L", image.size)
    ImageDraw.Draw(mask).ellipse(face, 255)
    image.paste(strip.resize((face[2]-face[0], face[3]-face[1])), face, mask.crop(face))
    gloss = canvas()
    g = ImageDraw.Draw(gloss)
    g.chord(face, 185, 332, (255, 255, 255, 87))
    g.arc(bounds(.9*r), 221, 278, (255, 255, 255, 205), max(1, round(.08*r*S)))
    image.alpha_composite(gloss)


def halo(frame):
    """A transparent-centred glass torus with a travelling caustic."""
    image = canvas()
    d = ImageDraw.Draw(image)
    for radius, width, colour in [(11.5, 5.5, "#fff4f5"), (11.1, 4.7, "#56041a"),
                                   (10.5, 3.5, "#c8102e")]:
        box = tuple(round(v*S) for v in [12-radius]*2 + [12+radius]*2)
        d.ellipse(box, outline=colour, width=round(width*S))
    for angle in range(360):
        phase = (angle/360 - frame/16) % 1
        value = (1+cos(tau*phase))/2
        rgb = (round(147+108*value), round(5+22*value+191*value**9), round(27+38*value+166*value**9))
        d.arc(box, angle, angle+2, rgb, 3*S)
    d.arc(box, 197, 315, "#fff0f2", round(.55*S))
    d.arc((4*S, 4*S, 20*S, 20*S), 17, 130, "#ffd6de", round(.6*S))
    a = frame*tau/16
    pos = (12+8.85*cos(a), 12+8.85*sin(a))
    stroke(image, [pos], 2.4, "#ffffff")
    return shadow(image)


def save(image, names, hot=(12, 12)):
    frames = image if isinstance(image, list) else [image]
    count = len(frames)*len(SIZES)
    # Xcursor image chunks contain little-endian premultiplied ARGB pixels.
    toc = words(0x72756358, 16, 0x10000, count)
    chunks = bytearray()
    for n in SIZES:
        for image in frames:
            toc += words(TYPE, n, 16 + 12 * count + len(chunks))
            x, y = (round(v * n / 24) for v in hot)
            chunks += words(36, TYPE, n, 1, n, n, x, y, 80 if len(frames) > 1 else 0)
            tile = image.resize((n, n), Image.Resampling.LANCZOS).convert("RGBa")
            r, g, b, a = tile.split()
            chunks += Image.merge("RGBA", (b, g, r, a)).tobytes()
    name, *aliases = names.split()
    if (ROOT / name).is_symlink():
        (ROOT / name).unlink()
    (ROOT / name).write_bytes(toc + chunks)
    for alias in aliases:
        link = ROOT / alias
        if link.is_symlink():
            link.unlink()
        link.symlink_to(name)


def canvas():
    return Image.new("RGBA", (24*S, 24*S))


def stroke(image, points, width, colour):
    d = ImageDraw.Draw(image)
    xy = [(x*S, y*S) for x, y in points]
    d.line(xy, colour, round(width*S), joint="curve")
    radius = width*S/2
    for x, y in (xy[0], xy[-1]):
        d.ellipse((x-radius, y-radius, x+radius, y+radius), colour)


def shape(points):
    image = canvas()
    stroke(image, points + points[:1], 2.6, INK)
    stroke(image, points + points[:1], 2, RIM)
    ImageDraw.Draw(image).polygon([(x*S, y*S) for x, y in points], INK)
    return image


def glove(image, seams, cuff):
    image = frost(image)
    for path in seams:
        stroke(image, path, .65, "#c3c4c8")
    stroke(image, cuff, 1.3, "#92001a")
    stroke(image, cuff, .6, "#ff637b")
    return image


def spindle(image, radius=2.65):
    image = frost(image)
    bubble(image, (12, 12), radius)
    return image


arrow = frost(shape([(3, 2), (18.5, 14), (12, 14), (15.6, 21),
                     (11.5, 22.5), (8, 15.3), (3, 20.4)]))
save(arrow, "default left_ptr arrow top_left_arrow", (3, 2))
hand = shape([(8, 13), (8, 3), (9, 2), (10, 2), (11, 3), (11, 9),
              (14, 9), (14, 10), (17, 10), (17, 11), (20, 12), (20, 17),
              (17, 22), (9, 22), (3, 14), (4, 12), (5, 12)])
hand = glove(hand, [[(11, 9), (11, 13)], [(14, 10), (14, 13)], [(17, 11), (17, 14)],
                    [(7, 13), (10, 16)]], [(10, 20), (16, 20)])
save(hand, "pointer hand1 hand2 pointing_hand", (9, 2))
grip = shape([(6, 13), (5, 6), (8, 5), (9, 10), (9, 3), (12, 3), (13, 10),
              (14, 4), (17, 5), (16, 11), (19, 7), (21, 9), (19, 18),
              (16, 22), (9, 22), (2, 13), (3, 11)])
grip = glove(grip, [[(9, 10), (9.6, 13)], [(13, 10), (13, 13)], [(16, 11), (15.5, 14)],
                    [(6, 13), (9, 16)]], [(10, 20), (15, 20)])
save(grip, "grab openhand")
fist = shape([(5, 11), (5, 8), (9, 7), (10, 6), (16, 7), (20, 9),
              (20, 16), (16, 20), (9, 20), (3, 14), (3, 11)])
fist = glove(fist, [[(8.5, 7.5), (8.5, 11)], [(12.5, 7), (12.5, 12)], [(16, 8), (16, 12)],
                    [(5, 11), (10, 11), (12, 13), (9, 15)]], [(10, 18), (15, 18)])
save(fist, "grabbing closedhand dnd-move")


def lines(paths):
    image = canvas()
    for width, colour in [(4.4, INK), (4, RIM), (2, INK)]:
        for path in paths:
            stroke(image, path, width, colour)
    for path in paths:
        stroke(image, [(x-.35, y-.35) for x, y in path], .34, RIM)
    return image


vertical = [(12, 3), (12, 21)]
horizontal = [(3, 12), (21, 12)]
text = lines([vertical, [(8, 3), (16, 3)], [(8, 21), (16, 21)]])
save(spindle(text), "text xterm ibeam")
save(spindle(text.rotate(90)), "vertical-text")
sight = lines([horizontal, vertical])
sight = frost(sight)
bubble(sight, (12, 12), 6)
for angle in range(4):
    x, y = cos(angle*tau/4), sin(angle*tau/4)
    stroke(sight, [(12+2*x, 12+2*y), (12+4*x, 12+4*y)], .7, RIM)
stroke(sight, [(12, 12)], 2.1, RIM)
save(sight, "crosshair cross tcross cell")
axes = [horizontal, [(7, 8), (3, 12), (7, 16)], [(17, 8), (21, 12), (17, 16)]]
resize = lines(axes)
save(spindle(resize), "ew-resize e-resize w-resize col-resize left_side right_side sb_h_double_arrow size_hor h_double_arrow")
save(spindle(resize.rotate(90)), "ns-resize n-resize s-resize row-resize top_side bottom_side sb_v_double_arrow size_ver v_double_arrow")
save(spindle(resize.rotate(45)), "nesw-resize ne-resize sw-resize top_right_corner bottom_left_corner size_bdiag")
save(spindle(resize.rotate(-45)), "nwse-resize nw-resize se-resize top_left_corner bottom_right_corner size_fdiag")
short = [horizontal, [(6, 10), (3, 12), (6, 14)], [(18, 10), (21, 12), (18, 14)]]
save(spindle(lines(short + [[(y, x) for x, y in path] for path in short])), "move all-scroll fleur size_all")

dials = [halo(i) for i in range(16)]
save(dials, "wait watch busy")
progress = []
for dial in dials:
    frame = arrow.copy()
    frame.alpha_composite(dial.resize((14*S, 14*S), Image.Resampling.LANCZOS), (10*S, 0))
    progress.append(frame)
save(progress, "progress left_ptr_watch half-busy", (3, 2))

for kind in ("zoom-in", "zoom-out"):
    lens = canvas()
    for width, colour in [(5.3, INK), (4.7, RIM), (3.3, INK)]:
        stroke(lens, [(15, 15), (21, 21)], width, colour)
    stroke(lens, [(16, 15), (21, 20)], .6, "#a4afbe")
    stroke(lens, [(17, 19), (19, 17)], .8, RED)
    bubble(lens, (9, 9), 8.8)
    stroke(lens, [(6, 9), (12, 9)], 1.8, RIM)
    if kind == "zoom-in":
        stroke(lens, [(9, 6), (9, 12)], 1.8, RIM)
    save(shadow(lens), kind, (9, 9))

stop = canvas()
bubble(stop, (12, 12), 11.4, warning=True)
stroke(stop, [(6, 6), (18, 18)], 4.7, RIM)
save(shadow(stop), "not-allowed no-drop forbidden crossed_circle dnd-none")

for names, paths in [
    ("context-menu", [[(15, y), (19, y)] for y in (5, 7, 9)]),
    ("copy dnd-copy", [[(14, 7), (20, 7)], [(17, 4), (17, 10)]]),
    ("alias dnd-link", [[(14, 10), (20, 4)], [(15, 4), (20, 4), (20, 9)]]),
    ("help question_arrow whats_this", [[(15, 5), (16, 4), (19, 4), (20, 5), (20, 6), (17, 8)], [(17, 10)]])
]:
    badge = arrow.copy()
    bubble(badge, (17, 7), 6.9)
    for path in paths:
        stroke(badge, [(x, y+.32) for x, y in path], 1.65, "#630315")
        stroke(badge, path, 1.4, RIM)
    save(badge, names, (3, 2))
