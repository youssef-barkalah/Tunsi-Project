-- =============================================================================
-- Tunsi Project - 0001_schema.sql
-- Core relational schema. No data is seeded: every row in this archive must be
-- entered by the administrator. RLS and grants live in 0002.
--
-- Orthography note: nothing here assumes a specific alphabet. Headwords are
-- free text. Normalisation/folding rules for custom letters are UNRESOLVED
-- until the established orthography draft is supplied (see docs/OPEN_QUESTIONS.md).
-- =============================================================================

create extension if not exists pgcrypto with schema extensions;
create extension if not exists pg_trgm  with schema extensions;

-- ---------- Enumerated types -------------------------------------------------

-- Draft -> published -> unpublished lifecycle. Only 'published' is public.
create type public.publication_status as enum ('draft', 'published', 'unpublished');

-- Spec section 4: exactly three research statuses.
create type public.research_status as enum ('verified', 'partially_verified', 'needs_research');

-- Spec section 4: the kinds of information the admin must be able to tell apart.
create type public.info_type as enum (
  'documented_fact',
  'regional_observation',
  'alternative_spelling',
  'historical_hypothesis',
  'unverified'
);

-- Spec section 3.04. Deliberately has NO 'ai_generated' value: AI is never a source.
create type public.source_type as enum (
  'dictionary', 'academic_publication', 'research_paper', 'book',
  'historical_document', 'linguistic_database', 'website', 'other'
);

create type public.reliability_level as enum ('high', 'medium', 'low', 'unassessed');

-- What part of an entry a source supports (a source may support one field only).
create type public.claim_field as enum (
  'headword', 'alternative_spelling', 'pronunciation', 'definition', 'example',
  'translation', 'part_of_speech', 'grammar', 'origin', 'etymology',
  'regional_variation', 'related_word', 'other'
);

create type public.support_level as enum ('supports', 'partially_supports', 'disputes');

create type public.resolution_status as enum ('established', 'unresolved');

-- ---------- Shared trigger: updated_at --------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------- Entries ----------------------------------------------------------

create table public.entries (
  id              uuid primary key default gen_random_uuid(),
  headword        text not null check (length(btrim(headword)) > 0),
  part_of_speech  text,
  grammatical_info jsonb not null default '{}'::jsonb,
  status          public.publication_status not null default 'draft',
  research_status public.research_status    not null default 'needs_research',
  confidence_note text,
  published_at    timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint entries_published_has_timestamp
    check (status <> 'published' or published_at is not null)
);
create index entries_status_idx       on public.entries (status);
create index entries_headword_trgm_idx on public.entries using gin (lower(headword) extensions.gin_trgm_ops);
create index entries_published_at_idx on public.entries (published_at desc) where status = 'published';
create trigger entries_updated_at before update on public.entries
  for each row execute function public.set_updated_at();

-- Maintain published_at automatically on status changes.
create or replace function public.entries_manage_published_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'published' and (tg_op = 'INSERT' or old.status is distinct from 'published') then
    new.published_at := coalesce(new.published_at, now());
  end if;
  return new;
end;
$$;
create trigger entries_published_at_trg before insert or update on public.entries
  for each row execute function public.entries_manage_published_at();

-- ---------- Entry child tables ----------------------------------------------
-- Visibility of every child row follows its parent entry (see 0002 policies).

create table public.alternative_spellings (
  id         uuid primary key default gen_random_uuid(),
  entry_id   uuid not null references public.entries(id) on delete cascade,
  spelling   text not null check (length(btrim(spelling)) > 0),
  kind       text not null default 'alternative'
             check (kind in ('alternative', 'regional', 'historical', 'other')),
  region     text,
  notes      text,
  info_type  public.info_type not null default 'alternative_spelling',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (entry_id, spelling)
);
create index alt_spellings_entry_idx on public.alternative_spellings (entry_id);
create index alt_spellings_trgm_idx  on public.alternative_spellings using gin (lower(spelling) extensions.gin_trgm_ops);
create trigger alt_spellings_updated_at before update on public.alternative_spellings
  for each row execute function public.set_updated_at();

create table public.definitions (
  id            uuid primary key default gen_random_uuid(),
  entry_id      uuid not null references public.entries(id) on delete cascade,
  sense_number  int not null default 1 check (sense_number > 0),
  language      text not null default 'en' check (language in ('en', 'fr')),
  definition    text not null check (length(btrim(definition)) > 0),
  usage_notes   text,                 -- meaning and contextual usage
  info_type     public.info_type not null default 'unverified',
  confidence_note text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (entry_id, sense_number, language)
);
create index definitions_entry_idx on public.definitions (entry_id);
create trigger definitions_updated_at before update on public.definitions
  for each row execute function public.set_updated_at();

