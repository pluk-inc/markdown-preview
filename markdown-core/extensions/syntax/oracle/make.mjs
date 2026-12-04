// Makes the expected colors of the syntax extension: for each input, the
// runs of color roles that the web page shows for it.
//
//   node markdown-core/extensions/syntax/oracle/make.mjs <upstream repository> [language ...]
//
// With no language, it makes the files that `expected/` has again; a
// language with no file there (a new one) is named.
//
// The inputs are the tests of the upstream repository of the highlighter
// that the web view ships (`test/markup/<language>/*.txt` and
// `test/detect/<language>/default.txt`), at the version of the vendored
// build, and the texts of `samples/<language>/*.txt` beside this file
// (cases of our own: the edges that the upstream has no test for). Each is highlighted by that vendored build, as the app calls it
// (`CodeHighlighter.highlight`: `ignoreIllegals`, and the options of a shell
// command for bash), and the spans are resolved to colors with the rules
// of the app's style sheet (`MarkdownHTML.highlightThemeCSS`), which this
// file reads from the Swift source. So a run is what a reader sees: a
// range of bytes of the UTF-8 source, a role (one of the code colors),
// and flags for italic, bold, and the background of an added or a deleted
// line. Text in the plain color with no flag has no run.
//
// Writes `expected/<language>.json`. The extension's tests compare its
// runs with these. Writes `expected/rules.json` too: the rules of the
// style sheet as this file read them, which a test compares with the
// table of the extension (`RULES` in `theme.odin`), and the text of the
// style sheet that they are from, which the test compares with the Swift
// source: after a change of the style sheet, this program runs again.
import fs from 'node:fs';
import path from 'node:path';
import { here, highlighter, sheet, rules, expected, hostText, filesOf, fileText } from './lib.mjs';

const [upstream, ...only] = process.argv.slice(2);
if (!upstream) {
  console.error('usage: make.mjs <upstream repository> [language ...]');
  process.exit(2);
}

fs.mkdirSync(path.join(here, 'expected'), { recursive: true });
// The rules for the test of the extension's table: the classes with no
// prefix of the highlighter, and without the rule of the block itself
// (the plain color of all the text), which no span has.
const bare = (names) => names.map((name) => name.replace(/^[a-z]+-(?=[a-z])/, (prefix) => (prefix === 'hljs-' ? '' : prefix)));
fs.writeFileSync(path.join(here, 'expected', 'rules.json'), JSON.stringify({
  sheet,
  rules: rules.filter((rule) => rule.chain[rule.chain.length - 1].join() !== 'hljs').map((rule) => ({
    above: rule.chain.length === 2 ? bare(rule.chain[0]) : [],
    own: bare(rule.chain[rule.chain.length - 1]),
    role: rule.set.role ?? -1,
    flags: rule.set.flags ?? 0,
  })),
}, null, 1).replace(/\[\n\s+("[^\]]*")\n\s+\]/g, (all, names) => `[${names.replace(/\s+/g, ' ')}]`) + '\n');

// The build of the web page has more languages than the extension: with
// no name, only the languages that have a file are made again.
const made = fs.readdirSync(path.join(here, 'expected'))
  .filter((name) => name.endsWith('.json') && name !== 'rules.json').map((name) => name.slice(0, -'.json'.length));
const languages = (only.length ? only : made).sort();
for (const language of languages) {
  if (!highlighter.getLanguage(language)) throw new Error(`the build has no language ${language}`);
  const cases = filesOf(upstream, language).map(([name, file]) => {
    const source = hostText(fs.readFileSync(file, 'utf8'));
    return { name, source, runs: expected(language, source) };
  });
  fs.writeFileSync(path.join(here, 'expected', `${language}.json`), fileText(cases));
  console.log(`${language}: ${cases.length} cases, ${cases.reduce((n, c) => n + c.runs.length, 0)} runs`);
}
