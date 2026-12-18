// Minimal hash router. Hash routing keeps every URL working on GitHub Pages
// (no server-side rewrites) and inside an installed PWA.

import { clear, h } from './util.js';

const routes = [];
let mountEl = null;
let navToken = 0;

export function route(pattern, handler, opts = {}) {
  const keys = [];
  const rx = new RegExp('^' + pattern.replace(/:[a-z]+/gi, (m) => { keys.push(m.slice(1)); return '([^/]+)'; }) + '/?$');
  routes.push({ rx, keys, handler, opts });
}

export function parseHash() {
  const raw = location.hash.replace(/^#/, '') || '/';
  const [path, qs = ''] = raw.split('?');
  return { path, query: Object.fromEntries(new URLSearchParams(qs)) };
}

export function go(path, query) {
  const qs = query && Object.keys(query).length ? '?' + new URLSearchParams(query) : '';
  const target = '#' + path + qs;
  if (location.hash === target) render(); else location.hash = target;
}

/** Replace the query string without adding history entries or re-rendering. */
export function setQuery(query) {
  const { path } = parseHash();
  const clean = Object.fromEntries(Object.entries(query).filter(([, v]) => v !== '' && v != null));
  const qs = Object.keys(clean).length ? '?' + new URLSearchParams(clean) : '';
  history.replaceState(null, '', '#' + path + qs);
}

function setNav(name) {
  document.querySelectorAll('[data-nav]').forEach((a) => {
    if (a.dataset.nav === name) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  });
}

export function errorPanel(err, retry) {
  const offline = err?.offline;
  return h('div', { class: 'notice error', role: 'alert' },
    h('strong', null, offline ? 'You appear to be offline. ' : 'Something went wrong. '),
    err?.message || String(err),
    retry ? h('div', { class: 'row' }, h('button', { class: 'btn small', type: 'button', onclick: retry }, 'Try again')) : null);
}

export async function render() {
  const token = ++navToken;
  const { path, query } = parseHash();
  let match = null;
  for (const r of routes) {
    const m = r.rx.exec(path);
    if (m) { match = { r, params: Object.fromEntries(r.keys.map((k, i) => [k, decodeURIComponent(m[i + 1])])) }; break; }
  }
  clear(mountEl);
  mountEl.appendChild(h('div', { class: 'stack' }, h('div', { class: 'skeleton' }), h('div', { class: 'skeleton' }), h('div', { class: 'skeleton' })));

  if (!match) { show(token, { title: 'Not found', node: h('div', { class: 'empty' }, h('h1', null, 'Page not found'), h('a', { class: 'btn', href: '#/' }, 'Go to the homepage')) }); return; }

  try {
    if (match.r.opts.guard) {
      const redirect = await match.r.opts.guard();
      if (token !== navToken) return;
      if (redirect) { go(redirect); return; }
    }
    const out = await match.r.handler({ params: match.params, query, path, rerender: render });
    if (token !== navToken) return; // a newer navigation superseded this one
    show(token, out, match.r.opts.nav);
  } catch (err) {
    if (token !== navToken) return;
    console.error(err);
    show(token, { title: 'Error', node: errorPanel(err, render) }, match.r.opts.nav);
  }
}

function show(token, out, nav) {
  const node = out instanceof Node ? out : out.node;
  const title = out instanceof Node ? null : out.title;
  clear(mountEl); mountEl.appendChild(node);
  document.title = (title ? title + ' · ' : '') + 'Tunsi Project';
  setNav(nav || '');
  window.scrollTo(0, 0);
  mountEl.focus({ preventScroll: true });
}

export function start(el) {
  mountEl = el;
  window.addEventListener('hashchange', render);
  render();
}
