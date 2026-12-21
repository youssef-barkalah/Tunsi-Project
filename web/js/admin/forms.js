// Small form toolkit for the admin area. Values are read from controls and
// sent as JSON to PostgREST (parameterised), never concatenated into HTML or SQL.
import { h, titleCase, toast } from '../util.js';
import { db } from '../api.js';
import { nfc, changesUnderNfc, checkSpelling, allowedFromLetters } from '../orthography.js';

let allowedPromise = null;
/** Letters the administrator has entered (any status). Cached for the session; null if unavailable. */
export function loadAllowedChars() {
  if (!allowedPromise) {
    allowedPromise = db.select('orthography_letters', { select: 'glyph,uppercase', limit: 500 })
      .then(({ data }) => allowedFromLetters(data))
      .catch(() => { allowedPromise = null; return null; });
  }
  return allowedPromise;
}
export const resetAllowedChars = () => { allowedPromise = null; };

/**
 * fields: [{name,label,type:'text'|'textarea'|'select'|'number'|'checkbox'|'date'|'url'|'list'|'lines',
 *           options:[[value,label]], required, hint, placeholder, rows, spelling:true}]
 * spelling:true = warn (never change) when a character is outside the alphabet entered in Orthography
 * 'list'  = comma separated text <-> text[]      'lines' = "a | b | c" per line <-> array of objects (examples)
 */
export function buildForm(fields, values = {}) {
  const controls = {};
  const rows = fields.map((f) => {
    let input;
    const v = values[f.name];
    const common = { id: 'f-' + f.name, name: f.name, required: f.required || false, placeholder: f.placeholder || undefined };
    if (f.type === 'textarea' || f.type === 'lines') {
      input = h('textarea', { ...common, rows: f.rows || (f.type === 'lines' ? 4 : 3) });
      input.value = f.type === 'lines' ? linesToText(v) : (v ?? '');
    } else if (f.type === 'select') {
      input = h('select', common, (f.options || []).map(([val, label]) => h('option', { value: val }, label)));
      input.value = v ?? f.default ?? (f.options?.[0]?.[0] ?? '');
    } else if (f.type === 'checkbox') {
      input = h('input', { ...common, type: 'checkbox' }); input.checked = !!v;
    } else {
      input = h('input', { ...common, type: f.type === 'list' ? 'text' : (f.type || 'text'), autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', min: f.min, step: f.step });
      input.value = f.type === 'list' ? (Array.isArray(v) ? v.join(', ') : '') : (v ?? f.default ?? '');
    }
    controls[f.name] = input;
    const label = h('label', { for: 'f-' + f.name }, f.label + (f.required ? ' *' : ''));
    let warn = null;
    if (f.spelling) {
      warn = h('div', { class: 'hint spelling-warning', role: 'status', 'aria-live': 'polite' });
      const run = async () => {
        const allowed = await loadAllowedChars();
        const found = checkSpelling(input.value, allowed);
        const notes = found.map((w) => w.message);
        if (changesUnderNfc(input.value)) notes.push('Note: a letter typed as a base letter plus a separate mark will be saved as the single standard character. The letter itself is not changed.');
        warn.textContent = notes.join(' ');
        warn.hidden = !notes.length;
      };
      warn.hidden = true;
      input.addEventListener('input', run);
      run();
    }
    return h('div', { class: 'field' }, f.type === 'checkbox' ? h('label', { class: 'row' }, input, f.label) : [label, input],
      f.hint ? h('div', { class: 'hint' }, f.hint) : null, warn);
  });

  const read = () => {
    const out = {};
    for (const f of fields) {
      const el = controls[f.name]; let val;
      if (f.type === 'checkbox') val = el.checked;
      else if (f.type === 'number') val = el.value === '' ? null : Number(el.value);
      else if (f.type === 'list') val = el.value.split(',').map((s) => s.trim()).filter(Boolean);
      else if (f.type === 'lines') val = textToLines(el.value);
      else { val = f.spelling ? nfc(el.value.trim()) : el.value.trim(); if (val === '' && !f.keepEmpty) val = f.nullable === false ? '' : null; }
      out[f.name] = val;
    }
    return out;
  };
  return { rows, read, controls };
}

export function linesToText(arr) {
  if (!Array.isArray(arr)) return '';
  return arr.map((e) => (typeof e === 'string' ? e : [e.form || e.text || '', e.ipa || '', e.note || ''].join(' | ').replace(/( \| )+$/, ''))).join('\n');
}
export function textToLines(text) {
  return String(text || '').split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
    const [form, ipa, note] = l.split('|').map((s) => s.trim());
    const o = { form }; if (ipa) o.ipa = ipa; if (note) o.note = note; return o;
  });
}

export const opts = (obj) => Object.entries(obj).map(([k, v]) => [k, v]);
export const optsFrom = (arr) => arr.map((k) => [k, titleCase(k)]);
export const NULL_OPT = ['', '(none)'];

/** Run an async save with button state + readable errors. */
export async function guarded(button, fn, okMessage) {
  const label = button?.textContent;
  if (button) { button.disabled = true; button.textContent = 'Saving…'; }
  try { const r = await fn(); if (okMessage) toast(okMessage, 'ok'); return r; }
  catch (err) { toast(friendlyError(err), 'error', 8000); return undefined; }
  finally { if (button) { button.disabled = false; button.textContent = label; } }
}

export function friendlyError(err) {
  if (err?.offline) return err.message;
  if (/draft revision/.test(err?.message || '')) return err.message;
  if (err?.denied) return 'Not allowed. Sign in as the administrator.';
  const c = err?.code;
  if (c === '23505') return 'That value already exists (duplicate).';
  if (c === '23503') return 'A linked record is missing or still in use. ' + (err.details || '');
  if (c === '23514') return err.message.includes('verified') ? err.message : 'A value did not pass validation: ' + (err.details || err.message);
  if (c === '22P02') return 'One of the values has an invalid format.';
  return err?.message || String(err);
}

export function confirmTyped(message, word) {
  const typed = window.prompt(message + '\n\nType “' + word + '” to confirm.');
  return typed != null && typed.trim() === word;
}
