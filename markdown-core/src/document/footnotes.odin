package document

import "core:strings"

// The footnotes of a document: the references in its text and the texts
// that they refer to. The parser reads them (`MD_FLAG_FOOTNOTES`, with the
// definitions in their place: pkg/md4c/README.md), so what is code, raw
// HTML, or the target of a link is the parser's to say, one time:
//
// - A reference is "[^label]" in the text, when a definition has the
//   label. The label has no space and no bracket; a footnote shows as a
//   number in each case.
// - A definition is a line "[^label]: text", with no more than three
//   spaces before it. It is a block with blocks in it, as a list item
//   is: its text goes on in the lines after it that are indented by
//   `FOOTNOTE_INDENT` columns more than its mark, also after an empty
//   line, and in a line with no indent that goes on in its paragraph.
// - An inline footnote is "^[text]" in the text: a reference with its
//   text in it.
// - The footnotes have their numbers in the order of their first
//   reference. A reference with no definition is text, the text of a
//   definition has no footnote in it, and a definition that no reference
//   has is a definition with no number (its number is 0): its text
//   shows in its place, with no mark. The last definition of a label is
//   the one of its references.

FOOTNOTE_INDENT :: 2

Footnote :: struct {
	number:    int, // from 1; 0 for a definition with no reference
	inline:    bool,
	// A definition: the start of its line, where its "[" is (`mark`), and
	// where its text starts in that line. An inline footnote: the "^[" to
	// the "]" (`start`, `end`), and its text after "^[".
	start, end: int,
	content:   int,
	mark:      int,
}

Footnote_Reference :: struct {
	start, end: int, // of "[^label]", or of "^[text]"
	note:       int, // in the footnotes; -1 among the ones of a piece, for a definition that is not in the piece
	ordinal:    int, // from 1: which reference of its footnote it is
	number:     int, // of its footnote
}

// The footnotes of a document: each parse of all of its source reads
// them, and each change of a piece moves them (`notes_commit`).
Footnotes :: struct {
	notes:      []Footnote, // the definitions in the order of the source, then the inline ones in that order
	references: []Footnote_Reference, // in the order of the source
}

// What a parse found of footnotes, in the order of the source. The
// parser gives a definition when it comes to its block, and a reference
// when it comes to it in a text.
@(private)
Found_Notes :: struct {
	definitions: [dynamic]Found_Definition,
	references:  [dynamic]Found_Reference,
}

@(private)
Found_Definition :: struct {
	key:            string, // of its label (`footnote_key`); memory of the parse
	start, mark:    int,
	content:        int,
	block:          int, // its first block; -1 before it has one
}

@(private)
Found_Reference :: struct {
	start, end: int,
	key:        string, // of its label; "" for an inline footnote
	number:     int, // that the text shows for it
}

@(private)
found_destroy :: proc(found: ^Found_Notes) {
	for definition in found.definitions {
		delete(definition.key)
	}
	for reference in found.references {
		delete(reference.key)
	}
	delete(found.definitions)
	delete(found.references)
	found^ = {}
}

// The footnotes of a parse of all of a source, for the document: each
// definition, each inline footnote, and each reference with the footnote
// that it is of. The numbers of the references are the ones that the
// parse gave them, in the order of their first one. The blocks of the
// definitions get their numbers, and the document the labels.
@(private)
found_keep :: proc(doc: ^Document, found: ^Found_Notes) {
	notes := make([dynamic]Footnote, 0, len(found.definitions))
	references := make([dynamic]Footnote_Reference, 0, len(found.references))
	for definition, n in found.definitions {
		append(&notes, Footnote{start = definition.start, mark = definition.mark, content = definition.content})
		// The last definition of a label is the one of its references.
		// The map keeps the string of a label that is new to it.
		if definition.key in doc.note_keys {
			doc.note_keys[definition.key] = n
		} else {
			doc.note_keys[strings.clone(definition.key)] = n
		}
	}
	ordinals := make([dynamic]int, len(notes))
	defer delete(ordinals)
	for reference in found.references {
		note: int
		if reference.key == "" {
			note = len(notes)
			append(&notes, Footnote{inline = true, start = reference.start, end = reference.end, content = reference.start + 2})
			append(&ordinals, 0)
		} else {
			// The parser says that a definition has the label.
			note = doc.note_keys[reference.key] or_continue
		}
		notes[note].number = reference.number
		ordinals[note] += 1
		append(&references, Footnote_Reference{reference.start, reference.end, note, ordinals[note], reference.number})
	}
	for definition, n in found.definitions {
		if definition.block >= 0 && definition.block < doc.count {
			block_at(doc, definition.block).number = notes[n].number
		}
	}
	doc.notes = {notes[:], references[:]}
}

