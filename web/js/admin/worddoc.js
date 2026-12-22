// The Word Builder's data model. Pure functions (no DOM, no network) so they can be unit-tested.
// A "word document" has the same shape as a revision payload in the database:
//   { entry: {...}, definitions: [...], translations: [...], ... }
// Nothing here knows or invents any Tunsi content: it only shapes what the administrator types.

export const CHILD_TABLES = ['alternative_spellings', 'definitions', 'examples', 'translations', 'pronunciations',
  'linguistic_origins', 'regional_variations', 'related_words', 'related_terms', 'entry_source_claims'];

export const RESEARCH_OPTIONS = [['needs_research', 'Needs research'], ['partially_verified', 'Partially verified'], ['verified', 'Verified']];
const LANG2 = [['en', 'English'], ['fr', 'French']];
const INFO = [['unverified', 'Unverified'], ['documented_fact', 'Documented'], ['regional_observation', 'Regional observation'],
  ['alternative_spelling', 'Alternative spelling'], ['historical_hypothesis', 'Historical hypothesis']];

/**
 * Repeatable sections of the builder. type: text | textarea | number | select | region.
 * tunsi:true  = Tunsi-orthography text (checked against the alphabet, NEVER changed).
 * showIf(row) = conditional field. required = row is incomplete without it (blank rows are dropped).
 * `core` fields decide whether a row counts as filled in; the rest are optional extras.
 */
export const SECTIONS = [
  { table: 'definitions', title: 'Meanings', addLabel: 'Add a meaning', core: ['definition'], fields: [
    { name: 'sense_number', label: 'Sense number', type: 'number', min: 1, auto: 'sense' },
    { name: 'language', label: 'Language', type: 'select', options: LANG2, default: 'en' },
    { name: 'definition', label: 'Meaning', type: 'textarea', required: true },
    { name: 'usage_notes', label: 'Usage notes', type: 'textarea', advanced: true },
    { name: 'info_type', label: 'Kind of information', type: 'select', options: INFO, default: 'unverified', advanced: true },
  ] },
  { table: 'translations', title: 'Translations', addLabel: 'Add a translation', core: ['text'], fields: [
    { name: 'language', label: 'Language', type: 'select', options: [...LANG2, ['other', 'Other language']], default: 'en' },
    { name: 'language_name', label: 'Language name', type: 'text', required: true, showIf: (r) => r.language === 'other' },
    { name: 'text', label: 'Translation', type: 'text', required: true },
  ] },
  { table: 'related_terms', title: 'Synonyms and antonyms', addLabel: 'Add a related word', core: ['term'], fields: [
    { name: 'relation', label: 'Relation', type: 'select', options: [['synonym', 'Synonym'], ['antonym', 'Antonym'], ['related', 'Related']], default: 'synonym' },
    { name: 'term', label: 'Word', type: 'text', tunsi: true, required: true },
    { name: 'notes', label: 'Notes', type: 'text', advanced: true },
  ] },
  { table: 'related_words', title: 'Links to other words', addLabel: 'Link a word', core: ['related_entry_id'], fields: [
    { name: 'relation', label: 'Relation', type: 'select', default: 'related', options: [['related', 'Related'], ['synonym', 'Synonym'], ['antonym', 'Antonym'], ['derived_from', 'Derived from'], ['variant_of', 'Variant of']] },
    { name: 'related_entry_id', label: 'Word', type: 'word', required: true },
  ] },
  { table: 'examples', title: 'Examples', addLabel: 'Add an example', core: ['sentence'], fields: [
    { name: 'sentence', label: 'Example sentence', type: 'textarea', tunsi: true, required: true },
    { name: 'notes', label: 'Notes', type: 'text', advanced: true },
  ] },
  { table: 'alternative_spellings', title: 'Alternative spellings', addLabel: 'Add a spelling', core: ['spelling'], fields: [
    { name: 'spelling', label: 'Spelling', type: 'text', tunsi: true, required: true },
    { name: 'kind', label: 'Kind', type: 'select', options: [['alternative', 'Alternative'], ['regional', 'Regional'], ['historical', 'Historical'], ['other', 'Other']], default: 'alternative' },
    { name: 'region', label: 'Region', type: 'region', showIf: (r) => r.kind === 'regional' },
    { name: 'notes', label: 'Notes', type: 'text', advanced: true },
  ] },
  { table: 'pronunciations', title: 'Pronunciation', addLabel: 'Add a pronunciation', core: ['ipa'], fields: [
    { name: 'ipa', label: 'IPA', type: 'text', required: true },
    { name: 'region', label: 'Region', type: 'region' },
    { name: 'notes', label: 'Notes', type: 'text', advanced: true },
  ] },
  { table: 'regional_variations', title: 'Regional variants', addLabel: 'Add a regional variant', core: ['form'], fields: [
    { name: 'region', label: 'Region', type: 'region', required: true },
    { name: 'form', label: 'Form', type: 'text', tunsi: true, required: true },
    { name: 'ipa', label: 'IPA', type: 'text', advanced: true },
    { name: 'notes', label: 'Notes', type: 'text', advanced: true },
  ] },
  { table: 'linguistic_origins', title: 'Origins', addLabel: 'Add an origin', core: ['source_form', 'etymology', 'historical_note', 'other_language_name'], alsoFilled: (r) => !!r.influence && r.influence !== 'unknown', fields: [
    { name: 'influence', label: 'Origin', type: 'select', default: 'unknown', options: [['unknown', 'Unknown'], ['arabic', 'Arabic'], ['amazigh', 'Amazigh'], ['french', 'French'],
      ['italian', 'Italian'], ['turkish', 'Turkish'], ['spanish', 'Spanish'], ['maltese', 'Maltese'], ['english', 'English'], ['other', 'Other']] },
    { name: 'other_language_name', label: 'Name of the language or origin', type: 'text', required: true, showIf: (r) => r.influence === 'other' },
    { name: 'source_form', label: 'Original form', type: 'text' },
    { name: 'etymology', label: 'Etymology', type: 'textarea', advanced: true },
    { name: 'historical_note', label: 'Historical note', type: 'textarea', advanced: true },
    { name: 'confidence', label: 'Confidence', type: 'select', options: [['unknown', 'Unknown'], ['low', 'Low'], ['medium', 'Medium'], ['high', 'High']], default: 'unknown' },
    { name: 'info_type', label: 'Kind of information', type: 'select', options: INFO, default: 'historical_hypothesis', advanced: true },
  ] },
];

