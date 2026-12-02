// Makes model.json, the expected models of the venn model test (model_venn_test.odin of the
// library's top package): for each input, the venn model that the upstream TypeScript parses
// from it (its preprocessing, `parseVenn` and `VennDb`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/venn/testdata/make_model.mjs <upstream repository>
//
// The inputs are the venn cases of oracle/expected/venn.json, the inputs that the upstream's
// venn tests (tests/compat/venn, tests/render/venn.test.ts) give to the parser and that the cases
// do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'venn', ['tests/compat/venn', 'tests/render']);
h.record('src/diagrams/venn/parser.ts', 'export function parseVenn(src: string, db: VennDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { venn } = await h.load('src/diagrams/venn/index.ts');
register(venn);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['subsets', list(db.subsets, (x) => fields(x, ['sets', 'size', 'label']))],
    ['textNodes', list(db.textNodes, (x) => fields(x, ['sets', 'id', 'label']))],
    ['styles', list(db.styles, (x) => rec([['targets', val(x.targets)], ['styles', entries(x.styles)]]))],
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

// Inputs for the parts of the port that the cases above reach little or not at all: text above
// ASCII (columns of errors are counted in UTF-16 units, ids sort by UTF-16 units), blanks other
// than the space, quotes, numbers, colors, indented texts and the errors of the model.
const EXTRA = [
  'venn-beta\nset 😀\n',
  'venn-beta\nset "😀 x"\nset "\uff5e"\nunion "\uff5e","😀 x"\n',
  'venn-beta\nset "b"\nset "a"\nset "B"\nunion b,a,B["all"]:3\n',
  'venn-beta\ntitle\u3000Hello there\nset A\n',
  'venn-beta\ntitle\nset A\n  text x\ntitle\n  text y\n',
  'venn-beta\nTITLE t # comment\nset A;set B\n',
  'venn-beta\nset A["label"]:+.5\nset B[ plain label ]:-3\nset C[""]\nset D[" "]:1.25\n',
  'venn-beta\nset A\nunion A\n',
  'venn-beta\nset A\nunion A,B,C\n',
  'venn-beta\n  text x\n',
  'venn-beta\nset A\n  text "a b"["L"]\n  text 12["no"]\n\ttext t\nset B\nunion A,B\n  text u\n',
  'venn-beta\nset A\n  text x\nset B\nfoo\n  text y\n',
  'venn-beta\ntext A,B x["y"]\n',
  'venn-beta\nstyle A fill:red, color: #333, stroke:rgb(1, 2, 3), x:rgba( 1,2,3 , 0.5 ) 1.5 bold\n',
  'venn-beta\nstyle A,B fill:"light blue", fill-opacity:0.5\nstyle A fill:blue, fill:green\n',
  'venn-beta\nstyle A fill:\n',
  'venn-beta\nstyle A fill:#ab\n',
  'venn-beta\nstyle A fill:rgb(1,2)\n',
  'venn-beta\nset A:\n',
  'venn-beta\nset A[unclosed\n',
  'venn-beta\nset A["x]\n',
  'venn-beta\nset set-theory\nset text-1\nset _x\nunion set-theory,text-1\n',
  'venn-beta\nset A %% comment\n%%{init: {}}%%\nset B\n',
  'venn-beta\r\nset A\r\n  text x\r\n',
  'venn-beta\nset A\u00a0\n',
  'VENN-BETA\nSET A\nUNION A,A\n',
  'venn-beta\nset A\nunion A,A\n',
  'venn-beta\nset A:99999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999\n',
  'venn-beta\nset A\nset B\nunion A,B:0\nunion B,A:5\n',
  'venn-beta\n,\n',
  'venn-beta\nset\n',
  'venn-beta venn-beta\n',
  '\n\nvenn-beta\n\n\nset A\n\n',
];

await h.write({
  type: 'venn',
  tests: [
    ...h.files('tests/compat/venn', /\.spec\.[jt]s$/),
    'tests/render/venn.test.ts',
  ],
  dump,
  extra: EXTRA,
});
