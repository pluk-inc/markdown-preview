// The grammar of C: a port of `src/languages/c.js` of the upstream.
// What it has the same as the grammar of C++ is in `c_shared.odin`.
package syntax

// C11 <stdatomic.h> atomic type names. This is an explicit whitelist so that
// C11 atomic *functions* (atomic_init, atomic_store, atomic_load,
// atomic_fetch_add, ...) are not mistakenly highlighted as types.
@(private = "file")
ATOMIC_TYPE_NAMES := [?]string {
	"bool", "char", "schar", "uchar", "short", "ushort", "int", "uint", "long", "ulong", "llong",
	"ullong", "char16_t", "char32_t", "wchar_t", "int_least8_t", "uint_least8_t", "int_least16_t",
	"uint_least16_t", "int_least32_t", "uint_least32_t", "int_least64_t", "uint_least64_t",
	"int_fast8_t", "uint_fast8_t", "int_fast16_t", "uint_fast16_t", "int_fast32_t", "uint_fast32_t",
	"int_fast64_t", "uint_fast64_t", "intptr_t", "uintptr_t", "size_t", "ptrdiff_t", "intmax_t",
	"uintmax_t",
}

@(private = "file")
C_KEYWORDS := [?]string {
	"asm", "auto", "break", "case", "continue", "default", "do", "else", "enum", "extern", "for",
	"fortran", "goto", "if", "inline", "register", "restrict", "return", "sizeof", "typeof",
	"typeof_unqual", "struct", "switch", "typedef", "union", "volatile", "while", "_Alignas",
	"_Alignof", "_Atomic", "_Generic", "_Noreturn", "_Static_assert", "_Thread_local",
	// aliases
	"alignas", "alignof", "noreturn", "static_assert", "thread_local",
	// not a C keyword but is, for all intents and purposes, treated exactly like one.
	"_Pragma",
}

@(private = "file")
C_TYPES := [?]string {
	"float", "double", "signed", "unsigned", "int", "short", "long", "char", "void", "_Bool",
	"_BitInt", "_Complex", "_Imaginary", "_Decimal32", "_Decimal64", "_Decimal96", "_Decimal128",
	"_Decimal64x", "_Decimal128x", "_Float16", "_Float32", "_Float64", "_Float128", "_Float32x",
	"_Float64x", "_Float128x",
	// modifiers
	"const", "static", "constexpr",
	// aliases
	"complex", "bool", "imaginary",
}

@(private = "file")
LITERALS := [?]string{"true", "false", "NULL"}

@(private = "file")
BUILT_INS := [?]string {
	"std", "string", "wstring", "cin", "cout", "cerr", "clog", "stdin", "stdout", "stderr",
	"stringstream", "istringstream", "ostringstream", "auto_ptr", "deque", "list", "queue", "stack",
	"vector", "map", "set", "pair", "bitset", "multiset", "multimap", "unordered_set",
	"unordered_map", "unordered_multiset", "unordered_multimap", "priority_queue", "make_pair",
	"array", "shared_ptr", "abort", "terminate", "abs", "acos", "asin", "atan2", "atan", "calloc",
	"ceil", "cosh", "cos", "exit", "exp", "fabs", "floor", "fmod", "fprintf", "fputs", "free",
	"frexp", "fscanf", "future", "isalnum", "isalpha", "iscntrl", "isdigit", "isgraph", "islower",
	"isprint", "ispunct", "isspace", "isupper", "isxdigit", "tolower", "toupper", "labs", "ldexp",
	"log10", "log", "malloc", "realloc", "memchr", "memcmp", "memcpy", "memset", "modf", "pow",
	"printf", "putchar", "puts", "scanf", "sinh", "sin", "snprintf", "sprintf", "sqrt", "sscanf",
	"strcat", "strchr", "strcmp", "strcpy", "strcspn", "strlen", "strncat", "strncmp", "strncpy",
	"strpbrk", "strrchr", "strspn", "strstr", "tanh", "tan", "vfprintf", "vprintf", "vsprintf",
	"endl", "initializer_list", "unique_ptr",
}

// The keywords of a preprocessor line.
@(private = "file")
DIRECTIVES := [?]string {
	"if", "else", "elif", "endif", "define", "undef", "warning", "error", "line", "pragma", "_Pragma",
	"ifdef", "ifndef", "elifdef", "elifndef", "include",
}

// `ATOMIC_TYPES`: `\batomic_` one of the names `\b`. A name with
// characters of a name after it is not the match, and then the next of
// the names is tried.
@(private = "file")
atomic_types :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "atomic_") || !word_boundary(text, at) {
		return at, false
	}
	end = indexed_word_end(text, at + 7, m.pattern.index, .None, true)
	return end >= 0 ? end : at, end >= 0
}

