# Stage 3D: Studio Lists and links between words

Status: written and tested locally. **Not merged, not deployed. No migration** (uses the tables and permissions of 0008/0010). Built on `v2/stage3c-public-dictionary`.

## Lists (Studio, `#/admin/lists`)
Add, rename, reorder (the "Order" number) and deactivate the lists behind the Word Builder: word classes (13 seeded by 0008, editable), subcategories (under a word class), registers, regions (24 governorates seeded, editable, more can be added). Delete is available but the database refuses it while words still use the item (restrict), so use "Active" off instead. A word class key is set once (lower-case letters and underscores) and cannot change. Renaming changes the name everywhere it is shown, because words point to the item, not to its text. The screen seeds nothing and invents nothing.
Writing is allowed only to the administrator by the database's row-level security (proven by the SQL suites; the screen's own checks only save typing mistakes).

## Links between words (Word Builder, "Links to other words")
Choose a relation (related, synonym, antonym, derived from, variant of) and search another word by headword; the word itself is never offered. The chosen word is a real link: visitors see it only when that word is published (the public page already does this). If you link a word that is not published, the screen says so. Links on a published word go through its draft revision like every other edit.

## Tests (local)
Browser: lists 11 (new), Word Builder 43 (3 new link checks), dictionary 24, smoke 55, admin 27. Node: worddoc 18, orthography 17. Contrast and secret scan pass. SQL suites unchanged (61/44/41/84/117/23).

## Not tested / known limits
- The real Supabase project; Safari/iPhone; screen readers.
- Source claims are now edited inside the Word Builder ("Sources for this word"): pick a source, then the exact part it supports (the headword, a spelling, a meaning, an example, a translation, a pronunciation, an origin, a regional note or a link). Removing or blanking a row that a claim points to is reported on screen until the claim is removed. Claims are saved with the word document, so on a published word they go through a draft revision like everything else.
- Not tested: the claim editor against the real Supabase project (0006-0010 are not applied) and on iPhone Safari. Locally tested: the pure logic (21 Node checks), the editor against a mock API (47 browser checks), and the database side (26 word tests, including a claim on a row created in the same document).
- Subcategories cannot be moved to another word class (words using them would break); create a new one instead.
- No drag-and-drop ordering (use the Order number).

## Next
Stage 5 (rules manager, articles, research/sources). Verbs stay on hold until you send the rules and worked examples.
