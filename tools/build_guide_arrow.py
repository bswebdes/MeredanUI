#!/usr/bin/env python3
"""Render the lying 3D arrow of the RestedXP guide (Media/GuideArrow.tga, 1024x1024).

64 cells of 128 px: the arrow turned clockwise from 0 to 180 degrees (cell 0 = straight ahead, cell 63 =
behind you). The other half is the same picture mirrored in game. A flat texture can't be rotated in
game without losing the perspective, hence one picture per direction. Grey shades: tinted in game.
Usage: python3 tools/build_guide_arrow.py
"""
import math
import os
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_icons as bi  # noqa: E402

CELL, COLS, FRAMES = 128, 8, 64
TOP, EDGE, SIDE, LINE = "#f0f0f0", "#ffffff", "#949494", "#0d0b08"
HALF = [(0, -42), (-31, 2), (-13, -3), (-13, 34), (0, 30)]
FULL = HALF + [(13, 34), (13, -3), (31, 2)]
THICK = 10


def arrow(angle):
    s, c = math.sin(angle), math.cos(angle)

    def points(z):
        out = []
        for x, y in FULL:
            px, py = x * c - y * s, x * s + y * c
            k = 1 / (1 - py / 190)
            out.append("%.2f,%.2f" % (px * k, py * k * 0.62 - z + 3))
        return " ".join(out)

    svg = '<polygon points="%s" fill="%s" stroke="%s" stroke-width="5"/>' % (points(THICK), LINE, LINE)
    for z in range(THICK):
        svg += '<polygon points="%s" fill="%s" stroke="%s" stroke-width="%d"/>' % (
            points(z), SIDE, LINE, 5 if z == 0 else 0)
    svg += '<polygon points="%s" fill="%s" stroke="%s" stroke-width="1.3"/>' % (points(THICK), TOP, EDGE)
    return svg


def main():
    size = CELL * COLS
    cells = "".join(
        '<svg width="%d" height="%d" viewBox="-48 -48 96 96" stroke-linejoin="round" style="position:absolute;'
        'left:%dpx;top:%dpx;filter:drop-shadow(0 2.7px 4px rgba(0,0,0,.7))">%s</svg>'
        % (CELL, CELL, i % COLS * CELL, i // COLS * CELL, arrow(math.pi * i / (FRAMES - 1))) for i in range(FRAMES))
    with tempfile.TemporaryDirectory() as tmp:
        page, shot = os.path.join(tmp, "a.html"), os.path.join(tmp, "a.png")
        open(page, "w").write("<html><body style='margin:0;background:transparent'>%s</body></html>" % cells)
        subprocess.run([bi.chrome(), "--headless", "--disable-gpu", "--hide-scrollbars",
                        "--force-device-scale-factor=1", "--default-background-color=00000000",
                        "--window-size=%d,%d" % (size, size), "--screenshot=" + shot, "file://" + page],
                       check=True, capture_output=True)
        w, h, rows = bi.read_png(shot)
    assert (w, h) == (size, size)
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28))
    for r in rows:
        for x in range(0, size * 4, 4):
            out += bytes((r[x + 2], r[x + 1], r[x], r[x + 3]))
    open(os.path.join(bi.ROOT, "Media", "GuideArrow.tga"), "wb").write(out)


if __name__ == "__main__":
    main()
