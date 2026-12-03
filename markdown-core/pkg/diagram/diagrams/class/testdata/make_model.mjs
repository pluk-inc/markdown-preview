// Makes model.json, the expected models of the class model test (model_class_test.odin of the
// library's top package): for each input, the class model that the upstream TypeScript parses
// from it (its preprocessing, `parseClassDiagram` and `ClassDb`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/class/testdata/make_model.mjs <upstream repository>
//
// The inputs are the class cases of oracle/expected/class.json, the inputs that the upstream's
// class tests (tests/compat/class, tests/class but its stress test and its test against the grammar
// of the original, which needs that grammar's tools, tests/render/class*.test.ts) give to the parser
// and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, val, rec, list, fields, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'class', ['tests/compat/class', 'tests/class', 'tests/render']);
// The config that a test gives changes no class model: an input is a case with no config.
h.record('src/diagrams/class/parser.ts', 'export function parseClassDiagram(src: string, db: ClassDb): void {', 'src', { config: false });
const { register, parse } = await h.load('src/core.ts');
const { classDiagram } = await h.load('src/diagrams/class/index.ts');
register(classDiagram);

const member = (m) => fields(m, ['id', 'memberType', 'visibility', 'classifier', 'parameters', 'returnType']);

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    [
      'classes',
      list([...db.classes.values()], (c) =>
        rec([
          ...['id', 'type', 'label', 'cssClasses'].map((k) => [k, val(c[k])]),
          ['methods', list(c.methods, member)],
          ['members', list(c.members, member)],
          ...['annotations', 'styles', 'parent', 'link', 'linkTarget', 'haveCallback', 'tooltip'].map((k) => [k, val(c[k])]),
        ])
      ),
    ],
    [
      'relations',
      list(db.relations, (r) =>
        rec([
          ...['id1', 'id2', 'relationTitle1', 'relationTitle2', 'title'].map((k) => [k, val(r[k])]),
          ['relation', fields(r.relation, ['type1', 'type2', 'lineType'])],
        ])
      ),
    ],
    ['notes', list([...db.notes.values()], (n) => fields(n, ['id', 'class', 'text', 'index', 'parent']))],
    [
      'namespaces',
      list([...db.namespaces.values()], (n) =>
        rec([
          ['id', val(n.id)],
          ['label', val(n.label)],
          ['classes', val([...n.classes.keys()])],
          ['notes', val([...n.notes.keys()])],
          ['children', val([...n.children.keys()])],
          ['parent', val(n.parent)],
          ['explicit', val(n.explicit)],
        ])
      ),
    ],
    ['interfaces', list(db.interfaces, (i) => fields(i, ['id', 'label', 'classId']))],
    ['styleClasses', list([...db.styleClasses.values()], (c) => fields(c, ['id', 'styles', 'textStyles']))],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, the menus of a participant, its config, boxes and their colors, and the
// errors of the model.
const EXTRA = [
  'classDiagram\n😀A --> B\n  C : +x\n',
  'classDiagram\nclass 😀\n',
  'classDiagram\nclass é漢\né漢 : +int x\né漢 <|-- Ω\n',
  'classDiagram\nclass\u3000A\nA\u00a0--> B\n',
  'classDiagram\nA --> B : x\u2028y\n',
  'classDiagram\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'classDiagram\naccDescr: d\nA --> B\n',
  'classDiagram\ndirection LR\nA --> B\n',
  'classDiagram\nA --> B direction RL\n',
  'classDiagram\ndirection\n  TB\nA --> B\n',
  'classDiagram\nclass A~T~\nclass B~List~int~~\nA~T~ <|-- B\nclass C~K,V~{\n+get(K k) V\n}\n',
  'classDiagram\nclass A {\n  +int x$\n  -run()* bool\n  #walk(int a, b)$\n  ~fly() List~int~\n  <<interface>>\n  run)\n  \n}\n',
  'classDiagram\nclass A {\n+m()\u3000int\n+n() $\n+o()int*\n}\n',
  'classDiagram\nclass A:::hot {\n+x\n}\nclass B:::cold\ncssClass "A,B" big\nclassDef hot fill:#f00,color:red\nclassDef cold,big stroke:#00f\nstyle A fill:#ff0,stroke-width:4px\n',
  'classDiagram\nclassDef def fill:red\nclass A\n',
  'classDiagram\nclass A\nclass B\nlink A "https://example.com" "tip" _self\nclick B href "javascript:alert(1)" "x"\ncallback A "fn" "tip2"\nclick A call fn(1, 2)\nclick B call fn()\n',
  'classDiagram\nclass 1A\nlink 1A "https://e.com"\ncssClass "1A" x\n',
  'classDiagram\nnote "a note"\nclass A\nnote for A "about A"\nnote for B "no B"\n',
  'classDiagram\nnamespace N1 {\nclass A\nclass B\n}\nnamespace N1.N2 {\nclass C\n}\nnamespace X.Y.Z {\nclass D\nnote "n"\n}\nnamespace N3["Label"] {\nclass E\n}\n',
  'classDiagram\nnamespace A {\nnamespace B {\nclass C\n}\n}\n',
  'classDiagram\nnamespace A {\n}\n',
  'classDiagram\nnamespace A {\nfoo\n}\n',
  'classDiagram\nA "1" *-- "many" B : has\nC o-- D\nE <|.. F\nG ..> H\nI -- J\nK .. L\nM ()-- N\nO --() P\nQ ()--() R\n',
  'classDiagram\nA --> A : self\nA <|--|> B\n',
  'classDiagram\n<<interface>> A\nA : <<service>>\nA : +x\nA : \n',
  'classDiagram\n`odd name` --> `other`\nclass `B c`\n',
  'classDiagram\nclass A["Label text"]\nclass B["x"] {\n+y\n}\n',
  'classDiagram\nA --> \n',
  'classDiagram\nA --\n',
  'classDiagram\nclass A {\n',
  'classDiagram\nclass {\n}\n',
  'classDiagram\nstyle\n',
  'classDiagram\nclassDef\n',
  'classDiagram\nA ... B\n',
  'classDiagram\n%%{init: {}}%%\nA --> B %% comment\n%% whole line\n',
  'classDiagram-v2\nA --> B\n',
  'A --> B\n',
  '   classDiagram  \n\n\nA --> B',
  'classDiagram;A --> B',
  'classDiagram\nA --> B : &amp; #9829; #quot;\n',
  'classDiagram\nclass A {\n  +x\n}}\n',
  'classDiagram\nclass A { +x }\n',
  'classDiagram\nA : run(a, b) : int\nA : \u00e9(\u00e9)\u00e9$\n',
];

await h.write({
  type: 'class',
  tests: [
    ...h.files('tests/compat/class', /\.spec\.[jt]s$/),
    // Not the stress test, nor the test against the grammar of the original, which needs that grammar's tools.
    ...h.files('tests/class', /^(?!stress\.|oracle\.).*\.test\.ts$/),
    ...h.files('tests/render', /^class.*\.test\.ts$/),
  ],
  perTest: 200,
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
