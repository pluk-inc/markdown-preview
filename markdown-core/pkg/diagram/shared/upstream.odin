// The upstream release that this library ports (pkg/diagram/UPSTREAM). No upstream file.
package diagram_shared

import "core:strings"

@(private = "file")
UPSTREAM :: #load("../UPSTREAM", string)

// The value of a line `key: value` of UPSTREAM: `name` (the upstream's package name), `version`,
// `repository`, `commit`.
upstream_field :: proc(key: string) -> string {
	text := UPSTREAM
	for line in strings.split_lines_iterator(&text) {
		if strings.has_prefix(line, key) && strings.has_prefix(line[len(key):], ":") {
			return js_trim(line[len(key) + 1:])
		}
	}
	return ""
}
