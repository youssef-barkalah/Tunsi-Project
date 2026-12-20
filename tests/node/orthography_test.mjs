// Unit tests for web/js/orthography.js (pure functions). Run: node tests/node/orthography_test.mjs
import assert from 'node:assert/strict';
import { nfc, changesUnderNfc, checkSpelling, allowedFromLetters } from '../../web/js/orthography.js';

let passed = 0;
const t = (name, fn) => { try { fn(); passed++; console.log('PASS', name); } catch (e) { console.log('FAIL', name, '\n  ', e.message); process.exitCode = 1; } };

// The v0.3 letter set, as the database would supply it (glyph + uppercase) plus auxiliary C.
const LETTERS = 'a b d e f g h ħ i j k l m n q r s ṣ t ț u w x y z ğ ɛ c'.split(' ');
const allowed = new Set(); for (const g of LETTERS) { allowed.add(g); allowed.add(g.toUpperCase()); }

t('nfc: decomposed Ṣ (s + U+0323) becomes the single character U+1E63', () => {
  assert.equal(nfc('s\u0323'), '\u1E63'); assert.equal(nfc('s\u0323').length, 1);
});
t('nfc: never merges different letters', () => {
  assert.notEqual(nfc('\u1E63'), 's'); assert.notEqual(nfc('\u021B'), 't');
  assert.notEqual(nfc('\u0127'), 'h'); assert.notEqual(nfc('\u011F'), 'g'); assert.notEqual(nfc('\u025B'), 'e');
});
t('nfc: already-normal special letters are unchanged', () => {
  const s = 'Ħ ħ Ṣ ṣ Ț ț Ğ ğ Ɛ ɛ'; assert.equal(nfc(s), s);
});
t('nfc: null/undefined become empty text', () => { assert.equal(nfc(null), ''); assert.equal(nfc(undefined), ''); });

t('check: every v0.3 letter in both cases passes with no warning', () => {
  assert.deepEqual(checkSpelling('ABDEFGHĦIJKLMNQRSṢTȚUWXYZĞƐ abdefghħijklmnqrsṣtțuwxyzğɛ c C', allowed), []);
});
t('check: digits, spaces, hyphen, apostrophe, punctuation are not flagged', () => {
  assert.deepEqual(checkSpelling("sax-sax, s'ax 12 (x)", allowed), []);
});
t('check: decomposed Ṣ is accepted (normalised before checking)', () => {
  assert.deepEqual(checkSpelling('s\u0323ax', allowed), []);
});
t('check: Ţ (cedilla) is flagged, named, and described as a look-alike of Ț', () => {
  const w = checkSpelling('\u0162ax', allowed);
  assert.equal(w.length, 1); assert.equal(w[0].code, 'U+0162'); assert.match(w[0].message, /looks like Ț/); assert.match(w[0].message, /kept exactly as typed/);
});
t('check: Ṭ (dot below) is flagged', () => { assert.equal(checkSpelling('\u1E6Cax', allowed)[0].code, 'U+1E6C'); });
t('check: IPA ʕ and Greek ε are flagged with a hint toward Ɛ', () => {
  assert.match(checkSpelling('\u0295a', allowed)[0].message, /Ɛ/);
  assert.match(checkSpelling('\u03B5a', allowed)[0].message, /Ɛ/);
});
t('check: Ḥ is flagged as not in the alphabet WITHOUT suggesting a replacement (Ħ is unresolved)', () => {
  const w = checkSpelling('\u1E24a', allowed); assert.equal(w.length, 1); assert.doesNotMatch(w[0].message, /looks like|project letter/);
});
t('check: Arabic script is flagged (Latin-first)', () => { assert.equal(checkSpelling('\u0633a', allowed).length, 1); });
t('check: each offending character is reported once', () => { assert.equal(checkSpelling('\u0162\u0162\u0162', allowed).length, 1); });
t('check: unknown alphabet (not loaded / empty) gives no warnings rather than false alarms', () => {
  assert.deepEqual(checkSpelling('\u0162ax', null), []); assert.deepEqual(checkSpelling('\u0162ax', new Set()), []);
});
t('check: the function never returns or alters the text', () => {
  const input = '\u0162ax'; checkSpelling(input, allowed); assert.equal(input, '\u0162ax');
});
t('allowedFromLetters: both cases, NFC-normalised, ignores empty values', () => {
  const set = allowedFromLetters([{ glyph: 's\u0323', uppercase: '\u1E62' }, { glyph: 'a', uppercase: null }, { glyph: '', uppercase: 'B' }]);
  assert.ok(set.has('\u1E63') && set.has('\u1E62') && set.has('a') && set.has('B')); assert.equal(set.size, 4);
});
t('changesUnderNfc: true only when text would be rewritten', () => {
  assert.equal(changesUnderNfc('s\u0323ax'), true); assert.equal(changesUnderNfc('\u1E63ax'), false); assert.equal(changesUnderNfc('sax'), false); assert.equal(changesUnderNfc(null), false);
});
console.log(passed + ' passed');
