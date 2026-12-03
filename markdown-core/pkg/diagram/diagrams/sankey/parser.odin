// Port of src/diagrams/sankey/parser.ts.
package diagram_sankey

import "core:math"
import "core:strings"
import shared "../../shared"

// const RE_LINE_BREAKS = /[\n\r]+/g;
// The byte ranges of its matches in `text`.
@(private = "file")
RE_LINE_BREAKS :: proc(text: string) -> [][2]int {
	out := make([dynamic][2]int)
	for i := 0; i < len(text); {
		if text[i] != '\n' && text[i] != '\r' {
			i += 1
			continue
		}
		j := i
		for j < len(text) && (text[j] == '\n' || text[j] == '\r') {
			j += 1
		}
		append(&out, [2]int{i, j})
		i = j
	}
	return out[:]
}

// const RE_INVALID_XML = /[\x00-\x08\x0b\x0c\x0e-\x1f\ud800-\udfff￾￿]/u;
@(private = "file")
RE_INVALID_XML :: proc(text: string) -> bool {
	it := shared.Runes{s = text}
	for c in shared.next_rune(&it) {
		if c != 0x7f && shared.is_invalid_xml(c) {
			return true
		}
	}
	return false
}

@(private = "file")
is_blank :: proc "contextless" (c: rune) -> bool {
	if c == 10 || c == 13 {
		return false
	}
	if c < 128 {
		return c == 32 || c == 9 || c == 11 || c == 12
	}
	return(
		c == 0xa0 ||
		c == 0x1680 ||
		(c >= 0x2000 && c <= 0x200a) ||
		c == 0x2028 ||
		c == 0x2029 ||
		c == 0x202f ||
		c == 0x205f ||
		c == 0x3000 ||
		c == 0xfeff \
	)
}

// `charCodeAt` for the tests of a line break, a comma and a quote: the byte, or -1 (NaN)
// past either end.
@(private = "file")
byte_at :: proc "contextless" (text: string, at: int) -> int {
	return at >= 0 && at < len(text) ? int(text[at]) : -1
}

// The edits are in UTF-16 units, as the upstream's; `i`, `j`, `end` and `kept` are bytes here,
// and `units` is the index of `i`.
@(private = "file")
trim_rows :: proc(text: string, edits: ^[dynamic]shared.Edit) -> string {
	end := len(text)
	for end > 0 {
		c, w := shared.decode_before(text, end)
		if !is_blank(c) {
			break
		}
		end -= w
	}
	out := strings.builder_make()
	kept := 0
	quoted := false
	units := 0
	for i := 0; i < end; {
		c, w := shared.decode_at(text, i)
		if quoted {
			if c == 34 {
				if byte_at(text, i + 1) == 34 {
					i += 1
					units += 1
				} else {
					quoted = false
				}
			}
			i += w
			units += c > 0xffff ? 2 : 1
		} else if c == 34 {
			quoted = true
			i += 1
			units += 1
		} else if is_blank(c) {
			j := i + w
			j_units := units + 1
			for j < len(text) {
				d, dw := shared.decode_at(text, j)
				if !is_blank(d) {
					break
				}
				j += dw
				j_units += 1
			}
			p := byte_at(text, i - 1)
			q := byte_at(text, j)
			// Preserve blank first fields, which Mermaid accepts as empty names.
			if i == 0 || q == 10 || q == 13 || ((p == 10 || p == 13) && q != 44) {
				strings.write_string(&out, text[kept:i])
				append(edits, shared.Edit{units, j_units, 0})
				kept = j
			}
			i = j
			units = j_units
		} else {
			i += w
			units += c > 0xffff ? 2 : 1
		}
	}
	if end < len(text) {
		append(edits, shared.Edit{shared.utf16_len(text[:end]), shared.utf16_len(text), 0})
	}
	strings.write_string(&out, text[kept:end])
	return strings.to_string(out)
}

