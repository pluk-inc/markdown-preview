// Makes model.json, the expected models of the timeline model test (model_timeline_test.odin of the
// library's top package): for each input, the timeline model that the upstream TypeScript
// parses from it (its preprocessing, `parseTimeline` and `TimelineDb`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/timeline/testdata/make_model.mjs <upstream repository>
//
// The inputs are the timeline cases of oracle/expected/timeline.json, the inputs that the
// upstream's timeline tests (tests/compat/timeline, tests/timeline,
// tests/render/timeline*.test.ts) give to the parser and that the
// cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'timeline', ['tests/compat/timeline', 'tests/timeline', 'tests/render']);
h.record('src/diagrams/timeline/parser.ts', 'export function parseTimeline(src: string, db: TimelineDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { timeline } = await h.load('src/diagrams/timeline/index.ts');
register(timeline);

function dumpModel(model) {
  return rec([
    ['title', val(model.title)],
    ['accTitle', val(model.accTitle)],
    ['accDescr', val(model.accDescr)],
    ['direction', val(model.direction)],
    ['sections', val(model.sections)],
    ['periods', list(model.periods, (p) => fields(p, ['text', 'events', 'section', 'sectionIndex']))],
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

// Inputs for the parts of the port that the cases above reach little or not at all: the
// directions, titles, sections and events after a space wider than a byte, bare titles, events
// before a period, periods before the first section, text above ASCII, and the accessibility
// values.
const EXTRA = [
  'timeline LR\n2020 : a\n',
  'timeline TD\n2020 : a : b\n',
  'timeline\tlr\n2020 : a\n',
  'timelineTD\n2020 : a\n',
  'timeline tdx\n2020 : a\n',
  'timeline\ntitle　Wide space\nsection　Wide\n2020 :　event　: more\n',
  'timeline\ntitle Nbsp\nsection Odd\n2020 : a\n',
  'timeline\ntitle   \n2020 : a\n',
  'timeline\ntitle\r\n2020 : a\n',
  'timeline\nsection\nNext line\n2020 : a\n',
  'timeline\nsection S: x\n2020 : a\n',
  'timeline\n: event first\n',
  'timeline\n2020\n: a\n: b\n2021 : c :d : e\n',
  'timeline\n2019 : early\nsection S\n2020 : a\n',
  'timeline\n2020 # comment\n',
  'timeline\n2020 :\n',
  'timeline\n😀 era : 漢字 : é\n',
  'timeline\naccTitle:   lead  \naccDescr {\n  one\n\n   two  \n}\n2020 : a\n',
  'timeline\naccDescr: inline\naccTitle: t\n',
  'timeline\naccDescr {\nnever closed\n',
  'timeline\naccTitle:',
  'timelinex\n2020 : a\n',
  'TIMELINE\nTITLE T\nSECTION S\n2020 : a\n',
  'timeline %% c\n2020 : a %% d\n',
  '---\ntitle: front\n---\ntimeline\n2020 : a\n',
  '---\ntitle: front\n---\ntimeline\ntitle own\n2020 : a\n',
];

await h.write({
  type: 'timeline',
  tests: [...h.files('tests/compat/timeline', /\.(?:spec|test)\.[jt]s$/), ...h.files('tests/timeline', /^(?!oracle\.)\w+\.test\.[jt]s$/), 'tests/render/timeline.test.ts', 'tests/render/timeline-security.test.ts'],
  dump,
  extra: EXTRA,
  perTest: 200,
});
