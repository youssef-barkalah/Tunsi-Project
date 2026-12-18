#!/usr/bin/env python3
"""Fail if the website files contain real secret material.

Looks for: Supabase secret keys (sb_secret_...), database connection strings with
a password, and JWTs whose role is not 'anon'. Mentions of the words in comments
are fine. Used by .github/workflows/pages.yml and runnable locally:

    python3 scripts/check_no_secrets.py web
"""
import base64, json, os, re, sys

root = sys.argv[1] if len(sys.argv) > 1 else 'web'
problems = []
SKIP_EXT = ('.png', '.jpg', '.jpeg', '.gif', '.ico', '.webp', '.woff', '.woff2')

for dirpath, _, files in os.walk(root):
    for name in files:
        if name.lower().endswith(SKIP_EXT):
            continue
        path = os.path.join(dirpath, name)
        try:
            text = open(path, encoding='utf-8', errors='ignore').read()
        except OSError:
            continue
        if re.search(r'sb_secret_[A-Za-z0-9_\-]{16,}', text):
            problems.append(f'{path}: Supabase secret key')
        if re.search(r'postgres(?:ql)?://[^\s:@/]+:[^\s@/]+@', text):
            problems.append(f'{path}: database connection string with password')
        for tok in re.findall(r'eyJ[A-Za-z0-9_\-]{8,}\.([A-Za-z0-9_\-]{8,})\.[A-Za-z0-9_\-]{8,}', text):
            try:
                payload = json.loads(base64.urlsafe_b64decode(tok + '=' * (-len(tok) % 4)))
            except Exception:
                continue
            if payload.get('role') not in (None, 'anon'):
                problems.append(f"{path}: JWT with role '{payload.get('role')}'")

if problems:
    print('SECRET CHECK FAILED:'); [print(' -', p) for p in problems]; sys.exit(1)
print(f'Secret check passed for {root}/ (no secret keys, connection strings or privileged JWTs).')
