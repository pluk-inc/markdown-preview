// The grammar of C++: a port of `src/languages/cpp.js` of the upstream.
// What it has the same as the grammar of C is in `c_shared.odin`.
package syntax

import "core:strings"

// https://en.cppreference.com/w/cpp/keyword
@(private = "file")
RESERVED_KEYWORDS := [?]string {
	"alignas", "alignof", "and", "and_eq", "asm", "atomic_cancel", "atomic_commit", "atomic_noexcept",
	"auto", "bitand", "bitor", "break", "case", "catch", "class", "co_await", "co_return", "co_yield",
	"compl", "concept", "const_cast|10", "consteval", "constexpr", "constinit", "continue",
	"decltype", "default", "delete", "do", "dynamic_cast|10", "else", "enum", "explicit", "export",
	"extern", "false", "final", "for", "friend", "goto", "if", "import", "inline", "module",
	"mutable", "namespace", "new", "noexcept", "not", "not_eq", "nullptr", "operator", "or", "or_eq",
	"override", "private", "protected", "public", "reflexpr", "register", "reinterpret_cast|10",
	"requires", "return", "sizeof", "static_assert", "static_cast|10", "struct", "switch",
	"synchronized", "template", "this", "thread_local", "throw", "transaction_safe",
	"transaction_safe_dynamic", "true", "try", "typedef", "typeid", "typename", "union", "using",
	"virtual", "volatile", "while", "xor", "xor_eq",
}

// https://en.cppreference.com/w/cpp/keyword
@(private = "file")
RESERVED_TYPES := [?]string {
	"bool", "char", "char16_t", "char32_t", "char8_t", "double", "float", "int", "long", "short",
	"void", "wchar_t", "unsigned", "signed", "const", "static",
}

@(private = "file")
TYPE_HINTS := [?]string {
	"any", "auto_ptr", "barrier", "binary_semaphore", "bitset", "complex", "condition_variable",
	"condition_variable_any", "counting_semaphore", "deque", "false_type", "flat_map", "flat_set",
	"future", "imaginary", "initializer_list", "istringstream", "jthread", "latch", "lock_guard",
	"multimap", "multiset", "mutex", "optional", "ostringstream", "packaged_task", "pair", "promise",
	"priority_queue", "queue", "recursive_mutex", "recursive_timed_mutex", "scoped_lock", "set",
	"shared_future", "shared_lock", "shared_mutex", "shared_timed_mutex", "shared_ptr", "stack",
	"string_view", "stringstream", "timed_mutex", "thread", "true_type", "tuple", "unique_lock",
	"unique_ptr", "unordered_map", "unordered_multimap", "unordered_multiset", "unordered_set",
	"variant", "vector", "weak_ptr", "wstring", "wstring_view",
}

@(private = "file")
FUNCTION_HINTS := [?]string {
	"abort", "abs", "acos", "apply", "as_const", "asin", "atan", "atan2", "calloc", "ceil", "cerr",
	"cin", "clog", "cos", "cosh", "cout", "declval", "endl", "exchange", "exit", "exp", "fabs",
	"floor", "fmod", "forward", "fprintf", "fputs", "free", "frexp", "fscanf", "future", "invoke",
	"isalnum", "isalpha", "iscntrl", "isdigit", "isgraph", "islower", "isprint", "ispunct", "isspace",
	"isupper", "isxdigit", "labs", "launder", "ldexp", "log", "log10", "make_pair", "make_shared",
	"make_shared_for_overwrite", "make_tuple", "make_unique", "malloc", "memchr", "memcmp", "memcpy",
	"memset", "modf", "move", "pow", "printf", "putchar", "puts", "realloc", "scanf", "sin", "sinh",
	"snprintf", "sprintf", "sqrt", "sscanf", "std", "stderr", "stdin", "stdout", "strcat", "strchr",
	"strcmp", "strcpy", "strcspn", "strlen", "strncat", "strncmp", "strncpy", "strpbrk", "strrchr",
	"strspn", "strstr", "swap", "tan", "tanh", "terminate", "to_underlying", "tolower", "toupper",
	"vfprintf", "visit", "vprintf", "vsprintf",
}

