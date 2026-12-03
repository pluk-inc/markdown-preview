// Makes model.json, the expected models of the model test (model_test.odin of the library's
// top package): for each input, the flowchart model that the upstream TypeScript parses from
// it (its preprocessing, `parseFlowchart` and `FlowDb`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/flowchart/testdata/make_model.mjs <upstream repository>
//
// With Node 24: a later Node may not have the option.
//
// The inputs are the flowchart cases of oracle/expected/flowchart.json, the inputs that the
// upstream's flowchart tests (tests/flowchart, tests/compat/flowchart) give to the parser and
// that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'flowchart', ['tests/compat/flowchart', 'tests/flowchart']);
h.record('src/diagrams/flowchart/parser.ts', 'export function parseFlowchart(source: string, db: FlowDb): void {', 'source', { outer: false });
const { register, parse } = await h.load('src/core.ts');
const { flowchart } = await h.load('src/diagrams/flowchart/index.ts');
register(flowchart);

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['defaultEdgeStyle', val(db.defaultEdgeStyle)],
    ['defaultInterpolate', val(db.defaultInterpolate)],
    [
      'nodes',
      list([...db.nodes.values()], (n) =>
        fields(n, [
          'id',
          'text',
          'labelType',
          'type',
          'styles',
          'classes',
          'dir',
          'props',
          'link',
          'linkTarget',
          'icon',
          'form',
          'pos',
          'img',
          'constraint',
          'assetWidth',
          'assetHeight',
        ])
      ),
    ],
    [
      'edges',
      list(db.edges, (e) =>
        fields(e, [
          'start',
          'end',
          'type',
          'text',
          'labelType',
          'stroke',
          'length',
          'style',
          'classes',
          'id',
          'isUserDefinedId',
          'interpolate',
          'animate',
          'animation',
        ])
      ),
    ],
    ['classes', list([...db.classes.values()], (c) => fields(c, ['id', 'styles', 'textStyles']))],
    ['subgraphs', list(db.subgraphs, (s) => fields(s, ['id', 'nodes', 'title', 'classes', 'dir', 'labelType', 'metadata']))],
    ['tooltips', list([...db.tooltips.entries()], ([k, v]) => '[' + q(k) + ',' + q(v) + ']')],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, metadata, the edge limit, and positions mapped back over trimmed braces.
