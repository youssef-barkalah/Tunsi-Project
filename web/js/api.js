// Thin PostgREST client (no dependencies). Every call goes to the Supabase REST
// API; what a caller may actually read or change is decided by RLS in Postgres.

import { CONFIG } from './config.js';
import { getAccessToken } from './auth.js';

export class ApiError extends Error {
  constructor(message, { status = 0, code = '', details = '', offline = false } = {}) {
    super(message); this.name = 'ApiError';
    this.status = status; this.code = code; this.details = details; this.offline = offline;
  }
  get denied() { return this.status === 401 || this.status === 403 || this.code === '42501'; }
}

// ----- filter helpers (PostgREST operators) -----
const q = (v) => (/[,()"\\]/.test(String(v)) ? '"' + String(v).replace(/(["\\])/g, '\\$1') + '"' : String(v));
export const eq = (v) => 'eq.' + v;
export const neq = (v) => 'neq.' + v;
export const isNull = () => 'is.null';
export const inList = (arr) => 'in.(' + arr.map(q).join(',') + ')';
export const ilike = (s) => 'ilike.*' + String(s).replace(/[*%_\\]/g, '') + '*';

async function request(method, path, { query, body, prefer, signal } = {}) {
  const url = new URL(CONFIG.SUPABASE_URL + path);
  for (const [k, v] of Object.entries(query || {})) if (v != null) url.searchParams.set(k, v);

  const headers = { apikey: CONFIG.SUPABASE_PUBLISHABLE_KEY, Accept: 'application/json' };
  const token = await getAccessToken();
  if (token) headers.Authorization = 'Bearer ' + token;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (prefer) headers.Prefer = prefer;

  let res;
  try {
    res = await fetch(url, { method, headers, body: body === undefined ? undefined : JSON.stringify(body), signal });
  } catch (e) {
    if (e?.name === 'AbortError') throw e;
    throw new ApiError('Cannot reach the archive. Check your internet connection.', { offline: true });
  }
  const text = await res.text();
  let json = null; try { json = text ? JSON.parse(text) : null; } catch (e) { /* non-JSON error body */ }
  if (!res.ok) {
    throw new ApiError(json?.message || json?.error_description || res.statusText || 'Request failed',
      { status: res.status, code: json?.code || '', details: json?.details || json?.hint || '' });
  }
  return { data: json, headers: res.headers };
}

function parseCount(headers) {
  const m = /\/(\d+|\*)$/.exec(headers.get('Content-Range') || '');
  return m && m[1] !== '*' ? Number(m[1]) : null;
}

export const db = {
  async select(table, { select = '*', filters = {}, order, limit, offset, count = false, signal } = {}) {
    const { data, headers } = await request('GET', '/rest/v1/' + table, {
      query: { select, ...filters, order, limit, offset },
      prefer: count ? 'count=exact' : undefined, signal,
    });
    return { data: data || [], count: count ? parseCount(headers) : null };
  },
  async one(table, opts) { const { data } = await db.select(table, { ...opts, limit: 1 }); return data[0] || null; },
  async insert(table, rows) {
    const { data } = await request('POST', '/rest/v1/' + table, { body: rows, prefer: 'return=representation' });
    return data;
  },
  async upsert(table, rows, onConflict) {
    const { data } = await request('POST', '/rest/v1/' + table, {
      query: { on_conflict: onConflict }, body: rows, prefer: 'return=representation,resolution=merge-duplicates',
    });
    return data;
  },
  async update(table, filters, patch) {
    const { data } = await request('PATCH', '/rest/v1/' + table, { query: filters, body: patch, prefer: 'return=representation' });
    return data;
  },
  async remove(table, filters) {
    const { data } = await request('DELETE', '/rest/v1/' + table, { query: filters, prefer: 'return=representation' });
    return data;
  },
  async rpc(fn, args = {}) {
    const { data } = await request('POST', '/rest/v1/rpc/' + fn, { body: args });
    return data;
  },
};