@(private = "file")
LITERALS := [?]string {
	"NULL", "false", "nullopt", "nullptr", "true",
}

// https://en.cppreference.com/w/cpp/keyword
@(private = "file")
BUILT_IN := [?]string{"_Pragma"}

// The keywords of a preprocessor line.
@(private = "file")
DIRECTIVES := [?]string {
	"if", "else", "elif", "endif", "define", "undef", "warning", "error", "line", "pragma", "_Pragma",
	"ifdef", "ifndef", "include",
}

// The names of the containers: ie, `vector <int> rooms (9);`
@(private = "file")
CONTAINERS := [?]string {
	"deque", "list", "queue", "priority_queue", "pair", "stack", "vector", "map", "set", "bitset",
	"multiset", "multimap", "unordered_map", "unordered_set", "unordered_multiset",
	"unordered_multimap", "array", "tuple", "optional", "variant", "function", "flat_map", "flat_set",
}

// `[0-9](?:'?[0-9])*` from a place, for the digits of a kind: where it
// ends; the place itself for none.
@(private = "file")
digits :: proc "contextless" (text: string, at: int, kind := Digits.Decimal) -> int {
	if at >= len(text) || !is_digit_of(text[at], kind) {
		return at
	}
	return more_digits_end(text, at + 1, kind, '\'')
}

// `[Ee][+-]?[0-9](?:'?[0-9])*` from a place, and with the letter "p"
// the same with `[Pp]`: where it ends; the place itself for none.
@(private = "file")
exponent :: proc "contextless" (text: string, at: int, letter: u8 = 'e') -> int {
	if at >= len(text) || lower(text[at]) != letter {
		return at
	}
	number := at + 1
	if number < len(text) && (text[number] == '+' || text[number] == '-') {
		number += 1
	}
	end := digits(text, number)
	return end > number ? end : at
}

// A floating-point literal with no sign and no suffix, from a place:
//
//	(?:
//	  \b[0-9](?:'?[0-9])*\.(?:[0-9](?:'?[0-9])*)?
//	  |\.[0-9](?:'?[0-9])*
//	)(?:[Ee][+-]?[0-9](?:'?[0-9])*)?
//	|\b[0-9](?:'?[0-9])*[Ee][+-]?[0-9](?:'?[0-9])*
//	|\b0[Xx](?:
//	  [0-9A-Fa-f](?:'?[0-9A-Fa-f])*(?:\.(?:[0-9A-Fa-f](?:'?[0-9A-Fa-f])*)?)?
//	  |\.[0-9A-Fa-f](?:'?[0-9A-Fa-f])*
//	)[Pp][+-]?[0-9](?:'?[0-9])*
//
// Where it ends; -1 for none.
@(private = "file")
float_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return -1
	}
	boundary := word_boundary(text, at)
	whole := boundary ? digits(text, at) : at
	// Decimal.
	if whole > at && whole < len(text) && text[whole] == '.' {
		return exponent(text, digits(text, whole + 1))
	}
	if text[at] == '.' {
		if fraction := digits(text, at + 1); fraction > at + 1 {
			return exponent(text, fraction)
		}
	}
	if whole > at {
		if end := exponent(text, whole); end > whole {
			return end
		}
	}
	// Hexadecimal.
	if boundary && text[at] == '0' && at + 2 < len(text) && lower(text[at + 1]) == 'x' {
		mantissa := digits(text, at + 2, .Hex)
		if mantissa > at + 2 {
			if mantissa < len(text) && text[mantissa] == '.' {
				mantissa = digits(text, mantissa + 1, .Hex)
			}
		} else if text[at + 2] == '.' {
			mantissa = digits(text, at + 3, .Hex)
			if mantissa == at + 3 {
				return -1
			}
		} else {
			return -1
		}
		if end := exponent(text, mantissa, 'p'); end > mantissa {
			return end
		}
	}
	return -1
}

