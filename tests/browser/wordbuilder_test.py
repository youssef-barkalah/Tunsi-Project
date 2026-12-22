"""Headless-browser test of the WORD BUILDER (Stage 3B) against a mock API.
Checks what the screen sends and shows. It does NOT prove authorization or database rules:
those are proven by supabase/tests/*.sql on real Postgres. All words are fake placeholders.

Run:  python3 tests/browser/wordbuilder_test.py
"""
import copy, json, os, sys, threading, functools, socketserver, uuid, urllib.parse
sys.path.insert(0, os.path.dirname(__file__))
import smoke_test as S
import admin_test as A
from playwright.sync_api import sync_playwright

CALLS = []                  # (rpc name, args)
WORDS = {}                  # id -> {'doc':..., 'rev':...}
S.DATA.setdefault('entry_revisions', [])
S.DATA['categories'] = [{'id': 'c0000000-0000-0000-0000-000000000001', 'key': 'noun', 'name': 'Noun', 'sort_order': 10, 'is_active': True},
                        {'id': 'c0000000-0000-0000-0000-000000000002', 'key': 'verb', 'name': 'Verb', 'sort_order': 20, 'is_active': True}]
S.DATA['subcategories'] = [{'id': '5b000000-0000-0000-0000-000000000001', 'category_id': 'c0000000-0000-0000-0000-000000000001', 'name': 'TEST sub', 'sort_order': 1, 'is_active': True}]
S.DATA['registers'] = [{'id': 'b0000000-0000-0000-0000-000000000001', 'name': 'TEST register', 'sort_order': 1, 'is_active': True}]
S.DATA['regions'] = [{'id': 'a0000000-0000-0000-0000-000000000001', 'name': 'Sfax', 'sort_order': 1, 'is_active': True},
                     {'id': 'a0000000-0000-0000-0000-000000000002', 'name': 'Sousse', 'sort_order': 2, 'is_active': True}]
EMPTY = ['alternative_spellings', 'definitions', 'examples', 'translations', 'pronunciations', 'linguistic_origins',
         'regional_variations', 'related_words', 'related_terms', 'entry_source_claims']
STALE = {'on': False}


def row_of(eid): return next(r for r in S.DATA['entries'] if r['id'] == eid)


def word_json(eid):
    r = row_of(eid); w = WORDS[eid]
    rev = None
    if w['rev']:
        rev = {**w['rev'], 'is_stale': STALE['on']}
    return {'id': eid, 'status': r['status'], 'is_featured': bool(r.get('is_featured')), 'document': w['doc'], 'revision': rev}


def doc_from(payload):
    d = {'entry': {'headword': '', 'research_status': 'needs_research'}}
    for t in EMPTY: d[t] = []
    d['entry'].update(payload.get('entry', {}))
    for t in EMPTY:
        if t in payload: d[t] = copy.deepcopy(payload[t])
    return d


def rpc(route, name, args):
    cors = {'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*'}
    def j(body, status=200):
        route.fulfill(status=status, headers=cors, content_type='application/json', body=json.dumps(body)); return True
    CALLS.append((name, args))
    if name == 'admin_create_word':
        eid = str(uuid.uuid4()); doc = doc_from(args['p_payload'])
        S.DATA['entries'].append({'id': eid, 'headword': doc['entry']['headword'], 'part_of_speech': None, 'research_status': 'needs_research', 'status': 'draft',
                                  'grammatical_info': {}, 'confidence_note': None, 'published_at': None, 'updated_at': '2026-12-21T00:00:00Z', 'is_featured': False})
        WORDS[eid] = {'doc': doc, 'rev': None}; return j(word_json(eid))
    if name == 'admin_get_word': return j(word_json(args['p_entry']))
    if name == 'admin_save_word':
        eid = args['p_entry']
        if row_of(eid)['status'] == 'published':
            return j({'code': '42501', 'message': 'this word is published: edit it through a draft revision'}, 403)
        WORDS[eid]['doc'] = doc_from(args['p_payload']); row_of(eid)['headword'] = WORDS[eid]['doc']['entry']['headword']; return j(word_json(eid))
    if name == 'admin_start_revision':
        eid = args['p_entry']; w = WORDS[eid]
        w['rev'] = {'id': str(uuid.uuid4()), 'entry_id': eid, 'revision_no': 1, 'status': 'draft', 'payload': copy.deepcopy(w['doc'])}
        return j({**w['rev'], 'is_stale': False})
    if name == 'admin_save_revision':
        for w in WORDS.values():
            if w['rev'] and w['rev']['id'] == args['p_revision']:
                w['rev']['payload'] = doc_from(args['p_payload']); return j({**w['rev'], 'is_stale': STALE['on']})
    if name == 'admin_diff_revision':
        for w in WORDS.values():
            if w['rev'] and w['rev']['id'] == args['p_revision']:
                old, new = w['doc'], w['rev']['payload']; out = {'entry': {}, 'tables': {}, 'is_stale': False}
                if old['entry']['headword'] != new['entry']['headword']:
                    out['entry']['headword'] = {'old': old['entry']['headword'], 'new': new['entry']['headword']}
                oid = {r['id'] for r in old['definitions']}
                out['tables']['definitions'] = {'added': [r for r in new['definitions'] if r['id'] not in oid], 'removed': [], 'changed': []}
                return j(out)
    if name == 'admin_publish_revision':
        for eid, w in WORDS.items():
            if w['rev'] and w['rev']['id'] == args['p_revision']:
                if args['p_dry_run']: return j({'ok': True, 'dry_run': True})
                w['doc'] = w['rev']['payload']; row_of(eid)['headword'] = w['doc']['entry']['headword']; w['rev'] = None
                return j({'ok': True, 'status': 'published'})
    if name == 'admin_discard_revision':
        for w in WORDS.values():
            if w['rev'] and w['rev']['id'] == args['p_revision']: w['rev'] = None; return j({'status': 'discarded'})
    return None


