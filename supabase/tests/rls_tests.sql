-- =============================================================================
-- Tunsi Project - RLS / permission test suite
--
-- Runs inside ONE transaction that is rolled back at the end, so it leaves no
-- data behind. All rows below are TEST FIXTURES, not linguistic content.
--
-- Run it (a) locally via supabase/tests/run_local.sh, or (b) in the Supabase
-- SQL editor after applying migrations. In (b) it temporarily inserts two rows
-- into auth.users; the final ROLLBACK removes them.
--
-- Every check prints PASS or FAIL; the script raises an error if any FAIL.
-- =============================================================================

begin;

create schema tunsi_tests;
create table tunsi_tests.results (n serial, label text, ok boolean, detail text);
grant usage on schema tunsi_tests to anon, authenticated;
grant all on tunsi_tests.results to anon, authenticated;
grant usage on sequence tunsi_tests.results_n_seq to anon, authenticated;

-- Expect the statement to fail with 42501 (insufficient_privilege / RLS violation).
create function tunsi_tests.denied(p_label text, p_sql text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
    insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'statement succeeded but should be denied');
  exception when insufficient_privilege then
    insert into tunsi_tests.results(label, ok, detail) values (p_label, true, 'denied (42501)');
  when others then
    insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'wrong error: ' || sqlstate || ' ' || sqlerrm);
  end;
end $$;

-- Expect the statement to fail with a specific SQLSTATE.
create function tunsi_tests.fails_with(p_label text, p_sql text, p_state text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
    insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'statement succeeded but should fail');
  exception when others then
    insert into tunsi_tests.results(label, ok, detail)
    values (p_label, sqlstate = p_state, 'sqlstate ' || sqlstate || ' (expected ' || p_state || ')');
  end;
end $$;

-- Expect a SELECT to return exactly p_n rows.
create function tunsi_tests.rows_is(p_label text, p_select text, p_n bigint) returns void
language plpgsql as $$
declare c bigint;
begin
  execute 'select count(*) from (' || p_select || ') x' into c;
  insert into tunsi_tests.results(label, ok, detail) values (p_label, c = p_n, c || ' rows (expected ' || p_n || ')');
exception when others then
  insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'error: ' || sqlstate || ' ' || sqlerrm);
end $$;

-- Expect a DML statement to affect exactly p_n rows (RLS-filtered writes affect 0).
create function tunsi_tests.affects(p_label text, p_dml text, p_n bigint) returns void
language plpgsql as $$
declare c bigint;
begin
  execute p_dml;
  get diagnostics c = row_count;
  insert into tunsi_tests.results(label, ok, detail) values (p_label, c = p_n, c || ' rows affected (expected ' || p_n || ')');
exception when others then
  insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'error: ' || sqlstate || ' ' || sqlerrm);
end $$;

-- Expect a statement to succeed.
create function tunsi_tests.succeeds(p_label text, p_sql text) returns void
language plpgsql as $$
begin
  execute p_sql;
  insert into tunsi_tests.results(label, ok, detail) values (p_label, true, 'ok');
exception when others then
  insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'error: ' || sqlstate || ' ' || sqlerrm);
end $$;

grant execute on all functions in schema tunsi_tests to anon, authenticated;

-- ---------- Fixtures (inserted as the privileged owner role) ----------------

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'test-admin@example.invalid'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'test-intruder@example.invalid');

insert into public.admin_user (user_id) values ('aaaaaaaa-0000-0000-0000-000000000001');

insert into public.entries (id, headword, status) values
  ('e0000000-0000-0000-0000-000000000001', 'TESTpub',   'published'),
  ('e0000000-0000-0000-0000-000000000002', 'TESTdraft', 'draft'),
  ('e0000000-0000-0000-0000-000000000003', 'TESTunpub', 'unpublished'),
  ('e0000000-0000-0000-0000-000000000004', 'TESTpub2',  'published');

insert into public.alternative_spellings (entry_id, spelling) values
  ('e0000000-0000-0000-0000-000000000001', 'TESTaltpub'),
  ('e0000000-0000-0000-0000-000000000002', 'TESTaltdraft');
