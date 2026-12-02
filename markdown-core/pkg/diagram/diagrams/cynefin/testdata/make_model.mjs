// Makes model.json, the expected models of the cynefin model test (model_cynefin_test.odin of
// the library's top package): for each input, the model that the upstream TypeScript parses
// from it (its preprocessing, `parseCynefin` and `buildCynefin`, called as the upstream's `parse`
// calls them), or the error that it throws, as one line of canonical text. The test writes the
// same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/cynefin/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/cynefin.json, the inputs that the upstream's
// cynefin tests (tests/compat/cynefin, tests/cynefin, tests/render/cynefin*.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'cynefin', ['tests/compat/cynefin', 'tests/cynefin', 'tests/render']);
h.record('src/diagrams/cynefin/parser.ts', 'export function parseCynefin(src: string): CynefinAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { cynefin } = await h.load('src/diagrams/cynefin/index.ts');
register(cynefin);

function dumpModel(m) {
  return rec([
    ['title', val(m.title)],
    ['accTitle', val(m.accTitle)],
    ['accDescr', val(m.accDescr)],
    ['domains', list([...m.domains.entries()], ([k, d]) => rec([['key', q(k)], ['name', q(d.name)], ['items', list(d.items, (i) => q(i.label))]]))],
    ['transitions', list(m.transitions, (t) => fields(t, ['from', 'to', 'label']))],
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
  'cynefin-beta\n',
  'cynefin-beta:\ncomplex\n  "a"\n',
  'cynefin-beta\ncomplex\n  "a"\n  "b"\ncomplex\n  "c"\nclear\n',
  'cynefin-beta\ncomplex --> clear : "go"\nclear --> clear\nchaotic --> complex: ""\n',
  'cynefin-beta\ncomplex --> clear :\n',
  'cynefin-beta\ncomplex --> nowhere\n',
  'cynefin-beta\ncomplexity\n',
  'cynefin-beta\n"lonely"\n',
  'cynefin-beta\ntitle\u3000T😀\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'cynefin-beta\naccDescr: d\ncomplex "a" "b"\n',
  'cynefin-beta\nconfusion\n "1"\n "2"\n "3"\n "4"\n "5"\n',
  'cynefin-beta\ncomplex\n  \'single\' "x\\"y"\n',
  'cynefin-beta\n😀\n',
  'cynefin-beta %% c\ncomplex %% c\n  "a" %% c\n',
  'cynefin\n',
  '  \n\ncynefin-beta',
  'cynefin-beta\ncomplex --> \n',
  'cynefin-beta\ntitle a\ntitle b\n',
];


await h.write({
  type: 'cynefin',
  tests: [
    ...h.files('tests/compat/cynefin', /\.(spec|test)\.[jt]s$/),
    ...h.files('tests/cynefin', /\.test\.[jt]s$/),
    ...h.files('tests/render', /^cynefin.*\.test\.ts$/),
  ],
  dump,
  extra: EXTRA,
});
