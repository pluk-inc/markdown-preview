// The grammar of Objective-C: a port of `src/languages/objectivec.js` of
// the upstream.
package syntax

@(private = "file")
TYPES := [?]string {
	"int", "float", "char", "unsigned", "signed", "short", "long", "double", "wchar_t", "unichar",
	"void", "bool", "BOOL", "id|0", "_Bool",
}

@(private = "file")
KWS := [?]string {
	"while", "export", "sizeof", "typedef", "const", "struct", "for", "union", "volatile", "static",
	"mutable", "if", "do", "return", "goto", "enum", "else", "break", "extern", "asm", "case",
	"default", "register", "explicit", "typename", "switch", "continue", "inline", "readonly",
	"assign", "readwrite", "self", "@synchronized", "id", "typeof", "nonatomic", "IBOutlet",
	"IBAction", "strong", "weak", "copy", "in", "out", "inout", "bycopy", "byref", "oneway",
	"__strong", "__weak", "__block", "__autoreleasing", "@private", "@protected", "@public", "@try",
	"@property", "@end", "@throw", "@catch", "@finally", "@autoreleasepool", "@synthesize",
	"@dynamic", "@selector", "@optional", "@required", "@encode", "@package", "@import", "@defs",
	"@compatibility_alias", "__bridge", "__bridge_transfer", "__bridge_retained", "__bridge_retain",
	"__covariant", "__contravariant", "__kindof", "_Nonnull", "_Nullable", "_Null_unspecified",
	"__FUNCTION__", "__PRETTY_FUNCTION__", "__attribute__", "getter", "setter", "retain",
	"unsafe_unretained", "nonnull", "nullable", "null_unspecified", "null_resettable", "class",
	"instancetype", "NS_DESIGNATED_INITIALIZER", "NS_UNAVAILABLE", "NS_REQUIRES_SUPER",
	"NS_RETURNS_INNER_POINTER", "NS_INLINE", "NS_AVAILABLE", "NS_DEPRECATED", "NS_ENUM", "NS_OPTIONS",
	"NS_SWIFT_UNAVAILABLE", "NS_ASSUME_NONNULL_BEGIN", "NS_ASSUME_NONNULL_END",
	"NS_REFINED_FOR_SWIFT", "NS_SWIFT_NAME", "NS_SWIFT_NOTHROW", "NS_DURING", "NS_HANDLER",
	"NS_ENDHANDLER", "NS_VALUERETURN", "NS_VOIDRETURN",
}

@(private = "file")
LITERALS := [?]string {
	"false", "true", "FALSE", "TRUE", "nil", "YES", "NO", "NULL",
}

@(private = "file")
BUILT_INS := [?]string {
	"dispatch_once_t", "dispatch_queue_t", "dispatch_sync", "dispatch_async", "dispatch_once",
}

// The prefixes of the names of the classes of the system (`API_CLASS`).
@(private = "file")
API_PREFIXES := [?]string {
	"AV", "CA", "CF", "CG", "CI", "CL", "CM", "CN", "CT", "MK", "MP", "MTK", "MTL", "NS", "SCN", "SK",
	"UI", "WK", "XC",
}

// The keywords of the line of a class (`CLASS_KEYWORDS`).
@(private = "file")
CLASS_WORDS := [?]string{"@interface", "@class", "@protocol", "@implementation"}

// The keywords of a preprocessor line.
@(private = "file")
DIRECTIVES := [?]string {
	"if", "else", "elif", "endif", "define", "undef", "warning", "error", "line", "pragma", "ifdef",
	"ifndef", "include",
}

// The start of `API_CLASS`: `\b(AV|CA|...|XC)\w+`: a prefix with one
// more character of a name or more, to the end of the name.
@(private = "file")
api_class :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	for prefix in API_PREFIXES {
		end = at + len(prefix)
		if has_at(text, at, prefix) && end < len(text) && is_word(text[end]) {
			m.groups[1] = {at, end}
			end = word_end(text, end)
			return end, true
		}
	}
	return at, false
}

// `IDENTIFIER_RE`: `[a-zA-Z@][a-zA-Z0-9_]*`: what a keyword can be.
@(private = "file")
identifier_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !(is_letter(text[at]) || text[at] == '@') {
		return at, false
	}
	end = word_end(text, at + 1)
	return end, true
}

// `(@interface|@class|@protocol|@implementation)\b`
@(private = "file")
class_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in CLASS_WORDS {
		end = at + len(word)
		if has_at(text, at, word) && !(end < len(text) && is_word(text[end])) {
			m.groups[1] = {at, end}
			return end, true
		}
	}
	return at, false
}

// `(\{|$)`
@(private = "file")
class_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && text[at] == '{' {
		m.groups[1] = {at, at + 1}
		return at + 1, true
	}
	m.groups[1] = {at, at}
	return at, at_line_end(text, at)
}

// `\.` and the `UNDERSCORE_IDENT_RE` of the shared modes: the name of a
// member, which is no keyword.
@(private = "file")
member :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '.' {
		return at, false
	}
	return underscore_ident_re(text, at + 1, m)
}

objectivec :: proc(shared: ^Common) -> ^Mode {
	API_CLASS := mode({scope = {.Built_In}, begin = {match = api_class, before = .Word, first = first_of_words(API_PREFIXES[:]), groups = 1}})
	IDENTIFIER_RE := Pattern{match = identifier_re, first = set("a-zA-Z@")}
	KEYWORDS := keywords(
		{scope = {.Variable, .Language_}, words = words("this", "super")},
		{scope = {.Keyword}, words = KWS[:]},
		{scope = {.Literal}, words = LITERALS[:]},
		{scope = {.Built_In}, words = BUILT_INS[:]},
		{scope = {.Type}, words = TYPES[:]},
		pattern = IDENTIFIER_RE,
	)
	CLASS_KEYWORDS := keywords({scope = {.Keyword}, words = CLASS_WORDS[:]}, pattern = IDENTIFIER_RE)
	return mode(
		{
			keywords = KEYWORDS,
			illegal = lit("</"),
			contains = list(
				API_CLASS,
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				shared.C_NUMBER_MODE,
				shared.QUOTE_STRING_MODE,
				shared.APOS_STRING_MODE,
				mode(
					{
						scope = {.String},
						variants = variants({begin = lit(`@"`), end = lit(`"`), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE)}),
					},
				),
				mode(
					{
						scope = {.Meta},
						begin = {match = c_directive_begin, first = set("#")},
						end = LINE_END,
						keywords = keywords({scope = {.Keyword}, words = DIRECTIVES[:]}),
						contains = list(
							mode({begin = lit("\\\n")}),
							// A copy of `QUOTE_STRING_MODE` (`inherit` with the same scope).
							new_clone(shared.QUOTE_STRING_MODE^),
							mode({scope = {.String}, begin = {match = c_header_name, first = set("<")}, end = LINE_END, illegal = lit("\n")}),
							shared.C_LINE_COMMENT_MODE,
							shared.C_BLOCK_COMMENT_MODE,
						),
					},
				),
				// The scope "class" of the upstream: the style sheet of the web
				// page has no rule for it, so it is no scope here.
				mode(
					{
						begin = {match = class_begin, first = set("@"), groups = 1},
						end = {match = class_end, first = either_first(set("{"), LINE_END.first), groups = 1},
						flags = {.Exclude_End},
						keywords = CLASS_KEYWORDS,
						contains = list(shared.UNDERSCORE_TITLE_MODE),
					},
				),
				mode({begin = {match = member, first = set(".")}}),
			),
		},
	)
}
