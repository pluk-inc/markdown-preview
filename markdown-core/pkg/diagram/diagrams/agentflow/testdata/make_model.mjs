// Makes model.json, the expected models of the agentflow model test (model_agentflow_test.odin
// of the library's top package): for each input, the agentflow model that the upstream
// TypeScript parses from it (its preprocessing, `parseAgentflow`, `AgentflowDb` and the graph
// that `parse` builds), or the error that it throws, as one line of canonical text: the model's
// nodes, edges, flows, classes, mappings and diagnostics, the graph that is drawn, and the
// semantic model. The test writes the same text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/agentflow/testdata/make_model.mjs <upstream repository>
//
// The inputs are the cases of oracle/expected/agentflow.json, the inputs of the upstream's
// reference corpus (tests/corpus/agentflow-reference.json, which the oracle does not render),
// the inputs that the upstream's agentflow tests (tests/agentflow, tests/compat/agentflow) give
// to the parser and that the cases do not have, and the inputs of `EXTRA` below
// (oracle/model_harness.mjs).
import fs from 'node:fs';
import path from 'node:path';
import { prepare, q, val, rec, list, fields, errorRecord } from '../../../oracle/model_harness.mjs';

const DIRS = ['tests/agentflow', 'tests/compat/agentflow'];
const h = prepare(import.meta.url, 'agentflow', DIRS);
h.record('src/diagrams/agentflow/parser.ts', 'export function parseAgentflow(source: string, db: AgentflowDb, raw = false): void {', 'source', { outer: false });
const { register, parse } = await h.load('src/core.ts');
const { agentflow } = await h.load('src/diagrams/agentflow/index.ts');
const { agentGraph } = await h.load('src/diagrams/agentflow/render.ts');
register(agentflow);

const position = (p) => (p === undefined ? 'undefined' : fields(p, ['startLine', 'startColumn', 'endLine', 'endColumn', 'startIndex', 'endIndex']));

function dumpModel(db) {
  // Built when the model was parsed, and kept: the config does not matter here.
  const graph = agentGraph(db, {});
  const semantic = db.semanticModel();
  return rec([
    ['direction', val(db.direction)],
    ['title', val(db.title)],
    ['accTitle', val(db.accTitle)],
    ['accDescr', val(db.accDescr)],
    [
      'nodes',
      list([...db.nodes.values()], (n) =>
        fields(n, ['id', 'text', 'labelType', 'type', 'styles', 'classes', 'dir', 'props', 'link', 'linkTarget', 'metadata', 'isConnector'])
      ),
    ],
    [
      'edges',
      list(db.edges, (e) =>
        fields(e, ['start', 'end', 'type', 'text', 'labelType', 'stroke', 'edgeSemantic', 'length', 'style', 'classes', 'id', 'isUserDefinedId', 'interpolate', 'animate', 'animation', 'metadata'])
      ),
    ],
    ['subgraphs', list(db.subgraphs, (sg) => fields(sg, ['id', 'nodes', 'title', 'classes', 'dir', 'labelType', 'type', 'metadata']))],
    ['connectors', val([...db.connectors.keys()])],
    ['classes', list([...db.classes.values()], (c) => fields(c, ['id', 'styles', 'textStyles']))],
    ['tooltips', list([...db.tooltips.entries()], ([k, v]) => '[' + q(k) + ',' + q(v) + ']')],
    ['defaultEdgeStyle', val(db.defaultEdgeStyle)],
    ['defaultInterpolate', val(db.defaultInterpolate)],
    ['mappings', list(db.mappings, (m) => rec([['id', q(m.id)], ['type', q(m.type)], ['position', position(m.position)]]))],
    [
      'diagnostics',
      list(db.diagnostics, (d) =>
        rec([...['id', 'severity', 'message', 'nodeId', 'edgeId'].map((k) => [k, val(d[k])]), ['position', position(d.position)]])
      ),
    ],
    [
      'graphNodes',
      list(graph.nodes, (n) =>
        fields(n, ['id', 'label', 'labelType', 'shape', 'isGroup', 'parentId', 'cssStyles', 'cssCompiledStyles', 'cssClasses', 'dir', 'link', 'linkTarget', 'tooltip', 'colorIndex', 'kind', 'metadata'])
      ),
    ],
    [
      'graphEdges',
      list(graph.edges, (e) =>
        fields(e, ['id', 'isUserDefinedId', 'start', 'end', 'type', 'label', 'labelType', 'thickness', 'minlen', 'arrowTypeEnd', 'cssCompiledStyles', 'style', 'animate', 'animation', 'curve', 'metadata'])
      ),
    ],
    [
      'semantic',
      rec([
        ['direction', val(semantic.direction)],
        ['vertices', list(semantic.vertices, (v) => fields(v, ['id', 'label', 'shape', 'vertexKind', 'metadata']))],
        ['edges', list(semantic.edges, (e) => fields(e, ['start', 'end', 'id', 'label', 'type', 'stroke', 'edgeSemantic', 'length', 'metadata']))],
        ['subGraphs', list(semantic.subGraphs, (sg) => fields(sg, ['id', 'type', 'title', 'nodes', 'metadata', 'direction']))],
        ['connectors', list(semantic.connectors, (c) => fields(c, ['id', 'title', 'metadata']))],
      ]),
    ],
  ]);
}