export function emptyDoc() {
  const d = { entry: { headword: '', category_id: null, subcategory_id: null, register_id: null, research_status: 'needs_research', confidence_note: null } };
  for (const t of CHILD_TABLES) d[t] = [];
  return d;
}

export const clone = (x) => JSON.parse(JSON.stringify(x));
export const newId = () => (globalThis.crypto?.randomUUID ? globalThis.crypto.randomUUID()
  : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => { const r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 3) | 8).toString(16); }));

/** A document from the server, with every table present. */
export function fromServer(doc) { const d = emptyDoc(); for (const [k, v] of Object.entries(clone(doc || {}))) d[k] = v; return d; }

const fieldsOf = (table) => SECTIONS.find((s) => s.table === table)?.fields || [];
const isBlank = (v) => v == null || (typeof v === 'string' && v.trim() === '');

/** A new row with defaults and a fresh id (so later saves never duplicate it). */
export function newRow(table, existing = []) {
  const row = { id: newId() };
  for (const f of fieldsOf(table)) {
    if (f.default !== undefined) row[f.name] = f.default;
    if (f.auto === 'sense') row[f.name] = Math.max(0, ...existing.map((r) => Number(r.sense_number) || 0)) + 1;
  }
  return row;
}

/** A row is "filled in" when any of its core fields has text (so untouched blank rows are dropped, never saved). */
export const rowFilled = (table, row) => { const s = SECTIONS.find((x) => x.table === table); return !!s && ((s.core || []).some((n) => !isBlank(row[n])) || !!s.alsoFilled?.(row)); };

