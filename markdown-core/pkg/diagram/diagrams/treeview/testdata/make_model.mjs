// Makes model.json, the expected models of the treeView model test (model_treeview_test.odin of
// the library's top package): for each input, the model that the upstream TypeScript parses
// from it (its preprocessing, `readTreeView` and `buildTreeView`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test writes the
// same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/treeview/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/treeView.json, the inputs that the upstream's
// treeView tests (tests/compat/treeview, tests/treeview, tests/render/treeview*.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'treeview', ['tests/compat/treeview', 'tests/treeview', 'tests/render']);
h.record('src/diagrams/treeview/model.ts', 'export function readTreeView(source: string): TreeViewAst {', 'source');
const { register, parse } = await h.load('src/core.ts');
const { treeView } = await h.load('src/diagrams/treeview/index.ts');
register(treeView);

function dumpNode(n) {
  return rec([
    ...['id', 'level', 'name', 'nodeType', 'icon', 'cssClass', 'description'].map((k) => [k, val(n[k])]),
    ['children', list(n.children, dumpNode)],
  ]);
}

function dumpModel(m) {
  return rec([
    ['title', val(m.title)],
    ['accTitle', val(m.accTitle)],
    ['accDescr', val(m.accDescr)],
    ['count', val(m.count)],
    ['root', dumpNode(m.root)],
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
  'treeView-beta\n',
  'treeView-beta\nsrc/\n  main.ts\n  lib/\n    a.ts\n  b.ts\nREADME.md\n',
  'treeView-beta\n"quoted name/"\n  \'single\'\n  bare name with spaces   \n',
  'treeView-beta\na :::highlight\nb icon(fa:folder) ## a note\nc icon() :::x-y ## d\nd ## only\ne icon(pack:)\n',
  'treeView-beta\na   :::  \nb ::: 1x\n',
  'treeView-beta\ntitle Files\naccTitle: t\naccDescr: d\nx\n',
  'treeView-beta\naccDescr {\n  one\n   two\n}\nx\n',
  'treeView-beta\ntitle\nx\n',
  'treeView-beta\ntitlex\n',
  'treeView-beta\n\t\ttabbed\n  \t mixed\n',
  'treeView-beta\nroot/\n├── a/\n│   ├── b.txt\n│   └── c.txt\n└── d.txt\n',
  'treeView-beta\nroot/\n┣━━ a/\n┃   ┗━━ b.txt\n┗━━ c\n',
  'treeView-beta\nroot\n├──\n',
  'treeView-beta\nroot\n├── a\n    b\n',
  'treeView-beta\nSection ─ A.txt\n├── x\n',
  'treeView-beta\nroot\n\t├── tabbed\n\t│\t└── deeper\n',
  'treeView-beta\nroot\n├── a "x\n└── b\n',
  'treeView-beta\nroot\n├── "unclosed\n',
  'treeView-beta\n%% comment\nroot\n├── 😀 a\n│   └── é b\n',
  'treeView-beta\n😀\n  漢字/\n',
  'treeView-beta x\n',
  'treeView-betax\n',
  'treeview-beta\n',
  '"a"\n',
  'treeView-beta\n"a" b\n',
  'treeView-beta\nroot\n├── a\n├──    \n',
  'treeView-beta\n  ├── a\nb ## x\n  │\n',
  'treeView-beta\n a\n  b\n c\n   d\n',
  'treeView-beta\nx\u2028y\n',
];


await h.write({
  type: 'treeView',
  tests: [
    ...h.files('tests/compat/treeview', /\.(spec|test)\.[jt]s$/),
    ...h.files('tests/treeview', /\.test\.[jt]s$/),
    ...h.files('tests/render', /^treeview.*\.test\.ts$/),
  ],
  perTest: 200,
  harvestLimit: 20000,
  dump,
  extra: EXTRA,
});
