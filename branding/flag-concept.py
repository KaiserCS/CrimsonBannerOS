#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The flag of the Union of American Socialist Republics, after the owner's own design, and for
a flag of the party to go with it. Adopted by vote, 1 Jan 2027 (README.md).

The gear stands for labour and the large star for socialism. The gold star in its ring is a nod to American
military history: the star in a circle that American vehicles carried in the Second World War, usually in white. The
party's flag has its hammer, sickle and sword (party-tools.py) in the ring instead. The Army's and the Navy's have
the ringed star on crossed swords and on an anchor, each on a field of its own.

    python3 branding/flag-concept.py

Writes these to branding/src and, with rsvg-convert (librsvg), a PNG of each to branding/:
    flag-concept.svg                              the national flag
    flag-concept-party-gold.svg                   the party's
    flag-concept-army.svg, flag-concept-navy.svg  the services'
"""
import importlib
import math
import os
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
# the red of the owner's own flag, #800000, a little lighter so it shows on the black; not the brand's #C8102E
RED, BLACK, WHITE, GOLD = "#940000", "#0C0C0E", "#FFFFFF", "#F6C445"
# the fields of the services' flags: olive drab, as the Army's vehicles were, and navy blue, both subdued to sit
# beside the black of the others
OLIVE, NAVY = "#24281A", "#0E1A2C"
W, H = 1920, 1200
CX, CY = W / 2, H / 2
TEETH = 14                          # as in the original
RED_BAND, WHITE_BAND = 135, 66      # the stripes at the top and the foot


def at(r, deg):
    a = math.radians(deg)
    return CX + r * math.sin(a), CY - r * math.cos(a)


def poly(pts):
    return "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in pts) + "Z"


def star(r):
    """A regular five-pointed star, its edges in line from point to point."""
    inner = r * math.sin(math.radians(18)) / math.sin(math.radians(54))
    return poly([at(inner if i % 2 else r, 36 * i) for i in range(10)])


def gear(root, tip, hole):
    """A gear of TEETH teeth with a round hole."""
    step, pts = 360 / TEETH, []
    for i in range(TEETH):
        m = i * step
        pts += [at(root, m - 6.9), at(tip, m - 4.8), at(tip, m + 4.8), at(root, m + 6.9)]
        pts += [at(root, m + 6.9 + (step - 13.8) * k / 4) for k in (1, 2, 3)]
    ring = (f"M{CX - hole:g} {CY:g}a{hole} {hole} 0 1 0 {2 * hole} 0a{hole} {hole} 0 1 0 {-2 * hole} 0Z")
    return f'<path fill-rule="evenodd" d="{poly(pts)}{ring}" fill="{RED}"/>'


def draw(name, title, emblem, defs="", field=BLACK, script="flag-concept.py"):
    """The stripes with an emblem in the middle, as an SVG and a PNG."""
    dark = RED_BAND + WHITE_BAND
    svg = f"""<?xml version="1.0" encoding="UTF-8"?>
<!-- SPDX-License-Identifier: GPL-3.0-or-later  branding/{script} -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">
  <title>{title}</title>{defs and f"""
  <defs>{defs}</defs>"""}
  <rect width="{W}" height="{H}" fill="{RED}"/>
  <rect y="{RED_BAND}" width="{W}" height="{H - 2 * RED_BAND}" fill="{WHITE}"/>
  <rect y="{dark}" width="{W}" height="{H - 2 * dark}" fill="{field}"/>
  {emblem}
</svg>
"""
    src = os.path.join(HERE, "src", f"{name}.svg")
    with open(src, "w", encoding="utf-8") as f:
        f.write(svg)
    subprocess.run(["rsvg-convert", "-w", str(W), src, "-o", os.path.join(HERE, f"{name}.png")], check=True)


def edged(root, tip, hole):
    """The gear edged in gold round its teeth, and not round its hole."""
    wheel = gear(root, tip, hole)
    teeth = wheel.split(' d="')[1].split("Z")[0] + "Z"
    return wheel + f'<path d="{teeth}" fill="none" stroke="{GOLD}" stroke-width="7" stroke-linejoin="round"/>'


def main():
    centres = importlib.import_module("gear-centres")
    draw("flag-concept", "A flag with a gear, a red star on gold rays and a gold star in a ring", centres.stars())
    defs, emblem = centres.party()
    draw("flag-concept-party-gold", "A flag with a gear, and a hammer, a sickle and a sword in a ring", emblem, defs)
    draw("flag-concept-army", "An olive flag with a gear, and a star in a ring on crossed swords",
         centres.service(OLIVE, centres.swords()), field=OLIVE)
    draw("flag-concept-navy", "A navy blue flag with a gear, and a star in a ring on an anchor in the sea",
         centres.service(NAVY, centres.anchor()), field=NAVY)


if __name__ == "__main__":
    main()
