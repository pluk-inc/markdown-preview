// Makes model.json, the expected models of the radar model test (model_radar_test.odin of the
// library's top package): for each input, the radar model that the upstream TypeScript
// parses from it (its preprocessing, `parseRadar` and `buildRadar`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/radar/testdata/make_model.mjs <upstream repository>
//
// The inputs are the radar cases of oracle/expected/radar.json, the inputs that the upstream's
// radar tests (tests/radar/stress.test.ts, tests/render/radar*.test.ts; tests/compat/radar and the
// oracle test need the reference parser, which is not installed) give to the parser and that the
// cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'radar', ['tests/compat/radar', 'tests/radar', 'tests/render']);
h.record('src/diagrams/radar/parser.ts', 'export function parseRadar(src: string): RadarAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { radar } = await h.load('src/diagrams/radar/index.ts');
register(radar);

function dumpModel(model) {
  return rec([
    ['title', val(model.title)],
    ['accTitle', val(model.accTitle)],
    ['accDescr', val(model.accDescr)],
    ['axes', list(model.axes, (a) => fields(a, ['name', 'label']))],
    ['curves', list(model.curves, (c) => fields(c, ['name', 'label', 'entries']))],
    ['options', fields(model.options, ['showLegend', 'ticks', 'max', 'min', 'graticule'])],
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
// the edges of the pattern, the option values beside longer names, entries by axis, the
// semantic errors, labels, text above ASCII, and the accessibility values.
const EXTRA = [
  'radar-beta\naxis A, B, C\ncurve c{1, 2, 3}\n',
  'radar-beta:\naxis A\ncurve c{1}\n',
  'radar-beta :\naxis A\n',
  'radar-beta\naxis A["Alpha"], B["Beta 😀"]\ncurve c["Curve é"]{A: 1, B: 2}\ncurve d{B 3, A 4, A 5}\n',
  'radar-beta\naxis A, B\ncurve c{A: 1}\n',
  'radar-beta\ncurve c{A: 1}\naxis A\n',
  'radar-beta\naxis A, B\ncurve c{1, 2}, d{3, 4}\n',
  'radar-beta\naxis A\ncurve c{\n1,\n2\n}\n',
  'radar-beta\naxis A\ncurve c{1.5, 0.25, 00, 0.5.5, 1..2}\n',
  'radar-beta\naxis A\ncurve c{0.}\n',
  'radar-beta\naxis A\ncurve c{' + '9'.repeat(400) + '}\n',
  'radar-beta\nshowLegend false\nticks 3\nmax 10\nmin 1\ngraticule polygon\n',
  'radar-beta\nshowLegend true, ticks 100, graticule circle\n',
  'radar-beta\ngraticule polygonaxis A\n',
  'radar-beta\ngraticule circles\n',
  'radar-beta\nshowLegend truex\n',
  'radar-beta\naxis circle, polygon, true, false, max, min-x, ticks2\n',
  'radar-beta\naxis title, titles, accDescr, accDescrX\n',
  'radar-beta\ntitle Hello  there\naccTitle:   lead  \naccDescr {\n  one\n\n   two  \n}\n',
  'radar-beta\naccDescr {\naxis A\n',
  'radar-beta\naccDescr {\naxis A\n}\n',
  'radar-beta\naccDescr: inline\naxis A\n',
  'radar-beta\naxis A\ncurve c{1, 2}\n',
  'radar-beta\naxis A\ncurve c{}\n',
  'radar-beta\naxis A\ncurve c[]{1}\n',
  'radar-beta\naxis A[\'single\']\n',
  'radar-beta\naxis 😀\n',
  'radar-beta\naxis A-, -B\n',
  'radar-beta\naxis A\n curve c{1}\n',
  'radar-beta\nmax 5, axis A\n',
  'radar-beta\nticks 1.5\n',
  'radar-beta\r\naxis A\r\ncurve c{1}\r\n',
  'radar-beta %% c\naxis A %% d\n',
  '---\ntitle: front\n---\nradar-beta\naxis A\n',
  '---\ntitle: front\n---\nradar-beta\ntitle own\naxis A\n',
  'radar-betax\naxis A\n',
  '\n\n radar-beta\naxis A',
];

await h.write({
  type: 'radar',
  tests: ['tests/radar/stress.test.ts', 'tests/render/radar.test.ts', 'tests/render/radar-security.test.ts'],
  dump,
  extra: EXTRA,
  perTest: 200,
});
