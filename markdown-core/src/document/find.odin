package document

// Find: the places of a text in the texts of the document. The search is
// in the text that the page shows (the text of each block and of each
// cell of a table), not in the source: a reader finds what is on the
// page, so the marks of Markdown, the target of a link, and the lines of
// a code fence are not found, and the number of a footnote is. It reads
// the document and needs no layout.
//
// Small and large ASCII letters are the same letter. A match is in one
// text: none goes from a block to the next one. The matches do not
// overlap, and they are in the order of the document.

// A match: the bytes `start` to `end` of the text of a cell of a block.
Match :: struct {
	block, cell: int,
	start, end:  int,
}

@(private = "file")
fold :: #force_inline proc(ch: u8) -> u8 {
	return ch >= 'A' && ch <= 'Z' ? ch + 32 : ch
}

// A letter, a digit, or "_": a match at the start of a word has none of
// these before it.
@(private = "file")
word_byte :: proc(ch: u8) -> bool {
	return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_'
}

// The needle as the search compares it: with small ASCII letters. The
// memory is of `allocator`.
find_needle :: proc(query: []u8, allocator := context.allocator) -> []u8 {
	needle := make([]u8, len(query), allocator)
	for ch, i in query {
		needle[i] = fold(ch)
	}
	return needle
}

// Appends the matches of a needle (`find_needle`) in one text.
@(private)
find_in :: proc(hay, needle: []u8, word_start: bool, block, cell: int, out: ^[dynamic]Match) {
	n := len(needle)
	if n == 0 || len(hay) < n {
		return
	}
	first := needle[0]
	last := len(hay) - n
	scan: for i := 0; i <= last; {
		if fold(hay[i]) != first {
			i += 1
			continue
		}
		for k in 1 ..< n {
			if fold(hay[i + k]) != needle[k] {
				i += 1
				continue scan
			}
		}
		if word_start && i > 0 && word_byte(hay[i - 1]) {
			i += 1
			continue
		}
		append(out, Match{block, cell, i, i + n})
		i += n
	}
}

// Appends each match of a needle (`find_needle`) in the document, in its
// order. `word_start`: only the matches at the start of a word.
find_all :: proc(doc: ^Document, needle: []u8, word_start: bool, out: ^[dynamic]Match) {
	if len(needle) == 0 {
		return
	}
	for part, p in doc.parts {
		for &b, slot in part_blocks(part) {
			block := doc.starts[p] + slot
			for text, cell in block_texts(&b) {
				find_in(text.bytes[:], needle, word_start, block, cell, out)
			}
		}
	}
}

// The first of the matches that ends after an address: the match that
// the address is in, or the next one. The count of them for none.
match_from :: proc(matches: []Match, at: Address) -> int {
	low, high := 0, len(matches)
	for low < high {
		middle := (low + high) / 2
		m := matches[middle]
		ends_before: bool
		switch {
		case m.block != at.block:
			ends_before = m.block < at.block
		case m.cell != at.cell:
			ends_before = m.cell < at.cell
		case:
			ends_before = m.end <= at.byte
		}
		if ends_before {
			low = middle + 1
		} else {
			high = middle
		}
	}
	return low
}
