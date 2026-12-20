// Public views: Orthography, Research, Sources, About.
import { h, isUuid, paragraphs, externalLink, fmtDate, titleCase, isEmpty } from '../util.js';
import { db, eq, inList } from '../api.js';
import {
  resolutionBadge, empty, infoChip, TOPIC_LABEL, SOURCE_TYPE_LABEL, RELIABILITY_LABEL, Citations, researchBadge,
} from '../ui.js';

// ---------------------------------------------------------- orthography ----

export const RULE_CATEGORIES = {
  spelling: 'Spelling rules', gemination: 'Double consonants (shadda)', punctuation: 'Punctuation',
  capitalization: 'Capitalization', loanwords: 'Foreign loanwords', alternative_spellings: 'Common alternative spellings',
  pronunciation: 'Pronunciation', other: 'Other',
};
// The core alphabet is shown as ONE list in alphabet order (S, Ṣ, T, Ț adjacent), not split by kind.
const CORE_KINDS = ['vowel', 'consonant', 'custom', 'digraph'];
const LETTER_GROUPS = [['core', 'Core alphabet'], ['auxiliary', 'Auxiliary letter'], ['other', 'Other symbols']];

function examplesList(ex) {
  if (!Array.isArray(ex) || !ex.length) return null;
  return h('ul', null, ex.map((e) => h('li', null,
    typeof e === 'string' ? e : [e.form || e.text || '', e.ipa ? h('span', { class: 'ipa' }, '  /' + e.ipa + '/') : null, e.note ? h('span', { class: 'muted' }, ' · ' + e.note) : null])));
}

export async function orthographyView() {
  const [letters, rules] = await Promise.all([
    db.select('orthography_letters', { order: 'sort_order.asc,glyph.asc' }),
    db.select('orthography_rules', { order: 'sort_order.asc,title.asc' }),
  ]);
  const anyUnresolved = [...letters.data, ...rules.data].some((r) => r.resolution !== 'established');
  const nothing = !letters.data.length && !rules.data.length;

  const letterGroups = LETTER_GROUPS.map(([kind, label]) => {
    const list = letters.data.filter((l) => (kind === 'core' ? CORE_KINDS.includes(l.kind) : l.kind === kind));
    if (!list.length) return null;
    return h('section', null, h('h3', null, label),
      h('div', { class: 'grid cols-4' }, list.map((l) =>
        h('div', { class: 'card letter-tile' },
          h('div', { class: 'glyph' }, l.glyph, l.uppercase && l.uppercase !== l.glyph ? ' ' + l.uppercase : ''),
          l.name ? h('div', { class: 'muted small' }, l.name) : null,
          l.ipa_values?.length ? h('div', { class: 'ipa' }, l.ipa_values.map((v) => '/' + v + '/').join(' ')) : null,
          l.description ? h('p', { class: 'small pre' }, l.description) : null,
          examplesList(l.examples),
          resolutionBadge(l.resolution)))));
  });

  const ruleGroups = Object.entries(RULE_CATEGORIES).map(([cat, label]) => {
    const list = rules.data.filter((r) => r.category === cat);
    if (!list.length) return null;
    return h('section', null, h('h3', null, label), list.map((r) =>
      h('div', { class: 'card', style: undefined }, h('div', { class: 'row between' }, h('h3', null, r.title), resolutionBadge(r.resolution)),
        paragraphs(r.body), examplesList(r.examples))));
  });

  return {
    title: 'Orthography & writing',
    node: h('div', { class: 'stack-lg' },
      h('div', null, h('h1', null, 'Orthography & writing'),
        h('p', { class: 'muted' }, 'The Latin-based writing system of Tunsi. This is a working draft: each item shows its decision status, and only items marked Established are confirmed.')),
      anyUnresolved ? h('div', { class: 'notice' }, h('strong', null, 'Work in progress. '), 'Items marked Proposed, Provisional, Partially established or Unresolved are not final.') : null,
      nothing ? h('div', { class: 'card flat' }, empty('The orthography documentation has not been published yet.')) : null,
      letters.data.length ? h('div', { class: 'stack' }, h('h2', null, 'Alphabet and sounds'), letterGroups) : null,
      rules.data.length ? h('div', { class: 'stack' }, h('h2', null, 'Conventions'), ruleGroups) : null),
  };
}

// ------------------------------------------------------------- research ----

