// Makes `classes.odin` of the syntax extension: the classes of
// characters that an expression of a grammar names (`\p{...}`), as
// ranges of characters. Each class is read from the regular expressions
// of the script engine that runs this file, with the flags of the
// grammar, so that a table has the characters that the highlighter of
// the web page matches: the flag `i` beside `u` adds the characters
// whose other case is in the class.
//
//   node markdown-core/extensions/syntax/oracle/classes.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));

// The name of a table, the expression of one character of the class,
// and what uses it.
const CLASSES = [
  ['LETTERS_NO_CASE', /^\p{L}$/iu, '`\\p{L}` with the flags `i` and `u`: the names of XML'],
  ['XID_START', /^\p{XID_Start}$/u, '`\\p{XID_Start}` with the flag `u`: the first character of a name of Python'],
  ['XID_CONTINUE', /^\p{XID_Continue}$/u, '`\\p{XID_Continue}` with the flag `u`: the next characters of a name of Python'],
];

let out = `// The classes of characters of the grammars: made by \`oracle/classes.mjs\`
// from the regular expressions of Node ${process.versions.node} (V8 ${process.versions.v8}), which has
// Unicode ${process.versions.unicode}. Do not change it by hand.
package syntax
`;
for (const [name, expression, what] of CLASSES) {
  const ranges = [];
  for (let c = 0x80; c <= 0x10ffff; c += 1) {
    if (c >= 0xd800 && c <= 0xdfff) continue;
    if (!expression.test(String.fromCodePoint(c))) continue;
    const last = ranges[ranges.length - 1];
    if (last && last[1] === c - 1) last[1] = c;
    else ranges.push([c, c]);
  }
  out += `\n// ${what}. Only the characters that are not ASCII.\n${name} := [?][2]rune {\n`;
  let line = '\t';
  for (const [from, to] of ranges) {
    const item = `{0x${from.toString(16)}, 0x${to.toString(16)}}, `;
    if (line.length + item.length > 110) {
      out += line.trimEnd() + '\n';
      line = '\t';
    }
    line += item;
  }
  out += line.trimEnd() + '\n}\n';
}
fs.writeFileSync(path.join(here, '..', 'classes.odin'), out);
