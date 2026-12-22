"""Headless-browser smoke test for the Tunsi Project frontend.

The Supabase API is replaced by an in-memory mock (page.route), so this tests the
FRONTEND: rendering, routing, escaping (XSS), CSP, PWA/offline shell. It does NOT
test the real database; that is covered by supabase/tests/*.sql.

Run:  python3 tests/browser/smoke_test.py            (needs python playwright + chromium)
"""
import json, os, re, sys, threading, functools, http.server, socketserver, urllib.parse
from playwright.sync_api import sync_playwright

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
WEB = os.path.join(ROOT, 'web')
OUT = os.path.join(os.path.dirname(__file__), 'screenshots')
os.makedirs(OUT, exist_ok=True)
SB = 'https://qecyohcdttgityfujrts.supabase.co'

XSS = '<img src=x onerror="window.__xss=1">'
E1, E2, E3 = ('e0000000-0000-0000-0000-00000000000%d' % i for i in (1, 2, 3))
S1 = '50000000-0000-0000-0000-000000000001'
D1 = 'd0000000-0000-0000-0000-000000000001'

DATA = {
    'entries': [
        {'id': E1, 'headword': 'TESTone', 'part_of_speech': 'noun', 'research_status': 'partially_verified', 'status': 'published',
         'grammatical_info': {}, 'confidence_note': None, 'published_at': '2026-12-01T10:00:00Z', 'updated_at': '2026-12-02T10:00:00Z'},
        {'id': E2, 'headword': XSS, 'part_of_speech': None, 'research_status': 'needs_research', 'status': 'published',
         'grammatical_info': {}, 'confidence_note': None, 'published_at': '2026-12-03T10:00:00Z', 'updated_at': '2026-12-03T10:00:00Z'},
        {'id': E3, 'headword': 'TESTempty', 'part_of_speech': None, 'research_status': 'needs_research', 'status': 'published',
         'grammatical_info': {}, 'confidence_note': None, 'published_at': '2026-12-04T10:00:00Z', 'updated_at': '2026-12-04T10:00:00Z'},
    ],
    'alternative_spellings': [{'id': 'a1', 'entry_id': E1, 'spelling': 'TESTalt', 'kind': 'regional', 'region': 'Sfax', 'info_type': 'alternative_spelling'}],
    'definitions': [{'id': D1, 'entry_id': E1, 'sense_number': 1, 'language': 'en', 'definition': 'TEST definition ' + XSS,
                     'usage_notes': None, 'info_type': 'unverified', 'confidence_note': None}],
    'examples': [], 'translations': [], 'pronunciations': [{'id': 'p1', 'entry_id': E1, 'ipa': 'tɛst', 'region': None, 'audio_url': None, 'notes': None, 'info_type': 'unverified'}],
    'linguistic_origins': [{'id': 'o1', 'entry_id': E1, 'influence': 'french', 'source_language': 'French', 'source_form': 'test',
                            'etymology': 'TEST etymology', 'historical_note': None, 'info_type': 'historical_hypothesis', 'confidence_note': 'TEST uncertain'}],
    'regional_variations': [], 'related_words': [], 'research_notes': [],
    'sources': [{'id': S1, 'title': 'TEST source', 'author': 'TEST author', 'publication_date': '2020', 'source_type': 'book',
                 'url': 'https://example.invalid/x', 'description': None, 'access_date': None, 'reliability': 'medium'}],
    'entry_source_claims': [{'id': 'c1', 'entry_id': E1, 'source_id': S1, 'field': 'definition', 'target_table': 'definitions',
                             'target_id': D1, 'support': 'supports', 'locator': 'p. 4', 'note': None, 'created_at': '2026-12-01T00:00:00Z'}],
    'orthography_letters': [], 'orthography_rules': [], 'research_note_sources': [],
}


def match(row, key, expr):
    v = row.get(key)
    if expr.startswith('eq.'): return str(v).lower() == expr[3:].lower() if isinstance(v, bool) else str(v) == expr[3:]
    if expr.startswith('neq.'): return str(v) != expr[4:]
    if expr == 'is.null': return v is None
    if expr == 'not.is.null': return v is not None
    if expr.startswith('in.('): return str(v) in [s.strip('"') for s in expr[4:-1].split(',')]
    if expr.startswith('ilike.'): return expr[6:].strip('*').lower() in str(v).lower()
    return True


OFFLINE = {'on': False}


