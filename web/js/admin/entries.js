// Entry list + editor. Child records (spellings, definitions, ...) are managed
// by one generic manager so every type behaves the same way.
import { h, clear, isUuid, toast, titleCase } from '../util.js';
import { db, eq, inList, ilike } from '../api.js';
import { go } from '../router.js';
import { INFO_LABEL, RESEARCH_LABEL, INFLUENCE_LABEL, FIELD_LABEL, SUPPORT_LABEL, researchBadge, statusBadge } from '../ui.js';
import { buildForm, opts, optsFrom, NULL_OPT, guarded, friendlyError, confirmTyped } from './forms.js';

const INFO = opts(INFO_LABEL);
const STATUS = [['draft', 'Draft'], ['published', 'Published'], ['unpublished', 'Unpublished']];

export async function entriesSection(ctx) {
  const { params } = ctx;
  if (params.id === 'new') return newEntryForm();
  if (params.id) return entryEditor(params.id, ctx);
  return entryList(ctx);
}

// ------------------------------------------------------------------ list ---

async function entryList({ query }) {
  const status = ['draft', 'published', 'unpublished'].includes(query.status) ? query.status : '';
  const q = (query.q || '').trim();
  const filters = {};
  if (status) filters.status = eq(status);
  if (q) filters.headword = ilike(q);
  const { data } = await db.select('entries', {
    select: 'id,headword,part_of_speech,status,research_status,updated_at', filters, order: 'updated_at.desc', limit: 200,
  });
  const search = h('input', { type: 'search', value: q, placeholder: 'Filter by headword…', 'aria-label': 'Filter entries' });
  const form = h('form', { class: 'row', onsubmit: (e) => { e.preventDefault(); go('/admin/entries', { q: search.value.trim(), status }); } },
    search, h('button', { class: 'btn small', type: 'submit' }, 'Filter'));
  return h('div', { class: 'stack' },
    h('div', { class: 'row between' }, h('h2', null, 'Entries'), h('a', { class: 'btn primary', href: '#/admin/entries/new' }, '+ Add entry')),
    form,
    h('div', { class: 'chips' }, [['', 'All'], ...STATUS].map(([k, label]) =>
      h('a', { class: 'chip', href: '#/admin/entries' + (k || q ? '?' + new URLSearchParams({ ...(k ? { status: k } : {}), ...(q ? { q } : {}) }) : ''), 'aria-current': status === k ? 'page' : null }, label))),
    data.length ? h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Headword', 'POS', 'Status', 'Research', ''].map((t) => h('th', null, t)))),
      h('tbody', null, data.map((e) => h('tr', null,
        h('td', null, h('strong', null, e.headword)), h('td', { class: 'muted' }, e.part_of_speech || ''),
        h('td', null, statusBadge(e.status)), h('td', null, researchBadge(e.research_status)),
        h('td', null, h('a', { class: 'btn small', href: '#/admin/entries/' + e.id }, 'Edit'))))))) :
      h('div', { class: 'empty' }, 'No entries match. Use “Add entry” to document the first word.'));
}

// ------------------------------------------------------------- quick add ---

function newEntryForm() {
  const f = buildForm([
    { name: 'headword', label: 'Headword (Tunsi orthography)', required: true, spelling: true, hint: 'Enter it exactly as the orthography prescribes. You can add alternative spellings afterwards.' },
    { name: 'part_of_speech', label: 'Part of speech' },
    { name: 'definition', label: 'Definition (optional, English)', type: 'textarea', hint: 'Leave empty if unknown. Nothing is invented for you.' },
  ]);
  const btn = h('button', { class: 'btn primary', type: 'submit' }, 'Create draft');
  return h('div', { class: 'stack' },
    h('p', { class: 'muted small' }, h('a', { href: '#/admin/entries' }, '← Entries')),
    h('h2', null, 'Add entry'),
    h('form', { class: 'card', onsubmit: async (e) => {
      e.preventDefault(); const v = f.read();
      await guarded(btn, async () => {
        const [row] = await db.insert('entries', [{ headword: v.headword, part_of_speech: v.part_of_speech, status: 'draft' }]);
        if (v.definition) await db.insert('definitions', [{ entry_id: row.id, language: 'en', sense_number: 1, definition: v.definition, info_type: 'unverified' }]);
        toast('Draft created.'); go('/admin/entries/' + row.id);
      });
    } }, f.rows, btn));
}

