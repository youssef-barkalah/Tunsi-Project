-- =============================================================================
-- 0007  Orthography v0.3 entered as written (working draft, NOT a finalized standard)
--
-- Source: docs/orthography/TUNSI_ORTHOGRAPHY_v0.3_supplied_as_file.md (the file supplied by the owner on
-- 2026-12-19; wording follows that file) and docs/orthography/DECISIONS.md.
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
  ('a', 'A', 'vowel', '{}', 'Vowel. Exact value and usage require documentation.', 'proposed', 'draft', 10),
  ('b', 'B', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 20),
  ('d', 'D', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 30),
  ('e', 'E', 'vowel', '{}', 'Vowel. Exact value and usage require documentation.', 'proposed', 'draft', 40),
  ('f', 'F', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 50),
  ('g', 'G', 'consonant', '{g}', 'Hard /g/, as in English “good”.', 'established', 'draft', 60),
  ('h', 'H', 'consonant', '{}', 'Consonant. Exact value and distinction from Ħ require confirmation. H and Ħ must not be treated as interchangeable unless an approved rule explicitly defines their relationship.', 'proposed', 'draft', 70),
  ('ħ', 'Ħ', 'consonant', '{}', 'Special consonant. Exact scope and sound assignment remain unresolved in this draft. An earlier proposal considered using Ħ for both ح and خ; this is not treated as a finalized rule. The project owner must confirm whether Ħ represents one sound, more than one sound, or a context-dependent distinction. Do not merge or separate these sounds by assumption.', 'unresolved', 'draft', 80),
  ('i', 'I', 'vowel', '{}', 'Vowel. Exact value and usage require documentation.', 'proposed', 'draft', 90),
  ('j', 'J', 'consonant', '{ʒ}', '/ʒ/.', 'established', 'draft', 100),
  ('k', 'K', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 110),
  ('l', 'L', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 120),
  ('m', 'M', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 130),
  ('n', 'N', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 140),
  ('q', 'Q', 'consonant', '{q}', '/q/, representing ق.', 'established', 'draft', 150),
  ('r', 'R', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 160),
  ('s', 'S', 'consonant', '{s}', '/s/, representing س. A different letter from Ṣ.', 'established', 'draft', 170),
  ('ṣ', 'Ṣ', 'consonant', '{sˤ}', 'Emphatic /sˤ/, representing ص. A different letter from S.', 'established', 'draft', 180),
  ('t', 'T', 'consonant', '{t}', '/t/, representing ت. A different letter from Ț.', 'established', 'draft', 190),
  ('ț', 'Ț', 'consonant', '{tˤ}', 'Emphatic /tˤ/, representing ط. A different letter from T.', 'established', 'draft', 200),
  ('u', 'U', 'vowel', '{u}', '/u/. Used instead of the French-style digraph ou for native Tunsi writing.', 'established', 'draft', 210),
  ('w', 'W', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 220),
  ('x', 'X', 'consonant', '{ʃ}', '/ʃ/, representing ش.', 'established', 'draft', 230),
  ('y', 'Y', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 240),
  ('z', 'Z', 'consonant', '{}', 'Consonant. Exact phonetic value is not specified in this draft.', 'proposed', 'draft', 250),
  ('ğ', 'Ğ', 'consonant', '{ɣ}', '/ɣ/, representing غ. Proposed; approval status must be confirmed.', 'proposed', 'draft', 260),
  ('ɛ', 'Ɛ', 'consonant', '{ʕ}', '/ʕ/, representing ع. Proposed; approval status must be confirmed.', 'proposed', 'draft', 270),
  ('c', 'C', 'auxiliary', '{}', 'Auxiliary letter, not a member of the native 27-letter core alphabet. Reserved for French-origin vocabulary and expressions; not used as a native core-alphabet letter. Its permitted contexts, pronunciation conventions and spelling behaviour still require a more detailed specification. Must remain distinguishable from the core alphabet.', 'partially_established', 'draft', 1000)