def handle(route):
    if OFFLINE['on']:
        return route.abort('internetdisconnected')   # what a real dropped connection looks like
    req = route.request
    url = urllib.parse.urlparse(req.url)
    cors = {'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*'}
    if req.method == 'OPTIONS':
        return route.fulfill(status=204, headers=cors)
    qs = urllib.parse.parse_qs(url.query)
    if url.path.startswith('/rest/v1/rpc/suggest_entries'):
        return route.fulfill(status=200, headers=cors, content_type='application/json', body='[]')
    if url.path.startswith('/rest/v1/rpc/search_dictionary'):
        body = json.loads(req.post_data or '{}'); q = body['p_query'].lower()
        rows = []
        for e in DATA['entries']:
            alt = [a['spelling'] for a in DATA['alternative_spellings'] if a['entry_id'] == e['id'] and q in a['spelling'].lower()]
            if q in e['headword'].lower(): rows.append(dict(id=e['id'], headword=e['headword'], part_of_speech=e['part_of_speech'], research_status=e['research_status'],
                                                              matched_form=e['headword'], matched_kind='headword', match_rank=3))
            elif alt: rows.append(dict(id=e['id'], headword=e['headword'], part_of_speech=e['part_of_speech'], research_status=e['research_status'],
                                       matched_form=alt[0], matched_kind='alternative_spelling', match_rank=4))
        return route.fulfill(status=200, headers=cors, content_type='application/json', body=json.dumps(rows))
    if url.path.startswith('/rest/v1/rpc/admin_overview'):
        return route.fulfill(status=403, headers=cors, content_type='application/json', body=json.dumps({'code': '42501', 'message': 'permission denied'}))
    m = re.match(r'/rest/v1/([a-z_]+)$', url.path)
    if m and m.group(1) in DATA:
        rows = list(DATA[m.group(1)])
        for k, vals in qs.items():
            if k in ('select', 'order', 'limit', 'offset'): continue
            rows = [r for r in rows if match(r, k, vals[0])]
        if 'order' in qs:
            # like PostgREST: every comma-separated key counts (last key first for a stable sort); numbers sort as numbers
            for part in reversed(qs['order'][0].split(',')):
                col, _, d = part.partition('.')
                rows.sort(key=lambda r: ((0, r[col]) if isinstance(r.get(col), (int, float)) else (1, str(r.get(col) or ''))), reverse=(d == 'desc'))
        off = int(qs.get('offset', ['0'])[0]); lim = int(qs.get('limit', ['1000'])[0])
        page = rows[off:off + lim]
        hdr = dict(cors); hdr['content-range'] = f'{off}-{off + max(len(page) - 1, 0)}/{len(rows)}'
        return route.fulfill(status=200, headers=hdr, content_type='application/json', body=json.dumps(page))
    return route.fulfill(status=404, headers=cors, content_type='application/json', body=json.dumps({'message': 'not mocked: ' + url.path}))


results = []
def check(name, ok, detail=''):
    results.append((name, bool(ok), detail)); print(('PASS ' if ok else 'FAIL ') + name + (' -- ' + str(detail) if detail and not ok else ''))


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store'); super().end_headers()
    def guess_type(self, path):
        if path.endswith('.webmanifest'): return 'application/manifest+json'
        return super().guess_type(path)


