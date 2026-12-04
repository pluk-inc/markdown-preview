// The grammar of Lua: a port of `src/languages/lua.js` of the upstream.
package syntax

import "core:strings"

// `OPENING_LONG_BRACKET`: `\[=*\[`, and `CLOSING_LONG_BRACKET`:
// `\]=*\]`. Where the bracket of a kind (its first character) at a
// place ends; -1 for none.
@(private = "file")
long_bracket_end :: proc "contextless" (text: string, at: int, bracket: u8) -> int {
	if at >= len(text) || text[at] != bracket {
		return -1
	}
	end := at + 1
	for end < len(text) && text[end] == '=' {
		end += 1
	}
	return end < len(text) && text[end] == bracket ? end + 1 : -1
}

@(private = "file")
opening_long_bracket :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = long_bracket_end(text, at, '[')
	return end >= 0 ? end : at, end >= 0
}

@(private = "file")
closing_long_bracket :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = long_bracket_end(text, at, ']')
	return end >= 0 ? end : at, end >= 0
}

// `--(?!` `OPENING_LONG_BRACKET` `)`
@(private = "file")
line_comment_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "--") || long_bracket_end(text, at + 2, '[') >= 0 {
		return at, false
	}
	return at + 2, true
}

// `--` and `OPENING_LONG_BRACKET`
@(private = "file")
block_comment_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "--") {
		return at, false
	}
	end = long_bracket_end(text, at + 2, '[')
	return end >= 0 ? end : at, end >= 0
}

// `([_a-zA-Z]\w*\.)*([_a-zA-Z]\w*:)?[_a-zA-Z]\w*`: the name of a
// function, with the tables that it is in before dots, and one name
// before a colon at most, which is the last but one.
@(private = "file")
function_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = underscore_ident_re(text, at, m)
	if !ok {
		return at, false
	}
	for end < len(text) && text[end] == '.' {
		next, more := underscore_ident_re(text, end + 1, m)
		if !more {
			break
		}
		end = next
	}
	if end < len(text) && text[end] == ':' {
		if next, more := underscore_ident_re(text, end + 1, m); more {
			end = next
		}
	}
	return end, true
}

lua :: proc(shared: ^Common) -> ^Mode {
	OPENING_LONG_BRACKET := Pattern{match = opening_long_bracket, first = set("[")}
	CLOSING_LONG_BRACKET := Pattern{match = closing_long_bracket, first = set("]")}
	LONG_BRACKETS := mode({begin = OPENING_LONG_BRACKET, end = CLOSING_LONG_BRACKET, contains = list(SELF)})
	COMMENTS := list(
		COMMENT(Pattern{match = line_comment_begin, first = set("\\-")}, LINE_END),
		COMMENT(Pattern{match = block_comment_begin, first = set("\\-")}, CLOSING_LONG_BRACKET, LONG_BRACKETS),
	)
	return mode(
		{
			keywords = keywords(
				{scope = {.Literal}, words = strings.fields("true false nil")},
				{
					scope = {.Keyword},
					words = strings.fields("and break do else elseif end for goto if in local global not or repeat return then until while"),
				},
				{
					scope = {.Built_In},
					words = strings.fields(
						// Metatags and globals:
						"_G _ENV _VERSION __index __newindex __mode __call __metatable __tostring __len " +
						"__gc __add __sub __mul __div __mod __pow __concat __unm __eq __lt __le assert " +
						// Standard methods and properties:
						"collectgarbage dofile error getfenv getmetatable ipairs load loadfile loadstring " +
						"module next pairs pcall print rawequal rawget rawset require select setfenv " +
						"setmetatable tonumber tostring type unpack xpcall arg self " +
						// Library methods and properties (one line per library):
						"coroutine resume yield status wrap create running debug getupvalue " +
						"debug sethook getmetatable gethook setmetatable setlocal traceback setfenv getinfo setupvalue getlocal getregistry getfenv " +
						"io lines write close flush open output type read stderr stdin input stdout popen tmpfile " +
						"math log max acos huge ldexp pi cos tanh pow deg tan cosh sinh random randomseed frexp ceil floor rad abs sqrt modf asin min mod fmod log10 atan2 exp sin atan " +
						"os exit setlocale date getenv difftime remove time clock tmpname rename execute package preload loadlib loaded loaders cpath config path seeall " +
						"string sub upper len gfind rep find match char dump gmatch reverse byte format gsub lower " +
						"table setn insert getn foreachi maxn foreach concat sort remove",
					),
				},
				pattern = {match = underscore_ident_re, first = set("a-zA-Z_")},
			),
			contains = concat(
				COMMENTS,
				list(
					mode(
						{
							scope = {.Function},
							begin_keywords = "function",
							end = lit(")"),
							contains = concat(
								list(
									mode(inherit(shared.TITLE_MODE^, {begin = {match = function_name, first = set("a-zA-Z_"), groups = 2}})),
									mode({scope = {.Params}, begin = lit("("), flags = {.Ends_With_Parent}, contains = COMMENTS}),
								),
								COMMENTS,
							),
						},
					),
					shared.C_NUMBER_MODE,
					shared.APOS_STRING_MODE,
					shared.QUOTE_STRING_MODE,
					mode({scope = {.String}, begin = OPENING_LONG_BRACKET, end = CLOSING_LONG_BRACKET, contains = list(LONG_BRACKETS)}),
				),
			),
		},
	)
}
