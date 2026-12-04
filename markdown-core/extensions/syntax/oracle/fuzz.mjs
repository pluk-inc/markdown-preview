// Looks for a text that the extension colors in another way than the web
// page: random texts and broken samples of a language, each colored by
// the highlighter of the web page (as `make.mjs` does it) and by the
// extension, and the first texts that differ.
//
//   node markdown-core/extensions/syntax/oracle/fuzz.mjs <upstream repository> <language> [count] [seed] [more languages]
//
// `count` (2000) is the number of random texts; half as many broken
// samples are added. `seed` (1) starts the random numbers, so a run can
// be made again. `more languages` (with commas) adds the pieces of the
// texts of those languages: for a language that has other languages in
// it. The pieces of the random texts are the words and the signs of the
// texts of the language (the tests of the upstream repository and
// `samples/<language>`), and some that are hard for each language
// (`HARD`). The program builds `check/` and runs it on the texts; it
// ends with 1 when a text differs. The texts stay in a file of the
// temporary folder, whose path it prints.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';
import { here, highlighter, expected, hostText, filesOf, fileText } from './lib.mjs';

const [upstream, language, countText = '2000', seedText = '1', more = ''] = process.argv.slice(2);
if (!upstream || !language || !highlighter.getLanguage(language)) {
  console.error('usage: fuzz.mjs <upstream repository> <language> [count] [seed] [more languages]');
  process.exit(2);
}
const count = Number(countText);
if (!Number.isInteger(count) || count < 1) {
  console.error(`the count is a whole number above 0, not ${countText}`);
  process.exit(2);
}

// Random numbers that a seed gives again (mulberry32).
let state = Number(seedText) >>> 0;
function random() {
  state = (state + 0x6d2b79f5) >>> 0;
  let t = state;
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const below = (n) => Math.floor(random() * n);
const pick = (list) => list[below(list.length)];

// Pieces that are hard for each grammar: the marks of strings and
// comments, ends of lines, white space and letters that are not ASCII
// (two of them are the same as "s" and "k" when a pattern has no case),
// the words of the notes of a comment, and numbers.
const HARD = ['"', "'", '`', '\\', '\\"', "\\'", '\\\\', '\n', '\n', ' ', ' ', '  ', '\t', ' ', ' ', '　',
  'é', 'É', 'ß', 'ſ', 'K', 'я', '日本', '́', '//', '/*', '*/', '#', '--', '<!--', '-->', '${', '}', '{', '(', ')',
  '[', ']', '<', '>', '</', '/>', '=', ':', ';', ',', '.', '..', '...', '-', '+', '*', '/', '%', '&', '|', '!', '?', '@',
  '$', '^', '~', '_', 'TODO:', 'fixme:', ' is a so ', "it's ", 'Is. at: ', 'a', 'A', 'x1', '1x', '0', '1', '0x1F', '1.5e3',
  '.5', '1_0', '0b1', '1e', '\\\n', '\\n', '\\u{41}', '   '];

const texts = [];
const pieces = new Set(HARD);
for (const name of [language, ...more.split(',').filter(Boolean)]) {
  for (const [, file] of filesOf(upstream, name)) {
    const text = hostText(fs.readFileSync(file, 'utf8'));
    if (name === language) texts.push(text);
    if (text.length > 200000) continue;
    for (const [piece] of text.matchAll(/[\p{L}_][\p{L}\p{N}_]*|\d+|[^\s\p{L}\p{N}_]{1,3}/gu)) pieces.add(piece);
    for (const [piece] of text.matchAll(/[^\s\p{L}\p{N}_]{2}[\p{L}_]+|[\p{L}_]+[^\s\p{L}\p{N}_]{1,2}/gu)) if (random() < 0.3) pieces.add(piece);
  }
}
const alphabet = [...pieces];

// A text in which the highlighter of the web page puts the two halves of
// one character (one that is two units of UTF-16) in two spans has no
// runs of bytes: it is left out, and counted.
const cases = [];
let halves = 0;
const add = (name, text) => {
  const source = hostText(text);
  try {
    cases.push({ name, source, runs: expected(language, source) });
  } catch (error) {
    if (!/bytes of text/.test(error.message)) throw error;
    halves += 1;
  }
};
for (let i = 0; i < count; i += 1) {
  const length = pick([3, 8, 20, 50, 150]);
  // Some texts are of few pieces, which then come again and again.
  const from = random() < 0.3 ? Array.from({ length: 12 }, () => pick(alphabet)) : alphabet;
  let text = '';
  for (let n = 0; n < length; n += 1) text += random() < 0.25 ? pick(HARD) : pick(from);
  add(`random ${i}`, text);
}
for (let i = 0; i < count / 2 && texts.length > 0; i += 1) {
  const whole = pick(texts) || 'x';
  const start = below(whole.length);
  const text = [...whole.slice(start, start + pick([200, 800, 3000]))];
  for (let edits = 1 + below(20); edits > 0; edits -= 1) {
    const at = below(text.length + 1);
    const kind = random();
    if (kind < 0.4) text.splice(Math.min(at, text.length - 1), 1);
    else if (kind < 0.8) text.splice(at, 0, pick(alphabet));
    else text.splice(at, below(40));
  }
  add(`broken ${i}`, text.join(''));
}

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'syntax-fuzz-'));
const file = path.join(folder, `${language}.json`);
fs.writeFileSync(file, fileText(cases).replace('{', `{\n "language": ${JSON.stringify(language)},`));
const program = path.join(folder, 'check');
execFileSync('odin', ['build', path.join(here, 'check'), '-o:speed', `-out:${program}`], { stdio: 'inherit' });
const result = spawnSync(program, ['equal', file], { stdio: 'inherit' });
console.log(`the texts: ${file} (seed ${seedText}${halves ? `; ${halves} texts left out, a character in two spans` : ''})`);
process.exit(result.status ?? 1);
