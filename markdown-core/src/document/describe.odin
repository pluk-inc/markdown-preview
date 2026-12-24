package document

// What a block of the document is for a reader who does not see the
// page: its kind as one word, and the things in its text that are more
// than text (links, images, formulas, references to footnotes). For an
// accessibility client of a host, and for tests that need no pixels.
// It reads the records of the blocks, with no parse and no layout.

// The kind of a block as a reader hears it. A figure (a diagram) and a
// formula that stands alone are other kinds than the code block and the
// paragraph that the document has for them.
Described_Kind :: enum u8 {
	Paragraph,
	Heading,
	Code,
	Rule,
	Table,
	Figure,
	Formula,
}

// The kind of a block as a reader hears it. A figure is one that the
// document has; only the layout knows if its drawing failed (then the
// page shows its code).
described_kind :: proc(doc: ^Document, b: ^Block) -> Described_Kind {
	switch b.kind {
	case .Heading:
		return .Heading
	case .Rule:
		return .Rule
	case .Table:
		return .Table
	case .Code:
		return b.figure != 0 && !b.as_code ? .Figure : .Code
	case .Paragraph:
	}
	return formula_alone(doc, &b.text, len(b.text.bytes)) ? .Formula : .Paragraph
}

// True for a text whose first `length` bytes are one formula that stands
// alone ("$$…$$" with no text beside it, a fenced block of math).
formula_alone :: proc(doc: ^Document, t: ^Text, length: int) -> bool {
	if len(t.spans) != 1 || length != len(t.bytes) {
		return false
	}
	target, has := formula_target(doc, t.spans[0])
	return has && target.math == .Display
}

// A thing in the text of a block that is more than text.
Inline_Kind :: enum u8 {
	Link,
	Image,
	Formula,
	// A reference to a footnote: `number` is the number of the note.
	Note,
}

// One such thing: its range of the bytes of the text (`Text.bytes`, of
// the block or of a cell), and what it names. An image and a formula are
// the one character that stands for them (`OBJECT`). A link has the run
// of its text, also over other styles; an image in a link is an item of
// its own as well. `target` and `label` are of the document, and good
// until its next change.
Inline_Item :: struct {
	kind:     Inline_Kind,
	from, to: int,
	number:   int, // a note: its number; a link: index + 1 in `Document.links`
	// A link: its address; an image: its address; a formula: its LaTeX.
	target:   string,
	// An image: its alternative text; a formula: all of its source with
	// the "$" (what a reader copies).
	label:    string,
	// An image of raw HTML: the size that its tag asks for
	// (`Target.width`, `height`, `width_part`).
	width, height, width_part: f32,
}

// Appends the items of a text, in their order.
inline_items :: proc(doc: ^Document, t: ^Text, out: ^[dynamic]Inline_Item) {
	// The link that the next span can go on: a link over spans of other
	// styles is one item. Each reference to a note is one of its own, also
	// right after another of the same note.
	link := -1
	for span in t.spans {
		if span.link > 0 {
			kind: Inline_Kind = .Note in span.style ? .Note : .Link
			if kind == .Link && link >= 0 && out[link].number == span.link && out[link].to == span.start {
				out[link].to = span.end
			} else {
				if kind == .Link {
					link = len(out)
				}
				address := kind == .Link && span.link <= len(doc.links) ? doc.links[span.link - 1].address : ""
				append(out, Inline_Item{kind = kind, from = span.start, to = span.end, number = span.link, target = address})
			}
		}
		if target, ok := image_target(doc, span); ok {
			append(out, Inline_Item {
				kind = target.math != .None ? .Formula : .Image, from = span.start, to = span.end,
				target = target.address, label = target.alt,
				width = target.width, height = target.height, width_part = target.width_part,
			})
		}
	}
}

// True when a text has an item of `inline_items`.
has_items :: proc(t: ^Text) -> bool {
	for span in t.spans {
		if span.link > 0 || span.image > 0 {
			return true
		}
	}
	return false
}
