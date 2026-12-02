// Port of src/diagrams/flowchart/shapes.ts.
package diagram_flowchart

// Mermaid's documented shape names: the short name first, then its aliases.
@(private = "file")
SHAPES := [][]string {
	{"rect", "proc", "process", "rectangle", "squareRect"},
	{"rounded", "event", "roundedRect"},
	{"stadium", "terminal", "pill"},
	{"fr-rect", "subprocess", "subproc", "framed-rectangle", "subroutine"},
	{"cyl", "db", "database", "cylinder"},
	{"datastore", "data-store"},
	{"folder", "directory"},
	{"bucket"},
	{"console"},
	{"browser"},
	{"person"},
	{"circle", "circ"},
	{"bang"},
	{"cloud"},
	{"diam", "decision", "diamond", "question"},
	{"hex", "hexagon", "prepare"},
	{"lean-r", "lean-right", "in-out", "lean_right"},
	{"lean-l", "lean-left", "out-in", "lean_left"},
	{"trap-b", "priority", "trapezoid-bottom", "trapezoid"},
	{"trap-t", "manual", "trapezoid-top", "inv-trapezoid", "inv_trapezoid"},
	{"dbl-circ", "double-circle", "doublecircle"},
	{"text"},
	{"notch-rect", "card", "notched-rectangle"},
	{"lin-rect", "lined-rectangle", "lined-process", "lin-proc", "shaded-process"},
	{"sm-circ", "start", "small-circle", "stateStart"},
	{"fr-circ", "stop", "framed-circle", "stateEnd"},
	{"fork", "join", "forkJoin"},
	{"hourglass", "collate"},
	{"brace", "comment", "brace-l"},
	{"brace-r"},
	{"braces"},
	{"bolt", "com-link", "lightning-bolt"},
	{"doc", "document"},
	{"delay", "half-rounded-rectangle"},
	{"h-cyl", "das", "horizontal-cylinder"},
	{"lin-cyl", "disk", "lined-cylinder"},
	{"curv-trap", "curved-trapezoid", "display"},
	{"div-rect", "div-proc", "divided-rectangle", "divided-process"},
	{"tri", "extract", "triangle"},
	{"win-pane", "internal-storage", "window-pane"},
	{"f-circ", "junction", "filled-circle"},
	{"notch-pent", "loop-limit", "notched-pentagon"},
	{"flip-tri", "manual-file", "flipped-triangle"},
	{"sl-rect", "manual-input", "sloped-rectangle"},
	{"docs", "documents", "st-doc", "stacked-document"},
	{"st-rect", "procs", "processes", "stacked-rectangle"},
	{"bow-rect", "stored-data", "bow-tie-rectangle"},
	{"cross-circ", "summary", "crossed-circle"},
	{"tag-doc", "tagged-document"},
	{"tag-rect", "tagged-rectangle", "tag-proc", "tagged-process"},
	{"flag", "paper-tape"},
	{"odd", "rect_left_inv_arrow"},
	{"lin-doc", "lined-document"},
}

// Shapes Mermaid accepts by name without documenting them.
@(private = "file")
INTERNAL := []string {
	"state",
	"choice",
	"note",
	"composite",
	"rectWithTitle",
	"labelRect",
	"block_arrow",
	"collapsedGroup",
	"iconSquare",
	"iconCircle",
	"icon",
	"iconRounded",
	"imageSquare",
	"anchor",
	"kanbanItem",
	"mindmapCircle",
	"defaultMindmapNode",
	"classBox",
	"erBox",
	"requirementBox",
	"usecaseActor",
	"usecaseActorHollow",
	"usecaseActorAwesome",
	"usecaseActorIcon",
	"usecaseBusiness",
	"usecaseEllipse",
	"usecaseJsonTable",
}

// Shapes produced by the bracket syntax, mapped to their documented names.
@(private = "file")
SYNTAX := [][2]string {
	{"square", "rect"},
	{"round", "rounded"},
	{"ellipse", "ellipse"},
	{"hexagon", "hex"},
	{"diamond", "diam"},
}

// The upstream builds a map of each name to its short name. No name is in two places, and
// the lists are short: the port looks the name up in them.
@(private = "file")
canonical :: proc(name: string) -> (string, bool) {
	for names in SHAPES {
		for n in names {
			if n == name {
				return names[0], true
			}
		}
	}
	for n in INTERNAL {
		if n == name {
			return n, true
		}
	}
	return "", false
}

is_valid_shape :: proc(name: string) -> bool {
	_, ok := canonical(name)
	return ok
}

canonical_shape :: proc(name: Maybe(string)) -> string {
	name, ok := name.?
	if !ok {
		return "rect"
	}
	for s in SYNTAX {
		if s[0] == name {
			return s[1]
		}
	}
	return canonical(name) or_else "rect"
}
