// Port of src/diagrams/common/generics.ts.
package diagram_common

import "core:strings"

@(private = "file")
tildes :: proc "contextless" (text: string) -> int {
	count := 0
	for i in 0 ..< len(text) {
		if text[i] == '~' {
			count += 1
		}
	}
	return count
}

// Pairs tildes from the outside in: the first with the last, the second with the one before it.
@(private = "file")
pair_tildes :: proc(text: string) -> string {
	count := tildes(text)
	if count <= 1 {
		return text
	}
	lead := count % 2 != 0 && strings.has_prefix(text, "~")
	// The upstream splits the text into UTF-16 units; a tilde is one byte, and it changes only those.
	chars := transmute([]u8)strings.clone(text)
	at := make([dynamic]int, 0, count)
	for i := lead ? 1 : 0; i < len(chars); i += 1 {
		if chars[i] == '~' {
			append(&at, i)
		}
	}
	for lo, hi := 0, len(at) - 1; lo < hi; lo, hi = lo + 1, hi - 1 {
		chars[at[lo]] = '<'
		chars[at[hi]] = '>'
	}
	return string(chars)
}

// Turns `List~int~` into `List<int>`, with the quirks of Mermaid's parseGenericTypes around commas.
parse_generic_types :: proc(input: string) -> string {
	if strings.index_byte(input, '~') < 0 {
		return input
	}
	// input.split(/(,)/): the pieces between commas, with each comma as a piece of its own.
	sets := make([dynamic]string)
	from := 0
	for i in 0 ..< len(input) {
		if input[i] == ',' {
			append(&sets, input[from:i], ",")
			from = i + 1
		}
	}
	append(&sets, input[from:])
	output := make([dynamic]string, 0, len(sets))
	for i := 0; i < len(sets); i += 1 {
		set := sets[i]
		if set == "," && i > 0 && i + 1 < len(sets) && tildes(sets[i - 1]) == 1 && tildes(sets[i + 1]) == 1 {
			set = strings.concatenate({sets[i - 1], ",", sets[i + 1]})
			i += 1
			pop(&output)
		}
		append(&output, pair_tildes(set))
	}
	return strings.concatenate(output[:])
}
