// Makes model.json, the expected models of the model test (model_test.odin of the library's
// top package): for each input, the flowchart model that the upstream TypeScript parses from
// it (its preprocessing, `parseFlowchart` and `FlowDb`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-strip-types \
//     markdown-core/pkg/diagram/diagrams/flowchart/testdata/make_model.mjs <upstream repository>
//
// The inputs are the flowchart cases of oracle/expected/flowchart.json, the inputs that the
// upstream's flowchart tests (tests/flowchart, tests/compat/flowchart) give to the parser and
// that the cases do not have, and the inputs of `EXTRA` below. The upstream is TypeScript,
// which Node runs when it only has to strip the types: the script copies `src` and the tests to
// a temporary folder, and there makes each `const enum` an object and each `.js` import a `.ts`
// one.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = process.argv[2];
if (!repo) {
  console.error('usage: node --experimental-strip-types make_model.mjs <upstream repository>');
  process.exit(2);
}

// The copy that Node can run.
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'flow-model-'));
// The copy goes when the script ends, also when a step throws.
process.on('exit', () => fs.rmSync(work, { recursive: true, force: true }));
function patch(file) {
  let t = fs.readFileSync(file, 'utf8');
  t = t.replace(/(from\s+|import\s*\(\s*|import\s+)(['"])(\.[^'"]*?)\.js\2/g, '$1$2$3.ts$2');
  t = t.replace(/(export\s+)?const enum (\w+)\s*\{([^}]*)\}/g, (all, ex, name, body) => {
    let n = 0;
    const values = {};
    const parts = [];
    for (let item of body.replace(/\/\/.*$/gm, '').replace(/\/\*[\s\S]*?\*\//g, '').split(',')) {
      item = item.trim();
      if (!item) continue;
      const m = /^(\w+)\s*(?:=\s*(.+))?$/s.exec(item);
      if (m[2] !== undefined) n = Function('return (' + m[2].replace(/\b[A-Za-z_]\w*\b/g, (id) => values[id]) + ')')();
      values[m[1]] = n;
      parts.push(`${m[1]}: ${n}`);
      n++;
    }
    return `${ex ?? ''}const ${name} = { ${parts.join(', ')} } as const;`;
  });
  // A parameter property is not plain type syntax.
  t = t.replace(/constructor\(readonly (\w+): (\w+)\) \{\}/g, '$1: $2;\n  constructor($1: $2) { this.$1 = $1; }');
  // The specs import their helpers from vitest; here they are globals.
  t = t.replace(/^import \{([^}]*)\} from 'vitest';$/gm, 'const {$1} = globalThis.__vitest;');
  fs.writeFileSync(file, t);
}
function copy(from, to) {
  fs.cpSync(from, to, { recursive: true });
  const walk = (dir) => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const f = path.join(dir, e.name);
      if (e.isDirectory()) walk(f);
      else if (/\.[jt]s$/.test(f)) patch(f);
    }
  };
  walk(to);
}
copy(path.join(repo, 'src'), path.join(work, 'src'));
copy(path.join(repo, 'tests/flowchart'), path.join(work, 'tests/flowchart'));
copy(path.join(repo, 'tests/compat/flowchart'), path.join(work, 'tests/compat/flowchart'));
// The specs import `.js` files of their own folder, which are now `.ts` only for TypeScript.
for (const dir of ['tests/compat/flowchart']) {
  for (const f of fs.readdirSync(path.join(work, dir))) {
    if (!f.endsWith('.js')) continue;
    const file = path.join(work, dir, f);
    fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replace(/'\.\/adapter\.js'/g, "'./adapter.ts'"));
  }
}
// Record what the tests give to the parser.
const parserFile = path.join(work, 'src/diagrams/flowchart/parser.ts');
fs.writeFileSync(
  parserFile,
  fs
    .readFileSync(parserFile, 'utf8')
    .replace(/(export function parseFlowchart\(source: string, db: FlowDb\): void \{)/, '$1\n  globalThis.__flowInputs?.push(source);')
);

const { register, parse, detectType } = await import(pathToFileURL(path.join(work, 'src/core.ts')).href);
const { flowchart } = await import(pathToFileURL(path.join(work, 'src/diagrams/flowchart/index.ts')).href);
register(flowchart);

// A runner with just enough of vitest to run the tests and see their inputs. Their checks pass
// whatever the values are.
async function harvest() {
  const anything = new Proxy(function () {}, {
    get: (_t, key) => (key === 'then' ? undefined : anything),
    // `expect(() => parse(source)).toThrow()`: the callback runs, so its input is seen too.
    apply: (_t, _this, args) => {
      if (typeof args[0] === 'function') {
        try {
          args[0]();
        } catch {}
      }
      return anything;
    },
  });
  const root = { hooks: [], parent: null };
  let suite = root;
  const tests = [];
  const describe = (_name, fn) => {
    const s = { hooks: [], parent: suite };
    suite = s;
    try {
      fn();
    } finally {
      suite = s.parent;
    }
  };
  const it = (_name, fn) => {
    if (typeof fn === 'function') tests.push({ fn, suite });
  };
  it.each = (rows) => (name, fn) => {
    for (const row of rows) it(name, () => (Array.isArray(row) ? fn(...row) : fn(row)));
  };
  it.skip = () => {};
  describe.each = (rows) => (name, fn) => {
    for (const row of rows) describe(name, () => (Array.isArray(row) ? fn(...row) : fn(row)));
  };
  describe.skip = () => {};
  const beforeEach = (fn) => suite.hooks.push(fn);
  const g = globalThis;
  g.__vitest = { describe, it, test: it, expect: anything, beforeEach, afterEach: () => {}, vi: anything };
  Object.assign(g, g.__vitest, { beforeAll: (fn) => fn(), afterAll: () => {} });
  g.__flowInputs = [];
  const files = [
    ...fs.readdirSync(path.join(work, 'tests/compat/flowchart')).filter((f) => /\.spec\.[jt]s$/.test(f)).map((f) => `tests/compat/flowchart/${f}`),
    'tests/flowchart/parser.test.ts',
  ].sort();
  for (const file of files) {
    tests.length = 0;
    await import(pathToFileURL(path.join(work, file)).href);
    for (const t of tests) {
      const chain = [];
      for (let s = t.suite; s; s = s.parent) chain.unshift(...s.hooks);
      try {
        for (const hook of chain) await hook();
        await t.fn();
      } catch {}
    }
  }
  const found = g.__flowInputs;
  g.__flowInputs = undefined;
  return found;
}

// Canonical text of a value: undefined, null, true, n:<number>, a JSON string, [..], {..} with
// the keys in the order of `Object.keys`.
const q = JSON.stringify;
function val(v) {
  if (v === undefined) return 'undefined';
  if (v === null) return 'null';
  if (typeof v === 'boolean') return String(v);
  if (typeof v === 'number') return 'n:' + String(v);
  if (typeof v === 'string') return q(v);
  if (Array.isArray(v)) return '[' + v.map(val).join(',') + ']';
  return '{' + Object.keys(v).map((k) => q(k) + ':' + val(v[k])).join(',') + '}';
}
const rec = (pairs) => '{' + pairs.map(([k, v]) => q(k) + ':' + v).join(',') + '}';
const list = (items, f) => '[' + items.map(f).join(',') + ']';
const fields = (o, names) => rec(names.map((k) => [k, val(o[k])]));

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['defaultEdgeStyle', val(db.defaultEdgeStyle)],
    ['defaultInterpolate', val(db.defaultInterpolate)],
    [
      'nodes',
      list([...db.nodes.values()], (n) =>
        fields(n, [
          'id',
          'text',
          'labelType',
          'type',
          'styles',
          'classes',
          'dir',
          'props',
          'link',
          'linkTarget',
          'icon',
          'form',
          'pos',
          'img',
          'constraint',
          'assetWidth',
          'assetHeight',
        ])
      ),
    ],
    [
      'edges',
      list(db.edges, (e) =>
        fields(e, [
          'start',
          'end',
          'type',
          'text',
          'labelType',
          'stroke',
          'length',
          'style',
          'classes',
          'id',
          'isUserDefinedId',
          'interpolate',
          'animate',
          'animation',
        ])
      ),
    ],
    ['classes', list([...db.classes.values()], (c) => fields(c, ['id', 'styles', 'textStyles']))],
    ['subgraphs', list(db.subgraphs, (s) => fields(s, ['id', 'nodes', 'title', 'classes', 'dir', 'labelType', 'metadata']))],
    ['tooltips', list([...db.tooltips.entries()], ([k, v]) => '[' + q(k) + ',' + q(v) + ']')],
  ]);
}

