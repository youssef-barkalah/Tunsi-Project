-- =============================================================================
-- ROLLBACK of migration 0009 (draft revisions + meaning search). NOT part of the
-- migration sequence: run it by hand, only if 0009 has to be undone.
--
-- What it does: removes the guard triggers (published words become directly editable
-- again), drops every revision function and the entry_revisions table, restores the
-- 0008 versions of search_dictionary / admin_export_archive / admin_import_archive.
-- WHAT IT LOSES: all draft, published and discarded revisions. EXPORT A BACKUP FIRST
-- (admin_export_archive) - the archive contains the revisions. Published words and their
-- content are untouched: a publish has already written its changes into the live rows,
-- and the append-only history log keeps every row change.
-- Needs no data fix-up: 0009 changed no existing table or constraint.
-- Order matters: the backup functions are restored BEFORE the table is dropped.
-- =============================================================================
begin;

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

do $$
declare t text;
begin
  foreach t in array array['entries','alternative_spellings','definitions','examples','translations','pronunciations',
                           'linguistic_origins','regional_variations','related_words','related_terms','entry_source_claims'] loop
    execute format('drop trigger if exists z_guard_published on public.%I', t);
  end loop;
end $$;

drop function if exists public.admin_start_revision(uuid);
drop function if exists public.admin_save_revision(uuid, jsonb, text);
drop function if exists public.admin_get_revision(uuid);
drop function if exists public.admin_list_revisions(uuid);
drop function if exists public.admin_discard_revision(uuid);
drop function if exists public.admin_diff_revision(uuid);
drop function if exists public.admin_publish_revision(uuid, text, boolean);
drop function if exists public.revision_json(uuid, boolean);
drop function if exists public.validate_revision_payload(uuid, jsonb);
drop function if exists public.entry_fingerprint(uuid);
drop function if exists public.entry_snapshot(uuid);
drop function if exists public.jsonb_nfc(jsonb);
drop function if exists public.revision_entry_fields();
drop function if exists public.revision_child_tables();
drop table if exists public.entry_revisions;
drop function if exists public.entry_revisions_immutable();
drop function if exists public.guard_published_content();
drop function if exists public.fold_meaning(text);

commit;
