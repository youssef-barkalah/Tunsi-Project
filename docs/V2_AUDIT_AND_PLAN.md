# Tunsi Project v2: architecture audit and implementation plan

Status: **proposal for review. No code, database or deployment has been changed by this document.**
Written 2026-12-18 against the Master Specification (Tounsi, Latin-based orthography).

## 0. Blocking item: the official orthography document

The specification says the owner has already established an alphabet and conventions, and that
development must read that document first. **It has not been supplied to this project.**
`orthography_letters` and `orthography_rules` are empty. Until it arrives:

- No letter, pronunciation, spelling rule, search folding rule or example will be written by Claude.
- Stage 2 (linguistic foundation) cannot start. Stages 3 onward can be *designed* and their
  structure built, but no linguistic content can be entered or validated.

## 1. Current architecture (audited)

| Area | What exists today |
|---|---|
| Hosting | GitHub Pages serves `web/`; workflow `pages.yml` deploys on every push to `main` and on manual run. Run #2 succeeded 2026-12-18. |
| Frontend | Vanilla HTML/CSS/ES modules, no build step, about 2,200 lines of JS and 208 of CSS. Hash router. `h()` DOM builder (no innerHTML for data). Strict CSP. Service worker caches the app shell only. |
| Database | Supabase Free, project `tunsi-project`. 18 tables, RLS on all, migrations 0001 to 0005 applied. |
| Content tables | `entries`, `definitions`, `alternative_spellings`, `pronunciations`, `translations`, `examples`, `linguistic_origins`, `regional_variations`, `related_words`, `research_notes`, `sources`, `entry_source_claims` |
| Orthography tables | `orthography_letters`, `orthography_rules` (both empty; each item has `established` / `unresolved`) |
| Safety tables | `admin_user` (singleton), `revision_history` (append-only), `source_private_notes` |
| Access | Public reads published rows only. One administrator, enforced by `is_admin()` in every write policy. Sign-ups disabled by you. |
| Admin | Form-based dashboard: entries and child records, claim-level sources, publishing, sources, orthography, research, history, backup/restore (JSON, atomic, dry run). |
| Data | **0 entries, 0 sources.** One administrator, signed in once. Nothing to migrate or lose. |
| Tests | 59 + 44 SQL checks (local), 67 live permission checks, 37 + 27 browser checks (mock API). |

## 2. Gap analysis against the specification

| Spec item | State | Notes |
|---|---|---|
| Latin-only primary text, no Arabic script field | **Already true.** No Arabic-script column or RTL anywhere. | Keep it that way. |
| Spec section 3 visual identity (red, ivory, gold, olive, charcoal) | Not done. Current design is the earlier "futuristic glass" brief. | Mostly a token swap in `styles.css`; glass is reduced. Contrast to be measured. |
| Typography for Ħ Ṣ Ț Ğ Ɛ | Not verified. System fonts only. | See decision D4. |
| Nav of 9 sections | 5 exist (Dictionary, Orthography, Research, Sources, About). | Verbs, Grammar, Conjugation Rules, Documentation are new. 9 items do not fit a mobile bottom bar: needs a "More" menu. |
| Dictionary fields | Most exist. `related_words.relation` already supports synonym, antonym, related, derived_from, variant_of (links to other entries only). Origins already allow Arabic, Amazigh, French, Italian, Turkish, Spanish, Maltese, Other, Unknown. Missing: configurable categories and subcategories (`part_of_speech` is free text today), **English** as an origin option, a dedicated "Other language name" field (today `source_language` is the closest column; to confirm), synonyms for words not yet in the dictionary, register/context, origin confidence level as its own field. | Additive migration. |
| Search | Case-insensitive substring over headwords and alternative spellings. Does **not** strip diacritics, so S and Ṣ stay distinct (good). | Add: English and French meaning search, synonyms, conjugated forms, related words, typo suggestions. |
| Verbs, pronouns, tenses, patterns, conjugation engine, segmentation, colour morphology | Not built. | Largest new area. Section 4. |
| Grammar and documentation articles | Not built (`research_notes` is the nearest). | New tables. |
| Rules Manager with versions and "show dependents" | Orthography rules exist, unversioned. | Add versioning and dependency lookup. |
| Review Center | Not built. Overview counts exist. | Mostly queries over existing status fields plus new ones. |
| AI linguistic assistant | Not built. | **Conflicts with $0 and no-secrets rules. Decision D2.** |
| Tunsi Studio (rename and rework of admin) | Admin exists. | Rework in place, no rebuild. |

