"""Headless-browser test of the Studio "Lists" screen (word classes, subcategories, registers, regions), mock API.
Checks what the screen sends. Who may write is enforced by the database (RLS), proven in SQL tests.
Run: python3 tests/browser/lists_test.py"""
import os, sys, threading, functools, socketserver
sys.path.insert(0, os.path.dirname(__file__))
import smoke_test as S
import admin_test as A
from playwright.sync_api import sync_playwright

S.DATA['categories'] = [{'id': 'c0000000-0000-0000-0000-000000000001', 'key': 'noun', 'name': 'Noun', 'sort_order': 10, 'is_active': True}]
S.DATA['subcategories'] = []; S.DATA['registers'] = []
S.DATA['regions'] = [{'id': 'a0000000-0000-0000-0000-000000000001', 'name': 'Sfax', 'sort_order': 10, 'is_active': True}]


def main():
    S.OFFLINE['on'] = False
    httpd = socketserver.TCPServer(('127.0.0.1', 0), functools.partial(S.Quiet, directory=S.WEB)); base = f'http://127.0.0.1:{httpd.server_address[1]}/'
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    check = S.check; errors = []
    with sync_playwright() as p:
        browser = p.chromium.launch(); ctx = browser.new_context(viewport={'width': 1280, 'height': 900}, service_workers='block'); ctx.route(S.SB + '/**', A.handle)
        page = ctx.new_page(); page.on('pageerror', lambda e: errors.append(str(e))); page.on('dialog', lambda d: d.accept())
        page.on('console', lambda m: errors.append(m.text) if m.type == 'error' and 'Failed to load resource' not in m.text else None)
        sent = lambda m, t: [b for mm, tt, b in A.LOG if mm == m and tt == t]
        page.goto(base + '#/admin'); page.click('summary:has-text("Recovery login")'); page.fill('input[type=email]', 'admin@example.invalid'); page.fill('input[type=password]', 'good-password')
        page.click('button:has-text("recovery login")'); page.wait_for_selector('.admin-nav')
        check('nav: Lists is in the administrator menu', 'Lists' in page.inner_text('.admin-nav'))
        page.goto(base + '#/admin/lists'); page.wait_for_selector('h3:has-text("Word classes (1)")')
        check('lists: existing word class shown, key cannot be edited after creation', page.locator('section[aria-label="Word classes"] input[disabled]').count() == 1)
        page.fill('section ~ div[aria-label="New word class"] >> label:has-text("Name") >> xpath=following-sibling::input', 'TEST class')
        page.click('div[aria-label="New word class"] button:has-text("Add")'); page.wait_for_timeout(400)
        check('lists: a name without a key is refused on screen (message shown), nothing sent', not sent('POST', 'categories') and 'Key is required' in page.inner_text('body'))
        page.fill('div[aria-label="New word class"] label:has-text("Key") >> xpath=following-sibling::input', 'Bad Key')
        page.click('div[aria-label="New word class"] button:has-text("Add")'); page.wait_for_timeout(300)
        check('lists: a key with capitals or spaces is refused on screen', not sent('POST', 'categories'))
        page.fill('div[aria-label="New word class"] label:has-text("Key") >> xpath=following-sibling::input', 'test_class')
        page.click('div[aria-label="New word class"] button:has-text("Add")'); page.wait_for_selector('h3:has-text("Word classes (2)")', timeout=4000)
        b = sent('POST', 'categories')[-1][0]
        check('lists: new word class sent with name, key, order, active', b['name'] == 'TEST class' and b['key'] == 'test_class' and b['is_active'] is True and isinstance(b['sort_order'], int), b)
        page.fill('section[aria-label="Word classes"] >> nth=0 >> input[type=text] >> nth=0', 'Noun renamed'); page.click('section[aria-label="Word classes"] button:has-text("Save") >> nth=0'); page.wait_for_timeout(400)
        pt = sent('PATCH', 'categories')[-1]
        check('lists: rename sends only editable fields (never the key)', 'key' not in pt and pt['name'] == 'Noun renamed', pt)
        page.click('a.chip:has-text("Subcategories")'); page.wait_for_selector('h3:has-text("Subcategories (0)")')
        page.select_option('div[aria-label="New subcategory"] select', label='Noun renamed'); page.fill('div[aria-label="New subcategory"] label:has-text("Name") >> xpath=following-sibling::input', 'TEST sub')
        page.click('div[aria-label="New subcategory"] button:has-text("Add")'); page.wait_for_selector('h3:has-text("Subcategories (1)")', timeout=4000)
        check('lists: subcategory created under a word class', sent('POST', 'subcategories')[-1][0]['category_id'].endswith('1'))
        page.click('a.chip:has-text("Regions")'); page.wait_for_selector('h3:has-text("Regions (1)")')
        page.uncheck('section[aria-label="Regions"] input[type=checkbox]'); page.click('section[aria-label="Regions"] button:has-text("Save")'); page.wait_for_timeout(400)
        check('lists: a region can be deactivated (kept, not deleted)', sent('PATCH', 'regions')[-1]['is_active'] is False and not sent('DELETE', 'regions'))
        page.click('section[aria-label="Regions"] button:has-text("Delete")'); page.wait_for_selector('h3:has-text("Regions (0)")', timeout=4000)
        check('lists: delete asks first and is sent', bool(sent('DELETE', 'regions')))
        page.set_viewport_size({'width': 390, 'height': 800}); page.wait_for_timeout(200)
        check('mobile: no horizontal scrolling', page.evaluate('document.documentElement.scrollWidth <= window.innerWidth + 1'))
        check('js: no uncaught errors', not errors, errors[:3])
        browser.close()
    httpd.shutdown(); failed = [r for r in S.results if not r[1]]
    print(f'\n{len(S.results) - len(failed)} passed, {len(failed)} failed'); sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
