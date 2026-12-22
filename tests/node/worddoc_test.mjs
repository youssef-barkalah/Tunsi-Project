// Unit tests for web/js/admin/worddoc.js (pure). Run: node tests/node/worddoc_test.mjs
// All words and sentences below are obviously fake placeholders.
import assert from 'node:assert/strict';
import { claimTargets, applyTarget, targetValueOf, emptyDoc, cleanDoc, validateDoc, newRow, rowFilled, docsEqual, diffLines, fromServer, CHILD_TABLES, SECTIONS } from '../../web/js/admin/worddoc.js';

let passed = 0;
const t = (name, fn) => { try { fn(); passed++; console.log('PASS', name); } catch (e) { console.log('FAIL', name, '\n  ', e.message); process.exitCode = 1; } };

t('emptyDoc has the entry and all ten child tables', () => {
  const d = emptyDoc(); assert.equal(d.entry.headword, ''); for (const x of CHILD_TABLES) assert.deepEqual(d[x], []);
});
t('every builder section is a known child table', () => { for (const s of SECTIONS) assert.ok(CHILD_TABLES.includes(s.table), s.table); });
t('newRow: fresh uuid, defaults, next sense number', () => {
  const r = newRow('definitions', [{ sense_number: 1 }, { sense_number: 4 }]);
  assert.match(r.id, /^[0-9a-f-]{36}$/); assert.equal(r.sense_number, 5); assert.equal(r.language, 'en');
  assert.notEqual(newRow('definitions').id, r.id);
});
t('cleanDoc: trims, blank -> null, drops untouched blank rows', () => {
  const d = emptyDoc(); d.entry.headword = '  tfake  ';
  d.definitions = [{ id: 'a', sense_number: 1, language: 'en', definition: '  TEST  ' }, newRow('definitions')];
  const c = cleanDoc(d);
  assert.equal(c.entry.headword, 'tfake'); assert.equal(c.definitions.length, 1); assert.equal(c.definitions[0].definition, 'TEST');
});
t('cleanDoc: never alters Tunsi letters (no folding, no conversion)', () => {
  const d = emptyDoc(); d.entry.headword = 'ṣțħğɛ ŞŢ'; const c = cleanDoc(d); assert.equal(c.entry.headword, 'ṣțħğɛ ŞŢ');
});
t('cleanDoc: conditional fields are cleared when their condition no longer holds', () => {
  const d = emptyDoc(); d.translations = [{ id: 'a', language: 'en', language_name: 'stale', text: 'x' }];
  d.linguistic_origins = [{ id: 'b', influence: 'french', other_language_name: 'stale', source_form: 'y' }];
  const c = cleanDoc(d); assert.equal(c.translations[0].language_name, null); assert.equal(c.linguistic_origins[0].other_language_name, null);
});
t('cleanDoc: a subcategory without a category is dropped', () => {
  const d = emptyDoc(); d.entry.headword = 'x'; d.entry.subcategory_id = 'sub'; assert.equal(cleanDoc(d).entry.subcategory_id, null);
});
t('cleanDoc: untouched tables (claims, related words) pass through unchanged', () => {
  const d = emptyDoc(); d.entry_source_claims = [{ id: 'c', source_id: 's', field: 'definition', target_table: 'definitions', target_id: 'a' }];
  assert.deepEqual(cleanDoc(d).entry_source_claims, d.entry_source_claims);
});
t('cleanDoc does not modify its input', () => {
  const d = emptyDoc(); d.entry.headword = ' x '; cleanDoc(d); assert.equal(d.entry.headword, ' x ');
});
t('validate: headword required', () => { assert.equal(validateDoc(emptyDoc())[0].path, 'entry.headword'); });
t('validate: a fine document has no problems', () => {
  const d = emptyDoc(); d.entry.headword = 'tfake'; d.definitions = [{ id: 'a', sense_number: 1, language: 'en', definition: 'TEST' }];
  assert.deepEqual(validateDoc(d), []);
});
t('validate: language "other" needs a language name; "Other" origin needs a name', () => {
  const d = emptyDoc(); d.entry.headword = 'x';
  d.translations = [{ id: 'a', language: 'other', text: 'x' }]; d.linguistic_origins = [{ id: 'b', influence: 'other', source_form: 'y' }];
  const p = validateDoc(d).map((x) => x.path); assert.ok(p.includes('translations.0.language_name')); assert.ok(p.includes('linguistic_origins.0.other_language_name'));
});
t('validate: a regional variant needs a region (id or label)', () => {
  const d = emptyDoc(); d.entry.headword = 'x'; d.regional_variations = [{ id: 'a', form: 'f' }];
  assert.equal(validateDoc(d).length, 1);
  d.regional_variations[0].region_id = 'some-region-id'; assert.equal(validateDoc(d).length, 0);
});
t('validate: duplicate sense number + language is reported', () => {
  const d = emptyDoc(); d.entry.headword = 'x';
  d.definitions = [{ id: 'a', sense_number: 1, language: 'en', definition: 'a' }, { id: 'b', sense_number: 1, language: 'en', definition: 'b' }];
  assert.equal(validateDoc(d).length, 1);
  d.definitions[1].language = 'fr'; assert.equal(validateDoc(d).length, 0);
});
t('rowFilled / docsEqual ignore blank rows and whitespace', () => {
  assert.equal(rowFilled('definitions', newRow('definitions')), false);
  const a = emptyDoc(); a.entry.headword = 'x'; const b = fromServer(a); b.definitions.push(newRow('definitions')); b.entry.headword = 'x ';
  assert.equal(docsEqual(a, b), true); b.entry.headword = 'y'; assert.equal(docsEqual(a, b), false);
});
t('an origin with only a chosen origin (e.g. English) counts as filled in; the default Unknown does not', () => {
  assert.equal(rowFilled('linguistic_origins', { influence: 'english' }), true); assert.equal(rowFilled('linguistic_origins', newRow('linguistic_origins')), false);
});
t('a link to another word needs a chosen word; a blank link row is dropped', () => {
  const d = emptyDoc(); d.entry.headword = 'x'; d.related_words = [{ id: 'a', relation: 'related' }];
  assert.equal(cleanDoc(d).related_words.length, 0); assert.deepEqual(validateDoc(d), []);
  d.related_words = [{ id: 'a', relation: 'synonym', related_entry_id: 'some-word-id' }]; assert.equal(cleanDoc(d).related_words.length, 1);
});
t('claim targets: the word itself plus every filled-in row (never a blank row)', () => {
  const d = emptyDoc(); d.definitions = [{ id: 'd1', definition: 'TEST a' }, newRow('definitions')]; d.translations = [{ id: 't1', language: 'en', text: 'TEST b' }];
  const v = claimTargets(d).map((x) => x.value);
  assert.ok(v.includes('f:headword') && v.includes('t:definitions:d1') && v.includes('t:translations:t1')); assert.equal(v.filter((x) => x.startsWith('t:definitions')).length, 1);
});
t('applyTarget / targetValueOf: a row target sets table, id and the matching field; a word-level target has no row', () => {
  const d = emptyDoc(); d.definitions = [{ id: 'd1', definition: 'TEST a' }]; const row = {};
  applyTarget(row, 't:definitions:d1', d); assert.deepEqual([row.field, row.target_table, row.target_id], ['definition', 'definitions', 'd1']); assert.equal(targetValueOf(row), 't:definitions:d1');
  applyTarget(row, 'f:headword', d); assert.deepEqual([row.field, row.target_table, row.target_id], ['headword', null, null]); assert.equal(targetValueOf(row), 'f:headword');
  applyTarget(row, '', d); assert.equal(row.field, null); assert.equal(targetValueOf(row), '');
});
t('validate: a source claim needs a source and a target; one pointing at a removed row is reported', () => {
  const d = emptyDoc(); d.entry.headword = 'x'; d.entry_source_claims = [{ id: 'c', support: 'supports', source_id: 's' }];
  assert.ok(validateDoc(d).some((p) => p.path === 'entry_source_claims.0.field'));
  d.entry_source_claims = [{ id: 'c', source_id: 's', field: 'definition', target_table: 'definitions', target_id: 'gone' }];
  assert.ok(validateDoc(d)[0].message.includes('removed'));
  d.definitions = [{ id: 'gone', definition: 'TEST' }]; assert.deepEqual(validateDoc(d), []);
});
t('diffLines: readable lines for entry, added, removed, changed', () => {
  const lines = diffLines({ entry: { research_status: { old: 'needs_research', new: 'verified' } }, tables: {
    definitions: { added: [{ definition: 'NEW' }], removed: [{ definition: 'OLD' }], changed: [{ id: 'x', fields: { definition: { old: 'a', new: 'b' } } }] },
    translations: { added: [], removed: [], changed: [] } } });
  assert.deepEqual(lines, ['Research status: needs_research → verified', 'Meanings — added: NEW', 'Meanings — removed: OLD', 'Meanings — Meaning: a → b']);
});
console.log(passed + ' checks passed'); 
