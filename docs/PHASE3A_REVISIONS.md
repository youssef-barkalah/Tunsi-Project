# Stage 3A, part 2: draft revisions and meaning search (migration 0009)

Status: written and tested locally. **Not applied to any live database. Not merged.** Needs 0006, 0007, 0008 first.

## Decisions it implements (owner, 2026-12-20/21)
- Saving an edit to a published word creates a draft revision; the public word changes only when the revision is explicitly published; revision history is kept.
- Research status is content: it goes through a revision.
- A stale draft is refused, never merged.
- Non-alphabetic characters sort after letters (already how 0008 works; unchanged).
- English and French meaning text is searched accent-insensitively. Tunsi headwords, spellings, related terms and examples stay strict; S/Ṣ and T/Ț stay distinct. Stored text is never changed.

## What 0009 adds
| Piece | What it does |
| --- | --- |
| `entry_revisions` | Admin-readable table; **no write grants for any API role**. One row per revision: whole word as JSON, base fingerprint, notes, status, who/when. One open draft per word (partial unique index). Closed revisions cannot be edited. |
| `admin_start_revision(entry)` | Copies the live word into a draft (published words only). Returns the existing open draft if there is one. |
| `admin_save_revision(rev, payload, note)` | Validates and stores. Rejects unknown tables/columns, `status`/`is_featured`/`sort_key`/timestamps, rows of another word, duplicate ids, wrong types, > 500 rows per table, > 2 MB. Normalizes to Unicode NFC. |
| `admin_diff_revision(rev)` | Field-by-field comparison with the live word, plus `is_stale`. |
| `admin_publish_revision(rev, note, dry_run)` | One transaction. Refuses a stale draft. Deletes removed rows, updates existing rows (ids kept, so source claims stay attached), adds new rows, updates the word last (so "verified needs a claim" sees the draft's own claims). `dry_run` does everything, reports, and rolls back. |
| `admin_discard_revision`, `admin_get_revision`, `admin_list_revisions` | As named. |
| Guard triggers `z_guard_published` | On `entries` and the ten child tables. |
| `fold_meaning()` + new `search_dictionary` | Folds a short explicit list of French/English accents (à é ç ñ ü ... plus œ, æ), and nothing else. Applied only to definitions and to en/fr translations. Not the `unaccent` extension, so a Tunsi word quoted in an English definition (e.g. ṣ) is never folded. |
| Backup | Export/import include `entry_revisions`. Old archives without it still import. |

A payload may be partial: a table absent from the draft is untouched; a table present is the full, authoritative list of rows.

## Security analysis (the owner's condition)
**Question: can the publishing authorization be bypassed by a normal authenticated API request, or by a client-settable database setting?**

Answer: there is no setting to forge. The guard does not read any flag, header, JWT claim or `set_config` value. It reads one fact the client cannot change: the database role executing the statement (`current_user`). The guard passes only when that role is the owner role of the guard function (the role that ran the migration, `postgres` on Supabase). API requests run as `anon`, `authenticated` or `service_role`, which are never the owner. They reach the owner role only through `SECURITY DEFINER` functions, each of which checks `is_admin()`. PostgREST cannot set arbitrary settings, and the client cannot create functions, triggers or run `SET ROLE`.

What was tested (revision_tests, as the real `authenticated` role):
- Direct update/insert/delete on the entry and on each of the ten child tables of a published word is refused (including moving a row into/out of a published word, and "unpublish + change content in one statement").
- With `tunsi.publishing`, `tunsi.importing`, `tunsi.resort`, `tunsi.revision_publish` all set to `on` by the caller, direct edits are still refused. Mutation check: making the guard honour such a flag makes 8 tests fail.
- `anon` and non-admins cannot call any revision function or helper, cannot read or write `entry_revisions`.
- The admin cannot write `entry_revisions` directly either (no grant).

**Paths that do bypass, by design (all administrator-only):**
1. `admin_publish_revision`: the intended path.
2. `admin_import_archive` (restore from backup): needed to rebuild everything; it already defaults to dry-run.
3. Deleting a whole word (typed confirmation in the screen): cascades remove its children and its revisions. History rows stay in the append-only log.
4. Foreign-key actions run as the owner: deleting a region clears `region_id` on published rows (the text label stays, so nothing visible changes); deleting a word removes links to it from other words.
5. Anyone using the Supabase SQL editor or dashboard as `postgres`: the project owner can always do anything.

Allowed directly on a published word (not content): status changes (unpublish/publish), featured switch, sort key rebuild.

## Behaviour changes to know about
- Existing screens that edit a published word directly will be refused with "save your edit as a draft revision". The current Studio only edits drafts, so nothing in the shipped site breaks; the Word Builder (3B) uses revisions.
- Two existing tests asserted direct edits of published words; they now assert the refusal (rls_tests) or use a draft word (rls_tests, dictionary_tests).
- Reordering senses works (shifts and swaps). A true swap briefly parks one row on a spare number, so the history log shows an intermediate value for that row.
- If the live word changes after a draft is started (for example by a restore), the draft is stale and cannot be published; discard it and start again. There is no merge.
- A revision of a word that has been unpublished meanwhile cannot be published; discard it.
- Meaning search covers definitions and headword-level translations. Example translations are not searched (as in 0008).

## Rollback
`supabase/rollback/0009_down.sql` (not in the migration folder, run by hand, in one transaction). It removes the guard and revision functions and the table, and restores the 0008 versions of search and backup functions. Tested locally: after 0009 + rollback the rls (except the two tests that assert the guard), backup, orthography and dictionary suites pass.
- **Loses all revisions** (draft, published, discarded). Export a backup first; the archive contains them.
- Published words keep whatever was published; the change log keeps every row change.
- 0009 alters no existing table or constraint, so there is nothing to repair.
- If 0009 must be undone after revisions were imported into another project, restore with the 0008 archive format (revisions are ignored there only if the table is absent: remove `entry_revisions` from the file first).

## Tests (local throw-away Postgres)
rls 61/0, backup 44/0, orthography 41/0, dictionary 84/0, revisions 117/0. Mutations: guard honouring a flag (8 failures), folding ṣ (2 failures).

## Not tested
- The real Supabase project, PostgREST, or any browser (no screen uses revisions yet).
- That the function owner on Supabase is `postgres` (check after applying: `select proowner::regrole from pg_proc where proname = 'guard_published_content';` and that triggers exist).
- Real collation / `pg_trgm` behaviour (local locale is C.UTF-8).
- Concurrency under load (one admin; row locks are taken, but no parallel test).

## Before applying (checklist for the owner)
1. Merge order: fix-0007 branch, 3A (0008), then this branch.
2. Apply 0006, verify; 0007, verify; 0008, verify; each with your separate approval.
3. Take a backup export first (the free plan has no automatic downloadable backup).
4. Apply 0009; run the security advisor; run the owner-role check above; try a direct edit of a published test word from the Studio SQL role `authenticated` equivalent through the API (manual).
