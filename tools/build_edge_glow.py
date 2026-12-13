#!/usr/bin/env python3
"""Media/EdgeGlow.tga: white square glow for frame edges, cut into 8 pieces in Lua.

The inner square (between MARGIN and SIZE-MARGIN) is the frame; alpha falls off smoothly
outside it, with round corners (euclidean distance to the inner square).
"""
import math
import pathlib
import struct

SIZE, MARGIN = 64, 24
out = pathlib.Path(__file__).resolve().parent.parent / "Media" / "EdgeGlow.tga"

px = bytearray()
for y in range(SIZE):
    for x in range(SIZE):
        cx, cy = x + 0.5, y + 0.5
        dx = max(MARGIN - cx, 0, cx - (SIZE - MARGIN))
        dy = max(MARGIN - cy, 0, cy - (SIZE - MARGIN))
        t = min(math.hypot(dx, dy) / MARGIN, 1)
        a = (1 - t) ** 2 * (1 + 2 * t)  # smooth fade (smoothstep), no hard band
        px += bytes((255, 255, 255, round(a * 255)))  # BGRA

header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 0x28)
out.write_bytes(header + px)
print(out)
