# Backup and restore

## Why this matters on the free plan

- Free Supabase projects are paused after about a week of very low activity.
- The free plan does not give you downloadable automatic backups.
- So **your JSON export is your real backup.** Treat it that way.

## Export

Admin → **Backup → Download full backup (JSON)**.

The file contains every table: entries, spellings, definitions, examples, translations,
pronunciations, origins, regional forms, related words, sources, source-to-claim links, orthography,
research notes, private source notes, and revision history, with their original IDs and
relationships. It does not contain the admin account or passwords.

**It includes drafts and private notes.** Keep it on your device or private cloud storage.
`backups/` is git-ignored; never upload a backup to GitHub.

## Restore

Admin → **Backup → Restore**.

1. Choose the file, press **Check file**. This runs the *real* import inside a transaction and then
   rolls it back, so the report reflects genuine database checks. Nothing changes.
2. Read the per-table report (in file / already there / added / overwritten / skipped).
3. Tick the confirmation box and press **Restore now**.

Properties (verified by tests, see `TEST_REPORT.md`):

- All-or-nothing: if any row fails, nothing is imported.
- Wrong format, unknown tables or columns, bad values (for example a `javascript:` link, or an
  AI source type) are rejected.
- Default mode **adds missing records only** and never overwrites existing data.
  "Overwrite" must be chosen deliberately and requires typing `OVERWRITE`.
- IDs and relationships (claims pointing to the right definition, example → translation chains)
  are preserved. Revision history is restored but never overwritten.

## Disaster recovery (empty or new database)

1. Create a new free Supabase project (or resume the paused one).
2. SQL Editor: run `supabase/migrations/0001` … `0005` in order.
3. Create the admin user and run the bootstrap SQL (`DEPLOYMENT.md` step 3).
4. Update `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY` in `web/js/config.js` if the project changed.
5. Sign in → Backup → Restore your latest file.

If a restore is ever refused for a reason you do not understand, do not edit the file by hand;
keep it and ask for help.
