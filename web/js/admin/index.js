// Administrator area. This file only decides what to SHOW. Real authorization
// is enforced by Postgres RLS: a non-admin who reaches these screens by any
// means still cannot read drafts or write anything.
import { h, toast, fmtDateTime } from '../util.js';
import { db } from '../api.js';
import { isSignedIn, getSession, signInWithPasskey, signInWithPassword, signOut, onAuthChange } from '../auth.js';
import { errorPanel } from '../router.js';
import { friendlyError, guarded } from './forms.js';

const SECTIONS = [
  ['', 'Overview'], ['words', 'Words'], ['entries', 'Entries (classic)'], ['lists', 'Lists'], ['sources', 'Sources'], ['orthography', 'Orthography'],
  ['research', 'Research'], ['history', 'History'], ['backup', 'Backup'], ['account', 'Account'],
];

let adminOk = null; // null = unknown, true/false after the database answers
onAuthChange(() => { adminOk = null; });

export async function adminRoute(ctx) {
  const { params, rerender } = ctx;
  if (!isSignedIn()) return { title: 'Administrator', node: loginView(rerender) };

  let overview;
  try {
    overview = await db.rpc('admin_overview');
    adminOk = true;
  } catch (err) {
    if (err.denied) { adminOk = false; return { title: 'Administrator', node: notAdminView(rerender) }; }
    if (err.status === 401) { await signOut(); return { title: 'Administrator', node: loginView(rerender, 'Your session expired. Please sign in again.') }; }
    throw err;
  }

  const section = params.section || '';
  let body;
  switch (section) {
    case '': body = overviewView(overview); break;
    case 'words': body = await (await import('./wordbuilder.js')).wordsSection(ctx); break;
    case 'lists': body = await (await import('./lists.js')).listsSection(ctx); break;
    case 'entries': body = await (await import('./entries.js')).entriesSection(ctx); break;
    case 'sources': body = await (await import('./sources.js')).sourcesSection(ctx); break;
    case 'orthography': body = await (await import('./orthography.js')).orthographySection(ctx); break;
    case 'research': body = await (await import('./research.js')).researchSection(ctx); break;
    case 'history': body = await (await import('./history.js')).historySection(ctx); break;
    case 'backup': body = await (await import('./backup.js')).backupSection(ctx); break;
    case 'account': body = await (await import('./account.js')).accountSection(ctx); break;
    default: body = h('div', { class: 'empty' }, 'Unknown section.');
  }

  return {
    title: 'Administrator',
    node: h('div', { class: 'stack' },
      h('div', { class: 'row between' }, h('h1', null, 'Administrator'),
        h('span', { class: 'muted small' }, getSession()?.user?.email || '')),
      h('nav', { class: 'admin-nav', 'aria-label': 'Administrator sections' }, SECTIONS.map(([key, label]) =>
        h('a', { href: '#/admin' + (key ? '/' + key : ''), 'aria-current': section === key ? 'page' : null }, label))),
      body),
  };
}

// ----------------------------------------------------------------- login ---

function loginView(rerender, message) {
  const status = h('div', { class: 'notice error', role: 'alert', hidden: !message }, message || '');
  const showError = (e) => { status.hidden = false; status.textContent = friendlyError(e); };

  const passkeyBtn = h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => {
    status.hidden = true;
    await guarded(ev.currentTarget, async () => { try { await signInWithPasskey(false); rerender(); } catch (e) { showError(e); } });
  } }, 'Sign in with Passkey');

  const email = h('input', { type: 'email', autocomplete: 'username', required: true });
  const password = h('input', { type: 'password', autocomplete: 'current-password', required: true });
  const form = h('form', { onsubmit: async (e) => {
    e.preventDefault(); status.hidden = true;
    await guarded(e.submitter, async () => {
      try { await signInWithPassword(email.value.trim(), password.value, false); password.value = ''; rerender(); } catch (err) { showError(err); }
    });
  } },
    h('div', { class: 'field' }, h('label', null, 'Email'), email),
    h('div', { class: 'field' }, h('label', null, 'Password'), password),
    h('button', { class: 'btn', type: 'submit' }, 'Sign in with recovery login'));

  return h('div', { class: 'card stack', style: undefined },
    h('p', { class: 'kicker' }, 'Tunsi Project'),
    h('h1', null, 'Private admin access'),
    h('p', { class: 'muted' }, 'Authenticate to manage your archive.'),
    status,
    passkeyBtn,
    h('p', { class: 'muted small' }, 'Passkeys use your device’s own unlock (for example Face ID). Passkey support in Supabase is experimental and is not confirmed on this site until it has been tested on your iPhone.'),
    h('details', null, h('summary', null, 'Recovery login (email and password)'), h('div', { class: 'stack' }, h('p', { class: 'muted small' }, 'For the single administrator account only. There is no public registration.'), form)));
}

function notAdminView(rerender) {
  return h('div', { class: 'card stack' },
    h('h1', null, 'Not the administrator'),
    h('p', null, 'You are signed in, but this account is not the archive’s administrator, so the database refuses administrator actions. Public pages still work normally.'),
    h('button', { class: 'btn', type: 'button', onclick: async () => { await signOut(); rerender(); } }, 'Sign out'));
}

// -------------------------------------------------------------- overview ---

function overviewView(o) {
  const by = (obj, k) => obj?.[k] ?? 0;
  const stat = (label, value, href) => h(href ? 'a' : 'div', { class: 'card', href }, h('div', { class: 'stat' }, String(value)), h('div', { class: 'muted' }, label));
  return h('div', { class: 'stack-lg' },
    h('div', { class: 'row' },
      h('a', { class: 'btn primary', href: '#/admin/words/new' }, '+ New word'),
      h('a', { class: 'btn', href: '#/admin/entries/new' }, '+ Add entry'),
      h('a', { class: 'btn', href: '#/admin/sources/new' }, '+ Add source'),
      h('a', { class: 'btn', href: '#/admin/backup' }, 'Back up now')),
    h('div', { class: 'grid cols-4' },
      stat('Published entries', by(o.entries_by_status, 'published'), '#/admin/entries'),
      stat('Draft entries', by(o.entries_by_status, 'draft'), '#/admin/entries'),
      stat('Unpublished', by(o.entries_by_status, 'unpublished'), '#/admin/entries'),
      stat('Sources', o.sources + ' (' + o.sources_published + ' public)', '#/admin/sources')),
    h('div', { class: 'grid cols-4' },
      stat('Verified', by(o.entries_by_research_status, 'verified')),
      stat('Partially verified', by(o.entries_by_research_status, 'partially_verified')),
      stat('Needs research', by(o.entries_by_research_status, 'needs_research')),
      stat('Revisions logged', o.revisions, '#/admin/history')),
    h('div', { class: 'card flat stack' },
      h('h2', null, 'Orthography'),
      h('p', { class: 'muted' }, o.orthography_letters + ' letters and ' + o.orthography_rules + ' rules recorded. ' + o.orthography_unresolved + ' not yet established.'),
      o.orthography_letters + o.orthography_rules === 0
        ? h('div', { class: 'notice info' }, 'Nothing has been entered yet.') : null,
      h('a', { class: 'btn small', href: '#/admin/orthography' }, 'Manage orthography')),
    h('p', { class: 'muted small' }, o.last_revision_at ? 'Last change recorded ' + fmtDateTime(o.last_revision_at) + '. ' : 'No changes recorded yet. ',
      'Export a JSON backup regularly: free Supabase projects can be paused after a week of low activity.'));
}