// For a parse of a piece of the source of a document: the footnotes that
// the piece had in the document, which the piece must have again, in
// their order. Then no number of the document changes with the piece,
// and the parse gives each reference the number that the one at its
// place had. With other footnotes, a parse of all of the source is right.
Piece_Notes :: struct {
	doc:    ^Document,
	d0, d1: int, // the definitions of the piece, among the notes of the document
	r0, r1: int, // its references
}

// The footnotes that a piece of the source of a document has now:
// `old_start` to `old_end` is where it is in the source of the document.
piece_notes :: proc(doc: ^Document, old_start, old_end: int) -> Piece_Notes {
	definitions := doc.notes.notes[:definition_count(doc.notes.notes)]
	return {
		doc,
		definition_from(definitions, old_start),
		definition_from(definitions, old_end),
		reference_from(doc.notes.references, old_start),
		reference_from(doc.notes.references, old_end),
	}
}

// True when a parse of a piece found the footnotes that the piece had:
// the same definitions, and the same references in the same order. The
// result has them with the offsets of the parse, for `notes_commit`: the
// definitions, and the references. The memory is of `allocator`.
@(private)
piece_same :: proc(piece: Piece_Notes, found: ^Found_Notes, allocator := context.allocator) -> (now: Footnotes, ok: bool) {
	doc := piece.doc
	old := doc.notes
	if len(found.definitions) != piece.d1 - piece.d0 || len(found.references) != piece.r1 - piece.r0 {
		return
	}
	for definition, n in found.definitions {
		if (doc.note_keys[definition.key] or_return) != piece.d0 + n {
			return
		}
	}
	for reference, n in found.references {
		was := old.references[piece.r0 + n]
		if reference.key == "" {
			if !old.notes[was.note].inline {
				return
			}
		} else if old.notes[was.note].inline || (doc.note_keys[reference.key] or_return) != was.note {
			return
		}
	}
	notes := make([]Footnote, len(found.definitions), allocator)
	references := make([]Footnote_Reference, len(found.references), allocator)
	for definition, n in found.definitions {
		notes[n] = {number = old.notes[piece.d0 + n].number, start = definition.start, mark = definition.mark, content = definition.content}
	}
	for reference, n in found.references {
		was := old.references[piece.r0 + n]
		in_piece := was.note >= piece.d0 && was.note < piece.d1
		references[n] = {reference.start, reference.end, in_piece ? was.note - piece.d0 : -1, was.ordinal, was.number}
	}
	return {notes, references}, true
}

@(private)
notes_destroy :: proc(notes: ^Footnotes) {
	delete(notes.notes)
	delete(notes.references)
	notes^ = {}
}

@(private)
note_keys_destroy :: proc(doc: ^Document) {
	for key in doc.note_keys {
		delete(key)
	}
	delete(doc.note_keys)
	doc.note_keys = nil
}

// How many of the footnotes of a document are definitions: they are the
// first of them, in the order of the source.
@(private)
definition_count :: proc(notes: []Footnote) -> (count: int) {
	for count < len(notes) && !notes[count].inline {
		count += 1
	}
	return
}

// The first of the definitions, and of the references, that starts at
// an offset of the source or after it.
@(private)
definition_from :: proc(notes: []Footnote, offset: int) -> int {
	low, high := 0, len(notes)
	for low < high {
		middle := (low + high) / 2
		if notes[middle].start < offset {
			low = middle + 1
		} else {
			high = middle
		}
	}
	return low
}

@(private)
reference_from :: proc(references: []Footnote_Reference, offset: int) -> int {
	low, high := 0, len(references)
	for low < high {
		middle := (low + high) / 2
		if references[middle].start < offset {
			low = middle + 1
		} else {
			high = middle
		}
	}
	return low
}

