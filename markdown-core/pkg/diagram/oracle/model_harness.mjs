// What the model scripts (`diagrams/<type>/testdata/make_model.mjs`) have in common: a copy of
// the upstream that Node runs, a record of what the upstream's tests give to a parser, a runner
// of those tests, the canonical text of a model, and the writer of `model.json`. A script keeps
// only its own parts: the parser to record, the tests to run, its `dump` and its `EXTRA`.
//
//   const h = prepare(import.meta.url, 'class', ['tests/compat/class', 'tests/class']);
//   h.record('src/diagrams/class/parser.ts', 'export function parseClassDiagram(src: string, db: ClassDb): void {', 'src');
//   const { parse } = await h.load('class');
//   ...
//   await h.write({ type: 'class', tests: [...], dump, extra: EXTRA });
//
// The upstream is TypeScript, which Node runs with its type transform; the copy makes each
// `const enum` an object, each `.js` import a `.ts` one, an import of JSON one that Node reads,
// and the tests' imports of vitest globals.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const oracleDir = path.dirname(fileURLToPath(import.meta.url));

// The limit of the source, in UTF-16 units, as `length` counts: an input over it is an error of
// the limit, which the model test checks with an input that it makes, so the file does not need
// to hold one.
export const LIMIT = 50000;

// A test that makes its inputs at random (a fuzz, a property or a stress test) gives hundreds of
// them, which would make the file megabytes long for little more coverage. A script can keep up
// to `perTest` inputs of each test, spread evenly over the ones it gave, so that every test that
// was written by hand keeps all of its inputs. It is deterministic: the tests make their random
// inputs from fixed seeds.
function perTest(found, marks, most) {
  const kept = [];
  for (let i = 0; i < marks.length; i++) {
    const given = [...new Set(found.slice(marks[i], marks[i + 1] ?? found.length).map((r) => JSON.stringify([r.source, r.config ?? null])))].map((k) => {
      const [source, config] = JSON.parse(k);
      return config === null ? { source } : { source, config };
    });
    if (!most || given.length <= most) kept.push(...given);
    else for (let k = 0; k < most; k++) kept.push(given[Math.floor((k * given.length) / most)]);
  }
  return kept;
}

// Canonical text of a value: undefined, null, true, n:<number>, a JSON string, [..], {..} with
// the keys in the order of `Object.keys`.
export const q = JSON.stringify;
export function val(v) {
  if (v === undefined) return 'undefined';
  if (v === null) return 'null';
  if (typeof v === 'boolean') return String(v);
  if (typeof v === 'number') return 'n:' + String(v);
  if (typeof v === 'string') return q(v);
  if (Array.isArray(v)) return '[' + v.map(val).join(',') + ']';
  return '{' + Object.keys(v).map((k) => q(k) + ':' + val(v[k])).join(',') + '}';
}
export const rec = (pairs) => '{' + pairs.map(([k, v]) => q(k) + ':' + v).join(',') + '}';
export const list = (items, f) => '[' + items.map(f).join(',') + ']';
export const fields = (o, names) => rec(names.map((k) => [k, val(o[k])]));
// A `Map` as a list of its entries, in order.
export const entries = (map) => list([...map.entries()], ([k, v]) => '[' + q(k) + ',' + val(v) + ']');
// The record of an error that the upstream throws: its code, message and place.
export const errorRecord = (error) =>
  rec([
    ['code', q(error.code ?? 'internal')],
    ['message', q(String(error.message))],
    ['line', val(error.line ?? 0)],
    ['column', val(error.column ?? 0)],
  ]);

