# Tunsi Project

A public digital linguistic archive for documenting, preserving, researching and modernizing
Tunisian Arabic. Visitors read without an account; exactly one administrator manages the content.
Runs for **$0**: GitHub Pages + Supabase Free.

> It is a reference, not a language-learning app: no lessons, scores or flashcards.

## Status (2026-12-18)

| Part | State |
|---|---|
| Database schema, RLS, history, backup functions (migrations 0001–0005) | Done. **Applied to your Supabase project**; 67 live permission checks passed |
| Public site: home, dictionary + search, entry pages, orthography, research, sources, about | Built; tested in headless Chrome against a mock API |
| Admin: login, entries + all child records, claim-level sources, publishing, sources, orthography, research, history, backup/restore, account | Built; tested in headless Chrome against a mock API |
| PWA: manifest, icons, offline app shell | Built; offline shell tested in headless Chrome only |
| GitHub Pages workflow | Ran successfully (run #2, 2026-12-18). Site is live; see docs/TEST_REPORT.md for what was checked |
| Passkeys / Face ID | Optional and **experimental; not tested** (needs your iPhone) |
| Orthography content | **Phase 1 (branch, not live):** v0.3 letters and rules entered as written, all draft. See [docs/PHASE1_ORTHOGRAPHY.md](docs/PHASE1_ORTHOGRAPHY.md) |

Details and exact limits: [docs/TEST_REPORT.md](docs/TEST_REPORT.md).

## Start here

1. [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md): every manual step, with exact GitHub and Supabase settings
2. [docs/SECURITY_MODEL.md](docs/SECURITY_MODEL.md): who can do what, and how it is enforced
3. [docs/BACKUP_AND_RESTORE.md](docs/BACKUP_AND_RESTORE.md)
4. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/OPEN_QUESTIONS.md](docs/OPEN_QUESTIONS.md), [docs/TEST_REPORT.md](docs/TEST_REPORT.md)

## Folder structure

```
.github/workflows/pages.yml   publishes web/ to GitHub Pages (blocks secret keys)
docs/                         documentation
scripts/check_no_secrets.py   scans web/ for secret keys
supabase/
  migrations/0001..0005       schema, RLS, history/guards/search, backup RPCs, lock-down
  bootstrap/                  one-time admin registration TEMPLATE (manual)
  tests/                      SQL permission + backup tests, local runner
tests/browser/                headless-browser tests (mock API) + screenshots
web/                          the website (vanilla HTML/CSS/JS, no build step)
  index.html  sw.js  manifest.webmanifest
  css/  js/  js/views/  js/admin/  assets/
backups/                      your private exports (git-ignored; never commit)
```

## Technologies

HTML5, CSS3, vanilla JavaScript (ES modules), Supabase PostgreSQL + Auth, Row Level Security,
GitHub Pages, Web App Manifest + Service Worker. No frameworks, no build step, no paid services,
no third-party scripts or fonts.

## What works offline

The app shell (pages, styles, scripts, icons) opens offline once visited. **Archive content and the
admin area need an internet connection**: database responses are never cached, so offline use can
never show stale data as current or save changes that overwrite newer cloud data.

## Run the tests

```
bash supabase/tests/run_local.sh
python3 tests/browser/smoke_test.py
python3 tests/browser/admin_test.py
python3 scripts/check_no_secrets.py web
node tests/node/orthography_test.mjs
python3 -I tests/fonts/check_font_coverage.py
```

## Principles

Document before standardizing · preserve regional variation · never invent linguistic facts ·
separate documented facts from hypotheses · every claim traceable to the specific source that
supports it · AI-generated text is never a source and nothing is auto-verified.
