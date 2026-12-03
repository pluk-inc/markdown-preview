// Port of src/diagrams/requirement/db.ts.
package diagram_requirement

import "core:strings"
import shared "../../shared"
import common "../common"

Requirement_Type :: struct {
	REQUIREMENT:             string,
	FUNCTIONAL_REQUIREMENT:  string,
	INTERFACE_REQUIREMENT:   string,
	PERFORMANCE_REQUIREMENT: string,
	PHYSICAL_REQUIREMENT:    string,
	DESIGN_CONSTRAINT:       string,
}

REQUIREMENT_TYPE :: Requirement_Type {
	REQUIREMENT             = "Requirement",
	FUNCTIONAL_REQUIREMENT  = "Functional Requirement",
	INTERFACE_REQUIREMENT   = "Interface Requirement",
	PERFORMANCE_REQUIREMENT = "Performance Requirement",
	PHYSICAL_REQUIREMENT    = "Physical Requirement",
	DESIGN_CONSTRAINT       = "Design Constraint",
}

Risk_Level :: struct {
	LOW_RISK, MED_RISK, HIGH_RISK: string,
}

RISK_LEVEL :: Risk_Level {
	LOW_RISK  = "Low",
	MED_RISK  = "Medium",
	HIGH_RISK = "High",
}

Verify_Type :: struct {
	VERIFY_ANALYSIS, VERIFY_DEMONSTRATION, VERIFY_INSPECTION, VERIFY_TEST: string,
}

VERIFY_TYPE :: Verify_Type {
	VERIFY_ANALYSIS      = "Analysis",
	VERIFY_DEMONSTRATION = "Demonstration",
	VERIFY_INSPECTION    = "Inspection",
	VERIFY_TEST          = "Test",
}

Relationships_Names :: struct {
	CONTAINS, COPIES, DERIVES, SATISFIES, VERIFIES, REFINES, TRACES: string,
}

RELATIONSHIPS :: Relationships_Names {
	CONTAINS  = "contains",
	COPIES    = "copies",
	DERIVES   = "derives",
	SATISFIES = "satisfies",
	VERIFIES  = "verifies",
	REFINES   = "refines",
	TRACES    = "traces",
}

// Applying a class copies its declarations onto each node, so a short text can ask for
// hundreds of millions of copies. Past this many the diagram is refused.
@(private = "file")
MAX_STYLE_COPIES :: 1_000_000

// The port's own limits, for the work that the upstream does not count: a class name is stored
// for each pair of a node and a name, a definition for each of its names, and each definition
// looks through the class names of every node. No diagram that a person writes comes near them.
@(private = "file")
MAX_CLASS_STORES :: 1_000_000
@(private = "file")
MAX_CLASS_CHECKS :: 50_000_000

@(private = "file")
too_many_styles :: proc() -> ^shared.Error {
	return shared.new_error("Requirement diagram applies too many style declarations.", .Limit, {type = "requirement"})
}

@(private = "file")
count_stores :: proc(db: ^Requirement_Db, count: int) -> ^shared.Error {
	db.class_stores += count
	return db.class_stores > MAX_CLASS_STORES ? too_many_styles() : nil
}

@(private = "file")
count_checks :: proc(db: ^Requirement_Db, count: int) -> ^shared.Error {
	db.class_checks += count
	return db.class_checks > MAX_CLASS_CHECKS ? too_many_styles() : nil
}

Requirement_Db :: struct {
	using model:       Requirement_Model,
	// The grammar reports a body's fields before the requirement or element they belong to.
	new_id:            string,
	new_text:          string,
	new_risk:          string,
	new_verify_method: string,
	new_element_type:  string,
	new_doc_ref:       string,
	style_copies:      int,
	class_stores:      int,
	class_checks:      int,
}

requirement_db_make :: proc() -> ^Requirement_Db {
	db := new(Requirement_Db)
	db.direction = "TB"
	db.requirements = make(map[string]^Requirement)
	db.requirement_keys = make([dynamic]string)
	db.elements = make(map[string]^Requirement_Element)
	db.element_keys = make([dynamic]string)
	db.relations = make([dynamic]Relation)
	db.classes = make(map[string]^Requirement_Class)
	db.class_keys = make([dynamic]string)
	return db
}

@(private = "file")
copy_styles :: proc(db: ^Requirement_Db, target: ^[dynamic]string, styles: []string) -> ^shared.Error {
	db.style_copies += len(styles)
	if db.style_copies > MAX_STYLE_COPIES {
		return too_many_styles()
	}
	append(target, ..styles)
	return nil
}

set_direction :: proc(db: ^Requirement_Db, dir: string) {
	db.direction = dir
}

@(private = "file")
default_classes :: proc() -> [dynamic]string {
	classes := make([dynamic]string, 0, 1)
	append(&classes, "default")
	return classes
}

