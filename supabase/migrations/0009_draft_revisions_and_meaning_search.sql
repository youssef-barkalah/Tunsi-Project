-- =============================================================================
-- Tunsi Project - migration 0009 (Stage 3A): draft revisions + meaning search
-- NOT applied to any live database. Needs 0008.
--
-- 1. Draft revisions: an edit to a PUBLISHED word is saved as a draft revision.
--    The public word changes only when the administrator publishes the revision.
--    The rule is enforced by database triggers, not by the editor.
-- 2. Accent-insensitive search of English and French MEANING text only.
--    Tunsi headwords, spellings, related terms and examples stay strict.
--
-- Security design (see docs/DRAFT_REVISIONS_DESIGN.md): there is NO setting, flag or
-- header that switches the guard off. The guard looks at the database role that runs
-- the statement. API roles (anon, authenticated, service_role, ...) are always guarded.
-- Only code running as the owner role (the publish function, the restore function,
-- foreign-key actions, the SQL editor) passes, and an API caller can reach the owner
-- role only through the administrator-gated functions below.
-- =============================================================================

-- ---------- 1. Meaning search: fold accents of English/French text only ------
-- Deliberately a short explicit list, NOT the unaccent extension: letters of the
-- Tunsi alphabet (ṣ ț ħ ğ ɛ ...) are never in it, so they can never be folded, even
-- when a Tunsi word is quoted inside an English or French definition.
create or replace function public.fold_meaning(p_text text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select replace(replace(
           translate(lower(normalize(p_text, NFC)),
                     'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
                     'aaaaaaceeeeiiiinooooouuuuyy'),
           'œ', 'oe'), 'æ', 'ae');
$$;
grant execute on function public.fold_meaning(text) to anon, authenticated;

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
           replace(replace(replace(lower(btrim(normalize(p_query, NFC))), '\', '\\'), '%', '\%'), '_', '\_') as pat,
           replace(replace(replace(public.fold_meaning(btrim(p_query)), '\', '\\'), '%', '\%'), '_', '\_') as fpat
  ),
  hits as (
    -- Tunsi text: strict (lower-case and NFC only, no letter is ever folded)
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
    -- Meaning text: English and French are accent-insensitive; any other language stays strict
    select tr.entry_id, left(tr.text, 160), 'translation', 6
      from public.translations tr, q
     where tr.example_id is null
       and ((tr.language in ('en', 'fr') and public.fold_meaning(tr.text) like '%' || q.fpat || '%')
         or (tr.language not in ('en', 'fr') and lower(tr.text) like '%' || q.pat || '%'))
    union all
    select d.entry_id, left(d.definition, 160), 'definition', 7
      from public.definitions d, q where public.fold_meaning(d.definition) like '%' || q.fpat || '%'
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
grant execute on function public.search_dictionary(text, uuid, public.research_status, int, int) to anon, authenticated;

-- ---------- 2. Draft revisions: table ----------------------------------------
create table public.entry_revisions (
  id               uuid primary key default gen_random_uuid(),
  entry_id         uuid not null references public.entries(id) on delete cascade,
  revision_no      int  not null check (revision_no > 0),
  status           text not null default 'draft' check (status in ('draft', 'published', 'discarded')),
  payload          jsonb not null check (jsonb_typeof(payload) = 'object'),
  base_fingerprint text not null,          -- fingerprint of the live word when the draft was started
  result_fingerprint text,                 -- fingerprint of the live word right after publishing
  note             text,                   -- the administrator's note on the draft
  publish_note     text,
  created_by       uuid,
  published_by     uuid,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  published_at     timestamptz,
  discarded_at     timestamptz,
  unique (entry_id, revision_no),
  constraint entry_revisions_published_has_time check (status <> 'published' or published_at is not null)
);
-- One open draft per word.
create unique index entry_revisions_one_open_draft on public.entry_revisions (entry_id) where status = 'draft';
create index entry_revisions_entry_idx on public.entry_revisions (entry_id, revision_no desc);

create trigger entry_revisions_updated_at before update on public.entry_revisions
  for each row execute function public.set_updated_at();
create trigger entry_revisions_nfc before insert or update on public.entry_revisions
  for each row execute function public.normalize_nfc_columns('note', 'publish_note');

-- A closed revision is a record: it can no longer be edited (restore from a backup excepted).
create or replace function public.entry_revisions_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.is_importing() then
    return new;
  end if;
  if old.status <> 'draft' then
    raise exception 'a % revision is a record and cannot be changed', old.status using errcode = '42501';
  end if;
  if new.entry_id <> old.entry_id or new.revision_no <> old.revision_no then
    raise exception 'a revision cannot be moved to another word' using errcode = '42501';
  end if;
  return new;
end;
$$;
create trigger entry_revisions_immutable before update on public.entry_revisions
  for each row execute function public.entry_revisions_immutable();

-- Visitors have no access. The administrator may READ; every write goes through the functions below.
alter table public.entry_revisions enable row level security;
grant select on public.entry_revisions to authenticated;
create policy entry_revisions_admin_read on public.entry_revisions for select to authenticated
  using ((select public.is_admin()));

-- ---------- 3. Helpers (not callable by API roles) ---------------------------
create or replace function public.revision_child_tables()
returns text[]
language sql
immutable
set search_path = ''
as $$
  -- dependency order: parents before children
  select array['alternative_spellings','definitions','examples','translations','pronunciations',
               'linguistic_origins','regional_variations','related_words','related_terms','entry_source_claims'];
$$;

-- Fields of the word itself that a revision may carry. Status, publication date, featured
-- switch and sort key are NOT content: they are never part of a revision.
create or replace function public.revision_entry_fields()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['headword','part_of_speech','grammatical_info','research_status','confidence_note',
               'category_id','subcategory_id','register_id'];
$$;

create or replace function public.jsonb_nfc(j jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case jsonb_typeof(j)
    when 'string' then to_jsonb(normalize(j #>> '{}', NFC))
    when 'object' then coalesce((select jsonb_object_agg(normalize(e.k, NFC), public.jsonb_nfc(e.v)) from jsonb_each(j) e(k, v)), '{}'::jsonb)
    when 'array'  then coalesce((select jsonb_agg(public.jsonb_nfc(a.v) order by a.o) from jsonb_array_elements(j) with ordinality a(v, o)), '[]'::jsonb)
    else j
  end;
$$;

-- The whole word as one document: its content fields and every child row.
create or replace function public.entry_snapshot(p_entry uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v    jsonb;
  t    text;
  v_rows jsonb;
begin
  select jsonb_build_object('entry', (select jsonb_object_agg(f, to_jsonb(e) -> f)
                                        from unnest(public.revision_entry_fields()) f))
    into v from public.entries e where e.id = p_entry;
  if v is null then
    return null;
  end if;
  foreach t in array public.revision_child_tables() loop
    execute format(
      'select coalesce(jsonb_agg(to_jsonb(x) - ''created_at'' - ''updated_at'' order by x.id), ''[]''::jsonb)
         from public.%I x where x.entry_id = $1', t)
      into v_rows using p_entry;
    v := v || jsonb_build_object(t, v_rows);
  end loop;
  return v;
end;
$$;

create or replace function public.entry_fingerprint(p_entry uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select md5(public.entry_snapshot(p_entry)::text);
$$;

-- Checks a draft before it is stored; returns it in Unicode NFC. Raises on anything unexpected.
create or replace function public.validate_revision_payload(p_entry uuid, p_payload jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_p     jsonb;
  k       text;
  t       text;
  v_rows  jsonb;
  r       jsonb;
  v_ids   uuid[];
  v_id    uuid;
  v_owner uuid;
begin
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'a revision must be a JSON object' using errcode = '22023';
  end if;
  if octet_length(p_payload::text) > 2000000 then
    raise exception 'revision is too large (limit 2 MB)' using errcode = '22023';
  end if;
  v_p := public.jsonb_nfc(p_payload);

  select key into k from jsonb_object_keys(v_p) key
   where key <> 'entry' and key <> all (public.revision_child_tables()) limit 1;
  if found then
    raise exception 'unknown part of a revision: %', k using errcode = '22023';
  end if;

  if v_p ? 'entry' then
    if jsonb_typeof(v_p -> 'entry') <> 'object' then
      raise exception 'entry must be an object' using errcode = '22023';
    end if;
    select key into k from jsonb_object_keys(v_p -> 'entry') key where key <> all (public.revision_entry_fields()) limit 1;
    if found then
      raise exception 'field "%" cannot be part of a revision (status, publication, featured and sort key are not content)', k
        using errcode = '22023';
    end if;
    -- type check: every value must fit its column
    perform 1 from jsonb_populate_record(null::public.entries, v_p -> 'entry');
  end if;

  foreach t in array public.revision_child_tables() loop
    if not (v_p ? t) then
      continue;
    end if;
    v_rows := v_p -> t;
    if jsonb_typeof(v_rows) <> 'array' then
      raise exception '% must be a list', t using errcode = '22023';
    end if;
    if jsonb_array_length(v_rows) > 500 then
      raise exception '% has more than 500 rows', t using errcode = '22023';
    end if;
    v_ids := '{}';
    for r in select * from jsonb_array_elements(v_rows) loop
      if jsonb_typeof(r) <> 'object' then
        raise exception 'every row of % must be an object', t using errcode = '22023';
      end if;
      select key into k from jsonb_object_keys(r) key
       where key not in (select a.attname::text from pg_attribute a
                          where a.attrelid = ('public.' || quote_ident(t))::regclass and a.attnum > 0 and not a.attisdropped)
          or key in ('created_at', 'updated_at')
       limit 1;
      if found then
        raise exception 'unknown column "%" in %', k, t using errcode = '22023';
      end if;
      if r ? 'entry_id' and (r ->> 'entry_id') is distinct from p_entry::text then
        raise exception 'a row of % belongs to another word', t using errcode = '22023';
      end if;
      if (r ->> 'id') is not null then
        v_id := (r ->> 'id')::uuid;
        if v_id = any (v_ids) then
          raise exception 'duplicate id % in %', v_id, t using errcode = '22023';
        end if;
        v_ids := v_ids || v_id;
        execute format('select entry_id from public.%I where id = $1', t) into v_owner using v_id;
        if v_owner is not null and v_owner <> p_entry then
          raise exception 'row % of % belongs to another word', v_id, t using errcode = '22023';
        end if;
      end if;
      execute format('select 1 from jsonb_populate_record(null::public.%I, $1)', t) using r;
    end loop;
  end loop;
  return v_p;
end;
$$;

create or replace function public.revision_json(p_id uuid, p_with_payload boolean default true)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select (to_jsonb(r) - case when p_with_payload then '' else 'payload' end)
         || jsonb_build_object('is_stale', r.status = 'draft' and r.base_fingerprint is distinct from public.entry_fingerprint(r.entry_id))
    from public.entry_revisions r where r.id = p_id;
$$;

-- ---------- 4. Administrator functions ---------------------------------------
create or replace function public.admin_start_revision(p_entry uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status public.publication_status;
  v_id uuid;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  select status into v_status from public.entries where id = p_entry for update;
  if not found then
    raise exception 'word not found' using errcode = 'P0002';
  end if;
  if v_status <> 'published' then
    raise exception 'only a published word needs a revision; edit this word directly' using errcode = '22023';
  end if;
  select id into v_id from public.entry_revisions where entry_id = p_entry and status = 'draft';
  if v_id is null then
    insert into public.entry_revisions (entry_id, revision_no, payload, base_fingerprint, created_by)
    values (p_entry,
            (select coalesce(max(revision_no), 0) + 1 from public.entry_revisions where entry_id = p_entry),
            public.entry_snapshot(p_entry), public.entry_fingerprint(p_entry), (select auth.uid()))
    returning id into v_id;
  end if;
  return public.revision_json(v_id);
end;
$$;

create or replace function public.admin_save_revision(p_revision uuid, p_payload jsonb, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.entry_revisions;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  select * into r from public.entry_revisions where id = p_revision for update;
  if not found then
    raise exception 'revision not found' using errcode = 'P0002';
  end if;
  if r.status <> 'draft' then
    raise exception 'this revision is % and can no longer be edited', r.status using errcode = '22023';
  end if;
  update public.entry_revisions
     set payload = public.validate_revision_payload(r.entry_id, p_payload),
         note = coalesce(p_note, note)
   where id = p_revision;
  return public.revision_json(p_revision);
end;
$$;

create or replace function public.admin_get_revision(p_revision uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  return public.revision_json(p_revision);
end;
$$;

create or replace function public.admin_list_revisions(p_entry uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(public.revision_json(r.id, false) order by r.revision_no desc)
                     from public.entry_revisions r where r.entry_id = p_entry), '[]'::jsonb);
end;
$$;

create or replace function public.admin_discard_revision(p_revision uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.entry_revisions;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  select * into r from public.entry_revisions where id = p_revision for update;
  if not found then
    raise exception 'revision not found' using errcode = 'P0002';
  end if;
  if r.status <> 'draft' then
    raise exception 'this revision is already %', r.status using errcode = '22023';
  end if;
  update public.entry_revisions set status = 'discarded', discarded_at = now() where id = p_revision;
  return public.revision_json(p_revision, false);
end;
$$;

-- What would change if the draft were published: field by field.
create or replace function public.admin_diff_revision(p_revision uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  r      public.entry_revisions;
  v_live jsonb;
  v_new  jsonb;
  t      text;
  k      text;
  v_out  jsonb := '{}'::jsonb;
  v_entry jsonb := '{}'::jsonb;
  v_add  jsonb;
  v_rem  jsonb;
  v_chg  jsonb;
  lr     jsonb;
  nr     jsonb;
  v_f    jsonb;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  select * into r from public.entry_revisions where id = p_revision;
  if not found then
    raise exception 'revision not found' using errcode = 'P0002';
  end if;
  v_live := public.entry_snapshot(r.entry_id);
  v_new  := r.payload;

  for k in select jsonb_object_keys(coalesce(v_new -> 'entry', '{}'::jsonb)) loop
    if (v_live -> 'entry' -> k) is distinct from (v_new -> 'entry' -> k) then
      v_entry := v_entry || jsonb_build_object(k, jsonb_build_object('old', v_live -> 'entry' -> k, 'new', v_new -> 'entry' -> k));
    end if;
  end loop;

  foreach t in array public.revision_child_tables() loop
    if not (v_new ? t) then
      continue;
    end if;
    v_add := '[]'; v_rem := '[]'; v_chg := '[]';
    for nr in select * from jsonb_array_elements(v_new -> t) loop
      select x into lr from jsonb_array_elements(v_live -> t) x where x ->> 'id' = nr ->> 'id' and (nr ->> 'id') is not null;
      if lr is null then
        v_add := v_add || jsonb_build_array(nr);
      else
        v_f := '{}'::jsonb;
        for k in select jsonb_object_keys(nr) loop
          if (lr -> k) is distinct from (nr -> k) then
            v_f := v_f || jsonb_build_object(k, jsonb_build_object('old', lr -> k, 'new', nr -> k));
          end if;
        end loop;
        if v_f <> '{}'::jsonb then
          v_chg := v_chg || jsonb_build_array(jsonb_build_object('id', nr -> 'id', 'fields', v_f));
        end if;
      end if;
    end loop;
    select coalesce(jsonb_agg(x), '[]') into v_rem
      from jsonb_array_elements(v_live -> t) x
     where not exists (select 1 from jsonb_array_elements(v_new -> t) n where n ->> 'id' = x ->> 'id');
    v_out := v_out || jsonb_build_object(t, jsonb_build_object('added', v_add, 'removed', v_rem, 'changed', v_chg));
  end loop;

  return jsonb_build_object('revision_id', r.id, 'status', r.status,
                            'is_stale', r.status = 'draft' and r.base_fingerprint is distinct from public.entry_fingerprint(r.entry_id),
                            'entry', v_entry, 'tables', v_out);
end;
$$;

-- Publish (or, with p_dry_run, only test) a draft. One all-or-nothing transaction.
create or replace function public.admin_publish_revision(p_revision uuid, p_note text default null, p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r       public.entry_revisions;
  v_status public.publication_status;
  t       text;
  v_rows  jsonb;
  v_row   jsonb;
  v_ids   uuid[];
  v_id    uuid;
  v_keys  text;
  v_sets  text;
  v_payload jsonb;
  v_ent   jsonb;
  v_exists boolean;
  v_pending jsonb[];
  v_adds  jsonb[];
  v_stuck jsonb[];
  v_progress boolean;
  v_parked int;
begin
  if not public.is_admin() then
    raise exception 'administrator only' using errcode = '42501';
  end if;
  select * into r from public.entry_revisions where id = p_revision for update;
  if not found then
    raise exception 'revision not found' using errcode = 'P0002';
  end if;
  if r.status <> 'draft' then
    raise exception 'this revision is already %', r.status using errcode = '22023';
  end if;
  select status into v_status from public.entries where id = r.entry_id for update;
  if not found then
    raise exception 'word not found' using errcode = 'P0002';
  end if;
  if v_status <> 'published' then
    raise exception 'the word is not published any more; discard this revision and edit the word directly' using errcode = '22023';
  end if;
  if public.entry_fingerprint(r.entry_id) is distinct from r.base_fingerprint then
    if p_dry_run then
      return jsonb_build_object('ok', false, 'dry_run', true, 'stale', true,
                                'error', 'the live word changed after this draft was started');
    end if;
    raise exception 'stale revision: the live word changed after this draft was started; discard it and start again'
      using errcode = '40001';
  end if;

  begin
    -- re-validate (cheap, and the table cannot be written directly, but never trust stored data blindly)
    v_payload := public.validate_revision_payload(r.entry_id, r.payload);

    -- 1) remove rows that the draft no longer has (children first)
    for t in select x from unnest(public.revision_child_tables()) with ordinality a(x, o) order by o desc loop
      if not (v_payload ? t) then
        continue;
      end if;
      v_ids := array(select (x ->> 'id')::uuid from jsonb_array_elements(v_payload -> t) x where (x ->> 'id') is not null);
      execute format('delete from public.%I where entry_id = $1 and id <> all($2)', t) using r.entry_id, v_ids;
    end loop;

    -- 2) per table, parents first: update existing rows, then add new ones.
    --    Updates retry in passes, so numbered or unique rows can shift or swap
    --    (sense 1->2 and 2->3, or 1<->2) without a transient clash. A true swap
    --    needs one row parked on a spare value for a moment.
    foreach t in array public.revision_child_tables() loop
      if not (v_payload ? t) then
        continue;
      end if;
      v_pending := '{}';
      v_adds    := '{}';
      for v_row in select * from jsonb_array_elements(v_payload -> t) loop
        v_id := (v_row ->> 'id')::uuid;
        v_exists := false;
        if v_id is not null then
          execute format('select exists (select 1 from public.%I where id = $1 and entry_id = $2)', t)
            into v_exists using v_id, r.entry_id;
        end if;
        if v_exists then
          v_pending := v_pending || v_row;
        else
          v_adds := v_adds || ((v_row - 'id' - 'entry_id')
                      || jsonb_build_object('id', coalesce(v_id, gen_random_uuid()), 'entry_id', r.entry_id));
        end if;
      end loop;

      v_parked := 0;
      while cardinality(v_pending) > 0 loop
        v_stuck := '{}';
        v_progress := false;
        foreach v_row in array v_pending loop
          v_id := (v_row ->> 'id')::uuid;
          v_sets := (select string_agg(format('%1$I = s.%1$I', k), ', ')
                       from jsonb_object_keys(v_row) k where k not in ('id', 'entry_id'));
          if v_sets is null then
            v_progress := true;
            continue;
          end if;
          begin
            execute format('update public.%1$I x set %2$s from jsonb_populate_record(null::public.%1$I, $1) s where x.id = $2',
                           t, v_sets) using v_row, v_id;
            v_progress := true;
          exception when unique_violation then
            v_stuck := v_stuck || v_row;
          end;
        end loop;
        exit when cardinality(v_stuck) = 0;
        if not v_progress then
          -- a swap: park the first stuck row on a spare value so its partner can move
          v_parked := v_parked + 1;
          if v_parked > 50 or t not in ('definitions', 'alternative_spellings') then
            raise exception 'cannot apply the draft to %: two rows would hold the same value', t using errcode = '23505';
          end if;
          v_id := (v_stuck[1] ->> 'id')::uuid;
          if t = 'definitions' then
            update public.definitions set sense_number = 1000000 + v_parked where id = v_id;
          else
            update public.alternative_spellings set spelling = '~parked~' || id::text where id = v_id;
          end if;
        end if;
        v_pending := v_stuck;
      end loop;

      foreach v_row in array v_adds loop
        v_keys := (select string_agg(format('%I', k), ', ') from jsonb_object_keys(v_row) k);
        execute format('insert into public.%1$I (%2$s) select %2$s from jsonb_populate_record(null::public.%1$I, $1)',
                       t, v_keys) using v_row;
      end loop;
    end loop;

    -- the word itself, last: the rule "verified needs a source claim" must see the claims of this very draft.
    -- (category and subcategory are checked together, at the end of the statement)
    v_ent := coalesce(v_payload -> 'entry', '{}'::jsonb);
    if v_ent <> '{}'::jsonb then
      update public.entries e
         set headword         = case when v_ent ? 'headword'         then s.headword         else e.headword end,
             part_of_speech   = case when v_ent ? 'part_of_speech'   then s.part_of_speech   else e.part_of_speech end,
             grammatical_info = case when v_ent ? 'grammatical_info' then s.grammatical_info else e.grammatical_info end,
             research_status  = case when v_ent ? 'research_status'  then s.research_status  else e.research_status end,
             confidence_note  = case when v_ent ? 'confidence_note'  then s.confidence_note  else e.confidence_note end,
             category_id      = case when v_ent ? 'category_id'      then s.category_id      else e.category_id end,
             subcategory_id   = case when v_ent ? 'subcategory_id'   then s.subcategory_id   else e.subcategory_id end,
             register_id      = case when v_ent ? 'register_id'      then s.register_id      else e.register_id end
        from jsonb_populate_record(null::public.entries, v_ent) s
       where e.id = r.entry_id;
    end if;

    update public.entry_revisions
       set status = 'published', published_at = now(), published_by = (select auth.uid()),
           publish_note = p_note, result_fingerprint = public.entry_fingerprint(r.entry_id)
     where id = p_revision;

    if p_dry_run then
      raise exception 'dry run complete' using errcode = 'TDRY1';
    end if;
  exception
    when sqlstate 'TDRY1' then
      return jsonb_build_object('ok', true, 'dry_run', true);
    when others then
      if p_dry_run then
        return jsonb_build_object('ok', false, 'dry_run', true, 'error', sqlerrm, 'sqlstate', sqlstate);
      end if;
      raise;
  end;

  return public.revision_json(p_revision, false) || jsonb_build_object('ok', true);
end;
$$;

-- ---------- 5. The guard: published content changes only by publishing a revision -
-- Runs for every role except the owner role. API roles can never be the owner role, and no
-- setting, header or token changes that. Cascades from deleting a whole word run as the
-- owner role, so the typed-confirmation delete keeps working.
create or replace function public.guard_published_content()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_owner name;
  v_old_pub boolean := false;
  v_new_pub boolean := false;
  v_skip constant text[] := array['status','published_at','is_featured','sort_key','updated_at','created_at'];
begin
  select r.rolname into v_owner
    from pg_catalog.pg_proc p join pg_catalog.pg_roles r on r.oid = p.proowner
   where p.oid = 'public.guard_published_content()'::regprocedure;
  if current_user = v_owner then
    return coalesce(new, old);
  end if;

  if tg_table_name = 'entries' then
    if tg_op = 'UPDATE' and old.status = 'published' then
      -- status, publication date, featured switch and sort key may change; content may not
      if (to_jsonb(new) - v_skip) is distinct from (to_jsonb(old) - v_skip) then
        raise exception 'this word is published: save your edit as a draft revision and publish the revision'
          using errcode = '42501';
      end if;
    end if;
    return coalesce(new, old);
  end if;

  -- child rows follow their word
  if tg_op in ('UPDATE', 'DELETE') then
    v_old_pub := public.entry_is_published(old.entry_id);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_new_pub := public.entry_is_published(new.entry_id);
  end if;
  if tg_op = 'UPDATE' and (to_jsonb(new) - 'updated_at') = (to_jsonb(old) - 'updated_at') then
    return new;   -- nothing changed
  end if;
  if v_old_pub or v_new_pub then
    raise exception 'this word is published: save your edit as a draft revision and publish the revision'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;

do $$
declare t text;
begin
  foreach t in array array['entries'] || public.revision_child_tables() loop
    execute format('create trigger z_guard_published before insert or update or delete on public.%I
                      for each row execute function public.guard_published_content()', t);
  end loop;
end $$;

-- ---------- 6. Privileges ------------------------------------------------------
revoke all on function public.guard_published_content()            from public, anon, authenticated;
revoke all on function public.entry_revisions_immutable()          from public, anon, authenticated;
revoke all on function public.revision_child_tables()              from public, anon, authenticated;
revoke all on function public.revision_entry_fields()              from public, anon, authenticated;
revoke all on function public.jsonb_nfc(jsonb)                     from public, anon, authenticated;
revoke all on function public.entry_snapshot(uuid)                 from public, anon, authenticated;
revoke all on function public.entry_fingerprint(uuid)              from public, anon, authenticated;
revoke all on function public.validate_revision_payload(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.revision_json(uuid, boolean)         from public, anon, authenticated;

revoke all on function public.admin_start_revision(uuid)                     from public, anon;
revoke all on function public.admin_save_revision(uuid, jsonb, text)         from public, anon;
revoke all on function public.admin_get_revision(uuid)                       from public, anon;
revoke all on function public.admin_list_revisions(uuid)                     from public, anon;
revoke all on function public.admin_discard_revision(uuid)                   from public, anon;
revoke all on function public.admin_diff_revision(uuid)                      from public, anon;
revoke all on function public.admin_publish_revision(uuid, text, boolean)    from public, anon;
grant execute on function public.admin_start_revision(uuid)                  to authenticated;
grant execute on function public.admin_save_revision(uuid, jsonb, text)      to authenticated;
grant execute on function public.admin_get_revision(uuid)                    to authenticated;
grant execute on function public.admin_list_revisions(uuid)                  to authenticated;
grant execute on function public.admin_discard_revision(uuid)                to authenticated;
grant execute on function public.admin_diff_revision(uuid)                   to authenticated;
grant execute on function public.admin_publish_revision(uuid, text, boolean) to authenticated;

-- ---------- 7. Backup: export / import include revisions ----------------------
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
    'entry_source_claims','entry_revisions','orthography_letters','orthography_rules','research_notes',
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
    'entry_source_claims','entry_revisions','orthography_letters','orthography_rules','research_notes',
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
