# Deployment guide

Everything here is free. **Never add a payment card, click "Upgrade", or start a trial** on
GitHub or Supabase. If a screen asks for payment, stop.

Legend: **[YOU]** = only you can do this. **[DONE]** = already done and verified.

Your values:

| Item | Value |
|---|---|
| GitHub repository | `https://github.com/youssef-barkalah/Tunsi-Project` |
| Site address (after step 4) | `https://youssef-barkalah.github.io/Tunsi-Project/` |
| Supabase project | `tunsi-project` (Free plan), ref `qecyohcdttgityfujrts` |
| Supabase API URL | `https://qecyohcdttgityfujrts.supabase.co` |
| Passkey relying-party ID | `youssef-barkalah.github.io` |
| Passkey allowed origin | `https://youssef-barkalah.github.io` |

## 1. Supabase database [DONE]

Migrations `0001` to `0005` are applied to `tunsi-project`, RLS is enabled on all 18 tables,
and 67 permission checks passed against it (see `TEST_REPORT.md`). `web/js/config.js` already
contains the project URL and the **publishable** key. Both are public by design.

If you ever need to rebuild the database: Supabase dashboard → SQL Editor → run the five files
in `supabase/migrations/` in numeric order.

## 2. Supabase settings [YOU]

In the Supabase dashboard for `tunsi-project`:

1. **Authentication → Sign In / Providers → User Signups:** turn **"Allow new users to sign up" OFF**.
   This is what makes registration impossible for the public. (If the toggle is labelled
   "Enable sign ups", turn that off.)
2. **Authentication → Sign In / Providers → Email:** keep Email enabled (you need it for the
   admin login). Turn **"Confirm email" off** only if you create the user with *Auto Confirm* (step 3).
3. **Authentication → URL Configuration:**
   - Site URL: `https://youssef-barkalah.github.io/Tunsi-Project/`
   - Redirect URLs: add `https://youssef-barkalah.github.io/Tunsi-Project/**`
4. **Project Settings → Database → Reset database password** (the old one was pasted in chat).
   Store the new one in a password manager. You never need to give it to anyone.
5. Leave billing alone. Check **Organization → Billing** shows the **Free** plan.

## 3. Create the one administrator [YOU]

1. **Authentication → Users → Add user → Create new user.** Enter your email and a long, unique
   password (password manager). Tick **Auto Confirm User**.
2. Copy that user's **UUID** from the Users list.
3. **SQL Editor** → paste `supabase/bootstrap/make_admin.sql.template`, replace the placeholder
   UUID with yours, and run it. It must return exactly one row.
   *(Or tell me when the user exists and I will run the insert for you; I only read the UUID, never
   your password.)*

A second administrator cannot be created: the table is a one-row singleton and has no API access.

## 4. Put the files on GitHub and turn on Pages [YOU]

1. Upload the contents of this project folder to the repository root (drag the files into
   **Add file → Upload files**, or ask me to push once the repo is attached). Do **not** upload
   anything from `backups/`. The `.github/workflows/pages.yml` file must be included (it is a
   hidden folder, so make sure it uploaded: check that `.github/workflows` exists in the repo).
2. **Settings → Pages → Build and deployment → Source: GitHub Actions.**
3. Open the **Actions** tab, choose "Deploy site to GitHub Pages" and click **Run workflow** (branch `main`). Deployment is **manual only**: pushing or merging never publishes by itself. Wait for the run to turn green.
4. Visit `https://youssef-barkalah.github.io/Tunsi-Project/`.

The workflow refuses to publish if it finds a secret key in `web/`
(`scripts/check_no_secrets.py`).

## 5. First sign-in [YOU]

1. Open the site → footer → **Administrator**.
2. Expand **Recovery login (email and password)** and sign in with the user from step 3.
3. You should see the dashboard. If you see "Not the administrator", step 3.3 was not completed.

Passkeys are optional and come later (step 6). The email/password login is your recovery path
and stays enabled.

## 6. Optional: passkeys with Face ID [YOU, experimental]

Supabase passkeys are in beta. The site only offers them after you add Supabase's browser
library, because this project has no build step and does not ship it by default.

1. **Supabase dashboard → Authentication → Passkeys:** enable passkeys; set
   Relying Party ID `youssef-barkalah.github.io`, display name `Tunsi Project`, origin
   `https://youssef-barkalah.github.io`. *Changing the ID later invalidates every passkey.*
2. On a computer with Node.js, in the project folder:
   ```
   npm install @supabase/supabase-js esbuild
   npx esbuild node_modules/@supabase/supabase-js/dist/module/index.js --bundle --format=esm --minify --outfile=web/vendor/supabase.js
   ```
   (If the path differs in the installed version, bundle whatever file `package.json` lists as
   its `module` entry.) Commit `web/vendor/supabase.js`; it contains no secrets.
3. Add `'./vendor/supabase.js'` to the `SHELL` list in `web/sw.js` and change `VERSION` to
   `tunsi-shell-v2`.
4. Sign in with the recovery login → **Account → Register a passkey on this device**. Do it on your
   iPhone in Safari, then again on a second trusted device (iPad or computer).
5. Sign out, then try **Sign in with Passkey** with Face ID.

Face ID is not confirmed until you have done step 5 on your iPhone. Until then treat it as untested.

## 7. Open it on your iPhone [YOU]

1. Safari → your site address → **Share → Add to Home Screen**.
2. Open it from the Home Screen icon. It runs full-screen like an app. No App Store involved.

## 8. Backups [YOU, regularly]

Admin → **Backup → Download full backup (JSON)**. Keep the file somewhere private (not GitHub).
Do this after every writing session and at least weekly. See `BACKUP_AND_RESTORE.md`.

## Keeping the free database awake

Supabase pauses Free projects with very low activity over 7 days (the dashboard emails a warning
about a week earlier). Visiting the site, or opening the dashboard, counts. If it pauses, click
**Resume project** in the dashboard; check the current restore window in Supabase's docs and keep
a recent backup regardless. Never upgrade to avoid this.

## Maintenance

- **Publishing changes to the site:** get the changes into `main` (push or merge), then run the workflow by hand (Actions → Deploy site to GitHub Pages → Run workflow). Nothing publishes until you do.
  When you change any shell file, bump `VERSION` in `web/sw.js` so installed apps refresh.
- **Schema changes:** add a new numbered file in `supabase/migrations/`, test with
  `bash supabase/tests/run_local.sh`, then apply it in the SQL editor.
- **Rotating keys:** Supabase → Project Settings → API Keys. If you ever paste a secret key
  anywhere public, rotate it immediately.
