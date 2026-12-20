# Orthography decision log

Two reference texts are stored **unchanged**:

- `TUNSI_ORTHOGRAPHY_v0.3.md`: the text first supplied pasted into the chat (2026-12-18).
- `TUNSI_ORTHOGRAPHY_v0.3_supplied_as_file.md`: the file supplied on 2026-12-19. **This is the current reference**; the database seed follows its wording. Both are labelled "version 0.3" but their text differs. The owner should assign a distinct version label.

The previous sentence described the first file: It is a working draft, not a finalized standard. This log records owner
decisions made *after* v0.3 without editing that file. Only the project owner can add entries.

| Date | Decision (by the project owner) | Source |
|---|---|---|
| 2026-12-18 | **Established:** S = /s/ (س), Ṣ = /sˤ/ (ص), T = /t/ (ت), Ț = /tˤ/ (ط). S ≠ Ṣ and T ≠ Ț: four distinct letters and sounds. | Chat confirmation |
| 2026-12-18 | **Sort order:** alphabet order as listed in v0.3 (`A B D E F G H Ħ I J K L M N Q R S Ṣ T Ț U W X Y Z Ğ Ɛ`). Ṣ sorts directly after S, Ț directly after T. Ğ and Ɛ sort at the end as listed. The auxiliary letter C is not part of this list; its position is not yet decided. | Chat confirmation |
| 2026-12-18 | Technical handling delegated to the developer: extra status values, an "auxiliary" letter kind, standard Unicode form (NFC) on save and search, flagging of look-alike characters. None of these changes a letter or rule. | Chat delegation |
| 2026-12-20 | Migration 0007 wording: removed the added "Confirmed by the project owner on 2026-12-18" line from the S/Ṣ, T/Ț rule, and the added phrase "including its precise scope in French-origin vocabulary" from the C rule, so rule text follows the guide. | Owner, after review of 0007 vs the guide |
| 2026-12-20 | Statuses kept: overall orthography status **provisional**; unspecified letter values **unresolved**; letters with no stated value **proposed**. Nothing is published. | Owner |
| 2026-12-20 | Search stays strict: `s` does not find `ṣ`, `t` does not find `ț`. No relaxed search for now. | Owner |
| 2026-12-20 | No conjugation model is assumed. Linguistic rules and worked examples come from the owner before the engine is built. | Owner |
| 2026-12-20 | Regions: pre-fill the 24 governorates of Tunisia; allow custom regional labels and further variants later. | Owner |

## Still provisional (not decided; do not treat as rules)

1. Whether Ħ represents one sound or two (earlier idea of using it for both ح and خ is **not** a rule).
2. The complete vowel inventory, including length. Values of A, E, I are undocumented.
3. Initial vowels and glottal behaviour.
4. Representation of ذ and ض (and other Arabic-derived consonants not yet assigned).
5. Gemination (doubling is only a candidate).
6. Scope of the auxiliary letter C in French-origin vocabulary.
7. Ğ = /ɣ/ and Ɛ = /ʕ/ are **proposed**, not established.
8. H: value to confirm.
