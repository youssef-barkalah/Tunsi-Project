// Word Builder: one screen for a whole word. It edits ONE document (see worddoc.js) and talks
// only to the database functions of migrations 0009/0010. Authorization is the database's job:
//  - a never-published word is saved directly (admin_save_word),
//  - a PUBLISHED word is edited as a draft revision; visitors keep the current version until
//    "Publish revision" is pressed. The database refuses any other change to a published word.
// This file never invents Tunsi content: it only shapes what the administrator types.
import { h, clear, toast, append } from '../util.js';
import { db, eq, ilike, inList } from '../api.js';
import { go } from '../router.js';
import { statusBadge, researchBadge } from '../ui.js';
import { guarded, friendlyError, confirmTyped, loadAllowedChars } from './forms.js';
import { checkSpelling, changesUnderNfc } from '../orthography.js';
import * as W from './worddoc.js';

// DOM append() would print null children as the word "null"; this skips them.
const put = (el, ...kids) => append(el, kids);

export async function wordsSection(ctx) {
  const { params } = ctx;
  if (params.id === 'new') return editor(null);
  if (params.id) return editor(params.id);
  return list(ctx);
}

// ------------------------------------------------------------------ list ---

async function list({ query }) {
  const status = ['draft', 'published', 'unpublished'].includes(query.status) ? query.status : '';
  const q = (query.q || '').trim();
  const filters = {};
  if (status) filters.status = eq(status);
  if (q) filters.headword = ilike(q);
  const [{ data }, { data: open }, { data: cats }] = await Promise.all([
    db.select('entries', { select: 'id,headword,status,research_status,category_id,is_featured,updated_at', filters, order: 'headword.asc', limit: 300 }),
    db.select('entry_revisions', { select: 'entry_id,revision_no', filters: { status: eq('draft') } }),
    db.select('categories', { select: 'id,name' }),
  ]);
  const openSet = new Set(open.map((r) => r.entry_id));
  const catName = Object.fromEntries(cats.map((c) => [c.id, c.name]));
  const search = h('input', { type: 'search', value: q, placeholder: 'Filter by headword…', 'aria-label': 'Filter words' });
  return h('div', { class: 'stack' },
    h('div', { class: 'row between' }, h('h2', null, 'Words'), h('a', { class: 'btn primary', href: '#/admin/words/new' }, '+ New word')),
    h('form', { class: 'row', onsubmit: (e) => { e.preventDefault(); go('/admin/words', { q: search.value.trim(), status }); } },
      search, h('button', { class: 'btn small', type: 'submit' }, 'Filter')),
    h('div', { class: 'chips' }, [['', 'All'], ['draft', 'Draft'], ['published', 'Published'], ['unpublished', 'Unpublished']].map(([k, label]) =>
      h('a', { class: 'chip', href: '#/admin/words' + (k || q ? '?' + new URLSearchParams({ ...(k ? { status: k } : {}), ...(q ? { q } : {}) }) : ''), 'aria-current': status === k ? 'page' : null }, label))),
    data.length ? h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Headword', 'Class', 'Status', 'Research', ''].map((x) => h('th', null, x)))),
      h('tbody', null, data.map((e) => h('tr', null,
        h('td', null, h('a', { href: '#/admin/words/' + e.id }, e.headword), e.is_featured ? h('span', { class: 'chip', title: 'Featured on the home page' }, 'featured') : null),
        h('td', null, catName[e.category_id] || ''),
        h('td', null, statusBadge(e.status), openSet.has(e.id) ? h('span', { class: 'chip', title: 'A draft revision is waiting to be published' }, 'draft revision') : null),
        h('td', null, researchBadge(e.research_status)),
        h('td', null, h('a', { class: 'btn small', href: '#/admin/words/' + e.id }, 'Open')))))))
      : h('div', { class: 'empty' }, q || status ? 'No word matches this filter.' : 'No words yet. Use “New word” to start.'));
}

// ---------------------------------------------------------------- editor ---

