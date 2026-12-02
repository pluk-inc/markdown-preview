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

// The options that every type takes, for one source: the width, the limits, the fonts and the
// sizes. The list of a type adds its own config and labels to these.
function commonCases(source) {
  const svgLength = neutral(upstream.render(source, { now: ORACLE_NOW }).svg, name).length;
  return [
    [source, { maxWidth: 1 }],
    [source, { maxWidth: 200 }],
    [source, { maxWidth: 400 }],
    [source, { maxWidth: 2000 }],
    [source, { maxWidth: 300, autoDirection: false }],
    [source, { limit: source.length - 1 }],
    [source, { outputLimit: svgLength }],
    [source, { outputLimit: 1000 }],
    [source, { responsive: false }],
    [source, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [source, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
  ];
}

function classCases() {
  const zoo =
    'classDiagram\ntitle Animals of the zoo with a title that is long\nclass Animal {\n  <<abstract>>\n  +String name\n  +int age\n  +makeSound() void\n}\n' +
    'class Dog {\n  +fetch(Ball ball) bool\n}\nclass Cat\nclass Empty\nAnimal <|-- Dog : inherits\nAnimal <|-- Cat\nDog "1" --> "*" Ball : chews\n' +
    'click Dog href "https://example.com/dog" "A dog"\nclick Cat href "obsidian://open?file=Cat"\n';
  const spaces = 'classDiagram\nnamespace Shapes.Flat {\n  class Square\n  class Circle\n}\nnamespace Shapes.Solid {\n  class Cube\n}\nSquare <|-- Cube\n';
  const icons = 'classDiagram\nclass A["fa:fa-car Car"]\nclass B["len:例え😀 icon and mdi:home home"]\nA --> B\n';
  const math = 'classDiagram\nclass A["$$x^2$$"]\nclass B["$$html:y$$ and text"]\nA --> B : $$fail$$\n';
  return [
    ...commonCases(zoo),
    [zoo, { config: { class: { hideEmptyMembersBox: true } } }],
    [spaces, {}],
    [spaces, { config: { class: { hierarchicalNamespaces: false } } }],
    [zoo, { monospace: ['members'] }],
    [zoo, { links: false }],
    [zoo, { linkRel: '', linkSchemes: ['obsidian'] }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function stateCases() {
  const car =
    'stateDiagram-v2\n[*] --> Still\nStill --> Moving : push it with a label that is long\nMoving --> Still\nMoving --> Crash\n' +
    'state Moving {\n  [*] --> Slow\n  Slow --> Fast\n  Fast --> Slow\n}\nCrash --> [*]\nnote right of Still : a note beside the state\n';
  const icons = 'stateDiagram-v2\nA : fa:fa-car Car\nB : len:例え😀 icon\nA --> B : mdi:home home\n';
  const math = 'stateDiagram-v2\nA : $$x^2$$\nB : $$html:y$$ and text\nA --> B : $$fail$$\n';
  return [
    ...commonCases(car),
    [car, { maxWidth: 700, directionBreakpoint: 1000 }],
    [car, { config: { state: { nodeSpacing: 100, rankSpacing: 20, wrappingWidth: 60 } } }],
    [car, { config: { state: { nodeSpacing: -1, rankSpacing: 99999 }, flowchart: { curve: 'step' } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function erCases() {
  const shop =
    'erDiagram\ntitle A shop with a title that is longer than the diagram\nCUSTOMER ||--o{ ORDER : places\nORDER ||--|{ LINE-ITEM : contains\nCUSTOMER }|..|{ DELIVERY-ADDRESS : uses\n' +
    'CUSTOMER {\n  string name PK "the name of the customer"\n  string email UK\n}\nORDER {\n  int id PK\n  int customer FK\n}\n';
  const icons = 'erDiagram\na["fa:fa-car Car"] {\n  string name\n}\nb["len:例え😀 icon"] {\n  string name\n}\na ||--o{ b : "mdi:home home"\n';
  const math = 'erDiagram\na["$$x^2$$"] {\n  string name\n}\nb["$$html:y$$ and text"] {\n  string name\n}\na ||--o{ b : "$$fail$$"\n';
  return [
    ...commonCases(shop),
    [shop, { config: { er: { nodeSpacing: 100, rankSpacing: 20 } } }],
    [shop, { config: { er: { nodeSpacing: 0, rankSpacing: 'wide' } } }],
    [shop, { monospace: ['members'] }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function requirementCases() {
  const reqs =
    'requirementDiagram\nrequirement test_req {\n  id: 1\n  text: the test text which is long enough to wrap.\n  risk: high\n  verifymethod: test\n}\n' +
    'functionalRequirement test_req2 {\n  id: 1.1\n  text: the second requirement.\n  risk: low\n  verifymethod: inspection\n}\n' +
    'element test_entity {\n  type: simulation\n  docref: reqs/test_entity\n}\ntest_entity - satisfies -> test_req\ntest_req - contains -> test_req2\n';
  const icons = 'requirementDiagram\nrequirement a {\n  text: "fa:fa-car Car and len:例え😀 icon"\n}\n';
  const math = 'requirementDiagram\nrequirement a {\n  text: "$$x^2$$ and $$html:y$$"\n}\n';
  return [...commonCases(reqs), [icons, {}], [icons, { icons: true }], [math, { math: true }]];
}

function c4Cases() {
  const bank =
    'C4Context\ntitle System context of the internet bank, with a long title\nPerson(customer, "Customer", "A customer of the bank, with personal accounts")\n' +
    'System(bank, "Internet Banking", "Lets customers see their accounts")\nSystem_Ext(mail, "E-mail system", "The internal e-mail system")\n' +
    'Rel(customer, bank, "Uses")\nRel(bank, mail, "Sends e-mail", "SMTP")\nRel(mail, customer, "Sends e-mails to")\n';
  const icons = 'C4Context\nPerson(a, "fa:fa-car Car", "len:例え😀 icon")\nSystem(b, "mdi:home home")\nRel(a, b, "Uses")\n';
  return [...commonCases(bank), [icons, {}], [icons, { icons: true }]];
}

function blockCases() {
  const grid =
    'block-beta\ncolumns 3\na["A label that is long"] b:2 c\nblock:group1:2\n  d e\nend\nf(("Round"))\nspace g\na --> d\nc -- "a link" --> f\n' +
    'style b fill:#969,stroke:#333,stroke-width:4px\n';
  const icons = 'block-beta\na["fa:fa-car Car"] b["len:例え😀 icon"]\na --> b\n';
  const math = 'block-beta\na["$$x^2$$"] b["$$html:y$$ and text"]\n';
  return [
    ...commonCases(grid),
    [grid, { config: { block: { padding: 30 } } }],
    [grid, { config: { block: { padding: -5 } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function architectureCases() {
  const api =
    'architecture-beta\ngroup api(cloud)[API with a long name]\nservice db(database)[Database] in api\nservice disk1(disk)[Storage] in api\n' +
    'service disk2(disk)[Storage] in api\nservice server(server)[Server] in api\nservice web(internet)[Web]\ndb:L -- R:server\ndisk1:T -- B:server\ndisk2:T -- B:db\nweb:R --> L:db\n';
  const icons = 'architecture-beta\nservice a(fa:fa-car)[Car]\nservice b(mdi:home)[Home]\nservice c(nope:x)[None]\na:R -- L:b\nb:R -- L:c\n';
  return [
    ...commonCases(api),
    [api, { config: { architecture: { fontSize: 20, iconSize: 80, padding: 40 } } }],
    [api, { config: { architecture: { fontSize: 1, iconSize: 9999, padding: -3 } } }],
    [icons, {}],
    [icons, { icons: true }],
  ];
}

function mindmapCases() {
  const map =
    'mindmap\nroot((The root, with a label that is long))\n  Origins\n    Long history\n    ::icon(fa fa-book)\n    Popularisation\n  Research\n    On effectiveness<br/>and features\n' +
    '    On automatic creation\n  Tools\n    Pen and paper\n    Mermaid\n';
  const icons = 'mindmap\nroot[fa:fa-car Car]\n  len:例え😀 icon\n  mdi:home home\n';
  const math = 'mindmap\nroot["$$x^2$$"]\n  ["$$html:y$$ and text"]\n';
  return [
    ...commonCases(map),
    [map, { config: { mindmap: { maxNodeWidth: 80 } } }],
    [map, { config: { mindmap: { maxNodeWidth: 0 } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function kanbanCases() {
  const board =
    'kanban\ntodo[To do]\n  t1[Write the docs, which take long]@{ ticket: 42, assigned: \'me\', priority: \'High\' }\n  t2[Fix the bug]@{ priority: \'Very Low\' }\n' +
    'doing[In progress]\n  t3[Ship it]@{ ticket: MD-7 }\ndone[Done]\n';
  const icons = 'kanban\na[fa:fa-car Car]\n  b[len:例え😀 icon]\n';
  const math = 'kanban\na["$$x^2$$"]\n  b["$$html:y$$ and text"]\n';
  return [
    ...commonCases(board),
    [board, { config: { kanban: { sectionWidth: 150, ticketBaseUrl: 'https://example.com/browse/#TICKET#' } } }],
    [board, { config: { kanban: { sectionWidth: 1, ticketBaseUrl: 5 } } }],
    [board, { config: { kanban: { ticketBaseUrl: 'https://example.com/#TICKET#' } }, links: false }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function swimlaneCases() {
  const order =
    'swimlane-beta LR\nsubgraph Customer\n  Browse[Browse the catalogue of the shop]\n  Pay[Pay]\nend\nsubgraph Warehouse\n  Pick[Pick items]\n  Ship[Ship order]\nend\n' +
    'subgraph Finance\n  Invoice[Raise invoice]\nend\nBrowse --> Pay\nPay --> Pick\nPick --> Ship\nPay -- sends --> Invoice\n';
  const down = order.replace('swimlane-beta LR', 'swimlane-beta TB');
  const icons = 'swimlane-beta LR\nsubgraph A\n  a[fa:fa-car Car]\nend\nsubgraph B\n  b[len:例え😀 icon]\nend\na --> b\n';
  const math = 'swimlane-beta LR\nsubgraph A\n  a["$$x^2$$"]\nend\nsubgraph B\n  b["$$html:y$$ and text"]\nend\na --> b\n';
  return [
    ...commonCases(order),
    [down, { maxWidth: 300 }],
    [order, { config: { flowchart: { nodeSpacing: 100, rankSpacing: 20, curve: 'step' } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function usecaseCases() {
  const shop =
    'usecase-beta\ndirection LR\nactor Customer("Customer")\nactor Admin("The main administrator")\nsystemBoundary "Order system"\n  Checkout("Place order")\n  Track("Track the order, a long name")\nend\n' +
    'Customer --> Checkout\nCustomer --> Track\nAdmin --> Track\n';
  const icons = 'usecase-beta\nactor A("fa:fa-car Car")\nB("len:例え😀 icon")\nA --> B\n';
  const math = 'usecase-beta\nactor A("$$x^2$$")\nB("$$html:y$$ and text")\nA --> B\n';
  return [
    ...commonCases(shop),
    [shop, { config: { usecase: { nodeSpacing: 100, rankSpacing: 20 } } }],
    [shop, { config: { usecase: { nodeSpacing: -1, rankSpacing: 99999 } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function agentflowCases() {
  const review =
    'agentflow-beta TB\nflow reviewer["Review Agent, with a long name"]\n  changes["Gather changes"]@{ shape: input }\n  analyse["Analyse the diff of the change"]@{ shape: task }\n' +
    '  lint["run_linter"]@{ shape: tool }\n  ok["Clean?"]@{ shape: decision }\n  changes --> analyse --> lint --> ok\nend\n';
  const across = review.replace('agentflow-beta TB', 'agentflow-beta LR');
  const icons = 'agentflow-beta TB\na["fa:fa-car Car"]@{ shape: task }\nb["len:例え😀 icon"]@{ shape: tool }\na --> b\n';
  const math = 'agentflow-beta TB\na["$$x^2$$"]@{ shape: task }\nb["$$html:y$$ and text"]@{ shape: tool }\na --> b\n';
  return [
    ...commonCases(review),
    [across, { maxWidth: 300 }],
    [review, { config: { agentflow: { minNodeWidth: 200, nodeSpacing: 100, rankSpacing: 20, wrappingWidth: 60 } } }],
    [review, { config: { agentflow: { minNodeWidth: -1 }, flowchart: { curve: 'step' } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, { math: true }],
  ];
}

function pieCases() {
  const pets = 'pie showData title Pets adopted by volunteers in the last year\n"Dogs" : 386\n"Cats" : 85\n"Rats" : 15\n"Fish with a long name" : 3\n"Birds" : 0.5\n';
  const thin = 'pie\n"a" : 1000\n"b" : 12\n"c" : 11\n"d" : 10\n"e" : 13\n"f" : 9\n';
  const one = 'pie title One\n"all" : 5\n';
  const legend = (position) => ({ config: { pie: { legendPosition: position } } });
  return [
    [pets, { maxWidth: 1 }],
    [pets, { maxWidth: 200 }],
    [pets, { maxWidth: 300 }],
    [pets, { maxWidth: 420 }],
    [pets, { maxWidth: 2000 }],
    [thin, { maxWidth: 250 }],
    [pets, { limit: pets.length - 1 }],
    [pets, { outputLimit: 1000 }],
    [pets, { responsive: false }],
    [pets, legend('left')],
    [pets, { ...legend('left'), maxWidth: 300 }],
    [pets, legend('top')],
    [pets, legend('bottom')],
    [pets, legend('center')],
    [pets, legend('none')],
    [pets, legend(5)],
    [pets, legend(null)],
    [pets, legend({ toString: 'x' })],
    [thin, { config: { pie: { textPosition: 0.3, donutHole: 0.5 } } }],
    [thin, { config: { pie: { textPosition: 2, donutHole: 0.95 } } }],
    [one, { config: { pie: { donutHole: 0.4 } } }],
    [one, { config: { pie: 'none' } }],
    [pets, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [pets, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
  ];
}

function radarCases() {
  const skills =
    'radar-beta\ntitle Skills of the team over the last year\naxis A["Design"], B["Code"], C["Tests"], D["Docs"], E["Support with a long name"]\n' +
    'curve x["Alice"]{4, 3, 2, 5, 1}\ncurve y["Bob the second"]{A: 2, B: 5, C: 4, D: 1, E: 3}\nmax 5\n';
  const polygon = skills + 'graticule polygon\nticks 4\n';
  return [
    [skills, { maxWidth: 1 }],
    [skills, { maxWidth: 200 }],
    [skills, { maxWidth: 300 }],
    [skills, { maxWidth: 450 }],
    [skills, { maxWidth: 2000 }],
    [polygon, { maxWidth: 250 }],
    [skills, { limit: skills.length - 1 }],
    [skills, { outputLimit: 1000 }],
    [skills, { responsive: false }],
    [skills, { config: { radar: { width: 500, height: 300, axisScaleFactor: 0.5, axisLabelFactor: 1.5, curveTension: 0.5 } } }],
    [polygon, { config: { radar: { width: 100, height: 600, marginLeft: 50, marginRight: 0, marginTop: 5, marginBottom: 90 } } }],
    [skills, { config: { radar: { width: 0, height: 99999, curveTension: 2, axisScaleFactor: -1 } } }],
    [skills, { config: { radar: { width: 800 } }, maxWidth: 400 }],
    [skills, { config: { radar: 'none' } }],
    [skills, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [skills, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
  ];
}

function journeyCases() {
  const day =
    'journey\ntitle My working day, from the first coffee to the last meeting\nsection Go to work\nMake tea: 5: Me\nGo upstairs: 3: Me\n' +
    'Do work that takes a long time to describe: 1: Me, Cat\nsection Go home\nGo downstairs: 5: Me\nSit down: 3: Me, Dog, Bird with a long name\n';
  return [
    [day, { maxWidth: 1 }],
    [day, { maxWidth: 200 }],
    [day, { maxWidth: 400 }],
    [day, { maxWidth: 639 }],
    [day, { maxWidth: 2000 }],
    [day, { maxWidth: 300, autoDirection: false }],
    [day, { maxWidth: 700, directionBreakpoint: 1000 }],
    [day, { limit: day.length - 1 }],
    [day, { outputLimit: 1000 }],
    [day, { responsive: false }],
    [day, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [day, { fontSize: 20, padding: 30, maxWidth: 300 }],
    [day, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
  ];
}

function timelineCases() {
  const history =
    'timeline\ntitle History of social media platforms over the years\nsection Early days\n2002 : LinkedIn\n2004 : Facebook : Google\n' +
    'section Later\n2005 : YouTube with a long description of the event\n2006 : Twitter\n2010 : Instagram : Pinterest : a third event\n';
  const plain = 'timeline\n2002 : LinkedIn\n2004 : Facebook : Google\n2005 : YouTube\n';
  const down = 'timeline TD\n' + history.slice('timeline\n'.length);
  return [
    [history, { maxWidth: 1 }],
    [history, { maxWidth: 200 }],
    [history, { maxWidth: 400 }],
    [history, { maxWidth: 639 }],
    [history, { maxWidth: 2000 }],
    [history, { maxWidth: 300, autoDirection: false }],
    [history, { maxWidth: 700, directionBreakpoint: 1000 }],
    [down, {}],
    [down, { maxWidth: 250 }],
    [down, { maxWidth: 500 }],
    [plain, { config: { timeline: { disableMulticolor: true } } }],
    [plain, { config: { timeline: { disableMulticolor: 'yes' } } }],
    [history, { limit: history.length - 1 }],
    [history, { outputLimit: 1000 }],
    [history, { responsive: false }],
    [history, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [history, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
  ];
}

function quadrantCases() {
  const chart =
    'quadrantChart\ntitle Reach and engagement of the campaigns of the year\nx-axis Low Reach --> High Reach\ny-axis Low Engagement --> High Engagement\n' +
    'quadrant-1 We should expand\nquadrant-2 Need to promote\nquadrant-3 Re-evaluate\nquadrant-4 May be improved\n' +
    'Campaign A: [0.3, 0.6]\nCampaign B:::hot: [0.45, 0.23] radius: 12\nCampaign C: [0.57, 0.69] color: #ff3300, stroke-width: 3px\nCampaign D: [0.78, 0.34]\nclassDef hot color: #ff0000, stroke-color: #00ff00, stroke-width: 2px\n';
  const icons = 'quadrantChart\nx-axis fa:fa-car Car --> mdi:home Home\nquadrant-1 len:例え😀 icon\nA: [0.5, 0.5]\n';
  const math = 'quadrantChart\nquadrant-1 $$x^2$$\nquadrant-2 $$html:y$$ and text\nA: [0.5, 0.5]\n';
  const svgLength = neutral(upstream.render(chart).svg, name).length;
  return [
    [chart, { maxWidth: 1 }],
    [chart, { maxWidth: 200 }],
    [chart, { maxWidth: 300 }],
    [chart, { maxWidth: 480 }],
    [chart, { maxWidth: 2000 }],
    [chart, { limit: chart.length - 1 }],
    [chart, { outputLimit: svgLength }],
    [chart, { outputLimit: 1000 }],
    [chart, { responsive: false }],
    [chart, { config: { quadrantChart: { useMaxWidth: false } } }],
    [chart, { config: { quadrantChart: { chartWidth: 300, chartHeight: 250, pointRadius: 9, quadrantPadding: 20 } } }],
    [chart, { config: { quadrantChart: { xAxisPosition: 'bottom', yAxisPosition: 'right', titleFontSize: 30, pointLabelFontSize: 6 } } }],
    [chart, { config: { quadrantChart: { chartWidth: 900 } }, maxWidth: 400 }],
    [chart, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [chart, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo', monospace: ['messages'] }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
  ];
}

function xychartCases() {
  const bars =
    'xychart\ntitle "Sales Revenue of the whole year"\nx-axis [jan, feb, mar, apr, may, jun, jul, aug, sep, oct, nov, dec]\ny-axis "Revenue (in $)" 4000 --> 11000\n' +
    'bar Sales [5000, 6000, 7500, 8200, 9500, 10500, 11000, 10200, 9200, 8500, 7000, 6000]\nline Trend [5000, 6000, 7500, 8200, 9500, 10500, 11000, 10200, 9200, 8500, 7000, 6000]\n';
  const lines = 'xychart horizontal\ntitle "Lines"\nx-axis "Day" 1 --> 30\nline Low [1 "start", 5, -3, 9 "peak", 2]\nbar High [3, 8, 1, 4, 6]\n';
  const icons = 'xychart\ntitle "fa:fa-car Cars"\nx-axis [mdi:home, "len:例え😀"]\nbar [1, 2]\n';
  const math = 'xychart\ntitle "$$x^2$$"\nx-axis ["$$html:y$$", b]\nbar [1, 2]\n';
  const svgLength = neutral(upstream.render(bars).svg, name).length;
  return [
    [bars, { maxWidth: 1 }],
    [bars, { maxWidth: 200 }],
    [bars, { maxWidth: 400 }],
    [bars, { maxWidth: 639 }],
    [bars, { maxWidth: 2000 }],
    [lines, { maxWidth: 250 }],
    [bars, { limit: bars.length - 1 }],
    [bars, { outputLimit: svgLength }],
    [bars, { outputLimit: 1000 }],
    [bars, { responsive: false }],
    [bars, { config: { xyChart: { useMaxWidth: false } } }],
    [bars, { config: { xyChart: { width: 400, height: 300, showDataLabel: true, chartOrientation: 'horizontal' } } }],
    [lines, { config: { xyChart: { showTitle: false, showLegend: false, xAxis: { showLabel: false, showTick: false }, yAxis: { showTitle: false, showAxisLine: false } } } }],
    [lines, { config: { xyChart: { showDataLabel: true } } }],
    [bars, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [bars, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo', monospace: ['messages'] }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
  ];
}

function gitGraphCases() {
  const wide =
    'gitGraph\ncommit id: "first commit"\nbranch develop\ncheckout develop\ncommit id: "a feature that is long" tag: "v1.0.0"\nbranch topic\ncommit\n' +
    'checkout main\ncommit type: HIGHLIGHT\nmerge develop tag: "release"\ncheckout topic\ncommit type: REVERSE\ncheckout develop\nmerge topic id: "joined"\ncherry-pick id: "first commit"\ncheckout main\nmerge develop\ncommit\ncommit\n';
  const titled = '---\ntitle: A title that is longer than the graph under it by some way\n---\ngitGraph\ncommit\ncommit tag: "t"\n';
  const down = 'gitGraph TB:\ncommit id: "a"\nbranch b\ncommit id: "b1" tag: "x" tag: "y"\ncheckout main\nmerge b\n';
  const up = down.replace('TB:', 'BT:');
  const svgLength = neutral(upstream.render(wide).svg, name).length;
  return [
    [wide, { maxWidth: 1 }],
    [wide, { maxWidth: 200 }],
    [wide, { maxWidth: 400 }],
    [wide, { maxWidth: 639 }],
    [wide, { maxWidth: 2000 }],
    [wide, { maxWidth: 300, autoDirection: false }],
    [wide, { maxWidth: 700, directionBreakpoint: 1000 }],
    [down, { maxWidth: 100 }],
    [up, {}],
    [titled, { maxWidth: 150 }],
    [wide, { limit: wide.length - 1 }],
    [wide, { outputLimit: svgLength }],
    [wide, { outputLimit: 1000 }],
    [wide, { responsive: false }],
    [wide, { config: { gitGraph: { showBranches: false } } }],
    [wide, { config: { gitGraph: { showCommitLabel: false, parallelCommits: true } } }],
    [wide, { config: { gitGraph: { rotateCommitLabel: false } } }],
    [down, { config: { gitGraph: { rotateCommitLabel: false, mainBranchName: 'trunk', mainBranchOrder: 2 } } }],
    [up, { config: { gitGraph: { rotateCommitLabel: 'no', parallelCommits: true } } }],
    [wide, { config: { gitGraph: { mainBranchOrder: 5 } } }],
    [titled, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [wide, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
  ];
}

function sankeyCases() {
  const flows =
    'sankey\nAgricultural waste,Bio-conversion,124.729\nBio-conversion,Liquid,0.597\nBio-conversion,Losses,26.862\nBio-conversion,Solid,280.322\n' +
    'Bio-conversion,Gas,81.144\nBiofuel imports,Liquid,35\nBiomass imports,Solid,35\nCoal imports,Coal,11.606\nCoal reserves,Coal,63.965\nCoal,Solid,75.571\n' +
    'Liquid,Industry,121.066\nSolid,Industry,300\nGas,Heating and cooling - homes,46.477\nSolid,Thermal generation,100\n';
  const titled = '---\ntitle: A title that is longer than the chart under it by some way\n---\nsankey\na,b,1\nb,c,2\n';
  const svgLength = neutral(upstream.render(flows).svg, name).length;
  return [
    [flows, { maxWidth: 1 }],
    [flows, { maxWidth: 200 }],
    [flows, { maxWidth: 400 }],
    [flows, { maxWidth: 2000 }],
    [titled, { maxWidth: 150 }],
    [flows, { limit: flows.length - 1 }],
    [flows, { outputLimit: svgLength }],
    [flows, { outputLimit: 1000 }],
    [flows, { responsive: false }],
    [flows, { idPrefix: 'x-' }],
    [flows, { idPrefix: 'a b' }],
    [flows, { idPrefix: 'p', config: { sankey: { nodeColors: { Coal: '#123456', Solid: 'red', Gas: 'url(x)', Liquid: 5 } } } }],
    [flows, { config: { sankey: { width: 300, height: 200, nodeWidth: 30, nodePadding: 2 } } }],
    [flows, { config: { sankey: { width: 20000, height: 0, nodeWidth: 500, nodePadding: 500 } } }],
    [flows, { config: { sankey: { showValues: false, labelStyle: 'outlined' } } }],
    [flows, { config: { sankey: { prefix: '$', suffix: ' TWh &amp; more' } } }],
    [flows, { config: { sankey: { prefix: 3, suffix: 'x' } } }],
    [flows, { config: { sankey: { nodeAlignment: 'left' } } }],
    [flows, { config: { sankey: { nodeAlignment: 'right' } } }],
    [flows, { config: { sankey: { nodeAlignment: 'center', linkColor: 'source' } } }],
    [flows, { config: { sankey: { linkColor: 'target' } } }],
    [flows, { config: { sankey: { linkColor: '#ff0000' } } }],
    [flows, { idPrefix: 'g', config: { sankey: { linkColor: 'gradient', nodeColors: { Coal: '#000' } } } }],
    [flows, { config: { sankey: 'none' } }],
    [titled, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [flows, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo', maxWidth: 300 }],
  ];
}

function ganttCases() {
  const wide =
    'gantt\n  title A plan with a title that is long\n  dateFormat YYYY-MM-DD\n  excludes weekends\n  section Design\n  Sketch :done, a1, 2024-01-01, 5d\n' +
    '  Review :active, a2, after a1, 3d\n  section Build of the long part\n  Code it all :crit, b1, 2024-01-08, 10d\n  Ship :milestone, m1, after b1, 0d\n' +
    '  Freeze :vert, v1, 2024-01-12, 0d\n  section fa:fa-car Cars\n  Drive :c1, 2024-01-03, 2d\n  click a1 href "https://example.com/a"\n  click b1 href "obsidian://open?file=B"\n  click c1 call cb()\n';
  const compact = '---\ndisplayMode: compact\n---\n' + wide;
  const hours = 'gantt\n  dateFormat HH:mm\n  axisFormat %H:%M\n  todayMarker stroke-width:5px,stroke:#0f0\n  A :a, 09:00, 2h\n  B :b, after a, 90m\n';
  const svgLength = neutral(upstream.render(wide, { now: ORACLE_NOW }).svg, name).length;
  return [
    [wide, { maxWidth: 1 }],
    [wide, { maxWidth: 200 }],
    [wide, { maxWidth: 400 }],
    [wide, { maxWidth: 639 }],
    [wide, { maxWidth: 2000 }],
    [wide, { limit: wide.length - 1 }],
    [wide, { outputLimit: svgLength }],
    [wide, { outputLimit: 1000 }],
    [wide, { responsive: false }],
    [wide, { now: Date.UTC(2024, 0, 9, 12) }],
    [wide, { now: Date.UTC(2023, 0, 1) }],
    [hours, { now: Date.UTC(2024, 0, 10, 10, 15) }],
    [hours, { now: Date.UTC(2024, 0, 10, 23, 59) }],
    [wide, { config: { gantt: { useMaxWidth: false } } }],
    [wide, { config: { gantt: { fontSize: 20, sectionFontSize: 9, barHeight: 30, barGap: 2, numberSectionStyles: 2 } } }],
    [wide, { config: { gantt: { leftPadding: 300, rightPadding: 0, useWidth: 1200, topPadding: 120, gridLineStartPadding: 40 } } }],
    [wide, { config: { gantt: { topAxis: true, axisFormat: '%b %e', tickInterval: '2day', weekday: 'monday' } } }],
    [wide, { config: { gantt: { tickInterval: '1week', weekday: 'friday', barHeight: 1, fontSize: 1000 } } }],
    [wide, { config: { gantt: { displayMode: 'compact' } } }],
    [compact, { maxWidth: 300 }],
    [wide, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [wide, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [wide, { links: false }],
    [wide, { linkRel: '', linkSchemes: ['obsidian'] }],
    [wide, { icons: true }],
  ];
}

function wardleyCases() {
  const map =
    'wardley-beta\ntitle Tea shop, with a title that is long enough to wrap when the room is small\n' +
    'evolution Genesis @ 0.2 -> Custom built @ 0.45 / Bespoke -> Product @ 0.7 -> Commodity @ 1.0\n' +
    'anchor Business [0.95, 0.63]\nanchor Public [0.95, 0.78]\n' +
    'component Cup of Tea [0.79, 0.61] label [19, -4]\ncomponent Cup [0.73, 0.78] (buy)\ncomponent Tea [0.63, 0.81] (outsource) inertia\n' +
    'component Hot Water [0.52, 0.80]\ncomponent Water [0.38, 0.82] (market)\ncomponent Kettle [0.43, 0.35] (build)\ncomponent Power [0.1, 0.7]\n' +
    'Business -> Cup of Tea\nPublic -> Cup of Tea\nCup of Tea -> Cup\nCup of Tea +> Tea ; leaf\nCup of Tea -.-> Hot Water\nHot Water -> Water\nHot Water -> Kettle\nKettle +<> Power\n' +
    'evolve Kettle 0.62\nevolve Power 0.89\nnote "Standardising power allows Kettles to evolve faster" [0.30, 0.49]\n' +
    'annotations [0.97, 0.20]\nannotation 1,[0.48, 0.85] "Standardising power"\nannotation 2,[0.33, 0.79] "Hot water is obvious"\n' +
    'accelerator Openness [0.4, 0.4]\ndeaccelerator Inertia [0.6, 0.2]\n';
  const pipeline =
    'wardley-beta\ncomponent Database [0.40, 0.60]\npipeline Database {\n  component "File System" [0.25]\n  component "SQL DB" [0.50] label [-10, 12]\n  component NoSQL [0.70]\n}\n' +
    'Database -> NoSQL\n';
  // A name with an icon or with math is a quoted one: the bare name has no colon or dollar.
  const icons = 'wardley-beta\ncomponent "fa:fa-car Car" [0.5, 0.5]\nnote "mdi:home home" [0.3, 0.3]\nanchor "len:例え😀 icon" [0.9, 0.9]\n';
  const math = 'wardley-beta\ncomponent "$$x^2$$" [0.5, 0.5]\nnote "$$html:y$$ and text" [0.3, 0.3]\naccelerator "$$fail$$" [0.2, 0.2]\n';
  const svgLength = neutral(upstream.render(map).svg, name).length;
  return [
    [map, { maxWidth: 1 }],
    [map, { maxWidth: 200 }],
    [map, { maxWidth: 400 }],
    [map, { maxWidth: 640 }],
    [map, { maxWidth: 2000 }],
    [pipeline, { maxWidth: 300 }],
    [pipeline, {}],
    [map, { limit: map.length - 1 }],
    [map, { outputLimit: svgLength }],
    [map, { outputLimit: 1000 }],
    [map, { responsive: false }],
    [map, { config: { 'wardley-beta': { showGrid: true, width: 500, height: 400 } } }],
    [map, { config: { 'wardley-beta': { width: 0.5, height: 2e6, showGrid: 'yes' } } }],
    [map, { config: { 'wardley-beta': 'none' } }],
    [map, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [map, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
    [math, { math: true, fontSize: 24, maxWidth: 200 }],
  ];
}

function infoCases() {
  const plain = 'info\n';
  const titled = 'info showInfo\ntitle A title that is longer than the version under it by some way\naccTitle: t\naccDescr: d\n';
  const icons = 'info\ntitle fa:fa-car Car and mdi:home home and len:例え😀 icon\n';
  const math = 'info\ntitle $$x^2$$ and $$html:y$$ and $$fail$$\n';
  const svgLength = neutral(upstream.render(titled).svg, name).length;
  return [
    [plain, {}],
    [titled, { maxWidth: 1 }],
    [titled, { maxWidth: 200 }],
    [titled, { limit: titled.length - 1 }],
    [titled, { outputLimit: svgLength }],
    [titled, { outputLimit: 100 }],
    [titled, { responsive: false }],
    [titled, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [titled, { fontSize: 7.5, padding: 0 }],
    [titled, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [titled, { config: { info: { showInfo: true } } }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
  ];
}

function railroadCases() {
  const ebnf =
    'railroad-ebnf-beta\ntitle "Expressions of a small language with a long title"\n' +
    'expression = term , { ( "+" | "-" ) , term } ;\nterm = factor , { ( "*" | "/" ) , factor } ;\n' +
    'factor = number | identifier | "(" , expression , ")" | ? any other thing ? ;\n' +
    'statement = "let" , identifier , "=" , expression , ";" , [ "where" , identifier ] , "end" , "of" , "the" , "statement" ;\n';
  const abnf = 'railroad-abnf-beta\nrule = 2*4"a" / *b / 3c / 1*1d ( e / f ) [ g ] ;\nlong = "one" "two" "three" "four" "five" "six" "seven" "eight" "nine" "ten" ;\n';
  const peg = 'railroad-peg-beta\naccTitle: t\naccDescr: d\nr <- &a b? c* d+ !( e / f ) . "g" ;\n';
  const ir = 'railroad-beta\nr = sequence(terminal("  a  "), nonterminal("b"), special("c"), zeroOrMore(choice(terminal("x"), terminal("y"))));\n';
  const svgLength = neutral(upstream.render(ebnf).svg, name).length;

  return [
    [ebnf, { maxWidth: 1 }],
    [ebnf, { maxWidth: 200 }],
    [ebnf, { maxWidth: 320 }],
    [ebnf, { maxWidth: 480 }],
    [ebnf, { maxWidth: 2000 }],
    [abnf, { maxWidth: 250 }],
    [abnf, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [peg, { responsive: false, idPrefix: 'p' }],
    [ebnf, { limit: ebnf.length - 1 }],
    [ebnf, { outputLimit: svgLength }],
    [ebnf, { outputLimit: 1000 }],
    [ebnf, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [ir, { config: { railroad: { fontSize: 18, padding: 4, horizontalSeparation: 30, verticalSeparation: 20, arcRadius: 14, markerRadius: 6, strokeWidth: 2 } } }],
    [ir, { config: { railroad: { showMarkers: false, arcRadius: 1000, padding: 0 } } }],
    [ebnf, { maxWidth: 300, config: { railroad: { horizontalSeparation: 4, arcRadius: 3 } } }],
    [abnf, { config: { railroad: 'none' } }],
    [ir, { config: { railroad: { fontSize: -1, padding: -5, strokeWidth: 500 } } }],
  ];
}

function eventmodelingCases() {
  const model =
    '---\ntitle: Cart and checkout, from the first click to the order\n---\neventmodeling\n' +
    'tf 01 ui CartUI\ntf 02 cmd AddItem [[AddItem01]]\ntf 03 evt ItemAdded { description: string, price: number }\n' +
    'tf 04 rmo CartItems ->> 03\ntf 05 pcr Inventory.Processor\nrf 06 evt Inventory.Changed\ntf 07 cmd Checkout ->> 01 ->> 04\ntf 08 evt OrderPlaced\n' +
    'data AddItem01 {\n  description: \'john\'\n  image: \'avatar_john\'\n  price: 20.4\n}\n' +
    'note 03 {\n  An item is added to the cart, and the read model shows it at once.\n}\n' +
    'gwt 07 given evt ItemAdded when cmd Checkout then evt OrderPlaced\n';
  const small = 'eventmodeling\ntf 01 ui A\ntf 02 cmd B\ntf 03 evt C\n';
  const svgLength = neutral(upstream.render(model).svg, name).length;
  return [
    [model, { maxWidth: 1 }],
    [model, { maxWidth: 200 }],
    [model, { maxWidth: 320 }],
    [model, { maxWidth: 500 }],
    [model, { maxWidth: 639 }],
    [model, { maxWidth: 640 }],
    [model, { maxWidth: 400, autoDirection: false }],
    [model, { maxWidth: 700, directionBreakpoint: 800 }],
    [model, { maxWidth: 300, padding: 30, fontSize: 20 }],
    [model, { fontSize: 11, padding: 0 }],
    [model, { idPrefix: 'x-', responsive: false }],
    [model, { config: { eventmodeling: { useMaxWidth: false } } }],
    [model, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [model, { limit: model.length - 1 }],
    [model, { outputLimit: svgLength }],
    [model, { outputLimit: 1000 }],
    [small, { maxWidth: 100 }],
  ];
}

function treemapCases() {
  const model =
    '---\ntitle: Spending by team and by quarter, in thousands of dollars\n---\ntreemap-beta\n' +
    'classDef hot fill:#e45756,color:#fff\nclassDef big font-size:20px\n' +
    '"Engineering"\n  "Platform"\n    "Servers": 1200\n    "Storage": 340.5:::hot\n  "Product": 870\n' +
    '"Marketing"\n  "Ads": 450:::big\n  "Events": 120\n  "Content": 60\n"Sales": 990\n"Support": 15\n"Legal": 2\n';
  const svgLength = neutral(upstream.render(model).svg, name).length;
  return [
    [model, { maxWidth: 1 }],
    [model, { maxWidth: 150 }],
    [model, { maxWidth: 300 }],
    [model, { maxWidth: 640 }],
    [model, { maxWidth: 2000 }],
    [model, { fontSize: 20, padding: 30 }],
    [model, { fontSize: 10, padding: 0 }],
    [model, { idPrefix: 'x-', responsive: false }],
    [model, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [model, { config: { treemap: { valueFormat: '$0,0', nodeWidth: 30, nodeHeight: 20 } } }],
    [model, { config: { treemap: { valueFormat: '.1%', padding: 12, diagramPadding: 40 } } }],
    [model, { config: { treemap: { valueFormat: '.3~e', showValues: true } } }],
    [model, { config: { treemap: { showValues: false, useMaxWidth: false } } }],
    [model, { maxWidth: 300, config: { treemap: { nodeWidth: 400, nodeHeight: 400 } } }],
    [model, { padding: 3, config: { treemap: { diagramPadding: 100 } } }],
    [model, { limit: model.length - 1 }],
    [model, { outputLimit: svgLength }],
    [model, { outputLimit: 1000 }],
  ];
}

function cynefinCases() {
  const full =
    'cynefin-beta\ntitle Strategy\ncomplex\n  "Market research"\n  "New product"\ncomplicated\n  "Competitive analysis"\nclear\n  "Standard pricing"\nchaotic\n  "Crisis management"\nconfusion\n  "One" "Two" "Three" "Four"\n' +
    'complex --> complicated : "Pattern identified"\ncomplicated --> clear : "Codified"\nclear --> chaotic : "Complacency"\nchaotic --> complex : "Stabilized"\ncomplex --> clear\nclear --> complex\nconfusion --> chaotic : "x"\n';
  const long = 'cynefin-beta\ncomplex\n  "An item with a label that is long enough to wrap at two hundred pixels of width"\nclear --> complex : "a transition label that is long enough to wrap too"\n';
  const icons = 'cynefin-beta\ncomplex\n  "fa:fa-car car"\n  "len:例え😀 icon"\ncomplex --> clear : "mdi:home home"\n';
  const svgLength = neutral(upstream.render(full).svg, name).length;
  return [
    [full, { maxWidth: 200 }],
    [full, { maxWidth: 2000 }],
    [full, { fontSize: 20 }],
    [full, { fontSize: 11, padding: 30 }],
    [full, { idPrefix: 'x-' }],
    [full, { idPrefix: '' }],
    [full, { responsive: false }],
    [full, { limit: full.length - 1 }],
    [full, { outputLimit: svgLength }],
    [full, { outputLimit: 1000 }],
    [full, { config: { cynefin: { width: 300, height: 200, boundaryAmplitude: 30, seed: 42 } } }],
    [full, { config: { cynefin: { showDomainDescriptions: false, seed: -7.5, boundaryAmplitude: 0 } } }],
    [full, { config: { cynefin: { width: 99, height: 20000, boundaryAmplitude: 51, seed: 1e16 } } }],
    [full, { config: { cynefin: 'none' } }],
    [long, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [long, { maxWidth: 300, fontSize: 24 }],
    [icons, {}],
    [icons, { icons: true }],
  ];
}

function treeViewCases() {
  const tree =
    'treeView-beta\ntitle Project files\nproject/\n  src/ :::highlight\n    main.ts ## the entry point of the program\n    lib/\n      helpers.ts icon(fa:fa-car)\n      a-file-with-a-long-name-that-needs-room.ts\n' +
    '    index.html icon()\n  README.md ## read me first, it is long enough to wrap somewhere\n  package.json\n  docs/\n    guide.md\n';
  const boxed = 'treeView-beta\nroot/\n├── a/\n│   ├── b.txt\n│   └── c.txt ## note\n└── d.txt :::highlight\n';
  const icons = 'treeView-beta\napp/\n  len:例え😀\n  icon.svg icon(mdi:home)\n  notes.md icon(empty:x)\n';
  const svgLength = neutral(upstream.render(tree).svg, name).length;
  return [
    [tree, { maxWidth: 100 }],
    [tree, { maxWidth: 200 }],
    [tree, { maxWidth: 300 }],
    [tree, { maxWidth: 2000 }],
    [tree, { fontSize: 20, padding: 30 }],
    [tree, { idPrefix: 'x-' }],
    [tree, { responsive: false }],
    [tree, { limit: tree.length - 1 }],
    [tree, { outputLimit: svgLength }],
    [tree, { outputLimit: 1000 }],
    [tree, { monospace: ['files'] }],
    [tree, { monospace: ['files'], maxWidth: 250, fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [tree, { config: { treeView: { showIcons: true, paddingX: 20, paddingY: 10, rowIndent: 40, lineThickness: 3 } } }],
    [tree, { config: { treeView: { showIcons: true, defaultIconPack: 'mdi', filenameIcons: { 'package.json': 'npm', 'README.md': 'none' }, extensionIcons: { '.ts': 'typescript', md: 'markdown', html: '' } } } }],
    [tree, { config: { treeView: { paddingX: 101, rowIndent: -1, lineThickness: 0.1 } }, maxWidth: 150 }],
    [boxed, { maxWidth: 120 }],
    [boxed, { config: { treeView: { showIcons: true } }, icons: true }],
    [icons, {}],
    [icons, { icons: true }],
    [icons, { icons: true, config: { treeView: { showIcons: true } } }],
  ];
}

function ishikawaCases() {
  const fish =
    '---\ntitle: Why the build is slow\n---\nishikawa-beta\nThe build takes an hour\n  People\n    Not enough reviewers\n      Holidays\n    New hires\n  Process\n    Manual release steps that take a long time to finish\n' +
    '  Tools\n    Old compiler\n      No cache\n        Disk is full\n    Slow tests\n  Machines\n  Materials\n    Big assets\n';
  const plain = 'ishikawa-beta\nEffect\n  A\n    a1\n  B\n';
  const svgLength = neutral(upstream.render(fish).svg, name).length;
  return [
    [fish, { maxWidth: 1 }],
    [fish, { maxWidth: 200 }],
    [fish, { maxWidth: 400 }],
    [fish, { maxWidth: 639 }],
    [fish, { maxWidth: 640 }],
    [fish, { maxWidth: 2000 }],
    [fish, { maxWidth: 300, autoDirection: false }],
    [fish, { maxWidth: 700, directionBreakpoint: 800 }],
    [fish, { maxWidth: 300, directionBreakpoint: 200 }],
    [fish, { fontSize: 20, padding: 30 }],
    [fish, { fontSize: 11, maxWidth: 250 }],
    [fish, { idPrefix: 'x-' }],
    [fish, { responsive: false }],
    [fish, { limit: fish.length - 1 }],
    [fish, { outputLimit: svgLength }],
    [fish, { outputLimit: 1000 }],
    [fish, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [plain, { maxWidth: 100 }],
    [plain, { config: { ishikawa: { x: 1 } } }],
  ];
}

function vennCases() {
  const three =
    'venn-beta\ntitle Three sets with a title that is long\nset A["Alpha with a long label"]:20\nset B["Beta"]:12\nset C["Gamma"]\nunion A,B["AB"]:4\nunion B,C:2\nunion A,C\nunion A,B,C["all three"]\n' +
    '  text t1["a text in the middle"]\nstyle A fill:#ff0000, fill-opacity:0.4, color:white\nstyle A,B fill:blue, stroke:black\nstyle t1 color:red\n';
  const many =
    'venn-beta\nset A\nset B\nset C\nset D\nset E:30\nunion A,B\nunion B,C\nunion C,D:1\nunion D,E\nunion A,E\nunion A,C,E\nstyle A,C,E fill:#0f0\ntext A,B note["<b>bold</b> text"]\n';
  const icons = 'venn-beta\nset A["fa:fa-car Car"]\nset B["mdi:home home"]\nunion A,B["len:例え😀 icon"]\n';
  const math = 'venn-beta\nset A["$$x^2$$"]\nset B["$$html:y$$ and text"]\nunion A,B["$$fail$$"]\n';
  const svgLength = neutral(upstream.render(three).svg, name).length;
  return [
    [three, {}],
    [three, { maxWidth: 200 }],
    [three, { maxWidth: 600 }],
    [three, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [three, { fontSize: 11 }],
    [three, { responsive: false }],
    [three, { limit: three.length - 1 }],
    [three, { outputLimit: svgLength }],
    [three, { outputLimit: 1000 }],
    [three, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo', monospace: ['members'] }],
    [three, { config: { venn: { useMaxWidth: false } } }],
    [many, {}],
    [many, { fontSize: 24, padding: 0 }],
    [icons, {}],
    [icons, { icons: true }],
    [math, {}],
    [math, { math: true }],
  ];
}

function packetCases() {
  const tcp =
    'packet-beta\ntitle TCP Packet with a title that is long enough to wrap\naccTitle: TCP\naccDescr: The fields of a TCP header\n0-15: "Source Port"\n16-31: "Destination Port"\n32-63: "Sequence Number"\n' +
    '64-95: "Acknowledgment Number"\n96-99: "Data Offset"\n100-105: "Reserved"\n106: "URG"\n107: "ACK"\n108: "PSH"\n109: "RST"\n110: "SYN"\n111: "FIN"\n112-127: "Window"\n128-143: "Checksum"\n144-159: "Urgent Pointer"\n160-191: "(Options and Padding)"\n192-255: "Data (variable length)"\n';
  const split = 'packet\n0-10: "a field that runs over a row"\n11-60: "another long one &amp; more"\n+3: "x"\n+70: "the rest of it"\n';
  const svgLength = neutral(upstream.render(tcp).svg, name).length;
  return [
    [tcp, {}],
    [tcp, { maxWidth: 200 }],
    [tcp, { maxWidth: 320 }],
    [tcp, { maxWidth: 500 }],
    [tcp, { maxWidth: 639 }],
    [tcp, { maxWidth: 700 }],
    [tcp, { maxWidth: 300, autoDirection: false }],
    [tcp, { maxWidth: 700, directionBreakpoint: 900 }],
    [tcp, { fontSize: 20, padding: 30, idPrefix: 'x-' }],
    [tcp, { responsive: false }],
    [tcp, { limit: tcp.length - 1 }],
    [tcp, { outputLimit: svgLength }],
    [tcp, { outputLimit: 1000 }],
    [tcp, { fontFamily: 'Georgia, serif', fontFamilyMono: 'Menlo' }],
    [tcp, { config: { packet: { bitsPerRow: 16, bitWidth: 20, rowHeight: 40, paddingX: 2, paddingY: 10 } } }],
    [tcp, { config: { packet: { showBits: false, bitOrder: 'descending' } }, maxWidth: 260 }],
    [split, { maxWidth: 150 }],
    [split, { config: { packet: { bitsPerRow: 8 } }, maxWidth: 400 }],
    [split, { config: { packet: { bitsPerRow: 64, bitWidth: 6 } } }],
  ];
}


// The list of each type, which writes `expected/<type>-options.json`.
const OPTION_CASES = {
  flowchart: flowchartCases,
  sequence: sequenceCases,
  class: classCases,
  state: stateCases,
  er: erCases,
  pie: pieCases,
  gantt: ganttCases,
  gitGraph: gitGraphCases,
  mindmap: mindmapCases,
  timeline: timelineCases,
  journey: journeyCases,
  xychart: xychartCases,
  quadrantChart: quadrantCases,
  requirement: requirementCases,
  c4: c4Cases,
  sankey: sankeyCases,
  block: blockCases,
  packet: packetCases,
  kanban: kanbanCases,
  architecture: architectureCases,
  radar: radarCases,
  treemap: treemapCases,
  info: infoCases,
  agentflow: agentflowCases,
  usecase: usecaseCases,
  railroad: railroadCases,
  treeView: treeViewCases,
  venn: vennCases,
  cynefin: cynefinCases,
  wardley: wardleyCases,
  swimlane: swimlaneCases,
  ishikawa: ishikawaCases,
  eventmodeling: eventmodelingCases,
};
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
