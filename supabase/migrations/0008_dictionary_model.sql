-- =============================================================================
-- 0008  Dictionary model (Stage 3A). Additive: nothing is dropped or renamed.
--
-- What this adds
--  1. categories (the 13 word classes of the specification, section 5.3), subcategories,
--     registers and regions as editable lists. Subcategories and registers start EMPTY:
--     no scheme is invented. Regions are pre-filled with the 24 governorates of Tunisia
--     (usual French spellings, editable); a custom label can always be typed instead.
--  2. entries gain category_id, subcategory_id, register_id, is_featured, sort_key.
--     The free-text part_of_speech stays. sort_key follows the alphabet order stored in
--     orthography_letters, so A-Z browsing uses the project alphabet, not the database collation.
--  3. translations accept other languages (language 'other' + language_name).
--  4. related_terms: free-text synonyms/antonyms/related terms with an optional link to an entry.
--  5. linguistic_origins: English added; other_language_name (required when origin is Other);
--     confidence level.
--  6. region_id (optional link to the regions list) on alternative spellings, pronunciations
--     and regional variations; the text label is kept so custom labels still work.
--  7. search_dictionary() and suggest_entries(). Search is STRICT: letters are never folded
--     (s does not match ṣ, t does not match ț). Suggestions are a separate function.
--  8. Backup export/import cover the new tables. Archives made before this migration still import.
--
-- Not in this migration: draft revisions of published words (planned as 0009, after review).
-- =============================================================================

-- ---------- Shared trigger tweaks --------------------------------------------
-- A sort-key rebuild must not look like an edit: it keeps updated_at and is not logged.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_setting('tunsi.resort', true) = 'on' then
    return new;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.log_revision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_new jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_entry uuid;
  v_record uuid;
begin
  if public.is_importing() then
    return coalesce(new, old);
  end if;

  if tg_op = 'UPDATE' and (v_old - 'updated_at' - 'sort_key') = (v_new - 'updated_at' - 'sort_key') then
    return new;
  end if;

  v_record := nullif(coalesce(v_row ->> 'id', v_row ->> 'source_id', v_row ->> 'research_note_id'), '')::uuid;
  v_entry  := case when tg_table_name = 'entries' then (v_row ->> 'id')::uuid
                   else nullif(v_row ->> 'entry_id', '')::uuid end;

  insert into public.revision_history (table_name, record_id, entry_id, operation, old_data, new_data, changed_by)
  values (tg_table_name, v_record, v_entry, tg_op, v_old, v_new, (select auth.uid()));

  return coalesce(new, old);
end;
$$;

