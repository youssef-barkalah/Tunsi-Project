# Stage 3A: dictionary data model (migration 0008)

Branch `v2/stage3a-dictionary-model`. **Not applied to the live database. Not merged.** Code and local tests only.
Depends on 0006 and 0007 (needs `normalize_nfc_columns` and the alphabet order in `orthography_letters`).

## What 0008 changes (additive; nothing dropped or renamed)

| Area | Change |
|---|---|
| Word classes | `categories`, seeded with the 13 classes of the specification (section 5.3), editable. `subcategories` starts empty. |
| Registers | `registers`, starts empty (no scheme invented). |
| Regions | `regions`, pre-filled with the 24 governorates in usual French spelling, editable. A custom label can always be typed; `region_id` is optional on spellings, pronunciations and regional variants and the text label is kept. |
| Entries | New `category_id`, `subcategory_id` (must belong to the category), `register_id`, `is_featured`, `sort_key`. `part_of_speech` text is kept. A category is linked automatically only when the old text matches a category name exactly. |
| Alphabetical order | `sort_key` is computed from `orthography_letters.sort_order`, so browsing follows the guide's alphabet (S, Ṣ, T, Ț adjacent; C last). A character outside the alphabet sorts after the letters and is never dropped. Reordering letters re-sorts entries without counting as an edit. |
| Translations | Other languages: language `other` plus `language_name`. |
| Synonyms, antonyms | `related_terms`: free text, optional link to an entry. A term linked to a draft word is hidden from visitors until that word is published. |
| Origins | English added; `other_language_name` (required for Other); `confidence` (high, medium, low, unknown). |
| Search | `search_dictionary()`: headwords, alternative spellings, synonym terms, related words, English and French meanings, definitions; reports what matched; **strict**: letters are never folded (`s` never finds `ṣ`, `t` never finds `ț`). |
| Suggestions | `suggest_entries()`: near spellings (pg_trgm), a separate function for a separate "Did you mean" line, to be shown only when search finds nothing. |
| Backup | Export and import cover the new tables. Archives made before 0008 still import. |

## Decisions applied (owner, 2026-12-20)
Region labels in usual French spelling, editable. 13 classes seeded and editable. Featured switch per word. Strict search; suggestions separate and only when nothing matches.

## Not in 0008 (planned as 0009, after the design below is reviewed)
Draft revisions of published words. See `docs/DRAFT_REVISIONS_DESIGN.md`.

## Tests
`supabase/tests/dictionary_tests.sql` (84 checks): seeds, constraints, sort order, re-sort, translations, origins, regions, related terms, visibility for visitors, strict search, suggestions, admin and non-admin permissions, function privileges, history, export/restore, old-archive import. Mutation check: making search fold ṣ to s, or ignoring the alphabet order, makes the suite fail. Existing suites unchanged and green (59, 44, 41).

## Before applying (when you approve)
1. Merge the branch (your decision), and apply 0006, then 0007, each after your explicit approval.
2. Take a Studio backup export first.
3. Apply 0008 alone; I then re-run the live permission tests, the security advisor and the table counts.
No rollback script is provided: the migration is additive and harmless if left in place; restore from the backup if ever needed.

## Not tested
Against the real Supabase project (nothing is applied); collation differences between the local test database (C.UTF-8) and the live one (en_US.UTF-8) are not exercised by sort keys, which do not depend on collation, but `lower()` behaviour on Ħ Ṣ Ț Ğ Ɛ was verified on the live database earlier.