// After a change of a piece of the source: the footnotes of the document
// with the offsets of the new source. `piece` is what `piece_footnotes`
// gave for the piece (nothing for a piece with no footnote), `base` is
// where its offsets count from in the new source, `old_start` is where
// the piece was, and the source is `grown` bytes longer from `edit_end`
// on.
@(private)
notes_commit :: proc(doc: ^Document, piece: Footnotes, base, old_start, edit_end, grown: int) {
	notes, references := doc.notes.notes, doc.notes.references
	definitions := definition_count(notes)
	// The ones of the piece are where the piece has them now: they are
	// the same ones in the same order. Found by where they were, so
	// before the others move.
	d := definition_from(notes[:definitions], old_start)
	r := reference_from(references, old_start)
	// The ones after the edit are that much later. The definitions, the
	// inline footnotes, and the references are each in the order of the
	// source: the ones before the edit are not looked at.
	later :: proc(notes: []Footnote, edit_end, grown: int) {
		for &note in notes[definition_from(notes, edit_end):] {
			note.start += grown
			note.content += grown
			// A mark is of a definition, and an end of an inline
			// footnote.
			note.mark += note.inline ? 0 : grown
			note.end += note.inline ? grown : 0
		}
	}
	later(notes[:definitions], edit_end, grown)
	later(notes[definitions:], edit_end, grown)
	for &reference in references[reference_from(references, edit_end):] {
		reference.start += grown
		reference.end += grown
	}
	for note in piece.notes {
		number := notes[d].number
		notes[d] = note
		notes[d].number = number
		notes[d].start += base
		notes[d].content += base
		notes[d].mark += base
		d += 1
	}
	for reference in piece.references {
		was := &references[r]
		was.start, was.end = reference.start + base, reference.end + base
		if of := &notes[was.note]; of.inline {
			of.start, of.end, of.content = was.start, was.end, was.start + 2
		}
		r += 1
	}
}

// The block of a footnote of the document: of its definition
// (`reference` 0), or of one of its references, counted from 1 in the
// order of the text. False for none.
note_block :: proc(doc: ^Document, number, reference: int) -> (block: int, ok: bool) {
	// 0 is the number of a definition that no reference has.
	if number <= 0 {
		return 0, false
	}
	if reference == 0 {
		// The definitions are few beside the blocks.
		for note in doc.notes.notes {
			if note.inline {
				break
			}
			if note.number == number && doc.count > 0 {
				return block_at_offset(doc, note.start), true
			}
		}
		return 0, false
	}
	// From the source, and not from the numbers in the texts: a reference
	// with the caret in it shows as its source, and is still the
	// reference that it was.
	found := doc.notes
	for r in found.references {
		if r.ordinal == reference && r.number == number && doc.count > 0 {
			return block_at_offset(doc, r.start), true
		}
	}
	return 0, false
}

// Appends the text of a footnote of the document to `out`, as plain
// text: the texts of the blocks of its definition, with an empty line
// between two of them, or the text of an inline footnote as it is in
// the source. False for no such footnote.
note_text :: proc(doc: ^Document, number: int, out: ^[dynamic]u8) -> bool {
	if number <= 0 {
		return false
	}
	if block, defined := note_block(doc, number, 0); defined {
		for i in block ..< note_end(doc, block) {
			b := block_at(doc, i)
			for &text, cell in block_texts(b) {
				if i > block || cell > 0 {
					append(out, cell > 0 ? "\t" : "\n\n")
				}
				// With no marks that show at the caret: the text is the
				// same with the caret in it and with the caret away.
				for span in text.spans {
					if .Mark not_in span.style {
						append(out, ..text.bytes[span.start:span.end])
					}
				}
				if len(text.spans) == 0 {
					append(out, ..text.bytes[:])
				}
			}
		}
		return true
	}
	// An inline footnote has its text only in the source.
	found := doc.notes
	for note in found.notes {
		if note.inline && note.number == number {
			append(out, ..doc.source[note.content:note.end - 1])
			return true
		}
	}
	return false
}

// True for a block of the definition of a footnote: its first block, or
// a later block of the same list item.
in_note :: proc(doc: ^Document, block: int) -> bool {
	return block_at(doc, block).noted
}

// The block after the last block of the definition that starts at
// `block`: the later blocks of its item, and the lists in its text.
@(private)
note_end :: proc(doc: ^Document, block: int) -> int {
	end := block + 1
	for end < doc.count {
		b := block_at(doc, end)
		if !b.noted || (b.marker == .Note && b.spacing != .Continuation) {
			break
		}
		end += 1
	}
	return end
}

// The label of a footnote as its references find it: with no spaces
// around it, and in small letters.
@(private)
footnote_key :: proc(label: string, allocator := context.temp_allocator) -> string {
	return strings.to_lower(strings.trim_space(label), allocator)
}

// The same in memory of the caller, for a label of ASCII letters: no
// memory is made for each label that the parser asks about. False for a
// label that is too long or has other letters (the caller does not know
// it then, and a parse of all of the source finds it).
@(private)
footnote_key_in :: proc(buffer: []u8, label: string) -> (key: string, ok: bool) {
	label := strings.trim_space(label)
	if len(label) > len(buffer) {
		return
	}
	for ch, i in transmute([]u8)label {
		if ch >= 0x80 {
			return
		}
		buffer[i] = ch >= 'A' && ch <= 'Z' ? ch + 32 : ch
	}
	return string(buffer[:len(label)]), true
}