on conflict (glyph) do nothing;

with r(category, title, body, resolution, sort_order) as (values
  ('other', 'Status of this orthography',
   $b$This is a working document, not a finalized linguistic standard. A rule must not be treated as official merely because it appears in a proposal. Unconfirmed decisions must remain explicitly marked as proposed, provisional, or unresolved until approved by the project owner. Any change to the alphabet, a letter's sound assignment, or a spelling rule must be reviewed, documented, and reflected in the version history.$b$,
   'provisional', 5),
  ('spelling', 'U instead of OU',
   $b$U represents the vowel /u/. For native Tunsi writing, U is used instead of the French-style combination OU. The use of U as a single letter should be maintained consistently in native Tunsi spelling.$b$,
   'established', 10),
  ('spelling', 'S and Ṣ, T and Ț are distinct letters',
   $b$S = /s/ and Ṣ = /sˤ/; T = /t/ and Ț = /tˤ/. These are meaningful spelling distinctions and four distinct letters and sounds. They must not be collapsed during text entry, database storage, search, sorting, or export. Confirmed by the project owner on 2026-12-18.$b$,
   'established', 20),
  ('loanwords', 'Auxiliary letter C',
   $b$C is an auxiliary letter, not a member of the native 27-letter core alphabet. It is reserved for French-origin vocabulary and expressions and is not used as a native core-alphabet letter. Its permitted contexts, pronunciation conventions, and spelling behaviour, including its precise scope in French-origin vocabulary, still require a more detailed specification. Its auxiliary status must remain distinguishable from the core alphabet in documentation and any alphabet-selection interface.$b$,
   'partially_established', 30),
  ('spelling', 'Ħ (unresolved)',
   $b$The exact function and phonetic scope of Ħ require confirmation. An earlier proposal considered using Ħ for both ح and خ, but this is not treated as a finalized rule. The project owner must confirm whether Ħ represents one sound, more than one sound, or a context-dependent distinction. Until then, do not merge or separate these sounds by assumption. H and Ħ must not be treated as interchangeable unless an approved rule explicitly defines their relationship.$b$,
   'unresolved', 40),
  ('spelling', 'Initial vowels and glottal behaviour (unresolved)',
   $b$Previous discussions considered different spellings for initial vowels and their relationship with glottal behaviour. The exact rules remain unresolved. Do not assign special meanings to initial A, E, or I, or introduce a glottal spelling convention, without an approved rule.$b$,
   'unresolved', 50),
  ('pronunciation', 'Vowel inventory and length (unresolved)',
   $b$The complete vowel inventory requires confirmation, including the full set of short vowels, the full set of long vowels, whether vowel length is represented in spelling, and any permitted vowel combinations or sequences. Do not invent vowel-length marks, doubled vowels, or additional vowel combinations.$b$,
   'unresolved', 60),
  ('spelling', 'Other Arabic-derived consonants (unresolved)',
   $b$The representation of sounds such as ذ and ض, among others, requires further discussion. Do not assign new letters or reuse existing letters for these sounds without explicit approval. Their treatment must be documented individually once decided.$b$,
   'unresolved', 70),
  ('gemination', 'Gemination (provisional)',
   $b$Consonant doubling has been considered as a possible way to represent gemination. The exact spelling convention, phonological scope, and treatment of word boundaries remain provisional. Do not apply a universal doubling rule until it has been approved.$b$,
   'provisional', 80),
  ('other', 'Unspecified letter values (unresolved)',
   $b$Several letters are listed in the core alphabet without a complete phonetic description in this draft. Their inclusion in the alphabet does not authorize an editor or developer to guess their exact pronunciation. Their values should be documented after confirmation.$b$,
   'unresolved', 90)
)
insert into public.orthography_rules (category, title, body, resolution, status, sort_order)
select r.category, r.title, r.body, r.resolution::public.resolution_status, 'draft', r.sort_order
from r
where not exists (select 1 from public.orthography_rules o where o.title = r.title);