insert into public.definitions (entry_id, definition) values
  ('e0000000-0000-0000-0000-000000000001', 'TEST definition (published)'),
  ('e0000000-0000-0000-0000-000000000002', 'TEST definition (draft)');
insert into public.related_words (entry_id, related_entry_id, relation) values
  ('e0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000004', 'related'),  -- both published
  ('e0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000002', 'related');  -- one is draft

insert into public.sources (id, title, source_type, url, is_published) values
  ('50000000-0000-0000-0000-000000000001', 'TEST source (published)',   'book', 'https://example.invalid/a', true),
  ('50000000-0000-0000-0000-000000000002', 'TEST source (unpublished)', 'book', 'https://example.invalid/b', false);
insert into public.source_private_notes (source_id, notes) values
  ('50000000-0000-0000-0000-000000000001', 'TEST private note');

insert into public.entry_source_claims (entry_id, source_id, field) values
  ('e0000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001', 'definition'),
  ('e0000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000002', 'origin');

insert into public.orthography_letters (glyph, status) values ('TESTletter-pub', 'published'), ('TESTletter-draft', 'draft');
insert into public.orthography_rules (category, title, status) values
  ('spelling', 'TEST rule published', 'published'), ('spelling', 'TEST rule draft', 'draft');

insert into public.research_notes (id, entry_id, title, status, visibility) values
  ('70000000-0000-0000-0000-000000000001', null, 'TEST article published', 'published', 'public'),
  ('70000000-0000-0000-0000-000000000002', null, 'TEST article draft',     'draft',     'public'),
  ('70000000-0000-0000-0000-000000000003', 'e0000000-0000-0000-0000-000000000001', 'TEST private note on published word', 'published', 'private');

-- ======================= ANONYMOUS VISITOR ==================================
set local role anon;
select set_config('request.jwt.claims', '', true);

select tunsi_tests.rows_is('anon: sees published entries only',          'select 1 from public.entries', 2);
select tunsi_tests.rows_is('anon: cannot see draft entry by id',         $$select 1 from public.entries where id = 'e0000000-0000-0000-0000-000000000002'$$, 0);
select tunsi_tests.rows_is('anon: cannot see unpublished entry by id',   $$select 1 from public.entries where id = 'e0000000-0000-0000-0000-000000000003'$$, 0);
select tunsi_tests.rows_is('anon: alt spellings of drafts hidden',       'select 1 from public.alternative_spellings', 1);
select tunsi_tests.rows_is('anon: definitions of drafts hidden',         'select 1 from public.definitions', 1);
select tunsi_tests.rows_is('anon: relation to a draft word hidden',      'select 1 from public.related_words', 1);
select tunsi_tests.rows_is('anon: only published sources visible',       'select 1 from public.sources', 1);
select tunsi_tests.rows_is('anon: claim to unpublished source hidden',   'select 1 from public.entry_source_claims', 1);
select tunsi_tests.rows_is('anon: only published orthography letters',   'select 1 from public.orthography_letters', 1);
select tunsi_tests.rows_is('anon: only published orthography rules',     'select 1 from public.orthography_rules', 1);
select tunsi_tests.rows_is('anon: only public published research',       'select 1 from public.research_notes', 1);
select tunsi_tests.denied ('anon: cannot read private source notes',     'select * from public.source_private_notes');
select tunsi_tests.denied ('anon: cannot read revision history',         'select * from public.revision_history');
select tunsi_tests.denied ('anon: cannot read admin_user',               'select * from public.admin_user');
select tunsi_tests.denied ('anon: cannot insert entry',
  $$insert into public.entries (headword) values ('TESThack')$$);
select tunsi_tests.denied ('anon: cannot insert source',
  $$insert into public.sources (title, source_type) values ('x', 'book')$$);
select tunsi_tests.denied ('anon: cannot insert into admin_user',
  $$insert into public.admin_user (user_id) values ('bbbbbbbb-0000-0000-0000-000000000002')$$);
