-- =============================================================================
-- Tunsi Project - word document tests (migration 0010, Stage 3B)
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


set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- create
select tunsi_tests.fails('create: a word needs a headword', $$select public.admin_create_word('{"entry":{"headword":"  "}}')$$);
select tunsi_tests.fails('create: no document at all', $$select public.admin_create_word(null)$$);
select tunsi_tests.fails('create: unknown part of a document', $$select public.admin_create_word('{"entry":{"headword":"x"},"users":[]}')$$);
select tunsi_tests.fails('create: status cannot be sent', $$select public.admin_create_word('{"entry":{"headword":"x","status":"published"}}')$$);
select tunsi_tests.keep('w1', $$select public.admin_create_word(jsonb_build_object(
  'entry', jsonb_build_object('headword', 'twb1', 'research_status', 'needs_research', 'category_id', (select id from public.categories where key = 'noun')),
  'definitions', jsonb_build_array(jsonb_build_object('sense_number', 1, 'language', 'en', 'definition', 'TEST sense one'),
                                   jsonb_build_object('sense_number', 2, 'language', 'fr', 'definition', 'TEST sens deux')),
  'translations', jsonb_build_array(jsonb_build_object('language', 'other', 'language_name', 'TESTlang', 'text', 'TEST t1')),
  'related_terms', jsonb_build_array(jsonb_build_object('relation', 'synonym', 'term', 'twbsyn')),
  'linguistic_origins', jsonb_build_array(jsonb_build_object('influence', 'other', 'other_language_name', 'TESTorigin', 'confidence', 'low'))))$$);
select tunsi_tests.is_true('create: always a DRAFT, with every row stored',
  $$(select v->>'status' = 'draft' and jsonb_array_length(v->'document'->'definitions') = 2 and jsonb_array_length(v->'document'->'translations') = 1
          and jsonb_array_length(v->'document'->'related_terms') = 1 and v->'document'->'entry'->>'headword' = 'twb1' and jsonb_typeof(v->'revision') = 'null'
     from tunsi_tests.kv where k = 'w1')$$);
select tunsi_tests.is_true('create: rows are in the real tables, defaults applied',
  $$(select count(*) = 2 from public.definitions where entry_id = ((select v->>'id' from tunsi_tests.kv where k = 'w1')::uuid))
    and (select info_type = 'unverified' from public.translations where entry_id = ((select v->>'id' from tunsi_tests.kv where k = 'w1')::uuid))$$);
select tunsi_tests.fails('create: a broken row rolls the whole word back',
  $$select public.admin_create_word('{"entry":{"headword":"twbatomic"},"translations":[{"language":"other","text":"no name"}]}')$$);
select tunsi_tests.is_true('create: ...and left no half-created word', $$(select count(*) = 0 from public.entries where headword = 'twbatomic')$$);
select tunsi_tests.fails('create: the "Other" origin needs a language name',
  $$select public.admin_create_word('{"entry":{"headword":"twbatomic2"},"linguistic_origins":[{"influence":"other"}]}')$$);

-- a source claim on a row created in the SAME document, and "verified" together with that claim
insert into public.sources (id, title, source_type, is_published) values ('50000000-0000-0000-0000-0000000000f1', 'TEST source for words', 'book', true);
select tunsi_tests.keep('w2', $$select public.admin_create_word(jsonb_build_object(
  'entry', jsonb_build_object('headword', 'twb2', 'research_status', 'verified'),
  'definitions', jsonb_build_array(jsonb_build_object('id', 'd7000000-0000-0000-0000-000000000001', 'sense_number', 1, 'language', 'en', 'definition', 'TEST claimed sense')),
  'entry_source_claims', jsonb_build_array(jsonb_build_object('source_id', '50000000-0000-0000-0000-0000000000f1', 'field', 'definition',
      'target_table', 'definitions', 'target_id', 'd7000000-0000-0000-0000-000000000001', 'locator', 'p. 1'))))$$);
select tunsi_tests.is_true('create: a claim on a row of the same document works, and verified is accepted with its claim',
  $$(select v->>'status' = 'draft' and v->'document'->'entry'->>'research_status' = 'verified' and jsonb_array_length(v->'document'->'entry_source_claims') = 1
          and v->'document'->'entry_source_claims'->0->>'target_id' = 'd7000000-0000-0000-0000-000000000001' from tunsi_tests.kv where k = 'w2')$$);
select tunsi_tests.fails('create: "verified" without any claim is still refused',
  $$select public.admin_create_word('{"entry":{"headword":"twbnoclaim","research_status":"verified"}}')$$);
