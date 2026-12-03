// Port of src/diagrams/git/db.ts.
package diagram_git

import "core:fmt"
import "core:strings"
import shared "../../shared"
import common "../common"
import layout "../../layout"

// export const commitType = { NORMAL: 0, REVERSE: 1, HIGHLIGHT: 2, MERGE: 3, CHERRY_PICK: 4 } as const;
NORMAL :: 0
REVERSE :: 1
HIGHLIGHT :: 2
MERGE :: 3
CHERRY_PICK :: 4

Git_Commit :: struct {
	id:          string,
	message:     string,
	seq:         int,
	type:        int,
	tags:        [dynamic]string,
	parents:     [dynamic]string,
	branch:      string,
	custom_type: Maybe(int),
	custom_id:   Maybe(bool),
}

Git_Model :: struct {
	title:          Maybe(string),
	acc_title:      Maybe(string),
	acc_descr:      Maybe(string),
	direction:      Git_Direction,
	// Keyed by commit id, in the order the ids first appeared (`commit_ids`).
	commits:        map[string]^Git_Commit,
	commit_ids:     [dynamic]string,
	// The id of each branch's latest commit, or nil while the branch has none, in the order
	// of `branch_names`.
	branches:       map[string]Maybe(string),
	branch_names:   [dynamic]string,
	// Branch names in drawing order: by `order`, then by creation.
	lanes:          []string,
	current_branch: string,
	head:           ^Git_Commit,
	warnings:       [dynamic]string,
}

Commit_Db :: struct {
	msg:  string,
	id:   Maybe(string),
	type: int,
	tags: Maybe([]string),
}

Branch_Db :: struct {
	name:  string,
	order: Maybe(f64),
}

Merge_Db :: struct {
	branch: string,
	id:     string,
	type:   Maybe(int),
	tags:   Maybe([]string),
}

Cherry_Pick_Db :: struct {
	id:        Maybe(string),
	target_id: string,
	parent:    Maybe(string),
	tags:      Maybe([]string),
}

// The calls Mermaid's gitGraphParser makes on its database, under the same names.
//
// The upstream builds the provider of closures in `buildGit`; the port's provider is that
// builder, and the procedures below take it.
@(private = "file")
fail :: proc(message: string) -> ^shared.Error {
	return shared.new_error(message, .Semantic, {type = "gitGraph"})
}

@(private = "file")
type_code :: proc(name: Commit_Type_Name) -> int {
	return name == .REVERSE ? REVERSE : name == .HIGHLIGHT ? HIGHLIGHT : NORMAL
}

populate :: proc(ast: ^Git_Graph_Ast, db: ^Builder) -> ^shared.Error {
	if dir, ok := ast.dir.?; ok {
		set_direction(db, dir)
	}
	for statement in ast.statements {
		parse_statement(statement, db) or_return
	}
	return nil
}

parse_statement :: proc(statement: Statement_Ast, db: ^Builder) -> ^shared.Error {
	switch s in statement {
	case Commit_Ast:
		type := NORMAL
		if t, ok := s.type.?; ok {
			type = type_code(t)
		}
		return commit(db, {id = s.id, msg = s.message.? or_else "", type = type, tags = s.tags[:]})
	case Branch_Ast:
		return branch(db, {name = s.name, order = s.order.? or_else 0})
	case Merge_Ast:
		type: Maybe(int)
		if t, ok := s.type.?; ok {
			type = type_code(t)
		}
		return merge(db, {branch = s.branch, id = s.id.? or_else "", type = type, tags = s.tags[:]})
	case Checkout_Ast:
		return checkout(db, s.branch)
	case Cherry_Picking_Ast:
		tags: Maybe([]string)
		if len(s.tags) != 0 {
			tags = s.tags[:]
		}
		return cherry_pick(db, {id = s.id, target_id = "", tags = tags, parent = s.parent})
	}
	return nil
}

// The state of the upstream's `buildGit` that its closures share.
Builder :: struct {
	commits:      map[string]^Git_Commit,
	commit_ids:   [dynamic]string,
	branches:     map[string]Maybe(string),
	branch_names: [dynamic]string,
	orders:       map[string]Maybe(f64),
	order_names:  [dynamic]string,
	warnings:     [dynamic]string,
	head:         ^Git_Commit,
	current:      string,
	direction:    Git_Direction,
	seq:          int,
}

// Mermaid appends seven random hex digits to the sequence number. These digits are derived
// from the sequence number instead, so the same text always gives the same ids.
@(private = "file")
next_id :: proc(b: ^Builder) -> string {
	// `salt` is a number that grows past 2^32; `Math.imul` reads it modulo 2^32.
	for salt := u32(b.seq + 1);; salt += 0x9e3779b1 {
		id := fmt.aprintf("%d-%s", b.seq, fmt.tprintf("%08x", salt * 0x9e3779b1)[:7])
		if id not_in b.commits {
			return id
		}
	}
}

