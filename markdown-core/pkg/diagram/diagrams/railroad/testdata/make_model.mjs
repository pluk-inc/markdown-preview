// Makes model.json, the expected models of the railroad model test (model_railroad_test.odin of
// the library's top package): for each input, the railroad model that the upstream TypeScript
// parses from it (its preprocessing, the parser of the notation and `RailroadDb`, called as the
// upstream's `parse` calls them), or the error that it throws, as one line of canonical text.
// The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/railroad/testdata/make_model.mjs <upstream repository>
//
// The inputs are the railroad cases of oracle/expected/railroad.json, the inputs that the
// upstream's railroad tests (tests/compat/railroad, tests/railroad, tests/render/railroad*.test.ts)
// give to the parser and that the cases do not have, and the inputs of `EXTRA` below. Not the
// inputs of tests/railroad/stress.test.ts: the model test is no stress test of the port.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'railroad', ['tests/compat/railroad', 'tests/railroad', 'tests/render']);
// The reference parser of the Langium helpers is not installed: the checks that use it pass
// whatever it gives.
for (const file of ['langium.ts', 'langium-extra.ts', 'token-patch.ts', 'eventmodeling-oracle.ts', 'railroad-oracle.ts']) {
  h.edit(`tests/support/${file}`, /^import \* as reference from '@mermaid-js\/parser';$/m, 'const reference = globalThis.__vitest.vi;');
}
h.record('src/diagrams/railroad/db.ts', 'export function populate(db: RailroadDb, source: string, notation: Notation): void {', 'source', { config: false });
const { register, parse } = await h.load('src/core.ts');
const { railroad } = await h.load('src/diagrams/railroad/index.ts');
register(railroad);

// A node of the rule model: its type and the fields of that type, its parts in place.
function node(n) {
  switch (n.type) {
    case 'terminal':
      return rec([['type', q(n.type)], ['value', val(n.value)]]);
    case 'nonterminal':
      return rec([['type', q(n.type)], ['name', val(n.name)]]);
    case 'special':
      return rec([['type', q(n.type)], ['text', val(n.text)]]);
    case 'sequence':
      return rec([['type', q(n.type)], ['elements', list(n.elements, node)]]);
    case 'choice':
      return rec([['type', q(n.type)], ['alternatives', list(n.alternatives, node)]]);
    case 'optional':
      return rec([['type', q(n.type)], ['element', node(n.element)]]);
    case 'repetition':
      return rec([['type', q(n.type)], ['element', node(n.element)], ['min', val(n.min)], ['max', val(n.max)]]);
  }
  throw new Error('unknown node ' + n.type);
}