add_requirement :: proc(db: ^Requirement_Db, name: string, type: string) -> ^Requirement {
	requirement, found := db.requirements[name]
	if !found {
		requirement = new(Requirement)
		requirement^ = {
			name           = name,
			type           = type,
			requirement_id = db.new_id,
			text           = db.new_text,
			risk           = db.new_risk,
			verify_method  = db.new_verify_method,
			css_styles     = make([dynamic]string),
			classes        = default_classes(),
		}
		db.requirements[name] = requirement
		append(&db.requirement_keys, name)
	}
	db.new_id, db.new_text, db.new_risk, db.new_verify_method = "", "", "", ""
	return requirement
}

set_new_req_id :: proc(db: ^Requirement_Db, id: string) {
	db.new_id = id
}

set_new_req_text :: proc(db: ^Requirement_Db, text: string) {
	db.new_text = text
}

set_new_req_risk :: proc(db: ^Requirement_Db, risk: string) {
	db.new_risk = risk
}

set_new_req_verify_method :: proc(db: ^Requirement_Db, verify_method: string) {
	db.new_verify_method = verify_method
}

add_element :: proc(db: ^Requirement_Db, name: string) -> ^Requirement_Element {
	element, found := db.elements[name]
	if !found {
		element = new(Requirement_Element)
		element^ = {
			name       = name,
			type       = db.new_element_type,
			doc_ref    = db.new_doc_ref,
			css_styles = make([dynamic]string),
			classes    = default_classes(),
		}
		db.elements[name] = element
		append(&db.element_keys, name)
	}
	db.new_element_type, db.new_doc_ref = "", ""
	return element
}

set_new_element_type :: proc(db: ^Requirement_Db, type: string) {
	db.new_element_type = type
}

set_new_element_doc_ref :: proc(db: ^Requirement_Db, doc_ref: string) {
	db.new_doc_ref = doc_ref
}

add_relationship :: proc(db: ^Requirement_Db, type: string, src: string, dst: string) {
	append(&db.relations, Relation{type, src, dst})
}

// The upstream's `Requirement | RequirementElement`: the styles and the classes of either.
@(private = "file")
Node_Ref :: struct {
	css_styles: ^[dynamic]string,
	classes:    ^[dynamic]string,
}

@(private = "file")
node :: proc(db: ^Requirement_Db, id: string) -> (Node_Ref, bool) {
	if r, ok := db.requirements[id]; ok {
		return {&r.css_styles, &r.classes}, true
	}
	if e, ok := db.elements[id]; ok {
		return {&e.css_styles, &e.classes}, true
	}
	return {}, false
}

set_css_style :: proc(db: ^Requirement_Db, ids: []string, styles: []string) -> ^shared.Error {
	for id in ids {
		n, found := node(db, id)
		// Mermaid stops at the first unknown id, leaving the rest of the list unstyled.
		if styles == nil || !found {
			return nil
		}
		for s in styles {
			if strings.contains(s, ",") {
				copy_styles(db, n.css_styles, strings.split(s, ",")) or_return
			} else {
				copy_styles(db, n.css_styles, {s}) or_return
			}
		}
	}
	return nil
}

set_class :: proc(db: ^Requirement_Db, ids: []string, class_names: []string) -> ^shared.Error {
	for id in ids {
		n, found := node(db, id)
		if !found {
			continue
		}
		count_stores(db, len(class_names)) or_return
		for name in class_names {
			append(n.classes, name)
			if c, ok := db.classes[name]; ok {
				copy_styles(db, n.css_styles, c.styles[:]) or_return
			}
		}
	}
	return nil
}

@(private = "file")
includes :: proc(list: []string, s: string) -> bool {
	for x in list {
		if x == s {
			return true
		}
	}
	return false
}

define_class :: proc(db: ^Requirement_Db, ids: []string, style: []string) -> ^shared.Error {
	for id in ids {
		style_class, found := db.classes[id]
		if !found {
			style_class = new(Requirement_Class)
			style_class^ = {id, make([dynamic]string), make([dynamic]string)}
			db.classes[id] = style_class
			append(&db.class_keys, id)
		}
		count_stores(db, len(style)) or_return
		for s in style {
			if strings.contains(s, "color") {
				// `s.replace('fill', 'bgFill')`: the first one.
				replaced, _ := strings.replace(s, "fill", "bgFill", 1)
				append(&style_class.text_styles, replaced)
			}
			append(&style_class.styles, s)
		}
		split := make([dynamic]string)
		for s in style {
			append(&split, ..strings.split(s, ","))
		}
		for key in db.requirement_keys {
			requirement := db.requirements[key]
			count_checks(db, len(requirement.classes)) or_return
			if includes(requirement.classes[:], id) {
				copy_styles(db, &requirement.css_styles, split[:]) or_return
			}
		}
		for key in db.element_keys {
			element := db.elements[key]
			count_checks(db, len(element.classes)) or_return
			if includes(element.classes[:], id) {
				copy_styles(db, &element.css_styles, split[:]) or_return
			}
		}
	}
	return nil
}

// `text.replace(/^\s+/g, '')`.
set_acc_title :: proc(db: ^Requirement_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Requirement_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}