## 3. Things in the new spec that conflict with earlier instructions

These need your answer before I build them. Nothing is assumed.

- **D1. Name and wording.** The site currently says "Tunisian Arabic" and "not a language course".
  The new spec calls the language **Tounsi** and says visitors may be learning it. I propose
  rewording public copy to the new identity and keeping "reference, not lessons/flashcards" unless you
  say otherwise.
- **D2. AI assistant.** A live AI feature needs a paid-by-usage API key. A key cannot live in the
  frontend, and storing it server-side (Edge Function secret) means billing risk and a credential I
  must never see. Options:
  - **A (recommended, $0):** an *AI suggestions inbox*. Studio generates a structured prompt that
    includes the official orthography; you run it in any AI tool yourself and paste the answer back;
    it is stored as `ai_suggestions` (admin only, labelled AI-generated, never a source, never
    auto-applied). No key, no cost.
  - **B:** a live Edge Function calling an API. Needs a paid key. Violates the $0 rule, so I will not
    build it unless you explicitly lift that rule.
- **D3. "Do not deploy automatically."** Today every push to `main` deploys. Proposal: all work goes on
  branches and PRs (branches never deploy); `main` changes only when you merge; and I change the
  workflow to **manual run only**, so even a merge does not publish until you press Run workflow.
- **D4. Fonts.** Reliable Ɛ, Ṣ, Ț, Ğ, Ħ needs a font that includes them. System fonts usually do but
  I cannot test iPhone from here. Free, open-licence option: bundle a subset of an OFL font
  (for example Noto Serif and Noto Sans). The sandbox cannot download files, so you would need to
  place the font files in `web/fonts/`. Otherwise I use system stacks and you check iPhone Safari.
- **D5. Existing guard "no auto-verification".** Kept. Generated conjugations are always draft until
  you publish them, as the spec requires.

## 4. Proposed data model (additive; migrations 0006 onward)

Nothing existing is dropped or renamed. All new tables follow the current pattern: RLS on, public
reads only published rows, every write needs `is_admin()`, changes logged by the existing history trigger.

- **Dictionary:** `categories` (configurable word classes), `subcategories`, `entries.register`,
  `entries.category_id` (the existing `part_of_speech` text stays), `linguistic_origins` extended with
  English, an "Other language name" field and a confidence level. Existing `related_words` is kept for
  synonyms and antonyms between entries; a small free-text synonym table is added for words not yet in
  the dictionary.
- **Verbs:** `verbs` (links to `entries`; classification, pattern, regular/irregular),
  `pronoun_inventory` (admin-defined persons, never pre-filled), `tense_definitions`,
  `conjugation_patterns`, `pattern_versions`, `conjugation_rules` (prefix, suffix, stem change, vowel
  change, negation, override), `conjugated_forms` (stored form **and** the rule ids that produced it,
  status draft/reviewed/published), `form_segments` (prefix / stem / suffix / transformation / unchanged).
- **Morphology colours:** `segment_types` (label, colour, description; admin-configurable; not tied to
  grammatical rules).
- **Rules and docs:** `rule_versions` for orthography and grammar rules, view `rule_dependents`,
  `articles` and `article_sections` (grammar and documentation, with examples, related rules and
  entries, sources, publication status).
- **Review and AI:** `review_flags` (missing source, missing translation, possible duplicate,
  unverified origin, rule conflict) and `ai_suggestions` (admin only).
