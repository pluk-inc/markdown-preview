// The grammar of TypeScript: a port of `src/languages/typescript.js` of
// the upstream. It is the grammar of JavaScript with some changes.
package syntax

@(private = "file")
TYPES := [?]string {
	"any", "void", "number", "boolean", "string", "object", "never", "symbol", "bigint", "unknown",
}

@(private = "file")
TS_SPECIFIC_KEYWORDS := [?]string {
	"type",
	// "namespace",
	"interface", "public", "private", "protected", "implements", "declare", "abstract", "readonly",
	"enum", "override", "satisfies",
}

// The list `[/namespace/, /\s+/, IDENT_RE]`, with the `IDENT_RE` of the
// shared modes: `[a-zA-Z]\w*`
@(private = "file")
namespace_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "namespace") {
		return at, false
	}
	name := skip_spaces(text, at + 9)
	if name == at + 9 {
		return at, false
	}
	end, ok = ident_re(text, name, m)
	if !ok {
		return at, false
	}
	m.groups[1] = {at, at + 9}
	m.groups[2] = {at + 9, name}
	m.groups[3] = {name, end}
	return end, true
}

// `@` and `IDENT_RE`
@(private = "file")
decorator :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = js_ident_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// `IDENT_RE` and `(?=\s*\?:)`: a name before "?:". The answer is the
// same at each character of a name, and it is kept for the name.
@(private = "file")
optional_key :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_ident_start(text[at]) {
		return at, false
	}
	owner := rawptr(optional_key)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = js_ident_end(text, at)
	mark := skip_spaces(text, end)
	ok = has_at(text, mark, "?:")
	if !ok {
		m.work += mark - end
	}
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

typescript :: proc(shared: ^Common) -> ^Mode {
	tsLanguage := javascript_grammar(shared)
	NAMESPACE := mode({begin = {match = namespace_match, first = set("n"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_})})
	INTERFACE := mode(
		{
			begin_keywords = "interface",
			end = lit("{"),
			flags = {.Exclude_End},
			keywords = keywords({scope = {.Keyword}, words = words("interface", "extends")}, {scope = {.Built_In}, words = TYPES[:]}),
			contains = list(tsLanguage.CLASS_REFERENCE),
		},
	)
	USE_STRICT := mode({scope = {.Meta}, begin = {match = use_strict, before = .Line, first = set("\\s'\""), words = one("strict")}})

	// namespace is a TS keyword but it's fine to use it as a variable name too.
	// const message = 'foo';
	// const namespace = 'bar';

	// this should update anywhere keywords is used since
	// it will be the same actual object
	all_keywords := make([dynamic]string)
	append(&all_keywords, ..tsLanguage.KEYWORDS.lists[0].words)
	append(&all_keywords, ..TS_SPECIFIC_KEYWORDS[:])
	tsLanguage.KEYWORDS.lists[0].words = all_keywords[:]
	all_built_ins := make([dynamic]string)
	append(&all_built_ins, ..tsLanguage.KEYWORDS.lists[2].words)
	append(&all_built_ins, ..TYPES[:])
	tsLanguage.KEYWORDS.lists[2].words = all_built_ins[:]

	DECORATOR := mode({scope = {.Meta}, begin = {match = decorator, first = set("@")}})

	// highlight the function params
	ATTRIBUTE_HIGHLIGHT := tsLanguage.ATTRIBUTE_HIGHLIGHT
	// take default attr rule and extend it to support optionals
	OPTIONAL_KEY_OR_ARGUMENT := mode(inherit(ATTRIBUTE_HIGHLIGHT^, {begin = {match = optional_key, first = set(JS_IDENT_FIRST)}}))
	// The upstream adds the decorator to the list of what parameters
	// contain, and then the three modes as one list in that list, which
	// the compile step reads as the three modes.
	PARAMS_CONTAINS := concat(
		tsLanguage.PARAMS_CONTAINS,
		list(
			DECORATOR,
			tsLanguage.CLASS_REFERENCE, // class reference for highlighting the params types
			ATTRIBUTE_HIGHLIGHT, // highlight the params key
			OPTIONAL_KEY_OR_ARGUMENT, // Added for optional property assignment highlighting
		),
	)
	tsLanguage.PARAMS.contains = PARAMS_CONTAINS
	tsLanguage.ARROW_PARAMS.contains = PARAMS_CONTAINS

	// Add the optional property assignment highlighting for objects or classes
	root := tsLanguage.root
	root.contains = concat(
		root.contains,
		list(
			DECORATOR,
			NAMESPACE,
			INTERFACE,
			OPTIONAL_KEY_OR_ARGUMENT, // Added for optional property assignment highlighting
		),
	)
	for &c in root.contains {
		if c == tsLanguage.SHEBANG {
			// TS gets a simpler shebang rule than JS
			c = SHEBANG(nil)
		} else if c == tsLanguage.USE_STRICT {
			// JS use strict rule purposely excludes `asm` which makes no sense
			c = USE_STRICT
		}
	}
	return root
}
