// Makes model.json, the expected models of the ER model test (model_er_test.odin of the
// library's top package): for each input, the ER model that the upstream TypeScript parses
// from it (its preprocessing, `parseEr` and `ErDb`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/er/testdata/make_model.mjs <upstream repository>
//
// The inputs are the ER cases of oracle/expected/er.json, the inputs that the upstream's ER
// tests (tests/compat/er, tests/render/er.test.ts, tests/render/er-security.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'er', ['tests/compat/er', 'tests/render']);
h.record('src/diagrams/er/parser.ts', 'export function parseEr(src: string, db: ErDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { er } = await h.load('src/diagrams/er/index.ts');
register(er);

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    [
      'entities',
      list([...db.entities.entries()], ([name, e]) =>
        rec([
          ['name', q(name)],
          ...['id', 'label', 'alias'].map((k) => [k, val(e[k])]),
          ['attributes', list(e.attributes, (a) => fields(a, ['type', 'name', 'keys', 'comment']))],
          ['cssClasses', val(e.cssClasses)],
          ['cssStyles', val(e.cssStyles)],
        ])
      ),
    ],
    ['relationships', list(db.relationships, (r) => rec([...['entityA', 'roleA', 'entityB'].map((k) => [k, val(r[k])]), ['relSpec', fields(r.relSpec, ['cardA', 'relType', 'cardB'])]]))],
    ['classes', list([...db.classes.values()], (c) => fields(c, ['id', 'styles', 'textStyles']))],
    ['subgraphs', list(db.subgraphs, (s) => fields(s, ['id', 'nodes', 'title', 'classes', 'cssStyles', 'dir', 'labelType']))],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, the menus of a participant, its config, boxes and their colors, and the
// errors of the model.
const EXTRA = [
  // Text above ASCII in names, roles, attributes and errors (columns count UTF-16 units).
  'erDiagram\n😀 ||--o{ B : x\n',
  'erDiagram\nA ||--o{ 😀😀 : "rôle"\n  é { string nàme PK "cömment" }\n',
  'erDiagram\n😀😀 ||--o{ B :\n',
  'erDiagram\nA { 😀 b }\n',
  'erDiagram\nA { \u0080 b }\n',
  'erDiagram\nA { µ b }\n',
  'erDiagram\nA { string\u00a0b }\n',
  'erDiagram\nA\u00a0||--|{ B : x\n',
  'erDiagram\n1\u00a0 A\n',
  'erDiagram\nA\u2028B\n',
  'erDiagram\ndirection LR\u2028A\n',
  'erDiagram\n  x direction  \u2028 LR\nA\n',
  'erDiagram\nfoo direction\n  TB bar\nA\n',
  'erDiagram\nDIRECTION rl\nA\n',
  'erDiagram\ndirection TB direction LR\nA\n',
  // Blanks other than the space, and line ends.
  'erDiagram\r\nA ||--o{ B : x\r\n',
  'erDiagram\n\tA\t||--o{\tB\t:\tx\n',
  'erDiagram\nA ||--o{ B : x\u3000y\n',
  'erDiagram\nend\u00a0\n',
  // Attributes, keys, comments, generics and quoted types.
  'erDiagram\nA {\n  string? b\n  int c PK, FK, UK "the c"\n  List~int~ d\n  `quoted type` e\n  type~T, U~ f "a ~x~"\n}\n',
  'erDiagram\nA {\n  x? \n}\n',
  'erDiagram\nA {\n  int b PK,\n}\n',
  'erDiagram\nA {\n  int\n}\n',
  'erDiagram\nA { a~b c~ d e }\n',
  'erDiagram\nA { a~ b~ c }\n',
  'erDiagram\nA { pk pk fk uk }\n',
  'erDiagram\nA { int b "unclosed }\n',
  // Aliases, classes and styles.
  'erDiagram\np[Person] { string name }\np[Other]\nq["a b"]:::hot\nclassDef hot fill:#f96,color:red,stroke-width:2px\nclass p,q hot\nstyle p fill:#9f6,stroke:#333\n',
  'erDiagram\nA:::x,y ||--o{ B:::z : r\nclassDef x,y fill:#fff;\n',
  'erDiagram\nstyle A fill:red\n',
  'erDiagram\nclassDef a fill:red\nclassDef a color:blue\nA:::a\n',
  'erDiagram\nstyle A !x\n',
  'erDiagram\nclassDef\n',
  // Every way to write a cardinality.
  'erDiagram\nA one or zero to zero or more B : a\nA one or more optionally to many(0) B : b\nA only one to many(1) B : c\nA 1 to 0+ B : d\nA 1+ -- u B : e\nA u.. 1 B : f\nA }o..o| B : g\nA |{--}| B : h\nA zero or many to one or many B : i\n',
  'erDiagram\nA 1 B\n',
  'erDiagram\nA ||-- B : x\n',
  'erDiagram\nA ||--o{ B\n',
  'erDiagram\nA ||--o{ B : "a%b"\n',
  'erDiagram\nA ||--o{ B : ""\n',
  'erDiagram\n"" ||--o{ B : x\n',
  'erDiagram\n12 ||--o{ 1.5 : x\n',
  'erDiagram\nA ||--o{ A : self\n',
  // Subgraphs.
  'erDiagram\nsubgraph S [The title]\ndirection LR\nA ||--o{ B : x\nsubgraph T\nC\nend\nend\nB ||--o{ S : y\n',
  'erDiagram\nsubgraph S\nA\nend\nsubgraph S\nA\nB\nend\nstyle S fill:#eee\nclass S hot\n',
  'erDiagram\nsubgraph S\naccTitle: t\naccDescr: d\nclassDef c fill:red\nclass A c\nstyle A fill:red\nA\nend\n',
  'erDiagram\nsubgraph S\nA\n',
  'erDiagram\nend\n',
  'erDiagram\nsubgraph S [a 1 "b"]\nend\n',
  'erDiagram\nS ||--o{ A : x\nsubgraph S\nA\nend\n',
  // Accessibility text.
  'erDiagram\naccTitle:   The title  \naccDescr: one\naccDescr {\n  multi\n    line\n}\nA\n',
  'erDiagram\naccDescr { unclosed',
  'erDiagram\naccTitle',
  'erDiagram\nACCTITLE : x\nA\n',
  // Errors.
  'erDiagram\nA ||--o{ B : x y\n',
  'erDiagram\n{\n',
  'erDiagram\nA ]\n',
  'erDiagram\n!\n',
  'erDiagram\nA {\n  ! b\n}\n',
  'erDiagram\n😀 !\n',
  'erdiagram\nA\n',
  'erDiagram A\n',
];

await h.write({
  type: 'er',
  tests: [...h.files('tests/compat/er', /\.spec\.[jt]s$/), 'tests/render/er.test.ts', 'tests/render/er-security.test.ts'],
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
