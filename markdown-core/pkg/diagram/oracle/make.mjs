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
// A gantt chart reads dates in the local time zone and takes the current time as "now", so the
// output would depend on the machine and the day. Every render here is in UTC at a fixed time;
// the Odin test renders the same way (ORACLE_NOW and the TZ of diagram_test.odin).
process.env.TZ = 'UTC';
const ORACLE_NOW = Date.UTC(2024, 0, 10, 10, 30);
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
  return gradientIds(svg
    .replaceAll(`--${name}-`, '--diagram-')
    .replace(/\b(class|id|href|clip-path|mask|filter|marker-start|marker-end|fill|stroke|aria-labelledby|aria-describedby)="([^"]*)"/g, (all, key, value) =>
      `${key}="${value.replace(word, '$1diagram').replace(new RegExp(`url\\(#${name}-`, 'g'), 'url(#diagram-')}"`
    ));
}

// A sankey gradient is named by a hash of its markup, which holds the CSS variables above: the
// id is made again from the markup as it is after the change, as the Odin library makes it.
function gradientIds(svg) {
  if (!svg.includes('-sankey-')) return svg;
  const renamed = new Map();
  for (const m of svg.matchAll(/<linearGradient id="[^"]*?-sankey-([0-9a-z]+)" gradientUnits="userSpaceOnUse" (.*?)<\/linearGradient>/g)) {
    let a = 0x811c9dc5;
    let b = 5381;
    for (let i = 0; i < m[2].length; i++) {
      const c = m[2].charCodeAt(i);
      a = Math.imul(a ^ c, 0x01000193);
      b = (Math.imul(b, 33) + c) | 0;
    }
    renamed.set(m[1], (a >>> 0).toString(36) + (b >>> 0).toString(36));
  }
  return svg.replace(/-sankey-([0-9a-z]+)(?=[")])/g, (all, id) => (renamed.has(id) ? `-sankey-${renamed.get(id)}` : all));
}

// A few inputs name the upstream (a subgraph called after it): the word becomes "diagram" in
// the input before it is rendered, so that the name is in no file here, and the input and its
// output still agree.
const neutralInput = (source) => source.replace(new RegExp(name, 'gi'), 'diagram');

const corpus = path.join(repo, 'tests/corpus');
const out = path.join(here, 'expected');
fs.mkdirSync(out, { recursive: true });
let total = 0;
// The corpus name of a type, where the two differ.
const CORPUS_NAMES = { gitGraph: 'git', quadrantChart: 'quadrant', treeView: 'treeview' };
for (const file of fs.readdirSync(corpus).sort()) {
  if (!file.endsWith('-docs.json')) continue;
  const listed = JSON.parse(fs.readFileSync(path.join(corpus, file), 'utf8'));
  // A corpus file is named after the folder of its type (`quadrant`, `git`), and the cases are
  // written under the name of the type (`quadrantChart`, `gitGraph`), which the test reads.
  const folder = file.replace(/-docs\.json$/, '');
  const type = listed.map((source) => { try { return upstream.detectType(source); } catch { return null; } }).find((t) => t) ?? folder;
  if (only.size && !only.has(type) && !only.has(folder)) continue;
  const sources = [...new Set([...listed, ...(harvested.get(type) ?? []).sort(), ...found(type)].map(neutralInput))];
  const cases = sources.map((source) => {
    try {
      const r = upstream.render(source, { now: ORACLE_NOW });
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

// Renders with options that are not the defaults, through the public `render`, and writes
// `expected/<type>-options.json`: each case has the source, the options as JSON, and the SVG
// and the links, or the error. `icons` and `math` name the resolvers below, which the Odin test
// has too; the text measurer is the table of widths on both sides.
const ICONS = { 'fa:fa-car': '<path d="M2 2h12v12H2z"/>', 'mdi:home': '<circle cx="8" cy="8" r="6"/>', 'empty:x': '' };
const resolvers = {
  // A name in the table, or `len:` and the length of the name in UTF-16 units.
  icons: (name) => (name.startsWith('len:') ? `<rect width="${name.length}" height="1"/>` : ICONS[name]),
  // `fail` has no markup, `html:` gives HTML, and other TeX an SVG sized by its length.
  math: (tex, size) => {
    if (tex === 'fail') return null;
    if (tex.startsWith('html:')) return { html: `<b>${tex.length}</b>`, width: tex.length * 6, height: size };
    return { svg: `<svg width="${tex.length * 6}"><rect width="${tex.length}" height="2"/></svg>`, width: tex.length * 6 + 0.5, height: size * 1.25 };
  },
};
function flowchartCases() {
  const wide = 'flowchart LR\nA[Start here] --> B[Do the long thing] --> C[Then another long step] --> D[Done at last]';
  const titled =
    '---\ntitle: A title that is longer than the diagram under it\n---\nflowchart TD\nA[A label with many words that can wrap onto lines] --> B[Short]\nA --> C[Another label that is long enough to wrap]';
  const edges = 'flowchart TD\nA & B & C --> D & E & F';
  const links = 'flowchart LR\nA --> B --> C\nclick A "https://example.com/a" "tip"\nclick B "obsidian://open?file=B" _blank\nclick C "note.md"';
  const icons =
    'flowchart TD\nA@{ icon: "fa:fa-car", form: "square", label: "Car" }\nB@{ icon: "mdi:home", label: "Home" }\nC@{ icon: "len:例え😀", label: "L" }\nD@{ icon: "nope:x", label: "None" }\nE@{ icon: "empty:x", label: "E" }\nF["fa:fa-car Car and mdi:home"]\nA --> B --> C --> D --> E --> F';
  const math = 'flowchart LR\nA["$$x^2$$"] --> B["$$html:y$$ and text"] --> C["$$fail$$"]\nC --> D["a $$\\frac{1}{2}$$ b $$c$$"]';
  const image = 'flowchart LR\nA@{ img: "https://e.com/a.png", label: "pic", w: 60, h: 40 }\nB@{ img: "app://pic.png", label: "app" }\nA --> B';
  const directive = '%%{init: {"flowchart": {"nodeSpacing": 10}}}%%\n' + wide;
  // Many pieces of text between icons that the host does not have: one label of them all.
  const unknownIcons = 'flowchart TD\nA["' + 'afa:fa-b '.repeat(5000) + '"]';
  // The upstream writes its name where the port writes "diagram", so the two SVGs differ in
  // length: a limit between them would give different results. The Odin test checks a limit at
  // the port's own length, and one under it.
  const svgLength = neutral(upstream.render(wide).svg, name).length;
  return [
    [wide, { maxWidth: 1 }],
    [wide, { maxWidth: 200 }],
    [wide, { maxWidth: 400 }],
    [wide, { maxWidth: 639 }],
    [wide, { maxWidth: 2000 }],
    [wide, { maxWidth: 300, autoDirection: false }],
    [wide, { maxWidth: 700, directionBreakpoint: 1000 }],
    [titled, { maxWidth: 150 }],
    [titled, { maxWidth: 260 }],
    [wide, { limit: 10 }],
    [wide, { limit: wide.length }],
    [wide, { limit: wide.length - 1 }],
    [edges, { maxEdges: 9 }],
    [edges, { maxEdges: 8 }],
    [edges, { maxEdges: 0 }],
    [wide, { outputLimit: svgLength }],
    [wide, { outputLimit: 1000 }],
    [wide, { responsive: true }],
    [wide, { responsive: false }],
    [wide, { config: { flowchart: { useMaxWidth: false } } }],
    [wide, { config: { flowchart: { useMaxWidth: false } }, responsive: true }],
    [wide, { config: { flowchart: { nodeSpacing: 100, rankSpacing: 20, curve: 'step' } } }],
    [directive, { config: { flowchart: { nodeSpacing: 100, rankSpacing: 90 } } }],
    [wide, { config: { flowchart: { wrappingWidth: 40 } } }],
    [titled, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [wide, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo', monospace: ['members'] }],
    [links, {}],
    [links, { links: false }],
    [links, { linkRel: '', linkSchemes: ['obsidian'] }],
    [image, {}],
    [image, { images: false }],
    [image, { imageSchemes: ['app'] }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
    [math, { math: true, fontSize: 24 }],
    [unknownIcons, { icons: true }],
  ];
}

function sequenceCases() {
  const wide =
    'sequenceDiagram\nparticipant A as Alice the first\nparticipant B as Bob the second\nparticipant C as Carol the third\nparticipant D as Dave\n' +
    'A->>B: a message that is long enough to wrap when the width is small\nB-->>C: another long message that runs on and on\n' +
    'C->>D: short\nA->>D: a message across all of the lifelines that needs room\nD-)A: back\nNote over A,D: a note over everyone that is long\n';
  const blocks =
    'sequenceDiagram\nautonumber\nbox Aqua Front end\nparticipant A\nparticipant B\nend\nbox rgb(200, 150, 100) Back end\nparticipant C\nend\n' +
    'rect rgb(191, 223, 255)\nloop every minute with a long condition text\nA->>+B: ping with a long message text here\nalt is fine\nB-->>-A: pong\nelse is broken with a long reason\nB-xA: fail\nend\nend\nend\n' +
    'par one\nA->>C: x\nand two\nC->>A: y\nend\ncritical c\nA->>A: self message with a label\noption o\nB->>B: z\nend\nbreak b\nA-->>B: q\nend\nopt maybe\nNote left of A: left\nNote right of C: right\nend\n';
  const lifecycle =
    'sequenceDiagram\nparticipant A\ncreate participant B\nA->>B: make\nactor U as User\nparticipant Q@{ "type": "queue" }\nparticipant DB@{ "type": "database" }\n' +
    'A->>Q: put\nQ->>DB: store\ndestroy B\nA-xB: bye\nU->>A: hi\nA()->>()DB: central\nA->>()Q: half\nA()->>U: other\nlinks A: {"x": "https://e.com"}\nproperties A: {"class": "hot"}\n';
  const titled = '---\ntitle: A title that is longer than the diagram under it by some way\n---\nsequenceDiagram\nA->>B: hi\n';
  const icons = 'sequenceDiagram\nparticipant A as fa:fa-car Car\nA->>B: mdi:home home\nNote over B: len:例え😀 icon\n';
  const math = 'sequenceDiagram\nA->>B: $$x^2$$\nB->>A: $$html:y$$ and text\nNote over A: $$fail$$\n';
  // A word that grows one character at a time as it is broken: 20,000 combining marks, which
  // have no width, then letters that do, in a message and in the title.
  const marks = '\u0301'.repeat(20000) + 'W'.repeat(50);
  const marked = `---\ntitle: ${marks}\n---\nsequenceDiagram\nA->>B: ${marks}\n`;
  const svgLength = neutral(upstream.render(wide).svg, name).length;
  return [
    [wide, { maxWidth: 1 }],
    [wide, { maxWidth: 200 }],
    [wide, { maxWidth: 300 }],
    [wide, { maxWidth: 400 }],
    [wide, { maxWidth: 500 }],
    [wide, { maxWidth: 640 }],
    [wide, { maxWidth: 2000 }],
    [blocks, { maxWidth: 250 }],
    [blocks, { maxWidth: 420 }],
    [blocks, { maxWidth: 600 }],
    [blocks, {}],
    [lifecycle, { maxWidth: 300 }],
    [lifecycle, {}],
    [titled, { maxWidth: 150 }],
    [titled, { maxWidth: 260 }],
    [wide, { limit: wide.length - 1 }],
    [wide, { outputLimit: svgLength }],
    [wide, { outputLimit: 1000 }],
    [wide, { responsive: false }],
    [wide, { config: { sequence: { useMaxWidth: false } } }],
    [wide, { config: { sequence: { mirrorActors: false, rightAngles: true, actorMargin: 100, width: 90, height: 70 } } }],
    [blocks, { config: { sequence: { rightAngles: true, messageMargin: 10, noteMargin: 20, boxMargin: 30, messageAlign: 'left' } } }],
    [blocks, { config: { sequence: { messageAlign: 'right', showSequenceNumbers: true } } }],
    [lifecycle, { config: { sequence: { hideUnusedParticipants: true, wrap: true, width: 60 } } }],
    [wide, { config: { wrap: true, sequence: { width: 3000, actorMargin: -1 } } }],
    [wide, { config: { sequence: 'none' } }],
    [titled, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [wide, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo', monospace: ['messages'] }],
    [wide, { monospace: ['messages'], maxWidth: 300 }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
    [math, { math: true, fontSize: 24, maxWidth: 200 }],
    [marked, { maxWidth: 200 }],
  ];
}
const OPTION_CASES = { flowchart: flowchartCases, sequence: sequenceCases };
for (const [type, make] of Object.entries(OPTION_CASES)) {
  if (only.size && !only.has(type) && !only.has(CORPUS_NAMES[type])) continue;
  const cases = make().map(([raw, options]) => {
    const source = neutralInput(raw);
    const given = { now: ORACLE_NOW, ...options, icons: options.icons ? resolvers.icons : undefined, math: options.math ? resolvers.math : undefined };
    try {
      const r = upstream.render(source, given);
      return { source, options, svg: neutral(r.svg, name), links: r.links };
    } catch (error) {
      return { source, options, error: { code: error.code ?? 'internal', message: String(error.message) } };
    }
  });
  fs.writeFileSync(path.join(out, `${type}-options.json`), JSON.stringify({ version: built, cases }, null, 1) + '\n');
  console.log(`${type}: ${cases.length} cases with options, ${cases.filter((c) => c.error).length} errors`);
}