// ---------------------------------------------------------------- editor ---

const CHILDREN = (ctx) => [
  { table: 'alternative_spellings', title: 'Alternative spellings', claimField: 'alternative_spelling', order: 'spelling.asc',
    fields: [{ name: 'spelling', label: 'Spelling', required: true, spelling: true },
      { name: 'kind', label: 'Kind', type: 'select', options: optsFrom(['alternative', 'regional', 'historical', 'other']) },
      { name: 'region', label: 'Region' }, { name: 'notes', label: 'Notes', type: 'textarea' },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'alternative_spelling' }],
    summary: (r) => r.spelling + (r.region ? ' · ' + r.region : '') + ' (' + r.kind + ')' },
  { table: 'definitions', title: 'Definitions & usage', claimField: 'definition', order: 'sense_number.asc',
    fields: [{ name: 'sense_number', label: 'Sense number', type: 'number', min: 1, default: 1, required: true },
      { name: 'language', label: 'Language', type: 'select', options: [['en', 'English'], ['fr', 'French']] },
      { name: 'definition', label: 'Definition', type: 'textarea', required: true },
      { name: 'usage_notes', label: 'Meaning and contextual usage', type: 'textarea' },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'unverified' },
      { name: 'confidence_note', label: 'Confidence note' }],
    summary: (r) => '#' + r.sense_number + ' [' + r.language + '] ' + clip(r.definition) },
  { table: 'examples', title: 'Example sentences', claimField: 'example', order: 'sort_order.asc',
    fields: [{ name: 'sentence', label: 'Sentence (Tounsi orthography)', type: 'textarea', required: true },
      { name: 'definition_id', label: 'Belongs to definition', type: 'select', options: [NULL_OPT, ...ctx.defs.map((d) => [d.id, '#' + d.sense_number + ' [' + d.language + '] ' + clip(d.definition, 40)])] },
      { name: 'notes', label: 'Notes', type: 'textarea' }, { name: 'sort_order', label: 'Order', type: 'number', default: 0 },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'unverified' }],
    summary: (r) => clip(r.sentence) },
  { table: 'translations', title: 'Translations', claimField: 'translation',
    fields: [{ name: 'language', label: 'Language', type: 'select', options: [['en', 'English'], ['fr', 'French']] },
      { name: 'text', label: 'Translation', required: true },
      { name: 'example_id', label: 'Translates', type: 'select', options: [['', 'The headword'], ...ctx.examples.map((x) => [x.id, 'Example: ' + clip(x.sentence, 40)])] },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'unverified' }],
    summary: (r) => '[' + r.language + '] ' + r.text + (r.example_id ? ' (example)' : '') },
  { table: 'pronunciations', title: 'Pronunciation', claimField: 'pronunciation',
    fields: [{ name: 'ipa', label: 'IPA (without slashes)' }, { name: 'region', label: 'Region' },
      { name: 'audio_url', label: 'Audio URL (https only)', type: 'url', hint: 'Link to an audio file hosted elsewhere.' },
      { name: 'notes', label: 'Notes', type: 'textarea' },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'unverified' }],
    summary: (r) => (r.ipa ? '/' + r.ipa + '/' : 'audio only') + (r.region ? ' · ' + r.region : '') },
  { table: 'linguistic_origins', title: 'Origin & etymology', claimField: 'etymology',
    fields: [{ name: 'influence', label: 'Influence', type: 'select', options: opts(INFLUENCE_LABEL), default: 'unknown' },
      { name: 'source_language', label: 'Source language' }, { name: 'source_form', label: 'Source form' },
      { name: 'etymology', label: 'Etymology', type: 'textarea', hint: 'Record only what a source supports, then attach that source below.' },
      { name: 'historical_note', label: 'Historical note', type: 'textarea' },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'historical_hypothesis' },
      { name: 'confidence_note', label: 'Confidence note' }],
    summary: (r) => (INFLUENCE_LABEL[r.influence] || r.influence) + (r.source_form ? ' · ' + r.source_form : '') + ' [' + (INFO_LABEL[r.info_type] || r.info_type) + ']' },
  { table: 'regional_variations', title: 'Regional variations', claimField: 'regional_variation', order: 'region.asc',
    fields: [{ name: 'region', label: 'Region', required: true }, { name: 'form', label: 'Form', required: true, spelling: true },
      { name: 'ipa', label: 'IPA' }, { name: 'notes', label: 'Notes', type: 'textarea' },
      { name: 'info_type', label: 'Evidence type', type: 'select', options: INFO, default: 'regional_observation' }],
    summary: (r) => r.region + ': ' + r.form },
  { table: 'related_words', title: 'Related words, synonyms, antonyms', claimField: 'related_word',
    fields: [{ name: 'related_entry_id', label: 'Other entry', type: 'select', required: true, options: ctx.others.map((o) => [o.id, o.headword]) },
      { name: 'relation', label: 'Relation', type: 'select', options: [['related', 'Related'], ['synonym', 'Synonym'], ['antonym', 'Antonym'], ['derived_from', 'Derived from'], ['variant_of', 'Variant of']] }],
    summary: (r) => titleCase(r.relation) + ': ' + (ctx.others.find((o) => o.id === r.related_entry_id)?.headword || '?') },
];
const clip = (s, n = 70) => (String(s).length > n ? String(s).slice(0, n - 1) + '…' : String(s));

