// Makes model.json, the expected models of the state model test (model_state_test.odin of the
// library's top package): for each input, the state model that the upstream TypeScript parses
// from it (its preprocessing, `parseState` and `StateDb`, called as the upstream's `parse` calls
// them, with the graph that `StateDb` builds), or the error that it throws, as one line of
// canonical text. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/state/testdata/make_model.mjs <upstream repository>
//
// The inputs are the state cases of oracle/expected/state.json, the inputs that the upstream's
// state tests (tests/compat/state, tests/render/state.test.ts) give to the parser and that the
// cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'state', ['tests/compat/state', 'tests/render']);
h.record('src/diagrams/state/parser.ts', 'export function parseState(src: string, db: StateBuilder): Stmt[] {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { state } = await h.load('src/diagrams/state/index.ts');
register(state);

// A statement of a document: its text, or its fields in a fixed order.
function stmt(s) {
  if (typeof s === 'string') return q(s);
  switch (s.stmt) {
    case 'state':
      return rec([
        ['stmt', q('state')],
        ...['id', 'type', 'description', 'descriptions'].map((k) => [k, val(s[k])]),
        ['doc', s.doc === undefined ? 'undefined' : list(s.doc, stmt)],
        ...['note', 'start', 'classes', 'styles', 'textStyles'].map((k) => [k, val(s[k])]),
      ]);
    case 'relation':
      return rec([
        ['stmt', q('relation')],
        ['state1', stmt(s.state1)],
        ['state2', stmt(s.state2)],
        ['description', val(s.description)],
      ]);
    case 'click':
      return rec([
        ['stmt', q('click')],
        ['id', stmt(s.id)],
        ['url', q(s.url)],
        ['tooltip', q(s.tooltip)],
      ]);
    case 'classDef':
      return fields(s, ['stmt', 'id', 'classes']);
    case 'style':
    case 'applyClass':
      return fields(s, ['stmt', 'id', 'styleClass']);
    case 'dir':
      return fields(s, ['stmt', 'value']);
  }
  throw new Error(`unknown statement ${s.stmt}`);
}

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['rootDoc', list(db.rootDoc, stmt)],
    ['states', list([...db.states.entries()], ([k, s]) => '[' + q(k) + ',' + stmt(s) + ']')],
    ['relations', list(db.relations, (r) => fields(r, ['id1', 'id2', 'relationTitle']))],
    ['classes', list([...db.classes.entries()], ([k, c]) => '[' + q(k) + ',' + fields(c, ['id', 'styles', 'textStyles']) + ']')],
    ['links', list([...db.links.entries()], ([k, l]) => '[' + q(k) + ',' + fields(l, ['url', 'tooltip']) + ']')],
    [
      'nodes',
      list(db.graph.nodes, (n) =>
        fields(n, ['id', 'shape', 'label', 'description', 'cssClasses', 'cssCompiledStyles', 'cssStyles', 'type', 'isGroup', 'parentId', 'dir', 'position', 'noteFor', 'colorIndex'])
      ),
    ],
    ['edges', list(db.graph.edges, (e) => fields(e, ['id', 'start', 'end', 'label', 'classes', 'pattern']))],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, notes, regions, classes and styles, links, and the errors of the model.
const EXTRA = [
  'stateDiagram-v2\n😀 --> B\n  C -->\n',
  'stateDiagram-v2\n😀😀 --> B: x😀\nnote left of 😀😀:😀note\n',
  'stateDiagram-v2\nnote right of A:😀x\nnote left of B: é\nnote left of C:é😀\n',
  'stateDiagram-v2\nA --> B: x\u2028y\nstate\u3000S {\n\u00a0a --> b\n}\n',
  'stateDiagram-v2\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'stateDiagram-v2\naccDescr: d\nA --> B\n',
  'stateDiagram-v2\nstate A {\n  direction LR\n  a --> b\n  --\n  c --> d\n  --\n  e\n}\ndirection RL\ndirection BT\n',
  'stateDiagram-v2\nstate A {\n  a --> b\n  --\n}\n',
  'stateDiagram-v2\nstate A {\n  --\n  --\n  x\n}\n',
  'stateDiagram-v2\n[*] --> A\nstate A {\n  [*] --> a\n  a --> [*]\n}\nA --> [*]\n',
  'stateDiagram-v2\nstate "Long name" as L\nstate "Desc" as D:extra\nL : more\nL : and more\nD --> L\n',
  'stateDiagram-v2\nstate "Comp" as C {\n  x\n}\nC : one\nC : two\n',
  'stateDiagram-v2\nstate f <<fork>>\nstate j [[join]]\nstate c <<choice>>\n[*] --> f\nf --> a\nf --> b\na --> j\nb --> j\nj --> c\nc --> [*]\n',
  'stateDiagram-v2\nclassDef hot fill:#f00,color:white;font-weight:bold\nclassDef cold fill:#00f;\nclassDef empty\nclass a,b hot\nclass c cold\na --> b:::cold\nb:::hot --> c\nstyle a,c fill:#ff0,stroke:#000;\nstyle  zz color:red\n',
  'stateDiagram-v2\nclassDef default fill:#eee\nclass a default\na --> b\n',
  'stateDiagram-v2\nA --> B\nclick A "https://example.com" "tip &amp; more"\nclick B href "javascript:alert(1)"\nclick A href "https://e.com/2"\n',
  'stateDiagram-v2\nA --> B\nclick A "u"\n',
  'stateDiagram-v2\nnote "floating" as N\nnote right of A\n  line one\n  line two\nend note\nA --> B\n',
  'stateDiagram-v2\nstate A {\n  note left of a : inner\n  a --> b\n}\n',
  'stateDiagram-v2\nscale 350 width\nhide empty description\nA --> B\n',
  'stateDiagram-v2\nscale x\n',
  'stateDiagram-v2\nstate a b {\n}\n',
  'stateDiagram-v2\nstate A {\n  state B {\n    state A {\n    }\n  }\n}\n',
  'stateDiagram-v2\nA --> A: self\nA --> A: again\nstate C {\n  x\n}\nC --> C\nC --> x\nx --> C\n',
  'stateDiagram-v2\na%%b --> c\n%%d --> e\nf --> g %% comment\n# hash\n',
  'stateDiagram-v2\n}\n',
  'stateDiagram-v2\nstate A {\n',
  'stateDiagram-v2\nA -->\n',
  'stateDiagram-v2\nnote left of\n',
  'stateDiagram-v2\nnote right of A\nno end\n',
  'stateDiagram-v2\nclassDef\n',
  'stateDiagram-v2\nclass\n',
  'stateDiagram-v2\nstyle\n',
  'stateDiagram-v2\nclick A\n',
  'stateDiagram-v2\nA : desc\nstate A {\n  b\n}\n',
  'stateDiagram\nA --> B\n',
  'stateDiagram-v2;A --> B;B --> C',
  '   stateDiagram-v2  \n\n\nA --> B',
  'stateDiagram-v2\n\u00e9\u00e8 --> \u4e2d\u6587: x\n',
  'stateDiagram-v2\nA --> B: &amp; #9829; #quot;\n',
  'stateDiagram-v2\nstate "a" as b\nstate "c" as d {\n  e\n}\nstate "" as f\n',
  'stateDiagram-v2\nA:::x --> B\nC::: --> D\n',
  'stateDiagram-v2\n[*]:::c --> [*]\n',
  'stateDiagram-v2\nstate fork_state <<fork>>\n  [*] --> fork_state\n  fork_state --> State2\n  fork_state --> State3\n  state join_state <<join>>\n  State2 --> join_state\n  State3 --> join_state\n  join_state --> State4\n  State4 --> [*]\n',
];

await h.write({
  type: 'state',
  tests: [...h.files('tests/compat/state', /\.spec\.[jt]s$/), 'tests/render/state.test.ts'],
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