// Floating-point literal: `[+-]?(?:` what `float_end` reads `)(?:`
// `[Ff](?:16|32|64|128)?|(BF|bf)16|[Ll]|)`
@(private = "file")
number_float :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := at
	// Leading sign. With no number after a sign there is none at the sign.
	if start < len(text) && (text[start] == '+' || text[start] == '-') {
		start += 1
	}
	end = float_end(text, start)
	if end < 0 {
		return at, false
	}
	// Literal suffixes.
	if end < len(text) {
		switch text[end] {
		case 'F', 'f':
			end += 1
			for size in ([?]string{"16", "32", "64", "128"}) {
				if has_at(text, end, size) {
					return end + len(size), true
				}
			}
		case 'B', 'b':
			if has_at(text, end, "BF16") || has_at(text, end, "bf16") {
				end += 4
			}
		case 'L', 'l':
			end += 1
		}
	}
	return end, true
}

// Integer literal:
//
//	[+-]?\b(?:
//	  0[Bb][01](?:'?[01])*
//	  |0[Xx][0-9A-Fa-f](?:'?[0-9A-Fa-f])*
//	  |0(?:'?[0-7])*
//	  |[1-9](?:'?[0-9])*
//	)(?:
//	  [Uu](?:LL?|ll?)
//	  |[Uu][Zz]?
//	  |(?:LL?|ll?)[Uu]?
//	  |[Zz][Uu]
//	  |
//	)
//
// Note: there are user-defined literal suffixes too, but perhaps having the custom suffix not part of the
// literal highlight actually makes it stand out more.
@(private = "file")
number_integer :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	// `(?:LL?|ll?)` from a place: where it ends (the place with none).
	longs :: proc "contextless" (text: string, at: int) -> int {
		if at >= len(text) || (text[at] != 'L' && text[at] != 'l') {
			return at
		}
		return at + 1 < len(text) && text[at + 1] == text[at] ? at + 2 : at + 1
	}
	start := at
	if start < len(text) && (text[start] == '+' || text[start] == '-') {
		start += 1
	}
	if start >= len(text) || !is_digit(text[start]) || !word_boundary(text, start) {
		return at, false
	}
	if text[start] != '0' {
		end = more_digits_end(text, start + 1, .Decimal, '\'')
	} else if start + 2 < len(text) && lower(text[start + 1]) == 'b' && is_digit_of(text[start + 2], .Binary) {
		end = more_digits_end(text, start + 3, .Binary, '\'')
	} else if start + 2 < len(text) && lower(text[start + 1]) == 'x' && is_hex(text[start + 2]) {
		end = more_digits_end(text, start + 3, .Hex, '\'')
	} else {
		// Octal or just a lone zero.
		end = more_digits_end(text, start + 1, .Octal, '\'')
	}
	// Literal suffixes.
	if end < len(text) {
		switch text[end] {
		case 'U', 'u':
			if after := longs(text, end + 1); after > end + 1 {
				return after, true
			}
			end += 1
			if end < len(text) && lower(text[end]) == 'z' {
				end += 1
			}
		case 'L', 'l':
			end = longs(text, end)
			if end < len(text) && lower(text[end]) == 'u' {
				end += 1
			}
		case 'Z', 'z':
			if end + 1 < len(text) && lower(text[end + 1]) == 'u' {
				end += 2
			}
		}
	}
	return end, true
}

// `<[^<>]+>` from a place: where it ends; -1 for none.
@(private = "file")
template_argument_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || text[at] != '<' {
		return -1
	}
	close := at + 1
	for close < len(text) && text[close] != '<' && text[close] != '>' {
		close += 1
	}
	return close < len(text) && text[close] == '>' && close > at + 1 ? close + 1 : -1
}

