import { h, toast, isUuid } from '../util.js';
import { db, eq } from '../api.js';
import { go } from '../router.js';
import { SOURCE_TYPE_LABEL, RELIABILITY_LABEL } from '../ui.js';
import { buildForm, opts, guarded, friendlyError, confirmTyped } from './forms.js';

export async function sourcesSection(ctx) {
  const { params } = ctx;
  if (params.id) return sourceForm(params.id === 'new' ? null : params.id, ctx);
  const [{ data }, claims] = await Promise.all([
    db.select('sources', { select: 'id,title,author,source_type,reliability,is_published', order: 'title.asc', limit: 1000 }),
    db.select('entry_source_claims', { select: 'source_id', limit: 5000 }),
  ]);
  const uses = new Map(); claims.data.forEach((c) => uses.set(c.source_id, (uses.get(c.source_id) || 0) + 1));
  return h('div', { class: 'stack' },
    h('div', { class: 'row between' }, h('h2', null, 'Sources'), h('a', { class: 'btn primary', href: '#/admin/sources/new' }, '+ Add source')),
    h('p', { class: 'muted small' }, 'AI-generated text is not a valid source type and cannot be recorded here.'),
    data.length ? h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Title', 'Type', 'Reliability', 'Claims', 'Public', ''].map((t) => h('th', null, t)))),
      h('tbody', null, data.map((s) => h('tr', null,
        h('td', null, h('strong', null, s.title), s.author ? h('div', { class: 'muted small' }, s.author) : null),
        h('td', null, SOURCE_TYPE_LABEL[s.source_type]), h('td', null, RELIABILITY_LABEL[s.reliability]),
        h('td', null, String(uses.get(s.id) || 0)), h('td', null, s.is_published ? 'Yes' : 'No'),
        h('td', null, h('a', { class: 'btn small', href: '#/admin/sources/' + s.id }, 'Edit'))))))) :
      h('div', { class: 'empty' }, 'No sources yet.'));
}

async function sourceForm(id, { rerender }) {
  let src = null; let privateNotes = '';
  if (id) {
    if (!isUuid(id)) return h('div', { class: 'empty' }, 'Invalid id.');
    src = await db.one('sources', { filters: { id: eq(id) } });
    if (!src) return h('div', { class: 'empty' }, 'Source not found.');
    const pn = await db.one('source_private_notes', { filters: { source_id: eq(id) } });
    privateNotes = pn?.notes || '';
  }
  const f = buildForm([
    { name: 'title', label: 'Title', required: true },
    { name: 'author', label: 'Author or institution' },
    { name: 'publication_date', label: 'Publication date', hint: 'Free text: a year, a range, or “unknown”.' },
    { name: 'source_type', label: 'Source type', type: 'select', options: opts(SOURCE_TYPE_LABEL), default: 'book' },
    { name: 'url', label: 'Direct URL (https://…)', type: 'url' },
    { name: 'description', label: 'Description', type: 'textarea' },
    { name: 'access_date', label: 'Access date', type: 'date' },
    { name: 'reliability', label: 'Reliability assessment', type: 'select', options: opts(RELIABILITY_LABEL), default: 'unassessed' },
    { name: 'is_published', label: 'Show this source publicly', type: 'checkbox', hint: 'Unpublished sources are hidden from visitors, along with the claim links that use them.' },
  ], src || {});
  const notes = buildForm([{ name: 'notes', label: 'Private research notes (never public)', type: 'textarea', rows: 5, keepEmpty: true, nullable: false }], { notes: privateNotes });
  const btn = h('button', { class: 'btn primary', type: 'submit' }, id ? 'Save source' : 'Create source');

  return h('div', { class: 'stack' },
    h('p', { class: 'muted small' }, h('a', { href: '#/admin/sources' }, '← Sources')),
    h('h2', null, id ? 'Edit source' : 'Add source'),
    h('form', { class: 'card', onsubmit: async (e) => {
      e.preventDefault(); const v = f.read(); const n = notes.read().notes ?? '';
      await guarded(btn, async () => {
        let sid = id;
        if (id) await db.update('sources', { id: eq(id) }, v); else sid = (await db.insert('sources', [v]))[0].id;
        if (n || privateNotes) await db.upsert('source_private_notes', [{ source_id: sid, notes: n }], 'source_id');
        toast('Saved.'); if (id) rerender(); else go('/admin/sources/' + sid);
      });
    } }, f.rows, notes.rows, btn),
    id ? h('div', { class: 'card flat' }, h('button', { class: 'btn danger', type: 'button', onclick: async () => {
      if (!confirmTyped('Delete this source? It cannot be deleted while entries still cite it.', 'delete')) return;
      try { await db.remove('sources', { id: eq(id) }); toast('Source deleted.'); go('/admin/sources'); }
      catch (err) { toast(err.code === '23503' ? 'This source is still cited by an entry or research note. Remove those links first.' : friendlyError(err), 'error', 8000); }
    } }, 'Delete source')) : null);
}
