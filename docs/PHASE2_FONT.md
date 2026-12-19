# Phase 2: bundled font (branch `v2/phase2-font`, built on Phase 1)

Status: **built and tested in headless Chromium. NOT merged, NOT deployed.**

## Choice and licence

**Inter**, four files (regular, italic, semibold, bold), served from this site only (`web/fonts/`), no external font service.
- Licence: SIL Open Font License 1.1. Inter declares **no Reserved Font Name**, so subsetting and redistribution are allowed.
  The licence text is shipped as `web/fonts/LICENSE-Inter.txt` (copy of the Debian `fonts-inter` copyright file, which contains the OFL text).
- Why not others: of the open-licence fonts available here, Cardo, Crimson Text, Bitter, Open Sans, DM Sans, Lora, Caladea
  lack Ɛ/ɛ and/or other required letters. Source Sans 3 covers everything but declares the Reserved Font Name "Source",
  which would forbid shrinking the files for the web.
- Files are cut down (Latin, IPA, modifier letters, combining marks, punctuation): about 95-104 KB each, WOFF.
  Rebuild with `python3 scripts/build_fonts.py`.

## What uses it

Body text, headwords, letter tiles and IPA now start with Inter, so every special letter comes from one font
instead of a mix of system fallbacks. The previous serif (system) display font and the monospace IPA font are no longer used for Tunsi text.
The offline cache (`sw.js`, now v3) includes the fonts.

## Verified

| Check | Result |
|---|---|
| `tests/fonts/check_font_coverage.py`: reads the required characters from the owner's orthography file (62 characters: all letters in both cases, C, every sound character, the section 7.2 code points, ˤ, combining dot below) and checks the SHIPPED files for a real, non-blank glyph | passes for all 4 files; fails on a deliberately broken font (Ɛ removed) |
| Browser: 4 files served HTTP 200, Inter loaded, Tunsi letters computed in Inter, browser reports all 10 special characters available, no external font request, no CSP violation | passes (48 + 27 checks) |
| Visual check at 2x of the alphabet, IPA, bold, italic, semibold, and a decomposed ṣ | every glyph present and distinct |

## Not verified

- **iPhone / Safari rendering.** Only Chromium exists in this environment. WOFF is supported by Safari, but real rendering needs your device.
- Legibility at small sizes: in Inter the comma below Ț and the dot below Ṣ are distinct at large sizes; check them at body size on your phone.
- Performance on a slow connection (about 200 KB of fonts at first visit; cached afterwards).
