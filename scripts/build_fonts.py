#!/usr/bin/env python3
"""Builds the bundled web fonts in web/fonts/ from the locally installed Inter OpenType files.

Inter is licensed under the SIL Open Font License 1.1 (no Reserved Font Name), which allows
subsetting and redistribution. The licence text is shipped as web/fonts/LICENSE-Inter.txt.
Usage: python3 scripts/build_fonts.py [path-to-inter-otf-directory]
Needs fontTools (zlib is enough for the WOFF output).
"""
import os, sys
from fontTools import subset
from fontTools.ttLib import TTFont

SRC = sys.argv[1] if len(sys.argv) > 1 else '/usr/share/fonts/opentype/inter'
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'web', 'fonts')
FILES = {'Inter-Regular.otf': 'inter-regular.woff', 'Inter-Italic.otf': 'inter-italic.woff',
         'Inter-SemiBold.otf': 'inter-semibold.woff', 'Inter-Bold.otf': 'inter-bold.woff'}
# Basic Latin, Latin-1, Latin Extended A/B, IPA, modifier letters, combining marks, Latin Extended Additional,
# general punctuation, a few symbols the interface uses.
RANGES = [(0x20, 0x7E), (0xA0, 0xFF), (0x100, 0x24F), (0x250, 0x2FF), (0x300, 0x36F), (0x1E00, 0x1EFF),
          (0x2010, 0x2027), (0x2030, 0x203A), (0x20AC, 0x20AC), (0x2190, 0x2193), (0x2205, 0x2205), (0x2212, 0x2212), (0x2261, 0x2261)]
UNICODES = [c for a, b in RANGES for c in range(a, b + 1)]

os.makedirs(OUT, exist_ok=True)
for src, dst in FILES.items():
    opts = subset.Options()
    opts.flavor = 'woff'; opts.layout_features = ['*']; opts.name_IDs = ['*']; opts.name_languages = ['*']
    opts.notdef_outline = True; opts.glyph_names = False; opts.hinting = False; opts.legacy_kern = True
    font = TTFont(os.path.join(SRC, src))
    sub = subset.Subsetter(opts); sub.populate(unicodes=UNICODES); sub.subset(font)
    path = os.path.join(OUT, dst); font.flavor = 'woff'; font.save(path)
    print(f'{dst}: {os.path.getsize(path):,} bytes, {len(font.getBestCmap())} characters')
