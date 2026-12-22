# Stage 3C: public dictionary on the new model

Status: written and tested locally. **Not merged, not deployed.** Built on `v2/stage3b-studio-wordbuilder`.
**Deployment order matters:** this front end calls `search_dictionary`, `suggest_entries` and the new columns, so deploy it only AFTER migration 0008 is applied (0006 to 0010 in your approved order). Deployed earlier, the dictionary search page would show an error. Deployment stays manual.

## What changed for visitors
- **Search** uses `search_dictionary`: Tunsi spellings are exact (s is not ṣ, t is not ț); English and French meanings are matched without accents. Each hit says what matched ("matches translation: …", "matches meaning: …", "matches spelling: …", "matches related word: …"). The page tells visitors this rule in one sentence.
- **Did you mean**: only when a search of at least 3 characters finds nothing. Shown in a separate box titled "similar spellings, not matches"; never mixed into results; nothing is requested when there are matches.
- **Browse** is in your alphabet order (the stored sort key), not plain text order. A **word-class filter** lists the active classes. A **letter bar** appears only from the letters of the alphabet that are PUBLISHED (none until you publish the alphabet) and filters by headword prefix; ṣ never matches s.
- **Entry page**: word class, subcategory and register; translations in "other" languages show their language name; origins show the "Other" name and a confidence label; **synonyms and antonyms** (a link only when the linked word is published).
- **Home**: a **Featured words** section from the featured switch (hidden when none); "Recently published" stays.

## Tests (local)
- Browser, new `tests/browser/dictionary_test.py`: 24 checks (what the page asks the database, labels, did-you-mean rules, letter bar from published letters only, class filter, entry page, phone width, no CSP or script errors).
- Earlier browser suites: smoke 55 (its mock now serves the new search function), admin 27, Word Builder 40. Node 17 + 17, contrast, secret scan: pass. SQL suites unchanged (61/44/41/84/117/23).
- Search strictness and accent folding themselves are proven in the SQL suites, not in the browser mock.

## Not tested
- The real Supabase project and real data (nothing applied); real ranking and speed of `pg_trgm` suggestions.
- Safari/iPhone, screen readers.
- The letter bar filters by prefix with the database's case-insensitive match; letters made of two characters, if you ever add one, would need a check.
- Paging stays the same as before (20 per page).

## Next
Studio screens for word classes, subcategories, registers and regions, and for links between words and source claims inside the Word Builder; then Stage 5 (rules, articles). Verbs wait for your rules.