// The start of `FUNCTION_DISPATCH`: `\b(?!` the reserved keywords `)`
// the `IDENT_RE` of the shared modes `(?=(<[^<>]+>|)\s*\()`: a name with
// "(" after it, which is a call. A name that starts with the letters of
// a keyword ("format", "doit") is none: the expression has no boundary
// after the keywords. The index of the pattern has the keywords.
@(private = "file")
function_dispatch :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_letter(text[at]) || (at > 0 && is_word(text[at - 1])) {
		return at, false
	}
	if indexed_word_end(text, at, m.pattern.index, .None, false) >= 0 {
		return at, false
	}
	end = word_end(text, at + 1)
	look := end
	if look < len(text) && text[look] == '<' {
		look = template_argument_end(text, look)
		if look < 0 {
			return at, false
		}
	}
	paren := skip_spaces(text, look)
	if paren >= len(text) || text[paren] != '(' {
		m.work += (paren - end) / 8
		return at, false
	}
	return end, true
}

// The start of the mode of a container: `\b(` its names `)\s*<(?!<)`
@(private = "file")
container_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	for word in m.pattern.words {
		if !has_at(text, at, word) {
			continue
		}
		end = skip_spaces(text, at + len(word))
		if end < len(text) && text[end] == '<' && !(end + 1 < len(text) && text[end + 1] == '<') {
			m.groups[1] = {at, at + len(word)}
			return end + 1, true
		}
	}
	return at, false
}

// The list
// `[/\b(?:enum(?:\s+(?:class|struct))?|class|struct|union)/, /\s+/, /\w+/]`:
// extra complexity to deal with `enum class` and `enum struct`
@(private = "file")
class_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	// `\s+` and `\w+` after a word that ends at `word`.
	name :: proc(text: string, at, word: int, m: ^Match) -> (end: int, ok: bool) {
		start := skip_spaces(text, word)
		if start == word || start >= len(text) || !is_word(text[start]) {
			return at, false
		}
		end = word_end(text, start + 1)
		m.groups[1] = {at, word}
		m.groups[2] = {word, start}
		m.groups[3] = {start, end}
		return end, true
	}
	if !word_boundary(text, at) {
		return at, false
	}
	if has_at(text, at, "enum") {
		second := skip_spaces(text, at + 4)
		if second > at + 4 {
			for word in ([?]string{"class", "struct"}) {
				if has_at(text, second, word) {
					if end, ok = name(text, at, second + len(word), m); ok {
						return
					}
				}
			}
		}
		return name(text, at, at + 4, m)
	}
	for word in ([?]string{"class", "struct", "union"}) {
		if has_at(text, at, word) {
			return name(text, at, at + len(word), m)
		}
	}
	return at, false
}

