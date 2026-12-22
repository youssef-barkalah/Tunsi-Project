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
- Source claims still have no editor inside the Word Builder: they stay in the Sources screen, and a row that a claim points to cannot be removed until the claim is removed.
- Subcategories cannot be moved to another word class (words using them would break); create a new one instead.
- No drag-and-drop ordering (use the Order number).

## Next
Source claims inside the Word Builder (attach a source to a specific field or row), then Stage 5 (rules manager, articles, research/sources). Verbs stay on hold until you send the rules and worked examples.
