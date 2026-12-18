-- =============================================================================
-- Tunsi Project - backup / restore test suite (migration 0004)
-- One transaction, rolled back at the end. All rows are TEST FIXTURES.
-- =============================================================================

begin;

create schema tunsi_tests;
create table tunsi_tests.results (n serial, label text, ok boolean, detail text);
create table tunsi_tests.kv (k text primary key, v jsonb);
grant usage on schema tunsi_tests to anon, authenticated;
grant all on tunsi_tests.results to anon, authenticated;
grant all on tunsi_tests.kv to anon, authenticated;
grant usage on sequence tunsi_tests.results_n_seq to anon, authenticated;

create function tunsi_tests.denied(p_label text, p_sql text) returns void language plpgsql as $$
begin
  begin execute p_sql;
    insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'succeeded but should be denied');
  exception when insufficient_privilege then
    insert into tunsi_tests.results(label, ok, detail) values (p_label, true, 'denied (42501)');
  when others then
    insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'wrong error: ' || sqlstate || ' ' || sqlerrm);
  end;
end $$;

create function tunsi_tests.fails(p_label text, p_sql text) returns void language plpgsql as $$
begin
  begin execute p_sql;
    insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'succeeded but should fail');
  exception when others then
    insert into tunsi_tests.results(label, ok, detail) values (p_label, true, 'rejected: ' || left(sqlerrm, 90));
  end;
end $$;

create function tunsi_tests.is_true(p_label text, p_sql text) returns void language plpgsql as $$
declare r boolean;
begin
  execute 'select (' || p_sql || ')' into r;
  insert into tunsi_tests.results(label, ok, detail) values (p_label, coalesce(r, false), coalesce(r::text, 'null'));
exception when others then
  insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'error: ' || sqlstate || ' ' || sqlerrm);
end $$;

-- run a statement returning jsonb and keep the result under a key
create function tunsi_tests.keep(p_key text, p_sql text) returns void language plpgsql as $$
declare r jsonb;
begin
  execute p_sql into r;
  insert into tunsi_tests.kv values (p_key, r) on conflict (k) do update set v = excluded.v;
end $$;

grant execute on all functions in schema tunsi_tests to anon, authenticated;

-- ---------- Fixtures (owner role) -------------------------------------------
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'test-admin@example.invalid'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'test-intruder@example.invalid');
insert into public.admin_user (user_id) values ('aaaaaaaa-0000-0000-0000-000000000001');

insert into public.sources (id, title, source_type, url, is_published) values
  ('50000000-0000-0000-0000-000000000001', 'TEST source A', 'book', 'https://example.invalid/a', true);
insert into public.source_private_notes values ('50000000-0000-0000-0000-000000000001', 'TEST private');

insert into public.entries (id, headword, status) values
  ('e0000000-0000-0000-0000-000000000001', 'TESTone', 'published'),
  ('e0000000-0000-0000-0000-000000000002', 'TESTtwo', 'draft');
insert into public.alternative_spellings (entry_id, spelling) values ('e0000000-0000-0000-0000-000000000001', 'TESTalt');
insert into public.definitions (id, entry_id, definition) values
  ('d0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001', 'TEST def');
insert into public.examples (id, entry_id, definition_id, sentence) values
  ('ea000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', 'TEST sentence');
insert into public.translations (entry_id, example_id, language, text) values
  ('e0000000-0000-0000-0000-000000000001', 'ea000000-0000-0000-0000-000000000001', 'fr', 'TEST traduction');
insert into public.related_words (entry_id, related_entry_id, relation) values
  ('e0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000002', 'synonym');
insert into public.entry_source_claims (id, entry_id, source_id, field, target_table, target_id) values
  ('c0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001',
   '50000000-0000-0000-0000-000000000001', 'definition', 'definitions', 'd0000000-0000-0000-0000-000000000001');
update public.entries set research_status = 'verified' where id = 'e0000000-0000-0000-0000-000000000001';
insert into public.orthography_rules (id, category, title) values ('0a000000-0000-0000-0000-000000000001', 'spelling', 'TEST rule');
insert into public.research_notes (id, entry_id, title) values
  ('70000000-0000-0000-0000-000000000001', null, 'TEST article');
insert into public.research_note_sources (research_note_id, source_id) values
  ('70000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001');
-- (owner edits above were logged by triggers, so revision_history is non-empty)

-- ================= ACCESS CONTROL ============================================
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.denied('anon: cannot export',  'select public.admin_export_archive()');
select tunsi_tests.denied('anon: cannot import',  $$select public.admin_import_archive('{}'::jsonb, 'insert_only', true)$$);
select tunsi_tests.denied('anon: cannot read overview', 'select public.admin_overview()');

reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}', true);
select tunsi_tests.denied('non-admin: cannot export',   'select public.admin_export_archive()');
select tunsi_tests.denied('non-admin: cannot import',   $$select public.admin_import_archive('{}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.denied('non-admin: cannot read overview', 'select public.admin_overview()');

-- ================= ADMIN: EXPORT ============================================
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

select tunsi_tests.keep('exp', 'select public.admin_export_archive()');
select tunsi_tests.is_true('export: has format and version',
  $$(select v->>'format' = 'tunsi-archive' and v->>'version' = '1' from tunsi_tests.kv where k = 'exp')$$);
select tunsi_tests.is_true('export: includes drafts (admin copy is complete)',
  $$(select jsonb_array_length(v->'tables'->'entries') = 2 from tunsi_tests.kv where k = 'exp')$$);
select tunsi_tests.is_true('export: includes private source notes',
  $$(select jsonb_array_length(v->'tables'->'source_private_notes') = 1 from tunsi_tests.kv where k = 'exp')$$);
select tunsi_tests.is_true('export: includes revision history',
  $$(select jsonb_array_length(v->'tables'->'revision_history') > 0 from tunsi_tests.kv where k = 'exp')$$);
select tunsi_tests.is_true('export: does not include admin_user',
  $$(select not (v->'tables') ? 'admin_user' from tunsi_tests.kv where k = 'exp')$$);
select tunsi_tests.is_true('overview: counts entries by status',
  $$(public.admin_overview() #>> '{entries_by_status,draft}')::int = 1$$);

-- ================= ADMIN: DRY RUN ON POPULATED DB ============================
select tunsi_tests.keep('dry1',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'insert_only', true)$$);
select tunsi_tests.is_true('dry run on same data: ok, inserts nothing',
  $$(select (v->>'ok')::boolean and (v #>> '{tables,entries,inserted}')::int = 0
            and (v #>> '{tables,entries,already_present}')::int = 2 from tunsi_tests.kv where k='dry1')$$);

-- ================= ADMIN: INVALID FILES ARE REJECTED SAFELY ==================
select tunsi_tests.fails('invalid: not an object',        $$select public.admin_import_archive('[]'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: wrong format',         $$select public.admin_import_archive('{"format":"other","version":1,"tables":{}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: unsupported version',  $$select public.admin_import_archive('{"format":"tunsi-archive","version":99,"tables":{}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: missing tables',       $$select public.admin_import_archive('{"format":"tunsi-archive","version":1}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: admin_user is forbidden',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"admin_user":[{"singleton":true,"user_id":"bbbbbbbb-0000-0000-0000-000000000002"}]}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: unknown table',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"pg_user":[]}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: unknown column',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"entries":[{"id":"e0000000-0000-0000-0000-0000000000f1","headword":"x","evil":1}]}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: malformed uuid',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"entries":[{"id":"not-a-uuid","headword":"x"}]}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: table is not an array',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"entries":{"a":1}}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: unknown mode',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'replace_all', false)$$);
select tunsi_tests.fails('invalid: constraint violation (javascript: URL)',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"sources":[{"id":"50000000-0000-0000-0000-0000000000f9","title":"x","source_type":"book","url":"javascript:alert(1)"}]}}'::jsonb, 'insert_only', false)$$);
select tunsi_tests.fails('invalid: AI is not a source type',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"sources":[{"id":"50000000-0000-0000-0000-0000000000f8","title":"x","source_type":"ai_generated"}]}}'::jsonb, 'insert_only', false)$$);
-- dry run reports the same problem instead of raising
select tunsi_tests.keep('dry_bad',
  $$select public.admin_import_archive('{"format":"tunsi-archive","version":1,"tables":{"sources":[{"id":"50000000-0000-0000-0000-0000000000f7","title":"x","source_type":"book","url":"javascript:alert(1)"}]}}'::jsonb, 'insert_only', true)$$);
select tunsi_tests.is_true('dry run: reports failure as ok=false',
  $$(select not (v->>'ok')::boolean from tunsi_tests.kv where k='dry_bad')$$);

-- Atomicity: valid new entry + a child row pointing at a missing parent => nothing is kept
select tunsi_tests.fails('atomic: bad child row aborts the whole import',
  $$select public.admin_import_archive(
    '{"format":"tunsi-archive","version":1,"tables":{
       "entries":[{"id":"e0000000-0000-0000-0000-0000000000f2","headword":"TESTatomic"}],
       "definitions":[{"id":"d0000000-0000-0000-0000-0000000000f2","entry_id":"e0000000-0000-0000-0000-0000000000ff","definition":"orphan"}]}}'::jsonb,
    'insert_only', false)$$);
select tunsi_tests.is_true('atomic: valid row from the failed import was NOT kept',
  $$not exists (select 1 from public.entries where headword = 'TESTatomic')$$);

-- ================= ADMIN: FULL DISASTER RECOVERY ROUND TRIP ===================
-- Wipe all content as the database owner, then restore from the export.
reset role;
delete from public.entries;            -- cascades to all child tables
delete from public.research_notes;     -- cascades to research_note_sources (which restrict source deletion)
delete from public.sources;            -- cascades to private notes
delete from public.orthography_rules;
delete from public.revision_history;

select tunsi_tests.is_true('wipe: archive is empty',
  $$(select count(*) from public.entries) = 0 and (select count(*) from public.sources) = 0$$);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

select tunsi_tests.keep('dry2',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'insert_only', true)$$);
select tunsi_tests.is_true('dry run on empty DB: reports inserts but changes nothing',
  $$(select (v #>> '{tables,entries,inserted}')::int = 2 from tunsi_tests.kv where k='dry2')
    and (select count(*) from public.entries) = 0$$);

select tunsi_tests.keep('real1',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'insert_only', false)$$);
select tunsi_tests.is_true('restore: ok', $$(select (v->>'ok')::boolean from tunsi_tests.kv where k='real1')$$);
select tunsi_tests.is_true('restore: entry ids preserved',
  $$exists (select 1 from public.entries where id = 'e0000000-0000-0000-0000-000000000001' and headword = 'TESTone')
    and exists (select 1 from public.entries where id = 'e0000000-0000-0000-0000-000000000002' and status = 'draft')$$);
select tunsi_tests.is_true('restore: verified status survived (guard bypassed only during import)',
  $$(select research_status = 'verified' from public.entries where id = 'e0000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('restore: claim still points at the right definition',
  $$exists (select 1 from public.entry_source_claims c join public.definitions d on d.id = c.target_id
            where c.id = 'c0000000-0000-0000-0000-000000000001' and d.definition = 'TEST def')$$);
select tunsi_tests.is_true('restore: example -> definition -> translation chain intact',
  $$exists (select 1 from public.translations t join public.examples e on e.id = t.example_id
            join public.definitions d on d.id = e.definition_id where t.text = 'TEST traduction')$$);
select tunsi_tests.is_true('restore: related word relation intact',
  $$(select count(*) from public.related_words) = 1$$);
select tunsi_tests.is_true('restore: private source note intact',
  $$(select notes = 'TEST private' from public.source_private_notes)$$);
select tunsi_tests.is_true('restore: composite-key table intact (research_note_sources)',
  $$(select count(*) from public.research_note_sources) = 1$$);
select tunsi_tests.is_true('restore: revision history restored from file',
  $$(select count(*) from public.revision_history) = (select jsonb_array_length(v->'tables'->'revision_history') from tunsi_tests.kv where k='exp')$$);

-- Idempotent: importing again changes nothing and does not duplicate history
select tunsi_tests.keep('real2',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'insert_only', false)$$);
select tunsi_tests.is_true('re-import (insert_only): inserts 0 rows',
  $$(select (v #>> '{tables,entries,inserted}')::int = 0 and (v #>> '{tables,revision_history,inserted}')::int = 0
     from tunsi_tests.kv where k='real2')$$);
select tunsi_tests.is_true('re-import: history not duplicated',
  $$(select count(*) from public.revision_history) = (select jsonb_array_length(v->'tables'->'revision_history') from tunsi_tests.kv where k='exp')$$);

-- ================= OVERWRITE PROTECTION =======================================
reset role;
update public.entries set headword = 'TESTchanged' where id = 'e0000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

select tunsi_tests.keep('real3',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'insert_only', false)$$);
select tunsi_tests.is_true('insert_only does NOT overwrite newer local edits',
  $$(select headword = 'TESTchanged' from public.entries where id = 'e0000000-0000-0000-0000-000000000001')$$);

select tunsi_tests.keep('dry3',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'overwrite', true)$$);
select tunsi_tests.is_true('overwrite dry run: reports 2 would-be updates, changes nothing',
  $$(select (v #>> '{tables,entries,updated}')::int = 2 from tunsi_tests.kv where k='dry3')
    and (select headword = 'TESTchanged' from public.entries where id = 'e0000000-0000-0000-0000-000000000001')$$);

select tunsi_tests.keep('real4',
  $$select public.admin_import_archive((select v from tunsi_tests.kv where k='exp'), 'overwrite', false)$$);
select tunsi_tests.is_true('overwrite (explicit) restores the exported value',
  $$(select headword = 'TESTone' from public.entries where id = 'e0000000-0000-0000-0000-000000000001')$$);

-- ======================== SUMMARY ============================================
reset role;
select n, case when ok then 'PASS' else 'FAIL' end as result, label, detail
from tunsi_tests.results order by n;
select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tunsi_tests.results;

do $$
begin
  if exists (select 1 from tunsi_tests.results where not ok) then
    raise exception 'BACKUP TEST SUITE FAILED: % check(s) failed', (select count(*) from tunsi_tests.results where not ok);
  end if;
end $$;

rollback;
