package document

import "../base"
import "core:strings"

Release_Role :: enum u8 {
	None,
	Group,
	Date,
	Title,
	Version,
	Intro,
	Items,
	Highlight,
	Thanks,
}

@(private)
HIGHLIGHT_CLASS :: "mdp-rn-highlight"

@(private)
SHIPPED_CLASS :: "mdp-rn-shipped"

is_table :: proc(b: ^Block) -> bool {
	return b.kind == .Table && b.release == .None
}

release_grid :: proc(b: ^Block) -> bool {
	return b.release == .Items || b.release == .Highlight
}

release_shape :: proc(doc: ^Document) {
	if doc.count == 0 || len(doc.notes.notes) > 0 {
		return
	}
	blocks := make([dynamic]Block, 0, doc.count)
	defer delete(blocks)
	for part in doc.parts {
		for &b in part_blocks(part) {
			move_block(&b, part.source)
			append(&blocks, b)
		}
		free(part)
	}
	clear(&doc.parts)
	clear(&doc.starts)
	doc.count = 0

	role := Release_Role.None
	for at := 0; at < len(blocks); {
		if blocks[at].list_depth > 0 {
			at = release_items(doc, blocks[:], at)
			role = .Items
			continue
		}
		b := &blocks[at]
		at += 1
		role = release_role(b, role, at < len(blocks) ? &blocks[at] : nil)
		b.release = role
		b.empties = 0
		append_block(doc, b^)
	}
	anchor(doc, 0, len(doc.parts) - 1)
}

@(private = "file")
release_role :: proc(b: ^Block, before: Release_Role, next: ^Block) -> Release_Role {
	#partial switch b.kind {
	case .Heading:
		return b.level < 3 ? .Group : .Title
	case .Paragraph:
		if next != nil && next.kind == .Heading && next.level == 3 {
			return .Date
		}
		#partial switch before {
		case .Title:
			return .Version
		case .Version:
			return .Intro
		case .Items:
			return .Thanks
		}
	}
	return .None
}

@(private = "file")
release_items :: proc(doc: ^Document, blocks: []Block, first: int) -> (end: int) {
	end = first
	for end < len(blocks) && blocks[end].list_depth > 0 {
		end += 1
	}
	list_end := blocks[end - 1].source + int(blocks[end - 1].lines)
	cells: [dynamic]Text
	defer delete(cells)
	source, pictured, grid := blocks[first].source, false, Release_Role.None
	flush :: proc(doc: ^Document, cells: ^[dynamic]Text, role: Release_Role, source, end: int, pictured: bool) {
		if len(cells) == 0 {
			return
		}
		b := Block {
			shape = {kind = .Table, columns = 1},
			release = role,
			pictured = pictured,
			two_shapes = true,
			source = source,
			lines = u32(end - source),
		}
		b.cells = make([]Text, len(cells))
		copy(b.cells, cells[:])
		b.aligns = make([]base.Align, 1)
		append_block(doc, b)
		clear(cells)
	}
	for at := first; at < end; {
		item := at
		at += 1
		for at < end && !(blocks[at].list_depth == 1 && blocks[at].marker != .None) {
			at += 1
		}
		stop := at < len(blocks) ? blocks[at].source : len(doc.source)
		role := Release_Role.Items
		if strings.contains(string(doc.source[blocks[item].source:stop]), HIGHLIGHT_CLASS) {
			role = .Highlight
		}
		if role != grid || role == .Highlight {
			flush(doc, &cells, grid, source, blocks[item].source, pictured)
			source, pictured, grid = blocks[item].source, false, role
		}
		for &b in blocks[item:at] {
			pictured ||= b.pictured
		}
		append(&cells, texts_joined(doc.source[:], blocks[item:at]))
	}
	flush(doc, &cells, grid, source, list_end, pictured)
	return
}

@(private = "file")
texts_joined :: proc(source: []u8, blocks: []Block) -> Text {
	joined: Builder
	defer builder_destroy(&joined)
	for &b in blocks {
		shipped := strings.contains(string(source[b.source:][:b.lines]), SHIPPED_CLASS)
		for t in block_texts(&b) {
			if len(t.bytes) == 0 {
				continue
			}
			if len(joined.bytes) > 0 {
				append(&joined.bytes, '\n')
				append(&joined.spans, Span{start = len(joined.bytes) - 1, end = len(joined.bytes)})
			}
			base := len(joined.bytes)
			append(&joined.bytes, ..t.bytes)
			for span in t.spans {
				moved := span
				moved.start += base
				moved.end += base
				if shipped && is_object(span) {
					moved.style += {.Shipped}
				}
				append(&joined.spans, moved)
			}
		}
		block_destroy(&b)
	}
	return text_make(&joined)
}