// Inputs for the parts of the port that the cases above reach little or not at all: text
// above ASCII (columns are counted in UTF-16 units), line breaks that Jison counts, metadata
// that is not an object, YAML errors and their positions, and the diagnostics.
const EXTRA = [
  'agentflow-beta\n😀a["é"] --> b\nb@{ shape: Tool }\n',
  'agentflow-beta\r\na --> b\r\n  b@{ shape: 5 }\n',
  'agentflow-beta\ra --> b\rb@{ x: [ }\n',
  'agentflow-beta\na@{\n  hello\n}\nb@{\n  - x\n  - y\n}\nc@{\n  0\n}\n',
  'agentflow-beta\nflow f\n  a\nend\nf@{\n  "😀"\n}\n',
  'agentflow-beta\na@{\n  label: x,\n  instruction: "a, b",\n  tags: [1, 2],\n}\n',
  'agentflow-beta\na@{ constructor: 1, prototype: 2, __proto__: {x: 1}, ok: {constructor: 3, y: 4} }\n',
  'agentflow-beta\nflow p\n  flow q\n    a\n  end\nend\nflow q\n  p\nend\n',
  'agentflow-beta\nflow p\n  a --> b\nend\np@{ view: collapsed }\nflow r\n  p\nend\nr@{ view: collapsed }\nb --> c\n',
  'agentflow-beta\nglobal\n  a\nend\nflow f\n  a --> b\nend\n',
  'agentflow-beta\nconnector c["Title"]\nconnector c\nconnector connectors\na --> c\nconnectors@{ x: 1 }\n',
  'agentflow-beta\na --> b\ne1@--> c\nL_a_b_0@{ animate: true, curve: linear }\n',
  'agentflow-beta\na@{ shape: doc }\nb@{ shape: nope }\nc@{ shape: hex }\nd[[x]]\ne{{y}}\nf[/z/]\n',
  'agentflow-beta LR\n%% c\na -- text --> b %% end\n',
  'agentflow-beta\na -.- b\na -.-> c\na --x d\na --- e\n',
];

// The reference corpus, which the oracle does not render.
const reference = JSON.parse(fs.readFileSync(path.join(h.repo, 'tests/corpus/agentflow-reference.json'), 'utf8')).map((c) => c.src);
await h.write({
  type: 'agentflow',
  // Two specs need what this script does not have: the upstream's Jison grammar
  // (tests/agentflow/oracle.test.ts) and the flowchart specs' adapter (the parity spec).
  tests: DIRS.flatMap((dir) => h.files(dir, /\.(spec|test)\.[jt]s$/)).filter(
    (f) => f !== 'tests/agentflow/oracle.test.ts' && f !== 'tests/compat/agentflow/agentflow-flowchart-parity.spec.ts'
  ),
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
  extra: [...reference, ...EXTRA],
});