@(private = "file")
add :: proc(b: ^Builder, commit: ^Git_Commit) {
	b.head = commit
	if commit.id not_in b.commits {
		append(&b.commit_ids, commit.id)
	}
	b.commits[commit.id] = commit
	set_branch(b, b.current, commit.id)
}

@(private = "file")
set_branch :: proc(b: ^Builder, name: string, id: Maybe(string)) {
	if name not_in b.branches {
		append(&b.branch_names, name)
	}
	b.branches[name] = id
}

set_direction :: proc(b: ^Builder, dir: Git_Direction) {
	b.direction = dir
}

commit :: proc(b: ^Builder, c: Commit_Db) -> ^shared.Error {
	commit := new(Git_Commit)
	id, has_id := c.id.?
	commit.id = has_id && id != "" ? id : next_id(b)
	commit.message = c.msg
	commit.seq = b.seq
	b.seq += 1
	commit.type = c.type
	if tags, ok := c.tags.?; ok {
		append(&commit.tags, ..tags)
	}
	if b.head != nil {
		append(&commit.parents, b.head.id)
	}
	commit.branch = b.current
	if commit.id in b.commits {
		append(&b.warnings, strings.concatenate({"Commit ID ", commit.id, " already exists"}))
	}
	add(b, commit)
	return nil
}

branch :: proc(b: ^Builder, br: Branch_Db) -> ^shared.Error {
	if br.name in b.branches {
		return fail(
			strings.concatenate(
				{
					`Trying to create an existing branch. (Help: Either use a new name if you want create a new branch or try using "checkout `,
					br.name,
					`")`,
				},
			),
		)
	}
	set_branch(b, br.name, b.head != nil ? Maybe(string)(b.head.id) : nil)
	if br.name not_in b.orders {
		append(&b.order_names, br.name)
	}
	b.orders[br.name] = br.order
	return checkout(b, br.name)
}

merge :: proc(b: ^Builder, m: Merge_Db) -> ^shared.Error {
	other := m.branch
	current_head := b.branches[b.current] or_else nil
	other_head := b.branches[other] or_else nil
	current_commit, other_commit: ^Git_Commit
	if id, ok := current_head.?; ok && id != "" {
		current_commit = b.commits[id] or_else nil
	}
	if id, ok := other_head.?; ok && id != "" {
		other_commit = b.commits[id] or_else nil
	}
	if current_commit != nil && other_commit != nil && current_commit.branch == other {
		return fail(strings.concatenate({"Cannot merge branch '", other, "' into itself."}))
	}
	if b.current == other {
		return fail(`Incorrect usage of "merge". Cannot merge a branch to itself`)
	}
	if current_commit == nil {
		return fail(strings.concatenate({`Incorrect usage of "merge". Current branch (`, b.current, ")has no commits"}))
	}
	if other not_in b.branches {
		return fail(strings.concatenate({`Incorrect usage of "merge". Branch to be merged (`, other, ") does not exist"}))
	}
	if other_commit == nil {
		return fail(strings.concatenate({`Incorrect usage of "merge". Branch to be merged (`, other, ") has no commits"}))
	}
	if current_commit == other_commit {
		return fail(`Incorrect usage of "merge". Both branches have same head`)
	}
	custom_id := m.id
	if custom_id != "" && custom_id in b.commits {
		return fail(
			strings.concatenate({`Incorrect usage of "merge". Commit with id:`, custom_id, " already exists, use different custom id"}),
		)
	}
	commit := new(Git_Commit)
	commit.id = custom_id != "" ? custom_id : next_id(b)
	commit.message = strings.concatenate({"merged branch ", other, " into ", b.current})
	commit.seq = b.seq
	b.seq += 1
	if b.head != nil {
		other_id, _ := other_head.?
		append(&commit.parents, b.head.id, other_id)
	}
	commit.branch = b.current
	commit.type = MERGE
	commit.custom_type = m.type
	commit.custom_id = custom_id != ""
	if tags, ok := m.tags.?; ok {
		append(&commit.tags, ..tags)
	}
	add(b, commit)
	return nil
}