// A text of more than 64 KB in an expected file is its length in UTF-16 units, a hash of its
// units (two 32-bit hashes, FNV-1a and djb2, in base 36) and its first and last kilobyte, which
// the tests compare instead of the text: a few cases would otherwise be megabytes of the file.
export const BIG = 65536;
export function digest(text) {
  let a = 0x811c9dc5;
  let b = 5381;
  for (let i = 0; i < text.length; i++) {
    const c = text.charCodeAt(i);
    a = Math.imul(a ^ c, 0x01000193);
    b = (Math.imul(b, 33) + c) | 0;
  }
  // A cut that would split a pair takes one unit less.
  const cut = (s, from, to) => s.slice(from + (s.charCodeAt(from) >= 0xdc00 && s.charCodeAt(from) <= 0xdfff ? 1 : 0), to - (s.charCodeAt(to - 1) >= 0xd800 && s.charCodeAt(to - 1) <= 0xdbff ? 1 : 0));
  return { length: text.length, hash: (a >>> 0).toString(36) + '.' + (b >>> 0).toString(36), head: cut(text, 0, 1024), tail: cut(text, text.length - 1024, text.length) };
}

// Copies the upstream into a temporary folder that Node runs: `src`, the given folders of tests,
// `tests/support`, the corpus, and package.json.
export function prepare(meta, name, folders = []) {
  const here = path.dirname(fileURLToPath(meta));
  const repo = process.argv[2];
  if (!repo) {
    console.error(`usage (Node 24): node --experimental-transform-types ${path.relative(process.cwd(), fileURLToPath(meta))} <upstream repository>`);
    process.exit(2);
  }
  const work = fs.mkdtempSync(path.join(os.tmpdir(), `${name}-model-`));
  // The copy goes when the script ends, also when a step throws.
  process.on('exit', () => fs.rmSync(work, { recursive: true, force: true }));
  // A test's own failed promise after its run is no failure of this script.
  process.on('unhandledRejection', () => {});
  const patch = (file) => {
    let t = fs.readFileSync(file, 'utf8');
    t = t.replace(/(from\s+|import\s*\(\s*|import\s+)(['"])(\.[^'"]*?)\.js\2/g, '$1$2$3.ts$2');
    t = t.replace(/(export\s+)?const enum (\w+)\s*\{([^}]*)\}/g, (all, ex, enumName, body) => {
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
      return `${ex ?? ''}const ${enumName} = { ${parts.join(', ')} } as const;`;
    });
    // Node imports JSON only as a default export, with its type named.
    t = t.replace(/^import \{([^}]*)\} from (['"][^'"]*\.json['"]);$/gm, 'import __json from $2 with { type: "json" };\nconst {$1} = __json;');
    t = t.replace(/^import (\w+) from (['"][^'"]*\.json['"]);$/gm, 'import $1 from $2 with { type: "json" };');
    // The specs import their helpers from vitest; here they are globals.
    t = t.replace(/^import \{([^}]*)\} from 'vitest';$/gm, 'const {$1} = globalThis.__vitest;');
    fs.writeFileSync(file, t);
  };
  const copy = (rel) => {
    const from = path.join(repo, rel);
    if (!fs.existsSync(from)) return;
    const to = path.join(work, rel);
    fs.cpSync(from, to, { recursive: true });
    const walk = (dir) => {
      for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        const f = path.join(dir, e.name);
        if (e.isDirectory()) walk(f);
        else if (/\.[jt]s$/.test(f)) patch(f);
      }
    };
    walk(to);
  };
  for (const rel of ['src', 'tests/support', ...folders]) copy(rel);
  fs.cpSync(path.join(repo, 'tests/corpus'), path.join(work, 'tests/corpus'), { recursive: true });
  // The full entry reads the version from here.
  fs.copyFileSync(path.join(repo, 'package.json'), path.join(work, 'package.json'));
  const { name: upstreamName, version } = JSON.parse(fs.readFileSync(path.join(repo, 'package.json'), 'utf8'));
  // The word that names the upstream becomes "diagram" in each input, as in oracle/make.mjs.
  const neutralInput = (source) => source.replace(new RegExp(upstreamName, 'gi'), 'diagram');

  // Changes `find` (text, or a pattern) in a file of the copy; throws if it is not there, so
  // that a change of the upstream does not leave a patch that does nothing.
  const edit = (rel, find, replace) => {
    const file = path.join(work, rel);
    const text = fs.readFileSync(file, 'utf8');
    const found = typeof find === 'string' ? text.includes(find) : find.test(text);
    if (!found) throw new Error(`${rel}: ${find} was not found`);
    fs.writeFileSync(file, typeof find === 'string' ? text.replace(find, replace) : text.replace(find, replace));
  };

  // What the tests give to the parser: the text that the parser got and, with `outer`, the source
  // as a test wrote it, before the preprocessing took its directives and its front matter out,
  // so that the case runs the whole path; and the config of the options that the test gave,
  // unless `config` is false (a type whose model test does not pass a config).
  let recordsOuter = false;
  const record = (rel, signature, arg, { outer = true, config = true } = {}) => {
    if (outer && !recordsOuter) {
      recordsOuter = true;
      edit(
        'src/core.ts',
        /^function parseSource\(/m,
        'function parseSourceRecorded('
      );
      fs.appendFileSync(
        path.join(work, 'src/core.ts'),
        `
function parseSource(text: string, limit?: number, maxEdges?: number, extra?: Config, ...rest: any[]): Parsed {
  const outer = [globalThis.__modelSource, globalThis.__modelConfig];
  globalThis.__modelSource = text;
  globalThis.__modelConfig = extra;
  try {
    return parseSourceRecorded(text, limit, maxEdges, extra, ...rest);
  } finally {
    [globalThis.__modelSource, globalThis.__modelConfig] = outer;
  }
}
`
      );
    }
    const at = outer ? `new Set([globalThis.__modelSource ?? ${arg}, ${arg}])` : `[${arg}]`;
    edit(rel, signature, `${signature}\n  for (const __input of ${at}) globalThis.__modelInputs?.push({ source: __input, config: ${config ? 'globalThis.__modelConfig' : 'undefined'} });`);
  };

  // A module of the copy.
  const load = (rel) => import(pathToFileURL(path.join(work, rel)).href);

  // Runs the tests with a runner that has just enough of vitest to see their inputs: their checks
  // pass whatever the values are. With `strict`, an error that is not the upstream's own stops the
  // script (it would be an error of this script).
  async function harvest(tests, { strict = false, most = 0 } = {}) {
    let expected = () => {};
    if (strict) {
      const errors = await load('src/errors.ts');
      const DiagramError = Object.values(errors).find((v) => typeof v === 'function' && v.prototype instanceof Error);
      if (!DiagramError) throw new Error('the error class was not found');
      expected = (error) => {
        if (!(error instanceof DiagramError)) throw error;
      };
    }
    const isClass = (f) => /^class[\s{]/.test(Function.prototype.toString.call(f));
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
    let suite = { hooks: [], parent: null };
    const found = [];
    const describe = (_name, fn) => {
      const s = { hooks: [], parent: suite };
      suite = s;
      try {
        fn();
      } finally {
        suite = s.parent;
      }
    };
    const runs = [];
    const it = (_name, fn) => {
      if (typeof fn === 'function') runs.push({ fn, suite });
    };
    it.each = (rows) => (itName, fn) => {
      for (const row of rows) it(itName, () => (Array.isArray(row) ? fn(...row) : fn(row)));
    };
    it.skip = () => {};
    it.todo = () => {};
    describe.each = (rows) => (dName, fn) => {
      for (const row of rows) describe(dName, () => (Array.isArray(row) ? fn(...row) : fn(row)));
    };
    describe.skip = () => {};
    describe.skipIf = () => () => {};
    const beforeEach = (fn) => suite.hooks.push(fn);
    const g = globalThis;
    g.__vitest = { describe, it, test: it, expect: anything, beforeEach, afterEach: () => {}, beforeAll: (fn) => fn(), afterAll: () => {}, vi: anything };
    Object.assign(g, g.__vitest);
    g.__modelInputs = found;
    const marks = [0];
    // The tests read the corpus by paths from the root of the repository.
    const cwd = process.cwd();
    process.chdir(work);
    for (const file of [...tests].sort()) {
      runs.length = 0;
      // A test file that imports a tool of the upstream's tests that is not installed is said; the
      // tests that it registered before that still run. Any other failure of the import stops the
      // script before it writes a file that lacks the inputs of that test file.
      try {
        await import(pathToFileURL(path.join(work, file)).href);
      } catch (error) {
        if (error?.code !== 'ERR_MODULE_NOT_FOUND') throw new Error(`${file}: ${error?.message ?? error}`, { cause: error });
        console.error(`${file}: ${error.message}`);
      }
      for (const t of runs) {
        marks.push(found.length);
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
    g.__modelInputs = undefined;
    return perTest(found, marks, most);
  }

  // The files of a folder of the copy whose names match.
  const files = (dir, pattern) =>
    fs
      .readdirSync(path.join(work, dir))
      .filter((f) => pattern.test(f))
      .map((f) => `${dir}/${f}`);

  // Writes model.json: the cases of the oracle, then the inputs of the tests that are of `type`
  // and that the oracle has not (each one made well-formed, as the host does), and `extra`, in
  // the order of the source and then of the config; each with the model that `dump` writes.
  // `harvestLimit` leaves out longer inputs of the tests, and `modelLimit` inputs of the tests
  // whose model is longer (the cases of the oracle are all kept).
  async function write({ type, oracle = type, detect, tests, dump, extra = [], perTest: most = 0, harvestLimit = LIMIT, modelLimit = Infinity, strict = false }) {
    const detectType = detect ?? (await load('src/core.ts')).detectType;
    const expected = JSON.parse(fs.readFileSync(path.join(oracleDir, 'expected', `${oracle}.json`), 'utf8'));
    const sources = expected.cases.map((c) => neutralInput(c.source)).filter((source) => source.length <= LIMIT);
    const keyOf = (source, config) => JSON.stringify([source, config ?? null]);
    const known = new Set(sources.map((source) => keyOf(source)));
    const more = new Map();
    for (let { source, config } of await harvest(tests, { strict, most })) {
      if (typeof source !== 'string') continue;
      source = neutralInput(source.toWellFormed());
      const key = keyOf(source, config);
      if (known.has(key) || source.length > harvestLimit) continue;
      let detected = null;
      try {
        detected = detectType(source);
      } catch {}
      if (detected === type) more.set(key, config === undefined ? { source } : { source, config });
    }
    for (let source of extra) {
      source = neutralInput(source);
      const key = keyOf(source);
      if (!known.has(key) && source.length <= LIMIT) more.set(key, { source });
    }
    // In the order of the source, as the sort of strings orders it, and then of the config.
    const order = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
    const sorted = [...more.values()].sort((a, b) => order(a.source, b.source) || order(JSON.stringify(a.config ?? null), JSON.stringify(b.config ?? null)));
    const cases = [...sources.map((source) => ({ source })), ...sorted].flatMap(({ source, config }) => {
      const model = dump(source, config);
      if (model.length > modelLimit && !known.has(keyOf(source, config))) return [];
      const c = config === undefined ? { source } : { source, config: JSON.stringify(config) };
      if (model.length > BIG) c.big = digest(model);
      else c.model = model;
      return [c];
    });
    fs.writeFileSync(path.join(here, 'model.json'), JSON.stringify({ version, cases }, null, 1) + '\n');
    const errors = cases.filter((c) => (c.model ?? c.big.head).startsWith('{"code"')).length;
    console.log(`${cases.length} cases (${sources.length} of the oracle, ${more.size} from the tests and EXTRA), ${errors} errors`);
  }

  return { here, repo, work, version, neutralInput, edit, record, load, files, write };
}
