// Studio "Lists": the editable lists behind the Word Builder dropdowns - word classes, subcategories,
// registers and regions. Plain table edits; the database (RLS) decides who may write. Nothing here
// is Tunsi content, and nothing is seeded by this screen. Deleting something that words still use is
// refused by the database (restrict), so a used item is deactivated instead.
import { h, clear, toast } from '../util.js';
import { db, eq } from '../api.js';
import { go } from '../router.js';
import { guarded, friendlyError } from './forms.js';

const LISTS = {
  categories: { title: 'Word classes', one: 'word class', order: 'sort_order.asc,name.asc', fields: [
    { name: 'name', label: 'Name', required: true },
    { name: 'key', label: 'Key', required: true, createOnly: true, pattern: /^[a-z][a-z_]*$/, hint: 'Lower-case letters and underscores. Cannot be changed later.' },
    { name: 'sort_order', label: 'Order', type: 'number' }, { name: 'is_active', label: 'Active', type: 'bool' }] },
  subcategories: { title: 'Subcategories', one: 'subcategory', order: 'sort_order.asc,name.asc', fields: [
    { name: 'category_id', label: 'Word class', type: 'category', required: true, createOnly: true },
    { name: 'name', label: 'Name', required: true },
    { name: 'sort_order', label: 'Order', type: 'number' }, { name: 'is_active', label: 'Active', type: 'bool' }] },
  registers: { title: 'Registers', one: 'register', order: 'sort_order.asc,name.asc', fields: [
    { name: 'name', label: 'Name', required: true }, { name: 'description', label: 'Description' },
    { name: 'sort_order', label: 'Order', type: 'number' }, { name: 'is_active', label: 'Active', type: 'bool' }] },
  regions: { title: 'Regions', one: 'region', order: 'sort_order.asc,name.asc', fields: [
    { name: 'name', label: 'Name', required: true },
    { name: 'sort_order', label: 'Order', type: 'number' }, { name: 'is_active', label: 'Active', type: 'bool' }] },
};

export async function listsSection({ query }) {
  const tab = LISTS[query.tab] ? query.tab : 'categories';
  const cfg = LISTS[tab];
  const [{ data: rows }, { data: cats }] = await Promise.all([
    db.select(tab, { order: cfg.order }), db.select('categories', { select: 'id,name', order: 'sort_order.asc' })]);
  const catName = new Map(cats.map((c) => [c.id, c.name]));

  const reload = () => go('/admin/lists', { tab });

  function control(f, values, { creating }) {
    const id = 'ls-' + Math.random().toString(36).slice(2, 8);
    let input;
    if (f.type === 'bool') { input = h('input', { type: 'checkbox', id }); input.checked = values[f.name] !== false; }
    else if (f.type === 'category') {
      input = h('select', { id }, [h('option', { value: '' }, '(choose)'), ...cats.map((c) => h('option', { value: c.id }, c.name))]);
      input.value = values[f.name] || '';
    } else { input = h('input', { id, type: f.type === 'number' ? 'number' : 'text', autocomplete: 'off', value: values[f.name] ?? '' }); }
    if (f.createOnly && !creating) input.disabled = true;
    const read = () => (f.type === 'bool' ? input.checked : f.type === 'number' ? (input.value === '' ? 0 : parseInt(input.value, 10)) : input.value.trim());
    const node = h('div', { class: 'field' }, h('label', { for: id }, f.label + (f.required && creating ? ' *' : '')), input, f.hint && creating ? h('div', { class: 'hint' }, f.hint) : null);
    return { node, read, input };
  }

  function validate(values) {
    for (const f of cfg.fields) {
      const v = values[f.name];
      if (f.required && (v === '' || v == null)) return f.label + ' is required.';
      if (f.pattern && v && !f.pattern.test(v)) return f.label + ' has an invalid format. ' + (f.hint || '');
      if (f.type === 'number' && Number.isNaN(v)) return f.label + ' must be a whole number.';
    }
    return null;
  }

  function editor(row) {
    const creating = !row;
    const ctrls = cfg.fields.map((f) => [f, control(f, row || { is_active: true, sort_order: (rows.length + 1) * 10 }, { creating })]);
    const values = () => Object.fromEntries(ctrls.map(([f, c]) => [f.name, c.read()]));
    const save = h('button', { class: 'btn primary small', type: 'button', onclick: async (ev) => {
      const v = values(); const problem = validate(v);
      if (problem) return toast(problem, 'error');
      const out = await guarded(ev.currentTarget, async () => {
        if (creating) await db.insert(tab, [v]);
        else { const patch = { ...v }; for (const f of cfg.fields) if (f.createOnly) delete patch[f.name]; await db.update(tab, { id: eq(row.id) }, patch); }
        return true;
      }, creating ? 'Added.' : 'Saved.');
      if (out) reload();
    } }, creating ? 'Add ' + cfg.one : 'Save');
    const del = creating ? null : h('button', { class: 'btn danger small', type: 'button', onclick: async (ev) => {
      if (!window.confirm('Delete this ' + cfg.one + '? If words still use it the database will refuse; deactivate it instead.')) return;
      const out = await guarded(ev.currentTarget, async () => { await db.remove(tab, { id: eq(row.id) }); return true; }, 'Deleted.');
      if (out) reload();
    } }, 'Delete');
    return h('div', { class: creating ? 'card stack' : 'card flat stack', 'aria-label': creating ? 'New ' + cfg.one : row.name },
      creating ? h('h3', null, 'Add a ' + cfg.one) : null,
      h('div', { class: 'wb-grid' }, ctrls.map(([, c]) => c.node)), h('div', { class: 'row' }, save, del));
  }

  return h('div', { class: 'stack-lg' },
    h('h2', null, 'Lists'),
    h('p', { class: 'muted' }, 'These lists fill the dropdowns of the Word Builder. Renaming an item changes it everywhere it is used. Items still used by words cannot be deleted; switch them to inactive instead.'),
    h('div', { class: 'chips', role: 'group', 'aria-label': 'Which list' }, Object.entries(LISTS).map(([k, c]) =>
      h('a', { class: 'chip', href: '#/admin/lists?tab=' + k, 'aria-current': k === tab ? 'page' : null }, c.title))),
    h('section', { class: 'stack', 'aria-label': cfg.title }, h('h3', null, cfg.title + ' (' + rows.length + ')'),
      rows.length ? rows.map((r) => h('div', { class: 'stack' }, tab === 'subcategories' ? h('p', { class: 'muted small' }, 'Under: ' + (catName.get(r.category_id) || '?')) : null, editor(r)))
        : h('p', { class: 'muted' }, 'None yet.')),
    editor(null));
}