_admin_handle = A.handle
def handle(route):
    req = route.request; path = urllib.parse.urlparse(req.url).path
    if '/rest/v1/rpc/' in path:
        name = path.rsplit('/', 1)[1]
        if name.startswith('admin_') and name not in ('admin_overview', 'admin_export_archive', 'admin_import_archive'):
            r = rpc(route, name, json.loads(req.post_data or '{}'))
            if r is not None: return r
    return _admin_handle(route)


def main():
    S.OFFLINE['on'] = False
    httpd = socketserver.TCPServer(('127.0.0.1', 0), functools.partial(S.Quiet, directory=S.WEB)); base = f'http://127.0.0.1:{httpd.server_address[1]}/'
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    check = S.check; errors, csp = [], []
    with sync_playwright() as p:
        browser = p.chromium.launch()
        ctx = browser.new_context(viewport={'width': 1280, 'height': 900}, service_workers='block')
        ctx.route(S.SB + '/**', handle)
        page = ctx.new_page()
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.on('console', lambda m: csp.append(m.text) if 'Content Security Policy' in m.text else (errors.append(m.text) if m.type == 'error' and 'Failed to load resource' not in m.text else None))
        page.on('dialog', lambda d: d.accept())
        calls = lambda n: [a for k, a in CALLS if k == n]

        page.goto(base + '#/admin'); page.wait_for_selector('h1')
        page.click('summary:has-text("Recovery login")'); page.fill('input[type=email]', 'admin@example.invalid'); page.fill('input[type=password]', 'good-password')
        page.click('button:has-text("recovery login")'); page.wait_for_selector('.admin-nav', timeout=4000)
        check('nav: Words section is in the administrator menu', 'Words' in page.inner_text('.admin-nav'))

        # ---- list
        page.goto(base + '#/admin/words'); page.wait_for_selector('h2:has-text("Words")')
        check('list: existing words shown with status', 'TESTone' in page.inner_text('#app') and 'Published' in page.inner_text('#app'))

        # ---- new word: validation first
        page.click('text=+ New word'); page.wait_for_selector('#wb-headword')
        check('new: nothing is public or saved until the first Save (hint shown)', 'draft' in page.inner_text('.wb-layout').lower())
        page.click('button:has-text("Create draft word")'); page.wait_for_selector('.notice.error', timeout=3000)
        check('new: saving without a headword is refused on screen, nothing sent', 'headword is required' in page.inner_text('.notice.error') and not calls('admin_create_word'))
        page.fill('#wb-headword', 'tfakeword')
        page.select_option('#wb-category_id', label='Noun')
        check('basics: subcategory choice appears only after a category with subcategories is chosen', page.locator('#wb-subcategory_id').count() == 1)
        page.select_option('#wb-category_id', label='Verb')
        check('basics: ...and disappears for a category without any', page.locator('#wb-subcategory_id').count() == 0)
        page.select_option('#wb-category_id', label='Noun'); page.select_option('#wb-subcategory_id', label='TEST sub')
        page.click('button:has-text("+ Add a meaning")'); page.fill('#wb-definitions-0-definition', 'TEST meaning one')
        page.click('button:has-text("+ Add a translation")')
        check('translation: language-name field hidden for English', page.locator('#wb-translations-0-language_name').count() == 0)
        page.select_option('#wb-translations-0-language', 'other')
        check('translation: language-name field appears for "Other language"', page.locator('#wb-translations-0-language_name').count() == 1)
        page.fill('#wb-translations-0-text', 'TEST text')
        page.click('button:has-text("Create draft word")'); page.wait_for_selector('.notice.error', timeout=3000)
        check('translation: "Other" without a language name is refused on screen', 'Language name' in page.inner_text('.notice.error') and not calls('admin_create_word'))
        page.fill('#wb-translations-0-language_name', 'TESTlang')
        page.click('button:has-text("+ Add an origin")'); page.select_option('#wb-linguistic_origins-0-influence', 'other')
        check('origin: "Other" shows the name field', page.locator('#wb-linguistic_origins-0-other_language_name').count() == 1)
        page.select_option('#wb-linguistic_origins-0-influence', 'english')
        check('origin: English is offered and needs no name', page.locator('#wb-linguistic_origins-0-other_language_name').count() == 0)
        page.click('button:has-text("+ Add a regional variant")')
        page.select_option('#wb-regional_variations-0-region-id', label='Sfax')
        check('region: choosing a governorate fills its name as the label (editable)', page.input_value('#wb-regional_variations-0-region') == 'Sfax')
        page.fill('#wb-regional_variations-0-form', 'tfakeform')
        page.click('button:has-text("+ Add a meaning")')   # blank second row: must be dropped, not saved
        page.click('button:has-text("Create draft word")'); page.wait_for_selector('.wb-layout >> text=Publish word', timeout=5000)
        c = calls('admin_create_word')[-1]['p_payload']
        check('create: payload has the typed headword, class and subcategory; NO status key', c['entry']['headword'] == 'tfakeword' and c['entry']['category_id'].endswith('1')
              and c['entry']['subcategory_id'] and 'status' not in c['entry'], c['entry'])
        check('create: meaning, translation (with language name), origin, regional variant sent; blank meaning row dropped',
              len(c['definitions']) == 1 and c['definitions'][0]['definition'] == 'TEST meaning one' and c['translations'][0]['language_name'] == 'TESTlang'
              and c['linguistic_origins'][0]['influence'] == 'english' and c['regional_variations'][0]['region_id'].endswith('1') and c['regional_variations'][0]['region'] == 'Sfax', c)
        check('create: every new row carries a client-made id (so re-saving never duplicates)', all(r.get('id') for t in ('definitions', 'translations') for r in c[t]))
        eid = [e for e in S.DATA['entries'] if e['headword'] == 'tfakeword'][0]['id']
        check('create: stored as a DRAFT', row_of(eid)['status'] == 'draft')
        check('after create: the page now shows the saved word', page.input_value('#wb-headword') == 'tfakeword' and page.input_value('#wb-definitions-0-definition') == 'TEST meaning one')

        # ---- edit draft: direct save, no duplicates
        page.click('button:has-text("+ Add a related word")'); page.fill('#wb-related_terms-0-term', 'tfakesyn')
        page.select_option('#wb-related_terms-0-relation', 'antonym')
        page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")', timeout=4000)
        s = calls('admin_save_word')[-1]
        check('edit draft: saved through admin_save_word with the synonym/antonym row', s['p_entry'] == eid and s['p_payload']['related_terms'][0]['relation'] == 'antonym' and s['p_payload']['related_terms'][0]['term'] == 'tfakesyn')
        old_id = s['p_payload']['definitions'][0]['id']
        page.fill('#wb-definitions-0-definition', 'TEST meaning one edited'); page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')
        s2 = calls('admin_save_word')[-1]['p_payload']
        check('edit draft: second save re-sends the SAME row id (update, not a duplicate)', s2['definitions'][0]['id'] == old_id and len(s2['definitions']) == 1)
        page.fill('#wb-definitions-0-definition', 'TEST autosaved'); n = len(calls('admin_save_word'))
        page.wait_for_timeout(3600)
        check('autosave: an unsaved edit is saved by itself after a pause', len(calls('admin_save_word')) > n and calls('admin_save_word')[-1]['p_payload']['definitions'][0]['definition'] == 'TEST autosaved')
        page.click('fieldset:has(#wb-related_terms-0-term) button:has-text("Remove")'); page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')
        check('remove: a removed row is simply absent from the next save', calls('admin_save_word')[-1]['p_payload']['related_terms'] == [])

        # ---- link to another word (picker searches headwords, excludes the word itself)
        page.click('button:has-text("+ Link a word")'); page.fill('#wb-related_words-0-related_entry_id', 'TEST')
        page.wait_for_selector('#wb-related_words-0-related_entry_id ~ ul button', timeout=3000)
        offered = page.locator('#wb-related_words-0-related_entry_id ~ ul button').all_inner_texts()
        check('link: the picker offers other words and never the word itself', offered and not any(o.startswith('tfakeword') for o in offered), offered)
        page.click('#wb-related_words-0-related_entry_id ~ ul button >> nth=0'); page.select_option('#wb-related_words-0-relation', 'synonym')
        check('link: chosen word is shown by name', 'TEST' in page.inner_text('#wb-related_words-0-related_entry_id-name'))
        page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')
        lk = calls('admin_save_word')[-1]['p_payload']['related_words']
        check('link: saved as a relation + the other word\'s id', len(lk) == 1 and lk[0]['relation'] == 'synonym' and lk[0]['related_entry_id'] and lk[0]['id'])
        page.click('fieldset:has(#wb-related_words-0-related_entry_id) button:has-text("Remove")'); page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')

        # ---- source claim attached to one meaning
        page.click('button:has-text("+ Add a source")')
        opts = page.eval_on_selector_all('#wb-entry_source_claims-0-source_id option', 'els => els.map(e => e.textContent)')
        check('source: the source list comes from the Sources screen', len(opts) > 1, opts)
        page.select_option('#wb-entry_source_claims-0-source_id', index=1)
        page.focus('#wb-entry_source_claims-0-field')
        tl = page.eval_on_selector_all('#wb-entry_source_claims-0-field option', 'els => els.map(e => e.textContent)')
        check('source: "what it speaks about" offers the word itself and each filled-in meaning', any('headword' in t for t in tl) and any(t.startswith('Meaning 1: TEST autosaved') for t in tl), tl)
        page.select_option('#wb-entry_source_claims-0-field', label=[t for t in tl if t.startswith('Meaning 1')][0]); page.fill('#wb-entry_source_claims-0-locator', 'p. 12')
        page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')
        cl = calls('admin_save_word')[-1]['p_payload']; c0 = cl['entry_source_claims'][0]; d0 = cl['definitions'][0]
        check('source: saved as a claim on that exact meaning (table, id and field agree), with the page', c0['target_table'] == 'definitions' and c0['target_id'] == d0['id'] and c0['field'] == 'definition' and c0['locator'] == 'p. 12' and c0['support'] == 'supports', c0)
        page.click('fieldset:has(#wb-definitions-0-definition) button:has-text("Remove")'); page.click('button:has-text("Save")'); page.wait_for_selector('.notice.error', timeout=3000)
        check('source: removing a meaning that a source points to is explained on screen, nothing sent', 'removed or left blank' in page.inner_text('.notice.error'))
        page.click('fieldset:has(#wb-entry_source_claims-0-source_id) button:has-text("Remove")'); page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')
        page.click('button:has-text("+ Add a meaning")'); page.fill('#wb-definitions-0-definition', 'TEST meaning again'); page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("Saved at")')

        # ---- publish the draft word
        page.click('button:has-text("Publish word")'); page.wait_for_selector('button:has-text("Edit (start a draft revision)")', timeout=5000)
        check('publish word: status patched to published', row_of(eid)['status'] == 'published')
        check('published word: the form is read-only until a revision is started', page.is_disabled('#wb-headword') and page.locator('button:has-text("+ Add a meaning")').count() == 0)
        check('published word: no direct save button is offered', page.locator('button:has-text("Save")').count() == 0)

        # ---- revision
        page.click('button:has-text("Edit (start a draft revision)")'); page.wait_for_selector('h2:has-text("Draft revision 1")', timeout=5000)
        check('revision: started through admin_start_revision', len(calls('admin_start_revision')) == 1)
        check('revision: fields are editable now and a clear notice says visitors keep the current version', not page.is_disabled('#wb-headword') and 'Visitors still see the published version' in page.inner_text('.wb-layout'))
        n_direct = len(calls('admin_save_word'))
        page.fill('#wb-headword', 'tfakeword2'); page.click('button:has-text("Save")'); page.wait_for_selector('.wb-status:has-text("draft revision")', timeout=4000)
        check('revision: edit goes to admin_save_revision, never to admin_save_word or the entries table', calls('admin_save_revision')[-1]['p_payload']['entry']['headword'] == 'tfakeword2'
              and len(calls('admin_save_word')) == n_direct and row_of(eid)['headword'] == 'tfakeword')
        check('revision: the PUBLIC word is unchanged while the draft exists', row_of(eid)['headword'] == 'tfakeword' and row_of(eid)['status'] == 'published')
        page.click('button:has-text("+ Add a meaning")'); page.fill('#wb-definitions-1-definition', 'TEST new sense')
        page.click('button:has-text("Review changes")'); page.wait_for_selector('.wb-diff', timeout=4000)
        d = page.inner_text('.wb-diff')
        check('review: lists the headword change and the added meaning in plain words', 'Headword: tfakeword → tfakeword2' in d and 'Meanings — added: TEST new sense' in d, d)
        page.click('button:has-text("Check it can be published")'); page.wait_for_selector('.notice.ok', timeout=4000)
        check('check: dry run only (nothing published)', calls('admin_publish_revision')[-1]['p_dry_run'] is True and row_of(eid)['headword'] == 'tfakeword')
        page.fill('#wb-pubnote', 'TEST note'); page.click('button:has-text("Publish revision")'); page.wait_for_selector('button:has-text("Edit (start a draft revision)")', timeout=5000)
        pub = calls('admin_publish_revision')[-1]
        check('publish revision: explicit call with the note, not a dry run; public word now changed', pub['p_dry_run'] is False and pub['p_note'] == 'TEST note' and row_of(eid)['headword'] == 'tfakeword2')

        # ---- discard and stale
        page.click('button:has-text("Edit (start a draft revision)")'); page.wait_for_selector('h2:has-text("Draft revision 1")')
        page.fill('#wb-headword', 'tfakeword3'); page.click('button:has-text("Discard draft")'); page.wait_for_selector('button:has-text("Edit (start a draft revision)")', timeout=5000)
        check('discard: draft thrown away, public word untouched', len(calls('admin_discard_revision')) == 1 and row_of(eid)['headword'] == 'tfakeword2')
        STALE['on'] = True
        page.click('button:has-text("Edit (start a draft revision)")'); page.wait_for_selector('h2:has-text("Draft revision 1")')
        check('stale: warning shown and Publish revision is disabled', 'cannot be published' in page.inner_text('.wb-layout') and page.is_disabled('button:has-text("Publish revision")'))
        STALE['on'] = False

        # ---- unpublish, featured, delete
        page.reload(); page.wait_for_selector('#wb-headword')
        page.check('#wb-featured'); page.wait_for_timeout(300)
        check('featured: a direct switch on the word', row_of(eid).get('is_featured') is True)
        page.click('button:has-text("Unpublish")'); page.wait_for_selector('button:has-text("Publish word")', timeout=5000)
        check('unpublish: status patched, nothing deleted', row_of(eid)['status'] == 'unpublished')

        # ---- layout / accessibility
        page.screenshot(path=f'{S.OUT}/wordbuilder-desktop.png', full_page=True)
        unlabeled = page.evaluate("""() => [...document.querySelectorAll('#app input:not([type=hidden]), #app select, #app textarea')]
          .filter(e => !(e.getAttribute('aria-label') || (e.id && document.querySelector('label[for="' + e.id + '"]')) || e.closest('label'))).map(e => e.id || e.outerHTML.slice(0, 60))""")
        check('no stray "null" text anywhere in the editor', 'null' not in page.inner_text('.wordbuilder').lower().split())
        check('a11y: every input has a label', not unlabeled, unlabeled)
        page.set_viewport_size({'width': 390, 'height': 800}); page.wait_for_timeout(200)
        check('mobile: no horizontal scrolling on the Word Builder', page.evaluate('document.documentElement.scrollWidth <= window.innerWidth + 1'))
        page.screenshot(path=f'{S.OUT}/wordbuilder-mobile.png', full_page=True)
        check('csp: no violations', not csp, csp[:2]); check('js: no uncaught errors', not errors, errors[:3])
        browser.close()
    httpd.shutdown()
    failed = [r for r in S.results if not r[1]]
    print(f'\n{len(S.results) - len(failed)} passed, {len(failed)} failed'); sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
