// Makes model.json, the expected models of the journey model test (model_journey_test.odin of the
// library's top package): for each input, the journey model that the upstream TypeScript
// parses from it (its preprocessing, `parseJourney` and `JourneyDb`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/journey/testdata/make_model.mjs <upstream repository>
//
// The inputs are the journey cases of oracle/expected/journey.json, the inputs that the
// upstream's journey tests (tests/compat/journey, tests/journey, tests/render/journey*.test.ts) give to the parser and that the
// cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'journey', ['tests/compat/journey', 'tests/journey', 'tests/render']);
h.record('src/diagrams/journey/parser.ts', 'export function parseJourney(src: string, db: JourneyDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { journey } = await h.load('src/diagrams/journey/index.ts');
register(journey);

function dumpModel(model) {
  return rec([
    ['title', val(model.title)],
    ['accTitle', val(model.accTitle)],
    ['accDescr', val(model.accDescr)],
    ['sections', val(model.sections)],
    ['tasks', list(model.tasks, (t) => fields(t, ['task', 'score', 'people', 'section']))],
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

// Inputs for the parts of the port that the cases above reach little or not at all: titles and
// sections after a space wider than a byte, bare titles, scores that are not numbers, people,
// text above ASCII, and the accessibility values.
const EXTRA = [
  'journey\ntitle　Wide space\nsection　Wide\nA: 5: Me\n',
  'journey\ntitle Nbsp\nsection Odd\nA: 5\n',
  'journey\ntitle   \nA: 1\n',
  'journey\ntitle\tTab\nA: 1\n',
  'journey\ntitle\r\nA: 1\n',
  'journey\ntitle x; y # z\nA: 1\n',
  'journey\nsection\nNext line\nA: 1\n',
  'journey\nsection S: x\nA: 1\n',
  'journey\nA: x: Me\nB: : You\nC: 5:\nD: 5: , ,a\nE: 1e1: P\nF: 0x10\nG: -2\nH: 9\n',
  'journey\nA: 5: Zoë, Ann, 😀, Émile, ann, 𝔘, Ａ\n',
  'journey\nA:5:Me\n  B :3: You, Me\n',
  'journey\nA\n',
  'journey\nA: \n',
  'journey\n: 5\n',
  'journey\n;\n',
  'journey\nA: 5; B: 4\n',
  'journey\naccTitle:   lead  \naccDescr {\n  one\n\n   two  \n}\nA: 1\n',
  'journey\naccDescr: inline\naccTitle: t\n',
  'journey\naccDescr {\nnever closed\n',
  'journey\naccTitle:',
  'journeyx\nA: 1\n',
  'JOURNEY\nTITLE T\nSECTION S\nA: 1\n',
  'journey\n😀 task: 4: 😀\n',
  'journey %% c\nA: 1 %% d\n# hash\nB: 2\n',
  '---\ntitle: front\n---\njourney\nA: 1\n',
  '---\ntitle: front\n---\njourney\ntitle own\nA: 1\n',
];

await h.write({
  type: 'journey',
  tests: [...h.files('tests/compat/journey', /\.(?:spec|test)\.[jt]s$/), ...h.files('tests/journey', /^(?!oracle\.)\w+\.test\.[jt]s$/), 'tests/render/journey.test.ts', 'tests/render/journey-security.test.ts'],
  dump,
  extra: EXTRA,
});
