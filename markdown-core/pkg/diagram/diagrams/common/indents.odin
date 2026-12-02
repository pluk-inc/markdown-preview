// The `replace` that many diagram types make of an accessible description. No upstream file.
package diagram_common

import "core:strings"
import shared "../../shared"

// `text.replace(/\n\s+/g, '\n')`: a line break and the blanks after it (line breaks among them,
// as `\s` matches them) become one line break. Text with none is returned as it is.
collapse_indents :: proc(text: string) -> string {
	b: strings.Builder
	copied := 0
	for i := 0; i < len(text); i += 1 {
		if text[i] != '\n' {
			continue
		}
		end := shared.skip_spaces(text, i + 1)
		if end == i + 1 {
			continue
		}
		if copied == 0 {
			strings.builder_init(&b, 0, len(text))
		}
		strings.write_string(&b, text[copied:i + 1])
		copied = end
		i = end - 1
	}
	if copied == 0 {
		return text
	}
	strings.write_string(&b, text[copied:])
	return strings.to_string(b)
}
