// Small DOM and formatting helpers.
//
// SECURITY RULE: this app never assigns database or user-supplied text with
// innerHTML. `h()` creates elements and only ever sets text via text nodes, so
// stored content cannot inject markup or script (XSS).

export const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isUuid = (v) => typeof v === 'string' && UUID_RE.test(v);

/** Create an element. attrs: class, on<event> handlers, data-*, booleans; children: strings, nodes, arrays. */
export function h(tag, attrs, ...kids) {
  const el = document.createElement(tag);
  if (attrs) {
    for (const [k, v] of Object.entries(attrs)) {
      if (v === false || v == null) continue;
      if (k === 'class') el.className = v;
      else if (k.startsWith('on') && typeof v === 'function') el.addEventListener(k.slice(2).toLowerCase(), v);
      else if (k === 'href') el.setAttribute('href', safeHref(v));
      else if (k === 'src') el.setAttribute('src', safeHref(v));
      else if (v === true) el.setAttribute(k, '');
      else el.setAttribute(k, String(v));
    }
  }
  append(el, kids);
  return el;
}

export function append(el, kids) {
  for (const kid of kids.flat(Infinity)) {
    if (kid == null || kid === false) continue;
    el.appendChild(kid instanceof Node ? kid : document.createTextNode(String(kid)));
  }
  return el;
}

export function clear(el) { while (el.firstChild) el.removeChild(el.firstChild); return el; }

/** Allow only http(s) URLs, in-app hash links and relative paths. Everything else becomes "#". */
export function safeHref(url) {
  const s = String(url ?? '').trim();
  if (s.startsWith('#') || s.startsWith('./') || s.startsWith('assets/')) return s;
  try {
    const u = new URL(s, location.href);
    if (u.protocol === 'https:' || u.protocol === 'http:') return u.href;
  } catch (e) { /* fall through */ }
  return '#';
}

export function externalLink(url, label) {
  return h('a', { href: url, target: '_blank', rel: 'noopener noreferrer nofollow' }, label ?? url);
}

/** Multi-paragraph plain text (blank line = new paragraph). Never interprets markup. */
export function paragraphs(text) {
  return String(text ?? '').split(/\n{2,}/).map((p) => p.trim()).filter(Boolean)
    .map((p) => h('p', { class: 'pre' }, p));
}

export function fmtDate(iso) {
  if (!iso) return '';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
}
export function fmtDateTime(iso) {
  if (!iso) return '';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? '' : d.toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });
}

export function debounce(fn, ms = 250) {
  let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); };
}

export const isEmpty = (v) => v == null || (typeof v === 'string' && v.trim() === '') ||
  (Array.isArray(v) && v.length === 0) || (typeof v === 'object' && !Array.isArray(v) && Object.keys(v).length === 0);

export function titleCase(s) { return String(s).replace(/_/g, ' ').replace(/^\w/, (c) => c.toUpperCase()); }

export function toast(message, kind = 'ok', ms = 4000) {
  const box = document.getElementById('toasts'); if (!box) return;
  const t = h('div', { class: 'toast ' + kind, role: 'status' }, message);
  box.appendChild(t); setTimeout(() => t.remove(), ms);
}

export function download(filename, text, type = 'application/json') {
  const url = URL.createObjectURL(new Blob([text], { type }));
  // Set href directly: h() deliberately rewrites non-http(s) links (including blob:) to "#".
  const a = document.createElement('a');
  a.setAttribute('href', url); a.setAttribute('download', filename);
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}