const big = 'graph TD\n' + Array.from({ length: 75 }, (_, i) => 'a' + i).join(' & ') + ' --> ' + Array.from({ length: 70 }, (_, i) => 'b' + i).join(' & ') + '\n';
const EXTRA = [
  'graph TD\n😀A --> B\n  C[😀 x] --> D(\n',
  'graph TD\n  😀😀 --> B\n',
  'graph TD\nA --> B\u2028direction LR\n',
  'graph TD\nA --> B direction\n TB x\n',
  'graph TD\nsubgraph S\ndirection\u3000BT\nA\nend\n',
  'graph TD\nclick A href\u00a0"http://x"\n',
  'graph TD\nA["\\""]-->B[\'"\']\nC("")\n',
  'graph TD\nA["x"] --> B\nA@{ shape: rect, label: "", icon: "fa:x", w: [5], h: true, img: "x.png", pos: t, constraint: on, form: circle }\n',
  'graph TD\nA@{ shape: Rect }\n',
  'graph TD\nA@{ shape: foo_bar }\n',
  'graph TD\nA@{ shape: nope }\n',
  'graph TD\nA@{ label: 5, labelType: string }\n',
  'graph TD\nA@{ label: "a\n  b" }\n',
  'graph TD\nA@{ x: [ }\n',
  'graph TD\nA e1@--> B\ne1@{ curve: 0, animate: null, animation: fast }\n',
  'graph TD\nA e1@--> B\ne1@{ curve: 7 }\nlinkStyle 0 interpolate basis\n',
  'graph TD\nA-->B\nA-->C\nlinkStyle 0,1 stroke:red\nlinkStyle 99999999999999999999999 stroke:red\n',
  'graph TD\nA-->B\nlinkStyle 007 stroke:red\n',
  'graph TD\nlinkStyle default stroke:red,fill:blue\nA-->B\n',
  'graph TD\nlinkStyle 0 stroke:red\n',
  'graph TD\nA-->B\nlinkStyle 0 interpolate basis\nlinkStyle default interpolate linear\nA-->C\n',
  big,
  'graph TD\nA --> B }   \n  C }\n D\n x ¦\n',
  'graph TD\nA{ x }  \n   B -->\n',
  'graph TD\nA["&amp; #9829; #quot;"] --> B ¦\n',
  '---\ntitle: Hello\nconfig:\n  flowchart:\n    inheritDir: true\n---\nflowchart LR\nsubgraph S\nA\nend\nsubgraph T\ndirection TB\nB\nend\n',
  '---\nconfig:\n  flowchart:\n    inheritDir: "true"\n---\nflowchart LR\nsubgraph S\nA\nend\n',
  'graph TD\nsubgraph a b\nA\nend\nsubgraph a b\nB\nend\nsubgraph x[t]\nend\nsubgraph x[u]\nC\nend\nx:::k\nclass x,A z\n',
  'graph TD\nsubgraph S\naccTitle: hi\naccDescr: there\nA\nend\n',
  'graph TD\naccDescr {\n  one\n\n   two\n}\naccTitle:   t  \n',
  'graph TD\nclassDef a,b fill:red\\,blue,color:green,stroke:fill\nclassDef a color:x\n',
  'graph TD\nclick A,B "u" "t1"\nclick A cb "t2"\nclick C call f() "t3"\nclick D call g(a,b)\nclick E href "x" _top\nclick F "x" "y" _parent\nA\n',
  'graph TD\nA -. x .-> B\nC == y ==> D\nE -- z --- F\nG <-- w --> H\nI x-- v --x J\nK o== u ==o L\nM --- N\nO ---> P\nQ ~~~~ R\nS -.-> T\nU <-.-> V\nW -- a ==> X\n',
  'graph TD\nA-->|x|B\nA-->|"y"|B\nA-->|"`z`"|B\nA --o B\nA --x B\nA<--->B\nA--------->B\n',
  'graph TD\nA(-x-)\nB(((y)))\nC((z))\nD[[w]]\nE[(v)]\nF[/u/]\nG[\\t\\]\nH[/s\\]\nI[\\r/]\nJ>q]\nK{{p}}\nL{o}\nM[|a:b|n]\nN([m])\n',
  'graph TD\nA["`**bold** _x_`"] --> B\n',
  'graph\nA-->B\n',
  'graph TD;A-->B;',
  'flowchart-elk TB\nA\n',
  'graph >\nA\n',
  'graph v\nA\n',
  'graph TD\n  A & B@{ shape: circle } & C --> D\n',
  'graph TD\n  A@{ shape: circle } B\n',
  'graph TD\nA ---> B\nA ---> B\nA ---> B\nA e@---> B\nA e@---> B\n',
  'graph TD\nA --> B & C --> D\n',
  'graph TD\nsubgraph\nA\nend\nsubgraph\nB\nend\n',
  'graph TD\nsubgraph A\nA\nend\n',
  'graph TD\nstyle Z fill:#f00\nZ\n',
  'graph TD\nA["x"]\nA\nA[y]\n',
  'graph TD\n A["  \\"q\\"  "]\n',
  'graph TD\n"A" --> B\n',
  'graph TD\nA -->\n',
  'graph TD\nsubgraph S\nA\n',
  'graph TD\nA-- text\n',
  'graph TD\nA --> B\nend\nC\n',
  'graph TD\n\u00e9\u00e8 --> \u4e2d\u6587\n',
  'graph TD\nA[x \u2028 y] --> B\n',
  'graph TD\n %% comment\nA --> B %% not\n',
  'graph TD\nA@{ shape: rect\n  label: "two\n  lines" }\n',
  'graph TD\nA@{ "shape": "rect" }\nB@{ label: "a\\nb" }\n',
  'graph TD\nA{x}   \n  \t \nB ¦\n',
  'graph TD\nA{x} \u3000 \nB -->\n',
  'graph TD\nA@{ shape: rect }   \nC{d}  \nB[x\n',
  'graph TD\nA{é}  \n😀 --> ¦\n',
  'graph TD\nA{x}  \nB{y}\t\nC((¦\n',
];

await h.write({
  type: 'flowchart',
  tests: [...h.files('tests/compat/flowchart', /\.spec\.[jt]s$/), 'tests/flowchart/parser.test.ts'],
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
});
