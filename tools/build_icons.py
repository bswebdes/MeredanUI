#!/usr/bin/env python3
"""Rebuild Media/Icons/*.tga (white, tinted in game) and Media/Emoji/*.tga (colour) at 128x128.

Sources:
  - Icons: the mapping in Media/Icons/CREDITS.txt (mdi:<name>, material-symbols:<name>);
    own shapes as SVG in tools/icons/<Name>.svg (these win over CREDITS).
  - Emoji: Twemoji SVGs (CC-BY 4.0), one per existing Media/Emoji/<code>.tga.
SVGs are cached in tools/icons/cache/. Rendering uses a headless Chromium (Playwright's
chrome-headless-shell); set CHROME=/path/to/chrome-headless-shell to override.

Usage: python3 tools/build_icons.py [--only Name,Name] [--emoji-only] [--no-emoji]
"""
import glob
import os
import re
import struct
import subprocess
import sys
import tempfile
import urllib.request
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONS = os.path.join(ROOT, "Media", "Icons")
EMOJI = os.path.join(ROOT, "Media", "Emoji")
OWN = os.path.join(ROOT, "tools", "icons")
CACHE = os.path.join(OWN, "cache")
SIZE = 128
COLS = 16
# Icons that were always drawn a bit smaller than their source box
SCALE = {"Settings": 0.86, "Countdown": 0.86, "RolePoll": 0.88}
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Safari/537.36"}

MDI = "https://raw.githubusercontent.com/Templarian/MaterialDesign/master/svg/{}.svg"
MSYM = ("https://raw.githubusercontent.com/google/material-design-icons/master/symbols/web/"
        "{name}/materialsymbols{style}/{name}_fill1_48px.svg")
TWEMOJI = "https://raw.githubusercontent.com/jdecked/twemoji/main/assets/svg/{}.svg"


def chrome():
    if os.environ.get("CHROME"):
        return os.environ["CHROME"]
    found = sorted(glob.glob(os.path.expanduser(
        "~/.cache/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell")))
    if not found:
        sys.exit("No chrome-headless-shell found (install Playwright browsers or set CHROME)")
    return found[-1]


def fetch(url, path):
    if os.path.exists(path):
        return open(path, encoding="utf-8").read()
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=30) as r:
        data = r.read().decode("utf-8")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w", encoding="utf-8").write(data)
    return data


def credits_map():
    """Icon name -> (kind, source) from CREDITS.txt."""
    out = {}
    for line in open(os.path.join(ICONS, "CREDITS.txt"), encoding="utf-8"):
        m = re.match(r"\s+(\w+)\.tga\s+(mdi|material-symbols):([\w-]+)", line)
        if m:
            out[m.group(1)] = (m.group(2), m.group(3))
    return out


def svg_for_icon(name, src):
    own = os.path.join(OWN, name + ".svg")
    if os.path.exists(own):
        return open(own, encoding="utf-8").read()
    if src is None:
        return None
    kind, ident = src
    if kind == "mdi":
        return fetch(MDI.format(ident), os.path.join(CACHE, "mdi", ident + ".svg"))
    # material-symbols:<name>-<style> (rounded/sharp/outlined)
    base, style = ident.rsplit("-", 1) if ident.rsplit("-", 1)[-1] in ("rounded", "sharp", "outlined") \
        else (ident, "outlined")
    base = base.replace("-", "_")
    svg = fetch(MSYM.format(name=base, style=style), os.path.join(CACHE, "msym", ident + ".svg"))
    # Material Symbols draw in "0 -960 960 960"; keep that box (same framing as the mdi 24 box)
    return svg


def white(svg):
    # force every fill to white; the icons are tinted in game
    svg = re.sub(r'fill="(?!none)[^"]*"', 'fill="#fff"', svg)
    return svg.replace("<svg ", '<svg fill="#fff" ', 1)


