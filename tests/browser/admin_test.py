"""Headless-browser test of the ADMIN screens against a mock API that behaves like a
writable PostgREST. Verifies what the UI sends (payloads), not real authorization;
authorization is proven by supabase/tests/*.sql against real Postgres/Supabase.

Run:  python3 tests/browser/admin_test.py
"""
import json, os, re, sys, threading, functools, socketserver, urllib.parse, uuid, copy
sys.path.insert(0, os.path.dirname(__file__))
import smoke_test as S
from playwright.sync_api import sync_playwright

LOG = []          # (method, table, body)
SESSION = {'access_token': 'test.jwt.token', 'refresh_token': 'r', 'expires_in': 3600, 'user': {'id': 'aaaaaaaa-0000-0000-0000-000000000001', 'email': 'admin@example.invalid'}}
S.DATA.setdefault('source_private_notes', [])
for t in ('orthography_letters', 'orthography_rules', 'research_notes', 'research_note_sources', 'revision_history'):
    S.DATA.setdefault(t, [])
DEFAULTS = {'status': 'draft', 'research_status': 'needs_research', 'grammatical_info': {}, 'reliability': 'unassessed',
            'is_published': False, 'resolution': 'unresolved', 'sort_order': 0}
EXPORT = {'format': 'tunsi-archive', 'version': 1, 'exported_at': '2026-12-17T00:00:00Z',
          'counts': {'entries': 3, 'revision_history': 0}, 'tables': {'entries': [], 'revision_history': []}}


def handle(route):
    req = route.request; url = urllib.parse.urlparse(req.url)
    cors = {'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*'}
    if req.method == 'OPTIONS': return route.fulfill(status=204, headers=cors)
    j = lambda body, status=200: route.fulfill(status=status, headers=cors, content_type='application/json', body=json.dumps(body))
    if url.path == '/auth/v1/token':
        body = json.loads(req.post_data or '{}')
        LOG.append(('POST', 'auth', {'email': body.get('email')}))
        return j(SESSION) if body.get('password') == 'good-password' else j({'msg': 'Invalid login credentials'}, 400)
    if url.path.startswith('/auth/v1/logout'): return route.fulfill(status=204, headers=cors)
    if url.path.endswith('/rpc/admin_overview'):
        return j({'entries_by_status': {'published': 3, 'draft': 1}, 'entries_by_research_status': {'needs_research': 4}, 'sources': 1,
                  'sources_published': 1, 'orthography_letters': 0, 'orthography_rules': 0, 'orthography_unresolved': 0,
                  'research_notes': 0, 'revisions': 0, 'last_revision_at': None})
    if url.path.endswith('/rpc/admin_export_archive'): return j(EXPORT)
    if url.path.endswith('/rpc/admin_import_archive'):
        body = json.loads(req.post_data); LOG.append(('RPC', 'import', {'dry': body['p_dry_run'], 'mode': body['p_mode']}))
        return j({'ok': True, 'dry_run': body['p_dry_run'], 'mode': body['p_mode'],
                  'tables': {'entries': {'in_file': 1, 'already_present': 0, 'inserted': 1, 'updated': 0, 'skipped': 0}}})
    m = re.match(r'/rest/v1/([a-z_]+)$', url.path)
    if m and m.group(1) in S.DATA and req.method in ('POST', 'PATCH', 'DELETE'):
        table = m.group(1); qs = urllib.parse.parse_qs(url.query); rows = S.DATA[table]
        body = json.loads(req.post_data) if req.post_data else None
        LOG.append((req.method, table, body))
        if req.method == 'POST':
            out = []
            for r in body:
                row = {**DEFAULTS, **r}; row.setdefault('id', str(uuid.uuid4())); row.setdefault('created_at', '2026-12-17T00:00:00Z')
                row.setdefault('updated_at', '2026-12-17T00:00:00Z'); rows.append(row); out.append(row)
            return j(out, 201)
        hit = [r for r in rows if all(S.match(r, k, v[0]) for k, v in qs.items() if k not in ('on_conflict',))]
        if req.method == 'PATCH':
            for r in hit: r.update(body)
            return j(hit)
        for r in hit: rows.remove(r)
        return j(hit)
    return S.handle(route)


