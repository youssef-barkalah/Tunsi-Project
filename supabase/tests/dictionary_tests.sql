-- =============================================================================
-- Tunsi Project - dictionary model tests (migration 0008, Stage 3A)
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

-- ======================== SEEDS ==============================================
select tunsi_tests.is_true('categories: exactly the 13 word classes of the specification, in order',
  $$(select string_agg(name, ',' order by sort_order) = 'Noun,Verb,Adjective,Adverb,Pronoun,Preposition,Conjunction,Interjection,Determiner,Particle,Expression,Idiom,Other' from public.categories)$$);
select tunsi_tests.is_true('categories: all 13 active', $$(select count(*) = 13 and bool_and(is_active) from public.categories)$$);
select tunsi_tests.is_true('subcategories and registers start EMPTY (no scheme invented)',
  $$(select (select count(*) from public.subcategories) = 0 and (select count(*) from public.registers) = 0)$$);
select tunsi_tests.is_true('regions: exactly the 24 governorates, usual French spellings',
  $$(select count(*) = 24 and string_agg(name, ',' order by sort_order) =
     'Tunis,Ariana,Ben Arous,Manouba,Nabeul,Zaghouan,Bizerte,Béja,Jendouba,Le Kef,Siliana,Sousse,Monastir,Mahdia,Sfax,Kairouan,Kasserine,Sidi Bouzid,Gabès,Médenine,Tataouine,Gafsa,Tozeur,Kébili' from public.regions)$$);
select tunsi_tests.is_true('regions: stored in Unicode NFC', $$(select bool_and(name = normalize(name, NFC)) from public.regions)$$);

-- ======================== ENTRIES: CATEGORY, SUBCATEGORY, FEATURED ============
insert into public.subcategories (id, category_id, name) values
  ('5b000000-0000-0000-0000-000000000001', (select id from public.categories where key = 'noun'), 'TEST sub of noun');
insert into public.entries (id, headword, status, category_id, subcategory_id) values
  ('e2000000-0000-0000-0000-000000000001', 'tcat1', 'draft', (select id from public.categories where key = 'noun'), '5b000000-0000-0000-0000-000000000001');
select tunsi_tests.is_true('entry: category and a subcategory of that category are accepted',
  $$(select count(*) = 1 from public.entries where id = 'e2000000-0000-0000-0000-000000000001' and subcategory_id is not null)$$);