async function entryEditor(id, { rerender }) {
  if (!isUuid(id)) return h('div', { class: 'empty' }, 'Invalid entry id.');
  const entry = await db.one('entries', { filters: { id: eq(id) } });
  if (!entry) return h('div', { class: 'empty' }, 'Entry not found.');
  const by = { entry_id: eq(id) };
  const tables = ['alternative_spellings', 'definitions', 'examples', 'translations', 'pronunciations', 'linguistic_origins', 'regional_variations', 'related_words'];
  const [loaded, claims, others, sources] = await Promise.all([
    Promise.all(tables.map((t) => db.select(t, { filters: by }))),
    db.select('entry_source_claims', { filters: by, order: 'created_at.asc' }),
    db.select('entries', { select: 'id,headword', filters: { id: 'neq.' + id }, order: 'headword.asc', limit: 1000 }),
    db.select('sources', { select: 'id,title,author,is_published', order: 'title.asc', limit: 1000 }),
  ]);
  const rows = Object.fromEntries(tables.map((t, i) => [t, loaded[i].data]));
  const ctx = { defs: rows.definitions, examples: rows.examples, others: others.data };

  // ---- main form
  const main = buildForm([
    { name: 'headword', label: 'Headword', required: true },
    { name: 'part_of_speech', label: 'Part of speech' },
    { name: 'research_status', label: 'Research status', type: 'select', options: opts(RESEARCH_LABEL), hint: 'Verified requires at least one source claim (enforced by the database).' },
    { name: 'confidence_note', label: 'Confidence note', type: 'textarea' },
    { name: 'grammar', label: 'Grammatical information', type: 'textarea', hint: 'One “label: value” per line, for example “gender: feminine”.' },
  ], { ...entry, grammar: Object.entries(entry.grammatical_info || {}).map(([k, v]) => k + ': ' + v).join('\n') });
  const saveBtn = h('button', { class: 'btn primary', type: 'submit' }, 'Save details');
  const mainForm = h('form', { class: 'card', onsubmit: async (e) => {
    e.preventDefault(); const v = main.read();
    const grammatical_info = {};
    for (const line of (v.grammar || '').split('\n')) { const i = line.indexOf(':'); if (i > 0 && line.slice(i + 1).trim()) grammatical_info[line.slice(0, i).trim()] = line.slice(i + 1).trim(); }
    await guarded(saveBtn, async () => {
      await db.update('entries', { id: eq(id) }, { headword: v.headword, part_of_speech: v.part_of_speech, research_status: v.research_status, confidence_note: v.confidence_note, grammatical_info });
      rerender();
    }, 'Saved.');
  } }, h('h2', null, 'Details'), main.rows, saveBtn);

  // ---- publishing controls
  const setStatus = (status, label) => h('button', { class: 'btn' + (status === 'published' ? ' primary' : ''), type: 'button', onclick: async (ev) => {
    if (status === 'published' && !rows.definitions.length && !window.confirm('This entry has no definition yet. Publish it anyway?')) return;
    await guarded(ev.currentTarget, async () => { await db.update('entries', { id: eq(id) }, { status }); rerender(); }, label + ' done.');
  } }, label);
  const publishing = h('div', { class: 'card stack' },
    h('div', { class: 'row between' }, h('h2', null, 'Publishing'), statusBadge(entry.status)),
    h('p', { class: 'muted small' }, entry.status === 'published' ? 'Publicly visible. Unpublish to hide it again; nothing is deleted.' : 'Not public. Only you can see it.'),
    h('div', { class: 'row' }, entry.status !== 'published' ? setStatus('published', 'Publish') : null,
      entry.status === 'published' ? setStatus('unpublished', 'Unpublish') : null,
      entry.status === 'published' ? null : (entry.status === 'unpublished' ? setStatus('draft', 'Move back to draft') : null),
      entry.status === 'published' ? h('a', { class: 'btn', href: '#/word/' + id }, 'View public page') : null));

  // ---- child managers
  const managers = CHILDREN(ctx).map((cfg) => childManager(cfg, id, rows[cfg.table], rerender));

  // ---- source claims
  const claimsPanel = claimManager(id, claims.data, sources.data, rows, rerender);

  const del = h('button', { class: 'btn danger', type: 'button', onclick: async () => {
    if (!confirmTyped('Delete “' + entry.headword + '” and everything attached to it? This cannot be undone (history is kept).', entry.headword)) return;
    try { await db.remove('entries', { id: eq(id) }); toast('Entry deleted.'); go('/admin/entries'); } catch (err) { toast(friendlyError(err), 'error', 8000); }
  } }, 'Delete entry');

  return h('div', { class: 'stack' },
    h('p', { class: 'muted small' }, h('a', { href: '#/admin/entries' }, '← Entries')),
    h('h2', null, entry.headword), mainForm, publishing, managers, claimsPanel,
    h('div', { class: 'card flat stack' }, h('h2', null, 'Danger zone'), del));
}

