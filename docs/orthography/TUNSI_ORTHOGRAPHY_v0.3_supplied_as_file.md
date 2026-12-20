# Tunsi Orthography Guide

**Project:** Tunsi Project  
**Language:** Tunsi (Tunisian Arabic)  
**Document version:** 0.3  
**Status:** Working Draft — Not Finalized  
**Writing system:** Latin-based

---

## 1. Purpose and scope

This document describes the proposed Latin-based writing system used by Tunsi Project.

Its purpose is to provide a consistent reference for the alphabet, letter assignments, spelling conventions, unresolved questions, and digital handling of Tunsi text.

This is a working document, not a finalized linguistic standard. A rule must not be treated as official merely because it appears in a proposal. Unconfirmed decisions must remain explicitly marked as proposed, provisional, or unresolved until approved by the project owner.

## 2. Core alphabet

The current proposed core alphabet contains **27 letters**:

**Uppercase**

```text
A B D E F G H Ħ I J K L M N Q R S Ṣ T Ț U W X Y Z Ğ Ɛ
```

**Lowercase**

```text
a b d e f g h ħ i j k l m n q r s ṣ t ț u w x y z ğ ɛ
```

The alphabet above is reproduced in the project's current proposed order. The letters Ğ and Ɛ are included in the 27-letter inventory; their sound assignments are currently proposals rather than finalized decisions.

### 2.1 Letter inventory and sound assignments

| Letter | Current assignment | Status / notes |
|---|---|---|
| A a | Vowel | Exact value and usage require documentation. |
| B b | Consonant | Exact phonetic value is not specified in this draft. |
| D d | Consonant | Exact phonetic value is not specified in this draft. |
| E e | Vowel | Exact value and usage require documentation. |
| F f | Consonant | Exact phonetic value is not specified in this draft. |
| G g | Hard /g/, as in English “good” | Established. |
| H h | Consonant | Exact value and distinction from Ħ require confirmation. |
| Ħ ħ | Special consonant | Exact scope and sound assignment remain unresolved in this draft. |
| I i | Vowel | Exact value and usage require documentation. |
| J j | /ʒ/ | Established. |
| K k | Consonant | Exact phonetic value is not specified in this draft. |
| L l | Consonant | Exact phonetic value is not specified in this draft. |
| M m | Consonant | Exact phonetic value is not specified in this draft. |
| N n | Consonant | Exact phonetic value is not specified in this draft. |
| Q q | /q/, representing ق | Established. |
| R r | Consonant | Exact phonetic value is not specified in this draft. |
| S s | /s/, representing س | Established. |
| Ṣ ṣ | /sˤ/, representing ص | Established. |
| T t | /t/, representing ت | Established. |
| Ț ț | /tˤ/, representing ط | Established. |
| U u | /u/ | Established. Used instead of the French-style digraph **ou** for native Tunsi writing. |
| W w | Consonant | Exact phonetic value is not specified in this draft. |
| X x | /ʃ/, representing ش | Established. |
| Y y | Consonant | Exact phonetic value is not specified in this draft. |
| Z z | Consonant | Exact phonetic value is not specified in this draft. |
| Ğ ğ | /ɣ/, representing غ | Proposed; approval status must be confirmed. |
| Ɛ ɛ | /ʕ/, representing ع | Proposed; approval status must be confirmed. |

**Important:** This table records only the sound assignments currently stated in the project material. It does not infer or invent values for letters whose exact assignments have not yet been documented. The word “consonant” or “vowel” is a broad classification, not a complete phonetic specification.

### 2.2 Important distinctions

The writing system distinguishes the following letters:

- **S s** and **Ṣ ṣ** are different letters: /s/ versus emphatic /sˤ/.
- **T t** and **Ț ț** are different letters: /t/ versus emphatic /tˤ/.
- **H h** and **Ħ ħ** must not be treated as interchangeable unless an approved rule explicitly defines their relationship.
- **Ğ ğ** and **Ɛ ɛ** are separate characters with their own proposed sound assignments.

