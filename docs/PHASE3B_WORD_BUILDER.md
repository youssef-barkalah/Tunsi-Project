# Stage 3B: Studio Word Builder (migration 0010 + front end)

Status: written and tested locally. **Not merged, not applied, not deployed.** Built on `v2/stage3a-revisions` (needs 0006 to 0009 first). Deployment stays manual.

## What you get (Studio, `#/admin/words`)
- **Words list**: filter by headword and status; badges for status, research status, featured, and "draft revision".
- **One screen per word** (`#/admin/words/new`, `#/admin/words/<id>`), mobile friendly:
  - Basics: headword (alphabet warnings, never changes a letter), word class (your 13, editable in the database), subcategory (only when the class has some), register, research status, confidence note.
  - Repeatable sections with add/remove: Meanings (sense number, English/French, usage notes), Translations (English, French or another language with a language-name field), Synonyms and antonyms, Examples, Alternative spellings, Pronunciation, Regional variants (24 governorates list or your own label), Origins (including English, and "Other" with a name; confidence).
  - Conditional fields appear only when needed ("Other" language name, regional spelling region). Rarely used fields sit under "More options".
  - Blank untouched rows are never saved. Unchanged tables (source claims, links to other words) are kept as they are.
- **Autosave** after a 2.5 s pause (and a Save button). A word that was never published is saved directly. A new word is created as a **draft**; nothing is public until you press Publish word.
- **Published words are read-only** until you press "Edit (start a draft revision)". Edits then save only to the draft revision. "Review changes" lists, in plain words, what will change; "Check it can be published" is a dry run; "Publish revision" (with an optional note) makes it public; "Discard draft" throws it away. A stale draft shows a warning and cannot be published.
- Featured switch, Publish word, Unpublish, and Delete (typed confirmation).
- The old Entries editor stays (renamed "Entries (classic)") until Stage 3 is finished. Once 0009 is applied it can no longer edit published words (the database refuses with a clear message).

## Database (0010)
`apply_word_document` (the apply logic moved out of `admin_publish_revision`, behaviour unchanged, internal only), `admin_get_word`, `admin_create_word` (always a draft), `admin_save_word` (**refuses a published word**, so it cannot sidestep revisions). All administrator-gated; anonymous and non-admin callers are refused. Rollback: `supabase/rollback/0010_down.sql` (tested; loses no data).

## Tests run locally
- SQL: rls 61, backup 44, orthography 41, dictionary 84, revisions 117, **words 23** (new). Rollback of 0010 then the earlier suites: pass.
- Node: orthography 17, **worddoc 17** (new: payload cleaning, validation, blank-row dropping, conditional fields, diff wording, Tunsi letters never altered).
- Browser (Chromium, mock API): smoke 55, admin 27, **Word Builder 40** (new: validation on screen, conditional fields, create payload, no status key sent, re-save sends the same row ids, autosave, removal, published word read-only, revision flow, review, dry run, publish with note, discard, stale blocking, featured, unpublish, labels on every input, no horizontal scrolling on a phone-width screen, no stray text, no CSP errors).
- Contrast, font coverage, secret scan: pass.

The browser test found and I fixed two real bugs: the review panel disappeared after an autosave redraw, and the text "null" was printed for empty slots. A third, buttons hidden under the sticky Save bar, was fixed in CSS.

## Not tested (be aware)
- The real Supabase project and PostgREST (nothing applied); real authorization is covered only by the SQL suites.
- Safari/iPhone (only Chromium exists here), screen readers, keyboard-only use beyond label checks.
- Leaving the page by link within about 2.5 s of the last keystroke can lose that last edit (a prompt appears only on closing the tab). Press Save first.
- Related words (links to other words), source claims, and subcategory/register/region administration have no editing screen yet; they remain database-level (Sources screen for claims).
- Word class "part of speech" text on old entries is preserved but not shown.

## Next (needs your direction)
3C: public dictionary using the new model (word classes, A to Z from the sort key, "Did you mean", featured words, match labels), then Studio screens for categories/regions/registers and links between words.
