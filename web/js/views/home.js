import { h } from '../util.js';
import { db, eq } from '../api.js';
import { go } from '../router.js';
import { researchBadge, empty } from '../ui.js';

export function searchForm(value = '') {
  const input = h('input', { type: 'search', name: 'q', value, placeholder: 'Search a word…', 'aria-label': 'Search the dictionary', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', enterkeyhint: 'search' });
  const form = h('form', { class: 'searchbar', role: 'search', onsubmit: (e) => { e.preventDefault(); go('/dictionary', { q: input.value.trim() }); } },
    input, h('button', { class: 'btn primary', type: 'submit' }, 'Search'));
  return form;
}

const SECTIONS = [
  ['#/dictionary', 'Dictionary', 'Searchable entries with pronunciation, usage, regional forms and origins.'],
  ['#/orthography', 'Alphabet & orthography', 'The Latin-based writing system of Tunsi and its spelling conventions, with the status of every decision.'],
  ['#/research', 'Linguistic research', 'Roots, loanwords, regional differences and how words change.'],
  ['#/sources', 'Sources & references', 'Every claim traces to the specific source that supports it.'],
];

export async function homeView() {
  const recent = await db.select('entries', {
    select: 'id,headword,part_of_speech,research_status,published_at',
    order: 'published_at.desc', limit: 6,
  });
  // Featured words: chosen one by one in the Studio. (Before migration 0008 the column does not exist: show none.)
  const featured = await db.select('entries', {
    select: 'id,headword,part_of_speech,research_status', filters: { is_featured: eq('true') }, order: 'sort_key.asc,headword.asc', limit: 6,
  }).catch(() => ({ data: [] }));

  return {
    title: null,
    node: h('div', { class: 'stack-lg' },
      h('section', { class: 'hero' },
        h('p', { class: 'kicker' }, 'Tunsi · reference and research archive'),
        h('h1', null, 'Document before standardizing.'),
        h('p', { class: 'lead' }, 'Tunsi Project documents, preserves and researches Tunsi (Tunisian Arabic) through its own Latin-based writing system. It records spellings, pronunciations, regional forms and origins, and shows which source supports which claim.'),
        searchForm(),
        h('hr', { class: 'ornament', 'aria-hidden': 'true' })),

      h('section', { 'aria-label': 'Sections' },
        h('div', { class: 'grid cols-2' }, SECTIONS.map(([href, title, text]) =>
          h('a', { class: 'card', href }, h('h2', null, title), h('p', { class: 'muted' }, text))))),

      featured.data.length ? h('section', { 'aria-label': 'Featured words' },
        h('div', { class: 'section-title' }, h('h2', null, 'Featured words'), h('a', { href: '#/dictionary' }, 'Browse all →')),
        h('div', { class: 'grid cols-3' }, featured.data.map((e) =>
          h('a', { class: 'card', href: '#/word/' + e.id },
            h('div', { class: 'headword' }, h('span', { class: 'word-row' }, h('strong', null, e.headword))),
            h('div', { class: 'row' }, e.part_of_speech ? h('span', { class: 'muted small' }, e.part_of_speech) : null, researchBadge(e.research_status)))))) : null,

      h('section', null,
        h('div', { class: 'section-title' }, h('h2', null, 'Recently published'), h('a', { href: '#/dictionary' }, 'Browse all →')),
        recent.data.length
          ? h('div', { class: 'grid cols-3' }, recent.data.map((e) =>
              h('a', { class: 'card', href: '#/word/' + e.id },
                h('div', { class: 'headword', style: undefined }, h('span', { class: 'word-row' }, h('strong', null, e.headword))),
                h('div', { class: 'row' }, e.part_of_speech ? h('span', { class: 'muted small' }, e.part_of_speech) : null, researchBadge(e.research_status)))))
          : h('div', { class: 'card flat' }, empty('No entries have been published yet.'))),

      h('section', { class: 'grid cols-2' },
        h('div', { class: 'card' },
          h('h2', null, 'Linguistic research'),
          h('p', { class: 'muted' }, 'Tunsi carries Arabic roots alongside Amazigh, French, Italian, Turkish and other influences. Research notes separate documented facts from hypotheses and cite their evidence.'),
          h('a', { class: 'btn', href: '#/research' }, 'Read the research')),
        h('div', { class: 'card' },
          h('h2', null, 'Orthography guide'),
          h('p', { class: 'muted' }, 'The writing system is documented as it is established. Anything still being decided is labelled unresolved rather than presented as final.'),
          h('a', { class: 'btn', href: '#/orthography' }, 'Open the guide'))),

      h('section', { class: 'card flat' },
        h('h2', null, 'How information is labelled'),
        h('p', { class: 'muted' }, 'Entries carry a research status, and individual statements are marked as documented, regional observations, alternative spellings, historical hypotheses or unverified. AI-generated text is never accepted as a source.'),
        h('div', { class: 'chips' }, researchBadge('verified'), researchBadge('partially_verified'), researchBadge('needs_research')),
        h('p', { class: 'small' }, h('a', { href: '#/about' }, 'Read the method →')))),
  };
}
