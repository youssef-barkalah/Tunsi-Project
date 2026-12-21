-- =============================================================================
-- Tunsi Project - draft revision + meaning search tests (migration 0009, Stage 3A)
-- One transaction, rolled back at the end. Fixtures are fake test data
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

-- run a data-changing statement under the CURRENT role and check how many rows it changed
create function tunsi_tests.affects(p_label text, p_sql text, p_expected int) returns void language plpgsql as $$
declare n int;
begin
  execute p_sql; get diagnostics n = row_count;
  insert into tunsi_tests.results(label, ok, detail) values (p_label, n = p_expected, 'rows changed: ' || n);
exception when others then
  insert into tunsi_tests.results(label, ok, detail) values (p_label, false, 'error: ' || sqlstate || ' ' || sqlerrm);
end $$;
grant execute on function tunsi_tests.affects(text, text, int) to anon, authenticated;



-- Actors
insert into auth.users (id, email) values ('aaaaaaaa-0000-0000-0000-0000000000a1', 'dict-admin@example.invalid'),
                                          ('bbbbbbbb-0000-0000-0000-0000000000b2', 'dict-other@example.invalid');
insert into public.admin_user (user_id) values ('aaaaaaaa-0000-0000-0000-0000000000a1');


-- ---- fixtures (fake test data; created as the owner role) ----
insert into public.sources (id, title, source_type, is_published) values
  ('50000000-0000-0000-0000-000000000001', 'TEST source', 'book', true);
insert into public.entries (id, headword, status, published_at) values
  ('e3000000-0000-0000-0000-000000000001', 'trev1', 'published', now()),
  ('e3000000-0000-0000-0000-000000000002', 'trev2', 'published', now());
insert into public.entries (id, headword, status) values
  ('e3000000-0000-0000-0000-000000000003', 'trev3', 'draft');
