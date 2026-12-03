// Makes model.json, the expected models of the kanban model test (model_test.odin of the
// library's top package): for each input, the kanban model that the upstream TypeScript
// parses from it (its preprocessing, `parseKanban` and `KanbanDb`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/kanban/testdata/make_model.mjs <upstream repository>
//
// The inputs are the kanban cases of oracle/expected/kanban.json, the inputs that the
// upstream's kanban tests (tests/compat/kanban, tests/render/kanban.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, val, rec, list, fields, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'kanban', ['tests/compat/kanban', 'tests/render']);
h.record('src/diagrams/kanban/parser.ts', 'export function parseKanban(src: string, db: OutlineDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { kanban } = await h.load('src/diagrams/kanban/index.ts');
register(kanban);

const NODE_FIELDS = ['id', 'level', 'label', 'icon', 'assigned', 'ticket', 'priority', 'cssClasses'];
function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['sections', list(db.sections, (s) => rec([...NODE_FIELDS.map((k) => [k, val(s[k])]), ['items', list(s.items, (n) => fields(n, NODE_FIELDS))]]))],
  ]);
}


// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (levels and columns of errors are counted in UTF-16 units), blanks other than
// the space, line terminators, the metadata of a card (each field, values that are not text,
// YAML that does not parse, shapes), decorations (also before any node), cards indented less
// than the first column, and the errors.
const EXTRA = [
  'kanban\n😀col\n  😀card\n',
  'kanban\n  Todo\n    a\n  Done\n    b\n',
  'kanban\n\tTodo\n\t\ta\n\t  b\n',
  'kanban\nTodo\n  a@{ ticket: 1, assigned: "knsv", priority: "Very High", label: "Lab", icon: "fa:fa-car" }\n  b@{ priority: Low }\n  c@{ priority: " very low " }\n  d@{ priority: high, ticket: MC-1 }\n',
  'kanban\nTodo\n  a@{ ticket: [1, 2], assigned: true, label: 0, priority: null }\n  b@{ label: {x: 1} }\n',
  'kanban\nTodo\n  a@{ label: {toString: 1} }\n',
  'kanban\nTodo\n  a@{ shape: Rect }\n',
  'kanban\nTodo\n  a@{ shape: rect_x }\n',
  'kanban\nTodo\n  a@{ shape: rect, label: "ok" }\n',
  'kanban\nTodo\n  a@{ x: [ }\n',
  'kanban\nTodo\n  a@{ }\n',
  'kanban\nTodo\n  a@{ [1, 2] }\n',
  'kanban\nTodo\n  a@{\n    ticket: 5\n    assigned: me\n  }\n',
  'kanban\nTodo@{ label: "Column label" }\n  a\n',
  'kanban\n::icon(fa fa-book)\n:::cls\nTodo\n:::urgent big\n  a\n  ::icon(mdi:home)\n',
  'kanban\n  Todo\n    a\n b\n    c\n',
  'kanban\n  Todo\n b\n',
  'kanban\nTodo[To do]\n  id1[Card one]\n  id2(Card two)\n  id3((three))\n',
  'kanban\r\nTodo\r\n  a\r\n',
  'kanban\nTodo   a\n',
  'kanban\nTodo\n  a b\n  　c\n',
  '---\ntitle: A board\n---\nkanban\nTodo\n  a\n',
  'kanban\n%% a comment\nTodo\n  %% another\n  a\n',
  'kanban\n',
  'kanban',
  'kanban\nTodo[\n',
  'kanban\nTodo@x\n',
  'kanban\nTodo\n  a@{ ticket: 1 } trailing\n',
  'kanban\n中文[列]\n  é(卡)\n',
  '  kanban\n    Todo\n',
  'kanban\nTodo\n  a@{\n    label:\n      toString: 1\n  }\n',
  'kanban\nTodo\n  a@{\n    shape:\n      - A\n      - b\n    ticket:\n      - x: 1\n  }\n',
  'kanban\nTodo\n  a@{\n    priority: [high]\n    assigned: [null, 1, true]\n  }\n',
];

await h.write({
  type: 'kanban',
  tests: [
    ...h.files('tests/compat/kanban', /\.spec\.[jt]s$/),
    'tests/render/kanban.test.ts',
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
});
