// Makes model.json, the expected models of the swimlane model test (model_swimlane_test.odin of
// the library's top package): for each input, the flowchart model, which a swimlane diagram has,
// that the upstream TypeScript parses from it (its preprocessing, `parseFlowchart` and `FlowDb`,
// called as the upstream's `parse` calls them), or the error that it throws, as one line of
// canonical text. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/swimlane/testdata/make_model.mjs <upstream repository>
//
// The inputs are the swimlane cases of oracle/expected/swimlane.json, the inputs that the
// upstream's swimlane tests (tests/swimlane) give to the parser and that the cases do not have,
// and the inputs of `EXTRA` below (oracle/model_harness.mjs).
import { prepare, q, val, rec, list, fields, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'swimlane', ['tests/swimlane']);
h.record('src/diagrams/flowchart/parser.ts', 'export function parseFlowchart(source: string, db: FlowDb): void {', 'source', { outer: false });
const { register, parse } = await h.load('src/core.ts');
const { swimlane } = await h.load('src/diagrams/swimlane/index.ts');
register(swimlane);

function dumpModel(db) {
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    ['defaultEdgeStyle', val(db.defaultEdgeStyle)],
    ['defaultInterpolate', val(db.defaultInterpolate)],
    [
      'nodes',
      list([...db.nodes.values()], (n) =>
        fields(n, [
          'id',
          'text',
          'labelType',
          'type',
          'styles',
          'classes',
          'dir',
          'props',
          'link',
          'linkTarget',
          'icon',
          'form',
          'pos',
          'img',
          'constraint',
          'assetWidth',
          'assetHeight',
        ])
      ),
    ],
    [
      'edges',
      list(db.edges, (e) =>
        fields(e, [
          'start',
          'end',
          'type',
          'text',
          'labelType',
          'stroke',
          'length',
          'style',
          'classes',
          'id',
          'isUserDefinedId',
          'interpolate',
          'animate',
          'animation',
        ])
      ),
    ],
    ['classes', list([...db.classes.values()], (c) => fields(c, ['id', 'styles', 'textStyles']))],
    ['subgraphs', list(db.subgraphs, (s) => fields(s, ['id', 'nodes', 'title', 'classes', 'dir', 'labelType', 'metadata']))],
    ['tooltips', list([...db.tooltips.entries()], ([k, v]) => '[' + q(k) + ',' + q(v) + ']')],
  ]);
}

// Inputs for what makes a swimlane diagram: nodes outside every lane, nested subgraphs and
// their directions, and text above ASCII.
const EXTRA = [
  'swimlane-beta LR\nA --> B\nsubgraph L1 [Lane one]\n  C --> D\nend\n',
  'swimlane-beta TB\nsubgraph L1\n  direction LR\n  subgraph N\n    X --> Y\n  end\nend\nX --> Z\n',
  'swimlane-beta RL\nsubgraph "😀 lane"\n  é[漢字] --> B\nend\nsubgraph L2\nend\n',
  'swimlane-beta BT\nA@{ shape: diam, label: "x" }\nsubgraph L\n  A\nend\nclassDef c fill:#f00\nclass L c\n',
];

await h.write({
  type: 'swimlane',
  tests: h.files('tests/swimlane', /\.(spec|test)\.[jt]s$/),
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
