// Port of src/detect.ts.
package diagram_shared

Diagram_Type :: enum u8 {
	Flowchart,
	Sequence,
	Class,
	State,
	Er,
	Pie,
	Gantt,
	Git_Graph,
	Mindmap,
	Timeline,
	Journey,
	Xychart,
	Quadrant_Chart,
	Requirement,
	C4,
	Sankey,
	Block,
	Packet,
	Kanban,
	Architecture,
	Radar,
	Treemap,
	Info,
	Agentflow,
	Usecase,
	Railroad,
	Tree_View,
	Venn,
	Cynefin,
	Wardley,
	Swimlane,
	Ishikawa,
	Eventmodeling,
}

// The type as the upstream writes it.
DIAGRAM_TYPE_NAMES := [Diagram_Type]string {
	.Flowchart      = "flowchart",
	.Sequence       = "sequence",
	.Class          = "class",
	.State          = "state",
	.Er             = "er",
	.Pie            = "pie",
	.Gantt          = "gantt",
	.Git_Graph      = "gitGraph",
	.Mindmap        = "mindmap",
	.Timeline       = "timeline",
	.Journey        = "journey",
	.Xychart        = "xychart",
	.Quadrant_Chart = "quadrantChart",
	.Requirement    = "requirement",
	.C4             = "c4",
	.Sankey         = "sankey",
	.Block          = "block",
	.Packet         = "packet",
	.Kanban         = "kanban",
	.Architecture   = "architecture",
	.Radar          = "radar",
	.Treemap        = "treemap",
	.Info           = "info",
	.Agentflow      = "agentflow",
	.Usecase        = "usecase",
	.Railroad       = "railroad",
	.Tree_View      = "treeView",
	.Venn           = "venn",
	.Cynefin        = "cynefin",
	.Wardley        = "wardley",
	.Swimlane       = "swimlane",
	.Ishikawa       = "ishikawa",
	.Eventmodeling  = "eventmodeling",
}

// The diagram type as Mermaid reports it, such as `flowchart-v2` for `graph TD`.
Mermaid_Type :: enum u8 {
	Flowchart_Elk,
	Mindmap,
	Architecture,
	Agentflow,
	C4,
	Kanban,
	Class_Diagram,
	Er,
	Gantt,
	Info,
	Pie,
	Requirement,
	Sequence,
	Swimlane,
	Flowchart_V2,
	Timeline,
	Git_Graph,
	State_Diagram,
	Journey,
	Quadrant_Chart,
	Sankey,
	Packet,
	Xychart,
	Block,
	Eventmodeling,
	Tree_View,
	Radar,
	Ishikawa,
	Treemap,
	Railroad,
	Railroad_Ebnf,
	Railroad_Abnf,
	Railroad_Peg,
	Venn,
	Wardley,
	Cynefin,
	Usecase,
}

MERMAID_TYPE_NAMES := [Mermaid_Type]string {
	.Flowchart_Elk  = "flowchart-elk",
	.Mindmap        = "mindmap",
	.Architecture   = "architecture",
	.Agentflow      = "agentflow",
	.C4             = "c4",
	.Kanban         = "kanban",
	.Class_Diagram  = "classDiagram",
	.Er             = "er",
	.Gantt          = "gantt",
	.Info           = "info",
	.Pie            = "pie",
	.Requirement    = "requirement",
	.Sequence       = "sequence",
	.Swimlane       = "swimlane",
	.Flowchart_V2   = "flowchart-v2",
	.Timeline       = "timeline",
	.Git_Graph      = "gitGraph",
	.State_Diagram  = "stateDiagram",
	.Journey        = "journey",
	.Quadrant_Chart = "quadrantChart",
	.Sankey         = "sankey",
	.Packet         = "packet",
	.Xychart        = "xychart",
	.Block          = "block",
	.Eventmodeling  = "eventmodeling",
	.Tree_View      = "treeView",
	.Radar          = "radar",
	.Ishikawa       = "ishikawa",
	.Treemap        = "treemap",
	.Railroad       = "railroad",
	.Railroad_Ebnf  = "railroadEbnf",
	.Railroad_Abnf  = "railroadAbnf",
	.Railroad_Peg   = "railroadPeg",
	.Venn           = "venn",
	.Wardley        = "wardley",
	.Cynefin        = "cynefin",
	.Usecase        = "usecase",
}