- **Search:** `pg_trgm` for typo suggestions; a read-only `search_index` function over headwords,
  alternative spellings, translations, synonyms and conjugated forms. Folding rules stay empty until the
  alphabet document exists. Original admin spelling is never altered.

## 5. Conjugation engine design

- A **pure JavaScript module with no DOM or network access**, so it runs in Node tests and in Studio.
- Input: a verb stem, an assigned pattern, a pronoun inventory entry, a tense. Output: the form, its
  segments, and the ids of the rules applied.
- Supports prefixes, suffixes, stem and vowel changes, negation, irregular verbs, multiple patterns and
  manual overrides (an override is recorded as an override, not as a rule result).
- It contains **no Tounsi data**. Patterns and pronouns are entered by you. I will test the engine with
  clearly fake placeholder rules (for example made-up letters), never with real-looking Tounsi.
- Generated forms are saved as drafts for review. They are never published automatically.
- Colour is never the only signal: each segment also gets a text label and pattern.

## 6. Security assessment

- The model stays the same: public read of published rows, one administrator enforced in the database.
- New tables get the same RLS pattern plus the same default-deny grants; new functions follow migration
  0005's lock-down; I re-run the live advisor after every migration.
- `ai_suggestions` and `review_flags` are admin only. AI text is stored with a fixed `info_type`
  that can never be a source.
- Open item from earlier: the database password you pasted in chat should be reset. Sign-ups are
  confirmed off (the live auth settings report `disable_signup: true`, checked 2026-12-18).
- No service-role key, DB password or AI key enters the repo or frontend.

## 7. Pages

New: Home (reworked), Verbs list, Verb page, Alphabet letter pages, Grammar index, Conjugation Rules,
Documentation articles, Tunsi Studio screens (Word Builder, Verb Manager, Rules Manager, Review Center,
AI inbox). Modified: Dictionary list and entry page, Orthography, Research and Sources, About,
navigation, design tokens, search.

## 8. Migration plan

1. Each stage is one branch and one PR; migrations are numbered files in the repo.
2. New migrations are applied to the live database only after you approve the PR.
3. Every migration is first run against the local throw-away Postgres with the full existing suites,
   then applied live, then followed by the live permission test and the advisor.
4. Because the database is empty, there is no data-conversion risk.

## 9. Testing plan

Existing suites must stay green after every stage. New:
- Alphabet integrity and special-character round trip (Ħ Ṣ Ț Ğ Ɛ stored and returned unchanged).
- Search: case-insensitive, S versus Ṣ distinct, alternative spelling, English and French meaning.
- Engine: generation, segmentation, irregulars, overrides, negation, rule versioning (fake rules only).
- Database permissions for every new table (anon, non-admin, admin).
- Mobile layout and accessibility checks in headless Chrome. **iPhone Safari and screen readers
  remain manual checks by you.**

## 10. Implementation stages (matches the specification's order)

1. **Audit and preservation:** this document. Awaiting your decisions D1 to D4 and the orthography document.
2. **Linguistic foundation:** enter and structure the alphabet and rules from your document; rule
   versioning; search folding agreed with you.
3. **Dictionary:** categories, synonyms and antonyms, origins, public page improvements, new search.
4. **Verbs:** verb manager, pronoun inventory, patterns, engine, segmentation, colour legend.
5. **Grammar and research:** articles, source workflow, verification workflow.
6. **Tunsi Studio:** Word Builder, Rules Manager, Review Center, AI inbox (per D2).
7. **Refinement:** visual identity, mobile, accessibility, performance, security re-test.

Visual redesign is deliberately **not** first: the specification says not to skip the linguistic
foundation for it.

## 11. What I need from you

1. The official orthography document (blocking for Stage 2).
2. Answers to D1 to D4 (a one-line answer each is enough).
3. Approval to start Stage 2 on a new branch once the document is here.