// Unlike Mermaid's sankeyUtils, also trim row edges outside quoted fields.
//
// The upstream's optional `steps` is a pointer here, nil for none.
prepare_text_for_parsing :: proc(text: string, steps: ^[dynamic][]shared.Edit = nil) -> string {
	edits := make([dynamic]shared.Edit)
	rows := trim_rows(text, &edits)
	breaks := RE_LINE_BREAKS(rows)
	b := strings.builder_make(0, len(rows))
	last := 0
	for m in breaks {
		strings.write_string(&b, rows[last:m[0]])
		strings.write_byte(&b, '\n')
		last = m[1]
	}
	strings.write_string(&b, rows[last:])
	collapsed := strings.to_string(b)
	trimmed := shared.js_trim(collapsed)
	if steps != nil {
		lead := shared.utf16_len(collapsed) - shared.utf16_len(shared.js_trim_start(collapsed))
		ends := make([]shared.Edit, 2)
		ends[0] = {0, lead, 0}
		ends[1] = {lead + shared.utf16_len(trimmed), shared.utf16_len(collapsed), 0}
		append(steps, edits[:], shared.replacements(rows, breaks, 1), ends)
	}
	return trimmed
}

// The upstream's closures of `parseSankey` share these.
@(private = "file")
Parser :: struct {
	src:    string,
	source: string,
	tokens: Tokens,
	i:      int,
}

// `at` is a byte offset in `src`.
@(private = "file")
error :: proc(p: ^Parser, at_byte: int, detail: string) -> ^shared.Error {
	steps := make([dynamic][]shared.Edit)
	if p.source != p.src {
		prepare_text_for_parsing(p.source, &steps)
	}
	at := shared.utf16_index(p.src, at_byte)
	length := shared.utf16_len(p.src)
	// Map EOF before the trimmed trailing blanks.
	offset := at > 0 && at >= length ? shared.input_offset(steps[:], length - 1) + 1 : shared.input_offset(steps[:], at)
	return shared.syntax_error("sankey", p.source, offset, detail)
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.tokens.types[p.i]
	got := t == .STUCK ? TOKEN_NAMES[p.tokens.types[p.i - 1]] : TOKEN_NAMES[t]
	return error(p, p.tokens.starts[p.i], strings.concatenate({"Expecting ", expected, ", got '", got, "'"}))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T, also := "") -> ^shared.Error {
	if p.tokens.types[p.i] != type {
		return fail(p, strings.concatenate({"'", TOKEN_NAMES[type], "'", also}))
	}
	p.i += 1
	return nil
}

@(private = "file")
field :: proc(p: ^Parser) -> (text: string, err: ^shared.Error) {
	if p.tokens.types[p.i] == .NON_ESCAPED_TEXT {
		p.i += 1
		return p.tokens.texts[p.i - 1], nil
	}
	if p.tokens.types[p.i] != .DQUOTE {
		return "", fail(p, "'DQUOTE', 'NON_ESCAPED_TEXT'")
	}
	p.i += 1
	if p.tokens.types[p.i] != .ESCAPED_TEXT {
		return "", fail(p, "'ESCAPED_TEXT'")
	}
	text = p.tokens.texts[p.i]
	p.i += 1
	expect(p, .DQUOTE) or_return
	return text, nil
}

@(private = "file")
name :: proc(p: ^Parser) -> (text: string, err: ^shared.Error) {
	start := p.tokens.starts[p.i]
	raw := field(p) or_return
	text, _ = strings.replace_all(shared.js_trim(raw), `""`, `"`)
	// Entity codes can encode characters excluded by the lexer.
	if RE_INVALID_XML(shared.decode_entities(text)) {
		return "", error(p, start, "Invalid XML character in node name")
	}
	return text, nil
}

// Report errors in `source`, the text before prepareTextForParsing.
parse_sankey :: proc(src: string, db: ^Sankey_Db, source: string) -> ^shared.Error {
	p := Parser {
		src    = src,
		source = source,
		tokens = tokenize(src),
	}
	types := p.tokens.types[:]

	expect(&p, .SANKEY) or_return
	expect(&p, .NEWLINE) or_return
	for {
		from := name(&p) or_return
		expect(&p, .COMMA, ", 'NEWLINE', 'EOF'") or_return
		to := name(&p) or_return
		expect(&p, .COMMA, ", 'NEWLINE', 'EOF'") or_return
		start := p.tokens.starts[p.i]
		// Keep Mermaid's numeric prefixes, but reject non-finite values.
		value := shared.js_parse_float(field(&p) or_return)
		if math.is_nan(value) || math.is_inf(value) {
			return error(&p, start, "Expecting a number")
		}
		source := find_or_create_node(db, from)
		target := find_or_create_node(db, to)
		add_link(db, source, target, value)
		if types[p.i] != .NEWLINE {
			break
		}
		p.i += 1
	}
	if types[p.i] == .EOF {
		p.i += 1
	}
	if types[p.i] != .END {
		return fail(&p, "'NEWLINE', 'EOF'")
	}
	return nil
}
