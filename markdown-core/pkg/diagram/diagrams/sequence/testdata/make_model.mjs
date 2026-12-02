// Makes model.json, the expected models of the sequence model test (model_test.odin of the
// library's top package): for each input, the sequence model that the upstream TypeScript
// parses from it (its preprocessing, `parseSequence` and `SeqDb`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-strip-types \
//     markdown-core/pkg/diagram/diagrams/sequence/testdata/make_model.mjs <upstream repository>
//
// The inputs are the sequence cases of oracle/expected/sequence.json, the inputs that the
// upstream's sequence tests (tests/compat/sequence, tests/render/sequence.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below. The upstream is TypeScript,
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
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'seq-model-'));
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
  // A parameter property is not plain type syntax: it becomes a parameter and an assignment.
  t = t.replace(/constructor\(([^)]*)\)\s*\{/g, (all, params) => {
    const names = [];
    const plain = params.split(',').map((p) => {
      const m = /^(\s*)((?:(?:private|public|protected|readonly)\s+)+)(\w+)/.exec(p);
      if (!m) return p;
      names.push(m[3]);
      return m[1] + p.slice(m[1].length + m[2].length);
    });
    if (!names.length) return all;
    return `constructor(${plain.join(',')}) {${names.map((n) => ` this.${n} = ${n};`).join('')}`;
  });
  // Node imports JSON only as a default export, with its type named.
  t = t.replace(/^import \{([^}]*)\} from (['"][^'"]*\.json['"]);$/gm, 'import __json from $2 with { type: "json" };\nconst {$1} = __json;');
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
copy(path.join(repo, 'tests/compat/sequence'), path.join(work, 'tests/compat/sequence'));
copy(path.join(repo, 'tests/support'), path.join(work, 'tests/support'));
copy(path.join(repo, 'tests/render'), path.join(work, 'tests/render'));
fs.cpSync(path.join(repo, 'tests/corpus'), path.join(work, 'tests/corpus'), { recursive: true });
// The full entry, which tests/render imports, reads the version from here.
fs.copyFileSync(path.join(repo, 'package.json'), path.join(work, 'package.json'));
// The specs import `.js` files of their own folder, which are now `.ts` only for TypeScript.
for (const dir of ['tests/compat/sequence']) {
  for (const f of fs.readdirSync(path.join(work, dir))) {
    if (!f.endsWith('.js')) continue;
    const file = path.join(work, dir, f);
    fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replace(/'\.\/adapter\.js'/g, "'./adapter.ts'"));
  }
}
// Record what the tests give to the parser: the source as a test wrote it, before the
// preprocessing took its directives (`%%{wrap}%%`) and its front matter out, so the case runs
// the whole path. The text that the parser got is a case too, as before: a source of its own
// for the port, with its entities already encoded. The config that the test gave in the
// options (`config: { sequence: { wrap: true } }`) goes with each of the two, and the case
// parses with it again.
const coreFile = path.join(work, 'src/core.ts');
const coreText = fs.readFileSync(coreFile, 'utf8');
if (!/^function parseSource\(/m.test(coreText)) throw new Error('parseSource was not found');
fs.writeFileSync(
  coreFile,
  coreText.replace(/^function parseSource\(/m, 'function parseSourceRecorded(') +
    `
function parseSource(text: string, limit?: number, maxEdges?: number, extra?: Config): Parsed {
  const outer = [globalThis.__seqSource, globalThis.__seqConfig];
  globalThis.__seqSource = text;
  globalThis.__seqConfig = extra;
  try {
    return parseSourceRecorded(text, limit, maxEdges, extra);
  } finally {
    [globalThis.__seqSource, globalThis.__seqConfig] = outer;
  }
}
`
);
const parserFile = path.join(work, 'src/diagrams/sequence/parser.ts');
const parserText = fs.readFileSync(parserFile, 'utf8');
const recorded = parserText.replace(/(export function parseSequence\(src: string, db: SeqBuilder\): void \{)/, '$1\n  for (const source of new Set([globalThis.__seqSource ?? src, src])) globalThis.__seqInputs?.push({ source, config: globalThis.__seqConfig });');
if (recorded === parserText) throw new Error('parseSequence was not found');
fs.writeFileSync(parserFile, recorded);

const { register, parse, detectType } = await import(pathToFileURL(path.join(work, 'src/core.ts')).href);
// The upstream's error class: an error of any other class while the tests run is one of this
// script, and stops it before it writes the file.
const errors = await import(pathToFileURL(path.join(work, 'src/errors.ts')).href);
const DiagramError = Object.values(errors).find((v) => typeof v === 'function' && v.prototype instanceof Error);
if (!DiagramError) throw new Error('the error class was not found');
const expected = (error) => {
  if (!(error instanceof DiagramError)) throw error;
};
const isClass = (f) => /^class[\s{]/.test(Function.prototype.toString.call(f));
const { sequence } = await import(pathToFileURL(path.join(work, 'src/diagrams/sequence/index.ts')).href);
register(sequence);

// A runner with just enough of vitest to run the tests and see their inputs. Their checks pass
// whatever the values are.
async function harvest() {
  const anything = new Proxy(function () {}, {
    get: (_t, key) => (key === 'then' ? undefined : anything),
    // `expect(() => parse(source)).toThrow()`: the callback runs, so its input is seen too. A
    // class (`toThrow(SomeError)`) is not a callback.
    apply: (_t, _this, args) => {
      if (typeof args[0] === 'function' && !isClass(args[0])) {
        try {
          args[0]();
        } catch (error) {
          expected(error);
        }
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
  g.__seqInputs = [];
  // The tests read the corpus by paths from the root of the repository.
  const cwd = process.cwd();
  process.chdir(work);
  const files = [
    ...fs.readdirSync(path.join(work, 'tests/compat/sequence')).filter((f) => /\.spec\.[jt]s$/.test(f)).map((f) => `tests/compat/sequence/${f}`),
    'tests/render/sequence.test.ts',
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
      } catch (error) {
        expected(error);
      }
    }
  }
  process.chdir(cwd);
  const found = g.__seqInputs;
  g.__seqInputs = undefined;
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
// A `Map` as a list of its entries, in order.
const entries = (map) => list([...map.entries()], ([k, v]) => '[' + q(k) + ',' + val(v) + ']');

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    [
      'actors',
      list([...db.actors.entries()], ([id, a]) =>
        rec([
          ['id', q(id)],
          // A box by its place in the list of boxes.
          ['box', val(a.box === undefined ? undefined : db.boxes.indexOf(a.box))],
          ...['name', 'description', 'wrap', 'prevActor', 'nextActor', 'details', 'type'].map((k) => [k, val(a[k])]),
          ['links', entries(a.links)],
          ['properties', entries(a.properties)],
        ])
      ),
    ],
    ['createdActors', entries(db.createdActors)],
    ['destroyedActors', entries(db.destroyedActors)],
    ['boxes', list(db.boxes, (b) => fields(b, ['name', 'wrap', 'fill', 'actorKeys']))],
    ['messages', list(db.messages, (m) => fields(m, ['id', 'from', 'to', 'message', 'wrap', 'type', 'activate', 'placement', 'centralConnection']))],
    ['notes', list(db.notes, (n) => fields(n, ['actor', 'placement', 'message', 'wrap']))],
  ]);
}

// Only an error of the parser is a case: an error of `dumpModel` stops the script before
// it writes the file.
function dump(source, config) {
  let db;
  try {
    db = parse(source, config === undefined ? {} : { config });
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
// line terminators, the menus of a participant, its config, boxes and their colors, and the
// errors of the model.
const EXTRA = [
  'sequenceDiagram\n😀A->>B: x\n  C->>D\n',
  'sequenceDiagram\n  😀😀->>B: hi\nNote over 😀😀: n\n',
  'sequenceDiagram\nA->>B: x\u2028y\n',
  'sequenceDiagram\nparticipant\u3000A\nA\u00a0->>B: x\n',
  'sequenceDiagram\ntitle\u3000Hello there\ntitle: legacy\n',
  'sequenceDiagram\ntitle\n',
  'sequenceDiagram\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'sequenceDiagram\naccDescr: d\nA->>B: x\n',
  'sequenceDiagram\nlinks A: {"a": "https://x", "b": 1, "2": [1, {"c": null}]}\nparticipant A\nlinks A: {"a": "https://x", "b": 1, "2": [1, {"c": null}]}\n',
  'sequenceDiagram\nparticipant A\nlinks A: "str😀"\nproperties A: [1,2]\nproperties A: {"class": "x y", "__proto__": 1}\nlinks A: not json\nlink A: Dash @ https://d\nlink A: no at sign😀\nlink A: @first\nlink A: x😀@y\ndetails A: el\n',
  'sequenceDiagram\nparticipant A@{ "type": "database", "alias": "Store" }\nparticipant B@{ type: queue }\nparticipant C@{ "alias": "" }\nparticipant D@{ "type": null }\nparticipant E@{ "type": [1, 2] }\nparticipant F@{ "alias": 5 } as G\n',
  'sequenceDiagram\nparticipant A@{ x: [ }\n',
  'sequenceDiagram\nparticipant A@{ "type": {"toString": 1} }\n',
  'sequenceDiagram\nparticipant A@{\n  type: entity\n  alias: Thing\n}\n',
  'sequenceDiagram\nbox Aqua Group A\nparticipant A\nend\nbox rgb(1, 2, 3) wrap: Group B\nparticipant B\nend\nbox hsl(120deg 50% 50% / 0.5)\nparticipant C\nend\nbox notacolor title\nparticipant D\nend\nbox\nparticipant E\nend\nbox rgba (1,2,3,0.5) spaced\nparticipant F\nend\n',
  'sequenceDiagram\nbox Aqua A\nparticipant A\nend\nbox Red B\nparticipant A\nend\n',
  'sequenceDiagram\nbox BLAC\u212a k\nparticipant A\nend\nbox rgb(1,2,3)\u2028x\nparticipant B\nend\n',
  'sequenceDiagram\ncreate participant B\nA->>C: wrong\n',
  'sequenceDiagram\nparticipant B\ncreate participant B\nA->>B: x\n',
  'sequenceDiagram\nparticipant B\ndestroy B\nA->>C: x\n',
  'sequenceDiagram\ndeactivate A\n',
  'sequenceDiagram\nA->>+B: x\nB-->>-A: y\nB-->>-A: z\n',
  'sequenceDiagram\nA()->>()B: x\nA()->>B: y\nA->>()B: z\nA()-x+B: w\n',
  'sequenceDiagram\nautonumber 10 5\nA->>B: x\nautonumber off\nB->>A: y\nautonumber .5 0\nautonumber 0\n',
  'sequenceDiagram\nloop wrap: l\nalt a\nA->>B: x\nelse nowrap: b\nB->>A: y\nelse\nend\npar p\nand q\nand\nend\npar_over o\nend\ncritical c\noption x\noption y\nend\nbreak b\nend\nrect rgb(0,0,0)\nend\nopt o\nend\nend\n',
  'sequenceDiagram\nNote left of A: l\nNote right of A: r\nNote over A: o\nNote over A,B: wrap: ab\nnote over A , B : spaced\n',
  'sequenceDiagram\nparticipant A as :wrap: Alias\nactor B as nowrap:  Bee \nparticipant C as C\nparticipant C\n',
  'sequenceDiagram\n%%{wrap}%%\nA->>B: x\n',
  '---\nconfig:\n  wrap: false\n  sequence:\n    wrap: true\n---\nsequenceDiagram\nA->>B: x\n',
  '---\nconfig:\n  sequence:\n    wrap: true\n---\nsequenceDiagram\nA->>B: x\nbox Aqua x\nparticipant C\nend\n',
  'sequenceDiagram\nA->>B: x;B->>A: y;\n',
  'sequenceDiagram\nA ->> B : spaced out\n',
  'sequenceDiagram\nparticipant A # comment\nparticipant B #c1 #c2\nparticipant C, D\n',
  'sequenceDiagram\nparticipant <x\n',
  'sequenceDiagram\nparticipant @x\n',
  'sequenceDiagram\nlink\n',
  'sequenceDiagram\nlinks A\n',
  'sequenceDiagram\nA-->>B\n',
  'sequenceDiagram\nend\n',
  'sequenceDiagram\nelse x\n',
  'sequenceDiagram\nloop x\noption y\nend\n',
  'sequenceDiagram\nbox x\nA->>B: y\nend\n',
  'sequenceDiagram\ncreate A\n',
  'sequenceDiagram\nNote A: x\n',
  'sequenceDiagram\nautonumber 1 2 3\n',
  'sequenceDiagram\nA-|\\B: a\nA-|/B: b\nA-\\\\B: c\nA-//B: d\nA--|\\B: e\nA/|-B: f\nA\\|-B: g\nA//-B: h\nA\\\\--B: i\nA<<->>B: j\nA<<-->>B: k\n',
  'sequenceDiagram\n\u00e9\u00e8->>\u4e2d\u6587: x\n',
  'sequenceDiagram\nA->>B: &amp; #9829; #quot;\n',
  'sequenceDiagram\n %% comment\nA->>B: x %% not\n',
  '   sequenceDiagram  \n\n\nA->>B: x',
  'sequenceDiagram;A->>B: x',
];

// The limit of the source, in UTF-16 units, as `length` counts: an input over it is an error
// of the limit, which the model test checks with an input that it makes, so the file does not
// need to hold one.
const LIMIT = 50000;
// The word that names the upstream becomes "diagram" in each input, as in oracle/make.mjs.
const { name, version } = JSON.parse(fs.readFileSync(path.join(repo, 'package.json'), 'utf8'));
const neutralInput = (source) => source.replace(new RegExp(name, 'gi'), 'diagram');

const oracle = JSON.parse(fs.readFileSync(path.join(here, '../../../oracle/expected/sequence.json'), 'utf8'));
const sources = oracle.cases.map((c) => neutralInput(c.source)).filter((source) => source.length <= LIMIT);
// A case is a source and the config of the options, as JSON text (none for most cases).
const keyOf = (source, config) => JSON.stringify([source, config ?? null]);
const known = new Set(sources.map((source) => keyOf(source)));
const extra = new Map();
for (let { source: input, config } of await harvest()) {
  if (typeof input !== 'string') continue;
  input = neutralInput(input);
  const key = keyOf(input, config);
  if (known.has(key) || input.length > LIMIT) continue;
  let type = null;
  try {
    type = detectType(input);
  } catch {}
  if (type === 'sequence') extra.set(key, { source: input, config });
}
for (let input of EXTRA) {
  input = neutralInput(input);
  const key = keyOf(input);
  if (!known.has(key) && input.length <= LIMIT) extra.set(key, { source: input });
}
// In the order of the source, as the sort of strings orders it, and then of the config.
const order = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
const sorted = [...extra.values()].sort((a, b) => order(a.source, b.source) || order(JSON.stringify(a.config ?? null), JSON.stringify(b.config ?? null)));
const all = [...sources.map((source) => ({ source })), ...sorted];
const cases = all.map(({ source, config }) =>
  config === undefined ? { source, model: dump(source) } : { source, config: JSON.stringify(config), model: dump(source, config) }
);
fs.writeFileSync(path.join(here, 'model.json'), JSON.stringify({ version, cases }, null, 1) + '\n');
console.log(`${cases.length} cases (${sources.length} of the oracle, ${extra.size} from the tests and EXTRA), ${cases.filter((c) => c.model.startsWith('{"code"')).length} errors`);
