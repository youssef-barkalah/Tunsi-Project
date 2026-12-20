// Spelling helpers. They NEVER change a letter on their own.
//  - nfc():          one standard Unicode form, so "s" + combining dot below and the single
//                    character "ṣ" are the same text. It never merges different letters.
//  - checkSpelling(): returns WARNINGS about characters that are not in the alphabet the
//                    administrator has entered (look-alikes such as Ţ for Ț are named, never
//                    converted). The allowed set comes from the database, not from this file.
// This file is pure (no DOM, no network) so it can be unit-tested in Node.

export const nfc = (s) => String(s ?? '').normalize('NFC');
/** True when saving will rewrite the text into standard form (a letter typed as base + separate mark). */
export const changesUnderNfc = (s) => String(s ?? '') !== nfc(s);

// Look-alikes people commonly type by mistake. Hints only; nothing is converted.
const LOOKALIKE_HINTS = {
  '\u0162': 'looks like Ț (T with comma below, U+021A) but is T with cedilla',
  '\u0163': 'looks like ț (t with comma below, U+021B) but is t with cedilla',
  '\u1E6C': 'looks like Ț but is T with dot below',
  '\u1E6D': 'looks like ț but is t with dot below',
  '\u0295': 'is the IPA letter ʕ; the project letter is Ɛ/ɛ (open E)',
  '\u03B5': 'is Greek epsilon; the project letter is Ɛ/ɛ (open E)',
  '\u0395': 'is Greek Epsilon; the project letter is Ɛ (open E)',
  '\u0263': 'is the IPA letter ɣ; the project letter is Ğ/ğ',
};

const hex = (c) => 'U+' + c.codePointAt(0).toString(16).toUpperCase().padStart(4, '0');

/**
 * @param {string} text
 * @param {Set<string>|null} allowed letters (both cases) from the database; null = unknown, no check.
 * @returns {{char:string, code:string, message:string}[]}
 */
export function checkSpelling(text, allowed) {
  if (!allowed || !allowed.size) return [];
  const out = []; const seen = new Set();
  for (const ch of nfc(text)) {
    if (seen.has(ch)) continue;
    // Only letters and marks are checked; digits, spaces, hyphens, apostrophes, punctuation are fine.
    if (!/[\p{L}\p{M}]/u.test(ch) || allowed.has(ch)) continue;
    seen.add(ch);
    const hint = LOOKALIKE_HINTS[ch];
    out.push({ char: ch, code: hex(ch),
      message: '“' + ch + '” (' + hex(ch) + ') is not in the current alphabet' + (hint ? ' and ' + hint : '') + '. It was kept exactly as typed.' });
  }
  return out;
}

/** Builds the allowed-letter set from orthography_letters rows ({glyph, uppercase}), both cases. */
export function allowedFromLetters(rows) {
  const set = new Set();
  for (const r of rows || []) for (const g of [r.glyph, r.uppercase]) if (g) for (const ch of nfc(g)) set.add(ch);
  return set;
}
