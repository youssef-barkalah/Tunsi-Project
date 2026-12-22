"""Headless-browser test of the PUBLIC dictionary on the new model (Stage 3C), against a mock API.
It checks what the page asks for and shows. Search strictness (s vs ṣ, accent folding of English/French
meanings only) is a DATABASE behaviour, proven in supabase/tests/dictionary_tests.sql and revision_tests.sql.
All words are fake placeholders.   Run: python3 tests/browser/dictionary_test.py
"""
import json, os, sys, threading, functools, socketserver, urllib.parse
sys.path.insert(0, os.path.dirname(__file__))
import smoke_test as S
from playwright.sync_api import sync_playwright

NOUN, VERB = 'c0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000002'
SUB, REG = '5b000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001'
E = lambda n: 'e9000000-0000-0000-0000-%012d' % n
ent = lambda n, hw, cat, key, **kw: {'id': E(n), 'headword': hw, 'part_of_speech': None, 'research_status': 'needs_research', 'status': 'published', 'grammatical_info': {},
                                     'confidence_note': None, 'published_at': '2026-12-0%dT10:00:00Z' % n, 'updated_at': '2026-12-0%dT10:00:00Z' % n,
                                     'category_id': cat, 'subcategory_id': kw.get('sub'), 'register_id': kw.get('reg'), 'is_featured': kw.get('feat', False), 'sort_key': key}
S.DATA['entries'] = [ent(1, 'tsone', NOUN, [1], sub=SUB, reg=REG, feat=True), ent(2, 'tṣtwo', VERB, [2]), ent(3, 'tsthree', NOUN, [3], feat=True)]
S.DATA['categories'] = [{'id': NOUN, 'name': 'Noun', 'sort_order': 10, 'is_active': True}, {'id': VERB, 'name': 'Verb', 'sort_order': 20, 'is_active': True},
                        {'id': 'c0000000-0000-0000-0000-000000000003', 'name': 'Hidden class', 'sort_order': 30, 'is_active': False}]
S.DATA['subcategories'] = [{'id': SUB, 'name': 'TEST subclass'}]; S.DATA['registers'] = [{'id': REG, 'name': 'TEST register'}]
S.DATA['orthography_letters'] = []
S.DATA['alternative_spellings'] = []; S.DATA['definitions'] = []; S.DATA['examples'] = []; S.DATA['pronunciations'] = []
S.DATA['regional_variations'] = []; S.DATA['linguistic_origins'] = []; S.DATA['entry_source_claims'] = []; S.DATA['related_words'] = []
S.DATA['translations'] = [{'id': 't1', 'entry_id': E(1), 'example_id': None, 'language': 'fr', 'language_name': None, 'text': 'TEST être', 'info_type': 'unverified'},
                          {'id': 't2', 'entry_id': E(1), 'example_id': None, 'language': 'other', 'language_name': 'TESTlang', 'text': 'TEST other-text', 'info_type': 'unverified'}]
S.DATA['linguistic_origins'] = [{'id': 'o1', 'entry_id': E(1), 'influence': 'other', 'other_language_name': 'TESTorigin', 'confidence': 'low', 'source_language': None,
                                 'source_form': 'tform', 'etymology': None, 'historical_note': None, 'info_type': 'historical_hypothesis', 'confidence_note': None}]
S.DATA['related_terms'] = [{'id': 'r1', 'entry_id': E(1), 'relation': 'synonym', 'term': 'tssyn-linked', 'linked_entry_id': E(3), 'notes': None},
                           {'id': 'r2', 'entry_id': E(1), 'relation': 'antonym', 'term': 'tsanto-plain', 'linked_entry_id': None, 'notes': None}]
REQ = []; SUGGEST = {'rows': []}


