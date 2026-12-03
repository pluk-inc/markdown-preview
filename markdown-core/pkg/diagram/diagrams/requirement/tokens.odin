// Port of src/diagrams/requirement/tokens.ts.
package diagram_requirement

T :: enum u8 {
	END,
	ERROR,
	title,
	acc_title,
	acc_title_value,
	acc_descr,
	acc_descr_value,
	acc_descr_multiline_value,
	direction_tb,
	direction_bt,
	direction_rl,
	direction_lr,
	NEWLINE,
	EOF,
	RD,
	STRUCT_START,
	STRUCT_STOP,
	STYLE_SEPARATOR,
	COLONSEP,
	ID,
	TEXT,
	RISK,
	VERIFYMTHD,
	REQUIREMENT,
	FUNCTIONAL_REQUIREMENT,
	INTERFACE_REQUIREMENT,
	PERFORMANCE_REQUIREMENT,
	PHYSICAL_REQUIREMENT,
	DESIGN_CONSTRAINT,
	LOW_RISK,
	MED_RISK,
	HIGH_RISK,
	VERIFY_ANALYSIS,
	VERIFY_DEMONSTRATION,
	VERIFY_INSPECTION,
	VERIFY_TEST,
	ELEMENT,
	CONTAINS,
	COPIES,
	DERIVES,
	SATISFIES,
	VERIFIES,
	REFINES,
	TRACES,
	TYPE,
	DOCREF,
	STYLE,
	CLASSDEF,
	CLASS,
	ALPHA,
	COLON,
	SEMICOLON,
	PERCENT,
	MINUS,
	BRKT,
	END_ARROW_L,
	END_ARROW_R,
	LINE,
	qString,
	unqString,
	COMMA,
}

TOKEN_NAMES := [T]string {
	.END                       = "$end",
	.ERROR                     = "INVALID",
	.title                     = "title",
	.acc_title                 = "acc_title",
	.acc_title_value           = "acc_title_value",
	.acc_descr                 = "acc_descr",
	.acc_descr_value           = "acc_descr_value",
	.acc_descr_multiline_value = "acc_descr_multiline_value",
	.direction_tb              = "direction_tb",
	.direction_bt              = "direction_bt",
	.direction_rl              = "direction_rl",
	.direction_lr              = "direction_lr",
	.NEWLINE                   = "NEWLINE",
	.EOF                       = "EOF",
	.RD                        = "RD",
	.STRUCT_START              = "STRUCT_START",
	.STRUCT_STOP               = "STRUCT_STOP",
	.STYLE_SEPARATOR           = "STYLE_SEPARATOR",
	.COLONSEP                  = "COLONSEP",
	.ID                        = "ID",
	.TEXT                      = "TEXT",
	.RISK                      = "RISK",
	.VERIFYMTHD                = "VERIFYMTHD",
	.REQUIREMENT               = "REQUIREMENT",
	.FUNCTIONAL_REQUIREMENT    = "FUNCTIONAL_REQUIREMENT",
	.INTERFACE_REQUIREMENT     = "INTERFACE_REQUIREMENT",
	.PERFORMANCE_REQUIREMENT   = "PERFORMANCE_REQUIREMENT",
	.PHYSICAL_REQUIREMENT      = "PHYSICAL_REQUIREMENT",
	.DESIGN_CONSTRAINT         = "DESIGN_CONSTRAINT",
	.LOW_RISK                  = "LOW_RISK",
	.MED_RISK                  = "MED_RISK",
	.HIGH_RISK                 = "HIGH_RISK",
	.VERIFY_ANALYSIS           = "VERIFY_ANALYSIS",
	.VERIFY_DEMONSTRATION      = "VERIFY_DEMONSTRATION",
	.VERIFY_INSPECTION         = "VERIFY_INSPECTION",
	.VERIFY_TEST               = "VERIFY_TEST",
	.ELEMENT                   = "ELEMENT",
	.CONTAINS                  = "CONTAINS",
	.COPIES                    = "COPIES",
	.DERIVES                   = "DERIVES",
	.SATISFIES                 = "SATISFIES",
	.VERIFIES                  = "VERIFIES",
	.REFINES                   = "REFINES",
	.TRACES                    = "TRACES",
	.TYPE                      = "TYPE",
	.DOCREF                    = "DOCREF",
	.STYLE                     = "STYLE",
	.CLASSDEF                  = "CLASSDEF",
	.CLASS                     = "CLASS",
	.ALPHA                     = "ALPHA",
	.COLON                     = "COLON",
	.SEMICOLON                 = "SEMICOLON",
	.PERCENT                   = "PERCENT",
	.MINUS                     = "MINUS",
	.BRKT                      = "BRKT",
	.END_ARROW_L               = "END_ARROW_L",
	.END_ARROW_R               = "END_ARROW_R",
	.LINE                      = "LINE",
	.qString                   = "qString",
	.unqString                 = "unqString",
	.COMMA                     = "COMMA",
}

// Every keyword is matched without regard to case and must end at a word boundary.
// The upstream's `Map`: the keyword in lower case, or false.
keyword :: proc(lower: string) -> (T, bool) {
	switch lower {
	case "requirementdiagram":
		return .RD, true
	case "id":
		return .ID, true
	case "text":
		return .TEXT, true
	case "risk":
		return .RISK, true
	case "verifymethod":
		return .VERIFYMTHD, true
	case "requirement":
		return .REQUIREMENT, true
	case "functionalrequirement":
		return .FUNCTIONAL_REQUIREMENT, true
	case "interfacerequirement":
		return .INTERFACE_REQUIREMENT, true
	case "performancerequirement":
		return .PERFORMANCE_REQUIREMENT, true
	case "physicalrequirement":
		return .PHYSICAL_REQUIREMENT, true
	case "designconstraint":
		return .DESIGN_CONSTRAINT, true
	case "low":
		return .LOW_RISK, true
	case "medium":
		return .MED_RISK, true
	case "high":
		return .HIGH_RISK, true
	case "analysis":
		return .VERIFY_ANALYSIS, true
	case "demonstration":
		return .VERIFY_DEMONSTRATION, true
	case "inspection":
		return .VERIFY_INSPECTION, true
	case "test":
		return .VERIFY_TEST, true
	case "element":
		return .ELEMENT, true
	case "contains":
		return .CONTAINS, true
	case "copies":
		return .COPIES, true
	case "derives":
		return .DERIVES, true
	case "satisfies":
		return .SATISFIES, true
	case "verifies":
		return .VERIFIES, true
	case "refines":
		return .REFINES, true
	case "traces":
		return .TRACES, true
	case "type":
		return .TYPE, true
	case "docref":
		return .DOCREF, true
	case "style":
		return .STYLE, true
	case "classdef":
		return .CLASSDEF, true
	case "class":
		return .CLASS, true
	}
	return .END, false
}
