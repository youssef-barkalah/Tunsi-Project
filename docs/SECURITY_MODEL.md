# Security model

Status (2026-12-18): the database layer is implemented and **tested on both a local PostgreSQL and
your live Supabase project (67/67 checks)**. Browser-level behaviour is tested against a mock API.
Real sign-in, passkeys and the deployed site are **not yet tested**; this project is not claimed to be
"secure" beyond what `TEST_REPORT.md` shows.

## Principle

The browser is untrusted. The publishable key ships in JavaScript, so anyone can call the database
API directly. Security therefore lives in PostgreSQL, not in the interface.

## Two layers, both required

1. **Grants (default deny).** `anon` may only `SELECT` public content tables. `authenticated` has
   write grants, but see layer 2. `admin_user` has no grants for any API role.
   `revision_history` is readable by the admin only and writable by nobody through the API.
2. **Row Level Security** on all 18 tables, including `admin_user` (forced, with no policies).

## Who is the administrator?

`public.admin_user` holds at most one row (`singleton boolean primary key check (singleton)`),
pointing at one `auth.users` id. `public.is_admin()` is true only for that user. Every write policy is
`is_admin()`. A signed-in user who is **not** the admin gets exactly the anonymous rights (tested as
"intruder"). Public sign-up is additionally disabled in Supabase (manual step, `DEPLOYMENT.md` §2).

## Visibility rules

| Data | Public can read when |
|---|---|
| Entry | `status = 'published'` |
| Child rows (spellings, definitions, examples, translations, pronunciations, origins, regional forms) | parent entry is published |
| Related words | **both** entries are published |
| Source | `is_published` |
| Source ↔ claim link | entry published **and** source published |
| Orthography letters / rules | `status = 'published'` |
| Research note | published, `visibility = 'public'`, and (no entry, or entry published) |
| Private source notes, revision history, `admin_user` | never |

## Integrity guards

- Source URLs must be `http(s)`; `javascript:` and `data:` are rejected (also on import).
- `source_type` has no AI value, so AI output cannot be recorded as a source.
- An entry cannot be set to `verified` without at least one source claim.
- A claim's target must exist and belong to the same entry.
- Revision history is written by a SECURITY DEFINER trigger; it cannot be forged or altered through
  the API and survives deletion of the entry.
- Backup/restore functions check `is_admin()` themselves, import atomically, validate structure
  (unknown tables/columns rejected, `admin_user` never importable), and default to never overwriting.

## Function exposure (found and fixed on the live project)

Supabase's advisor showed that functions created after migration 0002 inherited default EXECUTE grants,
so the trigger-only `log_revision()` was reachable at `/rest/v1/rpc/log_revision`. Migration `0005`
revokes EXECUTE from all trigger functions (trigger firing does not need it; re-tested live).
Functions deliberately still callable: the four RLS helper functions, `is_importing`, `search_entries`,
and the three `admin_*` functions (which raise `42501` for anyone but the admin).

## Frontend hardening

- **No `innerHTML` for data.** All content is created with DOM text nodes (`h()`), so stored text cannot
  inject markup. Tested with an `<img onerror>` payload in a headword and a definition.
- **Content-Security-Policy** (meta tag): scripts and styles from the site itself only, no inline
  script, no `eval`, no third-party hosts, API calls only to `*.supabase.co`, no form posting, no
  `<base>`. No violations occurred in test runs. (GitHub Pages cannot set HTTP headers, so
  `frame-ancestors` cannot be enforced; clickjacking protection is therefore limited.)
- **Links:** only `http(s)` or in-app links are rendered; external links use
  `rel="noopener noreferrer nofollow"`; audio only from `https://`.
- **Key guard:** `config.js` makes the site refuse to run if it detects a secret key or a non-`anon`
  JWT. The deploy workflow and `scripts/check_no_secrets.py` also block publishing secrets.
- **Session storage:** the admin session is kept in `sessionStorage` (cleared when the tab closes).
  Because the CSP forbids injected scripts, a stolen-token XSS path is closed as far as a static site allows.
- **Offline:** the service worker never caches or replays API calls.

## Secrets

Only the project URL and the **publishable** key are in the repository, by design. Never commit the
secret key, service-role key or database password. The database password was pasted into a chat once;
**reset it** (`DEPLOYMENT.md` §2.4). `backups/` is git-ignored.

## Authentication and recovery

- **Now:** email + password for the single admin account (created by you; sign-ups disabled). Works
  and is the recovery path. Not yet tested against real Supabase Auth.
- **Optional, experimental:** passkeys (`DEPLOYMENT.md` §6). Face ID is not claimed until you have
  signed in with it on your iPhone.
- **Recovery plan:** (1) keep the email/password login; (2) register a second passkey on another trusted
  device; (3) final fallback: reset the user in the Supabase dashboard and rerun
  `make_admin.sql.template`. Archive data is unaffected by any of these.
- Use a long unique password from a password manager. Supabase also offers MFA (TOTP); enabling it is
  recommended but not built into this site's login screen yet.

## Known limitations

- Passkeys are beta in Supabase and may change.
- No rate limiting beyond what Supabase Auth provides on the free plan.
- Clickjacking headers cannot be set on GitHub Pages (see above).
- Search folding of custom letters is not implemented until the orthography is supplied.

## Test evidence

See [TEST_REPORT.md](TEST_REPORT.md). Summary: local SQL 59 + 44 passed; live Supabase 67 passed;
browser suites 37 + 27 passed (mock API).