export async function researchView({ params }) {
  if (params?.id) return researchArticle(params.id);
  const { data } = await db.select('research_notes', {
    select: 'id,title,topic,info_type,updated_at,body', filters: { entry_id: 'is.null' }, order: 'updated_at.desc',
  });
  const topics = Object.entries(TOPIC_LABEL).map(([key, label]) => {
    const list = data.filter((n) => n.topic === key);
    if (!list.length) return null;
    return h('section', null, h('h2', null, label), h('div', { class: 'grid cols-2' }, list.map(articleCard)));
  });
  const untopic = data.filter((n) => !n.topic || !TOPIC_LABEL[n.topic]);
  return {
    title: 'Linguistic research',
    node: h('div', { class: 'stack-lg' },
      researchTabs('research'),
      h('div', null, h('h1', null, 'Linguistic research'),
        h('p', { class: 'muted' }, 'Arabic roots, Amazigh, French, Italian, Turkish and other influences, regional differences, and how words change. Hypotheses are labelled as hypotheses, and claims cite their sources.')),
      data.length ? [topics, untopic.length ? h('section', null, h('h2', null, 'Other research'), h('div', { class: 'grid cols-2' }, untopic.map(articleCard))) : null]
                  : h('div', { class: 'card flat' }, empty('No research articles have been published yet.'))),
  };
}
/** Research and Sources share one navigation item; these tabs move between them. */
function researchTabs(active) {
  const tab = (id, href, label) => h('a', { href, class: 'subtab', 'aria-current': active === id ? 'true' : null }, label);
  return h('nav', { class: 'subtabs', 'aria-label': 'Research and sources' }, tab('research', '#/research', 'Research'), tab('sources', '#/sources', 'Sources & references'));
}
function articleCard(n) {
  const preview = n.body.replace(/\s+/g, ' ').trim();
  return h('a', { class: 'card', href: '#/research/' + n.id },
    h('h3', null, n.title), h('div', { class: 'row' }, infoChip(n.info_type), h('span', { class: 'muted small' }, fmtDate(n.updated_at))),
    preview ? h('p', { class: 'muted' }, preview.length > 160 ? preview.slice(0, 157) + '…' : preview) : null);
}
async function researchArticle(id) {
  if (!isUuid(id)) return nf();
  const n = await db.one('research_notes', { filters: { id: eq(id) } });
  if (!n) return nf();
  const links = await db.select('research_note_sources', { filters: { research_note_id: eq(id) } });
  const ids = links.data.map((l) => l.source_id);
  const srcs = ids.length ? await db.select('sources', { select: 'id,title,author,publication_date,url', filters: { id: inList(ids) } }) : { data: [] };
  return {
    title: n.title,
    node: h('article', { class: 'stack' },
      h('p', { class: 'muted small' }, h('a', { href: '#/research' }, '← Research')),
      h('h1', null, n.title),
      h('div', { class: 'row' }, infoChip(n.info_type), n.topic ? h('span', { class: 'muted' }, TOPIC_LABEL[n.topic]) : null, h('span', { class: 'muted small' }, 'Updated ' + fmtDate(n.updated_at))),
      n.info_type === 'historical_hypothesis' ? h('div', { class: 'notice' }, 'This note records a hypothesis, not an established fact.') : null,
      n.info_type === 'unverified' ? h('div', { class: 'notice' }, 'This note has not been verified.') : null,
      paragraphs(n.body),
      srcs.data.length ? h('section', { class: 'block' }, h('h2', null, 'Sources'), h('ul', { class: 'list-plain' }, links.data.map((l) => {
        const s = srcs.data.find((x) => x.id === l.source_id); if (!s) return null;
        return h('li', null, h('a', { href: '#/sources/' + s.id }, s.title), s.author ? ' · ' + s.author : '',
          h('div', { class: 'muted small' }, (l.support === 'supports' ? 'Supports' : l.support === 'disputes' ? 'Disputes' : 'Partially supports') + ' this note' + (l.locator ? ' (' + l.locator + ')' : '')));
      }))) : h('p', { class: 'nosrc' }, 'No sources have been recorded for this note yet.')),
  };
}
const nf = () => ({ title: 'Not found', node: h('div', { class: 'empty' }, h('h1', null, 'Not found'), h('a', { class: 'btn', href: '#/research' }, 'Back to research')) });

// -------------------------------------------------------------- sources ----

const SOURCE_COLS = 'id,title,author,publication_date,source_type,url,description,access_date,reliability';

export async function sourcesView({ params }) {
  if (params?.id) return sourceDetail(params.id);
  const { data } = await db.select('sources', { select: SOURCE_COLS, order: 'title.asc' });
  return {
    title: 'Sources & references',
    node: h('div', { class: 'stack' },
      researchTabs('sources'),
      h('h1', null, 'Sources & references'),
      h('p', { class: 'muted' }, 'Every source used by the archive. Sources are linked to the specific statements they support, never to an entry as a whole. AI-generated text is not accepted as a source.'),
      data.length ? h('ul', { class: 'list-plain' }, data.map((s) =>
        h('li', null, h('a', { class: 'word-row', href: '#/sources/' + s.id },
          h('strong', null, s.title),
          h('span', { class: 'muted' }, [s.author, s.publication_date].filter(Boolean).join(' · ')),
          h('span', { class: 'row' }, h('span', { class: 'chip' }, SOURCE_TYPE_LABEL[s.source_type] || s.source_type),
            h('span', { class: 'chip' }, 'Reliability: ' + (RELIABILITY_LABEL[s.reliability] || s.reliability))))))) :
        h('div', { class: 'card flat' }, empty('No sources have been published yet.'))),
  };
}