insert into public.definitions (id, entry_id, sense_number, language, definition) values
  ('d3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 1, 'en', 'TEST first sense'),
  ('d3000000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000001', 2, 'en', 'TEST second sense'),
  ('d3000000-0000-0000-0000-000000000009', 'e3000000-0000-0000-0000-000000000002', 1, 'en', 'TEST other word sense'),
  ('d3000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000003', 1, 'en', 'TEST draft word sense');
insert into public.alternative_spellings (id, entry_id, spelling) values
  ('a3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'trev1b');
insert into public.examples (id, entry_id, definition_id, sentence) values
  ('f3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001', 'TEST sentence one');
insert into public.translations (id, entry_id, language, language_name, text) values
  ('c3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'fr', null, 'TEST être'),
  ('c3000000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000001', 'other', 'TESTlang', 'TEST café-xx');
insert into public.pronunciations (id, entry_id, ipa) values ('b3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'tɛst');
insert into public.linguistic_origins (id, entry_id, influence) values ('0a000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'unknown');
insert into public.regional_variations (id, entry_id, region, form) values ('0b000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'Sfax', 'trev1s');
insert into public.related_words (id, entry_id, related_entry_id, relation) values ('0c000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000002', 'related');
insert into public.related_terms (id, entry_id, relation, term) values ('0d000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', 'synonym', 'trevsyn');
insert into public.entry_source_claims (id, entry_id, source_id, field, target_table, target_id) values
  ('0e000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001', 'definition', 'definitions', 'd3000000-0000-0000-0000-000000000001');

-- ======================== THE GUARD (administrator, direct API-style writes) ====
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

select tunsi_tests.denied('guard: admin cannot edit the headword of a published word directly',
  $$update public.entries set headword = 'changed' where id = 'e3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: research status is content (published word)',
  $$update public.entries set research_status = 'verified' where id = 'e3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: confidence note, part of speech, grammatical info are content',
  $$update public.entries set confidence_note = 'x' where id = 'e3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: definitions - update',  $$update public.definitions set definition = 'x' where id = 'd3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: definitions - delete',  $$delete from public.definitions where id = 'd3000000-0000-0000-0000-000000000002'$$);
select tunsi_tests.denied('guard: definitions - insert',  $$insert into public.definitions (entry_id, sense_number, definition) values ('e3000000-0000-0000-0000-000000000001', 9, 'x')$$);
select tunsi_tests.denied('guard: alternative_spellings - update', $$update public.alternative_spellings set spelling = 'x' where id = 'a3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: alternative_spellings - insert', $$insert into public.alternative_spellings (entry_id, spelling) values ('e3000000-0000-0000-0000-000000000001', 'x')$$);
select tunsi_tests.denied('guard: examples - update', $$update public.examples set sentence = 'x' where id = 'f3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: examples - delete', $$delete from public.examples where id = 'f3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: translations - update', $$update public.translations set text = 'x' where id = 'c3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: translations - insert', $$insert into public.translations (entry_id, language, text) values ('e3000000-0000-0000-0000-000000000001', 'en', 'x')$$);
select tunsi_tests.denied('guard: pronunciations - update', $$update public.pronunciations set ipa = 'x' where id = 'b3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: linguistic_origins - update', $$update public.linguistic_origins set influence = 'french' where id = '0a000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: regional_variations - delete', $$delete from public.regional_variations where id = '0b000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: related_words - delete', $$delete from public.related_words where id = '0c000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: related_terms - update', $$update public.related_terms set term = 'x' where id = '0d000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: source claims - delete', $$delete from public.entry_source_claims where id = '0e000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: a child row cannot be moved INTO a published word',
  $$update public.definitions set entry_id = 'e3000000-0000-0000-0000-000000000001', sense_number = 7 where id = 'd3000000-0000-0000-0000-000000000003'$$);
select tunsi_tests.denied('guard: a child row cannot be moved OUT of a published word',
  $$update public.definitions set entry_id = 'e3000000-0000-0000-0000-000000000003', sense_number = 8 where id = 'd3000000-0000-0000-0000-000000000001'$$);

-- Attempts to switch the guard off with settings (these are exactly what an API caller could try to set)
select set_config('tunsi.publishing', 'on', true);
select set_config('tunsi.importing', 'on', true);
select set_config('tunsi.resort', 'on', true);
select set_config('tunsi.revision_publish', 'on', true);
select tunsi_tests.denied('guard: forged settings (publishing/importing/resort) do not bypass - entry',
  $$update public.entries set headword = 'forged' where id = 'e3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: forged settings do not bypass - child table',
  $$update public.definitions set definition = 'forged' where id = 'd3000000-0000-0000-0000-000000000001'$$);
select tunsi_tests.denied('guard: forged settings do not bypass - delete',
  $$delete from public.definitions where id = 'd3000000-0000-0000-0000-000000000002'$$);
select set_config('tunsi.publishing', 'off', true); select set_config('tunsi.importing', 'off', true);
select set_config('tunsi.resort', 'off', true); select set_config('tunsi.revision_publish', 'off', true);

-- Things that stay allowed directly
select tunsi_tests.affects('direct: featured switch on a published word', $$update public.entries set is_featured = true where id = 'e3000000-0000-0000-0000-000000000001'$$, 1);
select tunsi_tests.affects('direct: a never-published (draft) word is edited directly', $$update public.entries set headword = 'trev3x' where id = 'e3000000-0000-0000-0000-000000000003'$$, 1);
select tunsi_tests.affects('direct: children of a draft word are edited directly', $$update public.definitions set definition = 'TEST edited directly' where id = 'd3000000-0000-0000-0000-000000000003'$$, 1);
select tunsi_tests.affects('direct: unpublish a word', $$update public.entries set status = 'unpublished' where id = 'e3000000-0000-0000-0000-000000000002'$$, 1);
select tunsi_tests.affects('direct: unpublished word children can be edited', $$update public.definitions set definition = 'TEST edited while unpublished' where id = 'd3000000-0000-0000-0000-000000000009'$$, 1);
select tunsi_tests.affects('direct: publish it again', $$update public.entries set status = 'published' where id = 'e3000000-0000-0000-0000-000000000002'$$, 1);
select tunsi_tests.denied('guard: unpublish AND change content in one statement is refused',
  $$update public.entries set status = 'unpublished', headword = 'sneaky' where id = 'e3000000-0000-0000-0000-000000000002'$$);
select tunsi_tests.is_true('guard: nothing public changed so far',
  $$(select headword = 'trev1' and research_status = 'needs_research' from public.entries where id = 'e3000000-0000-0000-0000-000000000001')
    and (select definition = 'TEST first sense' from public.definitions where id = 'd3000000-0000-0000-0000-000000000001')$$);

-- ======================== WHO MAY USE THE REVISION FUNCTIONS =====================
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.denied('anon: cannot start a revision', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.denied('anon: cannot read revisions table', $$select * from public.entry_revisions$$);
select tunsi_tests.denied('anon: cannot publish', $$select public.admin_publish_revision(gen_random_uuid())$$);
select tunsi_tests.denied('anon: cannot call internal snapshot helper', $$select public.entry_snapshot('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.denied('anon: cannot call the guard function', $$select public.guard_published_content()$$);
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
select tunsi_tests.denied('non-admin: cannot start a revision', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.denied('non-admin: cannot call internal snapshot helper', $$select public.entry_fingerprint('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.denied('non-admin: cannot call validate helper', $$select public.validate_revision_payload('e3000000-0000-0000-0000-000000000001', '{}')$$);
select tunsi_tests.is_true('non-admin: sees no revisions (RLS)', $$(select count(*) = 0 from public.entry_revisions)$$);
select tunsi_tests.denied('non-admin: cannot write the revisions table directly',
  $$insert into public.entry_revisions (entry_id, revision_no, payload, base_fingerprint) values ('e3000000-0000-0000-0000-000000000001', 99, '{}', 'x')$$);

-- ======================== REVISION LIFECYCLE =====================================
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

select tunsi_tests.denied('admin: cannot write the revisions table directly either',
  $$insert into public.entry_revisions (entry_id, revision_no, payload, base_fingerprint) values ('e3000000-0000-0000-0000-000000000001', 99, '{}', 'x')$$);
select tunsi_tests.fails('start: a draft word needs no revision', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000003')$$);
select tunsi_tests.fails('start: unknown word', $$select public.admin_start_revision(gen_random_uuid())$$);
select tunsi_tests.keep('rev1', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('start: revision 1 is a draft, not stale, holds the whole word',
  $$(select v->>'status' = 'draft' and (v->>'revision_no')::int = 1 and (v->>'is_stale')::boolean = false
          and jsonb_array_length(v->'payload'->'definitions') = 2 and v->'payload'->'entry'->>'headword' = 'trev1'
          and jsonb_array_length(v->'payload'->'entry_source_claims') = 1
     from (select v from tunsi_tests.kv where k = 'rev1') x(v))$$);
select tunsi_tests.is_true('start: payload carries no status / featured / sort key / timestamps',
  $$(select not (v->'payload'->'entry' ? 'status') and not (v->'payload'->'entry' ? 'is_featured') and not (v->'payload'->'entry' ? 'sort_key')
          and not (v->'payload'->'definitions'->0 ? 'created_at')
     from (select v from tunsi_tests.kv where k = 'rev1') x(v))$$);
select tunsi_tests.is_true('start: starting again returns the SAME open draft (one per word)',
  $$(select (public.admin_start_revision('e3000000-0000-0000-0000-000000000001')->>'id') = (select v->>'id' from tunsi_tests.kv where k = 'rev1'))$$);
select tunsi_tests.is_true('start: still only one open draft in the table',
  $$(select count(*) = 1 from public.entry_revisions where entry_id = 'e3000000-0000-0000-0000-000000000001' and status = 'draft')$$);

-- Save an edit: new headword text (decomposed on purpose), research status, changed sense, removed sense,
-- added example, swapped nothing yet
select tunsi_tests.keep('saved1', format($f$select public.admin_save_revision(%L::uuid, %L::jsonb, 'TEST draft note')$f$,
  (select v->>'id' from tunsi_tests.kv where k = 'rev1'),
  jsonb_build_object(
    'entry', jsonb_build_object('headword', 'trev1' || U&'\0323', 'research_status', 'verified'),
    'definitions', jsonb_build_array(
        jsonb_build_object('id', 'd3000000-0000-0000-0000-000000000001', 'definition', 'TEST first sense EDITED'),
        jsonb_build_object('sense_number', 3, 'language', 'en', 'definition', 'TEST brand new sense')),
    'examples', jsonb_build_array(
        jsonb_build_object('id', 'f3000000-0000-0000-0000-000000000001', 'sentence', 'TEST sentence one'),
        jsonb_build_object('sentence', 'TEST second sentence', 'definition_id', 'd3000000-0000-0000-0000-000000000001')),
    'entry_source_claims', jsonb_build_array(
        jsonb_build_object('id', '0e000000-0000-0000-0000-000000000001', 'source_id', '50000000-0000-0000-0000-000000000001', 'field', 'definition',
                           'target_table', 'definitions', 'target_id', 'd3000000-0000-0000-0000-000000000001', 'note', 'TEST claim note kept')))::text));
select tunsi_tests.is_true('save: stored in Unicode NFC (decomposed dot-below became ṣ-style composed form)',
  $$(select (v->'payload'->'entry'->>'headword') = normalize('trev1' || U&'\0323', NFC) from tunsi_tests.kv where k = 'saved1')$$);
select tunsi_tests.is_true('save: note stored', $$(select v->>'note' = 'TEST draft note' from tunsi_tests.kv where k = 'saved1')$$);
select tunsi_tests.is_true('save: THE PUBLIC WORD IS UNCHANGED (headword, status, sense text, sense count)',
  $$(select headword = 'trev1' and research_status = 'needs_research' and status = 'published' from public.entries where id = 'e3000000-0000-0000-0000-000000000001')
    and (select count(*) = 2 and bool_or(definition = 'TEST first sense') from public.definitions where entry_id = 'e3000000-0000-0000-0000-000000000001')$$);

reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.is_true('save: visitors still see the old public word',
  $$(select count(*) = 1 from public.entries where headword = 'trev1') and (select count(*) = 0 from public.entries where headword like 'trev1_')$$);
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- Rejected drafts
select tunsi_tests.fails('save: unknown table', format($f$select public.admin_save_revision(%L::uuid, '{"profiles":[]}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: status cannot be part of a revision', format($f$select public.admin_save_revision(%L::uuid, '{"entry":{"status":"draft"}}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: featured switch cannot be part of a revision', format($f$select public.admin_save_revision(%L::uuid, '{"entry":{"is_featured":true}}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: unknown column', format($f$select public.admin_save_revision(%L::uuid, '{"definitions":[{"hacked":1}]}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: timestamps are not accepted', format($f$select public.admin_save_revision(%L::uuid, '{"definitions":[{"created_at":"2020-01-01"}]}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: a row of another word is refused (by entry_id)', format($f$select public.admin_save_revision(%L::uuid, '{"definitions":[{"entry_id":"e3000000-0000-0000-0000-000000000002","definition":"x"}]}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: a row id that belongs to another word is refused', format($f$select public.admin_save_revision(%L::uuid, '{"definitions":[{"id":"d3000000-0000-0000-0000-000000000009","definition":"steal"}]}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: duplicate ids', format($f$select public.admin_save_revision(%L::uuid, '{"definitions":[{"id":"d3000000-0000-0000-0000-000000000001"},{"id":"d3000000-0000-0000-0000-000000000001"}]}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: wrong value type', format($f$select public.admin_save_revision(%L::uuid, '{"entry":{"research_status":"invented"}}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: not an object', format($f$select public.admin_save_revision(%L::uuid, '[1]')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: too large (> 2 MB)', format($f$select public.admin_save_revision(%L::uuid, jsonb_build_object('entry', jsonb_build_object('headword', repeat('a', 2100000))))$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.is_true('save: refused drafts did not overwrite the stored draft',
  $$(select payload->'entry'->>'research_status' = 'verified' from public.entry_revisions where id = (select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev1'))$$);

-- Diff
select tunsi_tests.keep('diff1', format($f$select public.admin_diff_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.is_true('diff: entry changes listed field by field',
  $$(select v->'entry'->'research_status'->>'old' = 'needs_research' and v->'entry'->'research_status'->>'new' = 'verified' and v->'entry' ? 'headword'
     from tunsi_tests.kv where k = 'diff1')$$);
select tunsi_tests.is_true('diff: definitions - one added, one removed (sense 2), one changed',
  $$(select jsonb_array_length(v->'tables'->'definitions'->'added') = 1 and jsonb_array_length(v->'tables'->'definitions'->'removed') = 1
          and jsonb_array_length(v->'tables'->'definitions'->'changed') = 1 and v->'tables'->'definitions'->'removed'->0->>'id' = 'd3000000-0000-0000-0000-000000000002'
     from tunsi_tests.kv where k = 'diff1')$$);
select tunsi_tests.is_true('diff: tables the draft does not mention are not listed or touched',
  $$(select not (v->'tables' ? 'pronunciations') from tunsi_tests.kv where k = 'diff1')$$);

-- Dry run: tests the publish and changes nothing
select tunsi_tests.keep('dry1', format($f$select public.admin_publish_revision(%L::uuid, 'dry', true)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.is_true('dry run: reports ok', $$(select (v->>'ok')::boolean and (v->>'dry_run')::boolean from tunsi_tests.kv where k = 'dry1')$$);
select tunsi_tests.is_true('dry run: nothing changed (word, revision still a draft, history empty)',
  $$(select headword = 'trev1' from public.entries where id = 'e3000000-0000-0000-0000-000000000001')
    and (select status = 'draft' from public.entry_revisions where id = (select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev1'))
    and (select count(*) = 0 from public.revision_history where entry_id = 'e3000000-0000-0000-0000-000000000001' and operation = 'UPDATE' and table_name = 'definitions')$$);

-- Publish
select tunsi_tests.keep('pub1', format($f$select public.admin_publish_revision(%L::uuid, 'TEST publish note')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.is_true('publish: revision is now published with the note and time',
  $$(select v->>'status' = 'published' and v->>'publish_note' = 'TEST publish note' and v->>'published_at' is not null and v->>'published_by' = 'aaaaaaaa-0000-0000-0000-0000000000a1' from tunsi_tests.kv where k = 'pub1')$$);
select tunsi_tests.is_true('publish: the word changed (NFC headword, research status), status still published',
  $$(select headword = normalize('trev1' || U&'\0323', NFC) and research_status = 'verified' and status = 'published' from public.entries where id = 'e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('publish: sense 1 edited, sense 2 removed, sense 3 added',
  $$(select count(*) = 2 from public.definitions where entry_id = 'e3000000-0000-0000-0000-000000000001')
    and (select definition = 'TEST first sense EDITED' from public.definitions where id = 'd3000000-0000-0000-0000-000000000001')
    and not exists (select 1 from public.definitions where id = 'd3000000-0000-0000-0000-000000000002')
    and exists (select 1 from public.definitions where entry_id = 'e3000000-0000-0000-0000-000000000001' and definition = 'TEST brand new sense' and sense_number = 3)$$);
select tunsi_tests.is_true('publish: the source claim kept its id and its note changed (claims stay attached)',
  $$(select note = 'TEST claim note kept' and target_id = 'd3000000-0000-0000-0000-000000000001' from public.entry_source_claims where id = '0e000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('publish: tables the draft did not mention are untouched (alt spelling, pronunciation, translations, related words)',
  $$(select count(*) = 1 from public.alternative_spellings where id = 'a3000000-0000-0000-0000-000000000001')
    and (select count(*) = 2 from public.translations where entry_id = 'e3000000-0000-0000-0000-000000000001')
    and (select count(*) = 1 from public.related_words where id = '0c000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('publish: example kept id, new example added with its sense link',
  $$(select count(*) = 2 from public.examples where entry_id = 'e3000000-0000-0000-0000-000000000001')
    and exists (select 1 from public.examples where id = 'f3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('publish: the history log recorded the changes with the administrator',
  $$(select count(*) >= 3 from public.revision_history where entry_id = 'e3000000-0000-0000-0000-000000000001'
        and changed_by = 'aaaaaaaa-0000-0000-0000-0000000000a1' and table_name in ('entries', 'definitions'))$$);
select tunsi_tests.is_true('publish: result fingerprint stored',
  $$(select result_fingerprint is not null and result_fingerprint <> base_fingerprint from public.entry_revisions where id = (select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev1'))$$);
select tunsi_tests.fails('publish: a published revision cannot be published again', format($f$select public.admin_publish_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('save: a published revision cannot be edited', format($f$select public.admin_save_revision(%L::uuid, '{}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.fails('discard: a published revision cannot be discarded', format($f$select public.admin_discard_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev1')));
select tunsi_tests.is_true('history: the published revision is still listed',
  $$(select jsonb_array_length(public.admin_list_revisions('e3000000-0000-0000-0000-000000000001')) = 1)$$);

-- Guard still holds after publishing
select tunsi_tests.denied('guard: still refuses direct edits after a publish',
  $$update public.entries set headword = 'again' where id = 'e3000000-0000-0000-0000-000000000001'$$);

-- Second revision: stale detection, discard, atomic failure
select tunsi_tests.keep('rev2', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('revision numbers count up per word', $$(select (v->>'revision_no')::int = 2 from tunsi_tests.kv where k = 'rev2')$$);
select tunsi_tests.keep('saved2', format($f$select public.admin_save_revision(%L::uuid, '{"entry":{"confidence_note":"TEST stale note"}}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev2')));
-- the live word changes some other way after the draft started (restore-like owner action)
reset role;
update public.definitions set definition = 'TEST changed behind the draft' where id = 'd3000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.is_true('stale: the draft is flagged stale', $$(select (public.admin_get_revision((select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev2'))->>'is_stale')::boolean)$$);
select tunsi_tests.fails('stale: publishing a stale draft is refused (not merged)', format($f$select public.admin_publish_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev2')));
select tunsi_tests.is_true('stale: dry run says stale',
  $$(select (public.admin_publish_revision((select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev2'), null, true)->>'stale')::boolean)$$);
select tunsi_tests.is_true('stale: nothing was applied', $$(select confidence_note is null from public.entries where id = 'e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.keep('disc2', format($f$select public.admin_discard_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev2')));
select tunsi_tests.is_true('discard: marked discarded, live word untouched, record kept',
  $$(select v->>'status' = 'discarded' from tunsi_tests.kv where k = 'disc2') and (select confidence_note is null from public.entries where id = 'e3000000-0000-0000-0000-000000000001')
    and (select count(*) = 2 from public.entry_revisions where entry_id = 'e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.fails('discard: a discarded revision cannot be edited', format($f$select public.admin_save_revision(%L::uuid, '{}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev2')));

-- Atomic failure: the draft changes the headword AND adds a broken row; nothing may be applied
select tunsi_tests.keep('rev3', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.keep('saved3', format($f$select public.admin_save_revision(%L::uuid, %L::jsonb)$f$,
  (select v->>'id' from tunsi_tests.kv where k = 'rev3'),
  jsonb_build_object('entry', jsonb_build_object('headword', 'atomicfail'),
                     'pronunciations', jsonb_build_array(jsonb_build_object('notes', 'no ipa and no audio: violates the content check')))::text));
select tunsi_tests.fails('atomic: publishing a draft that breaks a table rule fails', format($f$select public.admin_publish_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev3')));
select tunsi_tests.is_true('atomic: the headword change was rolled back with it',
  $$(select headword <> 'atomicfail' from public.entries where id = 'e3000000-0000-0000-0000-000000000001')
    and (select status = 'draft' from public.entry_revisions where id = (select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev3'))$$);
select tunsi_tests.is_true('atomic: dry run reports the same problem without raising',
  $$(select not (public.admin_publish_revision((select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev3'), null, true)->>'ok')::boolean)$$);
select tunsi_tests.keep('disc3', format($f$select public.admin_discard_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev3')));

-- Reordering senses (two senses swap numbers in one publish)
select tunsi_tests.keep('rev4', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.keep('saved4', format($f$select public.admin_save_revision(%L::uuid, %L::jsonb)$f$,
  (select v->>'id' from tunsi_tests.kv where k = 'rev4'),
  jsonb_build_object('definitions', jsonb_build_array(
      jsonb_build_object('id', 'd3000000-0000-0000-0000-000000000001', 'sense_number', 3),
      (select x from jsonb_array_elements((select payload->'definitions' from public.entry_revisions where id = (select (v->>'id')::uuid from tunsi_tests.kv where k = 'rev4'))) x
        where x->>'sense_number' = '3'  limit 1) || '{"sense_number": 1}'))::text));
select tunsi_tests.keep('pub4', format($f$select public.admin_publish_revision(%L::uuid, 'swap senses')$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev4')));
select tunsi_tests.is_true('reorder: two senses swapped numbers in one publish',
  $$(select (select sense_number from public.definitions where id = 'd3000000-0000-0000-0000-000000000001') = 3
       and (select sense_number from public.definitions where entry_id = 'e3000000-0000-0000-0000-000000000001' and definition = 'TEST brand new sense') = 1)$$);

-- A revision cannot touch another word
select tunsi_tests.is_true('isolation: the other published word is unchanged by all of the above',
  $$(select count(*) = 1 and bool_and(definition = 'TEST edited while unpublished') from public.definitions where entry_id = 'e3000000-0000-0000-0000-000000000002')$$);

-- ======================== UNPUBLISH / DELETE / CASCADE ===========================
select tunsi_tests.keep('rev5', $$select public.admin_start_revision('e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.affects('direct: unpublishing a word with an open draft is allowed', $$update public.entries set status = 'unpublished' where id = 'e3000000-0000-0000-0000-000000000001'$$, 1);
select tunsi_tests.fails('publish: a revision of a no-longer-published word is refused', format($f$select public.admin_publish_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'rev5')));
select tunsi_tests.affects('direct: publishing it again', $$update public.entries set status = 'published' where id = 'e3000000-0000-0000-0000-000000000001'$$, 1);
select tunsi_tests.affects('direct: deleting a whole PUBLISHED word still works (typed-confirm delete in the screen); cascades pass',
  $$delete from public.entries where id = 'e3000000-0000-0000-0000-000000000002'$$, 1);
select tunsi_tests.is_true('cascade: the other word was removed, and the link from word 1 to it went away with it',
  $$(select count(*) = 0 from public.related_words where id = '0c000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.affects('direct: deleting word 1 removes its revisions with it', $$delete from public.entries where id = 'e3000000-0000-0000-0000-000000000001'$$, 1);
select tunsi_tests.is_true('cascade: revisions of the deleted word are gone', $$(select count(*) = 0 from public.entry_revisions where entry_id = 'e3000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('cascade: history of the deleted word remains in the append-only log',
  $$(select count(*) > 3 from public.revision_history where entry_id = 'e3000000-0000-0000-0000-000000000001')$$);

reset role;
-- ======================== MEANING SEARCH (accent-insensitive, English and French only) ========
insert into public.entries (id, headword, status, published_at) values
  ('e4000000-0000-0000-0000-000000000001', 'tsearchw', 'published', now()),
  ('e4000000-0000-0000-0000-000000000002', 'tsearchx', 'published', now()),
  ('e4000000-0000-0000-0000-000000000003', 'tsṣearch', 'published', now()),
  ('e4000000-0000-0000-0000-000000000004', 'tsearch', 'published', now());
insert into public.translations (entry_id, language, language_name, text) values
  ('e4000000-0000-0000-0000-000000000001', 'fr', null, 'être humain'),
  ('e4000000-0000-0000-0000-000000000001', 'en', null, 'a Café near the Façade'),
  ('e4000000-0000-0000-0000-000000000002', 'other', 'TESTlang', 'été');
insert into public.definitions (entry_id, sense_number, language, definition) values
  ('e4000000-0000-0000-0000-000000000002', 1, 'fr', 'Un cœur très généreux'),
  ('e4000000-0000-0000-0000-000000000003', 1, 'en', 'compare the word ṣearchnote in another sense'),
  ('e4000000-0000-0000-0000-000000000004', 1, 'en', 'plain');
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.is_true('meaning: "etre" finds French "être humain" (accent-insensitive)',
  $$(select count(*) = 1 and min(matched_form) = 'être humain' and min(matched_kind) = 'translation' from public.search_dictionary('etre'))$$);
select tunsi_tests.is_true('meaning: "ÊTRE" and "être" find it too',
  $$(select count(*) = 1 from public.search_dictionary('ÊTRE')) and (select count(*) = 1 from public.search_dictionary('être'))$$);
select tunsi_tests.is_true('meaning: "cafe facade" style - English accents fold both ways',
  $$(select count(*) = 1 from public.search_dictionary('cafe')) and (select count(*) = 1 from public.search_dictionary('façade'))$$);
select tunsi_tests.is_true('meaning: oe/ae ligatures fold (coeur finds cœur)',
  $$(select count(*) = 1 and min(matched_kind) = 'definition' from public.search_dictionary('coeur'))$$);
select tunsi_tests.is_true('meaning: original spelling is returned, not the folded text',
  $$(select bool_and(matched_form like '%être%' or matched_form like '%Café%' or matched_form like '%cœur%') from public.search_dictionary('cafe') s) $$);
select tunsi_tests.is_true('meaning: a translation in another language stays strict ("ete" does not find "été")',
  $$(select count(*) = 0 from public.search_dictionary('ete')) and (select count(*) = 1 from public.search_dictionary('été'))$$);
select tunsi_tests.is_true('strict: query "tsearch" (plain s) finds plain-s headwords and never the ṣ word',
  $$(select count(*) = 3 and not bool_or(headword = 'tsṣearch') from public.search_dictionary('tsearch'))$$);
select tunsi_tests.is_true('strict: query with plain s does not match a headword spelled with ṣ',
  $$(select not exists (select 1 from public.search_dictionary('tssearch') where headword = 'tsṣearch')) and (select count(*) = 1 from public.search_dictionary('tsṣearch') where headword = 'tsṣearch')$$);
select tunsi_tests.is_true('strict: Tunsi word quoted inside an English definition is NOT folded ("searchnote" does not find "ṣearchnote")',
  $$(select count(*) = 0 from public.search_dictionary('searchnote')) and (select count(*) = 1 from public.search_dictionary('ṣearchnote'))$$);
select tunsi_tests.is_true('fold function never touches Tunsi letters',
  $$public.fold_meaning('ṢṣȚțĦħĞğƐɛ') = 'ṣṣțțħħğğɛɛ'$$);
select tunsi_tests.is_true('fold function: accents of English/French fold, case folds',
  $$public.fold_meaning('ÉCOLE À Çà Œuvre') = 'ecole a ca oeuvre'$$);
reset role;

-- ======================== BACKUP ================================================
insert into public.entries (id, headword, status, published_at) values ('e5000000-0000-0000-0000-000000000001', 'trevbk', 'published', now());
insert into public.entry_revisions (entry_id, revision_no, payload, base_fingerprint) values ('e5000000-0000-0000-0000-000000000001', 1, '{"entry":{}}', 'x');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.keep('export', $$select public.admin_export_archive()$$);
select tunsi_tests.is_true('backup: the export includes revisions', $$(select (v->'counts'->>'entry_revisions')::int >= 1 from tunsi_tests.kv where k = 'export')$$);
select tunsi_tests.is_true('backup: dry-run import of that export is OK', $$(select (public.admin_import_archive((select v from tunsi_tests.kv where k = 'export'), 'overwrite', true)->>'ok')::boolean)$$);
select tunsi_tests.is_true('backup: an OLD archive without entry_revisions still imports (dry run)',
  $$(select (public.admin_import_archive((select v - 'counts' || jsonb_build_object('tables', (v->'tables') - 'entry_revisions') from tunsi_tests.kv where k = 'export'), 'insert_only', true)->>'ok')::boolean)$$);
select tunsi_tests.is_true('backup: overwrite import of a PUBLISHED revision row works (restore bypasses the record lock)',
  $$(select (public.admin_import_archive((select v from tunsi_tests.kv where k = 'export'), 'overwrite', false)->>'ok')::boolean)$$);
reset role;

-- ======================== SUMMARY ============================================
select n, case when ok then 'PASS' else 'FAIL' end as result, label, detail
from tunsi_tests.results order by n;
select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tunsi_tests.results;

do $$
begin
  if exists (select 1 from tunsi_tests.results where not ok) then
    raise exception 'REVISION TEST SUITE FAILED: % check(s) failed', (select count(*) from tunsi_tests.results where not ok);
  end if;
end $$;

rollback;
