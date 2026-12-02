// Makes model.json, the expected models of the pie model test (model_pie_test.odin of the
// library's top package): for each input, the pie model that the upstream TypeScript parses
// from it (its preprocessing, `parsePie` and `buildPie`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/pie/testdata/make_model.mjs <upstream repository>
//
// The inputs are the pie cases of oracle/expected/pie.json, the inputs that the upstream's pie
// tests (tests/render/pie.test.ts; tests/compat/pie and tests/pie need the reference parser,
// which is not installed) give to the parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'pie', ['tests/compat/pie', 'tests/render']);
h.record('src/diagrams/pie/parser.ts', 'export function parsePie(src: string): PieAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { pie } = await h.load('src/diagrams/pie/index.ts');
register(pie);

function dumpModel(model) {
  return rec([
    ['title', val(model.title)],
    ['accTitle', val(model.accTitle)],
    ['accDescr', val(model.accDescr)],
    ['showData', val(model.showData)],
    ['sections', entries(model.sections)],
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

// Inputs for the parts of the port that the cases above reach little or not at all: numbers at
// the edges of the pattern, text above ASCII, blanks other than the space, escapes in labels,
// repeated labels, negative values, and the accessibility values.
const EXTRA = [
  'pie\n"a": 0.5.5\n',
  'pie\n"a": 00\n',
  'pie\n"a": 0.\n',
  'pie\n"a": 1..2\n',
  'pie\n"a": -0\n"b": -0.0\n',
  'pie\n"a": -1\n',
  'pie\n"a": -1.5\n',
  'pie\n"a": 1\n"a": 2\n"b": 3\n',
  'pie\n"a": 123456789012345678901234567890\n',
  'pie\n"a": ' + '9'.repeat(400) + '\n"b": 1\n',
  'pie\n"a\\"b\\n\\t\\\\c": 1\n',
  "pie\n'single': 1\n",
  'pie\n"😀é漢": 2\n" ": 1\n',
  'pie showData\n"a": 1\n',
  'pie showData title T\n"a": 1\n',
  'pie\naccTitle:   lead  \naccDescr {\n  one\n\n   two  \n}\n"a": 1\n',
  'pie\naccDescr: inline   spaced\n"a": 1\n',
  'pie\ntitle\n"a": 1\n',
  'pie\ntitle 　x\n"a": 1\n',
  'pie\n "a": 1\n',
  'pie\n"a" 1\n',
  'pie\n"a": x\n',
  'pie\n"a": 1 "b": 2\n',
  'pie\nshowData\n',
  'pie\n😀\n',
  '\n\n  pie\n"a":1',
  'pie',
  'pie\r\n"a": 1\r\n"b": 2',
  'pie %% c\n"a": 1 %% d\n',
  '---\ntitle: front\n---\npie\n"a": 1\n',
  '---\ntitle: front\n---\npie title own\n"a": 1\n',
];

await h.write({
  type: 'pie',
  tests: ['tests/render/pie.test.ts'],
  dump,
  extra: EXTRA,
});
