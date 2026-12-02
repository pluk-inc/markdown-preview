// Makes model.json, the expected models of the gitGraph model test (model_git_test.odin of the
// library's top package): for each input, the model that the upstream TypeScript builds from it
// (its preprocessing, `parseGit` and `buildGit`, called as the upstream's `parse` calls them),
// or the error that it throws, as one line of canonical text. The test writes the same text from
// the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/git/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/gitGraph.json, the inputs that the upstream's
// gitGraph tests (tests/compat/git) give to the parser and that the cases do not have, and the
// inputs of `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'git', ['tests/compat/git', 'tests/render']);
// The adapter's helper module imports the reference parser, which is not installed: only its
// `toResult` is needed, which stands without it.
h.edit('tests/support/langium.ts', "import * as reference from '@mermaid-js/parser';", 'const reference = {};');
h.record('src/diagrams/git/parser.ts', 'export function parseGit(src: string): GitGraphAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { gitGraph } = await h.load('src/diagrams/git/index.ts');
register(gitGraph);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['direction', val(db.direction)],
    [
      'commits',
      list([...db.commits.entries()], ([id, c]) =>
        rec([['key', q(id)], ...['id', 'message', 'seq', 'type', 'tags', 'parents', 'branch', 'customType', 'customId'].map((k) => [k, val(c[k])])])
      ),
    ],
    ['branches', entries(db.branches)],
    ['lanes', val(db.lanes)],
    ['currentBranch', val(db.currentBranch)],
    ['head', val(db.head === null ? null : db.head.id)],
    ['warnings', val(db.warnings)],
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

// Inputs for the parts of the port that the cases above reach little or not at all: the errors
// of each statement, the ids that are made, names with dots and slashes, the config of the main
// branch, and text above ASCII (columns of errors are counted in UTF-16 units).
const EXTRA = [
  'gitGraph\ncommit\ncommit\ncommit id: "1-a"\ncommit\n',
  'gitGraph\ncommit id: "x"\ncommit id: "x"\n',
  'gitGraph\nbranch main\n',
  'gitGraph\ncheckout nope\n',
  'gitGraph\nmerge main\n',
  'gitGraph\ncommit\nbranch b\nmerge main\n',
  'gitGraph\ncommit\nbranch b\ncommit\ncheckout main\nmerge c\n',
  'gitGraph\ncommit\nbranch b\ncheckout main\nmerge b\n',
  'gitGraph\ncommit\nbranch b\ncommit\ncheckout main\ncommit\nmerge b id: "m" tag: "t" type: REVERSE\nmerge b\n',
  'gitGraph\ncommit id: "a"\nbranch b\ncommit id: "c"\ncheckout main\nmerge b id: "a"\n',
  'gitGraph\ncommit id: "a"\ncherry-pick id: "a"\n',
  'gitGraph\ncherry-pick id: "zz"\n',
  'gitGraph\ncommit id: "a"\nbranch b\ncommit id: "c"\ncheckout main\nmerge b id: "m"\nbranch d\ncommit\ncherry-pick id: "m"\ncherry-pick id: "m" parent: "zz"\n',
  'gitGraph\ncommit id: "a"\nbranch b\ncommit id: "c"\ncheckout main\nmerge b id: "m"\nbranch d\ncommit\ncherry-pick id: "m" parent: "c"\ncherry-pick id: "c" tag: "" tag: "x"\n',
  'gitGraph\nbranch b\ncommit id: "c"\ncheckout main\ncherry-pick id: "c"\n',
  'gitGraph\ncommit\nbranch a/b.c order: 3\nbranch d order: 1\nswitch main\nbranch e\n',
  'gitGraph\nbranch x order: 99999999999999999999999\nbranch y order: 1.5\n',
  'gitGraph LR:\ncommit\n',
  'gitGraph BT:\ncommit\n',
  'gitGraph:\ncommit\n',
  'gitGraph TB\ncommit\n',
  '---\nconfig:\n  gitGraph:\n    mainBranchName: trunk\n    mainBranchOrder: 2\n---\ngitGraph\ncommit\nbranch b order: 1\n',
  '---\nconfig:\n  gitGraph:\n    mainBranchName: 5\n    mainBranchOrder: .nan\n---\ngitGraph\nbranch b\nbranch c order: 1\n',
  'gitGraph\ntitle T\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\ncommit\n',
  'gitGraph\ncommit msg: "m" type: HIGHLIGHT tag: "a" tag: "b" id: "x"\ncommit "plain message"\n',
  'gitGraph\ncommit type: OTHER\n',
  'gitGraph\ncommits\n',
  'gitGraph\n😀commit\n',
  'gitGraph\ncommit id: "😀"\nbranch "é b"\ncommit\ncheckout "é b"\n',
  'gitGraph\nbranch b\nbranch b\n',
  'gitGraph %% x\n commit %% y\n',
];

await h.write({
  type: 'gitGraph',
  tests: h.files('tests/compat/git', /\.(spec|test)\.[jt]s$/),
  dump,
  extra: EXTRA,
});
