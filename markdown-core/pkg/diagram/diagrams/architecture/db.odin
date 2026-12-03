// Port of src/diagrams/architecture/db.ts.
package diagram_architecture

import "core:strings"
import shared "../../shared"
import common "../common"

// The upstream's `ArchService` and `ArchJunction`, the two kinds of `ArchNode`, are one record:
// `junction` tells them apart (`type: 'service' | 'junction'`).
Arch_Node :: struct {
	id:        string,
	junction:  bool,
	icon:      Maybe(string),
	icon_text: Maybe(string),
	title:     Maybe(string),
	in_:        Maybe(string),
}

Arch_Group :: struct {
	id:    string,
	icon:  Maybe(string),
	title: Maybe(string),
	in_:    Maybe(string),
}

Arch_Edge :: struct {
	lhs_id:    string,
	lhs_dir:   Side,
	lhs_into:  bool,
	lhs_group: bool,
	rhs_id:    string,
	rhs_dir:   Side,
	rhs_into:  bool,
	rhs_group: bool,
	title:     Maybe(string),
}

Arch_Layout_Hint :: struct {
	direction: string, // 'row' | 'column'
	members:   []string,
}

@(private = "file")
fail :: proc(message: string) -> ^shared.Error {
	return shared.new_error(message, .Semantic, {type = "architecture"})
}

@(private = "file")
Registered :: enum u8 {
	Node,
	Group,
}

// The upstream's `ArchitectureDb`, which is the `ArchitectureModel`. A `Map` is a map and the
// list of its keys in the order they were added.
Architecture_Db :: struct {
	title:        Maybe(string),
	acc_title:    Maybe(string),
	acc_descr:    Maybe(string),
	nodes:        map[string]int,
	node_list:    [dynamic]Arch_Node,
	groups:       map[string]int,
	group_list:   [dynamic]Arch_Group,
	edges:        [dynamic]Arch_Edge,
	layout_hints: [dynamic]Arch_Layout_Hint,
	registered:   map[string]Registered,
}

architecture_db_make :: proc() -> ^Architecture_Db {
	db := new(Architecture_Db)
	db.nodes = make(map[string]int)
	db.node_list = make([dynamic]Arch_Node)
	db.groups = make(map[string]int)
	db.group_list = make([dynamic]Arch_Group)
	db.edges = make([dynamic]Arch_Edge)
	db.layout_hints = make([dynamic]Arch_Layout_Hint)
	db.registered = make(map[string]Registered)
	return db
}

@(private = "file")
REGISTERED_NAMES := [Registered]string {
	.Node  = "node",
	.Group = "group",
}

@(private = "file")
register :: proc(db: ^Architecture_Db, kind: string, id: string, parent: Maybe(string)) -> ^shared.Error {
	if was, ok := db.registered[id]; ok {
		return fail(strings.concatenate({"The ", kind, " id [", id, "] is already in use by another ", REGISTERED_NAMES[was]}))
	}
	if p, ok := parent.?; ok {
		if id == p {
			return fail(strings.concatenate({"The ", kind, " [", id, "] cannot be placed within itself"}))
		}
		got, has := db.registered[p]
		if !has {
			return fail(
				strings.concatenate(
					{"The ", kind, " [", id, "]'s parent does not exist. Please make sure the parent is created before this ", kind},
				),
			)
		}
		if got == .Node {
			return fail(strings.concatenate({"The ", kind, " [", id, "]'s parent is not a group"}))
		}
	}
	db.registered[id] = kind == "group" ? .Group : .Node
	return nil
}

// `map.set`: a key that is there keeps its place.
@(private = "file")
set_node :: proc(db: ^Architecture_Db, node: Arch_Node) {
	if i, ok := db.nodes[node.id]; ok {
		db.node_list[i] = node
		return
	}
	db.nodes[node.id] = len(db.node_list)
	append(&db.node_list, node)
}

add_service :: proc(db: ^Architecture_Db, s: Service_Ast) -> ^shared.Error {
	register(db, "service", s.id, s.in_) or_return
	set_node(db, {id = s.id, icon = s.icon, icon_text = s.icon_text, title = s.title, in_ = s.in_})
	return nil
}

