# Heading font (Cinzel Bold, SIL OFL 1.1) with Cyrillic letters: Cinzel has none, so Russian names in
# headings and the unit tooltip showed as boxes (#183). The letters come from Cormorant SC Bold (SIL OFL
# 1.1, also small caps like Cinzel), scaled to Cinzel's cap and small-cap height and drawn a little
# bolder.
# Sources: ~/wow-addons/_fonts/cinzel/Cinzel-Bold.ttf (original), ~/wow-addons/_fonts/cormorant/
# Call: PYTHONPATH=<fontTools> python3 tools/build_display_font.py
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen

CINZEL = "/home/benja/wow-addons/_fonts/cinzel/Cinzel-Bold.ttf"
CORMORANT = "/home/benja/wow-addons/_fonts/cormorant/CormorantSC-Bold.ttf"
OUT = "/home/benja/wow-addons/MeredanUI/Media/Cinzel-Bold.ttf"

# Cinzel: caps 700, small caps 600. Cormorant SC: caps 625, small caps 468.
UPPER = 700 / 625
LOWER = 600 / 468
EMBOLDEN = 22  # Cinzel Bold has heavier stems: draw each letter twice, this far apart
ADVANCE_SHARE = 0.6  # part of the extra width that goes into the advance


def is_lower(code):
    # small letters: а-я, ѐ-џ, and the odd code points of the extended blocks (pairs upper/lower)
    if 0x0430 <= code <= 0x045F:
        return True
    return 0x0460 <= code <= 0x052F and code % 2 == 1


def main():
    font = TTFont(CINZEL)
    src = TTFont(CORMORANT)
    gs = src.getGlyphSet()
    src_cmap = src.getBestCmap()
    have = font.getBestCmap()
    glyf, hmtx = font["glyf"], font["hmtx"]
    added = {}
    for code in list(range(0x0400, 0x0530)) + [0x2116]:  # Cyrillic + supplement, № sign
        name = src_cmap.get(code)
        if not name or code in have:
            continue
        scale = LOWER if is_lower(code) else UPPER
        rec = DecomposingRecordingPen(gs)
        gs[name].draw(rec)
        pen = TTGlyphPen(None)
        rec.replay(TransformPen(pen, (scale, 0, 0, scale, 0, 0)))
        rec.replay(TransformPen(pen, (scale, 0, 0, scale, EMBOLDEN, 0)))
        new = "cyr.uni%04X" % code
        glyf[new] = pen.glyph()
        adv, _ = src["hmtx"][name]
        hmtx.metrics[new] = (round(adv * scale + EMBOLDEN * ADVANCE_SHARE), 0)
        added[code] = new
    font.setGlyphOrder(glyf.glyphOrder)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update(added)
    for name in added.values():
        glyf[name].recalcBounds(glyf)
        hmtx.metrics[name] = (hmtx.metrics[name][0], getattr(glyf[name], "xMin", 0))
    if "DSIG" in font:
        del font["DSIG"]
    font["maxp"].numGlyphs = len(font.getGlyphOrder())
    font.save(OUT)
    print(OUT, "borrowed", len(added), "glyphs from Cormorant SC")


main()
