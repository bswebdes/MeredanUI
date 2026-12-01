#!/usr/bin/env python3
"""Build pixel-exact status icon sheets: Media/Icons/Status/<n>.tga for n = MIN..MAX.

Each sheet holds every icon in STATUS (4x4 grid, row-major) rendered straight from its SVG at
exactly n x n pixels, so the game can show it 1:1 on screen instead of scaling a 128 px texture
(scaling always looks soft at 12-36 px). The order must match STATUS_SHEET in Core/Style.lua.

Usage: python3 tools/build_status_icons.py
"""
import os
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_icons as bi  # noqa: E402

STATUS = ["Dead", "Ghost", "Resurrect", "Combat", "Summon", "Resting", "Quest", "Phase",
          "Offline", "ReadyPending", "Check", "Close", "Leader", "Assistant"]
MIN, MAX = 10, 40
GRID = 4
OUT = os.path.join(bi.ICONS, "Status")


def pow2(v):
    p = 1
    while p < v:
        p *= 2
    return p


def svgs():
    cmap = bi.credits_map()
    out = []
    for name in STATUS:
        own = os.path.exists(os.path.join(bi.OWN, name + ".svg"))
        svg = bi.svg_for_icon(name, cmap.get(name))
        if svg is None:
            sys.exit("no source for " + name)
        out.append(svg if own else bi.white(svg))
    return out


def render_sheet(tmp, n, canvas):
    cells = []
    for i in range(len(STATUS)):
        x, y = (i % GRID) * n, (i // GRID) * n
        cells.append('<img src="%d.svg" style="position:absolute;left:%dpx;top:%dpx;width:%dpx;height:%dpx">'
                     % (i, x, y, n, n))
    html = os.path.join(tmp, "s%d.html" % n)
    open(html, "w").write("<html><body style='margin:0;background:transparent'>%s</body></html>" % "".join(cells))
    shot = os.path.join(tmp, "s%d.png" % n)
    subprocess.run([bi.chrome(), "--headless", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files",
                    "--force-device-scale-factor=1", "--default-background-color=00000000",
                    "--window-size=%d,%d" % (canvas, canvas), "--screenshot=" + shot,
                    "file://" + html], check=True, capture_output=True)
    return bi.read_png(shot)


def write_tga(path, w, h, rows):
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x28))
    for r in rows[:h]:
        for x in range(w):
            out += bytes((255, 255, 255, r[x * 4 + 3]))
    open(path, "wb").write(out)


def main():
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for i, svg in enumerate(svgs()):
            open(os.path.join(tmp, "%d.svg" % i), "w", encoding="utf-8").write(svg)
        for n in range(MIN, MAX + 1):
            canvas = pow2(GRID * n)
            w, h, rows = render_sheet(tmp, n, canvas)
            assert (w, h) == (canvas, canvas), (w, h, canvas)
            write_tga(os.path.join(OUT, "%d.tga" % n), canvas, canvas, rows)
    print("built status sheets", MIN, "-", MAX, "px for", len(STATUS), "icons")


if __name__ == "__main__":
    main()
