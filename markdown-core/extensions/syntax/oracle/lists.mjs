// Prints lists of words of a grammar file of the upstream as arrays for
// a grammar of the extension, so that a long list is not typed by hand:
//
//   node markdown-core/extensions/syntax/oracle/lists.mjs <file.js> NAME[=NAME_IN_ODIN] ...
//
// `NAME` is a constant of the file that is a plain list
// (`const KEYWORDS = [ ... ];`). A word keeps what the upstream wrote
// after it (its relevance, as in "nonlocal|10").
import fs from 'node:fs';
const [file, ...names] = process.argv.slice(2);
const src = fs.readFileSync(file, 'utf8');
for (const spec of names) {
  const [name, odin = name] = spec.split('=');
  const m = new RegExp(`(?:const|export const|let|var)\\s+${name}\\s*=\\s*(\\[[\\s\\S]*?\\n\\s*\\]|\\[[^\\]]*\\]);`).exec(src);
  if (!m) { console.error('no list ' + name); continue; }
  const list = eval(m[1]);
  let out = `@(private = "file")\n${odin} := [?]string {\n`;
  let line = '\t';
  for (const w of list) {
    const q = JSON.stringify(w) + ', ';
    if (line.length + q.length > 100) { out += line.trimEnd() + '\n'; line = '\t'; }
    line += q;
  }
  out += line.trimEnd() + '\n}\n';
  console.log(out);
}