select tunsi_tests.denied ('anon: cannot update entries',                $$update public.entries set headword = 'TESThack'$$);
select tunsi_tests.denied ('anon: cannot delete entries',                'delete from public.entries');
select tunsi_tests.denied ('anon: cannot delete sources',                'delete from public.sources');
select tunsi_tests.denied ('anon: cannot write revision history',
  $$insert into public.revision_history (table_name, operation) values ('entries', 'INSERT')$$);
select tunsi_tests.rows_is('anon: search finds published headword',      $$select * from public.search_entries('testpub')$$, 2);
select tunsi_tests.rows_is('anon: search finds published alt spelling',  $$select * from public.search_entries('altpub')$$, 1);
select tunsi_tests.rows_is('anon: search never returns drafts',          $$select * from public.search_entries('draft')$$, 0);
select tunsi_tests.rows_is('anon: search treats % literally',            $$select * from public.search_entries('%')$$, 0);

-- ================= SIGNED-IN BUT NOT THE ADMIN ===============================
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}', true);

select tunsi_tests.rows_is('intruder: still sees published entries only', 'select 1 from public.entries', 2);
select tunsi_tests.rows_is('intruder: cannot see draft entry',           $$select 1 from public.entries where id = 'e0000000-0000-0000-0000-000000000002'$$, 0);
select tunsi_tests.rows_is('intruder: private source notes hidden',      'select 1 from public.source_private_notes', 0);
select tunsi_tests.rows_is('intruder: revision history hidden',          'select 1 from public.revision_history', 0);
select tunsi_tests.denied ('intruder: cannot insert entry (RLS)',        $$insert into public.entries (headword) values ('TESThack')$$);
select tunsi_tests.denied ('intruder: cannot insert source (RLS)',       $$insert into public.sources (title, source_type) values ('x', 'book')$$);
select tunsi_tests.affects('intruder: update touches 0 rows',            $$update public.entries set headword = 'TESThack'$$, 0);
select tunsi_tests.affects('intruder: delete touches 0 rows',            'delete from public.entries', 0);
select tunsi_tests.denied ('intruder: cannot publish a draft by update (draft invisible)',
  $$insert into public.entries (headword, status) values ('TESThack', 'published')$$);
select tunsi_tests.denied ('intruder: cannot become admin',
  $$insert into public.admin_user (user_id) values ('bbbbbbbb-0000-0000-0000-000000000002')$$);
select tunsi_tests.denied ('intruder: cannot read admin_user',           'select * from public.admin_user');
select tunsi_tests.denied ('intruder: cannot write revision history',
  $$insert into public.revision_history (table_name, operation) values ('entries', 'INSERT')$$);

-- ============================ ADMIN ==========================================
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

select tunsi_tests.rows_is('admin: sees all entries incl. drafts',       'select 1 from public.entries', 4);
select tunsi_tests.rows_is('admin: sees all sources',                    'select 1 from public.sources', 2);
select tunsi_tests.rows_is('admin: sees private source notes',           'select 1 from public.source_private_notes', 1);
select tunsi_tests.rows_is('admin: sees all research notes',             'select 1 from public.research_notes', 3);
select tunsi_tests.succeeds('admin: can insert entry (draft)',
  $$insert into public.entries (id, headword) values ('e0000000-0000-0000-0000-0000000000a1', 'TESTnew')$$);
select tunsi_tests.affects ('admin: can edit entry',
  $$update public.entries set part_of_speech = 'noun' where id = 'e0000000-0000-0000-0000-0000000000a1'$$, 1);
select tunsi_tests.affects ('admin: can publish entry',
  $$update public.entries set status = 'published' where id = 'e0000000-0000-0000-0000-0000000000a1'$$, 1);
select tunsi_tests.rows_is ('admin: published_at set automatically',
  $$select 1 from public.entries where id = 'e0000000-0000-0000-0000-0000000000a1' and published_at is not null$$, 1);
select tunsi_tests.denied ('admin: cannot attach a claim directly to a PUBLISHED word (draft revision required, 0009)',
  $$insert into public.entry_source_claims (entry_id, source_id, field, target_table, target_id)
    select entry_id, '50000000-0000-0000-0000-000000000001', 'definition', 'definitions', id
    from public.definitions where definition = 'TEST definition (published)'$$);