async function editor(initialId) {
  let id = initialId;
  const [cats, subs, regs, regions] = await Promise.all([
    db.select('categories', { order: 'sort_order.asc' }), db.select('subcategories', { order: 'sort_order.asc' }),
    db.select('registers', { order: 'sort_order.asc' }), db.select('regions', { order: 'sort_order.asc' })]);
  const lookups = { cats: cats.data, subs: subs.data, regs: regs.data, regions: regions.data };

  const st = { status: 'new', featured: false, doc: W.emptyDoc(), rev: null, dirty: false, saving: false, version: 0, again: false };
  if (id) {
    const w = await db.rpc('admin_get_word', { p_entry: id });
    st.status = w.status; st.featured = !!w.is_featured; st.rev = w.revision || null;
    st.doc = W.fromServer(st.rev ? st.rev.payload : w.document);
  }
  // headwords of the words this word links to (to show a name instead of an id)
  const names = new Map();
  const sources = (await db.select('sources', { select: 'id,title,author,is_published', order: 'title.asc' })).data;
  const linkIds = (st.doc.related_words || []).map((r) => r.related_entry_id).filter(Boolean);
  if (linkIds.length) for (const e of (await db.select('entries', { select: 'id,headword', filters: { id: inList(linkIds) } })).data) names.set(e.id, e.headword);
  const readOnly = () => st.status === 'published' && !st.rev;
  const allowedP = loadAllowedChars();

  const root = h('div', { class: 'stack-lg wordbuilder' });
  const statusLine = h('div', { class: 'wb-status', role: 'status', 'aria-live': 'polite' });
  const problemsBox = h('div', { class: 'notice error', role: 'alert', hidden: true });
  const form = h('div', { class: 'stack-lg' });
  const side = h('div', { class: 'stack' });
  // created once: the side panel is redrawn after every save, but a review result and a typed note must survive that
  const diffBox = h('div', { class: 'stack', 'aria-live': 'polite' });
  const note = h('input', { type: 'text', id: 'wb-pubnote', placeholder: 'Note for the history (optional)' });

  const setStatus = (text) => { statusLine.textContent = text; };
  let timer = null;
  const touch = () => {
    st.dirty = true; st.version++;
    setStatus('Unsaved changes…');
    clearTimeout(timer); timer = setTimeout(() => save(false), 2500);
  };

  async function save(manual) {
    if (readOnly()) return true;
    clearTimeout(timer);
    if (st.saving) { st.again = true; return false; }
    const problems = W.validateDoc(st.doc);
    problemsBox.hidden = !problems.length;
    clear(problemsBox);
    if (problems.length) {
      put(problemsBox, h('strong', null, 'Not saved yet: '), h('ul', null, problems.map((p) => h('li', null, p.message))));
      setStatus('Not saved: complete the fields listed above.');
      if (!manual) return false;
      return false;
    }
    st.saving = true; const v = st.version; setStatus('Saving…');
    const payload = W.cleanDoc(st.doc);
    try {
      if (!id) {
        const w = await db.rpc('admin_create_word', { p_payload: payload });
        id = w.id; st.dirty = false; toast('Word created as a draft.', 'ok'); go('/admin/words/' + id); return true;
      }
      if (st.rev) st.rev = await db.rpc('admin_save_revision', { p_revision: st.rev.id, p_payload: payload });
      else await db.rpc('admin_save_word', { p_entry: id, p_payload: payload });
      if (st.version === v) st.dirty = false;
      setStatus(st.dirty ? 'Unsaved changes…' : 'Saved at ' + new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) + (st.rev ? ' (draft revision; visitors still see the published version)' : ''));
      if (st.rev) drawSide();
      return !st.dirty;
    } catch (err) {
      setStatus('Not saved: ' + friendlyError(err));
      toast(friendlyError(err), 'error', 9000);
      return false;
    } finally {
      st.saving = false;
      if (st.again || st.version !== v) { st.again = false; clearTimeout(timer); timer = setTimeout(() => save(false), 600); }
    }
  }
  window.addEventListener('beforeunload', (e) => { if (st.dirty && document.body.contains(root)) { e.preventDefault(); e.returnValue = ''; } });

  // ---------- controls ----------
  async function spellingHint(input, box) {
    const run = async () => {
      const found = checkSpelling(input.value, await allowedP).map((x) => x.message);
      if (changesUnderNfc(input.value)) found.push('A letter typed as a base letter plus a separate mark will be saved as the single standard character; the letter itself is not changed.');
      box.textContent = found.join(' '); box.hidden = !found.length;
    };
    input.addEventListener('input', run); run();
  }

  function control(obj, f, { id: cid, redrawOn = false, dis }) {
    const v = obj[f.name];
    let input;
    if (f.type === 'textarea') { input = h('textarea', { id: cid, rows: 3 }); input.value = v ?? ''; }
    else if (f.type === 'select') {
      input = h('select', { id: cid }, f.options.map(([val, label]) => h('option', { value: val }, label)));
      input.value = v ?? f.default ?? f.options[0][0];
      if (obj[f.name] == null) obj[f.name] = input.value;
    } else { input = h('input', { id: cid, type: f.type === 'number' ? 'number' : 'text', min: f.min, autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' }); input.value = v ?? ''; }
    if (dis) input.disabled = true;
    input.addEventListener(f.type === 'select' ? 'change' : 'input', () => {
      obj[f.name] = f.type === 'number' ? (input.value === '' ? null : Number(input.value)) : input.value;
      touch(); if (redrawOn) drawForm();
    });
    const hint = h('div', { class: 'hint spelling-warning', hidden: true });
    if (f.tunsi) spellingHint(input, hint);
    return h('div', { class: 'field' }, h('label', { for: cid }, f.label + (f.required ? ' *' : '')), input, f.tunsi ? hint : null);
  }

  function regionControl(row, f, cid, dis) {
    const sel = h('select', { id: cid + '-id', 'aria-label': f.label + ' (list)' }, [h('option', { value: '' }, '(choose a region)'),
      ...lookups.regions.map((r) => h('option', { value: r.id }, r.name))]);
    sel.value = row.region_id || '';
    const text = h('input', { id: cid, type: 'text', placeholder: 'or type a custom label', 'aria-label': f.label + ' (custom label)', autocomplete: 'off' });
    text.value = row.region ?? '';
    const nameOf = (rid) => lookups.regions.find((r) => r.id === rid)?.name;
    if (dis) { sel.disabled = true; text.disabled = true; }
    sel.addEventListener('change', () => {
      const prev = nameOf(row.region_id);
      row.region_id = sel.value || null;
      if (!text.value.trim() || text.value === prev) { row.region = nameOf(sel.value) ?? ''; text.value = row.region; }
      touch();
    });
    text.addEventListener('input', () => { row.region = text.value; touch(); });
    return h('div', { class: 'field' }, h('label', { for: cid + '-id' }, f.label + (f.required ? ' *' : '')), h('div', { class: 'row' }, sel, text));
  }

  // Pick another word by searching its headword (a link, never a copy).
  function wordControl(row, f, cid, dis) {
    const shown = h('div', { class: 'muted', id: cid + '-name' }, row[f.name] ? (names.get(row[f.name]) || 'linked word') : '(no word chosen)');
    const find = h('input', { id: cid, type: 'search', placeholder: 'Search a headword to link…', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', 'aria-describedby': cid + '-name' });
    const list = h('ul', { class: 'list-plain' });
    if (dis) find.disabled = true;
    let t = null;
    find.addEventListener('input', () => {
      clearTimeout(t);
      t = setTimeout(async () => {
        clear(list); const q = find.value.trim(); if (!q) return;
        const filters = { headword: ilike(q) }; if (id) filters.id = 'neq.' + id;
        try {
          const { data } = await db.select('entries', { select: 'id,headword,status', filters, order: 'headword.asc', limit: 8 });
          put(list, ...(data.length ? data.map((e) => h('li', null, h('button', { class: 'btn small', type: 'button', onclick: () => {
            row[f.name] = e.id; names.set(e.id, e.headword); shown.textContent = e.headword + (e.status === 'published' ? '' : ' (not published: visitors will not see this link)'); clear(list); find.value = ''; touch();
          } }, e.headword + ' · ' + e.status))) : [h('li', { class: 'muted small' }, 'No word found.')]));
        } catch (err) { put(list, h('li', { class: 'muted small' }, friendlyError(err))); }
      }, 250);
    });
    return h('div', { class: 'field' }, h('label', { for: cid }, f.label + (f.required ? ' *' : '')), shown, find, list);
  }

  // A source from the Sources screen. Visitors see a source only when it is published there.
  function sourceControl(row, f, cid, dis) {
    const sel = h('select', { id: cid }, [h('option', { value: '' }, sources.length ? '(choose a source)' : '(no sources yet: add one in Sources)'),
      ...sources.map((x) => h('option', { value: x.id }, x.title + (x.author ? ' · ' + x.author : '') + (x.is_published ? '' : ' (not published)')))]);
    sel.value = row[f.name] || ''; sel.disabled = dis;
    sel.addEventListener('change', () => { row[f.name] = sel.value || null; touch(); });
    return h('div', { class: 'field' }, h('label', { for: cid }, f.label + ' *'), sel);
  }

  // The part of the word the source speaks about: the word itself, or one filled-in row of it.
  function targetControl(row, f, cid, dis) {
    const sel = h('select', { id: cid });
    const fill = () => {
      clear(sel); sel.appendChild(h('option', { value: '' }, '(choose what it speaks about)'));
      const groups = new Map();
      for (const t of W.claimTargets(st.doc)) { if (!groups.has(t.group)) groups.set(t.group, h('optgroup', { label: t.group })); groups.get(t.group).appendChild(h('option', { value: t.value }, t.label)); }
      for (const g of groups.values()) sel.appendChild(g);
      sel.value = W.targetValueOf(row);
    };
    fill(); sel.disabled = dis;
    sel.addEventListener('focus', fill); sel.addEventListener('mousedown', fill);   // labels follow what you typed since
    sel.addEventListener('change', () => { W.applyTarget(row, sel.value, st.doc); touch(); });
    return h('div', { class: 'field' }, h('label', { for: cid }, f.label + ' *'), sel);
  }

  function rowEditor(section, row, index) {
    const dis = readOnly();
    const visible = section.fields.filter((f) => !f.showIf || f.showIf(row));
    const mk = (f) => {
      const cid = `wb-${section.table}-${index}-${f.name}`;
      if (f.type === 'region') return regionControl(row, f, cid, dis);
      if (f.type === 'word') return wordControl(row, f, cid, dis);
      if (f.type === 'source') return sourceControl(row, f, cid, dis);
      if (f.type === 'claimtarget') return targetControl(row, f, cid, dis);
      // fields that decide which other fields show must redraw the form
      const redrawOn = section.fields.some((g) => g.showIf && /\brow\.|\br\./.test(String(g.showIf)) && String(g.showIf).includes(f.name));
      return control(row, f, { id: cid, redrawOn, dis });
    };
    const main = visible.filter((f) => !f.advanced).map(mk);
    const adv = visible.filter((f) => f.advanced);
    const advOpen = adv.some((f) => row[f.name] != null && row[f.name] !== '' && row[f.name] !== f.default);
    const details = adv.length ? h('details', advOpen ? { open: true } : null, h('summary', null, 'More options'), ...adv.map(mk)) : null;
    return h('fieldset', { class: 'wb-row' },
      h('legend', null, (section.one || section.title.replace(/s$/, '')) + ' ' + (index + 1)),
      h('div', { class: 'wb-grid' }, main), details,
      dis ? null : h('button', { class: 'btn small danger', type: 'button', onclick: () => {
        st.doc[section.table] = st.doc[section.table].filter((r) => r !== row); touch(); drawForm();
      } }, 'Remove'));
  }

  function sectionCard(section) {
    const rows = st.doc[section.table];
    return h('section', { class: 'card stack wb-section', 'aria-label': section.title },
      h('h2', null, section.title), rows.map((r, i) => rowEditor(section, r, i)),
      !rows.length ? h('p', { class: 'muted small' }, 'None yet.') : null,
      readOnly() ? null : h('button', { class: 'btn small', type: 'button', onclick: () => {
        rows.push(W.newRow(section.table, rows)); touch(); drawForm();
        const last = form.querySelectorAll('section[aria-label="' + section.title + '"] fieldset');
        last[last.length - 1]?.querySelector('input,textarea,select')?.focus();
      } }, '+ ' + section.addLabel));
  }

  function basicsCard() {
    const dis = readOnly(); const e = st.doc.entry;
    const head = h('input', { id: 'wb-headword', type: 'text', required: true, autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' });
    head.value = e.headword ?? ''; head.disabled = dis;
    const hint = h('div', { class: 'hint spelling-warning', hidden: true });
    head.addEventListener('input', () => { e.headword = head.value; touch(); });
    spellingHint(head, hint);
    const sel = (key, label, options, empty, extra) => {
      const s = h('select', { id: 'wb-' + key }, [h('option', { value: '' }, empty), ...options.map(([v, l]) => h('option', { value: v }, l))]);
      s.value = e[key] ?? ''; s.disabled = dis;
      s.addEventListener('change', () => { e[key] = s.value || null; if (key === 'category_id') e.subcategory_id = null; touch(); if (key === 'category_id') drawForm(); });
      return h('div', { class: 'field' }, h('label', { for: 'wb-' + key }, label), s, extra || null);
    };
    const subOptions = lookups.subs.filter((s) => s.category_id === e.category_id).map((s) => [s.id, s.name]);
    const conf = h('textarea', { id: 'wb-conf', rows: 2 }); conf.value = e.confidence_note ?? ''; conf.disabled = dis;
    conf.addEventListener('input', () => { e.confidence_note = conf.value; touch(); });
    return h('section', { class: 'card stack wb-section', 'aria-label': 'Basics' },
      h('h2', null, 'Basics'),
      h('div', { class: 'field' }, h('label', { for: 'wb-headword' }, 'Headword *'), head, hint),
      h('div', { class: 'wb-grid' },
        sel('category_id', 'Word class', lookups.cats.filter((c) => c.is_active || c.id === e.category_id).map((c) => [c.id, c.name]), '(not set)'),
        e.category_id && subOptions.length ? sel('subcategory_id', 'Subcategory', subOptions, '(none)') : null,
        sel('register_id', 'Register', lookups.regs.filter((r) => r.is_active || r.id === e.register_id).map((r) => [r.id, r.name]), '(not set)'),
        sel('research_status', 'Research status', W.RESEARCH_OPTIONS, '', h('div', { class: 'hint' }, '“Verified” needs at least one source claim on the word.'))),
      h('div', { class: 'field' }, h('label', { for: 'wb-conf' }, 'Confidence note'), conf));
  }

  function drawForm() {
    clear(form);
    put(form, readOnly() ? h('div', { class: 'notice info' }, 'This word is published. Editing it creates a draft revision: visitors keep seeing the current version until you publish the revision.') : null,
      problemsBox, basicsCard(), ...W.SECTIONS.map(sectionCard));
  }

  // ---------- side panel: status, featured, revision ----------
  async function reload() { clear(root); go('/admin/words/' + id); }

  function drawSide() {
    clear(side);
    if (!id) { put(side, h('div', { class: 'card stack' }, h('p', { class: 'muted' }, 'Saved as a draft the first time you press Save. Nothing is public until you publish.'))); return; }
    const box = h('div', { class: 'card stack', 'aria-label': 'Status' }, h('div', { class: 'row' }, statusBadge(st.status), st.rev ? h('span', { class: 'chip' }, 'draft revision ' + st.rev.revision_no) : null));
    const feat = h('input', { type: 'checkbox', id: 'wb-featured' }); feat.checked = st.featured;
    feat.addEventListener('change', async () => {
      try { await db.update('entries', { id: eq(id) }, { is_featured: feat.checked }); st.featured = feat.checked; toast(feat.checked ? 'Featured.' : 'No longer featured.', 'ok'); }
      catch (e) { feat.checked = st.featured; toast(friendlyError(e), 'error'); }
    });
    put(box, h('label', { class: 'row', for: 'wb-featured' }, feat, 'Featured on the home page'));

    if (st.status !== 'published') {
      put(box, h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => {
        if (!(await save(true))) return toast('Fix the problems first; the word was not published.', 'error');
        if (!window.confirm('Publish this word? Visitors will be able to see it.')) return;
        await guarded(ev.currentTarget, async () => { await db.update('entries', { id: eq(id) }, { status: 'published' }); await reload(); }, 'Published.');
      } }, 'Publish word'));
    } else {
      put(box, h('button', { class: 'btn', type: 'button', onclick: async (ev) => {
        if (!window.confirm('Unpublish this word? It disappears from the public site (nothing is deleted).')) return;
        await guarded(ev.currentTarget, async () => { await db.update('entries', { id: eq(id) }, { status: 'unpublished' }); await reload(); }, 'Unpublished.');
      } }, 'Unpublish'));
    }
    if (st.status === 'published' && !st.rev) {
      put(box, h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => {
        await guarded(ev.currentTarget, async () => { await db.rpc('admin_start_revision', { p_entry: id }); await reload(); }, 'Draft revision started.');
      } }, 'Edit (start a draft revision)'));
    }
    put(side, box);

    if (st.rev) {
      const rb = h('div', { class: 'card stack', 'aria-label': 'Draft revision' }, h('h2', null, 'Draft revision ' + st.rev.revision_no),
        st.rev.is_stale ? h('div', { class: 'notice error', role: 'alert' }, 'The published word changed after this draft was started, so it cannot be published. Discard it and start again.') : null,
        h('p', { class: 'muted small' }, 'Visitors still see the published version. Nothing changes publicly until you publish this revision.'),
        h('button', { class: 'btn', type: 'button', onclick: async (ev) => {
          if (!(await save(true))) return;
          await guarded(ev.currentTarget, async () => {
            const d = await db.rpc('admin_diff_revision', { p_revision: st.rev.id }); const lines = W.diffLines(d);
            clear(diffBox); put(diffBox, h('h3', null, 'What will change'), lines.length ? h('ul', { class: 'wb-diff' }, lines.map((l) => h('li', null, l))) : h('p', { class: 'muted' }, 'No differences from the published word.'));
          });
        } }, 'Review changes'),
        diffBox,
        h('div', { class: 'field' }, h('label', { for: 'wb-pubnote' }, 'Publish note'), note),
        h('button', { class: 'btn', type: 'button', onclick: async (ev) => {
          if (!(await save(true))) return;
          await guarded(ev.currentTarget, async () => {
            const r = await db.rpc('admin_publish_revision', { p_revision: st.rev.id, p_note: null, p_dry_run: true });
            clear(diffBox); put(diffBox, r.ok ? h('div', { class: 'notice ok' }, 'The check passed: this revision can be published.') : h('div', { class: 'notice error', role: 'alert' }, 'It cannot be published yet: ' + (r.error || 'unknown problem')));
          });
        } }, 'Check it can be published'),
        h('button', { class: 'btn primary', type: 'button', disabled: st.rev.is_stale || null, onclick: async (ev) => {
          if (!(await save(true))) return;
          if (!window.confirm('Publish this revision? Visitors will see the new version immediately.')) return;
          await guarded(ev.currentTarget, async () => { await db.rpc('admin_publish_revision', { p_revision: st.rev.id, p_note: note.value.trim() || null, p_dry_run: false }); await reload(); }, 'Revision published.');
        } }, 'Publish revision'),
        h('button', { class: 'btn danger', type: 'button', onclick: async (ev) => {
          if (!window.confirm('Discard this draft revision? The published word is not affected.')) return;
          await guarded(ev.currentTarget, async () => { st.dirty = false; await db.rpc('admin_discard_revision', { p_revision: st.rev.id }); await reload(); }, 'Draft discarded.');
        } }, 'Discard draft'));
      put(side, rb);
    }
    put(side, h('div', { class: 'card stack' }, h('button', { class: 'btn danger small', type: 'button', onclick: async () => {
      if (!confirmTyped('Delete this word and all its details? This cannot be undone. (Use Backup first if unsure.)', st.doc.entry.headword)) return;
      try { st.dirty = false; await db.remove('entries', { id: eq(id) }); toast('Deleted.', 'ok'); go('/admin/words'); } catch (e) { toast(friendlyError(e), 'error'); }
    } }, 'Delete word…')));
  }

  const saveBtn = h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => { await guarded(ev.currentTarget, () => save(true)); } }, id ? 'Save' : 'Create draft word');
  const title = id ? (st.doc.entry.headword || 'Word') : 'New word';
  put(root, 
    h('div', { class: 'row between' }, h('h2', null, title), h('a', { href: '#/admin/words' }, '← All words')),
    h('div', { class: 'wb-layout' }, form, side),
    h('div', { class: 'wb-bar' }, readOnly() ? h('span', { class: 'muted' }, 'Read only: start a draft revision to edit.') : saveBtn, statusLine));
  drawForm(); drawSide();
  return root;
}
