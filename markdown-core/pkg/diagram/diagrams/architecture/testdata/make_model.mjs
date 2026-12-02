// Makes model.json, the expected models of the architecture model test
// (model_architecture_test.odin of the library's top package): for each input, the
// architecture model that the upstream TypeScript parses from it (its preprocessing,
// `parseArchitecture`, `populate` and `ArchitectureDb`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/architecture/testdata/make_model.mjs <upstream repository>
//
// The inputs are the architecture cases of oracle/expected/architecture.json, the inputs that the
// upstream's architecture tests (tests/compat/architecture, tests/render/architecture*.test.ts)
// give to the parser and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'architecture', ['tests/compat/architecture', 'tests/render']);
// The adapter of the specs imports the helpers of tests/support/langium.ts, which import the
// reference parser for tests that the model does not run: the copy goes without it.
h.edit('tests/support/langium.ts', /^import \* as reference from '@mermaid-js\/parser';$/m, 'const reference: any = {};');
h.record('src/diagrams/architecture/parser.ts', 'export function parseArchitecture(src: string): ArchitectureAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { architecture } = await h.load('src/diagrams/architecture/index.ts');
register(architecture);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['nodes', list([...db.nodes.entries()], ([id, n]) => rec([['key', q(id)], ...['id', 'type', 'icon', 'iconText', 'title', 'in'].map((k) => [k, val(n[k])])]))],
    ['groups', list([...db.groups.entries()], ([id, g]) => rec([['key', q(id)], ...['id', 'icon', 'title', 'in'].map((k) => [k, val(g[k])])]))],
    ['edges', list(db.edges, (e) => fields(e, ['lhsId', 'lhsDir', 'lhsInto', 'lhsGroup', 'rhsId', 'rhsDir', 'rhsInto', 'rhsGroup', 'title']))],
    ['layoutHints', list(db.layoutHints, (h) => fields(h, ['direction', 'members']))],
  ]);
}


// Inputs for the parts of the port that the cases above reach little or not at all: the token
// patterns (ids, icons, titles in quotes, directions), text above ASCII (columns of errors are
// counted in UTF-16 units), and each error of the model.
const EXTRA = [
  'architecture-beta\nservice a(server)[A]\nservice b(database)[B]\na:R --> L:b\n',
  'architecture-beta\nservice Left(server)[x]\nservice Bottom[y]\nLeft:R -- L:Bottom\n',
  'architecture-beta\nservice a-b_c(x-y:z)["quoted \\" title"]\nservice d \'icon text\'[\'single \\\' q\']\n',
  'architecture-beta\nservice a "😀 icon"[é title]\nservice b(fa:fa-car)[  padded  ]\n',
  'architecture-beta\nservice a[[nested]]\n',
  'architecture-beta\nservice a["unterminated]\n',
  'architecture-beta\nservice a[""]\nservice b[\'\']\nservice c[ " " ]\n',
  'architecture-beta\nservice a[x\u2028y]\n',
  'architecture-beta\ngroup g(cloud)[G]\ngroup h[H] in g\nservice a in h\njunction j in g\nservice b\na{group}:R --> L:b\nj:T -- B:b\n',
  'architecture-beta\ngroup g\nservice a in g\nservice b in g\na{group}:R -- L:b\n',
  'architecture-beta\ngroup g\nservice a in g\nservice b in g\na:R -- L:b{group}\n',
  'architecture-beta\nservice a\nservice a\n',
  'architecture-beta\ngroup a\nservice a\n',
  'architecture-beta\nservice a\ngroup a\n',
  'architecture-beta\ngroup g in g\n',
  'architecture-beta\nservice a in nope\n',
  'architecture-beta\nservice a\nservice b in a\n',
  'architecture-beta\nservice a\na:R -- L:b\n',
  'architecture-beta\nservice b\na:R -- L:b\n',
  'architecture-beta\ngroup g\nservice a\na:R -- L:g\n',
  'architecture-beta\ngroup g\nservice a\ng:R -- L:a\n',
  'architecture-beta\nservice a\nservice b\nalign row a\n',
  'architecture-beta\nservice a\nservice b\nalign row a b a\n',
  'architecture-beta\nservice a\ngroup g\nalign column a g\n',
  'architecture-beta\nservice a\nservice b\nservice c\nalign column a b c\nalign row c a\n',
  'architecture-beta\nservice a\nservice b\nalign diagonal a b\n',
  'architecture-beta\nservice a\nservice b\na:X -- L:b\n',
  'architecture-beta\nservice a\nservice b\na:R - L:b\n',
  'architecture-beta\nservice a\nservice b\na:R -[label]- L:b\na:T -[ "quoted" ]- B:b\n',
  'architecture-beta\nservice a\nservice b\na:R <-[x]-> L:b\n',
  'architecture-beta\nservice a\nservice b\na R -- L:b\n',
  'architecture-beta\nservice a\nservice b\na:R -- L:b extra\n',
  'architecture-beta\nservice\n',
  'architecture-beta\njunction\n',
  'architecture-beta\ngroup\n',
  'architecture-beta\n😀 service a\n',
  'architecture-beta\nservice 😀\n',
  'architecture-beta\nservice a(😀)[x]\n',
  'architecture-beta\ntitle\u3000Hello there\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'architecture-beta\naccDescr: d\ntitled x\n',
  'architecture-beta title on the first line\nservice a\n',
  'architecture-beta\n%% comment\nservice a %% trailing\n',
  'architecture-beta\n\tservice\ta\t\n\n\n',
  'architecture-beta\r\nservice a\r\nservice b\r\na:L -- R:b\r\n',
  'architecture-beta\nservice a(server)[A] in\n',
  'architecture-beta\nservice a "x" (server)[A]\n',
  'architecture-beta\nservice a\u00a0b\n',
  '---\ntitle: Front\n---\narchitecture-beta\nservice a\n',
  '---\ntitle: Front\n---\narchitecture-beta\ntitle Own\nservice a\n',
  'architecture-beta\nservice a[&amp; #9829; #quot;]\n',
  'architecture-beta;service a',
  '  architecture-beta  ',
  'architecture-betax\n',
];

await h.write({
  type: 'architecture',
  tests: [
    ...h.files('tests/compat/architecture', /\.(?:spec|test)\.[jt]s$/),
    ...h.files('tests/render', /^architecture.*\.test\.ts$/),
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
  // The random tests give thousands of inputs: 200 of each test are kept.
  perTest: 200,
});