// ----------------------------------------------------- generic child CRUD ---

function childManager(cfg, entryId, list, rerender) {
  const box = h('details', { class: 'child-block', open: list.length > 0 || null });
  const body = h('div', { class: 'stack' });
  box.append(h('summary', null, cfg.title + ' (' + list.length + ')'), body);

  const showForm = (row) => {
    const f = buildForm(cfg.fields, row || {});
    const btn = h('button', { class: 'btn primary small', type: 'submit' }, row ? 'Save changes' : 'Add');
    return h('form', { class: 'card flat', onsubmit: async (e) => {
      e.preventDefault(); const v = f.read();
      for (const k of Object.keys(v)) if (v[k] === '' ) v[k] = null;
      await guarded(btn, async () => {
        if (row) await db.update(cfg.table, { id: eq(row.id) }, v); else await db.insert(cfg.table, [{ ...v, entry_id: entryId }]);
        rerender();
      }, row ? 'Saved.' : 'Added.');
    } }, f.rows, h('div', { class: 'row' }, btn,
      h('button', { class: 'btn small', type: 'button', onclick: draw }, 'Cancel')));
  };

  function draw() {
    clear(body);
    list.forEach((r) => body.appendChild(h('div', { class: 'child-row' },
      h('span', null, cfg.summary(r)),
      h('span', { class: 'row' },
        h('button', { class: 'btn small', type: 'button', onclick: () => { clear(body); body.appendChild(showForm(r)); } }, 'Edit'),
        h('button', { class: 'btn small danger', type: 'button', onclick: async () => {
          if (!window.confirm('Delete this item? Any source link attached to it will show as “(deleted item)” until you remove it under Source claims.')) return;
          try { await db.remove(cfg.table, { id: eq(r.id) }); rerender(); } catch (err) { toast(friendlyError(err), 'error', 8000); }
        } }, 'Delete')))));
    if (!list.length) body.appendChild(h('p', { class: 'muted small' }, 'Nothing recorded. Leave empty if unknown.'));
    body.appendChild(h('button', { class: 'btn small', type: 'button', onclick: () => { clear(body); body.appendChild(showForm(null)); } }, '+ Add'));
  }
  draw();
  return box;
}

// ------------------------------------------------------- claim-level sources ---