select tunsi_tests.succeeds('admin: can attach a source claim to ONE field (draft word)',
  $$insert into public.entries (id, headword) values ('e0000000-0000-0000-0000-0000000000a2', 'TESTclaimdraft');
    insert into public.definitions (id, entry_id, definition) values ('d0000000-0000-0000-0000-0000000000a2', 'e0000000-0000-0000-0000-0000000000a2', 'TEST draft def');
    insert into public.entry_source_claims (entry_id, source_id, field, target_table, target_id)
    values ('e0000000-0000-0000-0000-0000000000a2', '50000000-0000-0000-0000-000000000001', 'definition', 'definitions', 'd0000000-0000-0000-0000-0000000000a2')$$);
select tunsi_tests.fails_with('admin: claim target must exist and belong to the same entry',
  $$insert into public.entry_source_claims (entry_id, source_id, field, target_table, target_id)
    values ('e0000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001', 'definition',
            'definitions', '00000000-0000-0000-0000-00000000dead')$$, '23503');
select tunsi_tests.fails_with('admin: cannot mark entry verified without a source claim',
  $$update public.entries set research_status = 'verified' where id = 'e0000000-0000-0000-0000-0000000000a1'$$, '23514');
select tunsi_tests.denied ('admin: research status of a PUBLISHED word is content (draft revision required, 0009)',
  $$update public.entries set research_status = 'verified' where id = 'e0000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.succeeds('admin: can mark verified once a claim exists (draft word)',
  $$update public.entries set research_status = 'verified' where id = 'e0000000-0000-0000-0000-0000000000a2'$$);
select tunsi_tests.fails_with('admin: javascript: URLs rejected on sources',
  $$insert into public.sources (title, source_type, url) values ('x', 'website', 'javascript:alert(1)')$$, '23514');
select tunsi_tests.fails_with('admin: AI is not a valid source type',
  $$insert into public.sources (title, source_type) values ('x', 'ai_generated')$$, '22P02');
select tunsi_tests.denied ('admin: cannot add a second admin through the API',
  $$insert into public.admin_user (user_id) values ('bbbbbbbb-0000-0000-0000-000000000002')$$);
select tunsi_tests.denied ('admin: admin_user not reachable through the API', 'select * from public.admin_user');
select tunsi_tests.rows_is('admin: revision history recorded edits',
  $$select 1 from public.revision_history where table_name = 'entries' and entry_id = 'e0000000-0000-0000-0000-0000000000a1'$$, 3);
select tunsi_tests.denied ('admin: cannot rewrite revision history', $$update public.revision_history set operation = 'DELETE'$$);
select tunsi_tests.denied ('admin: cannot delete revision history',  'delete from public.revision_history');
select tunsi_tests.affects('admin: can delete entry',
  $$delete from public.entries where id = 'e0000000-0000-0000-0000-0000000000a1'$$, 1);
select tunsi_tests.rows_is('admin: history survives entry deletion',
  $$select 1 from public.revision_history where entry_id = 'e0000000-0000-0000-0000-0000000000a1' and operation = 'DELETE'$$, 1);

-- ======================== OWNER-LEVEL CONSTRAINT CHECKS ======================
-- Even the database owner (SQL editor) cannot create a second administrator.
reset role;
select tunsi_tests.fails_with('owner: singleton constraint blocks a second admin row',
  $$insert into public.admin_user (user_id) values ('bbbbbbbb-0000-0000-0000-000000000002')$$, '23505');

-- ======================== SUMMARY ============================================
select n, case when ok then 'PASS' else 'FAIL' end as result, label, detail
from tunsi_tests.results order by n;

select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tunsi_tests.results;

do $$
begin
  if exists (select 1 from tunsi_tests.results where not ok) then
    raise exception 'RLS TEST SUITE FAILED: % check(s) failed', (select count(*) from tunsi_tests.results where not ok);
  end if;
end $$;

rollback;
