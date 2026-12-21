# Draft revisions of published words (design approved 2026-12-20; implemented in migration 0009, NOT applied)

See `docs/PHASE3A_REVISIONS.md` for what was built, the security analysis, rollback and test results. Where the two differ, that file is current: the guard is role-based (no flag or setting exists), and research status counts as content.

Requirement (owner, 2026-12-20): saving an edit to a published word creates a draft revision. The public version stays unchanged until the owner explicitly publishes the revision. Revision history is kept.

## Approach: snapshot revisions applied in one transaction
A word is spread over several tables (entry, spellings, definitions, examples, translations, pronunciations, origins, regional variants, related words and terms, source claims). Editing those rows in place would change the public page immediately. Instead:

1. **`entry_revisions`** (admin only, no public access): `id`, `entry_id`, `revision_no`, `status` (draft, published, discarded), `payload jsonb` (the whole word: entry fields plus every child table and its claims), `base_fingerprint`, `note`, `created_at`, `updated_at`, `published_at`. A partial unique index allows one open draft per word.
2. **Start:** `admin_start_revision(entry_id)` copies the live word into `payload` and returns the open draft (or creates it). Editing a published word in Studio always works on this draft.
3. **Save:** `admin_save_revision(revision_id, payload)` validates and stores. Validation: only known tables and columns, text normalized to NFC, size limit. Live rows are not touched.
4. **Review:** `admin_diff_revision(revision_id)` returns a field-by-field comparison with the live word, shown before publishing.
5. **Publish:** `admin_publish_revision(revision_id, note)` runs in ONE transaction. It first checks the fingerprint (the live word must not have changed since the draft started; otherwise it refuses and asks you to refresh). Then it updates the entry, deletes child rows that were removed, upserts the rest (existing row ids are kept so source claims stay attached), marks the revision published and stores your note.
6. **Discard:** `admin_discard_revision` marks it discarded; the live word is unchanged.
7. **History:** the existing history log still records every row change made at publish time (who, old and new data). Revisions are kept forever with their status and note, so you can see every draft, what was published and when.

## Guarantee enforced by the database, not the screen
A trigger on the entry and on every child table rejects a direct change to a **published** word's content unless it comes from `admin_publish_revision` (a transaction-local flag). So even a bug in the editor, or a direct API call by the administrator, cannot alter the public version. Still allowed directly: moving between draft, published and unpublished; the featured switch; deleting a word with the typed confirmation; backup restore; and the automatic sort-key rebuild. Draft (never published) words are edited directly, as today.

## Open points
- A restored backup bypasses the guard (restore must be able to rebuild everything).
- The payload is a copy: if the alphabet order changes, the sort key is recomputed on publish.
- Public pages read live rows only; they never read `entry_revisions`.

## Tests planned (0009)
Direct edit of a published word is refused (entry and each child table); the draft changes nothing public; publish applies atomically and keeps claim ids; stale fingerprint refused; discard leaves live data; one open draft per word; visitors and non-admins have no access; history records the publish; backup includes and restores revisions; old archives still import.
