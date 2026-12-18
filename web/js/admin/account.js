import { h, toast, fmtDate } from '../util.js';
import { getSession, signOut, registerPasskey, listPasskeys, deletePasskey } from '../auth.js';
import { guarded, friendlyError } from './forms.js';

export async function accountSection({ rerender }) {
  const s = getSession();
  let passkeys = null; let passkeyNote = null;
  try { passkeys = await listPasskeys(); } catch (e) { passkeyNote = e.message; }

  return h('div', { class: 'stack-lg' },
    h('h2', null, 'Account & sign-in'),
    h('section', { class: 'card stack' },
      h('p', null, 'Signed in as ', h('strong', null, s?.user?.email || '(unknown)')),
      h('div', { class: 'row' },
        h('button', { class: 'btn', type: 'button', onclick: async () => { await signOut(); location.hash = '#/admin'; rerender(); } }, 'Sign out'),
        h('button', { class: 'btn', type: 'button', onclick: async () => { await signOut({ everywhere: true }); location.hash = '#/admin'; rerender(); } }, 'Sign out on all devices'))),
    h('section', { class: 'card stack' },
      h('h3', null, 'Passkeys (experimental)'),
      h('p', { class: 'muted' }, 'Supabase passkeys are in beta. Register one on your iPhone and a second on another trusted device, so losing one device does not lock you out. Do not rely on passkeys alone until you have confirmed sign-in works on your iPhone.'),
      passkeyNote ? h('div', { class: 'notice' }, passkeyNote) : null,
      passkeys ? (passkeys.length ? passkeys.map((p) => h('div', { class: 'child-row' },
        h('span', null, h('strong', null, p.friendly_name || 'Passkey'), ' · added ' + fmtDate(p.created_at) + (p.last_used_at ? ' · last used ' + fmtDate(p.last_used_at) : '')),
        h('button', { class: 'btn small danger', type: 'button', onclick: async () => {
          if (passkeys.length === 1 && !window.confirm('This is your only passkey. You will need the recovery login to sign in. Delete it?')) return;
          try { await deletePasskey(p.id); rerender(); } catch (e) { toast(friendlyError(e), 'error'); }
        } }, 'Delete'))) : h('p', { class: 'muted' }, 'No passkeys registered yet.')) : null,
      passkeys ? h('button', { class: 'btn primary', type: 'button', onclick: async (ev) => {
        await guarded(ev.currentTarget, async () => { await registerPasskey(); rerender(); }, 'Passkey registered.');
      } }, 'Register a passkey on this device') : null),
    h('section', { class: 'card flat stack' }, h('h3', null, 'Recovery'),
      h('p', { class: 'muted' }, 'The email and password login stays available as the recovery method. If you lose access entirely, you can reset the user from the Supabase dashboard (Authentication → Users). The archive data is not affected.')));
}