// Only an error of the parser is a case: an error of `dumpModel` stops the script before
// it writes the file.
function dump(source) {
  let db;
  try {
    db = parse(source);
  } catch (error) {
    return rec([
      ['code', q(error.code ?? 'internal')],
      ['message', q(String(error.message))],
      ['line', val(error.line ?? 0)],
      ['column', val(error.column ?? 0)],
    ]);
  }
  return dumpModel(db);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, metadata, the edge limit, and positions mapped back over trimmed braces.
const big = 'graph TD\n' + Array.from({ length: 75 }, (_, i) => 'a' + i).join(' & ') + ' --> ' + Array.from({ length: 70 }, (_, i) => 'b' + i).join(' & ') + '\n';
const EXTRA = [
  'graph TD\n😀A --> B\n  C[😀 x] --> D(\n',
  'graph TD\n  😀😀 --> B\n',
  'graph TD\nA --> B\u2028direction LR\n',
  'graph TD\nA --> B direction\n TB x\n',
  'graph TD\nsubgraph S\ndirection\u3000BT\nA\nend\n',
  'graph TD\nclick A href\u00a0"http://x"\n',
  'graph TD\nA["\\""]-->B[\'"\']\nC("")\n',
  'graph TD\nA["x"] --> B\nA@{ shape: rect, label: "", icon: "fa:x", w: [5], h: true, img: "x.png", pos: t, constraint: on, form: circle }\n',
  'graph TD\nA@{ shape: Rect }\n',
  'graph TD\nA@{ shape: foo_bar }\n',
  'graph TD\nA@{ shape: nope }\n',
  'graph TD\nA@{ label: 5, labelType: string }\n',
  'graph TD\nA@{ label: "a\n  b" }\n',
  'graph TD\nA@{ x: [ }\n',
  'graph TD\nA e1@--> B\ne1@{ curve: 0, animate: null, animation: fast }\n',
  'graph TD\nA e1@--> B\ne1@{ curve: 7 }\nlinkStyle 0 interpolate basis\n',
  'graph TD\nA-->B\nA-->C\nlinkStyle 0,1 stroke:red\nlinkStyle 99999999999999999999999 stroke:red\n',
  'graph TD\nA-->B\nlinkStyle 007 stroke:red\n',
  'graph TD\nlinkStyle default stroke:red,fill:blue\nA-->B\n',
  'graph TD\nlinkStyle 0 stroke:red\n',
  'graph TD\nA-->B\nlinkStyle 0 interpolate basis\nlinkStyle default interpolate linear\nA-->C\n',
  big,
  'graph TD\nA --> B }   \n  C }\n D\n x ¦\n',
  'graph TD\nA{ x }  \n   B -->\n',
  'graph TD\nA["&amp; #9829; #quot;"] --> B ¦\n',
  '---\ntitle: Hello\nconfig:\n  flowchart:\n    inheritDir: true\n---\nflowchart LR\nsubgraph S\nA\nend\nsubgraph T\ndirection TB\nB\nend\n',
  '---\nconfig:\n  flowchart:\n    inheritDir: "true"\n---\nflowchart LR\nsubgraph S\nA\nend\n',
  'graph TD\nsubgraph a b\nA\nend\nsubgraph a b\nB\nend\nsubgraph x[t]\nend\nsubgraph x[u]\nC\nend\nx:::k\nclass x,A z\n',
  'graph TD\nsubgraph S\naccTitle: hi\naccDescr: there\nA\nend\n',
  'graph TD\naccDescr {\n  one\n\n   two\n}\naccTitle:   t  \n',
  'graph TD\nclassDef a,b fill:red\\,blue,color:green,stroke:fill\nclassDef a color:x\n',
  'graph TD\nclick A,B "u" "t1"\nclick A cb "t2"\nclick C call f() "t3"\nclick D call g(a,b)\nclick E href "x" _top\nclick F "x" "y" _parent\nA\n',
  'graph TD\nA -. x .-> B\nC == y ==> D\nE -- z --- F\nG <-- w --> H\nI x-- v --x J\nK o== u ==o L\nM --- N\nO ---> P\nQ ~~~~ R\nS -.-> T\nU <-.-> V\nW -- a ==> X\n',
  'graph TD\nA-->|x|B\nA-->|"y"|B\nA-->|"`z`"|B\nA --o B\nA --x B\nA<--->B\nA--------->B\n',
  'graph TD\nA(-x-)\nB(((y)))\nC((z))\nD[[w]]\nE[(v)]\nF[/u/]\nG[\\t\\]\nH[/s\\]\nI[\\r/]\nJ>q]\nK{{p}}\nL{o}\nM[|a:b|n]\nN([m])\n',
  'graph TD\nA["`**bold** _x_`"] --> B\n',
  'graph\nA-->B\n',
  'graph TD;A-->B;',
  'flowchart-elk TB\nA\n',
  'graph >\nA\n',
  'graph v\nA\n',
  'graph TD\n  A & B@{ shape: circle } & C --> D\n',
  'graph TD\n  A@{ shape: circle } B\n',
  'graph TD\nA ---> B\nA ---> B\nA ---> B\nA e@---> B\nA e@---> B\n',
  'graph TD\nA --> B & C --> D\n',
  'graph TD\nsubgraph\nA\nend\nsubgraph\nB\nend\n',
  'graph TD\nsubgraph A\nA\nend\n',
  'graph TD\nstyle Z fill:#f00\nZ\n',
  'graph TD\nA["x"]\nA\nA[y]\n',
  'graph TD\n A["  \\"q\\"  "]\n',
  'graph TD\n"A" --> B\n',
  'graph TD\nA -->\n',
  'graph TD\nsubgraph S\nA\n',
  'graph TD\nA-- text\n',
  'graph TD\nA --> B\nend\nC\n',
  'graph TD\n\u00e9\u00e8 --> \u4e2d\u6587\n',
  'graph TD\nA[x \u2028 y] --> B\n',
  'graph TD\n %% comment\nA --> B %% not\n',
  'graph TD\nA@{ shape: rect\n  label: "two\n  lines" }\n',
  'graph TD\nA@{ "shape": "rect" }\nB@{ label: "a\\nb" }\n',
  'graph TD\nA{x}   \n  \t \nB ¦\n',
  'graph TD\nA{x} \u3000 \nB -->\n',
  'graph TD\nA@{ shape: rect }   \nC{d}  \nB[x\n',
  'graph TD\nA{é}  \n😀 --> ¦\n',
  'graph TD\nA{x}  \nB{y}\t\nC((¦\n',
];

// The limit of the source, in UTF-16 units, as `length` counts: an input over it is an error
// of the limit, which the model test checks with an input that it makes, so the file does not
// need to hold one.
const LIMIT = 50000;
// The word that names the upstream becomes "diagram" in each input, as in oracle/make.mjs.
const { name, version } = JSON.parse(fs.readFileSync(path.join(repo, 'package.json'), 'utf8'));
const neutralInput = (source) => source.replace(new RegExp(name, 'gi'), 'diagram');

const oracle = JSON.parse(fs.readFileSync(path.join(here, '../../../oracle/expected/flowchart.json'), 'utf8'));
const sources = oracle.cases.map((c) => neutralInput(c.source)).filter((source) => source.length <= LIMIT);
const known = new Set(sources);
const extra = new Set();
for (let input of await harvest()) {
  if (typeof input !== 'string') continue;
  input = neutralInput(input);
  if (known.has(input) || input.length > LIMIT) continue;
  let type = null;
  try {
    type = detectType(input);
  } catch {}
  if (type === 'flowchart') extra.add(input);
}
for (let input of EXTRA) {
  input = neutralInput(input);
  if (!known.has(input) && input.length <= LIMIT) extra.add(input);
}
const all = [...sources, ...[...extra].sort()];
const cases = all.map((source) => ({ source, model: dump(source) }));
fs.writeFileSync(path.join(here, 'model.json'), JSON.stringify({ version, cases }, null, 1) + '\n');
console.log(`${cases.length} cases (${sources.length} of the oracle, ${extra.size} from the tests and EXTRA), ${cases.filter((c) => c.model.startsWith('{"code"')).length} errors`);
