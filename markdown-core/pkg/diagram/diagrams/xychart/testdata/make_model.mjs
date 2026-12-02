// Makes model.json, the expected models of the xy chart model test (model_xychart_test.odin
// of the library's top package): for each input, the model that the upstream TypeScript parses
// from it (its preprocessing, `parseXyChart` and `XyChartDb`, called as the upstream's `parse`
// calls them), or the error that it throws, as one line of canonical text. The test writes the
// same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/xychart/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/xychart.json, the inputs that the upstream's
// xychart tests (tests/compat/xychart, tests/render/xychart*.test.ts) give to the parser and
// that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'xychart', ['tests/compat/xychart', 'tests/render']);
h.record('src/diagrams/xychart/parser.ts', 'export function parseXyChart(src: string, db: XyChartDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { xychart } = await h.load('src/diagrams/xychart/index.ts');
register(xychart);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['orientation', val(db.orientation)],
    ['xAxis', val(db.xAxis)],
    ['yAxis', val(db.yAxis)],
    ['hasSetXAxis', val(db.hasSetXAxis)],
    ['hasSetYAxis', val(db.hasSetYAxis)],
    ['plots', list(db.plots, (p) => fields(p, ['type', 'title', 'data', 'pointLabels']))],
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
// line terminators, the numbers, the axes and the series and their errors.
const EXTRA = [
  'xychart\n😀 title\n',
  'xychart\ntitle "é 😀 x"\nx-axis ["漢字", b]\nbar [1, 2]\n',
  'xychart horizontal\nline [1, 2, 3]\n',
  'xychart vertical\nbar [1]\n',
  'xychart-beta HORIZONTAL\nbar [1]\n',
  'xychart verticalx\nbar [1]\n',
  'xychart\nx-axis 5 --> 1\nline [1, 2, 3]\nline [4, 5]\n',
  'xychart\nx-axis "t" 5 --> 5\nline [1]\n',
  'xychart\nx-axis title only\nline [1, 2]\n',
  'xychart\nx-axis\nline [1, 2]\n',
  'xychart\nx-axis [a, b]\nbar [1, 2, 3, 4]\nline [5]\n',
  'xychart\nbar [1, 2, 3]\nx-axis [a, b]\nline [4, 5, 6]\n',
  'xychart\ny-axis "v" -5.5 --> +7\nbar [-1, 2]\n',
  'xychart\ny-axis "v"\nbar [-1, 2]\n',
  'xychart\ny-axis 3 --> 3\nbar [-1, 2]\n',
  'xychart\nline a [1 "one", 2, 3 "  "]\nline b [1 " ", 2]\nbar c [1 "x", 2]\n',
  'xychart\nline [' + '9'.repeat(400) + ', -' + '9'.repeat(400) + ']\n',
  'xychart\nline [0.' + '0'.repeat(330) + '1, .5, -.5, +.5]\n',
  'xychart\nline [1,\n2]\n',
  'xychart\nline\n[1, 2]\n',
  'xychart\nx-axis "a"\n[1, 2]\n',
  'xychart\nx-axis [a,\nb]\nbar [1, 2]\n',
  'xychart\ntitle a + b = c * d . e # f & g _ h - i\nbar [1]\n',
  'xychart\ntitle "unterminated\n',
  'xychart\ntitle\n',
  'xychart\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\nbar [1]\n',
  'xychart\naccDescr: d\nbar [1]\n',
  'xychart\n%% comment\nbar [1] %% end\n',
  'xychart;bar [1];line [2]\n',
  '  xychart  \n\n\nbar [1]',
  'xychart\nbar\u00a0[1,\u30002]\n',
  'xychart\nbar [1]\u2028line [2]\n',
  'xychart\nbar [1 2]\n',
  'xychart\nbar []\n',
  'xychart\nbar [a]\n',
  'xychart\nfoo [1]\n',
  'xychart\nx-axis [a b, "c d"]\nbar [1, 2]\n',
  'xychart\nx-axis [ ]\nbar [1]\n',
  'xychart\nx-axis "x" [a]\ny-axis "y" 0 --> 1\nbar "s" [0.5]\n',
  'xychart\nx-axis -> 1\n',
  'xychart\nx-axis 1 -- > 2\n',
  'xychart\nbar "`md`" [1]\n',
  'xychart\nbar "a" "b" [1]\n',
  'xychart\nline [1 "a" "b"]\n',
  'xychart\nxychart\nbar [1]\n',
  'xychart\n#35; &amp; #9829;\n',
];

await h.write({
  type: 'xychart',
  tests: [...h.files('tests/compat/xychart', /\.spec\.[jt]s$/), ...h.files('tests/render', /^xychart.*\.test\.ts$/)],
  dump,
  extra: EXTRA,
  perTest: 200,
});