These distinctions must be preserved in spelling, storage, display, and search. A search system must not silently turn a letter with a diacritic into its unmarked counterpart.

## 3. Auxiliary letter

### C c

**C** is an auxiliary letter, not a member of the native 27-letter core alphabet.

Current project convention:

- C is reserved for French-origin vocabulary and expressions.
- C is not used as a native core-alphabet letter.
- Its permitted contexts, pronunciation conventions, and spelling behaviour still require a more detailed specification.

The auxiliary status of C must remain distinguishable from the core alphabet in documentation and any alphabet-selection interface.

## 4. Established orthographic decisions

This section records decisions explicitly identified as established in the current project material.

### 4.1 U u

U represents the vowel /u/.

For native Tunsi writing, **U** is used instead of the French-style combination **OU**. The use of U as a single letter should be maintained consistently in native Tunsi spelling.

### 4.2 G g

G represents the hard /g/ sound, as in the English word “good”.

### 4.3 J j

J represents /ʒ/.

### 4.4 X x

X represents /ʃ/, the sound associated with the Arabic letter ش.

### 4.5 Q q

Q represents /q/, the sound associated with the Arabic letter ق.

### 4.6 Emphatic consonants

The system distinguishes:

- **S s** = /s/; **Ṣ ṣ** = /sˤ/.
- **T t** = /t/; **Ț ț** = /tˤ/.

These are meaningful spelling distinctions. They must not be collapsed during text entry, database storage, search, sorting, or export.

### 4.7 Proposed assignments for Ğ and Ɛ

The current proposals are:

- **Ğ ğ** for /ɣ/, associated with غ.
- **Ɛ ɛ** for /ʕ/, associated with ع.

They are included in the proposed core alphabet, but this document does not upgrade them to finalized assignments. Their approval status should be explicitly confirmed before they are described as established rules.

## 5. Provisional and unresolved topics

The following topics are not finalized. Implementations and reference materials must not invent rules for them.

### 5.1 Ħ ħ

The exact function and phonetic scope of Ħ require confirmation.

An earlier proposal considered using Ħ for both ح and خ. This draft does not treat that proposal as a finalized rule. The project owner must confirm whether Ħ represents one sound, more than one sound, or a context-dependent distinction.

Until that decision is approved, do not merge or separate these sounds by assumption.

### 5.2 Initial vowels and glottal behaviour

Previous discussions considered different spellings for initial vowels and their relationship with glottal behaviour.

The exact rules remain unresolved. Do not assign special meanings to initial A, E, or I, or introduce a glottal spelling convention, without an approved rule.

### 5.3 Vowel inventory and length

The complete vowel inventory requires confirmation, including:

- the full set of short vowels;
- the full set of long vowels;
- whether vowel length is represented in spelling;
- any permitted vowel combinations or sequences.

Do not invent vowel-length marks, doubled vowels, or additional vowel combinations.

### 5.4 Other Arabic-derived consonants

The representation of sounds such as ذ and ض, among others, requires further discussion.

Do not assign new letters or reuse existing letters for these sounds without explicit approval. Their treatment must be documented individually once decided.

### 5.5 Gemination

Consonant doubling has been considered as a possible way to represent gemination.

The exact spelling convention, phonological scope, and treatment of word boundaries remain provisional. Do not apply a universal doubling rule until it has been approved.

### 5.6 Unspecified letter values

Several letters are listed in the core alphabet without a complete phonetic description in this draft. Their inclusion in the alphabet does not authorize an editor or developer to guess their exact pronunciation. Their values should be documented after confirmation.

## 6. Writing-system principles

1. The primary writing system is Latin-based.
2. The language name used by the project is **Tunsi**.
3. The 27-letter core alphabet must remain distinguishable from auxiliary C.
4. Special characters and their diacritics must be preserved accurately.
5. S/Ṣ and T/Ț are distinct letters and must remain distinct.
6. Alternative regional spellings may be documented rather than discarded.
7. Unconfirmed linguistic information must never be presented as established fact.
8. Every finalized rule should have a documented explanation and version history.
9. Changes to the alphabet or spelling rules require explicit approval from the project owner.

