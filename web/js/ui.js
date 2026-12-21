// Shared presentation helpers for public pages.

import { h, isEmpty, titleCase, fmtDate } from './util.js';

export const RESEARCH_LABEL = {
  verified: 'Verified',
  partially_verified: 'Partially verified',
  needs_research: 'Needs research',
};

export const INFO_LABEL = {
  documented_fact: 'Documented',
  regional_observation: 'Regional observation',
  alternative_spelling: 'Alternative spelling',
  historical_hypothesis: 'Historical hypothesis',
  unverified: 'Unverified',
};
const INFO_CLASS = { documented_fact: 'fact', historical_hypothesis: 'hypothesis', unverified: 'unverified' };

export const SOURCE_TYPE_LABEL = {
  dictionary: 'Dictionary', academic_publication: 'Academic publication', research_paper: 'Research paper',
  book: 'Book', historical_document: 'Historical document', linguistic_database: 'Linguistic database',
  website: 'Website', other: 'Other',
};
export const RELIABILITY_LABEL = { high: 'High', medium: 'Medium', low: 'Low', unassessed: 'Not yet assessed' };
export const SUPPORT_LABEL = { supports: 'supports', partially_supports: 'partially supports', disputes: 'disputes' };
export const FIELD_LABEL = {
  headword: 'the headword spelling', alternative_spelling: 'an alternative spelling', pronunciation: 'the pronunciation',
  definition: 'the definition', example: 'an example', translation: 'a translation', part_of_speech: 'the part of speech',
  grammar: 'the grammatical information', origin: 'the origin', etymology: 'the etymology',
  regional_variation: 'a regional variation', related_word: 'a related word', other: 'another detail',
};
export const INFLUENCE_LABEL = {
  arabic: 'Arabic', amazigh: 'Amazigh', french: 'French', italian: 'Italian', turkish: 'Turkish',
  spanish: 'Spanish', maltese: 'Maltese', english: 'English', other: 'Other', unknown: 'Unknown',
};
export const TOPIC_LABEL = {
  arabic_roots: 'Arabic roots', amazigh: 'Amazigh influences', french: 'French influences', italian: 'Italian influences',
  turkish: 'Turkish influences', other_influence: 'Other influences', word_evolution: 'Word evolution',
  regional_differences: 'Regional differences', historical_usage: 'Historical usage', sound_meaning_change: 'Changes in sound and meaning',
};

export const researchBadge = (s) => h('span', { class: 'badge ' + s, title: 'Research status' }, RESEARCH_LABEL[s] || titleCase(s));
export const statusBadge = (s) => h('span', { class: 'badge ' + s }, titleCase(s));
export const RESOLUTION_LABEL = {
  established: 'Established', proposed: 'Proposed', partially_established: 'Partially established',
  provisional: 'Provisional', unresolved: 'Unresolved',
};
export const resolutionBadge = (r) => h('span', { class: 'badge ' + r, title: 'Decision status' }, RESOLUTION_LABEL[r] || titleCase(r));

export function infoChip(t) {
  if (!t) return null;
  return h('span', { class: 'chip ' + (INFO_CLASS[t] || '') }, INFO_LABEL[t] || titleCase(t));
}

export function loading() { return h('p', { class: 'muted' }, 'Loading…'); }
export function empty(message) { return h('div', { class: 'empty' }, message); }

/**
 * Citation bookkeeping for one page. A "claim" links ONE source to ONE field
 * (optionally one specific row). We number sources per page and show markers
 * next to exactly the content each claim supports, never on the whole entry.
 */
export class Citations {
  constructor(claims = [], sources = []) {
    this.sources = new Map(sources.map((s) => [s.id, s]));
    this.claims = claims.filter((c) => this.sources.has(c.source_id));
    this.order = [];                       // source ids in first-use order
    this.claims.forEach((c) => { if (!this.order.includes(c.source_id)) this.order.push(c.source_id); });
  }
  num(sourceId) { return this.order.indexOf(sourceId) + 1; }
  forRow(table, id) { return this.claims.filter((c) => c.target_table === table && c.target_id === id); }
  forField(field) { return this.claims.filter((c) => c.field === field && !c.target_id); }
  marks(list) {
    if (!list.length) return null;
    const nums = [...new Set(list.map((c) => this.num(c.source_id)))].sort((a, b) => a - b);
    return h('sup', { class: 'cite', title: 'Sources recorded for this statement' }, '[' + nums.join(', ') + ']');
  }
  /** Footnote list: which source supports/partially supports/disputes which statement. */
  footnotes() {
    if (!this.order.length) return null;
    return h('ol', { class: 'list-plain' }, this.order.map((sid) => {
      const s = this.sources.get(sid);
      const rel = this.claims.filter((c) => c.source_id === sid);
      return h('li', null,
        h('strong', null, '[' + this.num(sid) + '] '),
        h('a', { href: '#/sources/' + s.id }, s.title),
        s.author ? ' · ' + s.author : '', s.publication_date ? ' (' + s.publication_date + ')' : '',
        h('div', { class: 'muted small' }, rel.map((c, i) =>
          [i ? '; ' : '', SUPPORT_LABEL[c.support] + ' ' + (FIELD_LABEL[c.field] || c.field),
            c.locator ? ' (' + c.locator + ')' : ''])));
    }));
  }
}

/** One statement with its evidence label, confidence note and citation marks (`marks` comes from Citations.marks). */
export function claimBlock({ body, info_type, confidence_note, marks, requireSource = true, extra }) {
  return h('div', { class: 'claim' },
    body, marks ? [' ', marks] : null,
    h('div', { class: 'meta' },
      infoChip(info_type),
      extra,
      confidence_note ? h('span', null, 'Note: ' + confidence_note) : null,
      requireSource && !marks ? h('span', { class: 'nosrc' }, 'No source recorded yet') : null));
}

export function kv(label, value) {
  if (isEmpty(value)) return null;
  return h('div', null, h('span', { class: 'muted' }, label + ': '), value);
}

export function updatedLine(row) {
  return row?.updated_at ? h('p', { class: 'muted small' }, 'Last updated ' + fmtDate(row.updated_at)) : null;
}
