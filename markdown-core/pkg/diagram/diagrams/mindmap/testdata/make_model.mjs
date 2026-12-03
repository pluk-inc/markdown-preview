// Makes model.json, the expected models of the mindmap model test (model_test.odin of the
// library's top package): for each input, the mindmap model that the upstream TypeScript
// parses from it (its preprocessing, `parseMindmap` and `MindmapDb`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/mindmap/testdata/make_model.mjs <upstream repository>
//
// The inputs are the mindmap cases of oracle/expected/mindmap.json, the inputs that the
// upstream's mindmap tests (tests/compat/mindmap, tests/render/mindmap.test.ts) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, val, rec, list, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'mindmap', ['tests/compat/mindmap', 'tests/render']);
h.record('src/diagrams/mindmap/parser.ts', 'export function parseMindmap(src: string, db: OutlineDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { mindmap } = await h.load('src/diagrams/mindmap/index.ts');
register(mindmap);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    [
      'nodes',
      list(db.nodes, (n) =>
        rec([
          ...['id', 'nodeId', 'level', 'descr', 'type'].map((k) => [k, val(n[k])]),
          // A child by its index in the list of nodes.
          ['children', list(n.children, (c) => val(c.id))],
          ...['isRoot', 'section', 'class', 'icon'].map((k) => [k, val(n[k])]),
        ])
      ),
    ],
  ]);
}


// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (levels and columns of errors are counted in UTF-16 units), blanks other than
// the space, line terminators, every shape and pairs of delimiters that do not match, icons
// and classes (also before any node), more than eleven branches, and the errors.
const EXTRA = [
  'mindmap\nroot\n  😀a\n  😀😀b\n    c\n',
  'mindmap\n\troot\n\t\tA\n\t  B\n  \tC\n',
  'mindmap\n  root\n    A\n  B\n',
  'mindmap\nroot\nother\n',
  'mindmap\n    root\n  shallower\n',
  'mindmap\nr((circle))\n  a[rect]\n  b(rounded)\n  c((circle))\n  d)cloud(\n  e))bang((\n  f{{hex}}\n  g(mixed]\n  h[mixed)\n  i((mixed))\n  j(-x-)\n',
  'mindmap\n::icon(fa fa-book)\nroot\n:::urgent large\n  A\n  ::icon(mdi:home)\n  :::\n',
  'mindmap\nroot\n' + Array.from({ length: 14 }, (_, i) => `  b${i}\n    c${i}\n`).join(''),
  'mindmap\nroot["`**bold** _em_ text`"]\n  a["quoted \\" text"]\n  b[a &amp; b #9829;]\n',
  'mindmap\r\nroot\r\n  a\r\n  b\r\n',
  'mindmap\nroot   a\n',
  'mindmap\nroot\n  a b\n  　c\n',
  '---\ntitle: A mind map\n---\nmindmap\nroot\n  a\n',
  'mindmap\n%% a comment\nroot\n  %% another\n  a\n',
  'mindmap\nroot\n  a\n\n\n  b\n   \n',
  'mindmap\n',
  'mindmap',
  'mindmap\n  ',
  'mindmap\nroot[\n',
  'mindmap\nroot[x\n',
  'mindmap\nroot]x[\n',
  'mindmap\nroot(x)y\n',
  'mindmap\nid[label] trailing\n',
  'mindmap\n中文[根]\n  é(子)\n',
  'mindmap root\n  a\n',
  '  mindmap\n    root\n',
];

await h.write({
  type: 'mindmap',
  tests: [
    ...h.files('tests/compat/mindmap', /\.spec\.[jt]s$/),
    'tests/render/mindmap.test.ts',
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
