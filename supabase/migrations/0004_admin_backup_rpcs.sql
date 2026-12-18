-- =============================================================================
-- Tunsi Project - 0004_admin_backup_rpcs.sql
-- Administrator-only backup / restore / overview functions.
--
-- Why in the database: import runs as ONE transaction, so a bad file can never
-- leave the archive half-restored, and validation cannot be bypassed by editing
-- browser JavaScript. All functions check is_admin() first.
--
-- Safety defaults:
--   * mode 'insert_only' never overwrites an existing row (default).
--   * mode 'overwrite' must be chosen explicitly.
--   * dry run performs the REAL import and then rolls it back, so it reports
--     genuine constraint failures, not guesses.
-- =============================================================================

-- ---------- Import flag ------------------------------------------------------
-- While an import runs, revision logging and the "verified needs a source"
-- guard are skipped (rows arrive in dependency order, and history is restored
-- from the file instead of being regenerated).

create or replace function public.is_importing()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(current_setting('tunsi.importing', true), '') = 'on';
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

  if tg_op = 'UPDATE' and (v_old - 'updated_at') = (v_new - 'updated_at') then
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

create or replace function public.entries_require_source_for_verified()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.is_importing() then
    return new;
  end if;
  if new.research_status = 'verified'
     and not exists (select 1 from public.entry_source_claims c where c.entry_id = new.id) then
    raise exception 'An entry cannot be marked verified until at least one source claim is attached.'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

-- ---------- Export -----------------------------------------------------------

create or replace function public.admin_export_archive()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tables constant text[] := array[
    'sources','source_private_notes','entries','alternative_spellings','definitions','examples',
    'translations','pronunciations','linguistic_origins','regional_variations','related_words',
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

-- ---------- Import -----------------------------------------------------------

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
    'sources','source_private_notes','entries','alternative_spellings','definitions','examples',
    'translations','pronunciations','linguistic_origins','regional_variations','related_words',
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

-- ---------- Overview for the dashboard ---------------------------------------

create or replace function public.admin_overview()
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
  return jsonb_build_object(
    'entries_by_status',
      coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from public.entries group by status) s), '{}'::jsonb),
    'entries_by_research_status',
      coalesce((select jsonb_object_agg(research_status, n) from (select research_status, count(*) n from public.entries group by research_status) s), '{}'::jsonb),
    'sources', (select count(*) from public.sources),
    'sources_published', (select count(*) from public.sources where is_published),
    'orthography_letters', (select count(*) from public.orthography_letters),
    'orthography_rules', (select count(*) from public.orthography_rules),
    'orthography_unresolved',
      (select count(*) from public.orthography_letters where resolution = 'unresolved')
      + (select count(*) from public.orthography_rules where resolution = 'unresolved'),
    'research_notes', (select count(*) from public.research_notes),
    'revisions', (select count(*) from public.revision_history),
    'last_revision_at', (select max(changed_at) from public.revision_history)
  );
end;
$$;

-- ---------- Permissions ------------------------------------------------------
-- Signed-in users may CALL these; the is_admin() check inside rejects everyone
-- but the administrator. anon cannot call them at all.

revoke all on function public.admin_export_archive()                       from public, anon;
revoke all on function public.admin_import_archive(jsonb, text, boolean)   from public, anon;
revoke all on function public.admin_overview()                             from public, anon;
grant execute on function public.admin_export_archive()                     to authenticated;
grant execute on function public.admin_import_archive(jsonb, text, boolean) to authenticated;
grant execute on function public.admin_overview()                           to authenticated;
