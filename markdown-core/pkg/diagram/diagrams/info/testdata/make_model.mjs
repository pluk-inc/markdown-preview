// Makes model.json, the expected models of the info model test (model_info_test.odin of
// the library's top package): for each input, the info model that the upstream TypeScript
// parses from it (its preprocessing, `parseInfo` and `buildInfo`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/info/testdata/make_model.mjs <upstream repository>
//
// The inputs are the info cases of oracle/expected/info.json, the inputs that the upstream's
// info tests (tests/compat/info, tests/render/info*.test.ts, tests/info/stress.test.ts)
// give to the parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'info', ['tests/compat/info', 'tests/info', 'tests/render']);
// The specs read their results through tests/support/langium.ts, which imports Mermaid's own
// parser for its other helpers: that parser is not here, and the specs do not need it.
h.edit('tests/support/langium.ts', /^import \* as reference from '[^']*';$/m, "const reference = {} as any;");
h.record('src/diagrams/info/parser.ts', 'export function parseInfo(src: string): InfoAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { info } = await h.load('src/diagrams/info/index.ts');
register(info);

function dumpModel(m) {
  return fields(m, ['title', 'accTitle', 'accDescr']);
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
  'info\n',
  'info showInfo\n',
  'info\nshowInfo\ntitle  Some  title  \n',
  'info\n\n\nshowInfo\n\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'info\naccDescr: d\ntitle x\naccTitle: a\ntitle y\n',
  'info\ntitle\u3000Hello there\n',
  'info\ntitle 😀 é\n',
  'info\ntitle\n',
  'info\nshowInfo showInfo\n',
  'info\ntitle x showInfo\n',
  'info x\n',
  'info\nfoo\n',
  'info\naccTitle: a accDescr: b\n',
  'info %% comment\n%% line\ntitle t %% c\n',
  '   info  \n\n\ntitle t',
  'info;title t',
  '---\ntitle: front\n---\ninfo\n',
  '---\ntitle: front\n---\ninfo\ntitle inner\n',
  'info\n\u2028title t\n',
];

await h.write({
  type: 'info',
  tests: [
    ...h.files('tests/compat/info', /\.(?:spec|test)\.[jt]s$/),
    // tests/info/oracle.test.ts needs Mermaid's own parser, which is not here.
    'tests/info/stress.test.ts',
    'tests/render/info.test.ts',
    'tests/render/info-security.test.ts',
  ],
  dump,
  extra: EXTRA,
});
