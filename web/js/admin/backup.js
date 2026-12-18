// Backup & restore. Export/import run inside the database (admin_export_archive /
// admin_import_archive): one transaction, validated, and never overwriting unless
// you explicitly choose "overwrite". Backups are downloaded to YOUR device only.
import { h, clear, toast, download, fmtDateTime } from '../util.js';
import { db } from '../api.js';
import { guarded, friendlyError } from './forms.js';

const MAX_BYTES = 40 * 1024 * 1024;
const LAST = 'tunsi.lastBackup';
const lastBackup = () => { try { return localStorage.getItem(LAST); } catch (e) { return null; } };

export async function backupSection() {
  const last = lastBackup();
  const exportBtn = h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => {
    await guarded(ev.currentTarget, async () => {
      const archive = await db.rpc('admin_export_archive');
      const total = Object.entries(archive.counts).filter(([k]) => k !== 'revision_history').reduce((n, [, c]) => n + c, 0);
      const name = 'tunsi-backup-' + new Date().toISOString().slice(0, 10) + '.json';
      download(name, JSON.stringify(archive, null, 2));
      try { localStorage.setItem(LAST, new Date().toISOString()); } catch (e) { /* ignore */ }
      result.replaceChildren(h('div', { class: 'notice info' }, 'Downloaded ' + name + ': ' + total + ' records across ' + Object.keys(archive.counts).length + ' tables, including drafts, private notes and ' + archive.counts.revision_history + ' history entries. Keep it somewhere private.'));
    });
  } }, 'Download full backup (JSON)');
  const result = h('div');

  // ---- import
  const file = h('input', { type: 'file', accept: 'application/json,.json' });
  const mode = h('select', null,
    h('option', { value: 'insert_only' }, 'Add missing records only (safe, never overwrites)'),
    h('option', { value: 'overwrite' }, 'Overwrite records that already exist (dangerous)'));
  const report = h('div', { class: 'stack' });
  let payload = null;

  const check = h('button', { class: 'btn', type: 'button', onclick: async (ev) => {
    clear(report); payload = null;
    const f = file.files[0];
    if (!f) { toast('Choose a backup file first.', 'error'); return; }
    if (f.size > MAX_BYTES) { toast('File is too large (limit 40 MB).', 'error'); return; }
    let parsed;
    try { parsed = JSON.parse(await f.text()); } catch (e) { report.appendChild(h('div', { class: 'notice error' }, 'This file is not valid JSON, so nothing was changed.')); return; }
    await guarded(ev.currentTarget, async () => {
      let res;
      try { res = await db.rpc('admin_import_archive', { p_payload: parsed, p_mode: mode.value, p_dry_run: true }); }
      catch (err) { report.appendChild(h('div', { class: 'notice error' }, 'Rejected: ' + friendlyError(err) + ' Nothing was changed.')); return; }
      if (!res.ok) { report.appendChild(h('div', { class: 'notice error' }, 'Rejected: ' + res.error + ' Nothing was changed.')); return; }
      payload = parsed; renderReport(res);
    });
  } }, 'Check file (changes nothing)');

  function renderReport(res) {
    const rows = Object.entries(res.tables).filter(([, v]) => v.in_file > 0);
    const wouldChange = rows.reduce((n, [, v]) => n + v.inserted + v.updated, 0);
    const confirm = h('input', { type: 'checkbox' });
    const typed = h('input', { placeholder: 'Type OVERWRITE', hidden: mode.value !== 'overwrite' });
    const go = h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => {
      if (!confirm.checked) { toast('Tick the confirmation box first.', 'error'); return; }
      if (mode.value === 'overwrite' && typed.value.trim() !== 'OVERWRITE') { toast('Type OVERWRITE to confirm.', 'error'); return; }
      await guarded(ev.currentTarget, async () => {
        const done = await db.rpc('admin_import_archive', { p_payload: payload, p_mode: mode.value, p_dry_run: false });
        clear(report).appendChild(h('div', { class: 'notice info' }, 'Restore complete.'));
        renderTable(done);
      });
    } }, 'Restore now');
    clear(report);
    report.append(h('div', { class: 'notice info' }, 'File is valid. A dry run applied it and rolled it back: ' + wouldChange + ' records would be ' + (mode.value === 'overwrite' ? 'added or overwritten.' : 'added.')));
    renderTable(res);
    report.append(wouldChange === 0 ? h('p', { class: 'muted' }, 'Everything in this file already exists. Nothing to restore.') :
      h('div', { class: 'stack' }, h('label', { class: 'row' }, confirm, 'I understand this changes the live archive.'), typed, go));
  }
  function renderTable(res) {
    report.append(h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Table', 'In file', 'Already there', 'Added', 'Overwritten', 'Skipped'].map((t) => h('th', null, t)))),
      h('tbody', null, Object.entries(res.tables).filter(([, v]) => v.in_file > 0).map(([t, v]) =>
        h('tr', null, h('td', null, t), [v.in_file, v.already_present, v.inserted, v.updated, v.skipped].map((n) => h('td', null, String(n)))))))));
  }

  return h('div', { class: 'stack-lg' },
    h('h2', null, 'Backup & restore'),
    h('div', { class: 'notice' + (last ? '' : ' error') }, last ? 'Last backup from this browser: ' + fmtDateTime(last) + '.' : 'No backup has been downloaded from this browser yet.',
      ' Free Supabase projects are paused after about a week of low activity, and the free plan does not include downloadable automatic backups. Export regularly.'),
    h('section', { class: 'card stack' }, h('h3', null, '1. Export'),
      h('p', { class: 'muted' }, 'Downloads everything: entries, spellings, definitions, examples, translations, pronunciations, origins, regional forms, relations, sources, source claims, orthography, research, private notes and revision history, with their IDs and relationships.'),
      h('div', { class: 'notice' }, 'The file contains drafts and private notes. Store it on your own device or private cloud storage. Never commit it to GitHub.'),
      exportBtn, result),
    h('section', { class: 'card stack' }, h('h3', null, '2. Restore from a backup'),
      h('ol', { class: 'muted' }, h('li', null, 'Choose a file and press “Check file”. Nothing is changed.'), h('li', null, 'Read the report. Invalid files are rejected as a whole.'), h('li', null, 'Confirm to restore. The restore is all-or-nothing.')),
      h('div', { class: 'field' }, h('label', null, 'Backup file'), file),
      h('div', { class: 'field' }, h('label', null, 'Mode'), mode), check, report));
}