const FIELD_TABLE = {
  alternative_spelling: 'alternative_spellings', pronunciation: 'pronunciations', definition: 'definitions', example: 'examples',
  translation: 'translations', origin: 'linguistic_origins', etymology: 'linguistic_origins',
  regional_variation: 'regional_variations', related_word: 'related_words',
};

function claimManager(entryId, claims, sources, rows, rerender) {
  const srcName = (id) => sources.find((s) => s.id === id)?.title || '(unknown source)';
  const targetLabel = (c) => {
    if (!c.target_table) return 'whole field';
    const r = rows[c.target_table]?.find((x) => x.id === c.target_id);
    return r ? clip(r.spelling || r.definition || r.sentence || r.text || r.ipa || r.etymology || r.form || r.relation || '', 40) : '(deleted item)';
  };

  const fieldSel = h('select', null, Object.entries(FIELD_LABEL).map(([k, v]) => h('option', { value: k }, v.replace(/^the |^an? /, ''))));
  const targetSel = h('select', null);
  const srcSel = h('select', null, sources.map((s) => h('option', { value: s.id }, s.title + (s.is_published ? '' : ' (unpublished)'))));
  const supportSel = h('select', null, Object.entries(SUPPORT_LABEL).map(([k, v]) => h('option', { value: k }, v)));
  const locator = h('input', { placeholder: 'Page, section or entry number' });
  const note = h('input', { placeholder: 'Optional note' });

  const refreshTargets = () => {
    clear(targetSel);
    const table = FIELD_TABLE[fieldSel.value];
    targetSel.appendChild(h('option', { value: '' }, table ? 'Whole field (all items)' : 'This field'));
    if (table) for (const r of rows[table] || []) targetSel.appendChild(h('option', { value: r.id }, clip(r.spelling || r.definition || r.sentence || r.text || r.ipa || r.etymology || r.form || r.relation || r.id, 50)));
  };
  fieldSel.addEventListener('change', refreshTargets); refreshTargets();

  const btn = h('button', { class: 'btn primary small', type: 'submit' }, 'Attach source');
  const form = h('form', { class: 'card flat stack', onsubmit: async (e) => {
    e.preventDefault();
    if (!sources.length) { toast('Add a source first (Sources section).', 'error'); return; }
    const table = FIELD_TABLE[fieldSel.value];
    const row = { entry_id: entryId, source_id: srcSel.value, field: fieldSel.value, support: supportSel.value, locator: locator.value.trim() || null, note: note.value.trim() || null };
    if (table && targetSel.value) { row.target_table = table; row.target_id = targetSel.value; }
    await guarded(btn, async () => { await db.insert('entry_source_claims', [row]); rerender(); }, 'Source attached to that statement.');
  } },
    h('p', { class: 'muted small' }, 'Link a source to the specific statement it supports. A source that supports a definition does not automatically support the origin.'),
    h('div', { class: 'grid cols-2' },
      h('div', { class: 'field' }, h('label', null, 'Statement type'), fieldSel),
      h('div', { class: 'field' }, h('label', null, 'Which item'), targetSel),
      h('div', { class: 'field' }, h('label', null, 'Source'), srcSel),
      h('div', { class: 'field' }, h('label', null, 'Relationship'), supportSel),
      h('div', { class: 'field' }, h('label', null, 'Locator'), locator), h('div', { class: 'field' }, h('label', null, 'Note'), note)),
    btn);

  return h('details', { class: 'child-block', open: claims.length > 0 || null },
    h('summary', null, 'Source claims (' + claims.length + ')'),
    h('div', { class: 'stack' },
      claims.length ? claims.map((c) => h('div', { class: 'child-row' },
        h('span', null, h('strong', null, srcName(c.source_id)), ' ' + SUPPORT_LABEL[c.support] + ' ', FIELD_LABEL[c.field] || c.field, ' → ', targetLabel(c), c.locator ? ' (' + c.locator + ')' : ''),
        h('button', { class: 'btn small danger', type: 'button', onclick: async () => {
          if (!window.confirm('Remove this source link?')) return;
          try { await db.remove('entry_source_claims', { id: eq(c.id) }); rerender(); } catch (err) { toast(friendlyError(err), 'error', 8000); }
        } }, 'Remove'))) : h('p', { class: 'muted small' }, 'No sources attached yet.'),
      form));
}
