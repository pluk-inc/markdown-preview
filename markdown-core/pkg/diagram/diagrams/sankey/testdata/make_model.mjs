// Makes model.json, the expected models of the sankey model test (model_sankey_test.odin of the
// library's top package): for each input, the model that the upstream TypeScript parses from it
// (its preprocessing, `prepareTextForParsing`, `parseSankey` and `SankeyDb`, called as the
// upstream's `parse` calls them), or the error that it throws, as one line of canonical text. The
// test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/sankey/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/sankey.json, the inputs that the upstream's sankey
// tests (tests/compat/sankey) give to the parser and that the cases do not have, and the inputs of
// `EXTRA` below.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'sankey', ['tests/compat/sankey', 'tests/render']);
h.record('src/diagrams/sankey/parser.ts', 'export function parseSankey(src: string, db: SankeyDb, source = src): void {', 'source');
const { register, parse } = await h.load('src/core.ts');
const { sankey } = await h.load('src/diagrams/sankey/index.ts');
register(sankey);

function dumpModel(db) {
  return rec([
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['nodes', list(db.nodes, (n) => fields(n, ['id', 'index']))],
    ['links', list(db.links, (l) => rec([['source', val(l.source.index)], ['target', val(l.target.index)], ['value', val(l.value)]]))],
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

// Inputs for the parts of the port that the cases above reach little or not at all: blanks of
// every kind at the edges of rows and fields, quotes, line breaks, entities that make characters
// the lexer refuses, numbers that are not finite, and text above ASCII (columns of errors are
// counted in UTF-16 units).
const EXTRA = [
  'sankey\na,b,1\n',
  'sankey-beta\na,b,1\nb,c,2.5e3\n',
  'SANKEY\na,b,1\n',
  'sankey\n  a , b , 1 \n\n\n\r\nc,d,2\r\n',
  'sankey\n　a , b,1\n',
  'sankey\n,b,1\n ,c,2\n',
  'sankey\n"a ""q"" b","c,d",3\n"multi\nline",x,1\n',
  'sankey\n"open,b,1\n',
  'sankey\na,b,x\n',
  'sankey\na,b,Infinity\n',
  'sankey\na,b,1e400\n',
  'sankey\na,b,12abc\n',
  'sankey\na,b\n',
  'sankey\na,b,1,2\n',
  'sankey\na&#1;,b,1\n',
  'sankey\na&#xD800;,b,1\n',
  'sankey\n😀,é,1\nb,😀\u0001,2\n',
  'sankey\n😀é,b\u007f,1\n',
  'sankey\na,a,1\n',
  'sankey\na,b,1\nb,a,1\n',
  'sankey\n\ta\t,b,1\t\n',
  '---\ntitle: T\n---\nsankey\na,b,1\n',
  'sankey\n%% comment\na,b,1\n',
  'sankey',
  'sankey\n',
  'sankey a,b,1\n',
];

await h.write({
  type: 'sankey',
  tests: h.files('tests/compat/sankey', /\.spec\.[jt]s$/),
  dump,
  extra: EXTRA,
});
