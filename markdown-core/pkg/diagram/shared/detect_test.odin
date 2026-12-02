// Expected values come from the upstream TypeScript (src/detect.ts), run with Node on the
// same inputs. Generated; to add a case, run the upstream function on it and copy the result.
package diagram_shared

import "core:strings"
import "core:testing"

@(private = "file")
DETECT_CASES := [?]struct {
	source: string,
	expected: string,
} {
	{"  graph TD", "flowchart flowchart-v2"},
	{"graph", "flowchart flowchart-v2"},
	{"flowchart LR", "flowchart flowchart-v2"},
	{"flowchart-elk TD", "flowchart flowchart-elk"},
	{"flowchart-elkish", "flowchart flowchart-elk"},
	{"Ishikawa-Beta x", "ishikawa ishikawa"},
	{"ishikawa-betax", "ishikawa ishikawa"},
	{"ishikawax", "none"},
	{"ishikawa", "ishikawa ishikawa"},
	{"ISHIKAWA-beta", "ishikawa ishikawa"},
	{"agentflow-beta\n", "agentflow agentflow"},
	{"agentflow-betax", "none"},
	{"agentflow-beta-x", "agentflow agentflow"},
	{"cynefin-beta:", "cynefin cynefin"},
	{"cynefin-betax", "none"},
	{"cynefin-beta", "cynefin cynefin"},
	{"cynefin-beta x", "cynefin cynefin"},
	{"usecase-beta", "usecase usecase"},
	{"usecase-beta x", "usecase usecase"},
	{"usecase-beta:", "none"},
	{"RAILROAD-BETA", "railroad railroad"},
	{"railroad-ebnf-beta", "railroad railroadEbnf"},
	{"Railroad-Abnf-Beta", "railroad railroadAbnf"},
	{"railroad-peg-beta", "railroad railroadPeg"},
	{"C4Context", "c4 c4"},
	{"C4Dynamic", "c4 c4"},
	{"C4Deployment", "c4 c4"},
	{"c4context", "none"},
	{"requirementDiagram", "requirement requirement"},
	{"requirement", "requirement requirement"},
	{"xychart-beta", "xychart xychart"},
	{"xychart", "xychart xychart"},
	{"info", "info info"},
	{"informal", "info info"},
	{"\u3000pie", "pie pie"},
	{"\ufeff\u00a0 pie title x", "pie pie"},
	{"unknown", "none"},
	{"", "none"},
	{"stateDiagram-v2", "state stateDiagram"},
	{"stateDiagram", "state stateDiagram"},
	{"sequenceDiagram", "sequence sequence"},
	{"gitGraph", "gitGraph gitGraph"},
	{"erDiagram", "er er"},
	{"block-beta", "block block"},
	{"block", "block block"},
	{"packet-beta", "packet packet"},
	{"packet", "packet packet"},
	{"kanban", "kanban kanban"},
	{"architecture-beta", "architecture architecture"},
	{"radar-beta", "radar radar"},
	{"radar", "none"},
	{"treemap-beta", "treemap treemap"},
	{"venn-beta", "venn venn"},
	{"venn", "none"},
	{"wardley-beta", "wardley wardley"},
	{"WARDLEY-BETA", "wardley wardley"},
	{"treeView-beta", "treeView treeView"},
	{"treeview-beta", "none"},
	{"eventmodeling", "eventmodeling eventmodeling"},
	{"swimlane-beta", "swimlane swimlane"},
	{"swimlane-betax", "none"},
	{"journey", "journey journey"},
	{"timeline", "timeline timeline"},
	{"quadrantChart", "quadrantChart quadrantChart"},
	{"sankey-beta", "sankey sankey"},
	{"sankey", "sankey sankey"},
	{"mindmap", "mindmap mindmap"},
	{"classDiagram", "class classDiagram"},
	{"classDiagram-v2", "class classDiagram"},
	{"gantt", "gantt gantt"},
	{"%%{init}%%\ngraph", "none"},
	{"\n\n  \t mindmap", "mindmap mindmap"},
}

@(test)
test_detect :: proc(t: ^testing.T) {
	for c in DETECT_CASES {
		got := "none"
		if d, ok := detect_diagram(c.source); ok {
			got = strings.concatenate({DIAGRAM_TYPE_NAMES[d.type], " ", MERMAID_TYPE_NAMES[d.mermaid_type]}, context.temp_allocator)
		}
		testing.expectf(t, got == c.expected, "%q: got %s, want %s", c.source, got, c.expected)
		type, ok := detect(c.source)
		testing.expect(t, ok == (c.expected != "none"))
		if ok {
			testing.expect(t, strings.has_prefix(c.expected, DIAGRAM_TYPE_NAMES[type]))
		}
	}
	free_all(context.temp_allocator)
}