/** Document ready to send: trimmed text, blank → null, untouched blank rows dropped. Untouched tables (claims, related words) pass through. */
export function cleanDoc(doc) {
  const out = clone(doc);
  const tidy = (obj) => { for (const [k, v] of Object.entries(obj)) if (typeof v === 'string') { const t = v.trim(); obj[k] = t === '' ? null : t; } return obj; };
  tidy(out.entry);
  for (const s of SECTIONS) out[s.table] = (out[s.table] || []).filter((r) => rowFilled(s.table, r)).map((r) => tidy(r));
  // fields that only apply to a condition are cleared when the condition no longer holds
  for (const r of out.translations) if (r.language !== 'other') r.language_name = null;
  for (const r of out.linguistic_origins) if (r.influence !== 'other') r.other_language_name = null;
  if (out.entry.subcategory_id && !out.entry.category_id) out.entry.subcategory_id = null;
  return out;
}

/** Problems that would stop a save, as readable messages. [] = fine. */
export function validateDoc(doc) {
  const problems = [];
  if (isBlank(doc.entry?.headword)) problems.push({ path: 'entry.headword', message: 'The headword is required.' });
  const c = cleanDoc(doc);
  for (const s of SECTIONS) {
    c[s.table].forEach((r, i) => {
      for (const f of s.fields) {
        if (!f.required || (f.showIf && !f.showIf(r))) continue;
        if (f.type === 'region') { if (isBlank(r.region) && isBlank(r.region_id)) problems.push({ path: s.table + '.' + i + '.region', message: s.title + ' ' + (i + 1) + ': choose or type a region.' }); }
        else if (isBlank(r[f.name])) problems.push({ path: s.table + '.' + i + '.' + f.name, message: s.title + ' ' + (i + 1) + ': “' + f.label + '” is required.' });
      }
    });
  }
  const senses = new Set();
  for (const r of c.definitions) { const k = r.sense_number + '/' + r.language; if (senses.has(k)) problems.push({ path: 'definitions', message: 'Two meanings share the same sense number and language (' + k + ').' }); senses.add(k); }
  return problems;
}

export const docsEqual = (a, b) => JSON.stringify(cleanDoc(a)) === JSON.stringify(cleanDoc(b));

const FIELD_LABELS = { headword: 'Headword', research_status: 'Research status', confidence_note: 'Confidence note', category_id: 'Category', subcategory_id: 'Subcategory', register_id: 'Register', part_of_speech: 'Word class', grammatical_info: 'Grammatical info' };
const TABLE_LABELS = { ...Object.fromEntries(SECTIONS.map((s) => [s.table, s.title])), related_words: 'Related words', entry_source_claims: 'Source claims' };
const show = (v) => (v == null || v === '' ? '(empty)' : typeof v === 'object' ? JSON.stringify(v) : String(v));
const fieldLabel = (table, name) => fieldsOf(table).find((f) => f.name === name)?.label || name.replace(/_/g, ' ');
const rowTitle = (row) => show(row.definition ?? row.text ?? row.term ?? row.sentence ?? row.spelling ?? row.ipa ?? row.form ?? row.source_form ?? row.id).slice(0, 80);

/** Plain-language lines for the "review changes" panel, from admin_diff_revision output. */
export function diffLines(diff) {
  const lines = [];
  for (const [k, v] of Object.entries(diff?.entry || {})) lines.push((FIELD_LABELS[k] || k) + ': ' + show(v.old) + ' → ' + show(v.new));
  for (const [t, d] of Object.entries(diff?.tables || {})) {
    for (const r of d.added || []) lines.push(TABLE_LABELS[t] + ' — added: ' + rowTitle(r));
    for (const r of d.removed || []) lines.push(TABLE_LABELS[t] + ' — removed: ' + rowTitle(r));
    for (const c of d.changed || []) for (const [f, v] of Object.entries(c.fields)) lines.push(TABLE_LABELS[t] + ' — ' + fieldLabel(t, f) + ': ' + show(v.old) + ' → ' + show(v.new));
  }
  return lines;
}
