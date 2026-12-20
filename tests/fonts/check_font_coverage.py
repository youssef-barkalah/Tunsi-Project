#!/usr/bin/env python3
"""Checks the SHIPPED font files (web/fonts/*.woff), not the system fonts.
Required characters are read from the owner's orthography file: every letter of the alphabet (both
cases), auxiliary C, every character used in the documented sounds, plus the precise code points of
section 7.2. A character passes only if it maps to a real glyph that has an outline (not .notdef, not blank).
"""
import glob, os, re, sys
from fontTools.ttLib import TTFont
from fontTools.pens.boundsPen import BoundsPen

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
DOC = os.path.join(ROOT, 'docs', 'orthography', 'TUNSI_ORTHOGRAPHY_v0.3_supplied_as_file.md')
text = open(DOC, encoding='utf-8').read()
lines = text.split('\n')
need = {}
for l in lines:
    if re.match(r'^[A-ZĦṢȚĞƐ]( [A-ZĦṢȚĞƐ])+$', l.strip()) or re.match(r'^[a-zħṣțğɛ]( [a-zħṣțğɛ])+$', l.strip()):
        for ch in l.split(): need[ch] = 'alphabet'
for ch in 'Cc': need[ch] = 'auxiliary C'
for m in re.finditer(r'/([^/\s]{1,6})/', text):           # sounds like /sˤ/, /ʒ/, /ɣ/
    for ch in m.group(1):
        if not ch.isascii() or ch.isalpha(): need.setdefault(ch, 'sound ' + m.group(0))
for cp in (0x1E62, 0x1E63, 0x21A, 0x21B, 0x126, 0x127, 0x11E, 0x11F, 0x190, 0x25B, 0x2E4, 0x323):
    need.setdefault(chr(cp), 'section 7.2 / marks')
need = {k: v for k, v in need.items() if k.strip()}

fails = 0
FONTDIR = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'web', 'fonts')
files = sorted(glob.glob(os.path.join(FONTDIR, '*.woff')))
if not files: print('FAIL no font files found'); sys.exit(1)
for f in files:
    font = TTFont(f); cmap = font.getBestCmap(); gs = font.getGlyphSet()
    bad = []
    for ch in need:
        name = cmap.get(ord(ch))
        if not name or name == '.notdef': bad.append((ch, 'not mapped')); continue
        if ord(ch) == 0x323 or 0x300 <= ord(ch) <= 0x36F:      # combining marks have an outline but are zero-width
            pass
        bp = BoundsPen(gs); gs[name].draw(bp)
        if bp.bounds is None: bad.append((ch, 'blank glyph'))
    names = ' '.join(filter(None, [font['name'].getDebugName(1), font['name'].getDebugName(2)]))
    lic = (font['name'].getDebugName(13) or font['name'].getDebugName(0) or '')[:60]
    ok = not bad
    print(('PASS' if ok else 'FAIL'), os.path.basename(f), f'({names}) {len(need)} required characters', '' if ok else bad)
    fails += 0 if ok else 1
print(f'characters checked: {" ".join(sorted(need))}')
sys.exit(1 if fails else 0)