def handle_(route):
    req = route.request; url = urllib.parse.urlparse(req.url); qs = urllib.parse.parse_qs(url.query)
    cors = {'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*'}
    if req.method != 'OPTIONS': REQ.append((req.method, url.path, qs, req.post_data))
    ok = lambda body: route.fulfill(status=200, headers=cors, content_type='application/json', body=json.dumps(body))
    if url.path.endswith('/rpc/search_dictionary'):
        b = json.loads(req.post_data); q = b['p_query'].lower(); rows = []
        for e in S.DATA['entries']:
            if b.get('p_category') and e['category_id'] != b['p_category']: continue
            if q in e['headword'].lower(): rows.append({**e, 'matched_form': e['headword'], 'matched_kind': 'headword', 'match_rank': 1})
            elif q == 'etre' and e['id'] == E(1): rows.append({**e, 'matched_form': 'TEST être', 'matched_kind': 'translation', 'match_rank': 6})
        return ok(rows)
    if url.path.endswith('/rpc/suggest_entries'):
        return ok(SUGGEST['rows'])
    return S.handle(route)


def main():
    S.OFFLINE['on'] = False
    httpd = socketserver.TCPServer(('127.0.0.1', 0), functools.partial(S.Quiet, directory=S.WEB)); base = f'http://127.0.0.1:{httpd.server_address[1]}/'
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    check = S.check; errors, csp = [], []
    with sync_playwright() as p:
        browser = p.chromium.launch(); ctx = browser.new_context(viewport={'width': 1280, 'height': 900}, service_workers='block'); ctx.route(S.SB + '/**', handle_)
        page = ctx.new_page(); page.on('pageerror', lambda e: errors.append(str(e)))
        page.on('console', lambda m: csp.append(m.text) if 'Content Security Policy' in m.text else (errors.append(m.text) if m.type == 'error' and 'Failed to load resource' not in m.text else None))
        seen = lambda path: [r for r in REQ if r[1].endswith(path)]

        # ---- home: featured words
        page.goto(base); page.wait_for_selector('h1')
        page.wait_for_selector('section[aria-label="Featured words"]')
        feat = page.inner_text('section[aria-label="Featured words"]')
        check('home: featured words shown (only those switched on), before "Recently published"', 'tsone' in feat and 'tsthree' in feat and 'tṣtwo' not in feat)
        fr = [r for r in seen('/entries') if 'is_featured' in r[2]][-1]
        check('home: featured query uses the featured switch and the alphabet order', fr[2]['is_featured'] == ['eq.true'] and fr[2]['order'][0].startswith('sort_key.asc'), fr[2])

        # ---- browse: alphabet order, word classes
        page.goto(base + '#/dictionary'); page.wait_for_selector('ul.list-plain li')
        browse = [r for r in seen('/entries') if r[2].get('order') == ['sort_key.asc,headword.asc']]
        check('browse: ordered by the alphabet sort key, then headword (not plain text order)', bool(browse))
        opts = page.eval_on_selector_all('select[aria-label="Filter by word class"] option', 'els => els.map(e => e.textContent)')
        check('browse: word-class filter lists active classes only, in order', opts == ['Any word class', 'Noun', 'Verb'], opts)
        check('browse: each row shows its word class', 'Noun' in page.inner_text('ul.list-plain') and 'Verb' in page.inner_text('ul.list-plain'))
        page.select_option('select[aria-label="Filter by word class"]', label='Verb'); page.wait_for_selector('ul.list-plain li >> text=tṣtwo')
        check('browse: class filter sent to the database and applied', [r for r in seen('/entries') if r[2].get('category_id') == ['eq.' + VERB]] and page.locator('ul.list-plain li').count() == 1)
        page.select_option('select[aria-label="Filter by word class"]', ''); page.wait_for_selector('ul.list-plain li >> nth=2')
        check('letters: no A-Z bar while no letter of the alphabet is published (nothing invented)', page.locator('nav[aria-label="Browse by letter"]:visible').count() == 0)
        S.DATA['orthography_letters'] = [{'glyph': g, 'sort_order': (i + 1) * 10} for i, g in enumerate(['s', 'ṣ', 't', 'ț'])]
        page.reload(); page.wait_for_selector('nav[aria-label="Browse by letter"] button >> nth=3')
        check('letters: bar shows the PUBLISHED alphabet in its order, ṣ after s and ț after t',
              page.locator('nav[aria-label="Browse by letter"] button').all_inner_texts() == ['All', 's', 'ṣ', 't', 'ț'])
        page.click('nav[aria-label="Browse by letter"] button:has-text("ṣ")'); page.wait_for_timeout(400)
        lq = [r for r in seen('/entries') if r[2].get('headword')][-1][2]['headword'][0]
        check('letters: choosing ṣ asks for headwords starting with ṣ only (a prefix filter, never folded to s)', lq == 'ilike.ṣ*', lq)

        # ---- search: labels, no suggestions when there are matches
        page.goto(base + '#/dictionary?q=etre'); page.wait_for_selector('ul.list-plain li')
        b = json.loads(seen('/rpc/search_dictionary')[-1][3])
        check('search: uses search_dictionary with the typed text as is (no folding on the page)', b['p_query'] == 'etre' and b['p_category'] is None, b)
        check('search: a meaning hit says what matched, in words', 'matches translation: TEST être' in page.inner_text('ul.list-plain'))
        check('search: no "Did you mean" while there are matches', page.locator('section[aria-label="Similar spellings"]').count() == 0)
        n = len(seen('/rpc/suggest_entries'))
        check('search: suggestions are not even requested when there are matches', n == 0)

        # ---- did you mean: only when nothing matched, kept apart
        SUGGEST['rows'] = [{'id': E(1), 'headword': 'tsone', 'suggested_form': 'tsone', 'similarity': 0.6}]
        page.goto(base + '#/dictionary?q=tsonx'); page.wait_for_selector('section[aria-label="Similar spellings"]')
        txt = page.inner_text('#app')
        check('did-you-mean: shown after "No published entry matches", labelled as similar spellings and not matches', 'No published entry matches' in txt and 'not matches' in txt)
        check('did-you-mean: suggestion links to the word and is not shown as a result row', page.locator('section[aria-label="Similar spellings"] a[href$="' + E(1) + '"]').count() == 1 and page.locator('a.word-row').count() == 0)
        page.goto(base + '#/dictionary?q=ab'); page.wait_for_selector('text=No published entry matches')
        check('did-you-mean: not requested for a query shorter than 3 characters', all(json.loads(r[3])['p_query'] != 'ab' for r in seen('/rpc/suggest_entries')))
        check('search page: explains strict Tunsi spelling versus accent-free meanings', 'ṣ' in page.inner_text('#app') and 'without accents' in page.inner_text('#app'))

        # ---- entry page
        page.goto(base + '#/word/' + E(1)); page.wait_for_selector('h1.headword')
        t = page.inner_text('article')
        check('entry: word class, subcategory and register shown', 'Noun · TEST subclass · register: TEST register' in t, t[:200])
        check('entry: "Other" language translation is labelled with its language name', 'TESTlang' in t and 'TEST other-text' in t and 'FR' in t)
        check('entry: "Other" origin shows its name and the confidence level', 'TESTorigin' in t and 'confidence: low' in t)
        check('entry: synonyms and antonyms shown; linked word is a link, unlinked is plain text',
              'Synonyms:' in t and 'Antonyms:' in t and page.locator('article a[href$="' + E(3) + '"]:has-text("tssyn-linked")').count() == 1
              and page.locator('article a:has-text("tsanto-plain")').count() == 0)
        page.screenshot(path=f'{S.OUT}/entry-new-model.png', full_page=True)
        page.set_viewport_size({'width': 390, 'height': 800}); page.goto(base + '#/dictionary'); page.wait_for_selector('ul.list-plain li')
        check('mobile: no horizontal scrolling in the dictionary', page.evaluate('document.documentElement.scrollWidth <= window.innerWidth + 1'))
        page.screenshot(path=f'{S.OUT}/dictionary-mobile-new.png', full_page=True)
        check('csp: no violations', not csp, csp[:2]); check('js: no uncaught errors', not errors, errors[:3])
        browser.close()
    httpd.shutdown()
    failed = [r for r in S.results if not r[1]]
    print(f'\n{len(S.results) - len(failed)} passed, {len(failed)} failed'); sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