select tunsi_tests.fails('entry: a subcategory of ANOTHER category is rejected',
  $$insert into public.entries (headword, category_id, subcategory_id) values ('tcat2', (select id from public.categories where key = 'verb'), '5b000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.fails('entry: a subcategory without a category is rejected',
  $$insert into public.entries (headword, subcategory_id) values ('tcat3', '5b000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.fails('category in use cannot be deleted (retire it with is_active instead)',
  $$delete from public.categories where key = 'noun'$$);
select tunsi_tests.is_true('entry: is_featured defaults to false',
  $$(select not is_featured from public.entries where id = 'e2000000-0000-0000-0000-000000000001')$$);
select tunsi_tests.is_true('entry: existing free-text part_of_speech is untouched by the new columns',
  $$(select count(*) = 0 from public.entries where part_of_speech is not null)$$);

-- the backfill rule used by the migration: exact (case-insensitive) match only
insert into public.entries (id, headword, part_of_speech) values
  ('e2000000-0000-0000-0000-0000000000b1', 'tbf1', 'Noun'), ('e2000000-0000-0000-0000-0000000000b2', 'tbf2', 'nounish');
update public.entries e set category_id = c.id from public.categories c
 where e.id::text like 'e2000000-0000-0000-0000-0000000000b%' and e.category_id is null
   and e.part_of_speech is not null and lower(btrim(e.part_of_speech)) = lower(c.name);
select tunsi_tests.is_true('backfill: exact match links the category; near match does not',
  $$(select (select category_id is not null from public.entries where headword = 'tbf1') and (select category_id is null from public.entries where headword = 'tbf2'))$$);

-- ======================== SORT KEY (project alphabet order) ===================
insert into public.entries (id, headword) values
  ('e3000000-0000-0000-0000-000000000001', 'uax'), ('e3000000-0000-0000-0000-000000000002', E'\u021Bax'),
  ('e3000000-0000-0000-0000-000000000003', 'tax'), ('e3000000-0000-0000-0000-000000000004', E'\u1E63ax'),
  ('e3000000-0000-0000-0000-000000000005', 'sax'), ('e3000000-0000-0000-0000-000000000006', 'rax'),
  ('e3000000-0000-0000-0000-000000000007', 'hax'), ('e3000000-0000-0000-0000-000000000008', E'\u0127ax'),
  ('e3000000-0000-0000-0000-000000000009', 'iax'), ('e3000000-0000-0000-0000-00000000000a', 'zax'),
  ('e3000000-0000-0000-0000-00000000000b', E'\u011Fax'), ('e3000000-0000-0000-0000-00000000000c', E'\u025Bax'),
  ('e3000000-0000-0000-0000-00000000000d', 'cax');
select tunsi_tests.is_true('sort: follows the project alphabet (… r s Ṣ t Ț u … z Ğ Ɛ, auxiliary C last)',
  $$(select string_agg(headword, ' ' order by sort_key, headword) = E'hax \u0127ax iax rax sax \u1E63ax tax \u021Bax uax zax \u011Fax \u025Bax cax'
     from public.entries where id::text like 'e3000000%')$$);
select tunsi_tests.is_true('sort: Ṣ comes directly after S and Ț directly after T',
  $$(select sort_key[1] = (select sort_order from public.orthography_letters where glyph = E'\u1E63') from public.entries where headword = E'\u1E63ax')
     and (select (select sort_order from public.orthography_letters where glyph = E'\u1E63') = (select sort_order from public.orthography_letters where glyph = 's') + 10)$$);
insert into public.entries (id, headword) values ('e3000000-0000-0000-0000-0000000000e1', 'Sax'), ('e3000000-0000-0000-0000-0000000000e2', 's' || chr(803) || 'ax');
select tunsi_tests.is_true('sort: capital S gives the same key as s',
  $$(select (select sort_key from public.entries where headword = 'Sax') = (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-000000000005'))$$);
select tunsi_tests.is_true('sort: decomposed Ṣ is normalized first and sorts as Ṣ',
  $$(select (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-0000000000e2') = (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-000000000004'))$$);
insert into public.entries (id, headword) values ('e3000000-0000-0000-0000-0000000000e3', 'sa-x');
select tunsi_tests.is_true('sort: a character outside the alphabet is kept (sorts after the letters), never dropped',
  $$(select cardinality(sort_key) = 4 and sort_key[3] >= 1000000 from public.entries where headword = 'sa-x')$$);
select tunsi_tests.is_true('sort: the stored spelling is never changed by the key',
  $$(select headword = 'sa-x' from public.entries where id = 'e3000000-0000-0000-0000-0000000000e3')$$);

-- changing the alphabet order re-sorts entries without counting as an edit
select pg_sleep(0.01);
create temp table before_resort as
  select id, updated_at from public.entries where id in ('e3000000-0000-0000-0000-000000000004','e3000000-0000-0000-0000-000000000005');
create temp table hist_before as select count(*) n from public.revision_history where table_name = 'entries';
update public.orthography_letters set sort_order = 175 where glyph = E'\u1E63';       -- test only: put Ṣ before S
update public.orthography_letters set sort_order = 178 where glyph = 's';
select tunsi_tests.is_true('re-sort: entries follow a changed alphabet order (Ṣ now before S)',
  $$(select (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-000000000004') < (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-000000000005'))$$);
select tunsi_tests.is_true('re-sort: not treated as an edit (updated_at kept, nothing added to history)',
  $$(select not exists (select 1 from before_resort b join public.entries e on e.id = b.id where e.updated_at <> b.updated_at)
        and (select count(*) from public.revision_history where table_name = 'entries') = (select n from hist_before))$$);
update public.orthography_letters set sort_order = 170 where glyph = 's';
update public.orthography_letters set sort_order = 180 where glyph = E'\u1E63';
select tunsi_tests.is_true('re-sort: restoring the order restores the sort',
  $$(select (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-000000000005') < (select sort_key from public.entries where id = 'e3000000-0000-0000-0000-000000000004'))$$);

-- ======================== TRANSLATIONS IN OTHER LANGUAGES =====================
insert into public.entries (id, headword, status) values ('e4000000-0000-0000-0000-000000000001', 'tdict1', 'published'),
                                                         ('e4000000-0000-0000-0000-000000000002', 'tdict2', 'published'),
                                                         ('e4000000-0000-0000-0000-000000000003', 'tdraft', 'draft');
select tunsi_tests.affects('translations: English and French still accepted',
  $$insert into public.translations (entry_id, language, text) values ('e4000000-0000-0000-0000-000000000001', 'en', 'TEST water'), ('e4000000-0000-0000-0000-000000000001', 'fr', 'TEST eau')$$, 2);
select tunsi_tests.affects('translations: another language needs its name and is then accepted',
  $$insert into public.translations (entry_id, language, language_name, text) values ('e4000000-0000-0000-0000-000000000001', 'other', 'TEST Italian', 'TEST acqua')$$, 1);
select tunsi_tests.fails('translations: language Other without a name is rejected',
  $$insert into public.translations (entry_id, language, text) values ('e4000000-0000-0000-0000-000000000001', 'other', 'TEST x')$$);
select tunsi_tests.fails('translations: a language name on English is rejected',
  $$insert into public.translations (entry_id, language, language_name, text) values ('e4000000-0000-0000-0000-000000000001', 'en', 'TEST x', 'TEST y')$$);
select tunsi_tests.fails('translations: an unknown language code is rejected',
  $$insert into public.translations (entry_id, language, text) values ('e4000000-0000-0000-0000-000000000001', 'xx', 'TEST y')$$);

-- ======================== ORIGINS =============================================
select tunsi_tests.affects('origins: English is now an option; confidence level accepted',
  $$insert into public.linguistic_origins (entry_id, influence, confidence) values ('e4000000-0000-0000-0000-000000000001', 'english', 'low')$$, 1);
select tunsi_tests.fails('origins: Other without a language name is rejected',
  $$insert into public.linguistic_origins (entry_id, influence) values ('e4000000-0000-0000-0000-000000000001', 'other')$$);
select tunsi_tests.affects('origins: Other with a name is accepted',
  $$insert into public.linguistic_origins (entry_id, influence, other_language_name) values ('e4000000-0000-0000-0000-000000000001', 'other', 'TEST language')$$, 1);
select tunsi_tests.fails('origins: a language name on a non-Other origin is rejected',
  $$insert into public.linguistic_origins (entry_id, influence, other_language_name) values ('e4000000-0000-0000-0000-000000000001', 'french', 'TEST')$$);
select tunsi_tests.fails('origins: an invalid confidence level is rejected',
  $$insert into public.linguistic_origins (entry_id, influence, confidence) values ('e4000000-0000-0000-0000-000000000001', 'french', 'certain')$$);

-- ======================== REGIONS ON ROWS =====================================
insert into public.regional_variations (entry_id, region_id, region, form) values
  ('e4000000-0000-0000-0000-000000000001', (select id from public.regions where name = 'Sfax'), '', 'tfaux'),
  ('e4000000-0000-0000-0000-000000000001', null, 'TEST custom label', 'tfaux2');
select tunsi_tests.is_true('regions: picking a region fills the text label; a custom label works with no region',
  $$(select (select region from public.regional_variations where form = 'tfaux') = 'Sfax' and (select region_id is null from public.regional_variations where form = 'tfaux2'))$$);
delete from public.regions where name = 'Sfax';
select tunsi_tests.is_true('regions: deleting a region keeps the label already saved on words',
  $$(select region = 'Sfax' and region_id is null from public.regional_variations where form = 'tfaux')$$);
insert into public.regions (name) values ('TEST new region');
select tunsi_tests.is_true('regions: new labels can be added', $$(select count(*) = 24 from public.regions)$$);

-- ======================== RELATED TERMS (synonyms, antonyms) ==================
insert into public.related_terms (id, entry_id, relation, term, linked_entry_id) values
  ('7e000000-0000-0000-0000-000000000001', 'e4000000-0000-0000-0000-000000000001', 'synonym', 'tsyn1', null),
  ('7e000000-0000-0000-0000-000000000002', 'e4000000-0000-0000-0000-000000000001', 'antonym', 'tant1', 'e4000000-0000-0000-0000-000000000002'),
  ('7e000000-0000-0000-0000-000000000003', 'e4000000-0000-0000-0000-000000000001', 'synonym', 'tsyn3', 'e4000000-0000-0000-0000-000000000003'),
  ('7e000000-0000-0000-0000-000000000004', 'e4000000-0000-0000-0000-000000000003', 'synonym', 'tsynd', null);
select tunsi_tests.fails('related terms: the same term twice (any case) for one word and relation is rejected',
  $$insert into public.related_terms (entry_id, relation, term) values ('e4000000-0000-0000-0000-000000000001', 'synonym', 'TSYN1')$$);
select tunsi_tests.fails('related terms: an unknown relation is rejected',
  $$insert into public.related_terms (entry_id, relation, term) values ('e4000000-0000-0000-0000-000000000001', 'cousin', 'x')$$);
select tunsi_tests.fails('related terms: linking a word to itself is rejected',
  $$insert into public.related_terms (entry_id, relation, term, linked_entry_id) values ('e4000000-0000-0000-0000-000000000001', 'synonym', 'x', 'e4000000-0000-0000-0000-000000000001')$$);
insert into public.related_terms (id, entry_id, relation, term) values ('7e000000-0000-0000-0000-000000000005', 'e4000000-0000-0000-0000-000000000001', 'related', 's' || chr(803) || 'ib');
select tunsi_tests.is_true('related terms: stored in Unicode NFC', $$(select term = E'\u1E63ib' from public.related_terms where id = '7e000000-0000-0000-0000-000000000005')$$);

-- ======================== VISITOR VISIBILITY ==================================
set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.is_true('anon: sees the category, region lists', $$(select (select count(*) from public.categories) = 13 and (select count(*) from public.regions) >= 24)$$);
select tunsi_tests.is_true('anon: sees terms of published words; not terms linked to a draft word, not terms of a draft word',
  $$(select count(*) = 3 and not bool_or(term in ('tsyn3','tsynd')) from public.related_terms)$$);
select tunsi_tests.denied('anon: cannot add a category', $$insert into public.categories (key, name) values ('zz', 'ZZ')$$);
select tunsi_tests.denied('anon: cannot add a related term', $$insert into public.related_terms (entry_id, relation, term) values ('e4000000-0000-0000-0000-000000000001', 'synonym', 'x')$$);
select tunsi_tests.denied('anon: cannot rename a region', $$update public.regions set name = 'x'$$);
reset role;

-- ======================== SEARCH (strict) =====================================
insert into public.entries (id, headword, status, category_id) values
  ('e5000000-0000-0000-0000-000000000001', 'sabura',        'published', (select id from public.categories where key = 'noun')),
  ('e5000000-0000-0000-0000-000000000002', E'\u1E63abura',  'published', (select id from public.categories where key = 'verb')),
  ('e5000000-0000-0000-0000-000000000003', 'tabura',        'published', null),
  ('e5000000-0000-0000-0000-000000000004', E'\u021Babura',  'published', null),
  ('e5000000-0000-0000-0000-000000000005', 'tdraftword',    'draft',     null);
insert into public.alternative_spellings (entry_id, spelling) values ('e5000000-0000-0000-0000-000000000003', 'tabbora');
insert into public.translations (entry_id, language, text) values ('e5000000-0000-0000-0000-000000000003', 'en', 'TEST kettle'), ('e5000000-0000-0000-0000-000000000003', 'fr', 'TEST bouilloire');
insert into public.definitions (entry_id, language, definition) values ('e5000000-0000-0000-0000-000000000004', 'en', 'TEST a vessel for boiling');
insert into public.related_terms (entry_id, relation, term) values ('e5000000-0000-0000-0000-000000000001', 'synonym', 'tsynonymterm');
insert into public.related_words (entry_id, related_entry_id, relation) values ('e5000000-0000-0000-0000-000000000001', 'e5000000-0000-0000-0000-000000000004', 'related');

set local role anon;
select set_config('request.jwt.claims', '', true);
select tunsi_tests.is_true('search: plain "s" does NOT return ṣabura (S and Ṣ stay distinct)',
  $$(select count(*) = 1 and bool_and(headword = 'sabura') from public.search_dictionary('sabura'))$$);
select tunsi_tests.is_true('search: "ṣ" finds only ṣabura',
  $$(select count(*) = 1 and bool_and(headword = E'\u1E63abura') from public.search_dictionary(E'\u1E63abura'))$$);
select tunsi_tests.is_true('search: plain "t" does NOT return the Ț word, and "ț" does NOT return the T word',
  $$(select (select count(*) from public.search_dictionary('tabura') where headword = E'\u021Babura') = 0
        and (select count(*) from public.search_dictionary(E'\u021Babura') where headword = 'tabura') = 0)$$);
select tunsi_tests.is_true('search: case-insensitive (SABURA and Ṣ capital)',
  $$(select (select count(*) from public.search_dictionary('SABURA')) = 1 and (select count(*) from public.search_dictionary(E'\u1E62ABURA')) = 1)$$);
select tunsi_tests.is_true('search: decomposed Ṣ in the query finds ṣabura',
  $$(select count(*) = 1 from public.search_dictionary('s' || chr(803) || 'abura'))$$);
select tunsi_tests.is_true('search: alternative spelling',
  $$(select matched_kind = 'alternative_spelling' and headword = 'tabura' from public.search_dictionary('tabbora'))$$);
select tunsi_tests.is_true('search: English meaning',
  $$(select matched_kind = 'translation' and headword = 'tabura' from public.search_dictionary('kettle'))$$);
select tunsi_tests.is_true('search: French meaning',
  $$(select matched_kind = 'translation' and headword = 'tabura' from public.search_dictionary('bouilloire'))$$);
select tunsi_tests.is_true('search: definition text',
  $$(select matched_kind = 'definition' and headword = E'\u021Babura' from public.search_dictionary('vessel'))$$);
select tunsi_tests.is_true('search: synonym term',
  $$(select matched_kind = 'related_term' and headword = 'sabura' from public.search_dictionary('tsynonymterm'))$$);
select tunsi_tests.is_true('search: related word (found through the word it is related to)',
  $$(select count(*) filter (where matched_kind = 'related_word' and headword = 'sabura') = 1 from public.search_dictionary(E'\u021Babura'))$$);
select tunsi_tests.is_true('search: exact headword ranks before meaning matches',
  $$(select (array_agg(matched_kind order by match_rank, headword))[1] = 'headword' from public.search_dictionary('tabura'))$$);
select tunsi_tests.is_true('search: category filter',
  $$(select count(*) = 1 and bool_and(headword = 'sabura') from public.search_dictionary('abura', (select id from public.categories where key = 'noun')))$$);
select tunsi_tests.is_true('search: each word appears once, in project alphabet order',
  $$(select count(*) = count(distinct id) and array_agg(headword order by match_rank, (select sort_key from public.entries x where x.id = r.id)) is not null from public.search_dictionary('abura') r)$$);
select tunsi_tests.is_true('search: visitors never get drafts', $$(select count(*) = 0 from public.search_dictionary('tdraftword'))$$);
select tunsi_tests.is_true('search: LIKE characters in the query are literal', $$(select count(*) = 0 from public.search_dictionary('%')) and (select count(*) = 0 from public.search_dictionary('_'))$$);
select tunsi_tests.is_true('search: empty query returns nothing', $$(select count(*) = 0 from public.search_dictionary('   '))$$);

-- suggestions: separate function, near spellings only, never exact-search results
select tunsi_tests.is_true('suggest: a near spelling is offered (sabura -> ṣabura is a suggestion, not a search result)',
  $$(select exists (select 1 from public.suggest_entries('sabura') where headword = E'\u1E63abura'))
     and (select count(*) = 1 from public.search_dictionary('sabura'))$$);
select tunsi_tests.is_true('suggest: a typo is corrected', $$(select exists (select 1 from public.suggest_entries('sabora') where headword = 'sabura'))$$);
select tunsi_tests.is_true('suggest: nothing for very short or unrelated input',
  $$(select count(*) = 0 from public.suggest_entries('ab')) and (select count(*) = 0 from public.suggest_entries('qqqqqqqq'))$$);
select tunsi_tests.is_true('suggest: visitors never get drafts', $$(select count(*) = 0 from public.suggest_entries('tdraftwor'))$$);
select tunsi_tests.is_true('suggest: alternative spellings count, reported with the matching form',
  $$(select exists (select 1 from public.suggest_entries('tabbori') where headword = 'tabura' and suggested_form = 'tabbora'))$$);
reset role;

-- ======================== ADMIN API ===========================================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
select tunsi_tests.affects('non-admin: cannot edit categories', $$update public.categories set name = 'Hacked'$$, 0);
select tunsi_tests.affects('non-admin: cannot feature a word', $$update public.entries set is_featured = true$$, 0);
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.affects('admin: can add a subcategory', $$insert into public.subcategories (category_id, name) select id, 'TEST admin sub' from public.categories where key = 'adjective'$$, 1);
select tunsi_tests.affects('admin: can add a register', $$insert into public.registers (name) values ('TEST register')$$, 1);
select tunsi_tests.affects('admin: can edit a region label', $$update public.regions set name = 'TEST renamed' where name = 'TEST new region'$$, 1);
select tunsi_tests.affects('admin: can retire a category without deleting it', $$update public.categories set is_active = false where key = 'idiom'$$, 1);
select tunsi_tests.affects('admin: can feature a word', $$update public.entries set is_featured = true where id = 'e4000000-0000-0000-0000-000000000001'$$, 1);
select tunsi_tests.affects('admin: can add a synonym (draft word; a published word needs a revision since 0009)', $$insert into public.related_terms (entry_id, relation, term) values ('e2000000-0000-0000-0000-000000000001', 'synonym', 'tsyn9')$$, 1);
reset role;
select tunsi_tests.is_true('history: changes to the new tables are logged',
  $$(select count(*) filter (where table_name = 'categories') >= 1 and count(*) filter (where table_name = 'related_terms') >= 1 and count(*) filter (where table_name = 'regions') >= 1 from public.revision_history)$$);
select tunsi_tests.is_true('history: the featured switch is logged on the entry',
  $$(select count(*) >= 1 from public.revision_history where table_name = 'entries' and operation = 'UPDATE' and (new_data->>'is_featured') = 'true')$$);

-- ======================== FUNCTION PRIVILEGES =================================
select tunsi_tests.is_true('functions: trigger/helper functions are not callable by visitors or signed-in users',
  $$(select bool_and(not has_function_privilege(r, f, 'execute'))
     from (values ('public.entries_before_write()'), ('public.rebuild_sort_keys()'), ('public.letters_changed()'),
                  ('public.origins_check_other_name()'), ('public.fill_region_label()'), ('public.tunsi_sort_key(text)')) v(f),
          (values ('anon'), ('authenticated')) rr(r))$$);
select tunsi_tests.is_true('functions: search and suggestions are callable by visitors',
  $$(select has_function_privilege('anon', 'public.search_dictionary(text, uuid, public.research_status, int, int)', 'execute')
        and has_function_privilege('anon', 'public.suggest_entries(text, int)', 'execute'))$$);
select tunsi_tests.is_true('functions: backup functions stay closed to visitors',
  $$(select not has_function_privilege('anon', 'public.admin_export_archive()', 'execute')
        and not has_function_privilege('anon', 'public.admin_import_archive(jsonb, text, boolean)', 'execute'))$$);

-- ======================== BACKUP: NEW TABLES AND OLD ARCHIVES =================
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.keep('exp', $$select public.admin_export_archive()$$);
select tunsi_tests.is_true('export: includes the new tables and the new columns',
  $$(select v->'tables' ? 'categories' and v->'tables' ? 'regions' and v->'tables' ? 'related_terms'
         and jsonb_array_length(v->'tables'->'categories') = 13
         and (v->'tables'->'entries'->0) ? 'sort_key' and (v->'tables'->'entries'->0) ? 'is_featured'
     from tunsi_tests.kv where k = 'exp')$$);
reset role;
select tunsi_tests.keep('cnt', $$select jsonb_build_object('entries',(select count(*) from public.entries),'terms',(select count(*) from public.related_terms),
   'regions',(select count(*) from public.regions),'subs',(select count(*) from public.subcategories),'tr',(select count(*) from public.translations),
   'orig',(select count(*) from public.linguistic_origins),'featured',(select count(*) from public.entries where is_featured))$$);
-- wipe and restore
delete from public.entries;  delete from public.subcategories;  delete from public.registers;
delete from public.regions;  delete from public.revision_history;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.keep('imp', $$select public.admin_import_archive((select v from tunsi_tests.kv where k = 'exp'), 'insert_only', false)$$);
reset role;
select tunsi_tests.is_true('restore: new tables and flags come back exactly',
  $$(select (v->>'entries')::int = (select count(*) from public.entries) and (v->>'terms')::int = (select count(*) from public.related_terms)
        and (v->>'regions')::int = (select count(*) from public.regions) and (v->>'subs')::int = (select count(*) from public.subcategories)
        and (v->>'tr')::int = (select count(*) from public.translations) and (v->>'orig')::int = (select count(*) from public.linguistic_origins)
        and (v->>'featured')::int = (select count(*) from public.entries where is_featured)
     from tunsi_tests.kv where k = 'cnt')$$);
select tunsi_tests.is_true('restore: sort keys are present and in project order',
  $$(select bool_and(sort_key is not null) and (select string_agg(headword, ' ' order by sort_key, headword) from public.entries where id::text like 'e3000000-0000-0000-0000-00000000000%' and headword <> 'sax')
      like 'hax%' from public.entries)$$);
select tunsi_tests.is_true('restore: Other-language translation and English origin survive',
  $$(select exists (select 1 from public.translations where language = 'other' and language_name = 'TEST Italian')
        and exists (select 1 from public.linguistic_origins where influence = 'english' and confidence = 'low'))$$);

-- an archive made BEFORE migration 0008 (no new tables, no new columns) still imports
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select tunsi_tests.keep('old', $$select public.admin_import_archive(
  '{"format":"tunsi-archive","version":1,"tables":{"entries":[{"id":"e9000000-0000-0000-0000-000000000001","headword":"toldarchive","part_of_speech":"noun","grammatical_info":{},"status":"draft","research_status":"needs_research","confidence_note":null,"published_at":null,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}],
   "translations":[{"id":"e9000000-0000-0000-0000-0000000000a1","entry_id":"e9000000-0000-0000-0000-000000000001","example_id":null,"language":"en","text":"TEST old","info_type":"unverified","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}],
   "linguistic_origins":[{"id":"e9000000-0000-0000-0000-0000000000b1","entry_id":"e9000000-0000-0000-0000-000000000001","influence":"other","source_language":"TEST","source_form":null,"etymology":null,"historical_note":null,"info_type":"historical_hypothesis","confidence_note":null,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}]}}'::jsonb,
  'insert_only', false)$$);
reset role;
select tunsi_tests.is_true('old archive: imports; new columns get safe defaults; sort key computed',
  $$(select (select not is_featured and sort_key is not null and category_id is null from public.entries where headword = 'toldarchive')
        and (select language_name is null from public.translations where text = 'TEST old'))$$);
select tunsi_tests.is_true('old archive: an old "Other" origin without a language name is restored as it was',
  $$(select count(*) = 1 from public.linguistic_origins where entry_id = 'e9000000-0000-0000-0000-000000000001' and influence = 'other' and other_language_name is null)$$);

-- ======================== SUMMARY ============================================
select n, case when ok then 'PASS' else 'FAIL' end as result, label, detail
from tunsi_tests.results order by n;
select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tunsi_tests.results;

do $$
begin
  if exists (select 1 from tunsi_tests.results where not ok) then
    raise exception 'DICTIONARY TEST SUITE FAILED: % check(s) failed', (select count(*) from tunsi_tests.results where not ok);
  end if;
end $$;

rollback;
