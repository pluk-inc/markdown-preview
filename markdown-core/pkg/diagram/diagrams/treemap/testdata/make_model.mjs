// Makes model.json, the expected models of the treemap model test
// (model_treemap_test.odin of the library's top package): for each input, the model that
// the upstream TypeScript parses from it (its preprocessing, `parseTreemap` and
// `buildTreemap`, called as the upstream's `parse` calls them), or the error that it throws,
// as one line of canonical text. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/treemap/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/treemap.json, the inputs that the upstream's
// treemap tests (tests/compat/treemap, tests/render/treemap*.test.ts) give to
// the parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'treemap', ['tests/compat/treemap', 'tests/render']);
h.record('src/diagrams/treemap/parser.ts', 'export function parseTreemap(src: string): TreemapAst {', 'src', { config: false });
const { register, parse } = await h.load('src/core.ts');
const { treemap } = await h.load('src/diagrams/treemap/index.ts');
register(treemap);

function dumpModel(m) {
  const node = (n) =>
    rec([
      ['name', val(n.name)],
      ['children', n.children === undefined ? 'undefined' : list(n.children, node)],
      ['value', val(n.value)],
      ['classSelector', val(n.classSelector)],
      ['cssCompiledStyles', val(n.cssCompiledStyles)],
    ]);
  return rec([
    ['title', val(m.title)],
    ['accTitle', val(m.accTitle)],
    ['accDescr', val(m.accDescr)],
    ['roots', list(m.roots, node)],
    ['classes', entries(m.classes)],
  ]);
}

// Only an error of the parser is a case: an error of `dumpModel` stops the script before
// it writes the file.
function dump(source, config) {
  let db;
  try {
    db = parse(source, config === undefined ? {} : { config });
  } catch (error) {
    return errorRecord(error);
  }
  return dumpModel(db);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// numbers that parseFloat reads in part, class definitions and their quirks, and the errors.
const EXTRA = [
  'treemap\n"😀": 1\n  "A"\n😀',
  'treemap\n"A"\n\t"B": 1\n  \t"C": 2\n    "D"\n "E": 3\n',
  'treemap\n"A": 1_000\n"B": 1,000.5\n"C": .\n"D": ..5\n"E" , 7\n"F" :\t8\n"G": 1.2.3\n"H": _\n',
  'treemap\n"A":::ab\n  "B": 1:::cd\n"C" :::ab\nclassDef ab fill:red\\,blue,color:#fff;\nclassDef ab stroke:x\nclassDef cd\n classDef ef §§§,x\n',
  'treemap\nclassDef ab\n"next line": 1\n',
  'treemap\nclassDef a fill:red\n',
  'treemap\nclassDef\u3000ab\u00a0fill:red\n"A":::ab\n',
  'treemap\nclassDef ab fill:red;"A": 1\n',
  "treemap\n'single': 2\n\"multi\nline\": 3\n",
  'treemap\ntitle   My  title  \naccTitle:   acc  \naccDescr {\n  one\n     two\n}\n"A": 1\n',
  'treemap\ntitle\ntitles\n',
  'treemap\n"A": 1 %% comment\n%% line\n',
  'treemap\nA: 1\n',
  'treemap\n"A": x\n',
  'treemap\n"A":::\n',
  'treemap\n"A": 1:::1\n',
  'treemap\n:\n',
  'treemap-betax\n"A": 1\n',
  'treemap "A": 1 "B": 2',
  'treemap\n"A"\n  "B": -1\n  "C": 0\n  "D": 1e400\n',
  'treemap\n"&amp; #35;": 1\n',
];


await h.write({
  type: 'treemap',
  tests: [
    ...h.files('tests/compat/treemap', /\.(?:spec|test)\.[jt]s$/),
    ...h.files('tests/render', /^treemap.*\.test\.ts$/),
  ],
  perTest: 200,
  dump,
  extra: EXTRA,
});
