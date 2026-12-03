// Makes model.json, the expected models of the sequence model test (model_test.odin of the
// library's top package): for each input, the sequence model that the upstream TypeScript
// parses from it (its preprocessing, `parseSequence` and `SeqDb`, called as the upstream's
// `parse` calls them, with the config of the options that the test gave), or the error that it
// throws, as one line of canonical text. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/sequence/testdata/make_model.mjs <upstream repository>
//
// With Node 24: a later Node may not have the option.
//
// The inputs are the sequence cases of oracle/expected/sequence.json, the inputs that the
// upstream's sequence tests (tests/compat/sequence, tests/render/sequence.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'sequence', ['tests/compat/sequence', 'tests/render']);
h.record('src/diagrams/sequence/parser.ts', 'export function parseSequence(src: string, db: SeqBuilder): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { sequence } = await h.load('src/diagrams/sequence/index.ts');
register(sequence);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    [
      'actors',
      list([...db.actors.entries()], ([id, a]) =>
        rec([
          ['id', q(id)],
          // A box by its place in the list of boxes.
          ['box', val(a.box === undefined ? undefined : db.boxes.indexOf(a.box))],
          ...['name', 'description', 'wrap', 'prevActor', 'nextActor', 'details', 'type'].map((k) => [k, val(a[k])]),
          ['links', entries(a.links)],
          ['properties', entries(a.properties)],
        ])
      ),
    ],
    ['createdActors', entries(db.createdActors)],
    ['destroyedActors', entries(db.destroyedActors)],
    ['boxes', list(db.boxes, (b) => fields(b, ['name', 'wrap', 'fill', 'actorKeys']))],
    ['messages', list(db.messages, (m) => fields(m, ['id', 'from', 'to', 'message', 'wrap', 'type', 'activate', 'placement', 'centralConnection']))],
    ['notes', list(db.notes, (n) => fields(n, ['actor', 'placement', 'message', 'wrap']))],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, the menus of a participant, its config, boxes and their colors, and the
// errors of the model.
const EXTRA = [
  'sequenceDiagram\n😀A->>B: x\n  C->>D\n',
  'sequenceDiagram\n  😀😀->>B: hi\nNote over 😀😀: n\n',
  'sequenceDiagram\nA->>B: x\u2028y\n',
  'sequenceDiagram\nparticipant\u3000A\nA\u00a0->>B: x\n',
  'sequenceDiagram\ntitle\u3000Hello there\ntitle: legacy\n',
  'sequenceDiagram\ntitle\n',
  'sequenceDiagram\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'sequenceDiagram\naccDescr: d\nA->>B: x\n',
  'sequenceDiagram\nlinks A: {"a": "https://x", "b": 1, "2": [1, {"c": null}]}\nparticipant A\nlinks A: {"a": "https://x", "b": 1, "2": [1, {"c": null}]}\n',
  'sequenceDiagram\nparticipant A\nlinks A: "str😀"\nproperties A: [1,2]\nproperties A: {"class": "x y", "__proto__": 1}\nlinks A: not json\nlink A: Dash @ https://d\nlink A: no at sign😀\nlink A: @first\nlink A: x😀@y\ndetails A: el\n',
  'sequenceDiagram\nparticipant A@{ "type": "database", "alias": "Store" }\nparticipant B@{ type: queue }\nparticipant C@{ "alias": "" }\nparticipant D@{ "type": null }\nparticipant E@{ "type": [1, 2] }\nparticipant F@{ "alias": 5 } as G\n',
  'sequenceDiagram\nparticipant A@{ x: [ }\n',
  'sequenceDiagram\nparticipant A@{ "type": {"toString": 1} }\n',
  'sequenceDiagram\nparticipant A@{\n  type: entity\n  alias: Thing\n}\n',
  'sequenceDiagram\nbox Aqua Group A\nparticipant A\nend\nbox rgb(1, 2, 3) wrap: Group B\nparticipant B\nend\nbox hsl(120deg 50% 50% / 0.5)\nparticipant C\nend\nbox notacolor title\nparticipant D\nend\nbox\nparticipant E\nend\nbox rgba (1,2,3,0.5) spaced\nparticipant F\nend\n',
  'sequenceDiagram\nbox Aqua A\nparticipant A\nend\nbox Red B\nparticipant A\nend\n',
  'sequenceDiagram\nbox BLAC\u212a k\nparticipant A\nend\nbox rgb(1,2,3)\u2028x\nparticipant B\nend\n',
  'sequenceDiagram\ncreate participant B\nA->>C: wrong\n',
  'sequenceDiagram\nparticipant B\ncreate participant B\nA->>B: x\n',
  'sequenceDiagram\nparticipant B\ndestroy B\nA->>C: x\n',
  'sequenceDiagram\ndeactivate A\n',
  'sequenceDiagram\nA->>+B: x\nB-->>-A: y\nB-->>-A: z\n',
  'sequenceDiagram\nA()->>()B: x\nA()->>B: y\nA->>()B: z\nA()-x+B: w\n',
  'sequenceDiagram\nautonumber 10 5\nA->>B: x\nautonumber off\nB->>A: y\nautonumber .5 0\nautonumber 0\n',
  'sequenceDiagram\nloop wrap: l\nalt a\nA->>B: x\nelse nowrap: b\nB->>A: y\nelse\nend\npar p\nand q\nand\nend\npar_over o\nend\ncritical c\noption x\noption y\nend\nbreak b\nend\nrect rgb(0,0,0)\nend\nopt o\nend\nend\n',
  'sequenceDiagram\nNote left of A: l\nNote right of A: r\nNote over A: o\nNote over A,B: wrap: ab\nnote over A , B : spaced\n',
  'sequenceDiagram\nparticipant A as :wrap: Alias\nactor B as nowrap:  Bee \nparticipant C as C\nparticipant C\n',
  'sequenceDiagram\n%%{wrap}%%\nA->>B: x\n',
  '---\nconfig:\n  wrap: false\n  sequence:\n    wrap: true\n---\nsequenceDiagram\nA->>B: x\n',
  '---\nconfig:\n  sequence:\n    wrap: true\n---\nsequenceDiagram\nA->>B: x\nbox Aqua x\nparticipant C\nend\n',
  'sequenceDiagram\nA->>B: x;B->>A: y;\n',
  'sequenceDiagram\nA ->> B : spaced out\n',
  'sequenceDiagram\nparticipant A # comment\nparticipant B #c1 #c2\nparticipant C, D\n',
  'sequenceDiagram\nparticipant <x\n',
  'sequenceDiagram\nparticipant @x\n',
  'sequenceDiagram\nlink\n',
  'sequenceDiagram\nlinks A\n',
  'sequenceDiagram\nA-->>B\n',
  'sequenceDiagram\nend\n',
  'sequenceDiagram\nelse x\n',
  'sequenceDiagram\nloop x\noption y\nend\n',
  'sequenceDiagram\nbox x\nA->>B: y\nend\n',
  'sequenceDiagram\ncreate A\n',
  'sequenceDiagram\nNote A: x\n',
  'sequenceDiagram\nautonumber 1 2 3\n',
  'sequenceDiagram\nA-|\\B: a\nA-|/B: b\nA-\\\\B: c\nA-//B: d\nA--|\\B: e\nA/|-B: f\nA\\|-B: g\nA//-B: h\nA\\\\--B: i\nA<<->>B: j\nA<<-->>B: k\n',
  'sequenceDiagram\n\u00e9\u00e8->>\u4e2d\u6587: x\n',
  'sequenceDiagram\nA->>B: &amp; #9829; #quot;\n',
  'sequenceDiagram\n %% comment\nA->>B: x %% not\n',
  '   sequenceDiagram  \n\n\nA->>B: x',
  'sequenceDiagram;A->>B: x',
];

await h.write({
  type: 'sequence',
  tests: [...h.files('tests/compat/sequence', /\.spec\.[jt]s$/), 'tests/render/sequence.test.ts'],
  // An error that is not the upstream's stops the script: it would be one of this script.
  strict: true,
  // Only an error of the parser is a case: an error of `dumpModel` stops the script before it
  // writes the file.
  dump: (source, config) => {
    let db;
    try {
      db = parse(source, config === undefined ? {} : { config });
    } catch (error) {
      return errorRecord(error);
    }
    return dumpModel(db);
  },
  extra: EXTRA,
});
