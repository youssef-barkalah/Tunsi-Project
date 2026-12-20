# Phase 1: orthography foundation (branch `v2/phase1-orthography-foundation`)

Status: **built and tested locally. NOT applied to the live database. NOT deployed.**

Reference: `docs/orthography/TUNSI_ORTHOGRAPHY_v0.3_supplied_as_file.md` (the file supplied 2026-12-19; current),
`docs/orthography/TUNSI_ORTHOGRAPHY_v0.3.md` (earlier pasted text) and `docs/orthography/DECISIONS.md`. All stored unchanged.

## What changed

| File | Change |
|---|---|
| `supabase/migrations/0006_orthography_foundation.sql` | New statuses (`proposed`, `provisional`, `partially_established`), new letter kind `auxiliary`, Unicode NFC on spelling fields, NFC-normalised search query, overview counts "not yet established". **No letter, sound or rule.** |
| `supabase/migrations/0007_seed_orthography_v0_3.sql` | The 27 core letters + auxiliary C and 10 rules, worded as in the supplied file. All **draft** (hidden from visitors). Idempotent. |
| `web/js/orthography.js` (new) | `nfc()` and spelling warnings. Pure functions. Never converts a character. |
| `web/js/admin/forms.js`, `entries.js` | Live warning under headword, alternative spelling and regional form fields when a character is outside the alphabet you entered. Text is saved exactly as typed (NFC only). |
| `web/js/views/sections.js`, `ui.js`, CSS | Public orthography page shows the core alphabet as one list in alphabet order, auxiliary C separately, and a label for every decision status. |
| `web/js/admin/orthography.js` | All six statuses selectable; "auxiliary" kind. |
| `web/sw.js` | Cache version v2; new file precached. |

Nothing else (tables, policies, grants, authentication, backup/restore) was changed.

## Status mapping used for the seed (please review)

v0.3 gives a status only to some items. Where it gives none, the letter belongs to the 27-letter
**working proposal**, so it is stored as `proposed`. This is a storage choice, not a linguistic
decision, and you can change any status in the admin screen.

| Stored status | Letters / rules |
|---|---|
| established | G J Q S Ṣ T Ț U X (S and T by your 2026-12-18 confirmation); rules "U instead of OU" and "S/Ṣ, T/Ț distinct" |
| proposed | A B D E F H I K L M N R W Y Z, **Ğ, Ɛ** |
| unresolved | **Ħ**; rules: Ħ, initial vowels and glottal behaviour, vowel inventory and length, other Arabic-derived consonants, unspecified letter values |
| provisional | rule: Gemination; rule: Status of this orthography |
| partially established | **C** (auxiliary), rule: Auxiliary letter C |

Sounds are stored only where v0.3 states them (G, J, Q, S, Ṣ, T, Ț, U, X, Ğ, Ɛ). A, E, I, H and Ħ have **no** sound value.

## Applying it to the live database (manual, after you approve)

1. Merge the branch (merging does not deploy; deployment is manual).
2. Apply `0006` then `0007` (separate migrations: a new enum value cannot be used in the transaction that adds it).
3. Run the live permission test and the security advisor again.
4. In Studio → Orthography, review each item, then publish the ones you want visitors to see.

**Undo:** enum values cannot be dropped, but they are harmless. To remove the seeded content:
`delete from public.orthography_letters; delete from public.orthography_rules;`
(your own edits would go too; export a backup first). The new triggers can be dropped by name.

## Known limits

- **Sort order** is stored in `sort_order` (alphabet order from v0.3). The database's own collation is
  not used for the alphabet. Where C belongs in the order is undecided (placed last).
- **Search** is still case-insensitive substring search that keeps S/Ṣ and T/Ț distinct. Whether a plain
  letter should also find its special letter is **not decided** and not implemented.
- The warning list knows a few common look-alikes (Ţ, Ṭ, ʕ, ε, ɣ) by name; any other character outside
  your alphabet gets a generic warning.
- Live database collation is `en_US.UTF-8`; local tests ran on `C.UTF-8`. Case mapping of Ħ Ṣ Ț Ğ Ɛ was
  verified on both. Default `ORDER BY` on text differs between them, which is why ordering never uses it.