async function sourceDetail(id) {
  if (!isUuid(id)) return { title: 'Not found', node: empty('Source not found.') };
  const s = await db.one('sources', { select: SOURCE_COLS, filters: { id: eq(id) } });
  if (!s) return { title: 'Not found', node: h('div', { class: 'empty' }, h('h1', null, 'Source not found'), h('a', { class: 'btn', href: '#/sources' }, 'All sources')) };
  const claims = await db.select('entry_source_claims', { filters: { source_id: eq(id) }, order: 'created_at.asc' });
  const ids = [...new Set(claims.data.map((c) => c.entry_id))];
  const entries = ids.length ? await db.select('entries', { select: 'id,headword', filters: { id: inList(ids) } }) : { data: [] };
  const cit = new Citations([], []);
  const FIELD = {
    headword: 'headword spelling', alternative_spelling: 'alternative spelling', pronunciation: 'pronunciation', definition: 'definition',
    example: 'example', translation: 'translation', part_of_speech: 'part of speech', grammar: 'grammar', origin: 'origin',
    etymology: 'etymology', regional_variation: 'regional variation', related_word: 'related word', other: 'other detail',
  };
  return {
    title: s.title,
    node: h('article', { class: 'stack' },
      h('p', { class: 'muted small' }, h('a', { href: '#/sources' }, '← Sources')),
      h('h1', null, s.title),
      h('div', { class: 'card' }, h('div', { class: 'stack' },
        row('Author / institution', s.author), row('Publication date', s.publication_date),
        row('Type', SOURCE_TYPE_LABEL[s.source_type]), row('Reliability assessment', RELIABILITY_LABEL[s.reliability]),
        row('Last accessed', s.access_date ? fmtDate(s.access_date) : null),
        s.url ? h('div', null, h('span', { class: 'muted' }, 'Link: '), externalLink(s.url, s.url)) : null,
        s.description ? h('p', { class: 'pre' }, s.description) : null)),
      h('section', null, h('h2', null, 'What this source supports'),
        claims.data.length ? h('ul', { class: 'list-plain' }, claims.data.map((c) => {
          const e = entries.data.find((x) => x.id === c.entry_id); if (!e) return null;
          return h('li', null, h('a', { href: '#/word/' + e.id }, h('strong', null, e.headword)), ' · ',
            (c.support === 'supports' ? 'supports the ' : c.support === 'disputes' ? 'disputes the ' : 'partially supports the ') + FIELD[c.field],
            c.locator ? ' (' + c.locator + ')' : '');
        })) : h('p', { class: 'muted' }, 'No published entry cites this source yet.'))),
  };
}
const row = (label, v) => (isEmpty(v) ? null : h('div', null, h('span', { class: 'muted' }, label + ': '), v));

// ---------------------------------------------------------------- about ----

export async function aboutView() {
  return {
    title: 'About',
    node: h('div', { class: 'stack' },
      h('h1', null, 'About Tunsi Project'),
      h('p', null, 'Tunsi Project is a public reference, documentation and research archive for Tunsi (Tunisian Arabic). It is a reference, not a language course: there are no lessons, scores or flashcards.'),
      h('h2', null, 'Principles'),
      h('ul', null,
        h('li', null, 'Document before standardizing.'), h('li', null, 'Preserve linguistic diversity and respect regional variation.'),
        h('li', null, 'Never invent linguistic facts.'), h('li', null, 'Separate established information from hypotheses.'),
        h('li', null, 'Show transparent references, linked to the exact claim they support.'), h('li', null, 'Keep the archive open to everyone, with no account needed to read.')),
      h('h2', null, 'How information is labelled'),
      h('div', { class: 'card flat stack' },
        h('div', null, researchBadge('verified'), ' At least one recorded source supports the entry’s statements; individual statements still show their own sources.'),
        h('div', null, researchBadge('partially_verified'), ' Some statements are supported; others are not yet.'),
        h('div', null, researchBadge('needs_research'), ' Recorded but not yet supported by sources.'),
        h('p', { class: 'muted small' }, 'Individual statements are also marked as documented facts, regional observations, alternative spellings, historical hypotheses, or unverified.')),
      h('h2', null, 'About sources and AI'),
      h('p', null, 'AI-generated text is never used as a source, and nothing is marked verified automatically. Etymologies are recorded only when the administrator enters them with their evidence.'),
      h('h2', null, 'Orthography'),
      h('p', null, 'The project writes Tunsi in its own Latin-based orthography. Items still under discussion are labelled Proposed, Provisional or Unresolved in the ', h('a', { href: '#/orthography' }, 'orthography guide'), '.'),
      h('h2', null, 'Using the site offline'),
      h('p', null, 'The app shell loads offline once installed. Dictionary content needs an internet connection, because the archive lives in a cloud database that this site never copies as authoritative data.')),
  };
}
