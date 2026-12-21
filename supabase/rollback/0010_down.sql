-- ROLLBACK of migration 0010 (word document functions). Run by hand, in one transaction.
-- Restores the 0009 version of admin_publish_revision and removes the Word Builder functions.
-- Loses no data: words and revisions are ordinary rows. The Word Builder screen needs 0010,
-- so the front end of the 3B branch must not be deployed against a database without it.
begin;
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


drop function if exists public.admin_get_word(uuid);
drop function if exists public.admin_create_word(jsonb);
drop function if exists public.admin_save_word(uuid, jsonb);
drop function if exists public.apply_word_document(uuid, jsonb);
commit;
