// Makes model.json, the expected models of the use case model test (model_usecase_test.odin
// of the library's top package): for each input, the use case model that the upstream
// TypeScript parses from it (its preprocessing and `parseUsecase`, called as the upstream's
// `parse` calls them), or the error that it throws, as one line of canonical text. The test
// writes the same text from the Odin port. The positions of the model (its spans) are UTF-16
// offsets of the text that the parser got.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/usecase/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/usecase.json, the inputs that the upstream's use
// case tests (tests/usecase, tests/compat/usecase, tests/compat/usecase-parser) give to the
// parser and that the cases do not have, and the inputs of `EXTRA` below
// (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, errorRecord } from '../../../oracle/model_harness.mjs';

const DIRS = ['tests/usecase', 'tests/compat/usecase', 'tests/compat/usecase-parser'];
const h = prepare(import.meta.url, 'usecase', DIRS);
h.record('src/diagrams/usecase/parser.ts', 'export function parseUsecase(source: string, title?: string): UsecaseModel {', 'source', { outer: false });
const { register, parse } = await h.load('src/core.ts');
const { usecase } = await h.load('src/diagrams/usecase/index.ts');
register(usecase);

const span = (s) => (s === undefined ? 'undefined' : '[' + s[0] + ',' + s[1] + ']');
const spanList = (l) => (l === undefined ? 'undefined' : list(l, span));
const metadata = (l) => (l === undefined ? 'undefined' : list(l, (m) => rec([['key', q(m.key)], ['span', span(m.span)], ['keySpan', span(m.keySpan)], ['valueSpan', span(m.valueSpan)]])));
const nodeOccurrence = (n) =>
  rec([
    ['id', q(n.id)],
    ['span', span(n.span)],
    ['idSpan', span(n.idSpan)],
    ['labelSpan', span(n.labelSpan)],
    ['defines', val(n.defines)],
    ['stereotypeSpan', span(n.stereotypeSpan)],
    ['metadata', metadata(n.metadata)],
    ['classSpans', spanList(n.classSpans)],
  ]);
const edgeOccurrence = (e) =>
  rec([
    ['id', q(e.id)],
    ['span', span(e.span)],
    ['labelSpan', span(e.labelSpan)],
    ['idSpan', span(e.idSpan)],
    ['metadata', metadata(e.metadata)],
  ]);
function statement(s) {
  return rec([
    ['kind', q(s.kind)],
    ['span', span(s.span)],
    ['nodes', s.nodes === undefined ? 'undefined' : list(s.nodes, nodeOccurrence)],
    ['edges', s.edges === undefined ? 'undefined' : list(s.edges, edgeOccurrence)],
    ['group', val(s.group)],
    ['idSpan', span(s.idSpan)],
    ['titleSpan', span(s.titleSpan)],
    ['endSpan', span(s.endSpan)],
    ['ref', val(s.ref)],
    ['refSpan', span(s.refSpan)],
    ['children', s.children === undefined ? 'undefined' : list(s.children, statement)],
    ['metadata', metadata(s.metadata)],
    ['classSpans', spanList(s.classSpans)],
  ]);
}
const values = (map, f) => list([...map.values()], f);

