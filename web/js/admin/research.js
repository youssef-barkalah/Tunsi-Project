import { h, clear, toast, isUuid, fmtDate } from '../util.js';
import { db, eq } from '../api.js';
import { go } from '../router.js';
import { INFO_LABEL, TOPIC_LABEL, SUPPORT_LABEL, statusBadge } from '../ui.js';
import { buildForm, opts, NULL_OPT, guarded, friendlyError, confirmTyped } from './forms.js';

export async function researchSection(ctx) {
  const { params } = ctx;
  if (params.id) return noteForm(params.id === 'new' ? null : params.id, ctx);
  const { data } = await db.select('research_notes', { select: 'id,title,topic,entry_id,info_type,visibility,status,updated_at', order: 'updated_at.desc', limit: 500 });
  return h('div', { class: 'stack' },
    h('div', { class: 'row between' }, h('h2', null, 'Research notes'), h('a', { class: 'btn primary', href: '#/admin/research/new' }, '+ Add note')),
    h('p', { class: 'muted small' }, 'Notes without an entry appear in the public Research section once published. Notes attached to a word are private unless you set them public.'),
    data.length ? h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Title', 'Topic', 'Evidence', 'Where', 'Status', ''].map((t) => h('th', null, t)))),
      h('tbody', null, data.map((n) => h('tr', null,
        h('td', null, h('strong', null, n.title), h('div', { class: 'muted small' }, fmtDate(n.updated_at))),
        h('td', null, TOPIC_LABEL[n.topic] || ''), h('td', null, INFO_LABEL[n.info_type]),
        h('td', null, (n.entry_id ? 'On a word' : 'Article') + ' · ' + n.visibility), h('td', null, statusBadge(n.status)),
        h('td', null, h('a', { class: 'btn small', href: '#/admin/research/' + n.id }, 'Edit'))))))) :
      h('div', { class: 'empty' }, 'No research notes yet.'));
}

async function noteForm(id, { rerender }) {
  let note = null;
  if (id) {
    if (!isUuid(id)) return h('div', { class: 'empty' }, 'Invalid id.');
    note = await db.one('research_notes', { filters: { id: eq(id) } });
    if (!note) return h('div', { class: 'empty' }, 'Note not found.');
  }
  const [entries, sources, links] = await Promise.all([
    db.select('entries', { select: 'id,headword', order: 'headword.asc', limit: 1000 }),
    db.select('sources', { select: 'id,title', order: 'title.asc', limit: 1000 }),
    id ? db.select('research_note_sources', { filters: { research_note_id: eq(id) } }) : { data: [] },
  ]);
  const f = buildForm([
    { name: 'title', label: 'Title', required: true },
    { name: 'topic', label: 'Topic', type: 'select', options: [NULL_OPT, ...opts(TOPIC_LABEL)] },
    { name: 'entry_id', label: 'Attach to a word (optional)', type: 'select', options: [['', 'No: stand-alone research article'], ...entries.data.map((e) => [e.id, e.headword])] },
    { name: 'body', label: 'Text', type: 'textarea', rows: 12, keepEmpty: true, nullable: false, hint: 'Plain text. Blank line = new paragraph. Separate documented facts from hypotheses, and cite sources below.' },
    { name: 'info_type', label: 'Evidence type', type: 'select', options: opts(INFO_LABEL), default: 'unverified' },
    { name: 'visibility', label: 'Visibility', type: 'select', options: [['private', 'Private'], ['public', 'Public (when published)']], default: 'private' },
    { name: 'status', label: 'Status', type: 'select', options: [['draft', 'Draft'], ['published', 'Published'], ['unpublished', 'Unpublished']], default: 'draft' },
  ], note || {});
  const btn = h('button', { class: 'btn primary', type: 'submit' }, id ? 'Save note' : 'Create note');

  const srcPanel = id ? (() => {
    const srcSel = h('select', null, sources.data.map((s) => h('option', { value: s.id }, s.title)));
    const supSel = h('select', null, Object.entries(SUPPORT_LABEL).map(([k, v]) => h('option', { value: k }, v)));
    const loc = h('input', { placeholder: 'Locator (page, section)' });
    return h('div', { class: 'card stack' }, h('h3', null, 'Sources for this note'),
      links.data.length ? links.data.map((l) => h('div', { class: 'child-row' },
        h('span', null, (sources.data.find((s) => s.id === l.source_id)?.title || '?') + ' ' + SUPPORT_LABEL[l.support] + (l.locator ? ' (' + l.locator + ')' : '')),
        h('button', { class: 'btn small danger', type: 'button', onclick: async () => {
          try { await db.remove('research_note_sources', { research_note_id: eq(id), source_id: eq(l.source_id) }); rerender(); } catch (e) { toast(friendlyError(e), 'error'); }
        } }, 'Remove'))) : h('p', { class: 'muted small' }, 'No sources attached yet.'),
      sources.data.length ? h('div', { class: 'row' }, srcSel, supSel, loc, h('button', { class: 'btn small', type: 'button', onclick: async (ev) => {
        await guarded(ev.currentTarget, async () => { await db.insert('research_note_sources', [{ research_note_id: id, source_id: srcSel.value, support: supSel.value, locator: loc.value.trim() || null }]); rerender(); }, 'Source attached.');
      } }, 'Attach')) : h('p', { class: 'muted small' }, 'Add sources in the Sources section first.'));
  })() : h('p', { class: 'muted small' }, 'Save the note first, then attach sources.');

  return h('div', { class: 'stack' },
    h('p', { class: 'muted small' }, h('a', { href: '#/admin/research' }, '← Research')),
    h('h2', null, id ? 'Edit note' : 'Add note'),
    h('form', { class: 'card', onsubmit: async (e) => {
      e.preventDefault(); const v = f.read(); if (v.body == null) v.body = '';
      await guarded(btn, async () => {
        let nid = id;
        if (id) await db.update('research_notes', { id: eq(id) }, v); else nid = (await db.insert('research_notes', [v]))[0].id;
        toast('Saved.'); if (id) rerender(); else go('/admin/research/' + nid);
      });
    } }, f.rows, btn), srcPanel,
    id ? h('div', { class: 'card flat' }, h('button', { class: 'btn danger', type: 'button', onclick: async () => {
      if (!confirmTyped('Delete this research note?', 'delete')) return;
      try { await db.remove('research_notes', { id: eq(id) }); go('/admin/research'); } catch (err) { toast(friendlyError(err), 'error', 8000); }
    } }, 'Delete note')) : null);
}