-- ---------- Editable lists ---------------------------------------------------
create table public.categories (
  id         uuid primary key default gen_random_uuid(),
  key        text not null unique check (key ~ '^[a-z][a-z_]*$'),
  name       text not null unique check (length(btrim(name)) > 0),
  sort_order int  not null default 0,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.subcategories (
  id          uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.categories(id) on delete cascade,
  name        text not null check (length(btrim(name)) > 0),
  sort_order  int  not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (category_id, name),
  unique (id, category_id)
);
create table public.registers (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (length(btrim(name)) > 0),
  description text,
  sort_order  int  not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create table public.regions (
  id         uuid primary key default gen_random_uuid(),
  name       text not null unique check (length(btrim(name)) > 0),
  sort_order int  not null default 0,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger categories_updated_at    before update on public.categories    for each row execute function public.set_updated_at();
create trigger subcategories_updated_at before update on public.subcategories for each row execute function public.set_updated_at();
create trigger registers_updated_at     before update on public.registers     for each row execute function public.set_updated_at();
create trigger regions_updated_at       before update on public.regions       for each row execute function public.set_updated_at();

insert into public.categories (key, name, sort_order) values
  ('noun', 'Noun', 10),
  ('verb', 'Verb', 20),
  ('adjective', 'Adjective', 30),
  ('adverb', 'Adverb', 40),
  ('pronoun', 'Pronoun', 50),
  ('preposition', 'Preposition', 60),
  ('conjunction', 'Conjunction', 70),
  ('interjection', 'Interjection', 80),
  ('determiner', 'Determiner', 90),
  ('particle', 'Particle', 100),
  ('expression', 'Expression', 110),
  ('idiom', 'Idiom', 120),
  ('other', 'Other', 130)
on conflict do nothing;

insert into public.regions (name, sort_order) values
  ('Tunis', 10),
  ('Ariana', 20),
  ('Ben Arous', 30),
  ('Manouba', 40),
  ('Nabeul', 50),
  ('Zaghouan', 60),
  ('Bizerte', 70),
  ('Béja', 80),
  ('Jendouba', 90),
  ('Le Kef', 100),
  ('Siliana', 110),
  ('Sousse', 120),
  ('Monastir', 130),
  ('Mahdia', 140),
  ('Sfax', 150),
  ('Kairouan', 160),
  ('Kasserine', 170),
  ('Sidi Bouzid', 180),
  ('Gabès', 190),
  ('Médenine', 200),
  ('Tataouine', 210),
  ('Gafsa', 220),
  ('Tozeur', 230),
  ('Kébili', 240)
on conflict do nothing;

-- ---------- Entries ----------------------------------------------------------
alter table public.entries
  add column category_id    uuid references public.categories(id) on delete restrict,
  add column subcategory_id uuid,
  add column register_id    uuid references public.registers(id) on delete restrict,
  add column is_featured    boolean not null default false,
  add column sort_key       int[];
alter table public.entries add constraint entries_subcategory_needs_category
  check (subcategory_id is null or category_id is not null);
alter table public.entries add constraint entries_subcategory_fk
  foreign key (subcategory_id, category_id) references public.subcategories(id, category_id) on delete restrict;
create index entries_category_idx on public.entries (category_id);
create index entries_featured_idx on public.entries (is_featured) where is_featured;
create index entries_sort_key_idx on public.entries (sort_key);

-- Sort key = position of each character in the project alphabet (orthography_letters.sort_order).
-- A character that is not a letter of the alphabet sorts after every letter, by code point;
-- it is never dropped. Case is ignored for ordering only; the stored spelling is untouched.
create or replace function public.tunsi_sort_key(p_text text)
returns int[]
language sql
stable
set search_path = ''
as $$
  select coalesce(array_agg(coalesce(l.sort_order, 1000000 + ascii(t.c)) order by t.ord), '{}'::int[])
  from unnest(string_to_array(lower(normalize(coalesce(p_text, ''), NFC)), null)) with ordinality as t(c, ord)
  left join public.orthography_letters l on l.glyph = t.c
$$;

create or replace function public.entries_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.sort_key    := public.tunsi_sort_key(new.headword);
  new.is_featured := coalesce(new.is_featured, false);   -- archives made before this migration
  return new;
end;
$$;
create trigger entries_sort_key before insert or update on public.entries
  for each row execute function public.entries_before_write();

create or replace function public.rebuild_sort_keys()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform set_config('tunsi.resort', 'on', true);
  update public.entries set sort_key = public.tunsi_sort_key(headword)
   where sort_key is distinct from public.tunsi_sort_key(headword);
  perform set_config('tunsi.resort', 'off', true);
end;
$$;

create or replace function public.letters_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.rebuild_sort_keys();
  return null;
end;
$$;
create trigger orthography_letters_resort after insert or update or delete on public.orthography_letters
  for each statement execute function public.letters_changed();

-- Existing entries: compute the key, and link the category only where the old free text
-- matches a category name exactly (ignoring case). Nothing else about them changes.
select public.rebuild_sort_keys();
update public.entries e set category_id = c.id
  from public.categories c
 where e.category_id is null and e.part_of_speech is not null and lower(btrim(e.part_of_speech)) = lower(c.name);

-- ---------- Translations in other languages ----------------------------------
alter table public.translations drop constraint if exists translations_language_check;
alter table public.translations add column language_name text;
alter table public.translations add constraint translations_language_check
  check (language in ('en', 'fr', 'other'));
alter table public.translations add constraint translations_other_needs_name
  check ((language = 'other') = (nullif(btrim(coalesce(language_name, '')), '') is not null));

-- ---------- Free-text synonyms and antonyms ----------------------------------
create table public.related_terms (
  id              uuid primary key default gen_random_uuid(),
  entry_id        uuid not null references public.entries(id) on delete cascade,
  relation        text not null check (relation in ('synonym', 'antonym', 'related')),
  term            text not null check (length(btrim(term)) > 0),   -- Tunsi orthography
  linked_entry_id uuid references public.entries(id) on delete set null,
  notes           text,
  info_type       public.info_type not null default 'unverified',
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint related_terms_not_self check (linked_entry_id is null or linked_entry_id <> entry_id)
);
create unique index related_terms_unique_idx on public.related_terms (entry_id, relation, lower(term));
create index related_terms_entry_idx on public.related_terms (entry_id);
create index related_terms_trgm_idx  on public.related_terms using gin (lower(term) extensions.gin_trgm_ops);
create trigger related_terms_updated_at before update on public.related_terms
  for each row execute function public.set_updated_at();

-- ---------- Origins ----------------------------------------------------------
alter table public.linguistic_origins drop constraint if exists linguistic_origins_influence_check;
alter table public.linguistic_origins add constraint linguistic_origins_influence_check
  check (influence in ('arabic', 'amazigh', 'french', 'italian', 'turkish', 'spanish', 'english',
                       'maltese', 'other', 'unknown'));
alter table public.linguistic_origins
  add column other_language_name text,
  add column confidence text check (confidence is null or confidence in ('high', 'medium', 'low', 'unknown'));

create or replace function public.origins_check_other_name()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if coalesce(current_setting('tunsi.importing', true), '') = 'on' then
    return new;                                   -- restoring an archive: keep rows as they were
  end if;
  if new.influence = 'other' and nullif(btrim(coalesce(new.other_language_name, '')), '') is null then
    raise exception 'Name the language when the origin is Other.' using errcode = 'check_violation';
  end if;
  if new.influence <> 'other' and new.other_language_name is not null then
    raise exception 'A language name applies only when the origin is Other.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
create trigger origins_other_name before insert or update on public.linguistic_origins
  for each row execute function public.origins_check_other_name();

-- ---------- Regions on spellings, pronunciations, regional variants ----------
alter table public.alternative_spellings add column region_id uuid references public.regions(id) on delete set null;
alter table public.pronunciations        add column region_id uuid references public.regions(id) on delete set null;
alter table public.regional_variations   add column region_id uuid references public.regions(id) on delete set null;

create or replace function public.fill_region_label()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.region_id is not null and nullif(btrim(coalesce(new.region, '')), '') is null then
    select r.name into new.region from public.regions r where r.id = new.region_id;
  end if;
  return new;
end;
$$;
create trigger alt_spellings_region_label before insert or update on public.alternative_spellings
  for each row execute function public.fill_region_label();
create trigger pronunciations_region_label before insert or update on public.pronunciations
  for each row execute function public.fill_region_label();
create trigger regional_variations_region_label before insert or update on public.regional_variations
  for each row execute function public.fill_region_label();

-- ---------- Unicode NFC on the new text fields -------------------------------
create trigger categories_nfc       before insert or update on public.categories    for each row execute function public.normalize_nfc_columns('name');
create trigger subcategories_nfc    before insert or update on public.subcategories for each row execute function public.normalize_nfc_columns('name');
create trigger registers_nfc        before insert or update on public.registers     for each row execute function public.normalize_nfc_columns('name');
create trigger regions_nfc          before insert or update on public.regions       for each row execute function public.normalize_nfc_columns('name');
create trigger related_terms_nfc    before insert or update on public.related_terms for each row execute function public.normalize_nfc_columns('term');
create trigger translations_nfc     before insert or update on public.translations  for each row execute function public.normalize_nfc_columns('language_name');
create trigger origins_nfc          before insert or update on public.linguistic_origins for each row execute function public.normalize_nfc_columns('other_language_name');

-- ---------- Security: same pattern as every other table ----------------------
grant select on public.categories, public.subcategories, public.registers, public.regions, public.related_terms
  to anon, authenticated;
grant insert, update, delete on public.categories, public.subcategories, public.registers, public.regions, public.related_terms
  to authenticated;

alter table public.categories    enable row level security;
alter table public.subcategories enable row level security;
alter table public.registers     enable row level security;
alter table public.regions       enable row level security;
alter table public.related_terms enable row level security;

do $$
declare t text;
begin
  foreach t in array array['categories','subcategories','registers','regions','related_terms'] loop
    execute format(
      'create policy %I on public.%I for all to authenticated
         using ((select public.is_admin())) with check ((select public.is_admin()))', t || '_admin_all', t);
    execute format(
      'create trigger %I after insert or update or delete on public.%I
         for each row execute function public.log_revision()', t || '_revision', t);
  end loop;
end $$;

-- Lists (labels, not content) are readable by everyone; they hold no draft text.
create policy categories_public_read    on public.categories    for select to anon, authenticated using (true);
create policy subcategories_public_read on public.subcategories for select to anon, authenticated using (true);
create policy registers_public_read     on public.registers     for select to anon, authenticated using (true);
create policy regions_public_read       on public.regions       for select to anon, authenticated using (true);
-- A related term is public only with its published entry; if it links to another word,
-- that word must be published too (same rule as related_words).
create policy related_terms_public_read on public.related_terms for select to anon, authenticated
  using (public.entry_is_published(entry_id) and (linked_entry_id is null or public.entry_is_published(linked_entry_id)));

-- Trigger functions never need EXECUTE for the API roles (pattern of migration 0005).
revoke all on function public.entries_before_write()       from public, anon, authenticated;
revoke all on function public.rebuild_sort_keys()          from public, anon, authenticated;
revoke all on function public.letters_changed()            from public, anon, authenticated;
revoke all on function public.origins_check_other_name()   from public, anon, authenticated;
revoke all on function public.fill_region_label()          from public, anon, authenticated;
revoke all on function public.tunsi_sort_key(text)         from public, anon, authenticated;

-- ---------- Search (strict: letters are never folded) ------------------------
create or replace function public.search_dictionary(
  p_query           text,
  p_category        uuid default null,
  p_research_status public.research_status default null,
  p_limit           int  default 20,
  p_offset          int  default 0
)
returns table (
  id              uuid,
  headword        text,
  category_id     uuid,
  research_status public.research_status,
  matched_form    text,
  matched_kind    text,
  match_rank      int
)
language sql
stable
set search_path = public, extensions
as $$
  with q as (
    select lower(btrim(normalize(p_query, NFC))) as raw,
           replace(replace(replace(lower(btrim(normalize(p_query, NFC))), '\', '\\'), '%', '\%'), '_', '\_') as pat
  ),
  hits as (
    select e.id, e.headword as form, 'headword'::text as kind,
           case when lower(e.headword) = q.raw then 1 when lower(e.headword) like q.pat || '%' then 2 else 3 end as rnk
      from public.entries e, q where lower(e.headword) like '%' || q.pat || '%'
    union all
    select s.entry_id, s.spelling, 'alternative_spelling', 4
      from public.alternative_spellings s, q where lower(s.spelling) like '%' || q.pat || '%'
    union all
    select t.entry_id, t.term, 'related_term', 5
      from public.related_terms t, q where lower(t.term) like '%' || q.pat || '%'
    union all
    select r.entry_id, o.headword, 'related_word', 5
      from public.related_words r join public.entries o on o.id = r.related_entry_id, q
     where lower(o.headword) like '%' || q.pat || '%'
    union all
    select tr.entry_id, left(tr.text, 160), 'translation', 6
      from public.translations tr, q where tr.example_id is null and lower(tr.text) like '%' || q.pat || '%'
    union all
    select d.entry_id, left(d.definition, 160), 'definition', 7
      from public.definitions d, q where lower(d.definition) like '%' || q.pat || '%'
  ),
  best as (
    select distinct on (h.id) h.id, h.form, h.kind, h.rnk from hits h order by h.id, h.rnk, h.form
  )
  select e.id, e.headword, e.category_id, e.research_status, b.form, b.kind, b.rnk
    from best b join public.entries e on e.id = b.id cross join q
   where length(q.raw) > 0
     and (p_category is null or e.category_id = p_category)
     and (p_research_status is null or e.research_status = p_research_status)
   order by b.rnk, e.sort_key, e.headword
   limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
$$;

-- Near spellings, for a separate "Did you mean" line. The caller shows these only when the
-- strict search found nothing, and never mixes them into exact results.
create or replace function public.suggest_entries(p_query text, p_limit int default 5)
returns table (id uuid, headword text, suggested_form text, similarity real)
language sql
stable
set search_path = public, extensions
as $$
  with q as (select lower(btrim(normalize(p_query, NFC))) as raw),
  c as (
    select e.id, e.headword, e.headword as form, extensions.similarity(lower(e.headword), q.raw) as sim
      from public.entries e, q where length(q.raw) >= 3 and lower(e.headword) operator(extensions.%) q.raw
    union all
    select s.entry_id, e.headword, s.spelling, extensions.similarity(lower(s.spelling), q.raw)
      from public.alternative_spellings s join public.entries e on e.id = s.entry_id, q
     where length(q.raw) >= 3 and lower(s.spelling) operator(extensions.%) q.raw
  ),
  best as (select distinct on (c.id) c.id, c.headword, c.form, c.sim from c order by c.id, c.sim desc)
  select b.id, b.headword, b.form, b.sim from best b
   order by b.sim desc, b.headword
   limit least(greatest(p_limit, 1), 20);
$$;

grant execute on function public.search_dictionary(text, uuid, public.research_status, int, int) to anon, authenticated;
grant execute on function public.suggest_entries(text, int) to anon, authenticated;

-- ---------- Backup: export / import include the new tables --------------------
create or replace function public.admin_export_archive()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tables constant text[] := array[
    'categories','subcategories','registers','regions',
    'sources','source_private_notes','entries','alternative_spellings','definitions','examples',
    'translations','pronunciations','linguistic_origins','regional_variations','related_words','related_terms',
    'entry_source_claims','orthography_letters','orthography_rules','research_notes',
    'research_note_sources','revision_history'];
  t text;
  v_rows jsonb;
  v_tbl jsonb := '{}'::jsonb;
  v_counts jsonb := '{}'::jsonb;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;

  foreach t in array v_tables loop
    execute format(
      'select coalesce(jsonb_agg(to_jsonb(x) order by %s), ''[]''::jsonb) from public.%I x',
      case when t = 'revision_history' then 'x.id' else 'to_jsonb(x)::text' end, t)
      into v_rows;
    v_tbl    := v_tbl    || jsonb_build_object(t, v_rows);
    v_counts := v_counts || jsonb_build_object(t, jsonb_array_length(v_rows));
  end loop;

  return jsonb_build_object(
    'format', 'tunsi-archive',
    'version', 1,
    'exported_at', now(),
    'counts', v_counts,
    'tables', v_tbl
  );
end;
$$;

create or replace function public.admin_import_archive(
  p_payload jsonb,
  p_mode    text    default 'insert_only',
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- Dependency order: parents before children.
  v_tables constant text[] := array[
    'categories','subcategories','registers','regions',
    'sources','source_private_notes','entries','alternative_spellings','definitions','examples',
    'translations','pronunciations','linguistic_origins','regional_variations','related_words','related_terms',
    'entry_source_claims','orthography_letters','orthography_rules','research_notes',
    'research_note_sources','revision_history'];
  t        text;
  v_k      text;
  v_rows   jsonb;
  v_n      int;
  v_present bigint;
  v_ins    bigint;
  v_upd    bigint;
  v_total  bigint;
  v_pk     text[];
  v_cond   text;
  v_pkcols text;
  v_sets   text;
  v_report jsonb := '{}'::jsonb;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('insert_only', 'overwrite') then
    raise exception 'invalid mode: %', p_mode using errcode = '22023';
  end if;

  -- ---- 1. Structural validation (before touching any data) ----
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'archive must be a JSON object' using errcode = '22023';
  end if;
  if p_payload ->> 'format' is distinct from 'tunsi-archive' then
    raise exception 'not a Tunsi archive (format field missing or wrong)' using errcode = '22023';
  end if;
  if p_payload ->> 'version' is distinct from '1' then
    raise exception 'unsupported archive version: %', coalesce(p_payload ->> 'version', 'none') using errcode = '22023';
  end if;
  if jsonb_typeof(p_payload -> 'tables') is distinct from 'object' then
    raise exception 'archive has no "tables" object' using errcode = '22023';
  end if;

  select k into v_k from jsonb_object_keys(p_payload -> 'tables') k where k <> all (v_tables) limit 1;
  if found then
    raise exception 'unknown or forbidden table in archive: %', v_k using errcode = '22023';
  end if;

  foreach t in array v_tables loop
    v_rows := coalesce(p_payload -> 'tables' -> t, '[]'::jsonb);
    if jsonb_typeof(v_rows) <> 'array' then
      raise exception 'table % must be an array', t using errcode = '22023';
    end if;
    if exists (select 1 from jsonb_array_elements(v_rows) e where jsonb_typeof(e) <> 'object') then
      raise exception 'table % contains a row that is not an object', t using errcode = '22023';
    end if;
    select k into v_k
      from jsonb_array_elements(v_rows) e, jsonb_object_keys(e) k
     where k not in (select c.column_name::text from information_schema.columns c
                      where c.table_schema = 'public' and c.table_name = t)
     limit 1;
    if found then
      raise exception 'unknown column "%" in table %', v_k, t using errcode = '22023';
    end if;
  end loop;

  -- ---- 2. Import (real inserts; rolled back afterwards on a dry run) ----
  begin
    perform set_config('tunsi.importing', 'on', true);

    foreach t in array v_tables loop
      v_rows := coalesce(p_payload -> 'tables' -> t, '[]'::jsonb);
      v_n := jsonb_array_length(v_rows);
      v_pk := case t
                when 'source_private_notes' then array['source_id']
                when 'research_note_sources' then array['research_note_id', 'source_id']
                else array['id'] end;
      v_cond   := (select string_agg(format('e.%1$I = r.%1$I', c), ' and ') from unnest(v_pk) c);
      v_pkcols := (select string_agg(format('%I', c), ', ') from unnest(v_pk) c);

      execute format(
        'select count(*) from jsonb_populate_recordset(null::public.%I, $1) r
          where exists (select 1 from public.%I e where %s)', t, t, v_cond)
        into v_present using v_rows;

      v_upd := 0;
      if t = 'revision_history' then
        -- History is append-only: never overwritten.
        execute 'insert into public.revision_history overriding system value
                 select * from jsonb_populate_recordset(null::public.revision_history, $1)
                 on conflict do nothing' using v_rows;
        get diagnostics v_ins = row_count;
        if not p_dry_run then
          perform setval(pg_get_serial_sequence('public.revision_history', 'id'),
                         greatest((select coalesce(max(id), 1) from public.revision_history), 1));
        end if;
      elsif p_mode = 'overwrite' then
        v_sets := (select string_agg(format('%1$I = excluded.%1$I', c.column_name), ', ')
                     from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = t and c.column_name <> all (v_pk));
        execute format(
          'insert into public.%I select * from jsonb_populate_recordset(null::public.%I, $1)
           on conflict (%s) do update set %s', t, t, v_pkcols, v_sets)
          using v_rows;
        get diagnostics v_total = row_count;
        v_upd := v_present;
        v_ins := v_total - v_present;
      else
        execute format(
          'insert into public.%I select * from jsonb_populate_recordset(null::public.%I, $1)
           on conflict do nothing', t, t)
          using v_rows;
        get diagnostics v_ins = row_count;
      end if;

      v_report := v_report || jsonb_build_object(t, jsonb_build_object(
        'in_file', v_n, 'already_present', v_present,
        'inserted', v_ins, 'updated', v_upd, 'skipped', v_n - v_ins - v_upd));
    end loop;

    if p_dry_run then
      raise exception 'dry run complete' using errcode = 'TDRY0';
    end if;
  exception
    when sqlstate 'TDRY0' then
      null;  -- expected: everything above is rolled back, v_report is kept
    when others then
      if p_dry_run then
        return jsonb_build_object('ok', false, 'dry_run', true, 'error', sqlerrm, 'sqlstate', sqlstate);
      end if;
      raise;  -- real import: abort and roll back the whole call
  end;

  perform set_config('tunsi.importing', 'off', true);
  return jsonb_build_object('ok', true, 'dry_run', p_dry_run, 'mode', p_mode, 'tables', v_report);
end;
$$;

revoke all on function public.admin_export_archive()                     from public, anon;
revoke all on function public.admin_import_archive(jsonb, text, boolean) from public, anon;
grant execute on function public.admin_export_archive()                     to authenticated;
grant execute on function public.admin_import_archive(jsonb, text, boolean) to authenticated;