function dumpModel(m) {
  return rec([
    ['direction', val(m.direction)],
    ['title', val(m.title)],
    ['accTitle', val(m.accTitle)],
    ['accDescr', val(m.accDescr)],
    ['accDescription', val(m.accDescription)],
    ['headerSpan', span(m.headerSpan)],
    ['actors', values(m.actors, (a) => fields(a, ['id', 'label', 'labelType', 'type', 'icon', 'business', 'stereotype', 'parentId', 'classes', 'styles']))],
    ['useCases', values(m.useCases, (u) => fields(u, ['id', 'label', 'labelType', 'shape', 'business', 'stereotype', 'parentId', 'classes', 'styles']))],
    ['systemBoundaries', values(m.systemBoundaries, (b) => fields(b, ['id', 'label', 'labelType', 'type', 'members', 'classes', 'styles']))],
    ['relationships', list(m.relationships, (r) => fields(r, ['id', 'explicitId', 'source', 'target', 'type', 'arrowType', 'label', 'labelType', 'minlen', 'classes', 'styles', 'animate', 'animation']))],
    ['notes', values(m.notes, (n) => fields(n, ['id', 'target', 'label', 'labelType']))],
    [
      'jsonNodes',
      values(m.jsonNodes, (j) =>
        rec([
          ['id', q(j.id)],
          ['value', val(j.value)],
          ['propertyOrder', list([...j.propertyOrder.entries()], ([k, v]) => '[' + q(k) + ',' + val(v) + ']')],
          ['classes', val(j.classes)],
          ['styles', val(j.styles)],
        ])
      ),
    ],
    ['classDefs', values(m.classDefs, (c) => fields(c, ['id', 'styles']))],
    ['statements', list(m.statements, statement)],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns and spans are counted in UTF-16 units), JSON errors of each kind and
// their positions, and the conflicts of the model.
const EXTRA = [
  'usecase-beta\n😀A --> B\n',
  'usecase-beta\nactor "😀 é" --> "漢字"\nnote for A 😀 text\n',
  'usecase-beta\njson J@{"a":1,\n "b":}\n',
  'usecase-beta\njson J@{"😀":1, x}\n',
  'usecase-beta\njson J@{"a":"\\x"}\n',
  'usecase-beta\njson J@{"a":"\\u12g4"}\n',
  'usecase-beta\njson J@{"a":01}\n',
  'usecase-beta\njson J@{"a":-}\n',
  'usecase-beta\njson J@{"a":1.}\n',
  'usecase-beta\njson J@{"a":1e}\n',
  'usecase-beta\njson J@{"a":[1 2]}\n',
  'usecase-beta\njson J@{"a":[1,]}\n',
  'usecase-beta\njson J@{"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": x}\n',
  'usecase-beta\njson J@{"a": "position 12" x}\n',
  'usecase-beta\njson J@{"a": nul}\n',
  'usecase-beta\njson J@{"a":"\t"}\n',
  'usecase-beta\njson J@{"a":{"b":{}},"a":{"c":1},"1":2,"0":[{"x/y~":1}]}\n',
  'usecase-beta\njson J@{"a":1e400,"b":-0,"c":"\\ud800","__proto__":5}\n',
  'usecase-beta\njson J@{"a":"#35;", "b":}\n',
  'usecase-beta\nactor A\nactor A@{ type: hollow }\nactor A@{ type: awesome }\n',
  'usecase-beta\nA@{ icon: "x", type: hollow }\nactor A\n',
  'usecase-beta\nsystemBoundary "" \n  X\nend\nsystemBoundary S\n  X\nend\n',
  'usecase-beta\nsystemBoundary S\n  X\nend\nsystemBoundary T\n  X\nend\n',
  'usecase-beta\n"a b" --> "a b"\nactor "a-b"\n',
  'usecase-beta\nA e1@--> B\nclass e1,edge-0 c\nstyle e1 stroke:red\ne1@{ animation: slow }\n',
  'usecase-beta\nA --> B\nclass edge-0 c\nA@{ bogus: 1 }\n',
  'usecase-beta\nZ@{ type: package }\n',
  'usecase-beta\naccDescr {\n  one\n\n   two\n}\n',
  'usecase-beta\naccDescr: d\u3000\naccTitle: t\n',
];

await h.write({
  type: 'usecase',
  tests: DIRS.flatMap((dir) => h.files(dir, /\.(spec|test)\.[jt]s$/)),
  perTest: 200,
  // The tests also generate long inputs at random: those over 600 units only make the file
  // large, as the fuzzer covers their kind.
  harvestLimit: 600,
  // Only an error of the parser is a case: an error of `dumpModel` stops the script before it
  // writes the file.
  dump: (source) => {
    let model;
    try {
      model = parse(source);
    } catch (error) {
      return errorRecord(error);
    }
    return dumpModel(model);
  },
  extra: EXTRA,
});