// `[\d']*` from a place: where it ends.
@(private = "file")
digits_and_quotes :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && (is_digit(text[end]) || text[end] == '\'') {
		end += 1
	}
	return end
}

// `\d*` and `[a-fA-F0-9]*` from a place: where they end.
@(private = "file")
digits :: proc "contextless" (text: string, at: int, hex := false) -> int {
	end := at
	for end < len(text) && (hex ? is_hex(text[end]) : is_digit(text[end])) {
		end += 1
	}
	return end
}

// `(-?)\b` from a place: the place after the sign, with a boundary
// there; -1 for none. With no number after a sign there is none at the
// sign: a number does not start with "-".
@(private = "file")
after_sign :: proc "contextless" (text: string, at: int) -> int {
	start := at
	if start < len(text) && text[start] == '-' {
		start += 1
	}
	return start < len(text) && word_boundary(text, start) ? start : -1
}

// `\b(0b[01']+)`
@(private = "file")
number_binary :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "0b") || !word_boundary(text, at) {
		return at, false
	}
	end = at + 2
	for end < len(text) && (text[end] == '0' || text[end] == '1' || text[end] == '\'') {
		end += 1
	}
	if end == at + 2 {
		return at, false
	}
	m.groups[1] = {at, end}
	return end, true
}

// `(-?)\b([\d']+(\.[\d']*)?|\.[\d']+)((ll|LL|l|L)(u|U)?|(u|U)(ll|LL|l|L)?|f|F|b|B)`:
// a number with a suffix. The boundary can be after a character of a
// name, before a "'" or a ".".
@(private = "file")
number_suffixed :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	// `(ll|LL|l|L)` from a place: where it ends (the place with none).
	longs :: proc "contextless" (text: string, at: int) -> int {
		if has_at(text, at, "ll") || has_at(text, at, "LL") {
			return at + 2
		}
		return at < len(text) && (text[at] == 'l' || text[at] == 'L') ? at + 1 : at
	}
	start := after_sign(text, at)
	if start < 0 {
		return at, false
	}
	// A run of digits and "'" has a boundary at each change from one to
	// the other, and the expression is tried at each of them. With no
	// suffix after the run there is no number at a later place of the run
	// either (a suffix is no character of the run, so fewer characters
	// do not help), and that answer is kept for the run.
	owner := rawptr(number_suffixed)
	if _, _, known := memo_get(m, owner, text, start); known {
		return at, false
	}
	end = digits_and_quotes(text, start)
	run := end
	if end > start {
		if end < len(text) && text[end] == '.' {
			end = digits_and_quotes(text, end + 1)
		}
	} else if text[start] == '.' {
		end = digits_and_quotes(text, start + 1)
		if end == start + 1 {
			return at, false
		}
	} else {
		return at, false
	}
	if end < len(text) {
		if after := longs(text, end); after > end {
			if after < len(text) && (text[after] == 'u' || text[after] == 'U') {
				after += 1
			}
			return after, true
		}
		switch text[end] {
		case 'u', 'U':
			return longs(text, end + 1), true
		case 'f', 'F', 'b', 'B':
			return end + 1, true
		}
	}
	if run > start {
		memo_set(m, owner, text, start, run, at, false)
	}
	return at, false
}

// `(-?)\b(0[xX][a-fA-F0-9]+(?:'[a-fA-F0-9]+)*(?:\.[a-fA-F0-9]*(?:'[a-fA-F0-9]*)*)?(?:[pP][-+]?[0-9]+)?(l|L)?(u|U)?)`
@(private = "file")
number_hex :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := after_sign(text, at)
	if start < 0 || start + 2 >= len(text) || text[start] != '0' || (text[start + 1] != 'x' && text[start + 1] != 'X') || !is_hex(text[start + 2]) {
		return at, false
	}
	end = digits(text, start + 3, true)
	for end + 1 < len(text) && text[end] == '\'' && is_hex(text[end + 1]) {
		end = digits(text, end + 2, true)
	}
	if end < len(text) && text[end] == '.' {
		end = digits(text, end + 1, true)
		for end < len(text) && text[end] == '\'' {
			end = digits(text, end + 1, true)
		}
	}
	if end < len(text) && (text[end] == 'p' || text[end] == 'P') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '-' || text[exponent] == '+') {
			exponent += 1
		}
		if last := digits(text, exponent); last > exponent {
			end = last
		}
	}
	if end < len(text) && (text[end] == 'l' || text[end] == 'L') {
		end += 1
	}
	if end < len(text) && (text[end] == 'u' || text[end] == 'U') {
		end += 1
	}
	return end, true
}