// What may follow the keyword of a detector.
@(private = "file")
After :: enum u8 {
	Anything, // the pattern ends with the keyword
	Word_End, // `\b`
	Space_Colon_Or_End, // `(?:[\s:]|$)`
	Space_Or_End, // `(?:\s|$)`
}

@(private = "file")
Detector :: struct {
	type:         Diagram_Type,
	mermaid_type: Mermaid_Type,
	// Each pattern is /^\s*keyword.../ (the comment beside it gives the upstream one).
	keywords:     []string,
	// Any of these keywords, ASCII letters in either case (the `i` flag).
	fold_case:    bool,
	after:        After,
}

// Mermaid's detectors, in the order Mermaid registers them. The first match wins.
//
// An optional suffix such as `(-beta)?` does not change whether a prefix matches, so the port
// leaves it out. `ishikawa(-beta)?\b` matches when "ishikawa" ends a word, with or without the
// suffix after it: the regex backs off to the shorter form.
@(private = "file")
DETECTORS := [?]Detector {
	{.Flowchart, .Flowchart_Elk, {"flowchart-elk"}, false, .Anything}, // /^\s*flowchart-elk/
	{.Mindmap, .Mindmap, {"mindmap"}, false, .Anything}, // /^\s*mindmap/
	{.Architecture, .Architecture, {"architecture"}, false, .Anything}, // /^\s*architecture/
	{.Agentflow, .Agentflow, {"agentflow-beta"}, false, .Word_End}, // /^\s*agentflow-beta\b/
	// /^\s*(?:C4Context|C4Container|C4Component|C4Dynamic|C4Deployment)/
	{.C4, .C4, {"C4Context", "C4Container", "C4Component", "C4Dynamic", "C4Deployment"}, false, .Anything},
	{.Kanban, .Kanban, {"kanban"}, false, .Anything}, // /^\s*kanban/
	{.Class, .Class_Diagram, {"classDiagram"}, false, .Anything}, // /^\s*classDiagram/
	{.Er, .Er, {"erDiagram"}, false, .Anything}, // /^\s*erDiagram/
	{.Gantt, .Gantt, {"gantt"}, false, .Anything}, // /^\s*gantt/
	{.Info, .Info, {"info"}, false, .Anything}, // /^\s*info/
	{.Pie, .Pie, {"pie"}, false, .Anything}, // /^\s*pie/
	{.Requirement, .Requirement, {"requirement"}, false, .Anything}, // /^\s*requirement(Diagram)?/
	{.Sequence, .Sequence, {"sequenceDiagram"}, false, .Anything}, // /^\s*sequenceDiagram/
	{.Swimlane, .Swimlane, {"swimlane-beta"}, false, .Word_End}, // /^\s*swimlane-beta\b/
	{.Flowchart, .Flowchart_V2, {"graph", "flowchart"}, false, .Anything}, // /^\s*(graph|flowchart)/
	{.Timeline, .Timeline, {"timeline"}, false, .Anything}, // /^\s*timeline/
	{.Git_Graph, .Git_Graph, {"gitGraph"}, false, .Anything}, // /^\s*gitGraph/
	{.State, .State_Diagram, {"stateDiagram"}, false, .Anything}, // /^\s*stateDiagram/
	{.Journey, .Journey, {"journey"}, false, .Anything}, // /^\s*journey/
	{.Quadrant_Chart, .Quadrant_Chart, {"quadrantChart"}, false, .Anything}, // /^\s*quadrantChart/
	{.Sankey, .Sankey, {"sankey"}, false, .Anything}, // /^\s*sankey(-beta)?/
	{.Packet, .Packet, {"packet"}, false, .Anything}, // /^\s*packet(-beta)?/
	{.Xychart, .Xychart, {"xychart"}, false, .Anything}, // /^\s*xychart(-beta)?/
	{.Block, .Block, {"block"}, false, .Anything}, // /^\s*block(-beta)?/
	{.Eventmodeling, .Eventmodeling, {"eventmodeling"}, false, .Anything}, // /^\s*eventmodeling/
	{.Tree_View, .Tree_View, {"treeView-beta"}, false, .Anything}, // /^\s*treeView-beta/
	{.Radar, .Radar, {"radar-beta"}, false, .Anything}, // /^\s*radar-beta/
	{.Ishikawa, .Ishikawa, {"ishikawa"}, true, .Word_End}, // /^\s*ishikawa(-beta)?\b/i
	{.Treemap, .Treemap, {"treemap"}, false, .Anything}, // /^\s*treemap/
	{.Railroad, .Railroad, {"railroad-beta"}, true, .Anything}, // /^\s*railroad-beta/i
	{.Railroad, .Railroad_Ebnf, {"railroad-ebnf-beta"}, true, .Anything}, // /^\s*railroad-ebnf-beta/i
	{.Railroad, .Railroad_Abnf, {"railroad-abnf-beta"}, true, .Anything}, // /^\s*railroad-abnf-beta/i
	{.Railroad, .Railroad_Peg, {"railroad-peg-beta"}, true, .Anything}, // /^\s*railroad-peg-beta/i
	{.Venn, .Venn, {"venn-beta"}, false, .Anything}, // /^\s*venn-beta/
	{.Wardley, .Wardley, {"wardley-beta"}, true, .Anything}, // /^\s*wardley-beta/i
	{.Cynefin, .Cynefin, {"cynefin-beta"}, false, .Space_Colon_Or_End}, // /^\s*cynefin-beta(?:[\s:]|$)/
	{.Usecase, .Usecase, {"usecase-beta"}, false, .Space_Or_End}, // /^\s*usecase-beta(?:\s|$)/
}

