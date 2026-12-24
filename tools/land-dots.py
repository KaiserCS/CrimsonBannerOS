#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Draws installer/data/land.txt, the world as rows of dots behind the installer's time zones: # for land, . for sea,
# 2.5 degrees a dot, from 80 north to 57.5 south. The land is Natural Earth's (public domain, naturalearthdata.com),
# read from the TopoJSON the world-atlas package makes of it. It has no borders and no names, on purpose.
#   tools/land-dots.py land-50m.json > installer/data/land.txt
import json
import sys

STEP, NORTH, SOUTH, PARTS = 2.5, 80.0, -57.5, 4


def rings(topology):
    (sx, sy), (tx, ty) = topology["transform"]["scale"], topology["transform"]["translate"]
    arcs = []
    for arc in topology["arcs"]:
        x = y = 0
        line = []
        for dx, dy in arc:
            x, y = x + dx, y + dy
            line.append((x * sx + tx, y * sy + ty))
        arcs.append(line)
    for shape in topology["objects"]["land"]["geometries"]:
        polygons = shape["arcs"] if shape["type"] == "MultiPolygon" else [shape["arcs"]]
        for polygon in polygons:
            for ring in polygon:
                points = []
                for i in ring:
                    points += arcs[i] if i >= 0 else arcs[~i][::-1]
                yield points


def main():
    with open(sys.argv[1], encoding="utf-8") as f:
        edges = [(a, b) for ring in rings(json.load(f)) for a, b in zip(ring, ring[1:]) if a[1] != b[1]]
    fine = STEP / PARTS
    columns, rows = int(360 / STEP), int((NORTH - SOUTH) / STEP)
    count = [[0] * columns for _ in range(rows)]
    for r in range(rows * PARTS):
        lat = NORTH - (r + 0.5) * fine
        cuts = sorted(a[0] + (lat - a[1]) * (b[0] - a[0]) / (b[1] - a[1])
                      for a, b in edges if min(a[1], b[1]) <= lat < max(a[1], b[1]))
        for west, east in zip(cuts[::2], cuts[1::2]):     # inside between each pair of coasts
            for c in range(columns * PARTS):
                if west <= -180 + (c + 0.5) * fine < east:
                    count[r // PARTS][c // PARTS] += 1
    for row in count:
        print("".join("#" if n >= PARTS * PARTS * 0.45 else "." for n in row))


main()