def main():
    S.OFFLINE['on'] = False
    handler = functools.partial(S.Quiet, directory=S.WEB)
    socketserver.TCPServer.allow_reuse_address = True
    httpd = socketserver.TCPServer(('127.0.0.1', 0), handler); base = f'http://127.0.0.1:{httpd.server_address[1]}/'
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    check = S.check; errors, csp = [], []
    with sync_playwright() as p:
        browser = p.chromium.launch()
        ctx = browser.new_context(viewport={'width': 1280, 'height': 900}, accept_downloads=True, service_workers='block')
        ctx.route(S.SB + '/**', handle)
        page = ctx.new_page()
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.on('console', lambda m: csp.append(m.text) if 'Content Security Policy' in m.text else (errors.append(m.text) if m.type == 'error' and 'Failed to load resource' not in m.text else None))
        page.on('dialog', lambda d: d.accept())

        # ---- sign in
        page.goto(base + '#/admin'); page.wait_for_selector('h1')
        page.click('summary:has-text("Recovery login")')
        page.fill('input[type=email]', 'admin@example.invalid'); page.fill('input[type=password]', 'wrong')
        page.click('button:has-text("recovery login")'); page.wait_for_selector('.notice.error', timeout=4000)
        check('login: wrong password shows an error and stays signed out', 'Invalid login' in page.inner_text('.notice.error') and page.locator('.admin-nav').count() == 0)
        page.fill('input[type=password]', 'good-password'); page.click('button:has-text("recovery login")')
        page.wait_for_selector('.admin-nav', timeout=4000)
        check('login: success shows the dashboard with all sections',
              all(t in page.inner_text('.admin-nav') for t in ['Overview', 'Entries', 'Sources', 'Orthography', 'Research', 'History', 'Backup', 'Account']))
        check('dashboard: overview counts shown', 'Published entries' in page.inner_text('#app'))
        check('login: password is not left in the page', page.locator('input[type=password]').count() == 0)
        stored = page.evaluate("JSON.stringify([sessionStorage.getItem('tunsi.session'), localStorage.getItem('tunsi.session')])")
        check('session: kept in sessionStorage by default (cleared when the tab closes)', '"test.jwt.token"' in stored.split(',null')[0] or 'test.jwt.token' in stored.split('","')[0])
        page.screenshot(path=f'{S.OUT}/admin-overview.png')

        # ---- add entry
        page.click('text=+ Add entry'); page.wait_for_selector('#f-headword')
        page.fill('#f-headword', 'TESTnewword'); page.fill('#f-part_of_speech', 'verb'); page.fill('#f-definition', 'TEST typed definition')
        page.click('button:has-text("Create draft")'); page.wait_for_selector('h2:has-text("TESTnewword")', timeout=5000)
        post = [b for m, t, b in LOG if m == 'POST' and t == 'entries'][-1][0]
        check('add entry: created as a DRAFT with the typed headword', post['headword'] == 'TESTnewword' and post['status'] == 'draft', post)
        defn = [b for m, t, b in LOG if m == 'POST' and t == 'definitions'][-1][0]
        check('add entry: definition stored as UNVERIFIED (never auto-verified)', defn['info_type'] == 'unverified' and defn['definition'] == 'TEST typed definition', defn)
        check('add entry: no research status set to verified automatically', post.get('research_status') in (None, 'needs_research'))
        eid = [r for r in S.DATA['entries'] if r['headword'] == 'TESTnewword'][0]['id']

        # ---- child records
        page.click('summary:has-text("Alternative spellings")'); page.click('details:has(summary:has-text("Alternative spellings")) >> text=+ Add')
        page.fill('details:has(summary:has-text("Alternative spellings")) #f-spelling', 'TESTvariant')
        page.fill('details:has(summary:has-text("Alternative spellings")) #f-region', 'Sousse')
        page.click('details:has(summary:has-text("Alternative spellings")) button:has-text("Add")')
        page.wait_for_selector('text=TESTvariant', timeout=5000)
        alt = [b for m, t, b in LOG if m == 'POST' and t == 'alternative_spellings'][-1][0]
        check('alternative spelling: saved against the entry with its region', alt['entry_id'] == eid and alt['spelling'] == 'TESTvariant' and alt['region'] == 'Sousse', alt)

        # ---- claim-level source
        S.DATA['sources'][0]['is_published'] = True
        page.reload(); page.wait_for_selector('h2:has-text("TESTnewword")')
        page.click('summary:has-text("Source claims")')
        page.select_option('details:has(summary:has-text("Source claims")) select >> nth=0', 'definition')
        page.wait_for_timeout(200)
        page.click('button:has-text("Attach source")'); page.wait_for_selector('summary:has-text("Source claims (1)")', timeout=5000)
        claim = [b for m, t, b in LOG if m == 'POST' and t == 'entry_source_claims'][-1][0]
        check('claim: source linked to ONE field (definition) of THIS entry', claim['field'] == 'definition' and claim['entry_id'] == eid and claim['source_id'] == S.S1, claim)

        # ---- publish / unpublish
        page.click('button:has-text("Publish")'); page.wait_for_selector('text=Publicly visible', timeout=5000)
        check('publish: status patched to published', [r for r in S.DATA['entries'] if r['id'] == eid][0]['status'] == 'published')
        page.click('button:has-text("Unpublish")'); page.wait_for_selector('text=Not public', timeout=5000)
        check('unpublish: status patched to unpublished (nothing deleted)', [r for r in S.DATA['entries'] if r['id'] == eid][0]['status'] == 'unpublished')

        # ---- sources form
        page.goto(base + '#/admin/sources/new'); page.wait_for_selector('#f-title')
        types = page.eval_on_selector_all('#f-source_type option', 'els => els.map(e => e.value)')
        check('sources: AI is not offered as a source type', not any('ai' in t.lower() for t in types) and 'book' in types, types)
        page.fill('#f-title', 'TESTbook'); page.fill('#f-url', 'https://example.invalid/book')
        page.click('button:has-text("Create source")'); page.wait_for_selector('h2:has-text("Edit source")', timeout=5000)
        src = [b for m, t, b in LOG if m == 'POST' and t == 'sources'][-1][0]
        check('sources: created UNPUBLISHED and unassessed by default', src['is_published'] is False and src['reliability'] == 'unassessed', src)

        # ---- orthography (new items unresolved + draft by default; notice explains status handling)
        page.goto(base + '#/admin/orthography'); page.wait_for_selector('h2:has-text("Orthography")')
        check('orthography admin: empty list message and status notice shown', 'Nothing entered yet' in page.inner_text('#app') and 'Only the owner changes a decision status' in page.inner_text('#app'))
        page.click('button:has-text("+ Add")'); page.wait_for_selector('#f-glyph')
        check('orthography admin: new items default to Unresolved + Draft',
              page.input_value('#f-resolution') == 'unresolved' and page.input_value('#f-status') == 'draft')
        page.fill('#f-glyph', 'TESTglyph'); page.click('form button:has-text("Add")')
        try:
            page.wait_for_selector('text=TESTglyph', timeout=5000)
        except Exception:
            print('DEBUG log tail:', LOG[-3:]); print('DEBUG toasts:', page.inner_text('#toasts')); print('DEBUG app:', page.inner_html('#app')[:1500]); print('DEBUG errors:', errors[-3:]); raise
        let = [b for m, t, b in LOG if m == 'POST' and t == 'orthography_letters'][-1][0]
        check('orthography admin: saved as unresolved draft', let['resolution'] == 'unresolved' and let['status'] == 'draft', let)

        # ---- backup
        page.goto(base + '#/admin/backup'); page.wait_for_selector('h2:has-text("Backup")')
        check('backup: warns if never backed up', 'No backup has been downloaded' in page.inner_text('#app'))
        with page.expect_download() as dl: page.click('button:has-text("Download full backup")')
        d = dl.value; path = d.path()
        check('backup: downloads a .json file with the archive format', d.suggested_filename.startswith('tunsi-backup-') and json.load(open(path))['format'] == 'tunsi-archive')
        bad = os.path.join(os.path.dirname(__file__), 'bad.json'); open(bad, 'w').write('{not json')
        page.set_input_files('input[type=file]', bad); page.click('button:has-text("Check file")'); page.wait_for_selector('text=not valid JSON', timeout=4000)
        check('restore: invalid JSON rejected client-side, nothing sent', 'not valid JSON' in page.inner_text('#app') and not any(t == 'import' for _, t, _ in LOG))
        good = os.path.join(os.path.dirname(__file__), 'good.json'); json.dump(EXPORT, open(good, 'w'))
        page.set_input_files('input[type=file]', good); page.click('button:has-text("Check file")'); page.wait_for_selector('button:has-text("Restore now")', timeout=4000)
        check('restore: first request is a DRY RUN in the safe mode', LOG[-1] == ('RPC', 'import', {'dry': True, 'mode': 'insert_only'}), LOG[-1])
        page.click('button:has-text("Restore now")'); page.wait_for_timeout(300)
        check('restore: refuses to proceed without the confirmation box', LOG[-1][2].get('dry') is True)
        page.check('input[type=checkbox]'); page.click('button:has-text("Restore now")'); page.wait_for_selector('text=Restore complete', timeout=4000)
        check('restore: real import only after explicit confirmation', LOG[-1] == ('RPC', 'import', {'dry': False, 'mode': 'insert_only'}), LOG[-1])
        os.remove(bad); os.remove(good)

        # ---- account / sign out
        page.goto(base + '#/admin/account'); page.wait_for_selector('h2:has-text("Account")')
        check('account: passkeys labelled experimental, recovery explained', 'experimental' in page.inner_text('#app').lower() and 'Recovery' in page.inner_text('#app'))
        page.click('button:has-text("Sign out") >> nth=0'); page.wait_for_selector('h1:has-text("Private admin access")', timeout=4000)
        check('sign out: back to login and session cleared', page.evaluate("sessionStorage.getItem('tunsi.session') === null && localStorage.getItem('tunsi.session') === null"))
        check('csp: no violations in admin run', not csp, csp[:2]); check('js: no uncaught errors in admin run', not errors, errors[:3])
        browser.close()
    httpd.shutdown()
    failed = [r for r in S.results if not r[1]]
    print(f'\n{len(S.results) - len(failed)} passed, {len(failed)} failed'); sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
