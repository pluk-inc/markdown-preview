// Makes model.json, the expected models of the quadrant chart model test (model_quadrant_test.odin
// of the library's top package): for each input, the model that the upstream TypeScript parses
// from it (its preprocessing, `parseQuadrant` and `QuadrantDb`, called as the upstream's `parse`
// calls them), or the error that it throws, as one line of canonical text. The test writes the
// same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/quadrant/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/quadrantChart.json, the inputs that the upstream's
// quadrant tests (tests/compat/quadrant, tests/render/quadrant*.test.ts) give to the parser and
// that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'quadrant', ['tests/compat/quadrant', 'tests/render']);
h.record('src/diagrams/quadrant/parser.ts', 'export function parseQuadrant(src: string, db: QuadrantDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { quadrantChart } = await h.load('src/diagrams/quadrant/index.ts');
register(quadrantChart);

const text = (t) => (t === undefined ? 'undefined' : fields(t, ['text', 'type']));
// A style by its fields, in a fixed order: the keys of the upstream's object follow the order
// of the styles as written, which the render does not read.
const STYLE = ['radius', 'color', 'strokeColor', 'strokeWidth'];

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['quadrants', list(db.quadrants, text)],
    ['xAxisLeft', text(db.xAxisLeft)],
    ['xAxisRight', text(db.xAxisRight)],
    ['yAxisBottom', text(db.yAxisBottom)],
    ['yAxisTop', text(db.yAxisTop)],
    ['points', list(db.points, (p) => rec([['x', val(p.x)], ['y', val(p.y)], ['text', text(p.text)], ['className', val(p.className)], ...STYLE.map((k) => [k, val(p[k])])]))],
    ['classes', list([...db.classes.entries()], ([k, v]) => '[' + q(k) + ',' + fields(v, STYLE) + ']')],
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
// line terminators, the coordinates, the styles and their errors, and markdown strings.
const EXTRA = [
  'quadrantChart\n😀A: [0.5, 0.5]\n  B C: [x]\n',
  'quadrantChart\nx-axis 漢字 --> é😀\ny-axis "a b" --> "`**md**`"\nquadrant-1 😀 one\n',
  'quadrantChart\nx-axis left -->\ny-axis bottom --->   \n',
  'quadrantChart\nx-axis left ------> right\ny-axis -> b\n',
  'quadrantChart\nA: [0.5, 0.5] radius: 10, color: #ff0000, stroke-color: #00ff00, stroke-width: 5px\nB: [1, 0] color: abc\n',
  'quadrantChart\nA: [0x5, 0.2]\nB: [0é5, 0.2]\nC: [0😀5, 0.2]\nD: [0 5, 0.2]\n',
  'quadrantChart\nA: [1.5, 0.2]\n',
  'quadrantChart\nA: [ 0.1 ,\n 0.9 ]\nB  :  [0.2, 0.3]\nC :　[0.2, 0.3]\n',
  'quadrantChart\nA: [0.1, 0.9] radius: x\n',
  'quadrantChart\nA: [0.1, 0.9] color: #12345\n',
  'quadrantChart\nA: [0.1, 0.9] stroke-width: 5\n',
  'quadrantChart\nA: [0.1, 0.9] size: 1\n',
  'quadrantChart\nA: [0.1, 0.9] radius\n',
  'quadrantChart\nA: [0.1, 0.9] radius: 1: 2\n',
  'quadrantChart\nclassDef c1 color: #109060, radius : 10\nclassDef c1 radius: 3\nclassDef c2 stroke-width: 2px\nA:::c1: [0.1, 0.9]\nB:::c2: [0.2, 0.3] radius: 4\n',
  'quadrantChart\nclassDef 😀-x,y color: #fff\n',
  'quadrantChart\nclassDef\n',
  'quadrantChart\nclassDef c\n',
  'quadrantChart\ntitle　Hello there\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'quadrantChart\naccDescr: d\nA: [0.1, 0.1]\n',
  'quadrantChart\ntitle "quoted" title %% not a comment?\n%% comment\n',
  'quadrantChart\nquadrant-5 x\n',
  'quadrantChart\nquadrant-1\n',
  'quadrantChart;quadrant-1 a;quadrant-2 b\n',
  '  quadrantChart  \n\n\nA: [0.5, 0.5]',
  'quadrantChart\n"`md` text": [0.1, 0.2]\n',
  'quadrantChart\n"unterminated\n',
  'quadrantChart\n"`unterminated md\n',
  'quadrantChart\nA&B*C=D.E_F#G!H?I/J\\K$L%M`N\'O: [0.3, 0.4]\n',
  'quadrantChart\nA: [0.3, 0.4\n',
  'quadrantChart\nA: [0.3]\n',
  'quadrantChart\nA: []\n',
  'quadrantChart\nx-axis\n',
  'quadrantChart\nx-axis "a" b c\n',
  'quadrantChart\nA:::: [0.1, 0.2]\n',
  'quadrantChart\nA:::b c: [0.1, 0.2]\n',
  'quadrantChart\nA: [0.1, 0.2] radius: 5 , color: #fff\n',
  'quadrantChart\n#35; &amp; #9829;: [0.4, 0.4]\n',
  'quadrantChart\nTitle: [0.4, 0.4]\ntitles x\n',
];

await h.write({
  type: 'quadrantChart',
  tests: [...h.files('tests/compat/quadrant', /\.spec\.[jt]s$/), ...h.files('tests/render', /^quadrant.*\.test\.ts$/)],
  dump,
  extra: EXTRA,
  perTest: 200,
});