// `(-?)\b\d+(?:'\d+)*(?:\.\d*(?:'\d*)*)?(?:[eE][-+]?\d+)?`
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := after_sign(text, at)
	if start < 0 || !is_digit(text[start]) {
		return at, false
	}
	end = digits(text, start + 1)
	for end + 1 < len(text) && text[end] == '\'' && is_digit(text[end + 1]) {
		end = digits(text, end + 2)
	}
	if end < len(text) && text[end] == '.' {
		end = digits(text, end + 1)
		for end < len(text) && text[end] == '\'' {
			end = digits(text, end + 1)
		}
	}
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '-' || text[exponent] == '+') {
			exponent += 1
		}
		if last := digits(text, exponent); last > exponent {
			end = last
		}
	}
	return end, true
}

c_grammar :: proc(shared: ^Common) -> ^Mode {
	C_LINE_COMMENT_MODE := c_line_comment_mode()
	TYPES := mode(
		{
			scope = {.Type},
			variants = variants(
				{begin = {match = c_primitive_type, before = .Word, first = set("a-z\\d_")}},
				{begin = {match = atomic_types, before = .Word, first = set("a"), index = word_index(ATOMIC_TYPE_NAMES[:])}},
			),
		},
	)
	STRINGS := c_strings(shared)
	NUMBERS := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_binary, before = .Word, first = set("0"), groups = 1}},
				{begin = {match = number_suffixed, first = set("\\-\\d'."), groups = 8}},
				{begin = {match = number_hex, first = set("\\-0"), groups = 4}},
				{begin = {match = number_decimal, first = set("\\-\\d"), groups = 1}},
			),
		},
	)
	PREPROCESSORS := c_preprocessors(shared, STRINGS, C_LINE_COMMENT_MODE, DIRECTIVES[:])
	TITLE := Pattern{match = c_title, first = set("a-zA-Z_")}
	FUNCTION_TITLE := Pattern{match = c_function_title, first = set("a-zA-Z_")}

	KEYWORDS := keywords(
		{scope = {.Keyword}, words = C_KEYWORDS[:]},
		{scope = {.Type}, words = C_TYPES[:]},
		{scope = {.Literal}, words = LITERALS[:]},
		// TODO: apply hinting work similar to what was done in cpp.js
		{scope = {.Built_In}, words = BUILT_INS[:]},
	)

	EXPRESSION_CONTAINS := concat(PREPROCESSORS, list(TYPES, C_LINE_COMMENT_MODE, shared.C_BLOCK_COMMENT_MODE, NUMBERS, STRINGS))
	EXPRESSION_CONTEXT := c_expression_context(KEYWORDS, EXPRESSION_CONTAINS)

	declaration_begin, declaration_end, declaration_illegal := c_function_declaration_patterns(false)
	FUNCTION_DECLARATION := mode(
		{
			begin = declaration_begin,
			end = declaration_end,
			flags = {.Return_Begin, .Exclude_End},
			keywords = KEYWORDS,
			illegal = declaration_illegal,
			contains = concat(
				list(
					// to prevent it from being confused as the function title
					mode({begin = lit("decltype(auto)"), keywords = KEYWORDS}),
					mode({begin = FUNCTION_TITLE, flags = {.Return_Begin}, contains = list(mode({scope = {.Title, .Function_}, begin = TITLE}))}),
					// allow for multiple declarations, e.g.:
					// extern void f(int), g(char);
					mode({begin = lit(",")}),
					c_params(shared, KEYWORDS, C_LINE_COMMENT_MODE, STRINGS, NUMBERS, TYPES),
					TYPES,
					C_LINE_COMMENT_MODE,
					shared.C_BLOCK_COMMENT_MODE,
				),
				PREPROCESSORS,
			),
		},
	)

	return mode(
		{
			keywords = KEYWORDS,
			illegal = lit("</"),
			contains = concat(
				list(EXPRESSION_CONTEXT, FUNCTION_DECLARATION),
				EXPRESSION_CONTAINS,
				PREPROCESSORS,
				list(
					mode({begin = {match = c_scope_begin, first = set("a-zA-Z")}, keywords = KEYWORDS}),
					// The scope "class" of the upstream: the style sheet of the
					// web page has no rule for it, so it is no scope here.
					mode(
						{
							begin_keywords = "enum class struct union",
							end = one_of("{;:<>="),
							contains = list(mode({begin_keywords = "final class struct"}), shared.TITLE_MODE),
						},
					),
				),
			),
		},
	)
}
