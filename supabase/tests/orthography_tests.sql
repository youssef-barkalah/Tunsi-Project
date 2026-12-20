-- =============================================================================
-- Tunsi Project - orthography foundation tests (migrations 0006, 0007)
-- One transaction, rolled back at the end. Reference: docs/orthography/*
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


-- ======================== SEEDED CONTENT (migration 0007) =====================
-- Source of truth: docs/orthography/TUNSI_ORTHOGRAPHY_v0.3.md + DECISIONS.md.
select tunsi_tests.is_true('seed: 27 core letters + 1 auxiliary',
  $$(select count(*) filter (where kind <> 'auxiliary') = 27 and count(*) filter (where kind = 'auxiliary') = 1 from public.orthography_letters)$$);
select tunsi_tests.is_true('seed: uppercase alphabet is exactly the v0.3 list, in order',
  $$(select string_agg(uppercase, ' ' order by sort_order) = 'A B D E F G H Ħ I J K L M N Q R S Ṣ T Ț U W X Y Z Ğ Ɛ'
     from public.orthography_letters where kind <> 'auxiliary')$$);
select tunsi_tests.is_true('seed: lowercase alphabet is exactly the v0.3 list',
  $$(select string_agg(glyph, ' ' order by sort_order) = 'a b d e f g h ħ i j k l m n q r s ṣ t ț u w x y z ğ ɛ'
     from public.orthography_letters where kind <> 'auxiliary')$$);
select tunsi_tests.is_true('seed: Ṣ sorts directly after S, Ț directly after T',
  $$(select (select sort_order from public.orthography_letters where glyph='ṣ') = (select sort_order from public.orthography_letters where glyph='s') + 10
      and (select sort_order from public.orthography_letters where glyph='ț') = (select sort_order from public.orthography_letters where glyph='t') + 10)$$);
select tunsi_tests.is_true('seed: exactly G J Q S Ṣ T Ț U X are established letters',
  $$(select string_agg(uppercase, ' ' order by sort_order) = 'G J Q S Ṣ T Ț U X'
     from public.orthography_letters where resolution = 'established')$$);
select tunsi_tests.is_true('seed: Ğ and Ɛ are only PROPOSED',
  $$(select count(*) = 2 from public.orthography_letters where glyph in ('ğ','ɛ') and resolution = 'proposed')$$);
select tunsi_tests.is_true('seed: Ħ is unresolved and has NO sound value assigned',
  $$(select resolution = 'unresolved' and cardinality(ipa_values) = 0 from public.orthography_letters where glyph = 'ħ')$$);
select tunsi_tests.is_true('seed: H, A, E, I have no invented sound value',
  $$(select bool_and(cardinality(ipa_values) = 0) from public.orthography_letters where glyph in ('h','a','e','i'))$$);
select tunsi_tests.is_true('seed: only the 11 letters with a documented sound carry one',
  $$(select count(*) = 11 and string_agg(uppercase, ' ' order by sort_order) = 'G J Q S Ṣ T Ț U X Ğ Ɛ'
     from public.orthography_letters where cardinality(ipa_values) > 0)$$);
select tunsi_tests.is_true('seed: documented sounds are exactly as written',
  $$(select (array_agg(ipa_values[1] order by sort_order)) = array['g','ʒ','q','s','sˤ','t','tˤ','u','ʃ','ɣ','ʕ']
     from public.orthography_letters where cardinality(ipa_values) > 0)$$);
select tunsi_tests.is_true('seed: auxiliary C is partially established, not in the core list',
  $$(select kind = 'auxiliary' and resolution = 'partially_established' from public.orthography_letters where glyph = 'c')$$);
select tunsi_tests.is_true('seed: every seeded letter and rule is a DRAFT (nothing public until the owner publishes)',
  $$(select not exists (select 1 from public.orthography_letters where status <> 'draft')
        and not exists (select 1 from public.orthography_rules where status <> 'draft'))$$);
select tunsi_tests.is_true('seed: 10 rules; 2 established, 5 unresolved, 2 provisional, 1 partially established',
  $$(select count(*) = 10 and count(*) filter (where resolution='established') = 2
       and count(*) filter (where resolution='unresolved') = 5 and count(*) filter (where resolution='provisional') = 2
       and count(*) filter (where resolution='partially_established') = 1 from public.orthography_rules)$$);
select tunsi_tests.is_true('seed: the four open questions are NOT established',
  $$(select bool_and(resolution <> 'established') from public.orthography_rules
     where title like 'Ħ%' or title like 'Initial vowels%' or title like 'Vowel inventory%' or title like 'Other Arabic-derived%' or title like 'Gemination%' or title like 'Auxiliary letter C%' or title like 'Unspecified letter values%')$$);
select tunsi_tests.is_true('seed: special letters use the exact code points from the supplied file (section 7.2)',
  $$(select (select glyph from public.orthography_letters where uppercase = E'\u1E62') = E'\u1E63'
        and (select glyph from public.orthography_letters where uppercase = E'\u021A') = E'\u021B'
        and (select glyph from public.orthography_letters where uppercase = E'\u0126') = E'\u0127'
        and (select glyph from public.orthography_letters where uppercase = E'\u011E') = E'\u011F'
        and (select glyph from public.orthography_letters where uppercase = E'\u0190') = E'\u025B')$$);
select tunsi_tests.is_true('seed: unspecified letters say so in the file''s words (no guessed pronunciation)',
  $$(select bool_and(description like '%not specified in this draft%') from public.orthography_letters where glyph in ('b','d','f','k','l','m','n','r','w','y','z')
     and (select bool_and(description like '%require documentation%') from public.orthography_letters where glyph in ('a','e','i')))$$);
select tunsi_tests.is_true('seed: no Arabic-script field exists on letters (Arabic only appears inside description text)',
  $$(select not exists (select 1 from information_schema.columns where table_schema='public' and table_name='orthography_letters' and column_name ~* 'arab'))$$);

-- idempotent: running the seed again changes nothing
create temp table before_counts as select (select count(*) from public.orthography_letters) l, (select count(*) from public.orthography_rules) r;
\ir ../migrations/0007_seed_orthography_v0_3.sql
select tunsi_tests.is_true('seed: re-running 0007 adds nothing',
  $$(select (select count(*) from public.orthography_letters) = l and (select count(*) from public.orthography_rules) = r from before_counts)$$);

-- ======================== VISIBILITY ==========================================
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.is_true('anon: sees NO draft letters', $$(select count(*) = 0 from public.orthography_letters)$$);
select tunsi_tests.is_true('anon: sees NO draft rules',   $$(select count(*) = 0 from public.orthography_rules)$$);
reset role;
select tunsi_tests.is_true('functions: NFC trigger function is not callable by anon/authenticated',
  $$(select not has_function_privilege('anon', 'public.normalize_nfc_columns()', 'execute')
        and not has_function_privilege('authenticated', 'public.normalize_nfc_columns()', 'execute'))$$);

-- ======================== SPECIAL CHARACTERS & NFC ============================
insert into public.entries (id, headword, status) values
  ('e1000000-0000-0000-0000-000000000001', 'sax',               'published'),
  ('e1000000-0000-0000-0000-000000000002', E'\u1E63ax',         'published'),   -- ṣax
  ('e1000000-0000-0000-0000-000000000003', 'tax',               'published'),
  ('e1000000-0000-0000-0000-000000000004', E'\u021Bax',         'published'),   -- ţax with comma below (Ț)
  ('e1000000-0000-0000-0000-000000000005', E'\u0126ax',         'published'),   -- Ħax
  ('e1000000-0000-0000-0000-000000000006', E'\u011Eax',         'published'),   -- Ğax
  ('e1000000-0000-0000-0000-000000000007', E'\u0190ax',         'published');   -- Ɛax

select tunsi_tests.is_true('special chars: Ħ Ṣ Ț Ğ Ɛ are stored and returned unchanged',
  $$(select string_agg(headword, ',' order by id) = E'sax,\u1E63ax,tax,\u021Bax,\u0126ax,\u011Eax,\u0190ax' from public.entries where id::text like 'e1000000%')$$);

set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.is_true('search: plain "s" does NOT find ṣax (S and Ṣ stay distinct)',
  $$(select count(*) = 1 and bool_and(headword = 'sax') from public.search_entries('s') where headword like '%ax')$$);
select tunsi_tests.is_true('search: "ṣ" finds only ṣax',
  $$(select count(*) = 1 and bool_and(headword = E'\u1E63ax') from public.search_entries(E'\u1E63') where headword like '%ax')$$);
select tunsi_tests.is_true('search: plain "t" does NOT find the Ț entry (T and Ț stay distinct)',
  $$(select count(*) = 1 and bool_and(headword = 'tax') from public.search_entries('t') where headword like '%ax')$$);
select tunsi_tests.is_true('search: "ț" finds only the Ț entry',
  $$(select count(*) = 1 and bool_and(headword = E'\u021Bax') from public.search_entries(E'\u021B') where headword like '%ax')$$);
select tunsi_tests.is_true('search: case-insensitive for special letters (Ṣ finds ṣax, Ħ finds Ħax, Ɛ finds Ɛax, Ğ finds Ğax)',
  $$(select (select count(*) from public.search_entries(E'\u1E62')) = 1
        and (select count(*) from public.search_entries(E'\u0127ax')) = 1
        and (select count(*) from public.search_entries(E'\u025Bax')) = 1
        and (select count(*) from public.search_entries(E'\u011Fax')) = 1)$$);
select tunsi_tests.is_true('search: a query typed as base letter + combining dot (decomposed Ṣ) finds ṣax',
  $$(select count(*) = 1 and bool_and(headword = E'\u1E63ax') from public.search_entries('s' || chr(803)))$$);
reset role;

-- NFC on save
insert into public.entries (id, headword, status) values
  ('e1000000-0000-0000-0000-000000000010', 's' || chr(803) || 'ub', 'published');   -- decomposed ṣub
select tunsi_tests.is_true('NFC: decomposed Ṣ (s + U+0323) is stored as the single character Ṣ',
  $$(select headword = E'\u1E63ub' and char_length(headword) = 3 from public.entries where id = 'e1000000-0000-0000-0000-000000000010')$$);
select tunsi_tests.is_true('NFC: stored decomposed input equals precomposed (one value, not two)',
  $$(select count(*) = 1 from public.entries where headword = E'\u1E63ub')$$);
select tunsi_tests.is_true('NFC: it does NOT merge distinct letters (ṣ stays different from s)',
  $$(select normalize(E'\u1E63', NFC) <> 's' and normalize(E'\u021B', NFC) <> 't')$$);
insert into public.entries (id, headword) values ('e1000000-0000-0000-0000-000000000011', E'\u0162ax');
select tunsi_tests.is_true('NFC: look-alike Ţ (cedilla, U+0162) is stored AS TYPED, never silently converted to Ț',
  $$(select headword = E'\u0162ax' from public.entries where id = 'e1000000-0000-0000-0000-000000000011')$$);
-- other normalised fields
insert into public.alternative_spellings (entry_id, spelling) values ('e1000000-0000-0000-0000-000000000001', 'z' || chr(803));
select tunsi_tests.is_true('NFC: alternative spellings are normalised too',
  $$(select spelling = E'\u1E93' from public.alternative_spellings where entry_id = 'e1000000-0000-0000-0000-000000000001')$$);
update public.entries set headword = 's' || chr(803) || 'ub2' where id = 'e1000000-0000-0000-0000-000000000010';
select tunsi_tests.is_true('NFC: also applied on UPDATE',
  $$(select headword = E'\u1E63ub2' from public.entries where id = 'e1000000-0000-0000-0000-000000000010')$$);

-- ======================== NEW STATUSES THROUGH THE ADMIN API ===================
insert into auth.users (id, email) values ('aaaaaaaa-0000-0000-0000-0000000000a1', 'orth-admin@example.invalid'),
                                          ('bbbbbbbb-0000-0000-0000-0000000000b2', 'orth-other@example.invalid');
insert into public.admin_user (user_id) values ('aaaaaaaa-0000-0000-0000-0000000000a1');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
select tunsi_tests.affects('non-admin: attempt to mark Ğ established changes 0 rows',
  $$update public.orthography_letters set resolution = 'established' where glyph = E'\u011F'$$, 0);
reset role;
select tunsi_tests.is_true('Ğ is still only proposed after the non-admin attempt',
  $$(select resolution = 'proposed' from public.orthography_letters where glyph = E'\u011F')$$);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.affects('admin: can record the new statuses (H -> provisional)',
  $$update public.orthography_letters set resolution = 'provisional' where glyph = 'h'$$, 1);
select tunsi_tests.is_true('admin: overview counts everything not established as open',
  $$(select (public.admin_overview()->>'orthography_unresolved')::int = (select count(*) from public.orthography_letters where resolution <> 'established') + (select count(*) from public.orthography_rules where resolution <> 'established'))$$);
select tunsi_tests.fails('admin: an invalid status is still rejected',
  $$update public.orthography_letters set resolution = 'finalized' where glyph = 'h'$$);
select tunsi_tests.fails('admin: an invalid letter kind is still rejected',
  $$update public.orthography_letters set kind = 'arabic_script' where glyph = 'h'$$);
reset role;
select tunsi_tests.is_true('history: the admin status change was logged',
  $$(select count(*) >= 1 from public.revision_history where table_name = 'orthography_letters' and operation = 'UPDATE')$$);

-- ======================== SUMMARY ============================================
select n, case when ok then 'PASS' else 'FAIL' end as result, label, detail
from tunsi_tests.results order by n;
select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tunsi_tests.results;

do $$
begin
  if exists (select 1 from tunsi_tests.results where not ok) then
    raise exception 'ORTHOGRAPHY TEST SUITE FAILED: % check(s) failed', (select count(*) from tunsi_tests.results where not ok);
  end if;
end $$;

rollback;
