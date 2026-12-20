-- =============================================================================
-- 0006  Orthography foundation (structure only; no linguistic content here)
--
-- Based on TUNSI_ORTHOGRAPHY_v0.3 (working draft). This migration changes NO letter,
-- sound or rule. It only lets the database record the decision states the document
-- uses, and stores text in one standard Unicode form.
--
--  1. resolution_status gains: proposed, provisional, partially_established.
--     (v0.3 "Working proposal" is stored as 'proposed'.)
--  2. orthography_letters.kind gains 'auxiliary' (letter C is auxiliary).
--  3. Spelling fields are stored in Unicode NFC, so a letter typed as a single
--     character and the same letter typed as base + combining mark are one value.
--     NFC is canonical-equivalent: it never merges two different letters
--     (S and S-with-dot-below stay distinct).
--  4. search_entries normalises the query to NFC the same way.
--  5. admin_overview counts everything not yet 'established' as open.
--
-- New enum values cannot be used in the same transaction that adds them, so the
-- letters and rules themselves are inserted by migration 0007.
-- =============================================================================

alter type public.resolution_status add value if not exists 'proposed';
alter type public.resolution_status add value if not exists 'provisional';
alter type public.resolution_status add value if not exists 'partially_established';

alter table public.orthography_letters drop constraint if exists orthography_letters_kind_check;
alter table public.orthography_letters add constraint orthography_letters_kind_check
  check (kind in ('vowel', 'consonant', 'custom', 'digraph', 'auxiliary', 'other'));

-- ---------- Unicode NFC on spelling fields ----------------------------------
create or replace function public.normalize_nfc_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  col text;
  val text;
begin
  foreach col in array tg_argv loop
    val := to_jsonb(new) ->> col;
    if val is not null and val is distinct from normalize(val, NFC) then
      new := jsonb_populate_record(new, jsonb_build_object(col, normalize(val, NFC)));
    end if;
  end loop;
  return new;
end;
$$;

revoke all on function public.normalize_nfc_columns() from public, anon, authenticated;

create trigger entries_nfc               before insert or update on public.entries
  for each row execute function public.normalize_nfc_columns('headword');
create trigger alt_spellings_nfc         before insert or update on public.alternative_spellings
  for each row execute function public.normalize_nfc_columns('spelling');
create trigger regional_variations_nfc   before insert or update on public.regional_variations
  for each row execute function public.normalize_nfc_columns('form');
create trigger examples_nfc              before insert or update on public.examples
  for each row execute function public.normalize_nfc_columns('sentence');
create trigger orthography_letters_nfc   before insert or update on public.orthography_letters
  for each row execute function public.normalize_nfc_columns('glyph', 'uppercase');

-- ---------- Search: normalise the query -------------------------------------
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
    select lower(btrim(normalize(p_query, NFC))) as raw,
           replace(replace(replace(lower(btrim(normalize(p_query, NFC))), '\', '\\'), '%', '\%'), '_', '\_') as pat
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

-- ---------- Overview: "open" = anything not yet established ------------------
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
    'orthography_unresolved',  -- everything not yet 'established'
      (select count(*) from public.orthography_letters where resolution <> 'established')
      + (select count(*) from public.orthography_rules where resolution <> 'established'),
    'research_notes', (select count(*) from public.research_notes),
    'revisions', (select count(*) from public.revision_history),
    'last_revision_at', (select max(changed_at) from public.revision_history)
  );
end;
$$;