cherry_pick :: proc(b: ^Builder, c: Cherry_Pick_Db) -> ^shared.Error {
	source: ^Git_Commit
	if id, ok := c.id.?; ok && id != "" {
		source = b.commits[id] or_else nil
	}
	if source == nil {
		return fail(`Incorrect usage of "cherryPick". Source commit id should exist and provided`)
	}
	parent := c.parent.? or_else ""
	if parent != "" {
		found := false
		for p in source.parents {
			if p == parent {
				found = true
				break
			}
		}
		if !found {
			return fail("Invalid operation: The specified parent commit is not an immediate parent of the cherry-picked commit.")
		}
	}
	if source.type == MERGE && parent == "" {
		return fail(
			"Incorrect usage of cherry-pick: If the source commit is a merge commit, an immediate parent commit must be specified.",
		)
	}
	if c.target_id != "" && c.target_id in b.commits {
		return nil
	}
	if source.branch == b.current {
		return fail(`Incorrect usage of "cherryPick". Source commit is already on current branch`)
	}
	current_head := b.branches[b.current] or_else nil
	head_id, has_head := current_head.?
	if !has_head || head_id == "" || head_id not_in b.commits {
		return fail(strings.concatenate({`Incorrect usage of "cherry-pick". Current branch (`, b.current, ")has no commits"}))
	}
	commit := new(Git_Commit)
	commit.id = next_id(b)
	commit.message = strings.concatenate({"cherry-picked ", source.message, " into ", b.current})
	commit.seq = b.seq
	b.seq += 1
	if b.head != nil {
		append(&commit.parents, b.head.id, source.id)
	}
	commit.branch = b.current
	commit.type = CHERRY_PICK
	if tags, ok := c.tags.?; ok {
		for tag in tags {
			if tag != "" {
				append(&commit.tags, tag)
			}
		}
	} else {
		// `${parent}` of an absent parent is "undefined".
		written := parent
		if _, given := c.parent.?; !given {
			written = "undefined"
		}
		append(&commit.tags, strings.concatenate({"cherry-pick:", source.id, source.type == MERGE ? strings.concatenate({"|parent:", written}) : ""}))
	}
	add(b, commit)
	return nil
}

checkout :: proc(b: ^Builder, branch: string) -> ^shared.Error {
	if branch not_in b.branches {
		return fail(strings.concatenate({`Trying to checkout branch which is not yet created. (Help try using "branch `, branch, `")`}))
	}
	b.current = branch
	id, _ := (b.branches[branch] or_else nil).?
	b.head = id != "" ? (b.commits[id] or_else nil) : nil
	return nil
}

@(private = "file")
Lane :: struct {
	name:  string,
	order: f64,
}

// The comparator of the branches: by their order, which can be NaN (a comparison that is not
// consistent), so the lanes are sorted as V8 sorts them (`layout.js_sort_v8`).
@(private = "file")
lane_compare :: proc(a, b: Lane, _: rawptr) -> f64 {
	return a.order - b.order
}

build_git :: proc(ast: ^Git_Graph_Ast, config: shared.Config, title: Maybe(string)) -> (model: ^Git_Model, err: ^shared.Error) {
	section, _ := shared.yaml_get(config, "gitGraph")
	git, _ := section.(^shared.Yaml_Object)
	main_name := "main"
	main_order: f64 = 0
	if git != nil {
		if v, ok := shared.yaml_get(git, "mainBranchName"); ok {
			if s, is_text := v.(string); is_text {
				main_name = s
			}
		}
		if v, ok := shared.yaml_get(git, "mainBranchOrder"); ok {
			if n, is_number := v.(f64); is_number {
				main_order = n
			}
		}
	}

	b := new(Builder)
	set_branch(b, main_name, nil)
	append(&b.order_names, main_name)
	b.orders[main_name] = main_order
	b.current = main_name
	b.direction = .LR

	populate(ast, b) or_return

	// A branch made without an order sorts by creation among those of order zero, as in Mermaid.
	lanes := make([]Lane, len(b.order_names))
	for name, i in b.order_names {
		order, ok := b.orders[name].?
		if !ok {
			order = shared.js_parse_float(fmt.tprintf("0.%d", i))
		}
		lanes[i] = {name, order}
	}
	layout.js_sort_v8(lanes, lane_compare, nil)
	names := make([]string, len(lanes))
	for lane, i in lanes {
		names[i] = lane.name
	}

	model = new(Git_Model)
	ast_title := ast.title.? or_else ""
	model.title = ast_title != "" ? ast_title : title
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(t)
	}
	if d, ok := ast.acc_descr.?; ok && d != "" {
		model.acc_descr = common.collapse_indents(d)
	}
	model.direction = b.direction
	model.commits = b.commits
	model.commit_ids = b.commit_ids
	model.branches = b.branches
	model.branch_names = b.branch_names
	model.lanes = names
	model.current_branch = b.current
	model.head = b.head
	model.warnings = b.warnings
	return model, nil
}