function dumpModel(db) {
  return rec([
    ['notation', val(db.notation)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['rules', list(db.rules, (r) => rec([['name', q(r.name)], ['definition', node(r.definition)], ['current', val(db.getRule(r.name) === r)]]))],
  ]);
}

// Only an error of the parser is a case: an error of `dumpModel` stops the script before
// it writes the file.
function dump(source, config) {
  let db;
  try {
    db = parse(source, config === undefined ? {} : { config });
  } catch (error) {
    return errorRecord(error);
  }
  return dumpModel(db);
}

// Inputs for the parts of the port that the cases above reach little or not at all: each
// notation's tokens and errors, titles in quotes, escapes, repeats, exceptions, predicates,
// comments, and text above ASCII (columns of errors are counted in UTF-16 units).
const EXTRA = [
  'railroad-beta\nr = sequence(terminal("a"), choice(nonterminal("b"), special("c")), optional(terminal("d")), oneOrMore(terminal("e")), zeroOrMore(terminal("f")));\n',
  'railroad-beta\ntitle "Quoted \\"title\\""\naccTitle: t\naccDescr { one\n   two }\nr = terminal(\'x\\ny\\tz\\q\');\n',
  'railroad-beta\ntitle \'single\'\nr = terminal("a");\nr = terminal("b");\n',
  'railroad-beta\ntitle "\nr = terminal("a");\n',
  'railroad-beta\ntitle\nr = terminal("a");\n',
  'railroad-beta\ntitle-x = terminal("a");\n',
  'railroad-beta\n/* block */ r = /* in */ terminal("a") ; %% comment\n',
  'railroad-beta\nr = sequence(terminal("a"),);\n',
  'railroad-beta\nr = sequence();\n',
  'railroad-beta\nr = optional(terminal("a"), terminal("b"));\n',
  'railroad-beta\nr = terminal(a);\n',
  'railroad-beta\nr terminal("a");\n',
  'railroad-beta\nr = terminal("a")\n',
  'railroad-beta\n😀 = terminal("a");\n',
  'railroad-beta\nr = terminal("é😀");\ns = 😀\n',
  'railroad-beta\naccDescr {\nr = terminal("a");\n',
  'railroad-beta\naccDescr: inline %% c\naccDescr {x}\nr = terminal("a");\n',
  'railroad-beta\nsequenceX = terminal("a");\nterminals = nonterminal("sequenceX");\n',
  'railroad-ebnf-beta\nr = "a" , b | [ c ] | { d } | ( e ) ;\n',
  'railroad-ebnf-beta\nr ::= a? b* c+ d - e - "f" ;\n',
  'railroad-ebnf-beta\nr = a - ( b | c ) - [ d ] ;\n',
  'railroad-ebnf-beta\nr = ? special text ? , ?   ? ;\n',
  'railroad-ebnf-beta\nr = ? a ; b ? ;\n',
  'railroad-ebnf-beta\n(* iso *) r = a (* in *) ; /* c */\n',
  'railroad-ebnf-beta\n(* open\nr = a ;\n',
  'railroad-ebnf-beta\nr = ( a ;\n',
  'railroad-ebnf-beta\nr = [ a ) ;\n',
  'railroad-ebnf-beta\nr = { a ;\n',
  'railroad-ebnf-beta\nr = ;\n',
  'railroad-ebnf-beta\nr = a\n',
  'railroad-ebnf-beta\nr = "a\\"b" | \'c\' ;\n',
  'railroad-ebnf-beta\n---\nr = a ;\n',
  'railroad-ebnf-beta\nr = a -- b ;\n',
  'railroad-abnf-beta\nr = "a" / b / %x41-5A / %d65.66.67 / %b0101 ;\n',
  'railroad-abnf-beta\nr = *a 2*b *3c 1*1d 4e 0*1f 3*3g 2*h ;\n',
  'railroad-abnf-beta\nr = ( a / b ) [ c d ] 2( e ) *[ f ] ;\n',
  'railroad-abnf-beta\nr = a ; comment\n ;\n',
  'railroad-abnf-beta\nr = a ;\n',
  'railroad-abnf-beta\nr = ( a ;\n',
  'railroad-abnf-beta\nr = [ a ) ;\n',
  'railroad-abnf-beta\nr = 99999999999999999999999*a ;\n',
  'railroad-abnf-beta\nr = 0a ;\n',
  'railroad-abnf-beta\nr = %x ;\n',
  'railroad-abnf-beta\nr = "unterminated ;\n',
  'railroad-abnf-beta\ntitle "q"\nr-x = a-b ;\n',
  'railroad-peg-beta\nr <- "a" / b / . / ( c d )* / &e / !f g? h+ ;\n',
  'railroad-peg-beta\nr <- !( a / b ) &"x" &. ;\n',
  'railroad-peg-beta\nr <- ( a ;\n',
  'railroad-peg-beta\nr <- a ) ;\n',
  'railroad-peg-beta\n# comment\nr <- a ; # trailing\n',
  'railroad-peg-beta\nr <- ;\n',
  'railroad-peg-beta\nr = a ;\n',
  'RAILROAD-BETA\nr = terminal("a");\n',
  'Railroad-Peg-Beta\nr <- a ;\n',
  '  railroad-beta\n\tr\t=\tterminal("a")\t;',
  'railroad-beta\r\nr = terminal("a");\r\n',
  'railroad-beta\nr = terminal("#35; &amp; #quot;");\n',
];

await h.write({
  type: 'railroad',
  tests: [
    ...h.files('tests/compat/railroad', /\.(spec|test)\.[jt]s$/),
    ...h.files('tests/railroad', /\.test\.[jt]s$/).filter((f) => !f.endsWith('/stress.test.ts')),
    ...h.files('tests/render', /^railroad.*\.test\.ts$/),
  ],
  perTest: 200,
  dump,
  extra: EXTRA,
});
