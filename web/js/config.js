// Public runtime configuration.
//
// These two values are PUBLIC by design (they ship to every browser). Security
// comes from Row Level Security in the database, not from hiding them.
//
//   SUPABASE_URL              e.g. https://abcdefghijkl.supabase.co
//   SUPABASE_PUBLISHABLE_KEY  the "publishable" (or legacy "anon") key
//
// NEVER put a secret key, service_role key or database password here.
// See docs/DEPLOYMENT.md, step "Connect the website to Supabase".

export const CONFIG = {
  SUPABASE_URL: 'https://qecyohcdttgityfujrts.supabase.co',
  SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_zHCTS-h8ySVVZgn6vXVMUA_SFqbgsq2',
};

export function isConfigured() {
  return /^https:\/\/[a-z0-9-]+\.supabase\.co$/i.test(CONFIG.SUPABASE_URL) ||
         /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(CONFIG.SUPABASE_URL);
}

// Refuse to run with a privileged key: a service-role key in the browser would
// give every visitor full database access.
export function assertSafeKey() {
  const k = CONFIG.SUPABASE_PUBLISHABLE_KEY || '';
  if (/^sb_secret_/i.test(k)) throw new Error('A Supabase SECRET key was found in config.js. Remove it immediately and rotate it.');
  const parts = k.split('.');
  if (parts.length === 3) {
    try {
      const payload = JSON.parse(atob(parts[1].replace(/-/g, '+').replace(/_/g, '/')));
      if (payload.role && payload.role !== 'anon') {
        throw new Error('config.js holds a "' + payload.role + '" key. Only the public anon/publishable key may be used here.');
      }
    } catch (e) {
      if (String(e.message).includes('config.js holds')) throw e;
    }
  }
}
