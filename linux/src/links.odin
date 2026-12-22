package main

import "core:fmt"
import "core:slice"
import "core:strings"

import "gtk:glib"

Fragment :: distinct string
External :: distinct string
File_Link :: struct {
	path, fragment: string,
	markdown:       bool,
}
Link_Target :: union {
	Fragment,
	External,
	File_Link,
}

Fragment_Place :: union {
	Top,
	int,
}
Top :: struct {}

OPENED_SCHEMES :: []string{"http", "https", "mailto"}
MARKDOWN_SUFFIXES :: []string{".md", ".markdown", ".mdown", ".mkdn", ".mkd", ".mdx"}

link_resolve :: proc(href, folder: string) -> Link_Target {
	context.allocator = context.temp_allocator
	address := strings.trim_space(href)
	if address == "" || strings.has_prefix(address, "//") {
		return nil
	}
	if scheme := take(glib.uri_parse_scheme(strings.clone_to_cstring(address))); scheme != "" {
		if slice.contains(OPENED_SCHEMES, strings.to_lower(scheme)) {
			return External(strings.clone(address))
		}
		return nil
	}
	path, fragment := address, ""
	at := strings.index_byte(path, '#')
	if at >= 0 {
		path, fragment = path[:at], unescape(path[at + 1:])
	}
	if query := strings.index_byte(path, '?'); query >= 0 {
		path = path[:query]
	} else if path == "" {
		return Fragment(fragment)
	}
	if path == "" || folder == "" {
		return nil
	}
	full := take(glib.canonicalize_filename(strings.clone_to_cstring(unescape(path)), strings.clone_to_cstring(folder)))
	if at >= 0 && full == take(glib.canonicalize_filename(strings.clone_to_cstring(folder), nil)) {
		return Fragment(fragment)
	}
	return File_Link{full, fragment, is_markdown(full)}
}

is_markdown :: proc(path: string) -> bool {
	lower := strings.to_lower(path, context.temp_allocator)
	for suffix in MARKDOWN_SUFFIXES {
		if strings.has_suffix(lower, suffix) {
			return true
		}
	}
	return false
}

fragment_place :: proc(fragment: string, titles: []string) -> Fragment_Place {
	context.allocator = context.temp_allocator
	if fragment == "" {
		return Top{}
	}
	wanted := folded(fragment)
	seen := make(map[string]int)
	for title, i in titles {
		base := heading_slug(title)
		slug := base
		if slug in seen {
			count := seen[base]
			for (slug in seen) {
				count += 1
				slug = fmt.aprintf("%s-%d", base, count)
			}
			seen[base] = count
		}
		seen[slug] = 0
		if slug == wanted {
			return i
		}
	}
	return wanted == "top" ? Top{} : nil
}

heading_slug :: proc(title: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	text := strings.trim_left_proc(strings.trim_right_proc(folded(title), is_script_space), is_script_space)
	for r in text {
		if is_script_space(r) {
			strings.write_byte(&b, '-')
			continue
		}
		#partial switch glib.unichar_type(glib.unichar(r)) {
		case .UNICODE_LOWERCASE_LETTER ..= .UNICODE_UPPERCASE_LETTER, .UNICODE_DECIMAL_NUMBER ..= .UNICODE_OTHER_NUMBER:
			strings.write_rune(&b, r)
		case:
			if r == '_' || r == '-' {
				strings.write_rune(&b, r)
			}
		}
	}
	return strings.to_string(b)
}

@(private = "file")
is_script_space :: proc(r: rune) -> bool {
	switch r {
	case 0x09 ..= 0x0D, 0x20, 0xA0, 0x1680, 0x2000 ..= 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
		return true
	}
	return false
}

@(private = "file")
folded :: proc(s: string) -> string {
	lower := take(glib.utf8_strdown(strings.clone_to_cstring(s, context.temp_allocator), -1))
	result, _ := strings.replace_all(lower, "\u03C2", "\u03C3", context.temp_allocator)
	return result
}

@(private = "file")
unescape :: proc(s: string) -> string {
	plain := glib.uri_unescape_string(strings.clone_to_cstring(s, context.temp_allocator), nil)
	return plain == nil ? s : take(plain)
}

@(private = "file")
take :: proc(s: cstring) -> string {
	defer glib.free(rawptr(s))
	return strings.clone(string(s), context.temp_allocator)
}
