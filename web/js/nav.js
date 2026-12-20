// Navigation, driven by one registry so the 9 sections in the specification can be switched on one at a time.
// A section with ready:false is NOT shown anywhere (no empty placeholder pages are ever presented as content).
// When more sections are ready than fit, the rest go under "More" (top bar > 7 items, bottom bar > 5 items).
import { h } from './util.js';

export const SECTIONS = [
  { id: 'home',          label: 'Home',                  short: 'Home',     icon: '⌂',  href: '#/',              ready: true },
  { id: 'dictionary',    label: 'Dictionary',            short: 'Words',    icon: '≡',  href: '#/dictionary',    ready: true },
  { id: 'verbs',         label: 'Verbs',                 short: 'Verbs',    icon: 'V',  href: '#/verbs',         ready: false },
  { id: 'orthography',   label: 'Alphabet & Orthography', short: 'Writing', icon: 'Aa', href: '#/orthography',   ready: true },
  { id: 'grammar',       label: 'Grammar',               short: 'Grammar',  icon: 'G',  href: '#/grammar',       ready: false },
  { id: 'conjugation',   label: 'Conjugation Rules',     short: 'Rules',    icon: 'R',  href: '#/conjugation',   ready: false },
  { id: 'documentation', label: 'Documentation',         short: 'Docs',     icon: 'D',  href: '#/documentation', ready: false },
  { id: 'research',      label: 'Research & Sources',    short: 'Research', icon: '◈',  href: '#/research',      ready: true },
  { id: 'about',         label: 'About Tunsi Project',   short: 'About',    icon: 'i',  href: '#/about',         ready: true },
];

export const TOP_MAX = 7;      // links in the top bar before "More"
export const BOTTOM_MAX = 5;   // items in the mobile bottom bar before "More"

function moreMenu(items, makeLink) {
  const details = h('details', { class: 'more' },
    h('summary', null, h('span', { 'aria-hidden': 'true' }, '⋯'), h('span', { class: 'more-label' }, 'More')),
    h('div', { class: 'more-panel' }, items.map(makeLink)));
  details.addEventListener('click', (e) => { if (e.target.closest('a')) details.open = false; });
  return details;
}

export function renderNav(sections = SECTIONS, root = document) {
  const ready = sections.filter((s) => s.ready);
  const top = root.querySelector('.top-nav');
  const bottom = root.querySelector('.bottom-nav');

  if (top) {
    const items = ready.filter((s) => s.id !== 'home');            // the brand already links home
    const mk = (s) => h('a', { href: s.href, 'data-nav': s.id }, s.label);
    const inline = items.length > TOP_MAX ? items.slice(0, TOP_MAX - 1) : items;
    const rest = items.slice(inline.length);
    top.replaceChildren(...inline.map(mk), ...(rest.length ? [moreMenu(rest, mk)] : []));
  }
  if (bottom) {
    const mk = (s) => h('a', { href: s.href, 'data-nav': s.id }, h('span', { 'aria-hidden': 'true' }, s.icon), s.short);
    const inline = ready.length > BOTTOM_MAX ? ready.slice(0, BOTTOM_MAX - 1) : ready;
    const rest = ready.slice(inline.length);
    bottom.replaceChildren(...inline.map(mk), ...(rest.length ? [moreMenu(rest, (s) => h('a', { href: s.href, 'data-nav': s.id }, s.label))] : []));
  }
}
