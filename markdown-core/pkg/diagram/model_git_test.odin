// The model of each input of diagrams/git/testdata/model.json, compared with the one the
// upstream builds, or the error: the commits, the branches, the lanes and the rest.
// diagrams/git/testdata/make_model.mjs writes the file, and says how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import git "diagrams/git"
import shared "shared"

@(private = "file")
GIT_MODEL_JSON :: #load("diagrams/git/testdata/model.json", string)

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(m: ^git.Git_Model) -> string {
	DIRECTIONS := [git.Git_Direction]string {
		.LR = "LR",
		.TB = "TB",
		.BT = "BT",
	}
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	maybe_string(&b, "direction", DIRECTIONS[m.direction])
	key(&b, "commits")
	strings.write_byte(&b, '[')
	for id, i in m.commit_ids {
		c := m.commits[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "key", id, true)
		maybe_string(&b, "id", c.id)
		maybe_string(&b, "message", c.message)
		key(&b, "seq")
		strings.write_string(&b, shared.dump_value(f64(c.seq)))
		key(&b, "type")
		strings.write_string(&b, shared.dump_value(f64(c.type)))
		strings_field(&b, "tags", c.tags[:])
		strings_field(&b, "parents", c.parents[:])
		maybe_string(&b, "branch", c.branch)
		key(&b, "customType")
		if t, ok := c.custom_type.?; ok {
			strings.write_string(&b, shared.dump_value(f64(t)))
		} else {
			strings.write_string(&b, "undefined")
		}
		key(&b, "customId")
		if v, ok := c.custom_id.?; ok {
			strings.write_string(&b, v ? "true" : "false")
		} else {
			strings.write_string(&b, "undefined")
		}
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "branches")
	strings.write_byte(&b, '[')
	for name, i in m.branch_names {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(name))
		strings.write_byte(&b, ',')
		if id, ok := m.branches[name].?; ok {
			strings.write_string(&b, shared.json_quote(id))
		} else {
			strings.write_string(&b, "null")
		}
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	strings_field(&b, "lanes", m.lanes)
	maybe_string(&b, "currentBranch", m.current_branch)
	key(&b, "head")
	strings.write_string(&b, m.head == nil ? "null" : shared.json_quote(m.head.id))
	strings_field(&b, "warnings", m.warnings[:])
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a git graph, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^git.Git_Model)(parsed.model))
}

@(test)
git_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, GIT_MODEL_JSON, dump)
}
