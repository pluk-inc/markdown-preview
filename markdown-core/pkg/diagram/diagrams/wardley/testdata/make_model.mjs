// Makes model.json, the expected models of the wardley model test (model_wardley_test.odin of
// the library's top package): for each input, the wardley model that the upstream TypeScript
// parses from it (its preprocessing, `parseWardley` and `buildWardley`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/wardley/testdata/make_model.mjs <upstream repository>
//
// The inputs are the wardley cases of oracle/expected/wardley.json, the inputs that the
// upstream's wardley tests (tests/compat/wardley, tests/render/wardley*.test.ts, tests/wardley/stress.test.ts)
// give to the parser and that the cases do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'wardley', ['tests/compat/wardley', 'tests/wardley', 'tests/render']);
h.record('src/diagrams/wardley/parser.ts', 'export function parseWardley(src: string): WardleyAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { wardley } = await h.load('src/diagrams/wardley/index.ts');
register(wardley);

function dumpModel(m) {
  return rec([
    ['title', val(m.title)],
    ['accTitle', val(m.accTitle)],
    ['accDescr', val(m.accDescr)],
    ['nodes', list(m.nodes, (n) => fields(n, ['id', 'label', 'x', 'y', 'className', 'labelOffsetX', 'labelOffsetY', 'inPipeline', 'isPipelineParent', 'inertia', 'sourceStrategy']))],
    ['links', list(m.links, (l) => fields(l, ['source', 'target', 'dashed', 'label', 'flow']))],
    ['trends', list(m.trends, (t) => fields(t, ['nodeId', 'targetX', 'targetY']))],
    ['pipelines', list(m.pipelines, (p) => fields(p, ['nodeId', 'componentIds']))],
    ['annotations', list(m.annotations, (a) => rec([['number', val(a.number)], ['coordinates', list(a.coordinates, (c) => fields(c, ['x', 'y']))], ['text', val(a.text)]]))],
    ['notes', list(m.notes, (n) => fields(n, ['text', 'x', 'y']))],
    ['accelerators', list(m.accelerators, (f) => fields(f, ['name', 'x', 'y']))],
    ['deaccelerators', list(m.deaccelerators, (f) => fields(f, ['name', 'x', 'y']))],
    ['annotationsBox', m.annotationsBox === undefined ? 'undefined' : fields(m.annotationsBox, ['x', 'y'])],
    ['axes', fields(m.axes, ['xLabel', 'yLabel', 'stages', 'stageBoundaries'])],
    ['size', m.size === undefined ? 'undefined' : fields(m.size, ['width', 'height'])],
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
  'wardley-beta\ncomponent 😀 [0.5, 0.5]\n  é [0.1, 0.2]\n',
  'wardley-beta\ncomponent A [0.5, 0.5]\u2028B -> A\n',
  'wardley-beta\ntitle\u3000Hello there\ntitle: legacy\n',
  'wardley-beta\ntitle\n',
  'wardley-beta\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'wardley-beta\naccDescr: d\ncomponent A [0.1, 0.1]\n',
  'wardley-beta\nsize [800, 600]\nsize [0, 99999999999999999999999]\n',
  'wardley-beta\nevolution A @ 0.25 / B -> C @ 0.5 -> D / E @ 0.75 -> F @ 1.0\n',
  'wardley-beta\nevolution  spaced  ->  "quoted " / " second " -> x\n',
  'wardley-beta\nevolution A @ 0.2 -> B\n',
  'wardley-beta\nanchor User [0.95, 0.5]\nanchor User [0.5, 0.95]\ncomponent User [0.3, 0.3]\n',
  'wardley-beta\ncomponent A [0.5, 0.5] label [-0, -10] (market) (inertia)\ncomponent B [50, 50] (buy) inertia\ncomponent C [1.5, 0.5]\n',
  'wardley-beta\ncomponent A [0.5, 0.5]\ncomponent A [0.6, 0.6] label [1, 2]\ncomponent A [0.7, 0.7]\n',
  'wardley-beta\ncomponent A [0.5, 101.0]\n',
  'wardley-beta\ncomponent A [-0.5, 0.5]\n',
  'wardley-beta\nnote "n" [0.5, 200.5]\n',
  'wardley-beta\npipeline Missing {\n  component X [0.2]\n}\n',
  'wardley-beta\ncomponent P [0.5, 0.5]\npipeline P {\n  component X [0.2] label [-5, 5]\n  component "Y z" [0.8]\n}\npipeline P {\n  component W [0.4]\n}\nX -> P\nP -> X\nP_X -> W\n',
  'wardley-beta\ncomponent P [0.5, 0.5]\ncomponent P_X [0.1, 0.1]\npipeline P {\n  component X [0.2]\n}\n',
  "wardley-beta\ncomponent A [0.1, 0.1]\ncomponent B [0.9, 0.9]\nA +> -> B\nA -> B +<\nA +<> B\nA +'lbl'> B\nA +'x<y'> B\nA +''<> B ; also\nA -.-> B ; label here \nA --> B\nA > B;x\nC -> D\n",
  'wardley-beta\ncomponent A [0.1, 0.1]\nevolve A 0.9\nevolve A 0.5\nevolve Nope 0.5\nevolve A 1.5\n',
  'wardley-beta\nannotations [0.1, 0.2]\nannotations [5, 7]\nannotation 2,[0.3, 0.4] "two"\nannotation 1,[3, 0.4] ""\n',
  'wardley-beta\nannotation 1,[300, 0.4] "x"\n',
  'wardley-beta\naccelerator Fast [0.2, 0.3]\ndeaccelerator Slow [0.6, 0.7]\naccelerator "Q é" [1.0, 0.0]\n',
  'wardley-beta\ncomponent builder [0.1, 0.1]\ncomponent marketing [0.1, 0.1]\n',
  'wardley-beta\ncomponent Rock & Roll f(x) [0.1, 0.1]\ncomponent a-b-> [0.1, 0.1]\n',
  'wardley-beta\ncomponent 123.4 [0.1, 0.1]\n',
  'wardley-beta\ncomponent A [0.1 0.1]\n',
  'wardley-beta\nfoo\n',
  'wardley-beta\nsize [1.5, 2]\n',
  'wardley-beta\ncomponent "a\\"b" [0.1, 0.1]\ncomponent \'s\' [0.2, 0.2]\n',
  'wardley-beta\ncomponent A [0.1, 0.1] %% comment\n%% line\ncomponent B [0.2, 0.2]\n',
  '   wardley-beta  \n\n\ncomponent A [0.1, 0.1]',
  'wardley-beta\npipeline A {\n}\n',
  'wardley-beta\ncomponent A [0.1, 0.1]\npipeline A {component X [0.2]}\n',
  'wardley-beta\ncomponent A [0.1, 0.1]\nA ->\n',
  'wardley-beta\nA -> B\n',
  '---\ntitle: front\n---\nwardley-beta\ncomponent A [0.1, 0.1]\n',
  'wardley-beta\ncomponent A [0.1, 0.1]\nA -> B;\n',
];

await h.write({
  type: 'wardley',
  tests: [
    ...h.files('tests/compat/wardley', /\.spec\.[jt]s$/),
    // tests/wardley/oracle.test.ts needs Mermaid's own parser, which is not here.
    'tests/wardley/stress.test.ts',
    'tests/render/wardley.test.ts',
    'tests/render/wardley-security.test.ts',
  ],
  perTest: 200,
  harvestLimit: 20000,
  dump,
  extra: EXTRA,
});
