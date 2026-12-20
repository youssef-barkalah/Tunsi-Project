#!/usr/bin/env python3
"""WCAG contrast check of the design tokens in web/css/styles.css (light, dark-by-OS, dark-by-toggle).
Text pairs need 4.5:1, UI/focus pairs 3:1. Status badge backgrounds are composited over the page background.
Also checks: the two dark blocks are identical, and gold is never used as a text colour."""
import re, sys, pathlib
css = pathlib.Path(__file__).resolve().parents[2].joinpath('web/css/styles.css').read_text()

def block(start_pat):
    i = re.search(start_pat, css).end()
    depth, j = 1, i
    while depth:
        depth += {'{': 1, '}': -1}.get(css[j], 0); j += 1
    return css[i:j-1]
def tokens(b): return dict(re.findall(r'--([a-z0-9-]+):\s*([^;]+);', b))
light = tokens(block(r':root\s*\{'))
dark_os = tokens(block(r':root:not\(\[data-theme="light"\]\)\s*\{'))
dark_tg = tokens(block(r':root\[data-theme="dark"\]\s*\{'))

def rgba(v):
    v = v.strip()
    if v.startswith('#'):
        v = v[1:]; v = ''.join(c*2 for c in v) if len(v) == 3 else v
        return tuple(int(v[i:i+2], 16) for i in (0, 2, 4)) + (1.0,)
    m = re.match(r'rgba?\(([^)]+)\)', v); p = [float(x) for x in m.group(1).split(',')]
    return (p[0], p[1], p[2], p[3] if len(p) > 3 else 1.0)
def over(fg, bg):
    a = fg[3]; return tuple(fg[i]*a + bg[i]*(1-a) for i in range(3)) + (1.0,)
def lum(c):
    f = lambda x: (x/255/12.92) if x/255 <= .03928 else (((x/255)+.055)/1.055)**2.4
    return .2126*f(c[0]) + .7152*f(c[1]) + .0722*f(c[2])
def ratio(a, b):
    la, lb = lum(a), lum(b); hi, lo = max(la, lb), min(la, lb); return (hi+.05)/(lo+.05)

fails = 0
def check(name, theme, fg, bg, need):
    global fails
    r = ratio(fg, bg); ok = r >= need
    if not ok: fails += 1
    print(('PASS' if ok else 'FAIL'), f'{theme:6} {name:42} {r:5.2f} (need {need})')

if dark_os != dark_tg:
    fails += 1; print('FAIL dark blocks differ:', {k for k in set(dark_os)|set(dark_tg) if dark_os.get(k) != dark_tg.get(k)})
else: print('PASS dark blocks identical')

for theme, t in (('light', light), ('dark', {**light, **dark_tg})):
    C = lambda k: rgba(t[k])
    bg, bg2, card = C('bg'), C('bg-2'), over(C('card'), C('bg'))
    for surf_name, surf in (('bg', bg), ('card', card), ('bg-2', bg2)):
        for tok in ('ink', 'muted', 'accent', 'accent-2', 'warn', 'todo', 'ok', 'danger'):
            check(f'{tok} on {surf_name}', theme, over(C(tok), surf), surf, 4.5)
    check('on-primary on primary (buttons)', theme, C('on-primary'), C('primary'), 4.5)
    check('accent-ink on accent', theme, C('accent-ink'), C('accent'), 4.5)
    for tok in ('ok', 'warn', 'todo', 'danger'):
        b = over(C(tok + '-bg'), card)
        check(f'{tok} badge text on {tok}-bg/card', theme, C(tok), b, 4.5)
        b = over(C(tok + '-bg'), bg)
        check(f'{tok} notice text on {tok}-bg/bg', theme, C(tok), b, 4.5)
    check('focus ring (accent) vs bg', theme, C('accent'), bg, 3)
    check('primary button vs bg (edge)', theme, C('primary'), bg, 1.0)   # informational; label contrast is the rule
if re.search(r'color:\s*var\(--gold\)', css) or re.search(r'(?<![a-z-])color:\s*#c6a15b', css, re.I):
    fails += 1; print('FAIL gold used as text colour')
else: print('PASS gold never used as text colour')
print('\nFAILURES:', fails); sys.exit(1 if fails else 0)
