#!/usr/bin/env python3
"""Render the coloured map pins in tools/map/*.svg to Media/Map/<Name>.tga (128x128, colour).

Uses the renderer of tools/build_icons.py (headless Chromium). The RXP*.svg shields are the
RestedXP step pins (draft B, Benny 06.12.2026): <Kind>.svg = current step, <Kind>Later.svg = later steps.
Usage: python3 tools/build_map_pins.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_icons as bi  # noqa: E402

SRC = os.path.join(bi.ROOT, "tools", "map")
OUT = os.path.join(bi.ROOT, "Media", "Map")


def main():
    names = sorted(f[:-4] for f in os.listdir(SRC) if f.endswith(".svg"))
    svgs = [open(os.path.join(SRC, n + ".svg"), encoding="utf-8").read() for n in names]
    for name, rows in zip(names, bi.render(svgs, [1] * len(svgs))):
        bi.write_tga(os.path.join(OUT, name + ".tga"), rows, False)
        print("wrote", name)


if __name__ == "__main__":
    main()
