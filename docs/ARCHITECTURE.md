# Architecture

```
iPhone / iPad / Windows browser
        |  HTTPS
        v
GitHub Pages (static: HTML, CSS, vanilla JS, PWA)         [Phase 1+]
        |  supabase-js, publishable key only
        v
Supabase (Free)                                           [schema done]
  Auth (admin sign-in; passkeys experimental)             [Phase 3]
  PostgreSQL + RLS  <-- all authorization happens here
```

## Project layout

See the folder tree in the README. Frontend modules: `web/js/app.js` (boot + routes),
`api.js` (PostgREST client), `auth.js` (session, passkey hook), `router.js`, `ui.js` (labels, citations),
`views/` (public pages), `admin/` (dashboard, loaded only when `#/admin` is opened).

## Data model

```
entries (status: draft|published|unpublished, research_status)
 |-- alternative_spellings
 |-- definitions --< examples --< translations
 |-- pronunciations
 |-- linguistic_origins
 |-- regional_variations
 |-- related_words (entry <-> entry)
 |-- entry_source_claims >-- sources --- source_private_notes
 |        (entry + field [+ one specific child row] <-> source)
research_notes (entry-level, or stand-alone article) --< research_note_sources >-- sources
orthography_letters, orthography_rules   (empty; await your draft)
revision_history                          (trigger-written, append-only)
admin_user                                (singleton)
admin_export_archive / admin_import_archive / admin_overview   (admin-only functions)
```

Each claim-bearing row carries `info_type`
(documented fact / regional observation / alternative spelling / historical
hypothesis / unverified). `entry_source_claims.field` says which field a source
supports, so one source never silently "verifies" a whole entry.

## Technical decisions

- **RLS + default-deny grants** rather than an API layer: no server to host, so
  it stays at $0 and the policy is the single source of truth.
- **Separate admin table** instead of trusting a JWT claim or email, so the
  admin identity cannot be edited by the user and is limited to one row.
- **SECURITY DEFINER helpers with empty `search_path`** avoid RLS recursion and
  search-path hijacking.
- **`search_entries()` is SECURITY INVOKER**, so RLS filters its results too.
- **No seed data.** Archive content must come from you, with sources.

## Zero-cost checklist

| Item | Plan | Billing risk |
|---|---|---|
| Hosting | GitHub Pages, free `github.io` URL | none |
| Database/Auth | Supabase **Free** plan; never click Upgrade; add no card | none if no card |
| Domain | `github.io` subdomain | none |
| AI APIs | not used | none |
| Pausing | keep activity + manual JSON backups | data availability, not cost |

## Phase status (2026-12-18)

| Phase | State |
|---|---|
| 1 Foundation: schema, frontend shell, Supabase connection | Done (schema live; site configured) |
| 2 Public dictionary: browse, search, entry pages, references | Built; mock-API tested |
| 3 Administration: auth, dashboard, CRUD, publishing | Built; mock-API tested; real login untested |
| 4 Linguistic documentation: orthography, research, regional variations, alternative spellings, sources | Built; orthography content pending your draft |
| 5 Security and recovery: RLS, permission tests, history, JSON import/export, docs | Done; verified live (67/67) |
| 6 PWA and deployment: manifest, service worker, Pages workflow | Built; deployment and device testing pending |
