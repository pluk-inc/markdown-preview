// Makes model.json, the expected models of the block model test (model_block_test.odin of the
// library's top package): for each input, the block model that the upstream TypeScript parses
// from it (its preprocessing, `parseBlock` and `BlockDb`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/block/testdata/make_model.mjs <upstream repository>
//
// The inputs are the block cases of oracle/expected/block.json, the inputs that the upstream's
// block tests (tests/compat/block, tests/block, tests/render/block.test.ts) give to the parser
// and that the cases do not have (the security test gives thousands of mutated inputs, which
// the fuzzer of the port covers: it is left out), and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'block', ['tests/compat/block', 'tests/block', 'tests/render']);
h.record('src/diagrams/block/parser.ts', 'export function parseBlock(src: string, db: BlockBuilder): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { block } = await h.load('src/diagrams/block/index.ts');
register(block);

const fields = (o, names) => names.map((k) => [k, val(o[k])]);

const BLOCK_FIELDS = ['id', 'type', 'label', 'columns', 'widthInColumns', 'width', 'directions', 'classes', 'styles', 'colorIndex'];
// A block and the blocks under it. The tree can be deep: a stack, not recursion.
function tree(root) {
  const text = (b) => rec([...fields(b, BLOCK_FIELDS), ['children', '\u0000']]);
  const out = [];
  const stack = [[root, 0]];
  while (stack.length > 0) {
    const top = stack[stack.length - 1];
    const [b, at] = top;
    const children = b.children ?? [];
    if (at === 0) {
      const [head] = text(b).split('\u0000');
      out.push(head + '[');
    }
    if (at === children.length) {
      out.push(']}');
      stack.pop();
      continue;
    }
    if (at > 0) out.push(',');
    top[1] = at + 1;
    stack.push([children[at], 0]);
  }
  return out.join('');
}

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['root', tree(db.root)],
    ['blocks', val(db.blocks.map((b) => b.id))],
    ['edges', list(db.edges, (e) => rec(fields(e, ['id', 'start', 'end', 'label', 'type', 'thickness', 'pattern', 'directions', 'arrowTypeEnd', 'arrowTypeStart'])))],
    ['classes', list([...db.classes.entries()], ([k, c]) => '[' + q(k) + ',' + rec(fields(c, ['id', 'styles', 'textStyles'])) + ']')],
    ['byId', list([...db.byId.entries()], ([k, b]) => '[' + q(k) + ',' + rec(fields(b, BLOCK_FIELDS)) + ']')],
  ]);
}


// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// the link forms, the shapes, arrows, composites and their headers, classes and styles before
// and after their blocks, space blocks and the errors of the lexer, the parser and the model.
const EXTRA = [
  'block\n😀A["x"] B\n  C(\n',
  'block\n  😀😀 --> B\n',
  'block\nA\u3000B\u00a0C\u2028D\n',
  'block\nA\uFEFFB["é😀"]\n',
  'block-beta\ncolumns auto\nA B\n',
  'block\ncolumns 0\nA B\n',
  'block\ncolumns 007\nA B C D E\n',
  'block\ncolumns\u30002\nA B\n',
  'block\ncolumns 3\nA:2 B:5 C:0 D\n',
  'block\nA:' + '9'.repeat(30) + ' B\n',
  'block\nspace space:3 space:0 A space:x\n',
  'block\nspace:' + '9'.repeat(400) + '\n',
  'block\nspace:60000 space:50000\n',
  'block\nA["a"] B("b") C(("c")) D>"d"] E{"e"} F{{"f"}} G(["g"]) H[["h"]] I[("i")] J((("j"))) K[/"k"/] L[\\"l"\\] M[/"m"\\] N[\\"n"/]\n',
  'block\nA(-"a"-) B[|"b"] C[)"c"]\n',
  'block\nA<["x"]>(right) B<["y"]>(left, up) C<[" "]>(x) D<["z"]>(y,down) E<["w"]>( up )\n',
  'block\nA<["x"]>(sideways)\n',
  'block\nA<["x"]>(right\n',
  'block\nA --> B\nA --- C\nA -.- D\nA -.-> E\nA ==> F\nA === G\nA <--> H\nA x--x I\nA o--o J\nA ..-> K\n',
  'block\nA -- "label" --> B\nA -. "dotted" .-> C\nA == "thick" ==> D\nA -- "`md`" --> E\n',
  'block\nA -- "x" -- B\n',
  'block\nA --> B --> C --> A\nA --> B\n',
  'block\nA:3 --> B\n',
  'block\nA->B\n',
  'block\nA=>B\n',
  'block\nblock:G:2\nA B\nend\nblock:H["Title"]\nC\nend\nblock\nD\nend\n',
  'block\nblock:G --> H\nA\nend\n',
  'block\nblock:G\ncolumns 2\nA B C\nend\ncolumns 1\n',
  'block\nblock\nend\n',
  'block\nblock\nA\n',
  'block\nA\nend\n',
  'block\nend\n',
  'block\nblock:\nA\nend\n',
  'block\nblock-beta\nA\nend\n',
  'block\nclassDef hot fill:#f00,color:#fff;\nclassDef cool fill:blue;stroke:red\nclass A,B hot\nclass  C , D cool\nA B C\nstyle A fill:#0f0,stroke-width:2px\nstyle D color:red\nD\n',
  'block\nclassDef DEFAULT fill:red\n',
  'block\nclassDef default fill:#eee\nA\n',
  'block\nclassDef x\nA\n',
  'block\nclass A\n',
  'block\nstyle A\n',
  'block\nstyle A,B fill:red\nA\nA["again"]\nA("round")\n',
  'block\nA\nA\nA["L"]\n',
  'block\nroot\n',
  'block\nid-1 space id-1-0\n',
  'block\naccTitle: t\naccDescr: d\nA\n',
  'block\naccDescr { x }\nA\n',
  'block\ndefault\n',
  'block\nlinkStyle\n',
  'block\ninterpolate\n',
  'block\nA[\n',
  'block\nA["x\n',
  'block\nA["`x\n',
  'block\nA["`x"]\n',
  'block\nA[]\n',
  'block\n:5\n',
  'block\nA:\n',
  'block\nA -- B\n',
  'block\n"x"\n',
  'block\n',
  'block',
  'block-beta;A',
  '---\ntitle: T\n---\nblock\nA\n',
  'block\nA["&amp; #9829; #quot;"]\n',
  'block\n %% comment\nA %% not\n',
  '   block  \n\n\nA',
  'block\nblockA blocks block-betaX\n',
  'block\ncolumnsX spaceX styleX classX\n',
];

await h.write({
  type: 'block',
  tests: [
    ...h.files('tests/compat/block', /\.spec\.[jt]s$/),
    // Not tests/block/oracle.test.ts, whose helpers need the tools of the original grammar.
    ...h.files('tests/block', /^(?!oracle\.)\w+\.test\.[jt]s$/),
    'tests/render/block.test.ts',
  ],
  // Only an error of the parser is a case: an error of `dumpModel` stops the script before it
  // writes the file.
  dump: (source) => {
    let db;
    try {
      db = parse(source);
    } catch (error) {
      return errorRecord(error);
    }
    return dumpModel(db);
  },
  extra: EXTRA,
  // A model of more than 20,000 characters (thousands of space blocks) only makes the file
  // large: it is left out, but for the cases of the oracle.
  modelLimit: 20000,
});

