import { renderNav } from './nav.js';
import { CONFIG, isConfigured, assertSafeKey } from './config.js';
import { h } from './util.js';
import { route, start, errorPanel } from './router.js';
import { homeView } from './views/home.js';
import { dictionaryView, entryView } from './views/dictionary.js';
import { orthographyView, researchView, sourcesView, aboutView } from './views/sections.js';

// ---------- theme toggle ----------
const root = document.documentElement;
document.getElementById('theme-toggle').addEventListener('click', () => {
  const isDark = root.getAttribute('data-theme') === 'dark' ||
    (!root.hasAttribute('data-theme') && matchMedia('(prefers-color-scheme: dark)').matches);
  const next = isDark ? 'light' : 'dark';
  root.setAttribute('data-theme', next);
  try { localStorage.setItem('tunsi.theme', next); } catch (e) { /* ignore */ }
});

// ---------- offline banner ----------
const banner = document.getElementById('banner');
function updateOnline() {
  if (navigator.onLine) { banner.hidden = true; return; }
  banner.textContent = 'You are offline. The app is available, but the archive needs an internet connection. Nothing you change offline is saved.';
  banner.hidden = false;
}
addEventListener('online', updateOnline); addEventListener('offline', updateOnline); updateOnline();

// ---------- setup screen when Supabase is not configured ----------
function setupNotice() {
  return { title: 'Setup needed', node: h('div', { class: 'stack' },
    h('h1', null, 'Almost there'),
    h('div', { class: 'notice info' }, 'This site is not connected to a database yet. Open ', h('code', null, 'web/js/config.js'),
      ' and paste your Supabase project URL and publishable key, then reload. Step-by-step instructions are in ', h('code', null, 'docs/DEPLOYMENT.md'), '.')) };
}
const needsDb = (fn) => (ctx) => (isConfigured() ? fn(ctx) : setupNotice());

renderNav();

let fatal = null;
try { assertSafeKey(); } catch (e) { fatal = e; }

if (fatal) {
  document.getElementById('app').replaceChildren(errorPanel(fatal));
} else {
  route('/', needsDb(homeView), { nav: 'home' });
  route('/dictionary', needsDb(dictionaryView), { nav: 'dictionary' });
  route('/word/:id', needsDb(entryView), { nav: 'dictionary' });
  route('/orthography', needsDb(orthographyView), { nav: 'orthography' });
  route('/research', needsDb(researchView), { nav: 'research' });
  route('/research/:id', needsDb(researchView), { nav: 'research' });
  route('/sources', needsDb(sourcesView), { nav: 'research' });
  route('/sources/:id', needsDb(sourcesView), { nav: 'research' });
  route('/about', aboutView, { nav: 'about' });

  // Admin area is loaded lazily so public visitors never download it.
  const admin = () => import('./admin/index.js');
  route('/admin', async (c) => (await admin()).adminRoute(c), { nav: '' });
  route('/admin/:section', async (c) => (await admin()).adminRoute(c), { nav: '' });
  route('/admin/:section/:id', async (c) => (await admin()).adminRoute(c), { nav: '' });

  start(document.getElementById('app'));
}

// ---------- service worker ----------
if ('serviceWorker' in navigator && location.protocol !== 'file:') {
  addEventListener('load', () => { navigator.serviceWorker.register('sw.js').catch(() => { /* PWA features are optional */ }); });
}
