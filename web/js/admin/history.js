import { h, fmtDateTime } from '../util.js';
import { db, eq } from '../api.js';
import { go } from '../router.js';

const OPLABEL = { INSERT: 'Created', UPDATE: 'Changed', DELETE: 'Deleted' };

export async function historySection({ query }) {
  const filters = {};
  if (query.table) filters.table_name = eq(query.table);
  if (query.entry) filters.entry_id = eq(query.entry);
  const { data } = await db.select('revision_history', { filters, order: 'id.desc', limit: 100 });

  const tableInput = h('input', { value: query.table || '', placeholder: 'Table (e.g. entries)' });
  const entryInput = h('input', { value: query.entry || '', placeholder: 'Entry id' });
  return h('div', { class: 'stack' },
    h('h2', null, 'Revision history'),
    h('p', { class: 'muted small' }, 'Every change is recorded by the database itself, including deletions. This log cannot be edited from the website.'),
    h('form', { class: 'row', onsubmit: (e) => { e.preventDefault(); go('/admin/history', { table: tableInput.value.trim(), entry: entryInput.value.trim() }); } },
      tableInput, entryInput, h('button', { class: 'btn small', type: 'submit' }, 'Filter')),
    data.length ? data.map(card) : h('div', { class: 'empty' }, 'No revisions recorded.'));
}

function card(r) {
  const changed = r.operation === 'UPDATE'
    ? Object.keys(r.new_data || {}).filter((k) => k !== 'updated_at' && JSON.stringify(r.old_data?.[k]) !== JSON.stringify(r.new_data[k])) : [];
  const fmt = (v) => (v == null ? '∅' : typeof v === 'object' ? JSON.stringify(v) : String(v));
  const row = r.new_data || r.old_data || {};
  const label = row.headword || row.title || row.spelling || row.definition || row.sentence || row.glyph || row.form || row.text || '';
  return h('details', { class: 'card flat' },
    h('summary', null, OPLABEL[r.operation] + ' · ' + r.table_name + (label ? ' · ' + String(label).slice(0, 60) : '') + ' · ' + fmtDateTime(r.changed_at)),
    h('div', { class: 'stack' },
      r.operation === 'UPDATE'
        ? changed.map((k) => h('div', null, h('strong', null, k + ': '), h('span', { class: 'diff-old' }, fmt(r.old_data[k])), ' → ', h('span', { class: 'diff-new' }, fmt(r.new_data[k]))))
        : h('pre', { class: 'mono small', style: undefined }, JSON.stringify(row, null, 2)),
      r.entry_id ? h('a', { class: 'small', href: '#/admin/entries/' + r.entry_id }, 'Open entry') : null));
}