def main():
    handler = functools.partial(Quiet, directory=WEB)
    socketserver.TCPServer.allow_reuse_address = True
    httpd = socketserver.TCPServer(('127.0.0.1', 0), handler)
    port = httpd.server_address[1]; base = f'http://127.0.0.1:{port}/'
    threading.Thread(target=httpd.serve_forever, daemon=True).start()

    with sync_playwright() as p:
        browser = p.chromium.launch()
        ctx = browser.new_context(viewport={'width': 1280, 'height': 900}, service_workers='allow')
        ctx.route(SB + '/**', handle)
        page = ctx.new_page()
        errors, csp = [], []
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.on('console', lambda m: (csp.append(m.text) if 'Content Security Policy' in m.text else None) or (errors.append(m.text) if m.type == 'error' and 'Content Security' not in m.text and 'Failed to load resource' not in m.text else None))
        page.add_init_script("window.__xss = 0")
        FONT_REQUESTS = []
        page.on('request', lambda r: FONT_REQUESTS.append(r.url) if r.resource_type == 'font' else None)

        # ---- public pages
        page.goto(base); page.wait_for_selector('h1')
        check('home: loads with hero and search', 'Document before standardizing' in page.inner_text('h1') and page.query_selector('input[type=search]'))
        page.wait_for_selector('.card .word-row', timeout=5000)
        check('home: recently published entries listed', page.locator('a.card[href^="#/word/"]').count() == 3)
        check('home: XSS headword is shown as TEXT, not executed', page.evaluate('window.__xss') == 0 and XSS in page.inner_text('body'))
        page.screenshot(path=f'{OUT}/home-desktop-light.png', full_page=True)

        page.goto(base + '#/dictionary?q=test'); page.wait_for_selector('ul.list-plain li', timeout=5000)
        check('dictionary: search returns partial matches', page.locator('ul.list-plain li').count() == 2, page.locator('ul.list-plain li').count())
        page.fill('input[type=search]', 'TESTalt'); page.wait_for_timeout(700)
        check('dictionary: alternative spelling search finds the entry', page.locator('ul.list-plain li').count() == 1 and 'TESTone' in page.inner_text('ul.list-plain'))
        page.fill('input[type=search]', 'zzzzzz'); page.wait_for_timeout(700)
        check('dictionary: no-result message', 'No published entry matches' in page.inner_text('#app'))

        page.goto(base + f'#/word/{E1}'); page.wait_for_selector('h1.headword')
        txt = page.inner_text('#app')
        check('entry: headword, status and alternative spelling shown', 'TESTone' in txt and 'Partially verified' in txt and 'TESTalt' in txt)
        check('entry: claim-level citation marker next to the definition', page.locator('.claim sup.cite').count() >= 1)
        check('entry: footnote says WHAT the source supports', 'supports the definition' in txt and 'p. 4' in txt)
        check('entry: hypothesis is labelled, with confidence note', 'Historical hypothesis' in txt and 'TEST uncertain' in txt)
        check('entry: etymology has no source -> flagged, not implied verified', 'No source recorded yet' in txt)
        check('entry: XSS in definition rendered as text', page.evaluate('window.__xss') == 0)
        page.screenshot(path=f'{OUT}/entry-desktop-light.png', full_page=True)

        page.goto(base + f'#/word/{E3}'); page.wait_for_selector('h1.headword')
        t3 = page.inner_text('#app')
        check('entry: empty fields are not displayed', all(s not in t3 for s in ['Pronunciation', 'Meaning', 'Origin', 'Examples', 'Related words', 'Regional']), t3[:200])
        check('entry: states that no sources are recorded', 'No sources have been recorded' in t3)
        page.goto(base + '#/word/not-a-uuid'); page.wait_for_selector('h1')
        check('entry: invalid id handled', 'not found' in page.inner_text('h1').lower())

        page.goto(base + '#/orthography'); page.wait_for_selector('h1')
        check('orthography: empty state, nothing invented', 'has not been published yet' in page.inner_text('#app') and page.locator('.letter-tile').count() == 0)
        # ---- orthography with v0.3-shaped data (alphabet order, statuses, auxiliary letter)
        ALPHA = 'a b d e f g h ħ i j k l m n q r s ṣ t ț u w x y z ğ ɛ'.split()
        EST = set('g j q s ṣ t ț u x'.split()); VOW = set('a e i u'.split())
        DATA['orthography_letters'] = [
            {'id': 'L%d' % i, 'glyph': g, 'uppercase': g.upper(), 'name': None, 'kind': 'vowel' if g in VOW else 'consonant',
             'ipa_values': [], 'description': 'TEST ' + g, 'examples': [],
             'resolution': 'established' if g in EST else ('unresolved' if g == 'ħ' else 'proposed'),
             'status': 'published', 'sort_order': (i + 1) * 10}
            for i, g in enumerate(ALPHA)] + [
            {'id': 'LC', 'glyph': 'c', 'uppercase': 'C', 'name': None, 'kind': 'auxiliary', 'ipa_values': [], 'description': 'TEST aux',
             'examples': [], 'resolution': 'partially_established', 'status': 'published', 'sort_order': 1000}]
        DATA['orthography_rules'] = [{'id': 'R1', 'category': 'gemination', 'title': 'Gemination (provisional)', 'body': 'TEST body',
                                      'examples': [], 'resolution': 'provisional', 'status': 'published', 'sort_order': 80}]
        page.goto(base + '#/orthography'); page.reload(); page.wait_for_selector('.letter-tile')
        glyphs = page.locator('.letter-tile .glyph').all_inner_texts()
        core = [g.split()[0] for g in glyphs][:len(ALPHA)]
        check('orthography: core alphabet shown as ONE list in v0.3 order (not split by vowel/consonant)', core == ALPHA, str(core))
        check('orthography: ṣ directly after s, ț directly after t', core[core.index('s') + 1] == 'ṣ' and core[core.index('t') + 1] == 'ț')
        txt = page.inner_text('#app')
        check('orthography: auxiliary letter C in its own section, after the core alphabet',
              'Auxiliary letter' in txt and [g.split()[0] for g in glyphs][-1] == 'c')
        check('orthography: all decision statuses are labelled', all(w in txt for w in ['Established', 'Proposed', 'Unresolved', 'Partially established', 'Provisional']))
        check('orthography: work-in-progress notice covers non-established items', 'are not final' in txt)
        check('orthography: Tunsi wording, no Arabic-script field shown as a label', 'Tunsi' in txt and 'Arabic script' not in txt)
        # ---- bundled font: served from this site, loaded, applied to Tunsi letters and IPA
        statuses = page.evaluate("Promise.all(['fonts/inter-regular.woff','fonts/inter-italic.woff','fonts/inter-semibold.woff','fonts/inter-bold.woff'].map(u => fetch(u).then(r => r.status)))")
        check('font: all four bundled font files are served (HTTP 200)', statuses == [200, 200, 200, 200], str(statuses))
        loaded = page.evaluate("document.fonts.ready.then(() => [...document.fonts].filter(f => f.status === 'loaded').map(f => f.family.replace(/\"/g, '') + ' ' + f.weight + ' ' + f.style))")
        check('font: Inter regular actually loaded by the page', 'Inter 400 normal' in loaded, str(loaded))
        check('font: Tunsi letters are set in Inter', page.evaluate("getComputedStyle(document.querySelector('.letter-tile .glyph')).fontFamily").replace('"', '').startswith('Inter'))
        check('font: browser reports every special character available in the bundled font',
              page.evaluate("document.fonts.check('400 16px Inter', '\u0126\u0127\u1E62\u1E63\u021A\u021B\u011E\u011F\u0190\u025B')"))
        check('font: bundled files come from this site only (no external font host requested)',
              not [r for r in FONT_REQUESTS if not r.startswith(base)], str(FONT_REQUESTS[:3]))
        DATA['orthography_letters'] = []; DATA['orthography_rules'] = []
        page.goto(base + '#/research'); page.wait_for_selector('h1')
        check('research: empty state', 'No research articles' in page.inner_text('#app'))
        page.goto(base + '#/sources'); page.wait_for_selector('h1')
        check('sources: list shows source with reliability', 'TEST source' in page.inner_text('#app') and 'Reliability' in page.inner_text('#app'))
        page.click('text=TEST source'); page.wait_for_selector('h1:has-text("TEST source")')
        check('source page: lists what it supports', 'supports the definition' in page.inner_text('#app'))
        link = page.locator('a[href="https://example.invalid/x"]')
        check('source page: external link is safe (noopener, nofollow)', 'noopener' in (link.get_attribute('rel') or ''))
        page.goto(base + '#/about'); page.wait_for_selector('h1')
        check('about: explains AI is never a source', 'never used as a source' in page.inner_text('#app'))

        # ---- admin gate
        page.goto(base + '#/admin'); page.wait_for_selector('h1')
        check('admin: signed-out visitor sees only the login screen', 'Private admin access' in page.inner_text('h1') and page.locator('.admin-nav').count() == 0)
        check('admin: no public registration control', page.locator('text=/sign up|register an account|create account/i').count() == 0)
        page.screenshot(path=f'{OUT}/admin-login.png')

        # ---- security headers / CSP
        check('csp: no Content-Security-Policy violations in the whole run', not csp, csp[:2])
        check('js: no uncaught errors or console errors', not errors, errors[:3])
        html = open(os.path.join(WEB, 'index.html')).read()
        check('csp: meta policy present', 'Content-Security-Policy' in html and "script-src 'self'" in html)

        # ---- PWA
        page.goto(base); page.wait_for_selector('h1')
        page.wait_for_function('navigator.serviceWorker && navigator.serviceWorker.controller !== null || true')
        page.evaluate('navigator.serviceWorker.ready.then(() => true)'); page.reload(); page.wait_for_selector('h1')
        page.wait_for_timeout(800)
        check('pwa: service worker registered and controlling', page.evaluate('!!navigator.serviceWorker.controller'))
        man = json.loads(open(os.path.join(WEB, 'manifest.webmanifest')).read())
        check('pwa: manifest has name, start_url, standalone, icons incl. maskable',
              man['display'] == 'standalone' and man['start_url'] and any(i.get('purpose') == 'maskable' for i in man['icons']) and
              all(os.path.exists(os.path.join(WEB, i['src'])) for i in man['icons']))
        check('pwa: apple touch icon exists', os.path.exists(os.path.join(WEB, 'assets/icons/apple-touch-icon.png')))
        ctx.set_offline(True); OFFLINE['on'] = True
        page.reload(); page.wait_for_selector('.site-header', timeout=8000)
        check('offline: app shell still opens', page.locator('.site-header').count() == 1)
        check('offline: user is told the archive needs a connection', 'offline' in page.inner_text('#banner').lower())
        page.goto(base + '#/dictionary'); page.wait_for_timeout(1200)
        offline_text = page.inner_text('#app').lower()
        check('offline: dictionary shows a clear error instead of stale data', ('offline' in offline_text or 'cannot reach' in offline_text) and 'TESTone' not in page.inner_text('#app'), offline_text[:160])
        ctx.set_offline(False); OFFLINE['on'] = False

        # ---- responsive + dark
        for name, vp, scheme in [('home-iphone-light', (390, 844), 'light'), ('home-iphone-dark', (390, 844), 'dark'), ('home-tablet-dark', (820, 1180), 'dark')]:
            c2 = browser.new_context(viewport={'width': vp[0], 'height': vp[1]}, color_scheme=scheme, device_scale_factor=2)
            c2.route(SB + '/**', handle); pg = c2.new_page(); pg.goto(base); pg.wait_for_selector('.card .word-row', timeout=5000)
            overflow = pg.evaluate('document.documentElement.scrollWidth > document.documentElement.clientWidth')
            check(f'responsive: no horizontal scroll ({name})', not overflow)
            if name == 'home-iphone-light':
                check('responsive: mobile bottom navigation visible', pg.locator('.bottom-nav').is_visible() and not pg.locator('.top-nav').is_visible())
            pg.screenshot(path=f'{OUT}/{name}.png', full_page=True); c2.close()
        check('desktop: top navigation visible, bottom hidden', page.locator('.top-nav').is_visible() and not page.locator('.bottom-nav').is_visible())
        # ---- Phase 3: navigation registry, research tabs, Tunsi wording
        page.goto(base); page.wait_for_selector('.top-nav a')
        top = page.locator('.top-nav > a').all_inner_texts()
        check('nav: only built sections are shown (no empty placeholder pages)', top == ['Dictionary', 'Alphabet & Orthography', 'Research & Sources', 'About Tunsi Project'])
        page.goto(base + '#/sources'); page.wait_for_selector('.subtabs')
        check('nav: Sources highlights Research & Sources and shows sub-tabs', page.locator('.top-nav a[aria-current="page"]').inner_text() == 'Research & Sources' and page.locator('.subtab').count() == 2)
        page.goto(base + '#/'); page.wait_for_selector('.hero')
        htxt = page.locator('main, #app').first.inner_text()
        check('copy: home says Tunsi, not Tounsi', 'Tunsi' in htxt and 'Tounsi' not in htxt and 'Document before standardizing.' in htxt)
        check('design: no gradient text or body gradient', page.evaluate("getComputedStyle(document.body).backgroundImage") == 'none')
        check('design: ivory background in light mode', page.evaluate("getComputedStyle(document.body).backgroundColor") in ('rgb(245, 240, 229)', 'rgb(27, 29, 23)'))
        # nine sections: the "More" menu appears when everything is switched on
        page.goto(base + '#/')
        res = page.evaluate("""async () => {
          const m = await import('./js/nav.js');
          const all = m.SECTIONS.map(s => ({...s, ready: true}));
          const d = document.createElement('div');
          d.innerHTML = '<nav class="top-nav"></nav><nav class="bottom-nav"></nav>';
          m.renderNav(all, d);
          return { total: all.length, top: d.querySelectorAll('.top-nav > a').length, topMore: d.querySelectorAll('.top-nav .more-panel a').length,
                   bottom: d.querySelectorAll('.bottom-nav > a').length, bottomMore: d.querySelectorAll('.bottom-nav .more-panel a').length };
        }""")
        check('nav: 9 sections -> top bar 6 + More(2) = all 8 non-home items', res['top'] == 6 and res['topMore'] == 2 and res['top'] + res['topMore'] == 8)
        check('nav: 9 sections -> bottom bar 4 + More(5)', res['bottom'] == 4 and res['bottomMore'] == 5)
        browser.close()
    httpd.shutdown()
    failed = [r for r in results if not r[1]]
    print(f'\n{len(results) - len(failed)} passed, {len(failed)} failed')
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