Detected :: struct {
	type:         Diagram_Type,
	mermaid_type: Mermaid_Type,
}

@(private = "file")
matches :: proc(text: string, d: Detector) -> bool {
	for keyword in d.keywords {
		if len(text) < len(keyword) {
			continue
		}
		head := text[:len(keyword)]
		if !(d.fold_case ? ascii_equal_fold(head, keyword) : head == keyword) {
			continue
		}
		next := rune_at(text, len(keyword))
		switch d.after {
		case .Anything:
			return true
		case .Word_End:
			if !is_word(next) {
				return true
			}
		case .Space_Colon_Or_End:
			if next == -1 || next == ':' || is_space(next) {
				return true
			}
		case .Space_Or_End:
			if next == -1 || is_space(next) {
				return true
			}
		}
	}
	return false
}

detect_diagram :: proc(cleaned: string) -> (Detected, bool) {
	// `^\s*`: what each pattern skips first.
	text := js_trim_start(cleaned)
	for d in DETECTORS {
		if matches(text, d) {
			return {d.type, d.mermaid_type}, true
		}
	}
	return {}, false
}

detect :: proc(cleaned: string) -> (type: Diagram_Type, ok: bool) {
	found := detect_diagram(cleaned) or_return
	return found.type, true
}

// Equal, with ASCII letters in either case: what the `i` flag does for an ASCII pattern (with
// no `u` flag, a character outside ASCII never matches an ASCII one).
ascii_equal_fold :: proc "contextless" (a, b: string) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		x, y := a[i], b[i]
		if x >= 'A' && x <= 'Z' {
			x += 32
		}
		if y >= 'A' && y <= 'Z' {
			y += 32
		}
		if x != y {
			return false
		}
	}
	return true
}
