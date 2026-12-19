-- =============================================================================
-- 0007  Orthography v0.3 entered as written (working draft, NOT a finalized standard)
--
-- Source: docs/orthography/TUNSI_ORTHOGRAPHY_v0.3.md and docs/orthography/DECISIONS.md.
-- Nothing is invented. Where the document gives no sound, ipa_values stays empty.
-- Everything is inserted as DRAFT (hidden from visitors) so the owner publishes deliberately.
--
-- Status mapping (document -> database `resolution`):
--   Established                        -> established
--   Proposed                           -> proposed
--   Working proposal / no status given -> proposed     (the 27-letter alphabet is a working proposal)
--   Partially established              -> partially_established
--   Provisional                        -> provisional
--   Unresolved                         -> unresolved
-- S = /s/ and T = /t/ are established by the owner's confirmation of 2026-12-18.
-- Sort order = alphabet order listed in v0.3 (S, Ṣ, T, Ț adjacent). Auxiliary C is placed
-- last (1000) only because its position is undecided.
--
-- Idempotent: re-running does nothing for letters/rules that already exist.
-- =============================================================================

insert into public.orthography_letters
  (glyph, uppercase, kind, ipa_values, description, resolution, status, sort_order)
values
  ('a', 'A', 'vowel',     '{}',     'Vowel — exact value to document.',                                       'proposed',    'draft',   10),
  ('b', 'B', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',   20),
  ('d', 'D', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',   30),
  ('e', 'E', 'vowel',     '{}',     'Vowel — exact value to document.',                                       'proposed',    'draft',   40),
  ('f', 'F', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',   50),
  ('g', 'G', 'consonant', '{g}',    'Hard /g/, as in English “good”.',                                        'established', 'draft',   60),
  ('h', 'H', 'consonant', '{}',     'Consonant — exact value to confirm.',                                    'proposed',    'draft',   70),
  ('ħ', 'Ħ', 'consonant', '{}',     'Special consonant — exact scope unresolved. An earlier proposal considered using it for both ح and خ, but this is not a finalized rule. Do not merge or separate these sounds without approval.', 'unresolved', 'draft', 80),
  ('i', 'I', 'vowel',     '{}',     'Vowel — exact value to document.',                                       'proposed',    'draft',   90),
  ('j', 'J', 'consonant', '{ʒ}',    '/ʒ/.',                                                                   'established', 'draft',  100),
  ('k', 'K', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  110),
  ('l', 'L', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  120),
  ('m', 'M', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  130),
  ('n', 'N', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  140),
  ('q', 'Q', 'consonant', '{q}',    '/q/, representing ق.',                                                   'established', 'draft',  150),
  ('r', 'R', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  160),
  ('s', 'S', 'consonant', '{s}',    '/s/, representing س. Distinct from Ṣ.',                                  'established', 'draft',  170),
  ('ṣ', 'Ṣ', 'consonant', '{sˤ}',   'Emphatic /sˤ/, representing ص. Distinct from S.',                        'established', 'draft',  180),
  ('t', 'T', 'consonant', '{t}',    '/t/, representing ت. Distinct from Ț.',                                  'established', 'draft',  190),
  ('ț', 'Ț', 'consonant', '{tˤ}',   'Emphatic /tˤ/, representing ط. Distinct from T.',                        'established', 'draft',  200),
  ('u', 'U', 'vowel',     '{u}',    '/u/. Used instead of the French-style combination OU in the native Tunsi writing system.', 'established', 'draft', 210),
  ('w', 'W', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  220),
  ('x', 'X', 'consonant', '{ʃ}',    '/ʃ/, representing ش.',                                                   'established', 'draft',  230),
  ('y', 'Y', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  240),
  ('z', 'Z', 'consonant', '{}',     'Consonant.',                                                             'proposed',    'draft',  250),
  ('ğ', 'Ğ', 'consonant', '{ɣ}',    '/ɣ/, representing غ. Proposed assignment, not yet established.',         'proposed',    'draft',  260),
  ('ɛ', 'Ɛ', 'consonant', '{ʕ}',    '/ʕ/, representing ع. Proposed assignment, not yet established.',         'proposed',    'draft',  270),
  ('c', 'C', 'auxiliary', '{}',     'Auxiliary letter. Not part of the native core alphabet. Reserved for French-origin vocabulary and expressions. Its exact permitted usage and spelling conventions still require documentation.', 'partially_established', 'draft', 1000)
on conflict (glyph) do nothing;

with r(category, title, body, resolution, sort_order) as (values
  ('other', 'Status of this orthography',
   $b$Tunsi Orthography Guide, document version 0.3 — Working Draft, not finalized. It defines the proposed Latin-based writing system used by Tunsi Project. Decisions that have not been confirmed remain provisional until approved. Any change to the alphabet or spelling rules requires explicit approval from the project owner.$b$,
   'provisional', 5),
  ('spelling', 'U instead of OU',
   $b$The letter U represents the /u/ vowel. U is used instead of the French-style combination OU in the native Tunsi writing system.$b$,
   'established', 10),
  ('spelling', 'S and Ṣ, T and Ț are distinct letters',
   $b$The system distinguishes S and Ṣ, and T and Ț: S = /s/, Ṣ = /sˤ/, T = /t/, Ț = /tˤ/. These are four distinct letters and sounds. The distinctions must be preserved in spelling and search unless a future approved rule specifies otherwise. Confirmed by the project owner on 2026-12-18.$b$,
   'established', 20),
  ('loanwords', 'Auxiliary letter C',
   $b$C is an auxiliary letter. It is not part of the native core alphabet. It is reserved for French-origin vocabulary and expressions. Its exact permitted usage and spelling conventions, including its precise scope in French-origin vocabulary, still require documentation.$b$,
   'partially_established', 30),
  ('spelling', 'Ħ (unresolved)',
   $b$The exact function of Ħ requires confirmation. An earlier proposal considered using it for both ح and خ, but this must not be treated as a finalized rule. Do not merge or separate these sounds without approval.$b$,
   'unresolved', 40),
  ('spelling', 'Initial vowels and glottal behaviour (unresolved)',
   $b$Previous discussions considered different spellings for initial vowels and their relationship with glottal behaviour. The exact rules remain unresolved.$b$,
   'unresolved', 50),
  ('pronunciation', 'Vowel inventory (unresolved)',
   $b$The complete vowel inventory, including short and long vowels, requires confirmation. Do not invent vowel-length conventions or additional vowel combinations.$b$,
   'unresolved', 60),
  ('spelling', 'Other Arabic-derived consonants (unresolved)',
   $b$The representation of sounds such as ذ and ض, among others, requires further discussion. Do not assign new letters or reuse existing letters without approval.$b$,
   'unresolved', 70),
  ('gemination', 'Gemination (provisional)',
   $b$Consonant doubling has been considered as a possible way to represent gemination. Its exact spelling rules and scope remain to be confirmed.$b$,
   'provisional', 80)
)
insert into public.orthography_rules (category, title, body, resolution, status, sort_order)
select r.category, r.title, r.body, r.resolution::public.resolution_status, 'draft', r.sort_order
from r
where not exists (select 1 from public.orthography_rules o where o.title = r.title);
