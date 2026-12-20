// Orthography manager. Content comes from docs/orthography/TUNSI_ORTHOGRAPHY_v0.3.md (migration 0007).
// New items default to "unresolved" and "draft" so nothing is published as final by accident.
import { h, clear, toast, append } from '../util.js';
import { db, eq } from '../api.js';
import { resolutionBadge, statusBadge } from '../ui.js';
import { RULE_CATEGORIES } from '../views/sections.js';
import { buildForm, opts, guarded, friendlyError } from './forms.js';

const KINDS = [['vowel', 'Vowel'], ['consonant', 'Consonant'], ['custom', 'Custom letter'], ['digraph', 'Digraph'], ['auxiliary', 'Auxiliary letter'], ['other', 'Other symbol']];
const RES = [
  ['unresolved', 'Unresolved (still being decided)'], ['provisional', 'Provisional (under consideration)'],
  ['proposed', 'Proposed (working proposal)'], ['partially_established', 'Partially established'],
  ['established', 'Established (confirmed by the owner)'],
];
const STATUS = [['draft', 'Draft (hidden)'], ['published', 'Published'], ['unpublished', 'Unpublished']];

const SETS = {
  letters: {
    table: 'orthography_letters', title: 'Letters & sounds', order: 'sort_order.asc,glyph.asc',
    fields: [
      { name: 'glyph', label: 'Letter / symbol (lowercase)', required: true, spelling: false }, { name: 'uppercase', label: 'Uppercase form' }, { name: 'name', label: 'Name' },
      { name: 'kind', label: 'Kind', type: 'select', options: KINDS, default: 'other' },
      { name: 'ipa_values', label: 'IPA sounds', type: 'list', hint: 'Comma separated, without slashes.' },
      { name: 'description', label: 'Description / notes', type: 'textarea' },
      { name: 'examples', label: 'Examples', type: 'lines', hint: 'One per line: form | IPA | note (IPA and note optional).' },
      { name: 'resolution', label: 'Decision status', type: 'select', options: RES, default: 'unresolved' },
      { name: 'status', label: 'Visibility', type: 'select', options: STATUS, default: 'draft' },
      { name: 'sort_order', label: 'Order', type: 'number', default: 0 },
    ],
    line: (r) => [h('strong', null, r.glyph), r.name ? ' · ' + r.name : '', ' · ', (KINDS.find((k) => k[0] === r.kind) || [])[1]],
  },
  rules: {
    table: 'orthography_rules', title: 'Rules & conventions', order: 'sort_order.asc,title.asc',
    fields: [
      { name: 'category', label: 'Category', type: 'select', options: opts(RULE_CATEGORIES), default: 'spelling' },
      { name: 'title', label: 'Title', required: true },
      { name: 'body', label: 'Rule text', type: 'textarea', rows: 6, keepEmpty: true, nullable: false },
      { name: 'examples', label: 'Examples', type: 'lines', hint: 'One per line: form | IPA | note.' },
      { name: 'resolution', label: 'Decision status', type: 'select', options: RES, default: 'unresolved' },
      { name: 'status', label: 'Visibility', type: 'select', options: STATUS, default: 'draft' },
      { name: 'sort_order', label: 'Order', type: 'number', default: 0 },
    ],
    line: (r) => [h('strong', null, r.title), ' · ', RULE_CATEGORIES[r.category]],
  },
};

export async function orthographySection({ query, rerender }) {
  const key = query.tab === 'rules' ? 'rules' : 'letters';
  const set = SETS[key];
  const { data } = await db.select(set.table, { order: set.order, limit: 1000 });
  const area = h('div', { class: 'stack' });

  const edit = (row) => {
    clear(area);
    const f = buildForm(set.fields, row || {});
    const btn = h('button', { class: 'btn primary', type: 'submit' }, row ? 'Save' : 'Add');
    area.appendChild(h('form', { class: 'card', onsubmit: async (e) => {
      e.preventDefault(); const v = f.read();
      if (key === 'rules' && v.body == null) v.body = '';
      await guarded(btn, async () => { if (row) await db.update(set.table, { id: eq(row.id) }, v); else await db.insert(set.table, [v]); rerender(); }, 'Saved.');
    } }, h('h3', null, row ? 'Edit' : 'Add'), f.rows,
      h('div', { class: 'row' }, btn, h('button', { class: 'btn', type: 'button', onclick: rerender }, 'Cancel'),
        row ? h('button', { class: 'btn danger', type: 'button', onclick: async () => {
          if (!window.confirm('Delete this item?')) return;
          try { await db.remove(set.table, { id: eq(row.id) }); rerender(); } catch (err) { toast(friendlyError(err), 'error', 8000); }
        } }, 'Delete') : null)));
  };

  append(area, [
    h('div', { class: 'row between' }, h('h3', null, set.title + ' (' + data.length + ')'),
      h('button', { class: 'btn primary small', type: 'button', onclick: () => edit(null) }, '+ Add')),
    data.length ? data.map((r) => h('div', { class: 'child-row' },
      h('span', null, set.line(r)), h('span', { class: 'row' }, resolutionBadge(r.resolution), statusBadge(r.status),
        h('button', { class: 'btn small', type: 'button', onclick: () => edit(r) }, 'Edit'))))
      : h('p', { class: 'muted' }, 'Nothing entered yet.')]);

  return h('div', { class: 'stack' },
    h('h2', null, 'Orthography'),
    h('div', { class: 'notice info' }, 'Entered from the working draft (version 0.3) exactly as written. Only the owner changes a decision status. Items that are not “Established” are shown to visitors as work in progress, never as final. Items stay hidden (Draft) until you publish them.'),
    h('div', { class: 'chips' }, [['letters', 'Letters & sounds'], ['rules', 'Rules & conventions']].map(([k, label]) =>
      h('a', { class: 'chip', href: '#/admin/orthography?tab=' + k, 'aria-current': key === k ? 'page' : null }, label))),
    area);
}
