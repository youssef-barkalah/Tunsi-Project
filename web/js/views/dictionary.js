import { h, clear, debounce, isUuid, isEmpty, paragraphs, externalLink, titleCase } from '../util.js';
import { db, eq, inList } from '../api.js';
import { setQuery } from '../router.js';
import {
  researchBadge, RESEARCH_LABEL, INFLUENCE_LABEL, Citations, claimBlock, infoChip, empty, updatedLine, TOPIC_LABEL,
} from '../ui.js';
import { searchForm } from './home.js';

const PAGE = 20;

// ------------------------------------------------------------------ list ----

export async function dictionaryView({ query }) {
  const state = {
    q: (query.q || '').trim(),
    status: Object.keys(RESEARCH_LABEL).includes(query.status) ? query.status : '',
    pos: query.pos || '',
    page: Math.max(1, parseInt(query.page || '1', 10) || 1),
  };

  const results = h('div', { 'aria-live': 'polite' });
  const input = h('input', { type: 'search', value: state.q, placeholder: 'Search by spelling, including alternative spellings…', 'aria-label': 'Search the dictionary', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', enterkeyhint: 'search' });
  const posSelect = h('select', { 'aria-label': 'Filter by part of speech' }, h('option', { value: '' }, 'Any part of speech'));
  const statusChips = Object.entries(RESEARCH_LABEL).map(([k, label]) =>
    h('button', { class: 'chip chip-btn', type: 'button', 'aria-pressed': String(state.status === k), onclick: () => { state.status = state.status === k ? '' : k; state.page = 1; sync(); load(); } }, label));

  const sync = () => {
    setQuery({ q: state.q, status: state.status, pos: state.pos, page: state.page > 1 ? String(state.page) : '' });
    statusChips.forEach((c, i) => c.setAttribute('aria-pressed', String(state.status === Object.keys(RESEARCH_LABEL)[i])));
  };

  input.addEventListener('input', debounce(() => { state.q = input.value.trim().normalize('NFC'); state.page = 1; sync(); load(); }, 250));
  posSelect.addEventListener('change', () => { state.pos = posSelect.value; state.page = 1; sync(); load(); });

  async function load() {
    clear(results).appendChild(h('div', { class: 'skeleton' }));
    try {
      let rows, total = null, hasMore = false;
      const offset = (state.page - 1) * PAGE;
      if (state.q) {
        const data = await db.rpc('search_entries', {
          p_query: state.q, p_research_status: state.status || null, p_part_of_speech: state.pos || null,
          p_limit: PAGE + 1, p_offset: offset,
        });
        hasMore = data.length > PAGE; rows = data.slice(0, PAGE);
      } else {
        const filters = {};
        if (state.status) filters.research_status = eq(state.status);
        if (state.pos) filters.part_of_speech = eq(state.pos);
        const r = await db.select('entries', {
          select: 'id,headword,part_of_speech,research_status', filters, order: 'headword.asc',
          limit: PAGE, offset, count: true,
        });
        rows = r.data; total = r.count; hasMore = total != null ? offset + rows.length < total : rows.length === PAGE;
      }
      const previews = await previewDefinitions(rows.map((r) => r.id));
      clear(results);
      if (!rows.length) {
        results.appendChild(empty(state.q ? 'No published entry matches “' + state.q + '”. Try a different spelling or fewer letters.' : 'No entries have been published yet.'));
        return;
      }
      results.appendChild(h('p', { class: 'muted small' },
        state.q ? 'Results for “' + state.q + '”' + (state.page > 1 ? ' · page ' + state.page : '') : (total != null ? total + ' published ' + (total === 1 ? 'entry' : 'entries') : 'Published entries')));
      results.appendChild(h('ul', { class: 'list-plain' }, rows.map((e) =>
        h('li', null, h('a', { class: 'word-row', href: '#/word/' + e.id },
          h('strong', null, e.headword),
          h('span', { class: 'row' },
            e.part_of_speech ? h('span', { class: 'muted small' }, e.part_of_speech) : null,
            researchBadge(e.research_status),
            e.matched_form && e.matched_form !== e.headword ? h('span', { class: 'chip' }, 'matches spelling: ' + e.matched_form) : null),
          previews.get(e.id) ? h('span', { class: 'muted' }, previews.get(e.id)) : null)))));
      results.appendChild(h('div', { class: 'row between' },
        state.page > 1 ? h('button', { class: 'btn small', type: 'button', onclick: () => { state.page--; sync(); load(); window.scrollTo(0, 0); } }, '← Previous') : h('span'),
        hasMore ? h('button', { class: 'btn small', type: 'button', onclick: () => { state.page++; sync(); load(); window.scrollTo(0, 0); } }, 'Next →') : h('span')));
    } catch (err) {
      clear(results).appendChild(h('div', { class: 'notice error', role: 'alert' }, err.message, ' ', h('button', { class: 'btn small', type: 'button', onclick: load }, 'Try again')));
    }
  }

  // Populate part-of-speech filter from published data (best effort).
  db.select('entries', { select: 'part_of_speech', filters: { part_of_speech: 'not.is.null' }, limit: 1000 }).then(({ data }) => {
    [...new Set(data.map((d) => d.part_of_speech))].sort().forEach((p) => posSelect.appendChild(h('option', { value: p, selected: p === state.pos }, p)));
  }).catch(() => {});

  load();
  return {
    title: 'Dictionary',
    node: h('div', { class: 'stack' },
      h('h1', null, 'Dictionary'),
      h('div', { class: 'searchbar' }, input),
      h('div', { class: 'row' }, h('div', { class: 'chips', role: 'group', 'aria-label': 'Filter by research status' }, statusChips), posSelect),
      h('p', { class: 'muted small' }, 'Matches the main spelling and recorded alternative spellings. Regional and alternative forms are kept as documented; none is treated as the only correct one.'),
      results),
  };
}

async function previewDefinitions(ids) {
  const map = new Map();
  if (!ids.length) return map;
  try {
    const { data } = await db.select('definitions', {
      select: 'entry_id,definition,language,sense_number', filters: { entry_id: inList(ids), sense_number: eq(1) }, order: 'language.asc',
    });
    for (const d of data) if (!map.has(d.entry_id)) map.set(d.entry_id, d.definition.length > 140 ? d.definition.slice(0, 137) + '…' : d.definition);
  } catch (e) { /* previews are optional */ }
  return map;
}

// ----------------------------------------------------------------- entry ----

const INVERSE = { related: 'Related', synonym: 'Synonym', antonym: 'Antonym', variant_of: 'Has variant', derived_from: 'Source of' };
const FORWARD = { related: 'Related', synonym: 'Synonym', antonym: 'Antonym', variant_of: 'Variant of', derived_from: 'Derived from' };

export async function entryView({ params }) {
  const id = params.id;
  if (!isUuid(id)) return notFound();
  const entry = await db.one('entries', { filters: { id: eq(id) } });
  if (!entry) return notFound();

  const byEntry = { entry_id: eq(id) };
  const [alts, defs, exs, trs, prons, origins, regs, relOut, relIn, claims, notes] = await Promise.all([
    db.select('alternative_spellings', { filters: byEntry, order: 'spelling.asc' }),
    db.select('definitions', { filters: byEntry, order: 'sense_number.asc' }),
    db.select('examples', { filters: byEntry, order: 'sort_order.asc' }),
    db.select('translations', { filters: byEntry }),
    db.select('pronunciations', { filters: byEntry }),
    db.select('linguistic_origins', { filters: byEntry }),
    db.select('regional_variations', { filters: byEntry, order: 'region.asc' }),
    db.select('related_words', { filters: byEntry }),
    db.select('related_words', { filters: { related_entry_id: eq(id) } }),
    db.select('entry_source_claims', { filters: byEntry }),
    db.select('research_notes', { filters: byEntry }),
  ]);

  const sourceIds = [...new Set(claims.data.map((c) => c.source_id))];
  const relIds = [...new Set([...relOut.data.map((r) => r.related_entry_id), ...relIn.data.map((r) => r.entry_id)])];
  const [srcs, relEntries] = await Promise.all([
    sourceIds.length ? db.select('sources', { select: 'id,title,author,publication_date,source_type,url', filters: { id: inList(sourceIds) } }) : { data: [] },
    relIds.length ? db.select('entries', { select: 'id,headword', filters: { id: inList(relIds) } }) : { data: [] },
  ]);
  const cit = new Citations(claims.data, srcs.data);
  const names = new Map(relEntries.data.map((e) => [e.id, e.headword]));

  const section = (title, groupMarks, ...body) => {
    const content = body.flat().filter(Boolean);
    if (!content.length) return null;
    return h('section', { class: 'block' }, h('h2', null, title, groupMarks ? [' ', groupMarks] : null), content);
  };

  // ---- header
  const gram = Object.entries(entry.grammatical_info || {}).filter(([, v]) => !isEmpty(v));
  const header = h('div', { class: 'entry-head' },
    h('p', { class: 'muted small' }, h('a', { href: '#/dictionary' }, '← Dictionary')),
    h('h1', { class: 'headword' }, entry.headword, cit.marks(cit.forField('headword'))),
    h('div', { class: 'row' },
      entry.part_of_speech ? h('span', { class: 'muted' }, entry.part_of_speech, cit.marks(cit.forField('part_of_speech'))) : null,
      researchBadge(entry.research_status)),
    alts.data.length ? h('div', { class: 'chips', 'aria-label': 'Alternative spellings' }, alts.data.map((a) =>
      h('span', { class: 'chip', title: titleCase(a.kind) + (a.region ? ' · ' + a.region : '') },
        a.spelling, a.region ? ' · ' + a.region : '', cit.marks(cit.forRow('alternative_spellings', a.id))))) : null,
    gram.length ? h('p', { class: 'muted small' }, gram.map(([k, v], i) => [i ? ' · ' : '', titleCase(k) + ': ' + (typeof v === 'object' ? JSON.stringify(v) : v)]), cit.marks(cit.forField('grammar'))) : null,
    entry.confidence_note ? h('div', { class: 'notice info' }, h('strong', null, 'Confidence note: '), entry.confidence_note) : null);

  // ---- pronunciation
  const pronBlock = section('Pronunciation', cit.marks(cit.forField('pronunciation')), prons.data.map((p) =>
    claimBlock({
      body: h('div', null,
        p.ipa ? h('span', { class: 'ipa' }, '/' + p.ipa.replace(/^\/|\/$/g, '') + '/') : null,
        p.region ? h('span', { class: 'muted' }, ' · ' + p.region) : null, cit.marks(cit.forRow('pronunciations', p.id)),
        p.audio_url ? h('div', null, h('audio', { controls: true, preload: 'none', src: p.audio_url }, 'Audio is not supported in this browser.')) : null,
        p.notes ? h('div', { class: 'muted small pre' }, p.notes) : null),
      info_type: p.info_type, marks: null, requireSource: !cit.forRow('pronunciations', p.id).length,
    })));

  // ---- meaning (definitions, with their examples and translations)
  const exByDef = (defId) => exs.data.filter((x) => x.definition_id === defId);
  const trOfExample = (exId) => trs.data.filter((t) => t.example_id === exId);
  const renderExample = (x) => h('li', null,
    h('span', { class: 'pre' }, x.sentence), cit.marks(cit.forRow('examples', x.id)),
    trOfExample(x.id).length ? h('div', { class: 'muted small' }, trOfExample(x.id).map((t) =>
      h('div', null, h('span', { class: 'chip' }, t.language.toUpperCase()), ' ', t.text, cit.marks(cit.forRow('translations', t.id))))) : null,
    x.notes ? h('div', { class: 'muted small' }, x.notes) : null);

  const defBlock = section('Meaning', cit.marks(cit.forField('definition')), defs.data.map((d) =>
    claimBlock({
      body: h('div', null,
        h('span', { class: 'chip' }, d.language.toUpperCase()), ' ', h('span', { class: 'pre' }, d.definition), cit.marks(cit.forRow('definitions', d.id)),
        d.usage_notes ? h('div', { class: 'muted pre' }, d.usage_notes) : null,
        exByDef(d.id).length ? h('ul', null, exByDef(d.id).map(renderExample)) : null),
      info_type: d.info_type, confidence_note: d.confidence_note, marks: null, requireSource: !cit.forRow('definitions', d.id).length,
    })));

  const looseExamples = exs.data.filter((x) => !x.definition_id);
  const exBlock = section('Examples', cit.marks(cit.forField('example')), looseExamples.length ? h('ul', null, looseExamples.map(renderExample)) : null);

  const headTr = trs.data.filter((t) => !t.example_id);
  const trBlock = section('Translations', cit.marks(cit.forField('translation')), headTr.map((t) =>
    claimBlock({ body: h('span', null, h('span', { class: 'chip' }, t.language.toUpperCase()), ' ', t.text), info_type: t.info_type, marks: cit.marks(cit.forRow('translations', t.id)), requireSource: false })));

  // ---- origins
  const originBlock = section('Origin & etymology', cit.marks([...cit.forField('origin'), ...cit.forField('etymology')]), origins.data.map((o) =>
    claimBlock({
      body: h('div', null,
        h('strong', null, INFLUENCE_LABEL[o.influence] || titleCase(o.influence)), cit.marks(cit.forRow('linguistic_origins', o.id)),
        o.source_language || o.source_form ? h('span', { class: 'muted' }, ' · ' + [o.source_language, o.source_form].filter(Boolean).join(' · ')) : null,
        o.etymology ? h('p', { class: 'pre' }, o.etymology) : null,
        o.historical_note ? h('p', { class: 'muted pre' }, o.historical_note) : null),
      info_type: o.info_type, confidence_note: o.confidence_note, marks: null, requireSource: !cit.forRow('linguistic_origins', o.id).length,
    })));

  // ---- regional variation
  const regBlock = section('Regional variations', cit.marks(cit.forField('regional_variation')), regs.data.map((r) =>
    claimBlock({
      body: h('div', null, h('strong', null, r.form), cit.marks(cit.forRow('regional_variations', r.id)), r.ipa ? h('span', { class: 'ipa' }, '  /' + r.ipa.replace(/^\/|\/$/g, '') + '/') : null,
        h('span', { class: 'muted' }, ' · ' + r.region), r.notes ? h('div', { class: 'muted small pre' }, r.notes) : null),
      info_type: r.info_type, marks: null, requireSource: false,
    })));

  // ---- related words
  const relRows = [
    ...relOut.data.map((r) => ({ label: FORWARD[r.relation], id: r.related_entry_id })),
    ...relIn.data.map((r) => ({ label: INVERSE[r.relation], id: r.entry_id })),
  ].filter((r) => names.has(r.id));
  const relBlock = section('Related words', null, relRows.length ? h('ul', { class: 'list-plain' }, relRows.map((r) =>
    h('li', null, h('span', { class: 'muted' }, r.label + ': '), h('a', { href: '#/word/' + r.id }, names.get(r.id))))) : null);

  // ---- public research notes about this word
  const noteBlock = section('Research notes', null, notes.data.map((n) =>
    claimBlock({ body: h('div', null, h('strong', null, n.title), n.topic ? h('span', { class: 'muted' }, ' · ' + TOPIC_LABEL[n.topic]) : null, paragraphs(n.body)), info_type: n.info_type, requireSource: false })));

  const srcBlock = section('Sources & references', null,
    cit.footnotes(),
    cit.order.length ? h('p', { class: 'muted small' }, 'Each marker shows which source supports that specific statement; a source listed here does not verify the whole entry.') : null);

  const stray = !srcBlock ? h('p', { class: 'nosrc' }, 'No sources have been recorded for this entry yet.') : null;

  return {
    title: entry.headword,
    node: h('article', null, header,
      pronBlock, defBlock, exBlock, trBlock, originBlock, regBlock, relBlock, noteBlock, srcBlock, stray, updatedLine(entry)),
  };
}

function notFound() {
  return { title: 'Entry not found', node: h('div', { class: 'empty' }, h('h1', null, 'Entry not found'), h('p', null, 'It may be unpublished or the link may be wrong.'), h('a', { class: 'btn', href: '#/dictionary' }, 'Back to the dictionary')) };
}
