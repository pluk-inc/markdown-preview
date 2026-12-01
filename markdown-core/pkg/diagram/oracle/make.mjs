// Makes the expected output of the Odin diagram library: each input of the
// upstream renderer's test corpus and tests, rendered by the JavaScript
// build of that renderer that the app's web view ships.
//
//   node markdown-core/pkg/diagram/oracle/make.mjs <upstream repository> [type ...]
//
// The build must be of the same version as the repository (the version in
// its package.json), so that the source that is ported and the output that
// is compared are of one release. Node has no canvas, so the build
// measures text with its table of widths, as the Odin library does in the
// tests.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = process.argv[2];
if (!repo) {
  console.error('usage: node make.mjs <upstream repository> [type ...]');
  process.exit(2);
}
const only = new Set(process.argv.slice(3));
// The build that the web view ships: the one `*.global.js` of the vendor
// folder whose name is the name of the upstream package.
const name = JSON.parse(fs.readFileSync(path.join(repo, 'package.json'), 'utf8')).name;
const vendor = path.resolve(here, '../../../../md-preview/Vendor');
const bundle = fs
  .readdirSync(vendor)
  .map((folder) => path.join(vendor, folder, `${name}.global.js`))
  .find((file) => fs.existsSync(file));
const code = fs.readFileSync(bundle, 'utf8');
const built = /^\/\*! \S+ (\d+\.\d+\.\d+)/.exec(code)?.[1];
const wanted = JSON.parse(fs.readFileSync(path.join(repo, 'package.json'), 'utf8')).version;
if (built !== wanted) {
  console.error(`the build is version ${built} and the repository is ${wanted}: they must be the same`);
  process.exit(1);
}
// The build checks http and https links with `URL`, which the web view has. Without it, each
// such link and image is refused and left out of the drawing.
const context = vm.createContext({ URL });
vm.runInContext(code, context);
const upstream = Object.values(context).find((v) => v && typeof v.render === 'function' && typeof v.detectType === 'function');

// More inputs: each string literal in the upstream tests and website that is the
// text of a diagram (also an invalid one, which tests the error messages).
function literals(dir, found) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== 'node_modules' && entry.name !== 'corpus') literals(file, found);
    } else if (/\.(?:[cm]?[jt]s|tsx?|md)$/.test(entry.name)) {
      const text = fs.readFileSync(file, 'utf8');
      const quoted = /`(?:[^`\\$]|\\.|\$(?!\{))*`|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"/g;
      for (const m of text.matchAll(quoted)) {
        if (m[0].length < 8) continue;
        let value;
        try {
          value = vm.runInNewContext(m[0], {}, { timeout: 50 });
        } catch {
          continue;
        }
        if (typeof value === 'string') found.add(value);
      }
      // A fenced block of a document of the website.
      for (const m of text.matchAll(/```mermaid\n([\s\S]*?)```/g)) found.add(m[1]);
    }
  }
  return found;
}
const harvested = new Map();
for (const value of literals(repo, new Set())) {
  let type = null;
  try {
    type = upstream.detectType(value);
  } catch {}
  if (type === null) continue;
  if (!harvested.has(type)) harvested.set(type, []);
  harvested.get(type).push(value);
}

// More inputs: `found/<type>.json`, the inputs where a fuzzer found the port different from
// the upstream, or failing. They go last, so that the index of each other case stays.
function found(type) {
  const file = path.join(here, 'found', `${type}.json`);
  return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : [];
}

// The upstream writes its own name into the SVG: in class names, ids and
// CSS variables. The Odin library writes "diagram" there, so the expected
// output gets the same change. Text that a diagram shows is not changed.
function neutral(svg, name) {
  const word = new RegExp(`(^|[\\s#])${name}(?=[-\\s"]|$)`, 'g');
  return svg
    .replaceAll(`--${name}-`, '--diagram-')
    .replace(/\b(class|id|href|clip-path|mask|filter|marker-start|marker-end|fill|stroke|aria-labelledby|aria-describedby)="([^"]*)"/g, (all, key, value) =>
      `${key}="${value.replace(word, '$1diagram').replace(new RegExp(`url\\(#${name}-`, 'g'), 'url(#diagram-')}"`
    );
}

// A few inputs name the upstream (a subgraph called after it): the word becomes "diagram" in
// the input before it is rendered, so that the name is in no file here, and the input and its
// output still agree.
const neutralInput = (source) => source.replace(new RegExp(name, 'gi'), 'diagram');

const corpus = path.join(repo, 'tests/corpus');
const out = path.join(here, 'expected');
fs.mkdirSync(out, { recursive: true });
let total = 0;
for (const file of fs.readdirSync(corpus).sort()) {
  const type = file.replace(/-docs\.json$/, '');
  if (!file.endsWith('-docs.json') || (only.size && !only.has(type))) continue;
  const listed = JSON.parse(fs.readFileSync(path.join(corpus, file), 'utf8'));
  const sources = [...new Set([...listed, ...(harvested.get(type) ?? []).sort(), ...found(type)].map(neutralInput))];
  const cases = sources.map((source) => {
    try {
      const r = upstream.render(source);
      return { source, svg: neutral(r.svg, name) };
    } catch (error) {
      return { source, error: { code: error.code ?? 'internal', message: String(error.message) } };
    }
  });
  fs.writeFileSync(path.join(out, `${type}.json`), JSON.stringify({ version: built, cases }, null, 1) + '\n');
  total += cases.length;
  console.log(`${type}: ${cases.length} cases, ${cases.filter((c) => c.error).length} errors`);
}
console.log(`${total} cases from version ${built}`);
