// Makes model.json, the expected models of the ishikawa model test (model_ishikawa_test.odin of
// the library's top package): for each input, the model that the upstream TypeScript parses
// from it (its preprocessing, `parseIshikawa` and `IshikawaDb`, called as the upstream's `parse`
// calls them), or the error that it throws, as one line of canonical text. The test writes the
// same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/ishikawa/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/ishikawa.json, the inputs that the upstream's
// ishikawa tests (tests/compat/ishikawa, tests/ishikawa, tests/render/ishikawa*.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'ishikawa', ['tests/compat/ishikawa', 'tests/ishikawa', 'tests/render']);
h.record('src/diagrams/ishikawa/parser.ts', 'export function parseIshikawa(src: string, db: IshikawaDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { ishikawa } = await h.load('src/diagrams/ishikawa/index.ts');
register(ishikawa);

function dumpNode(n) {
  return rec([
    ['text', val(n.text)],
    ['children', list(n.children, dumpNode)],
  ]);
}

function dumpModel(m) {
  return rec([
    ['title', val(m.title)],
    ['root', m.root === undefined ? 'undefined' : dumpNode(m.root)],
  ]);
}

// Only an error of the parser is a case: an error of `dumpModel` stops the script before
// it writes the file.
function dump(source) {
  let db;
  try {
    db = parse(source);
  } catch (error) {
    return errorRecord(error);
  }
  return dumpModel(db);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, the menus of a participant, its config, boxes and their colors, and the
// errors of the model.
const EXTRA = [
  'ishikawa-beta\n',
  'ishikawa\nEffect\n',
  'ISHIKAWA-BETA\nEffect\n  Cause\n',
  'Ishikawa-Beta\nE\n',
  'ishikawa-betax\n',
  'ishikawax\n',
  'ishikawa-bet\nE\n',
  '%% c\n\nishikawa-beta\nE\n',
  '  \n\n  ishikawa-beta\nE\n',
  'ishikawa-beta\n    Effect\n  A\n    a1\n      a2\n        a3\n  B\n b\n',
  'ishikawa-beta\nEffect\n\tTabbed\n\t\tDeeper\n\u3000Wide\n\u3000\u3000Wider\n',
  'ishikawa-beta\nEffect %% not a comment\n  A %%\n%% comment\n  B\n',
  'ishikawa-beta\n\n\nEffect\n\n\n  A\n\n',
  'ishikawa-beta\r\nEffect\r\n  A\r\n',
  'ishikawa-beta Effect\n',
  'ishikawa-beta\nEffect\n  \n  A\n',
  'ishikawa-beta\n😀 effect\n  漢字\n    é\n',
  'ishikawa-beta\nE\n  A\u2028B\n',
  'ishikawa-beta\nE\n   \n',
  'ishikawa-beta\nE\n  A\n    \n',
  'ishikawa-beta\nE\n\u00a0 A\n',
  'ishikawa-beta %% comment\nE\n',
];


await h.write({
  type: 'ishikawa',
  tests: [
    ...h.files('tests/compat/ishikawa', /\.(spec|test)\.[jt]s$/),
    ...h.files('tests/ishikawa', /\.test\.[jt]s$/),
    ...h.files('tests/render', /^ishikawa.*\.test\.ts$/),
  ],
  perTest: 200,
  dump,
  extra: EXTRA,
});
