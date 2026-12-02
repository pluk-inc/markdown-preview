// The model of each input of diagrams/block/testdata/model.json, compared with the one the
// upstream parses, or the error: the tree of blocks, the edges, the classes and the blocks by
// id. diagrams/block/testdata/make_model.mjs writes the file, and says how to run it. No
// upstream file.
package diagram

import "core:strings"
import "core:testing"
import block "diagrams/block"
import shared "shared"

@(private = "file")
BLOCK_MODEL_JSON :: #load("diagrams/block/testdata/model.json", string)

@(private = "file")
maybe_list :: proc(b: ^strings.Builder, name: string, list: []string) {
	if list == nil {
		maybe_string(b, name, nil)
	} else {
		strings_field(b, name, list)
	}
}

// The generator's `fields(b, BLOCK_FIELDS)`.
@(private = "file")
block_fields :: proc(b: ^strings.Builder, x: ^block.Block) {
	maybe_string(b, "id", x.id, true)
	maybe_string(b, "type", x.type)
	maybe_string(b, "label", x.label)
	maybe_number(b, "columns", x.columns)
	maybe_number(b, "widthInColumns", x.width_in_columns)
	maybe_number(b, "width", x.width)
	maybe_list(b, "directions", x.directions)
	maybe_list(b, "classes", x.classes == nil ? nil : x.classes[:])
	maybe_list(b, "styles", x.styles)
	color_index: Maybe(f64)
	if c, ok := x.color_index.?; ok {
		color_index = f64(c)
	}
	maybe_number(b, "colorIndex", color_index)
}

// A block and the blocks under it, with a stack, as the generator's `tree`.
@(private = "file")
block_tree :: proc(b: ^strings.Builder, root: ^block.Block) {
	Item :: struct {
		block: ^block.Block,
		at:    int,
	}
	stack := make([dynamic]Item)
	append(&stack, Item{root, 0})
	for len(stack) > 0 {
		top := &stack[len(stack) - 1]
		if top.at == 0 {
			strings.write_byte(b, '{')
			block_fields(b, top.block)
			key(b, "children")
			strings.write_byte(b, '[')
		}
		if top.at == len(top.block.children) {
			strings.write_string(b, "]}")
			pop(&stack)
			continue
		}
		if top.at > 0 {
			strings.write_byte(b, ',')
		}
		child := top.block.children[top.at]
		top.at += 1
		append(&stack, Item{child, 0})
	}
}

// The `dumpModel` of the block generator.
@(private = "file")
dump_block_model :: proc(db: ^block.Block_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	key(&b, "root")
	block_tree(&b, db.root)
	ids := make([dynamic]string)
	for x in db.blocks {
		append(&ids, x.id.? or_else "")
	}
	strings_field(&b, "blocks", ids[:])
	key(&b, "edges")
	strings.write_byte(&b, '[')
	for e, i in db.edges {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", e.id, true)
		maybe_string(&b, "start", e.start)
		maybe_string(&b, "end", e.end)
		maybe_string(&b, "label", e.label)
		maybe_string(&b, "type", e.type)
		maybe_string(&b, "thickness", e.thickness)
		maybe_string(&b, "pattern", e.pattern)
		maybe_list(&b, "directions", e.directions)
		maybe_string(&b, "arrowTypeEnd", e.arrow_type_end)
		maybe_string(&b, "arrowTypeStart", e.arrow_type_start)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for k, i in db.class_keys {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		c := db.classes[k]
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_string(&b, ",{")
		maybe_string(&b, "id", c.id, true)
		strings_field(&b, "styles", c.styles[:])
		strings_field(&b, "textStyles", c.text_styles[:])
		strings.write_string(&b, "}]")
	}
	strings.write_byte(&b, ']')
	key(&b, "byId")
	strings.write_byte(&b, '[')
	for k, i in db.by_id_keys {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_string(&b, ",{")
		block_fields(&b, db.by_id[k])
		strings.write_string(&b, "}]")
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump_block :: proc(source: string, _config: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_block_model((^block.Block_Db)(parsed.model))
}

@(test)
block_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, BLOCK_MODEL_JSON, dump_block)
}