create table public.examples (
  id            uuid primary key default gen_random_uuid(),
  entry_id      uuid not null references public.entries(id) on delete cascade,
  definition_id uuid references public.definitions(id) on delete set null,
  sentence      text not null check (length(btrim(sentence)) > 0),  -- in Tounsi orthography
  info_type     public.info_type not null default 'unverified',
  notes         text,
  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index examples_entry_idx on public.examples (entry_id);
create trigger examples_updated_at before update on public.examples
  for each row execute function public.set_updated_at();

-- English / French translations of an entry or of one example sentence.
create table public.translations (
  id          uuid primary key default gen_random_uuid(),
  entry_id    uuid not null references public.entries(id) on delete cascade,
  example_id  uuid references public.examples(id) on delete cascade,  -- null = translation of the headword
  language    text not null check (language in ('en', 'fr')),
  text        text not null check (length(btrim(text)) > 0),
  info_type   public.info_type not null default 'unverified',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index translations_entry_idx on public.translations (entry_id);
create trigger translations_updated_at before update on public.translations
  for each row execute function public.set_updated_at();

create table public.pronunciations (
  id          uuid primary key default gen_random_uuid(),
  entry_id    uuid not null references public.entries(id) on delete cascade,
  ipa         text,
  region      text,
  audio_url   text check (audio_url is null or audio_url ~* '^https://'),
  notes       text,
  info_type   public.info_type not null default 'unverified',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint pronunciations_has_content check (ipa is not null or audio_url is not null)
);
create index pronunciations_entry_idx on public.pronunciations (entry_id);
create trigger pronunciations_updated_at before update on public.pronunciations
  for each row execute function public.set_updated_at();

create table public.linguistic_origins (
  id              uuid primary key default gen_random_uuid(),
  entry_id        uuid not null references public.entries(id) on delete cascade,
  influence       text not null
                  check (influence in ('arabic', 'amazigh', 'french', 'italian', 'turkish',
                                       'spanish', 'maltese', 'other', 'unknown')),
  source_language text,
  source_form     text,
  etymology       text,               -- etymological account
  historical_note text,               -- historical origin / evolution
  info_type       public.info_type not null default 'historical_hypothesis',
  confidence_note text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index origins_entry_idx on public.linguistic_origins (entry_id);
create trigger origins_updated_at before update on public.linguistic_origins
  for each row execute function public.set_updated_at();

create table public.regional_variations (
  id          uuid primary key default gen_random_uuid(),
  entry_id    uuid not null references public.entries(id) on delete cascade,
  region      text not null check (length(btrim(region)) > 0),
  form        text not null check (length(btrim(form)) > 0),
  ipa         text,
  notes       text,
  info_type   public.info_type not null default 'regional_observation',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index regional_entry_idx on public.regional_variations (entry_id);
create trigger regional_updated_at before update on public.regional_variations
  for each row execute function public.set_updated_at();

create table public.related_words (
  id               uuid primary key default gen_random_uuid(),
  entry_id         uuid not null references public.entries(id) on delete cascade,
  related_entry_id uuid not null references public.entries(id) on delete cascade,
  relation         text not null check (relation in ('related', 'synonym', 'antonym', 'derived_from', 'variant_of')),
  created_at       timestamptz not null default now(),
  constraint related_not_self check (entry_id <> related_entry_id),
  unique (entry_id, related_entry_id, relation)
);
create index related_entry_idx   on public.related_words (entry_id);
create index related_related_idx on public.related_words (related_entry_id);

-- ---------- Sources & claim-level references --------------------------------

create table public.sources (
  id                uuid primary key default gen_random_uuid(),
  title             text not null check (length(btrim(title)) > 0),
  author            text,              -- author or institution
  publication_date  text,              -- free text: may be a year, a range, or unknown
  source_type       public.source_type not null,
  url               text check (url is null or url ~* '^https?://'),   -- blocks javascript:/data: URLs
  description       text,
  access_date       date,
  reliability       public.reliability_level not null default 'unassessed',
  is_published      boolean not null default false,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index sources_published_idx on public.sources (is_published);
create trigger sources_updated_at before update on public.sources
  for each row execute function public.set_updated_at();

-- Private working notes about a source (spec: "research notes"). Kept in a
-- separate table so they can never leak through the public sources endpoint.
create table public.source_private_notes (
  source_id  uuid primary key references public.sources(id) on delete cascade,
  notes      text not null default '',
  updated_at timestamptz not null default now()
);
create trigger source_private_notes_updated_at before update on public.source_private_notes
  for each row execute function public.set_updated_at();

-- A source supports ONE field of ONE entry (optionally one specific child row).
create table public.entry_source_claims (
  id            uuid primary key default gen_random_uuid(),
  entry_id      uuid not null references public.entries(id) on delete cascade,
  source_id     uuid not null references public.sources(id) on delete restrict,
  field         public.claim_field not null,
  target_table  text check (target_table in ('alternative_spellings', 'definitions', 'examples',
                  'translations', 'pronunciations', 'linguistic_origins', 'regional_variations', 'related_words')),
  target_id     uuid,
  support       public.support_level not null default 'supports',
  locator       text,                  -- page, section, entry number, etc.
  note          text,
  created_at    timestamptz not null default now(),
  constraint claim_target_pair check ((target_table is null) = (target_id is null))
);
create index claims_entry_idx  on public.entry_source_claims (entry_id);
create index claims_source_idx on public.entry_source_claims (source_id);
create index claims_target_idx on public.entry_source_claims (target_table, target_id);

-- target_id is polymorphic, so a foreign key cannot guard it. This trigger does:
-- the referenced row must exist AND belong to the same entry.
create or replace function public.validate_claim_target()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  ok boolean;
begin
  if new.target_table is null then
    return new;
  end if;
  execute format('select exists (select 1 from public.%I where id = $1 and entry_id = $2)', new.target_table)
    into ok using new.target_id, new.entry_id;
  if not ok then
    raise exception 'claim target % % does not exist for entry %', new.target_table, new.target_id, new.entry_id
      using errcode = '23503';
  end if;
  return new;
end;
$$;
create trigger claims_validate_target before insert or update on public.entry_source_claims
  for each row execute function public.validate_claim_target();

-- ---------- Orthography ------------------------------------------------------
-- NOT seeded. The alphabet comes from the project's established draft.

create table public.orthography_letters (
  id            uuid primary key default gen_random_uuid(),
  glyph         text not null check (length(btrim(glyph)) > 0),
  uppercase     text,
  name          text,
  kind          text not null default 'other'
                check (kind in ('vowel', 'consonant', 'custom', 'digraph', 'other')),
  ipa_values    text[] not null default '{}',
  description   text,
  examples      jsonb not null default '[]'::jsonb,
  resolution    public.resolution_status not null default 'unresolved',
  status        public.publication_status not null default 'draft',
  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (glyph)
);
create trigger orthography_letters_updated_at before update on public.orthography_letters
  for each row execute function public.set_updated_at();

create table public.orthography_rules (
  id          uuid primary key default gen_random_uuid(),
  category    text not null
              check (category in ('spelling', 'gemination', 'punctuation', 'capitalization',
                                  'loanwords', 'alternative_spellings', 'pronunciation', 'other')),
  title       text not null check (length(btrim(title)) > 0),
  body        text not null default '',
  examples    jsonb not null default '[]'::jsonb,
  resolution  public.resolution_status not null default 'unresolved',
  status      public.publication_status not null default 'draft',
  sort_order  int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create trigger orthography_rules_updated_at before update on public.orthography_rules
  for each row execute function public.set_updated_at();

-- ---------- Research ---------------------------------------------------------
-- entry_id NOT NULL  => note attached to a word (private unless visibility = 'public')
-- entry_id NULL      => stand-alone research article for the Linguistic Research section

create table public.research_notes (
  id          uuid primary key default gen_random_uuid(),
  entry_id    uuid references public.entries(id) on delete cascade,
  topic       text check (topic is null or topic in ('arabic_roots', 'amazigh', 'french', 'italian', 'turkish',
                'other_influence', 'word_evolution', 'regional_differences', 'historical_usage', 'sound_meaning_change')),
  title       text not null check (length(btrim(title)) > 0),
  body        text not null default '',
  info_type   public.info_type not null default 'unverified',
  visibility  text not null default 'private' check (visibility in ('private', 'public')),
  status      public.publication_status not null default 'draft',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index research_entry_idx on public.research_notes (entry_id);
create trigger research_updated_at before update on public.research_notes
  for each row execute function public.set_updated_at();

-- Allow sources to back a research note's claims too.
create table public.research_note_sources (
  research_note_id uuid not null references public.research_notes(id) on delete cascade,
  source_id        uuid not null references public.sources(id) on delete restrict,
  support          public.support_level not null default 'supports',
  locator          text,
  note             text,
  primary key (research_note_id, source_id)
);

-- ---------- Revision history -------------------------------------------------
-- Written only by triggers (0003). entry_id has NO foreign key so history
-- survives deletion of the entry.

create table public.revision_history (
  id          bigint generated always as identity primary key,
  table_name  text not null,
  record_id   uuid,
  entry_id    uuid,
  operation   text not null check (operation in ('INSERT', 'UPDATE', 'DELETE')),
  old_data    jsonb,
  new_data    jsonb,
  changed_by  uuid,
  changed_at  timestamptz not null default now()
);
create index revision_entry_idx  on public.revision_history (entry_id, changed_at desc);
create index revision_record_idx on public.revision_history (table_name, record_id, changed_at desc);

-- ---------- Admin singleton --------------------------------------------------

create table public.admin_user (
  singleton  boolean primary key default true check (singleton),  -- forces at most ONE row
  user_id    uuid not null unique references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
