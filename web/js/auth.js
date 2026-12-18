// Administrator authentication.
//
// Two ways in, both against Supabase Auth (GoTrue):
//   1. Passkey (experimental in Supabase). Needs the optional self-hosted
//      web/vendor/supabase.js (see docs/DEPLOYMENT.md). Loaded on demand only.
//   2. Email + password recovery login for the single admin account.
//
// Being signed in grants NOTHING by itself: every table is protected by RLS and
// only the user listed in public.admin_user can write. See SECURITY_MODEL.md.

import { CONFIG } from './config.js';

const KEY = 'tunsi.session';
const PERSIST_FLAG = 'tunsi.persist';
let session = null;
let refreshing = null;
const listeners = new Set();

function read() {
  for (const s of [sessionStorage, localStorage]) {
    try { const raw = s.getItem(KEY); if (raw) return JSON.parse(raw); } catch (e) { /* ignore */ }
  }
  return null;
}
function write(s, persist) {
  try { sessionStorage.removeItem(KEY); localStorage.removeItem(KEY); } catch (e) { /* ignore */ }
  if (!s) return;
  try {
    const usePersist = persist ?? (localStorage.getItem(PERSIST_FLAG) === '1');
    localStorage.setItem(PERSIST_FLAG, usePersist ? '1' : '0');
    (usePersist ? localStorage : sessionStorage).setItem(KEY, JSON.stringify(s));
  } catch (e) { /* storage blocked: session lives in memory only */ }
}
function emit() { for (const cb of listeners) cb(session); }

session = read();

export const getSession = () => session;
export const isSignedIn = () => !!session?.access_token;
export const onAuthChange = (cb) => { listeners.add(cb); return () => listeners.delete(cb); };

function normalize(r) {
  return {
    access_token: r.access_token,
    refresh_token: r.refresh_token,
    expires_at: r.expires_at || Math.floor(Date.now() / 1000) + (r.expires_in || 3600),
    user: { id: r.user?.id, email: r.user?.email },
  };
}

async function authFetch(path, body, token) {
  const headers = { 'Content-Type': 'application/json', apikey: CONFIG.SUPABASE_PUBLISHABLE_KEY };
  if (token) headers.Authorization = 'Bearer ' + token;
  const res = await fetch(CONFIG.SUPABASE_URL + path, { method: 'POST', headers, body: body ? JSON.stringify(body) : undefined });
  let json = null; try { json = await res.json(); } catch (e) { /* empty body */ }
  return { res, json };
}

export async function signInWithPassword(email, password, persist = false) {
  const { res, json } = await authFetch('/auth/v1/token?grant_type=password', { email, password });
  if (!res.ok) throw new Error(json?.msg || json?.error_description || json?.message || 'Sign-in failed.');
  session = normalize(json); write(session, persist); emit();
  return session;
}

export function adoptSession(raw, persist = false) {
  session = normalize(raw); write(session, persist); emit(); return session;
}

async function refresh() {
  if (!session?.refresh_token) return null;
  if (!refreshing) {
    refreshing = (async () => {
      try {
        const { res, json } = await authFetch('/auth/v1/token?grant_type=refresh_token', { refresh_token: session.refresh_token });
        if (!res.ok) { session = null; write(null); emit(); return null; }
        session = normalize(json); write(session); emit(); return session;
      } catch (e) { return session; } // offline: keep the old token, try again later
      finally { refreshing = null; }
    })();
  }
  return refreshing;
}

/** Valid access token for the signed-in user, refreshing shortly before expiry. null when signed out. */
export async function getAccessToken() {
  if (!session) return null;
  if (session.expires_at - Math.floor(Date.now() / 1000) < 60) await refresh();
  return session?.access_token || null;
}

export async function signOut({ everywhere = false } = {}) {
  const token = session?.access_token;
  session = null; write(null); emit();
  if (token) {
    try { await authFetch('/auth/v1/logout?scope=' + (everywhere ? 'global' : 'local'), null, token); } catch (e) { /* offline: local sign-out already done */ }
  }
}

// ---------- Passkeys (experimental; optional vendored supabase-js) ----------

let vendorModule = null;
async function passkeyClient(withSession) {
  if (!vendorModule) {
    try { vendorModule = await import('../vendor/supabase.js'); }
    catch (e) { throw new Error('Passkey support is not installed. Add web/vendor/supabase.js (see docs/DEPLOYMENT.md, "Optional: passkeys"), or use the recovery login.'); }
  }
  const client = vendorModule.createClient(CONFIG.SUPABASE_URL, CONFIG.SUPABASE_PUBLISHABLE_KEY, {
    auth: { experimental: { passkey: true }, persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
  if (withSession) {
    const token = await getAccessToken();
    if (!token) throw new Error('Sign in first.');
    const { error } = await client.auth.setSession({ access_token: token, refresh_token: session.refresh_token });
    if (error) throw error;
  }
  return client;
}

export async function signInWithPasskey(persist = false) {
  if (!('credentials' in navigator) || !window.PublicKeyCredential) throw new Error('This browser does not support passkeys.');
  const client = await passkeyClient(false);
  const { data, error } = await client.auth.signInWithPasskey();
  if (error) throw new Error(error.message || 'Passkey sign-in failed.');
  const s = data.session;
  return adoptSession({ ...s, user: data.user || s.user }, persist);
}

export async function registerPasskey() {
  const client = await passkeyClient(true);
  const { data, error } = await client.auth.registerPasskey();
  if (error) throw new Error(error.message || 'Passkey registration failed.');
  return data;
}

export async function listPasskeys() {
  const client = await passkeyClient(true);
  const { data, error } = await client.auth.passkey.list();
  if (error) throw new Error(error.message);
  return data || [];
}

export async function deletePasskey(passkeyId) {
  const client = await passkeyClient(true);
  const { error } = await client.auth.passkey.delete({ passkeyId });
  if (error) throw new Error(error.message);
}