select tunsi_tests.fails('create: a claim pointing at a row that is not in the word is refused',
  $$select public.admin_create_word('{"entry":{"headword":"twbbadclaim"},"entry_source_claims":[{"source_id":"50000000-0000-0000-0000-0000000000f1","field":"definition","target_table":"definitions","target_id":"d7000000-0000-0000-0000-0000000000ee"}]}')$$);

-- save a draft word directly
select tunsi_tests.keep('w1b', format($f$select public.admin_save_word(%L::uuid, %L::jsonb)$f$,
  (select v->>'id' from tunsi_tests.kv where k = 'w1'),
  jsonb_build_object('entry', jsonb_build_object('headword', 'twb1' || U&'\0323'),
    'definitions', jsonb_build_array(jsonb_build_object('id', (select v->'document'->'definitions'->0->>'id' from tunsi_tests.kv where k = 'w1'), 'definition', 'TEST sense one EDITED')),
    'translations', '[]'::jsonb)::text));
select tunsi_tests.is_true('save draft: edits applied, removed rows gone, headword NFC, status still draft',
  $$(select v->>'status' = 'draft' and jsonb_array_length(v->'document'->'definitions') = 1 and jsonb_array_length(v->'document'->'translations') = 0
          and v->'document'->'entry'->>'headword' = normalize('twb1' || U&'\0323', NFC) and jsonb_array_length(v->'document'->'related_terms') = 1
     from tunsi_tests.kv where k = 'w1b')$$);
select tunsi_tests.fails('save draft: empty headword refused', format($f$select public.admin_save_word(%L::uuid, '{"entry":{"headword":""}}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'w1')));
select tunsi_tests.fails('save draft: unknown word', $$select public.admin_save_word(gen_random_uuid(), '{}')$$);

-- published words are refused by admin_save_word
select tunsi_tests.affects('direct: publish the word (status change)', format($f$update public.entries set status = 'published' where id = %L$f$, (select v->>'id' from tunsi_tests.kv where k = 'w1')), 1);
select tunsi_tests.denied('save word: a PUBLISHED word is refused (revision required)',
  format($f$select public.admin_save_word(%L::uuid, '{"entry":{"headword":"sneaky"}}')$f$, (select v->>'id' from tunsi_tests.kv where k = 'w1')));
select tunsi_tests.is_true('get: published word reports status, document and no revision yet',
  $$(select v->>'status' = 'published' and jsonb_typeof(v->'revision') = 'null' from (select public.admin_get_word((select (v->>'id')::uuid from tunsi_tests.kv where k = 'w1')) v) x)$$);
select tunsi_tests.keep('r1', format($f$select public.admin_start_revision(%L::uuid)$f$, (select v->>'id' from tunsi_tests.kv where k = 'w1')));
select tunsi_tests.is_true('get: the open revision is reported (without payload would be too big: payload is included)',
  $$(select public.admin_get_word((select (v->>'id')::uuid from tunsi_tests.kv where k = 'w1'))->'revision'->>'id' = (select v->>'id' from tunsi_tests.kv where k = 'r1'))$$);

-- who may call
reset role;
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.denied('anon: cannot create a word', $$select public.admin_create_word('{"entry":{"headword":"x"}}')$$);
select tunsi_tests.denied('anon: cannot get a word', $$select public.admin_get_word(gen_random_uuid())$$);
select tunsi_tests.denied('anon: cannot save a word', $$select public.admin_save_word(gen_random_uuid(), '{}')$$);
select tunsi_tests.denied('anon: cannot call the shared apply helper', $$select public.apply_word_document(gen_random_uuid(), '{}')$$);
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
select tunsi_tests.denied('non-admin: cannot create a word', $$select public.admin_create_word('{"entry":{"headword":"x"}}')$$);
select tunsi_tests.denied('non-admin: cannot save a word', $$select public.admin_save_word(gen_random_uuid(), '{}')$$);
select tunsi_tests.denied('non-admin: cannot call the shared apply helper', $$select public.apply_word_document(gen_random_uuid(), '{}')$$);
reset role;

-- ======================== SUMMARY ============================================
select n, case when ok then 'PASS' else 'FAIL' end as result, label, detail
from tunsi_tests.results order by n;
select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tunsi_tests.results;

do $$
begin
  if exists (select 1 from tunsi_tests.results where not ok) then
    raise exception 'WORD TEST SUITE FAILED: % check(s) failed', (select count(*) from tunsi_tests.results where not ok);
  end if;
end $$;

rollback;