cpp :: proc(shared: ^Common) -> ^Mode {
	C_LINE_COMMENT_MODE := c_line_comment_mode()
	CPP_PRIMITIVE_TYPES := mode({scope = {.Type}, begin = {match = c_primitive_type, before = .Word, first = set("a-z\\d_")}})
	STRINGS := c_strings(shared)
	NUMBERS := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_float, first = set("+\\-\\d."), groups = 1}},
				{begin = {match = number_integer, first = set("+\\-\\d")}},
			),
		},
	)
	PREPROCESSORS := c_preprocessors(shared, STRINGS, C_LINE_COMMENT_MODE, DIRECTIVES[:])
	TITLE_MODE := mode({scope = {.Title}, begin = {match = c_title, first = set("a-zA-Z_")}})
	FUNCTION_TITLE := Pattern{match = c_function_title, first = set("a-zA-Z_")}

	CPP_KEYWORDS := keywords(
		{scope = {.Type}, words = RESERVED_TYPES[:]},
		{scope = {.Keyword}, words = RESERVED_KEYWORDS[:]},
		{scope = {.Literal}, words = LITERALS[:]},
		{scope = {.Built_In}, words = BUILT_IN[:]},
		// `_type_hints`: only for relevance, not highlighting. A word that
		// is in a list before this one too has no scope.
		{scope = {}, words = TYPE_HINTS[:]},
	)

	// The keywords of the look ahead, without their relevance.
	reserved := make([]string, len(RESERVED_KEYWORDS))
	for word, i in RESERVED_KEYWORDS {
		bar := strings.index_byte(word, '|')
		reserved[i] = bar >= 0 ? word[:bar] : word
	}
	// The scope "function.dispatch" is "built_in" (`classNameAliases`).
	// Its keywords (`_hint`: `FUNCTION_HINTS`) are only for relevance, not
	// highlighting.
	FUNCTION_DISPATCH := mode({scope = {.Built_In}, begin = {match = function_dispatch, before = .Word, first = set("a-zA-Z"), index = word_index(reserved), groups = 1}})

	EXPRESSION_CONTAINS := concat(
		list(FUNCTION_DISPATCH),
		PREPROCESSORS,
		list(CPP_PRIMITIVE_TYPES, C_LINE_COMMENT_MODE, shared.C_BLOCK_COMMENT_MODE, NUMBERS, STRINGS),
	)
	EXPRESSION_CONTEXT := c_expression_context(CPP_KEYWORDS, EXPRESSION_CONTAINS)

	declaration_begin, declaration_end, declaration_illegal := c_function_declaration_patterns(true)
	FUNCTION_DECLARATION := mode(
		{
			scope = {.Function},
			begin = declaration_begin,
			end = declaration_end,
			flags = {.Return_Begin, .Exclude_End},
			keywords = CPP_KEYWORDS,
			illegal = declaration_illegal,
			contains = concat(
				list(
					// to prevent it from being confused as the function title
					mode({begin = lit("decltype(auto)"), keywords = CPP_KEYWORDS}),
					mode({begin = FUNCTION_TITLE, flags = {.Return_Begin}, contains = list(TITLE_MODE)}),
					// needed because we do not have look-behind on the below rule
					// to prevent it from grabbing the final : in a :: pair
					mode({begin = lit("::")}),
					// initializers
					mode({begin = lit(":"), flags = {.Ends_With_Parent}, contains = list(STRINGS, NUMBERS)}),
					// allow for multiple declarations, e.g.:
					// extern void f(int), g(char);
					mode({begin = lit(",")}),
					c_params(shared, CPP_KEYWORDS, C_LINE_COMMENT_MODE, STRINGS, NUMBERS, CPP_PRIMITIVE_TYPES),
					CPP_PRIMITIVE_TYPES,
					C_LINE_COMMENT_MODE,
					shared.C_BLOCK_COMMENT_MODE,
				),
				PREPROCESSORS,
			),
		},
	)

	return mode(
		{
			keywords = CPP_KEYWORDS,
			illegal = lit("</"),
			contains = concat(
				list(EXPRESSION_CONTEXT, FUNCTION_DECLARATION, FUNCTION_DISPATCH),
				EXPRESSION_CONTAINS,
				PREPROCESSORS,
				list(
					// containers: ie, `vector <int> rooms (9);`
					mode(
						{
							begin = {match = container_begin, before = .Word, first = first_of_words(CONTAINERS[:]), words = CONTAINERS[:], groups = 1},
							end = lit(">"),
							keywords = CPP_KEYWORDS,
							contains = list(SELF, CPP_PRIMITIVE_TYPES),
						},
					),
					mode({begin = {match = c_scope_begin, first = set("a-zA-Z")}, keywords = CPP_KEYWORDS}),
					mode({begin = {match = class_match, first = set("ecsu"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_})}),
				),
			),
		},
	)
}
