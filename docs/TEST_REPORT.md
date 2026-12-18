# Test report

Last updated 2026-12-18. Nothing is listed as passed unless it was run. Three categories:

1. **Executed**: run in this build environment, with the results shown.
2. **Needs a real Supabase project / real services**: partly executed (see section 2).
3. **Needs a human on a real device or browser**: not executed.

## 1. Executed locally

### 1a. Database, on a throw-away PostgreSQL 16 (stubbed Supabase auth layer)

`bash supabase/tests/run_local.sh` applies migrations 0001–0005, then runs:

| Suite | Result |
|---|---|
| `rls_tests.sql`: anonymous, signed-in non-admin, admin, owner roles | **59 passed, 0 failed** |
| `backup_tests.sql`: export, dry run, rejection of invalid files, atomicity, full wipe → restore round trip, ID/relationship preservation, no-overwrite default | **44 passed, 0 failed** |

Mutation checks (to prove the suites can fail):
- Weakening the draft-visibility policy made 8 checks fail.
- Removing the import-time bypass of the "verified needs a source" guard made the restore suite
  abort with that guard's error and exit non-zero (it stops with an error rather than printing
  individual FAIL lines).

### 1b. Frontend, headless Chrome against a **mock** API

The mock replaces Supabase, so these tests prove the **website's behaviour**, not the real database.

| Suite | Result |
|---|---|
| `tests/browser/smoke_test.py`: public pages, search, entry pages, claim-level citations, empty-field hiding, XSS escaping, CSP, PWA registration, offline shell, responsive layouts | **37 passed, 0 failed** (3 consecutive runs) |
| `tests/browser/admin_test.py`: login (wrong/right password), dashboard, add entry (draft, unverified), child records, claim linking, publish/unpublish, source form (no AI type), orthography (empty, unresolved/draft defaults), backup export download, invalid-JSON rejection, dry-run-then-confirm restore, sign out | **27 passed, 0 failed** (3 consecutive runs) |

Real bugs these tests found and that were fixed:
- Orthography list rendered `[object HTMLDivElement]` instead of rows.
- Backup download produced a copy of the web page instead of the data (safe-link helper
  rewrote the `blob:` URL).
- Citation markers wrapped onto a separate line instead of sitting beside their statement.

Other checks run: JavaScript syntax check of every file; service-worker file list matches
the files on disk; secret scanner passes `web/` and catches planted secrets
(`scripts/check_no_secrets.py`).

## 2. Against the real Supabase project (`tunsi-project`, Free plan)

| Check | Result |
|---|---|
| Migrations 0001–0005 applied | Done; recorded in the project's migration list |
| RLS enabled on all 18 `public` tables | Verified via table listing |
| 67 permission checks, run as `anon`, a signed-in non-admin, and the admin identity, inside one transaction that was rolled back | **67 passed, 0 failed**; afterwards 0 rows, no test users, no leftover schema |
| Includes: drafts/unpublished hidden, child records hidden, unauthenticated insert/update/delete denied, non-admin writes denied, history immutable, admin export/overview/dry-run import work, triggers still fire | passed |
| Supabase security advisor | Found `log_revision()` callable via the REST API. **Fixed in 0005** (see SECURITY_MODEL). Remaining advisor items are intentional (see below) |

**Not run live:** the full wipe → restore round trip (done locally only; live run would
require writing data to your real database). Live checks used the admin *identity* via a
simulated token inside a transaction, **not a real Supabase Auth login**.

Advisor items intentionally left:
- `public.admin_user` has RLS and no policies: deliberate, it means no API access at all.
- The four policy-helper functions and `search_entries` are callable by API roles because RLS
  policies and public search need them. The helpers only answer "is this id published / am I the
  admin".
- `admin_*` functions are callable by signed-in users but raise `42501` unless the caller is the
  administrator (tested).

## 3. Not tested: needs you, a real device, or a service I cannot reach

| Item | Why untested |
|---|---|
| Website talking to the **real** Supabase API from a browser | This build environment's network blocks `supabase.co`. Verify after deploy: the home page should load without errors. |
| Real Supabase Auth sign-in (email/password) | Needs the admin user you create (deployment step 3). |
| **Passkeys / Face ID** | Experimental in Supabase; needs `vendor/supabase.js`, your iPhone and your final origin. **Not claimed to work.** |
| GitHub Pages deployment and the Actions workflow | Needs the repo and Pages setting. |
| PWA installation on iPhone (Add to Home Screen) and desktop | Needs real devices. Manifest, icons and service worker exist and the offline shell was verified in headless Chrome only. |
| Safari / iOS rendering | Only Chromium was available. Layout was checked at 390, 820 and 1280 px wide in Chromium. |
| Free-tier pausing behaviour; storage/limits in practice | Only observable over time. |
| Orthography content | Not entered. Nothing about its correctness can be tested yet. |
| Accessibility audit with a screen reader | Not performed. Semantic HTML, labels, focus styles and skip link are in place. |

## Re-running

```
bash supabase/tests/run_local.sh                 # database (needs PostgreSQL server binaries)
python3 tests/browser/smoke_test.py              # public site (needs python playwright + chromium)
python3 tests/browser/admin_test.py              # admin screens
python3 scripts/check_no_secrets.py web          # secret scan
```
