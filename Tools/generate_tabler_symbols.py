#!/usr/bin/env python3
"""Regenerate the Tabler symbol assets named in TablerIcons.swift.

Usage: generate_tabler_symbols.py <unpacked @tabler/icons-webfont 3.30.0 package>
Needs fontTools. The webfont already holds Tabler's strokes as filled outlines, which is the form
Xcode's custom symbol template requires.

NOOP draws Tabler at a 1.75 stroke, a quarter lighter than Tabler's default 2. The webfont ships that
weight as its "300" variant (200 = 1.5, 300 = 1.75, the unprefixed files = 2).
"""
import json, re, shutil, sys
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

root = Path(__file__).resolve().parent.parent / "Packages/StrandDesign/Sources/StrandDesign"
dist = Path(sys.argv[1]) / "dist"
VARIANT = "tabler-icons-300-outline"  # stroke 1.75
font = TTFont(dist / f"fonts/{VARIANT}.ttf")
glyphs, cmap = font.getGlyphSet(), font.getBestCmap()
css = (dist / f"{VARIANT}.css").read_text()
codes = {n: int(c, 16) for n, c in re.findall(r'\.ti-([\w-]+):before\s*\{\s*content:\s*"\\([0-9a-f]+)"', css)}

swift = (root / "TablerIcons.swift").read_text()
names = sorted(set(re.findall(r'"[\w.]+": "([\w-]+)"', swift)))
missing = [n for n in names if n not in codes]
if missing:
    sys.exit(f"not in Tabler: {missing}")

# Template geometry at 100 pt: cap height 70.459, medium baseline at y=1126.
CELL, LEFT, CENTER_Y = 134.0, 1400.0, 1126 - 70.459 / 2
em = font["head"].unitsPerEm
scale = CELL / em
out = root / "Resources/TablerIcons.xcassets"
shutil.rmtree(out, ignore_errors=True)
out.mkdir(parents=True)
info = {"author": "xcode", "version": 1}
(out / "Contents.json").write_text(json.dumps({"info": info}, indent=2) + "\n")

mid_y = (font["hhea"].ascent + font["hhea"].descent) / 2
for name in names:
    glyph = glyphs[cmap[codes[name]]]
    pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.2f}".rstrip("0").rstrip("."))
    glyph.draw(TransformPen(pen, (scale, 0, 0, -scale, LEFT, CENTER_Y + mid_y * scale)))
    guides = "".join(
        f'<line id="Baseline-{s}" x1="263" x2="3036" y1="{b}" y2="{b}" stroke="#27AAE1"/>'
        f'<line id="Capline-{s}" x1="263" x2="3036" y1="{b - 70.459:.3f}" y2="{b - 70.459:.3f}" stroke="#27AAE1"/>'
        for s, b in (("S", 696), ("M", 1126), ("L", 1556)))
    inset = CELL / 24
    guides += "".join(
        f'<line id="{side}-margin-Regular-M" x1="{x:.2f}" x2="{x:.2f}" y1="1030.79" y2="1150.12" stroke="#00AEEF"/>'
        for side, x in (("left", LEFT + inset), ("right", LEFT + CELL - inset)))
    svg = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">\n'
        '<g id="Notes"><rect id="artboard" width="3300" height="2200" fill="white"/>'
        '<text id="template-version" x="3036" y="1933">Template v.3.0</text></g>\n'
        f'<g id="Guides">{guides}</g>\n'
        f'<g id="Symbols"><g id="Regular-M"><path d="{pen.getCommands()}"/></g></g>\n</svg>\n')
    folder = out / f"tabler.{name}.symbolset"
    folder.mkdir()
    (folder / f"{name}.svg").write_text(svg)
    (folder / "Contents.json").write_text(
        json.dumps({"info": info, "symbols": [{"filename": f"{name}.svg", "idiom": "universal"}]}, indent=2) + "\n")
print(f"{len(names)} symbols")
