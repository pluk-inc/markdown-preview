// Makes model.json, the expected models of the requirement model test
// (model_requirement_test.odin of the library's top package): for each input, the requirement
// model that the upstream TypeScript parses from it (its preprocessing, `parseRequirement` and
// `RequirementDb`, called as the upstream's `parse` calls them), or the error that it throws, as
// one line of canonical text. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/requirement/testdata/make_model.mjs <upstream repository>
//
// The inputs are the requirement cases of oracle/expected/requirement.json, the inputs that the
// upstream's requirement tests (tests/compat/requirement, tests/render/requirement.test.ts) give
// to the parser and that the cases do not have, and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'requirement', ['tests/compat/requirement', 'tests/render']);
h.record('src/diagrams/requirement/parser.ts', 'export function parseRequirement(src: string, db: RequirementDb): void {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { requirement } = await h.load('src/diagrams/requirement/index.ts');
register(requirement);

// A requirement or an element by its fields, in the order of the upstream's object.
const node = (n) => fields(n, Object.keys(n));

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['requirements', list([...db.requirements.entries()], ([k, r]) => '[' + q(k) + ',' + node(r) + ']')],
    ['elements', list([...db.elements.entries()], ([k, e]) => '[' + q(k) + ',' + node(e) + ']')],
    ['relations', list(db.relations, (r) => fields(r, ['type', 'src', 'dst']))],
    ['classes', list([...db.classes.entries()], ([k, c]) => '[' + q(k) + ',' + fields(c, ['id', 'styles', 'textStyles']) + ']')],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns of errors are counted in UTF-16 units), blanks other than the space,
// line terminators, the direction statements, bodies with repeated fields, classes and
// styles, the relationships, and the errors of the parser.
const EXTRA = [
  'requirementDiagram\n😀 - contains -> b\n',
  'requirementDiagram\nrequirement 😀x {\nid: 1\n}\n  é\n',
  'requirementDiagram\nrequirement r {\nid: 1 x\n}\n',
  'requirementDiagram\nrequirement　r {\n}\nelement e {\n}\n',
  'requirementDiagram\ntitle　Hello there\ntitle x\n',
  'requirementDiagram\ntitle\n',
  'requirementDiagram\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'requirementDiagram\naccDescr: d\n',
  'accTitle: t\naccDescr: d\nrequirementDiagram\n',
  'requirementDiagram\ndirection LR\n',
  'requirementDiagram\nrequirement a { direction  bt\n',
  'requirementDiagram\nx direction RL y direction tb\n',
  'requirementDiagram\ndirection　LR\n',
  'requirementDiagram\nREQUIREMENT R {\nID: 1\nTEXT: "quoted, text"\nRISK: HIGH\nVERIFYMETHOD: Test\n}\n',
  'requirementDiagram\nrequirement r {\nid: 1\nid: 2\ntext: a\ntext: b\n}\nrequirement r {\nid: 3\n}\n',
  'requirementDiagram\nfunctionalRequirement f {\n}\ninterfaceRequirement i {\n}\nperformanceRequirement p {\n}\nphysicalRequirement y {\n}\ndesignConstraint d {\n}\n',
  'requirementDiagram\nelement e {\ntype: simulation\ndocref: reqs/doc.md\ntype: x\n}\nelement e {\n}\n',
  'requirementDiagram\nrequirement r:::a,b {\n}\nelement e:::c {\n}\n',
  'requirementDiagram\nclassDef a,b fill:#f00,color:red;stroke:blue\nclassDef a stroke-width:2px\nrequirement r {\n}\nclass r a,b\nr:::c\nstyle r fill:#fff,stroke:#000\nstyle nope,r color:red\n',
  'requirementDiagram\nrequirement r {\n}\nclassDef c fill:red,fill-opacity:0.5\nclass r c\nclassDef c color:blue\n',
  'requirementDiagram\nelement e {\n}\nstyle "e" fill:red\nstyle e fill:#a%b-c\n',
  'requirementDiagram\na - contains -> b\nb <- copies - c\nc - derives -> d\nd - satisfies -> e\ne - verifies -> f\nf - refines -> g\ng - traces -> h\n',
  'requirementDiagram\nrequirement a {\n}\na - contains -> a\n',
  'requirementDiagram\na - contains - b\n',
  'requirementDiagram\na <- contains -> b\n',
  'requirementDiagram\na - nothing -> b\n',
  'requirementDiagram\na\n',
  'requirementDiagram\nrequirement r {\nrisk: extreme\n}\n',
  'requirementDiagram\nrequirement r {\nverifymethod: guess\n}\n',
  'requirementDiagram\nelement e {\nid: 1\n}\n',
  'requirementDiagram\nrequirement r {\ntype: 1\n}\n',
  'requirementDiagram\nrequirement r\n',
  'requirementDiagram\nrequirement r {\nid 1\n}\n',
  'requirementDiagram\nrequirement r {\nid: 1}\n',
  'requirementDiagram\nrequirement "unterminated {\n',
  'requirementDiagram\nclassDef\n',
  'requirementDiagram\nclassDef a\n',
  'requirementDiagram\nclass a\n',
  'requirementDiagram\nstyle a fill:redé\n',
  'requirementDiagram\n<x\n',
  'requirementDiagram\n@\n',
  'requirementDiagram\n}\n',
  'requirementDiagram\nrequirement r :::a {\n}\n',
  'requirementDiagram\n# comment\n%% other\nrequirement r { # c\n}\n',
  'requirementDiagram\r\nrequirement r {\r\nid: 1\r\n}\r\n',
  'requirementDiagram\néè - contains -> 中文\n',
  'requirementDiagram\nrequirement r {\ntext: &amp; #9829; #quot;\n}\n',
  '   requirementDiagram  \n\n\nrequirement r {\n}',
  'requirementDiagram;requirement r {\n}',
  'requirementDiagram\naccDescr {\nunterminated',
  'requirementDiagram\naccTitle:',
  'requirementDiagram\nstyle r fill:red',
  '---\ntitle: Front\n---\nrequirementDiagram\nrequirement r {\n}\n',
];

await h.write({
  type: 'requirement',
  tests: [...h.files('tests/compat/requirement', /\.spec\.[jt]s$/), 'tests/render/requirement.test.ts'],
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
