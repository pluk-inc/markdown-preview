// Makes model.json, the expected models of the c4 model test (model_c4_test.odin of the
// library's top package): for each input, the c4 model that the upstream TypeScript parses from
// it (its preprocessing, `parseC4` and `C4Db`, called as the upstream's `parse` calls them), or
// the error that it throws, as one line of canonical text. The test writes the same text from
// the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/c4/testdata/make_model.mjs <upstream repository>
//
// The inputs are the c4 cases of oracle/expected/c4.json, the inputs that the upstream's c4
// tests (tests/compat/c4, tests/render/c4.test.ts) give to the parser and that the
// cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'c4', ['tests/compat/c4', 'tests/render']);
h.record('src/diagrams/c4/parser.ts', 'export function parseC4(src: string, db: C4Db): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { c4 } = await h.load('src/diagrams/c4/index.ts');
register(c4);

// A `Map` as a list of its entries, in order.
const entries = (map) => (map === undefined ? 'undefined' : list([...map.entries()], ([k, v]) => '[' + q(k) + ',' + val(v) + ']'));
// A named argument, or undefined.
const named = (attr) => (attr === undefined ? 'undefined' : rec([['key', q(attr.key)], ['value', q(attr.value)]]));

const ELEMENT = ['type', 'descr', 'techn', 'sprite', 'tags', 'link', 'bgColor', 'fontColor', 'borderColor', 'shadowing', 'shape', 'legendText', 'legendSprite'];
const REL = ['techn', 'descr', 'sprite', 'tags', 'link', 'textColor', 'lineColor', 'offsetX', 'offsetY'];

function dumpModel(db) {
  // A boundary by its place in the list of boundaries.
  const parent = (el) => val(el.parent === undefined ? undefined : db.boundaries.indexOf(el.parent));
  const element = (el, last) =>
    rec([
      ['alias', q(el.alias)],
      ['label', q(el.label)],
      ['aliasAttr', named(el.aliasAttr)],
      ['labelAttr', named(el.labelAttr)],
      ['parent', parent(el)],
      ...ELEMENT.map((k) => [k, val(el[k])]),
      ['extra', entries(el.extra)],
      last,
    ]);
  return rec([
    ['c4Type', val(db.c4Type)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['shapeInRow', val(db.shapeInRow)],
    ['boundaryInRow', val(db.boundaryInRow)],
    ['shapes', list(db.shapes, (s) => element(s, ['kind', val(s.kind)]))],
    ['boundaries', list(db.boundaries, (b) => element(b, ['nodeType', val(b.nodeType)]))],
    [
      'rels',
      list(db.rels, (r) =>
        rec([
          ['type', q(r.type)],
          ['from', q(r.from)],
          ['to', q(r.to)],
          ['label', q(r.label)],
          ['fromAttr', named(r.fromAttr)],
          ['toAttr', named(r.toAttr)],
          ['labelAttr', named(r.labelAttr)],
          ...REL.map((k) => [k, val(r[k])]),
          ['extra', entries(r.extra)],
        ])
      ),
    ],
  ]);
}


// Inputs for the parts of the port that the cases above reach little or not at all: text above
// ASCII (columns of errors are counted in UTF-16 units), blanks other than the space, line
// terminators, named arguments in each slot, numbers as parseInt reads them, and the errors.
const EXTRA = [
  'C4Context\ntitle\u3000Hello there\nPerson(a, "A")\n',
  'C4Context\naccDescription\u00a0d😀\nPerson(a, "A")\n',
  'C4Context\ntitle   \n\nPerson(a, "A")\n',
  'C4Context\ntitle\u2028\nPerson(a, "A")\n',
  'C4Context\naccTitle :  t  \naccDescr\u3000: d\nPerson(a, "A")\n',
  'C4Context\naccDescr {\n  one\n\n   two\n}\nPerson(a, "A")\n',
  'C4Context\naccDescr {\u3000x }\nPerson(a, "A")\n',
  'C4Context\n😀Person(a, "A")\n',
  'C4Context\nPerson(😀, "é😀")\nPerson(x, "A") 😀\n',
  'C4Context\nPerson($label="L", $alias="x")\nPerson(b, $label="M", $descr="d", $techn="t", $type="T", $z="1", $z="2")\n',
  'C4Context\nSystem(a, "A", $sprite="db", $tags="t", $link="https://x", $bgColor="red", $legendText="l", $legendSprite="s", $shadowing="x", $shape="queue", $borderColor="b", $fontColor="f")\n',
  'C4Context\nPerson(a, "A")\nPerson(a, "B", "again")\nPerson($k="v", "C")\n',
  'C4Context\nPerson(a, "A")\nPerson(b, "B")\nRel(a, b, "x", "t", "d", "s", "g", "https://l")\nRel(a, b, "y")\nRel($k="v", b, "z")\nRel(a, $k="v", $label="L")\nRel(a, b)\nRel(a)\n',
  'C4Context\nPerson(a, "A")\nPerson(b, "B")\nRel(a, b, "x")\nUpdateRelStyle(a, b, "red", "blue", "  12px", "-0x1F")\nUpdateRelStyle(a, b, $textColor="t", $lineColor="l", $offsetX="7", $offsetY="x")\nUpdateRelStyle(a, c, "red")\n',
  'C4Context\nPerson(a, "A")\nPerson(b, "B")\nRel(a, b, "x")\nUpdateRelStyle(a, b, , , "99999999999999999999999", "+5e3")\nUpdateRelStyle(a, b, $offsetX="0x", $offsetY="-0")\n',
  'C4Context\nUpdateLayoutConfig("3", "1")\nUpdateLayoutConfig($c4ShapeInRow="0x10", $c4BoundaryInRow=" 7x")\nUpdateLayoutConfig("0", "-2")\nUpdateLayoutConfig("")\n',
  'C4Context\nUpdateLayoutConfig("1' + '0'.repeat(400) + '")\nPerson(a, "A")\nPerson(b, "B")\n',
  'C4Context\nPerson(a, "A")\nUpdateElementStyle(a, "red", "blue", "green", "true", "RoundedBoxShape", "spr", "tech", "lt", "ls")\nUpdateElementStyle(a, $bgColor="x", $q="1")\nUpdateElementStyle($k="a", "red")\nUpdateElementStyle(zz, "red")\n',
  'C4Deployment\nDeployment_Node(n, "N", "T", "d", "sprite", "tags", "https://l") {\nNode_L(l, "L") {\nNode_R(r, "R", $descr="d")\n{\nContainer(c, "C")\n}\n}\n}\n',
  'C4Container\nEnterprise_Boundary(e)\n{\nSystem_Boundary(s, "S")\n{\nContainer_Boundary(c, "C", "T", "tags", "https://l") {\nContainerDb(d, "D", "t", "d")\nContainerQueue_Ext(q, "Q")\n}\n}\n}\n',
  'C4Component\nBoundary(b, "B", "type", $tags="t") {\nComponentDb_Ext(x, "X")\n}\nBoundary(b, "Again") {\nComponent(y, "Y")\n}\nBoundary(global, "G") {\n}\n',
  'C4Dynamic\nRelIndex(1, a, b, "x")\nRelIndex(2)\nRel_Back(a, b, "y")\nBiRel(a, b, "z")\nRel_U(a, b, "u")\nRel_Down(a, b, "d")\nRel_L(a, b, "l")\nRel_Right(a, b, "r")\n',
  'C4Context\ndirection TB\nPerson(a, "A")\nx direction  LR y\n',
  'C4Context\ndirection\n  BT stuff\r\nPerson(a, "A")\n',
  'C4Context\n%% comment\r\n\nPerson(a, "A") %% also\n',
  'C4Context\nPerson(a, "A",, "x")\nPerson(b ,"B" , ,)\nPerson(c, unquoted text) , more\n',
  'C4Context\nPerson(a, "A"\n',
  'C4Context\nPerson(a, $k "v")\n',
  'C4Context\nPerson(a, $k=  "v", $j =  "w")\n',
  'C4Context\nPerson a\n',
  'C4Context\nPerson()\n',
  'C4Context\nBoundary(b, "B")\n',
  'C4Context\nBoundary(b, "B") {\n',
  'C4Context\nBoundary(b, "B") {}\n',
  'C4Context\ntitle T Person(a, "A")\n',
  'C4Context\ntitle T\nPerson(a, "A") Person(b, "B")\n',
  'C4Context\n}\n',
  'C4Context\naccTitle\n',
  'C4Context\naccDescription\n',
  'C4Context Person(a, "A")\n',
  'C4Context\n\n\n',
  'C4Context',
  'C4Context\nPerson(a, "A");Person(b, "B")\n',
  'C4Context\nPerson(a, "#9829; &amp; #quot;")\nSystem(s, "S", $link="https://e.com/#x;")\n',
  'C4Context\nPerson(a, "\u00e9\u00e8")\nRel(a, \u4e2d, "x")\n',
];

await h.write({
  type: 'c4',
  tests: [
    ...h.files('tests/compat/c4', /\.spec\.[jt]s$/),
    // Not c4-security.test.ts, which renders thousands of random mutations; and not tests/c4, whose
    // oracle test builds a parser with a package the repository does not ship, and whose stress
    // inputs are over the limit.
    'tests/render/c4.test.ts',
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
