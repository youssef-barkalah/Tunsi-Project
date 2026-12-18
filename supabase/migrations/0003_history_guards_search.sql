-- =============================================================================
-- Tunsi Project - 0003_history_guards_search.sql
-- Revision history triggers, data-quality guards, public search function.
-- =============================================================================

-- ---------- Revision history -------------------------------------------------
-- SECURITY DEFINER so the trigger can write even though no API role may insert
-- into revision_history. Clients can therefore never forge or alter history.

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
  -- Skip no-op updates (e.g. a save with no changes).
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

do $$
declare t text;
begin
  foreach t in array array[
    'entries','alternative_spellings','definitions','examples','translations',
    'pronunciations','linguistic_origins','regional_variations','related_words',
    'sources','source_private_notes','entry_source_claims','orthography_letters',
    'orthography_rules','research_notes','research_note_sources'
  ] loop
    execute format(
      'create trigger %I after insert or update or delete on public.%I
         for each row execute function public.log_revision()',
      t || '_revision', t);
  end loop;
end $$;

-- ---------- Guard: "verified" must be backed by at least one source claim -----
-- Prevents an entry from being labelled Verified with no traceable reference.
-- (Does not decide whether the source is good enough: that stays a human call.)

create or replace function public.entries_require_source_for_verified()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.research_status = 'verified'
     and not exists (select 1 from public.entry_source_claims c where c.entry_id = new.id) then
    raise exception 'An entry cannot be marked verified until at least one source claim is attached.'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
create trigger entries_verified_guard before insert or update of research_status on public.entries
  for each row execute function public.entries_require_source_for_verified();

-- ---------- Public search ----------------------------------------------------
-- SECURITY INVOKER (the default): RLS applies, so anonymous callers can only
-- ever match published entries. Matches the headword and alternative spellings.
--
-- UNRESOLVED: folding of custom letters/diacritics is intentionally NOT done
-- here because the orthography draft has not been supplied. Matching is
-- case-insensitive substring only. See docs/OPEN_QUESTIONS.md.

create or replace function public.search_entries(
  p_query           text,
  p_research_status public.research_status default null,
  p_part_of_speech  text default null,
  p_limit           int  default 20,
  p_offset          int  default 0
)
returns table (
  id              uuid,
  headword        text,
  part_of_speech  text,
  research_status public.research_status,
  matched_form    text,
  match_rank      int
)
language sql
stable
set search_path = public, extensions
as $$
  with q as (
    select lower(btrim(p_query)) as raw,
           replace(replace(replace(lower(btrim(p_query)), '\', '\\'), '%', '\%'), '_', '\_') as pat
  )
  select e.id, e.headword, e.part_of_speech, e.research_status,
         coalesce(case when lower(e.headword) like '%' || q.pat || '%' then e.headword end, a.spelling) as matched_form,
         case
           when lower(e.headword) = q.raw                    then 1
           when lower(e.headword) like q.pat || '%'          then 2
           when lower(e.headword) like '%' || q.pat || '%'   then 3
           else 4
         end as match_rank
  from public.entries e
  cross join q
  left join lateral (
    select s.spelling
    from public.alternative_spellings s
    where s.entry_id = e.id and lower(s.spelling) like '%' || q.pat || '%'
    order by (lower(s.spelling) = q.raw) desc, length(s.spelling)
    limit 1
  ) a on true
  where length(q.raw) > 0
    and (lower(e.headword) like '%' || q.pat || '%' or a.spelling is not null)
    and (p_research_status is null or e.research_status = p_research_status)
    and (p_part_of_speech  is null or e.part_of_speech  = p_part_of_speech)
  order by match_rank, length(e.headword), e.headword
  limit least(greatest(p_limit, 1), 100)
  offset greatest(p_offset, 0);
$$;

grant execute on function public.search_entries(text, public.research_status, text, int, int)
  to anon, authenticated;