def render(svgs, scales):
    """svgs: list of svg text -> list of RGBA rows (SIZE x SIZE each)."""
    rows_n = (len(svgs) + COLS - 1) // COLS
    with tempfile.TemporaryDirectory() as tmp:
        cells = []
        for i, svg in enumerate(svgs):
            p = os.path.join(tmp, "%d.svg" % i)
            open(p, "w", encoding="utf-8").write(svg)
            px = SIZE * scales[i]
            pad = (SIZE - px) / 2
            cells.append('<img src="%d.svg" style="position:absolute;left:%.2fpx;top:%.2fpx;width:%.2fpx;height:%.2fpx">'
                         % (i, (i % COLS) * SIZE + pad, (i // COLS) * SIZE + pad, px, px))
        html = os.path.join(tmp, "sheet.html")
        open(html, "w").write("<html><body style='margin:0;background:transparent'>%s</body></html>" % "".join(cells))
        shot = os.path.join(tmp, "sheet.png")
        subprocess.run([chrome(), "--headless", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files",
                        "--force-device-scale-factor=1", "--default-background-color=00000000",
                        "--window-size=%d,%d" % (COLS * SIZE, rows_n * SIZE), "--screenshot=" + shot,
                        "file://" + html], check=True, capture_output=True)
        w, h, px = read_png(shot)
    out = []
    for i in range(len(svgs)):
        x0, y0 = (i % COLS) * SIZE, (i // COLS) * SIZE
        out.append([px[y][x0 * 4:(x0 + SIZE) * 4] for y in range(y0, y0 + SIZE)])
    return out


def read_png(path):
    d = open(path, "rb").read()
    i, idat = 8, b""
    while i < len(d):
        n, = struct.unpack(">I", d[i:i + 4])
        t, c = d[i + 4:i + 8], d[i + 8:i + 8 + n]
        i += 12 + n
        if t == b"IHDR":
            w, h, bd, ct, _, _, il = struct.unpack(">IIBBBBB", c)
        elif t == b"IDAT":
            idat += c
    assert bd == 8 and ct == 6 and il == 0, (bd, ct, il)
    raw, stride, rows, prev, o = zlib.decompress(idat), w * 4, [], bytearray(w * 4), 0
    for _ in range(h):
        f, line = raw[o], bytearray(raw[o + 1:o + 1 + stride])
        o += 1 + stride
        for x in range(stride):
            a = line[x - 4] if x >= 4 else 0
            b = prev[x]
            c = prev[x - 4] if x >= 4 else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line)
        prev = line
    return w, h, rows


def write_tga(path, rows, force_white):
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 0x28))
    for r in rows:
        for x in range(SIZE):
            red, g, b, a = r[x * 4:x * 4 + 4]
            out += bytes((255, 255, 255, a)) if force_white else bytes((b, g, red, a))
    open(path, "wb").write(out)


def main():
    args = sys.argv[1:]
    only = set(args[args.index("--only") + 1].split(",")) if "--only" in args else None
    jobs = []  # (target path, svg, force_white, scale)
    if "--emoji-only" not in args:
        cmap = credits_map()
        for f in sorted(os.listdir(ICONS)):
            name = f[:-4]
            if not f.endswith(".tga") or (only and name not in only):
                continue
            own = os.path.exists(os.path.join(OWN, name + ".svg"))
            svg = svg_for_icon(name, cmap.get(name))
            if svg is None:
                print("skip (no source):", name)
                continue
            jobs.append((os.path.join(ICONS, f), svg if own else white(svg), True, SCALE.get(name, 1)))
    if "--no-emoji" not in args and not only:
        for f in sorted(os.listdir(EMOJI)):
            if f.endswith(".tga"):
                code = f[:-4]
                svg = fetch(TWEMOJI.format(code), os.path.join(CACHE, "twemoji", code + ".svg"))
                jobs.append((os.path.join(EMOJI, f), svg, False, 1))
    for start in range(0, len(jobs), COLS * 8):
        batch = jobs[start:start + COLS * 8]
        for (path, _, fw, _), rows in zip(batch, render([j[1] for j in batch], [j[3] for j in batch])):
            write_tga(path, rows, fw)
    print("built", len(jobs), "textures at", SIZE)


if __name__ == "__main__":
    main()