add_junction :: proc(db: ^Architecture_Db, j: Junction_Ast) -> ^shared.Error {
	register(db, "junction", j.id, j.in_) or_return
	set_node(db, {id = j.id, junction = true, in_ = j.in_})
	return nil
}

add_group :: proc(db: ^Architecture_Db, g: Group_Ast) -> ^shared.Error {
	register(db, "group", g.id, g.in_) or_return
	group := Arch_Group{g.id, g.icon, g.title, g.in_}
	if i, ok := db.groups[g.id]; ok {
		db.group_list[i] = group
		return nil
	}
	db.groups[g.id] = len(db.group_list)
	append(&db.group_list, group)
	return nil
}

add_edge :: proc(db: ^Architecture_Db, e: Edge_Ast) -> ^shared.Error {
	Arch_End :: struct {
		side:    string,
		id:      string,
		crosses: bool,
	}
	ends := [2]Arch_End{{"left", e.lhs_id, e.lhs_group}, {"right", e.rhs_id, e.rhs_group}}
	for end in ends {
		if end.id not_in db.registered {
			return fail(
				strings.concatenate(
					{"The ", end.side, "-hand id [", end.id, "] does not yet exist. Please create the service/group before declaring an edge to it."},
				),
			)
		}
	}
	// Mermaid lets a group id through the check above and then fails with a TypeError.
	for end in ends {
		if end.id not_in db.nodes {
			return fail(strings.concatenate({"The ", end.side, "-hand id [", end.id, "] is a group. Add {group} to a service inside it instead."}))
		}
	}
	parent := db.node_list[db.nodes[e.lhs_id]].in_
	if p, ok := parent.?; ok {
		if q, has := db.node_list[db.nodes[e.rhs_id]].in_.?; has && p == q {
			for end in ends {
				if end.crosses {
					return fail(
						strings.concatenate(
							{
								"The ",
								end.side,
								"-hand id [",
								end.id,
								"] is modified to traverse the group boundary, but the edge does not pass through two groups.",
							},
						),
					)
				}
			}
		}
	}
	append(
		&db.edges,
		Arch_Edge {
			lhs_id = e.lhs_id,
			lhs_dir = e.lhs_dir,
			lhs_into = e.lhs_into,
			lhs_group = e.lhs_group,
			rhs_id = e.rhs_id,
			rhs_dir = e.rhs_dir,
			rhs_into = e.rhs_into,
			rhs_group = e.rhs_group,
			title = e.title,
		},
	)
	return nil
}

add_layout_hint :: proc(db: ^Architecture_Db, hint: Arch_Layout_Hint) -> ^shared.Error {
	if len(hint.members) < 2 {
		return fail(
			strings.concatenate({"An align directive requires at least two members; got ", shared.js_int(len(hint.members))}),
		)
	}
	seen := make(map[string]bool)
	for id in hint.members {
		if got, ok := db.registered[id]; !ok || got != .Node {
			return fail(strings.concatenate({"align ", hint.direction, " references [", id, "], which is not a service or junction"}))
		}
		if id in seen {
			return fail(strings.concatenate({"align ", hint.direction, " lists [", id, "] more than once"}))
		}
		seen[id] = true
	}
	append(&db.layout_hints, hint)
	return nil
}

// Mermaid's populateDb: every group, then services, junctions, edges, and alignments.
populate :: proc(ast: Architecture_Ast, db: ^Architecture_Db) -> ^shared.Error {
	if d, ok := ast.acc_descr.?; ok && d != "" {
		db.acc_descr = common.collapse_indents(d)
	}
	if t, ok := ast.acc_title.?; ok && t != "" {
		db.acc_title = shared.js_trim_start(t)
	}
	if t, ok := ast.title.?; ok && t != "" {
		db.title = t
	}
	for group in ast.groups {
		add_group(db, group) or_return
	}
	for service in ast.services {
		add_service(db, service) or_return
	}
	for junction in ast.junctions {
		add_junction(db, junction) or_return
	}
	for edge in ast.edges {
		add_edge(db, edge) or_return
	}
	for alignment in ast.alignments {
		members := make([]string, len(alignment.members))
		copy(members, alignment.members[:])
		add_layout_hint(db, {direction = alignment.direction, members = members}) or_return
	}
	return nil
}
