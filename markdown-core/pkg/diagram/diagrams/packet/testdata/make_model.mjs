// Makes model.json, the expected models of the packet model test (model_packet_test.odin of the
// library's top package): for each input, the packet model that the upstream TypeScript parses
// from it (its preprocessing, `parsePacket` and `buildPacket`, called as the upstream's `parse` calls
// them), or the error that it throws, as one line of canonical text. The test writes the same
// text from the Odin port.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/packet/testdata/make_model.mjs <upstream repository>
//
// The inputs are the packet cases of oracle/expected/packet.json, the inputs that the
// upstream's packet tests (tests/compat/packet, tests/render/packet.test.ts) give to the parser and that the cases
// do not have, and the inputs of `EXTRA` below.
// The copy of the upstream, the runner of its tests and the writer: oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

const h = prepare(import.meta.url, 'packet', ['tests/compat/packet', 'tests/render']);
// The packet tests import the helpers that compare with Mermaid's own parser, a package that the
// repository does not install: here a reference that fails when it is used.
h.edit('tests/support/langium.ts', /^import \* as reference from '[^']*';$/m, "const reference = new Proxy({}, { get() { throw new Error('no reference parser'); } });");
h.record('src/diagrams/packet/parser.ts', 'export function parsePacket(src: string): PacketAst {', 'src');
const { register, parse } = await h.load('src/core.ts');
const { packet } = await h.load('src/diagrams/packet/index.ts');
register(packet);

function dumpModel(model) {
  return rec([
    ['title', val(model.title)],
    ['accTitle', val(model.accTitle)],
    ['accDescr', val(model.accDescr)],
    ['bitsPerRow', val(model.bitsPerRow)],
    ['rows', list(model.rows, (row) => list(row, (b) => fields(b, ['start', 'end', 'bits', 'label'])))],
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

// Inputs for the parts of the port that the cases above reach little or not at all: the
// numbers (a point after digits, a leading zero, numbers too large for a double), the split of
// fields across rows, the settings of the model, the accessibility lines and the errors.
const EXTRA = [
  'packet\n0-12.5: "x"\n',
  'packet\n12.: "x"\n',
  'packet\n1.: "x"\n',
  'packet\n007: "x"\n',
  'packet\n0: "a"\n01: "b"\n',
  'packet\n0-3: "a"\n' + '9'.repeat(400) + ': "inf"\n',
  'packet\n0-100: "split"\n101-130: "rest"\n',
  'packet\n+0: "zero"\n',
  'packet\n5-3: "back"\n',
  'packet\n0-3: "a"\n5: "gap"\n',
  'packet\n0: "a"\n1-0: "b"\n',
  'packet-beta\ntitle T\naccTitle:   spaced  \naccDescr {\n  one\n\n   two\n}\n0-7: \'single\'\n',
  'packet\naccDescr: d\n+8: "a \\"quoted\\" b"\n',
  'packet\n0-7: "a" 8-15: "b"\n',
  'packet\n0-7 "a"\n',
  'packet\n-1: "a"\n',
  'packet\ntitle\n',
  'packet packet\n',
  '---\nconfig:\n  packet:\n    bitsPerRow: 7.5\n---\npacket\n0-40: "x"\n',
  '---\nconfig:\n  packet:\n    bitsPerRow: 0\n---\npacket\n0-40: "x"\n',
  '---\nconfig:\n  packet:\n    bitsPerRow: 100000\n---\npacket\n0-40: "x"\n',
  '---\nconfig:\n  packet: 5\n---\npacket\n0-40: "x"\n',
  '%%{init: {"packet": {"bitsPerRow": 1}}}%%\npacket\n0-3: "x"\n+2: "y"\n',
  '%%{init: {"packet": {"bitsPerRow": 8}}}%%\npacket\n0-7: "a"\n8-23: "b"\n+1: "c"\n',
  'packet\n0-7: "😀 é"\n8-15: "&amp; #quot;"\n',
  'packet\n%% comment\n0-7: "a" %% trailing\n',
];

await h.write({
  type: 'packet',
  tests: [
    ...h.files('tests/compat/packet', /\.spec\.[jt]s$/),
    'tests/render/packet.test.ts',
  ],
  dump,
  extra: EXTRA,
});
