# Phase 3: Tunisian design, navigation and "Tunsi" wording

Branch: `v2/phase3-design-copy` (on top of `v2/phase2-font`). Front-end only. **No database change, no deployment.**

## What changed
- **Palette** (from the master specification): red #A51D2D, ivory #F5F0E5, charcoal #252820, olive #687447, gold #C6A15B, white.
  Light = ivory page, white cards, charcoal text. Dark = charcoal page, lighter cards, ivory text.
- **Accessibility adaptations (please review):** the olive and gold are *decorative only* (rules, ornaments, header line).
  Text uses a darker olive (#4F5A33 light / #B4C289 dark). In dark mode, links and text use a lighter red tint (#EE8B96)
  because #A51D2D fails contrast on charcoal; buttons still use the true red #A51D2D with white text.
- **Calmer look:** removed page gradients, gradient headline text, card blur and hover lift. A faint blur remains on the sticky header only.
- **Identity:** new olive-branch "T" mark (`assets/brand-mark.svg`), olive divider, new favicon and PNG icons (regenerated from the SVG), manifest colours.
- **Navigation:** one registry (`js/nav.js`) of the 9 sections. Only built sections are shown: Dictionary, Alphabet & Orthography,
  Research & Sources, About Tunsi Project (plus Home via the logo). Verbs, Grammar, Conjugation Rules and Documentation stay hidden
  until they exist (no empty placeholder pages). When more are switched on, extras go under "More" (top bar over 7 items, bottom bar over 5).
- **Research & Sources** share one nav item with two sub-tabs.
- **Wording (D1):** "Tunsi" is the language and project name on public pages; "Tunisian Arabic" appears only as a clarification.

## Tests
- `tests/design/contrast_test.py`: WCAG contrast for light, dark-by-OS and dark-by-toggle, composited badge backgrounds, identical dark blocks, gold never used as text.
- Browser smoke test extended (55 checks): visible nav items, sub-tabs, Tunsi wording, no body gradient, 9-section "More" behaviour.

## Not tested
Safari/iPhone rendering, PWA icon appearance on the home screen, screen readers, and the open "More" menu in a real browser by touch
(its structure and counts are tested; the look was checked only in Chromium screenshots of the closed state).

## Applying
Merge after `v2/phase0-manual-deploy`, Phase 1 and Phase 2. Nothing is published until you run the deploy workflow.
