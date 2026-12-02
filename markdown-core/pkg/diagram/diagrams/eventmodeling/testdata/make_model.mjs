// Makes model.json, the expected models of the eventmodeling model test
// (model_eventmodeling_test.odin of the library's top package): for each input, the model that
// the upstream TypeScript parses from it (its preprocessing, `parseEventModel` and
// `buildEventModel`, called as the upstream's `parse` calls them), or the error that it throws,
// as one line of canonical text. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/eventmodeling/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/eventmodeling.json, the inputs that the upstream's
// eventmodeling tests (tests/compat/eventmodeling, tests/render/eventmodeling*.test.ts) give to
// the parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'eventmodeling', ['tests/compat/eventmodeling', 'tests/render']);
h.record('src/diagrams/eventmodeling/parser.ts', 'export function parseEventModel(src: string): EventModelAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { eventmodeling } = await h.load('src/diagrams/eventmodeling/index.ts');
register(eventmodeling);

function dumpModel(m) {
  const lane = (l) => fields(l, ['index', 'label', 'group', 'namespace']);
  return rec([
    ['title', val(m.title)],
    ['accTitle', val(m.accTitle)],
    ['accDescr', val(m.accDescr)],
    ['lanes', list(m.lanes, lane)],
    [
      'boxes',
      list(m.boxes, (b) =>
        rec([
          ...['id', 'kind', 'entity', 'name', 'namespace', 'reset'].map((k) => [k, val(b[k])]),
          // A lane by its place in the sorted lanes.
          ['lane', val(m.lanes.indexOf(b.lane))],
          ['data', val(b.data)],
          ['dataType', val(b.dataType)],
        ])
      ),
    ],
    ['relations', list(m.relations, (r) => rec([['source', val(m.boxes.indexOf(r.source))], ['target', val(m.boxes.indexOf(r.target))]]))],
    ['notes', list(m.notes, (n) => fields(n, ['frame', 'text', 'dataType']))],
    ['specifications', list(m.specifications, (s) => fields(s, ['frame', 'given', 'when', 'then']))],
    ['entities', val(m.entities)],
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
// comments of each kind, data blocks and their indentation, namespaces, and the errors.
const EXTRA = [
  'eventmodeling\ntf 01 ui 😀\n',
  'eventmodeling\n😀tf 01 ui A\n',
  'eventmodeling\ntf 01 ui A\ntf 01 cmd B\n',
  '---\ntitle: T\n---\neventmodeling\n%% c\ntf 01 ui A\ntf 02 cmd B\ntf 02 evt C\n',
  'eventmodeling\ntf\u300001 ui A\u00a0->> 01\ntf 02\u2028cmd B\n',
  'eventmodeling\ntf 01 ui A "x { y } z"\ntf 02 cmd B \'q\'\ntf 03 evt C {  a  }\ntf 04 rmo D "é😀"\ntf 05 pcr E "{"\n',
  'eventmodeling\ntf 01 ui A [[D]]\ndata D {\n\n     two\n   three  \n\t\ttab\n\n}\ndata D {\n  ignored\n}\n',
  'eventmodeling\ntf 01 ui A [[D]] `json` {x}\ndata D `md` {\r\n  a\r\n}\r\n',
  'eventmodeling\ntf 01 ui A [[Nope]] "inline"\n',
  'eventmodeling\ntf 01 ui Ns.A\ntf 02 cmd Ns.B\ntf 03 evt Other.C\ntf 04 evt Ns.D\ntf 05 ui a.b.c\ntf 06 rmo X.Y\n',
  'eventmodeling\nrf 01 evt A\nresetframe 02 evt B\ntf 03 cmd C ->> 01 ->> 03 ->> 09\ntimeframe 04 ui D ->> 03 ->> 01\n',
  'eventmodeling\nnote 01 {\n  a note\n}\nnote 01 `text` {\n  b\n}\n',
  'eventmodeling\ngwt 01 given cmd A evt B when ui C then evt D rmo E\ngwt 02 given cmd A then evt B\n',
  'eventmodeling\ngwt 01 given cmd A\n',
  'eventmodeling\ngwt 01 given then evt A\n',
  'eventmodeling\nentity A.B.C\nentity D\n',
  'eventmodeling\ntitle My title\naccTitle:   acc  \naccDescr {\n  one\n     two\n}\n',
  'eventmodeling\ntitle\ntitles\n',
  'eventmodeling\naccDescr: d %% c\ntf 01 ui A\n',
  'eventmodeling\n/* block\ncomment */ tf 01 ui A // line comment\n',
  'eventmodeling\ntf 1234 ui A\n',
  'eventmodeling\ntf 01 xx A\n',
  'eventmodeling\ntf 01 ui\n',
  'eventmodeling\ntf 01 ui A.\n',
  'eventmodeling\ntf 01 ui A `bad` "x"\n',
  'eventmodeling\ndata D "inline"\n',
  'eventmodeling\nnote x {\n}\n',
  'eventmodeling\n{\n',
  'eventmodeling\n@\n',
  'eventmodelingX\n',
  'eventmodeling tf 01 ui A',
  'eventmodeling\ntf 01 ui readmodelX\ntf 02 cmd tfx\n',
  'eventmodeling\ntf 01 ui A &amp; #35; "&lt;x&gt;"\n',
];


await h.write({
  type: 'eventmodeling',
  tests: [
    ...h.files('tests/compat/eventmodeling', /\.(?:spec|test)\.[jt]s$/),
    ...h.files('tests/render', /^eventmodeling.*\.test\.ts$/),
  ],
  perTest: 200,
  dump,
  extra: EXTRA,
});