## 7. Digital and technical requirements

The Tunsi Project platform, database, keyboard, search, and export features should meet the following requirements.

### 7.1 Character support

- Support every core letter, including **Ṣ ṣ, Ț ț, Ħ ħ, Ğ ğ, and Ɛ ɛ**.
- Support auxiliary **C c**.
- Preserve uppercase and lowercase forms.
- Use UTF-8 encoding throughout the platform.

### 7.2 Unicode normalization

- Normalize stored and processed text consistently, preferably using **Unicode NFC**.
- Use the intended precomposed characters where available.
- Do not confuse visually similar but technically different characters.

In particular:

| Intended letter | Unicode code point | Do not silently substitute |
|---|---|---|
| Ṣ ṣ | U+1E62 / U+1E63 | S s, or Ṭ/other dotted letters |
| Ț ț | U+021A / U+021B | T t, Ţ ţ (U+0162/U+0163), or Ṭ ṭ (U+1E6C/U+1E6D) |
| Ħ ħ | U+0126 / U+0127 | H h |
| Ğ ğ | U+011E / U+011F | G g |
| Ɛ ɛ | U+0190 / U+025B | E e |

The exact code points above identify the intended Unicode characters; they are not interchangeable merely because some fonts make them look similar.

### 7.3 Display and text direction

- Display Tunsi text left-to-right.
- Use a bundled or otherwise reliably available font that supports all required characters.
- Preserve the original spelling when displaying dictionary entries.
- Check that letters render correctly on desktop and mobile devices.

### 7.4 Search and sorting

- Search must support the exact characters used in Tunsi entries.
- Search must not silently remove meaningful diacritics or merge distinct letters.
- Any optional relaxed-search behaviour must be explicitly designed and must not replace exact search.
- Sorting must use a documented project alphabet order rather than relying on an assumed system or language default.

### 7.5 Data integrity

- Saving, editing, importing, searching, and exporting must preserve the original characters.
- Tests should cover uppercase and lowercase forms, NFC normalization, and visually similar Unicode characters.
- Database migrations and application updates must not silently rewrite established spellings.

## 8. Approval and decision register

| Topic | Current status |
|---|---|
| 27-letter core alphabet and listed order | Working proposal |
| Auxiliary C for French-origin vocabulary and expressions | Partially established; detailed conventions unresolved |
| G = /g/ | Established |
| J = /ʒ/ | Established |
| X = /ʃ/ | Established |
| Q = /q/ | Established |
| U = /u/ | Established |
| S = /s/ | Established |
| Ṣ = /sˤ/ | Established |
| T = /t/ | Established |
| Ț = /tˤ/ | Established |
| Ğ = /ɣ/ | Proposed |
| Ɛ = /ʕ/ | Proposed |
| Ħ usage | Unresolved |
| Exact values of other incompletely documented letters | Require documentation or confirmation |
| Complete vowel inventory and vowel length | Unresolved |
| Initial-vowel and glottal rules | Unresolved |
| Representation of ذ, ض, and other sounds | Unresolved |
| Gemination | Provisional |
| Unicode, font, search, and storage requirements | Technical requirements to implement and test |

## 9. Version history

### Version 0.3 — Working Draft

- Consolidated the current proposed Latin-based alphabet.
- Listed all 27 proposed core letters, including Ğ and Ɛ.
- Documented the auxiliary status of C.
- Recorded established sound assignments separately from proposals and unresolved topics.
- Clarified the distinction between S/Ṣ and T/Ț.
- Added digital implementation and Unicode requirements.
- Identified unresolved linguistic questions without inventing answers.

---

## 10. Final status

This document is a working reference, not a finalized linguistic standard.

The alphabet and rules must not be treated as fully approved until the project owner explicitly confirms them. Any change to the alphabet, a letter's sound assignment, or a spelling rule must be reviewed, documented, and reflected in the version history.

**The guiding principle is accuracy: document what has been decided, label what is proposed, and leave unresolved questions open until they are approved.**
