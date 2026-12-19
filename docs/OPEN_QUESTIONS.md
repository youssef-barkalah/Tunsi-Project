# Open questions and unresolved items

Nothing below has been decided on your behalf.

## Waiting on you

1. **Orthography v0.3** was supplied and is entered by migration 0007 (branch `v2/phase1-orthography-foundation`,
   not yet applied live). Still open, and NOT decided by anyone but you: whether Ħ is one sound or two;
   the vowel inventory; initial vowels and glottal behaviour; ذ and ض; gemination; the scope of auxiliary C;
   H's value; whether Ğ and Ɛ become established; where C sorts. See `docs/orthography/DECISIONS.md`.
2. **Search folding.** Once the alphabet exists, decide how custom letters/diacritics should match
   in search (for example whether a typed plain letter should find its custom form). Today search is
   case-insensitive substring over headwords and alternative spellings only.
3. **Admin creation and settings** (`DEPLOYMENT.md` §2–3): sign-ups off, admin user, bootstrap SQL.
4. **Reset the database password** that was pasted into chat.
5. **Passkeys**: whether to pursue them now or stay on email + password until Supabase's beta settles.

## Decisions made by default (confirm or change)

| Decision | Default | Why |
|---|---|---|
| `verified` status | Needs at least one source claim (database trigger) | Keeps "verified" traceable; a human still judges source quality |
| Notes on a word | Private by default | Spec calls them "personal research notes" |
| Source "research notes" | Separate admin-only table | Cannot leak through the public sources endpoint |
| Definition languages | English / French | Matches the translation requirement |
| Audio | External `https://` link only | Avoids storage limits |
| Regions | Free text | No official region list was provided |
| New orthography items | Unresolved + Draft | Never publish placeholders as fact |
| Site routing | Hash URLs (`#/word/…`) | Works on GitHub Pages and inside the installed app |
| Fonts | System fonts | No external requests, zero cost |

## Known limitations (stated honestly)

- **Free-plan pausing.** Low activity for about a week pauses a Free project. Keep backups.
- **No automatic backups on Free.** Your JSON export is the backup.
- **Not tested on real devices** (iPhone, Safari). See `TEST_REPORT.md` §3.
- **Polymorphic claim targets.** `entry_source_claims.target_id` cannot be a real foreign key; a trigger
  checks it on write. Deleting an item leaves its claim showing "(deleted item)" until removed.
- **Audio is not uploaded**, only linked.
- **Admin editing is form-based per record**; there is no bulk import of words from CSV yet.
- **No MFA prompt in the login screen** (Supabase MFA can still be enabled on the account).
