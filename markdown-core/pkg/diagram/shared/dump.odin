// What the tests use to compare a value with the upstream's: the same text from both sides,
// which the test generators write with `JSON.stringify` and their `dump`. In the package, not in
// a test file, so that the tests of other packages can use it. No upstream file.
package diagram_shared

import "core:strings"

// `JSON.stringify` of a string.
json_quote :: proc(s: string) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '"')
	for r in s {
		switch r {
		case '"':
			strings.write_string(&b, `\"`)
		case '\\':
			strings.write_string(&b, `\\`)
		case '\b':
			strings.write_string(&b, `\b`)
		case '\f':
			strings.write_string(&b, `\f`)
		case '\n':
			strings.write_string(&b, `\n`)
		case '\r':
			strings.write_string(&b, `\r`)
		case '\t':
			strings.write_string(&b, `\t`)
		case:
			if r < 0x20 {
				hex := "0123456789abcdef"
				strings.write_string(&b, `\u00`)
				strings.write_byte(&b, hex[r >> 4])
				strings.write_byte(&b, hex[r & 15])
			} else {
				strings.write_rune(&b, r)
			}
		}
	}
	strings.write_byte(&b, '"')
	return strings.to_string(b)
}

// The `dump` of the generator: null, true, n:<number>, "string", [..], {"key":..}.
dump_value :: proc(value: Yaml_Value) -> string {
	switch v in value {
	case Yaml_Null:
		return "null"
	case bool:
		return v ? "true" : "false"
	case f64:
		return strings.concatenate({"n:", js_number(v)})
	case string:
		return json_quote(v)
	case Yaml_Array:
		b := strings.builder_make()
		strings.write_byte(&b, '[')
		for item, i in v {
			if i > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, dump_value(item))
		}
		strings.write_byte(&b, ']')
		return strings.to_string(b)
	case ^Yaml_Object:
		b := strings.builder_make()
		strings.write_byte(&b, '{')
		for e, i in yaml_entries(v) {
			if i > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, json_quote(e.key))
			strings.write_byte(&b, ':')
			strings.write_string(&b, dump_value(e.value))
		}
		strings.write_byte(&b, '}')
		return strings.to_string(b)
	}
	return "undefined"
}

// `JSON.stringify(steps)`.
dump_steps :: proc(steps: [][]Edit) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '[')
	for step, i in steps {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		for e, k in step {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '[')
			strings.write_int(&b, e.from)
			strings.write_byte(&b, ',')
			strings.write_int(&b, e.to)
			strings.write_byte(&b, ',')
			strings.write_int(&b, e.length)
			strings.write_byte(&b, ']')
		}
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	return strings.to_string(b)
}
