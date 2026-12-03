// The words and the classes of characters of the grammar of Swift: a
// port of `src/languages/lib/kws_swift.js` of the upstream.
package syntax

// `keywords`: the regular keywords, in the order of the upstream. Some are
// no word ("as?", "private(set)"); those are in `SWIFT_REGEX_KEYWORDS` too,
// and not in `SWIFT_PLAIN_KEYWORDS`.
SWIFT_KEYWORDS := [?]string {
	"actor", "any", "associatedtype", "async", "await", "as?", "as!", "as", "borrowing", "break",
	"case", "catch", "class", "consume", "consuming", "continue", "convenience", "copy", "default",
	"defer", "deinit", "didSet", "distributed", "do", "dynamic", "each", "else", "enum", "extension",
	"fallthrough", "fileprivate(set)", "fileprivate", "final", "for", "func", "get", "guard", "if",
	"import", "indirect", "infix", "init?", "init!", "inout", "internal(set)", "internal", "in", "is",
	"isolated", "nonisolated", "lazy", "let", "macro", "mutating", "nonmutating", "open(set)", "open",
	"operator", "optional", "override", "package", "postfix", "precedencegroup", "prefix",
	"private(set)", "private", "protocol", "public(set)", "public", "repeat", "required", "rethrows",
	"return", "set", "some", "static", "struct", "subscript", "super", "switch", "throws", "throw",
	"try?", "try!", "try", "typealias", "unowned(safe)", "unowned(unsafe)", "unowned", "var", "weak",
	"where", "while", "willSet",
}

// `PLAIN_KEYWORDS` of the grammar: the keywords that are a word, for the
// keywords of a mode, and "_" (with no relevance in the upstream).
SWIFT_PLAIN_KEYWORDS := [?]string {
	"actor", "any", "associatedtype", "async", "await", "as", "borrowing", "break", "case", "catch",
	"class", "consume", "consuming", "continue", "convenience", "copy", "default", "defer", "deinit",
	"didSet", "distributed", "do", "dynamic", "each", "else", "enum", "extension", "fallthrough",
	"fileprivate", "final", "for", "func", "get", "guard", "if", "import", "indirect", "infix",
	"inout", "internal", "in", "is", "isolated", "nonisolated", "lazy", "let", "macro", "mutating",
	"nonmutating", "open", "operator", "optional", "override", "package", "postfix",
	"precedencegroup", "prefix", "private", "protocol", "public", "repeat", "required", "rethrows",
	"return", "set", "some", "static", "struct", "subscript", "super", "switch", "throws", "throw",
	"try", "typealias", "unowned", "var", "weak", "where", "while", "willSet", "_|0",
}

// `numberSignKeywords`: the keywords that start with a number sign.
// `#available` and `#unavailable` have a mode of their own.
SWIFT_NUMBER_SIGN_KEYWORDS := [?]string {
	"#colorLiteral", "#column", "#dsohandle", "#else", "#elseif", "#endif", "#error", "#file",
	"#fileID", "#fileLiteral", "#filePath", "#function", "#if", "#imageLiteral", "#keyPath", "#line",
	"#selector", "#sourceLocation", "#warning",
}

// `literals`
SWIFT_LITERALS := [?]string {
	"false", "nil", "true",
}

// `builtIns`: the global functions of the standard library.
SWIFT_BUILT_INS := [?]string {
	"abs", "all", "any", "assert", "assertionFailure", "debugPrint", "dump", "fatalError",
	"getVaList", "isKnownUniquelyReferenced", "max", "min", "numericCast", "pointwiseMax",
	"pointwiseMin", "precondition", "preconditionFailure", "print", "readLine", "repeatElement",
	"sequence", "stride", "swap", "swift_unboxFromSwiftValueWithType", "transcode", "type",
	"unsafeBitCast", "unsafeDowncast", "withExtendedLifetime", "withUnsafeMutablePointer",
	"withUnsafePointer", "withVaList", "withoutActuallyEscaping", "zip",
}

// `precedencegroupKeywords`
SWIFT_PRECEDENCEGROUP_KEYWORDS := [?]string {
	"assignment", "associativity", "higherThan", "left", "lowerThan", "none", "right",
}

// `availabilityKeywords`: the words of `@available` and `#available`.
SWIFT_AVAILABILITY_KEYWORDS := [?]string {
	"iOS", "iOSApplicationExtension", "macOS", "macOSApplicationExtension", "macCatalyst",
	"macCatalystApplicationExtension", "watchOS", "watchOSApplicationExtension", "tvOS",
	"tvOSApplicationExtension", "swift",
}

// The first letters of the names of the types of common frameworks.
SWIFT_FRAMEWORK_PREFIXES := [?]string {
	"AV", "CA", "CF", "CG", "CI", "CL", "CM", "CN", "CT", "MK", "MP", "MTK", "MTL", "NS", "SCN", "SK",
	"UI", "WK", "XC",
}

// One of the keywords that are no word, with what `keywordWrapper` puts
// after it: a word boundary after a keyword that ends in a word
// character, and no word boundary after one that does not.
Swift_Regex_Keyword :: struct {
	text:           string,
	boundary_after: bool,
}

// `REGEX_KEYWORDS` of the grammar and `optionalDotKeywords`, in the order
// of the pattern of the mode `KEYWORD`: the keywords that are no word,
// `keywordTypes` (which are keywords and not types), and the keywords
// that can have a dot before them.
SWIFT_REGEX_KEYWORDS := [?]Swift_Regex_Keyword {
	{"as?", false},
	{"as!", false},
	{"fileprivate(set)", false},
	{"init?", false},
	{"init!", false},
	{"internal(set)", false},
	{"open(set)", false},
	{"private(set)", false},
	{"public(set)", false},
	{"try?", false},
	{"try!", false},
	{"unowned(safe)", false},
	{"unowned(unsafe)", false},
	{"Any", true},
	{"Self", true},
	{"init", true},
	{"self", true},
}

// `dotKeywords` and `optionalDotKeywords`: the keywords after a dot.
SWIFT_DOT_KEYWORDS := [?]string{"Protocol", "Type", "init", "self"}

// `keywordAttributes`: the attributes that are keywords, in the order of
// the upstream. Two are patterns and not words: "convention(" stands for
// `convention\((swift|block|c)\)`, and "objc(" for `objc\(` an
// identifier `\)`. `@available` has a mode of its own.
SWIFT_KEYWORD_ATTRIBUTES := [?]string {
	"attached", "autoclosure", "convention(", "discardableResult", "dynamicCallable",
	"dynamicMemberLookup", "escaping", "freestanding", "frozen", "GKInspectable", "IBAction",
	"IBDesignable", "IBInspectable", "IBOutlet", "IBSegueAction", "inlinable", "main", "nonobjc",
	"NSApplicationMain", "NSCopying", "NSManaged", "objc(", "objc", "objcMembers", "propertyWrapper",
	"requires_stored_property_inits", "resultBuilder", "Sendable", "testable", "UIApplicationMain",
	"unchecked", "unknown", "usableFromInline", "warn_unqualified_access",
}

// `operatorHead`, the characters that are not ASCII: the first character
// of an operator. The ASCII ones are `[/=\-+!*%<>&|^~?]`.
@(private = "file")
OPERATOR_HEAD := [?][2]rune {
	{0x00a1, 0x00a7}, {0x00a9, 0x00a9}, {0x00ab, 0x00ac}, {0x00ae, 0x00ae}, {0x00b0, 0x00b1},
	{0x00b6, 0x00b6}, {0x00bb, 0x00bb}, {0x00bf, 0x00bf}, {0x00d7, 0x00d7}, {0x00f7, 0x00f7},
	{0x2016, 0x2017}, {0x2020, 0x2027}, {0x2030, 0x203e}, {0x2041, 0x2053}, {0x2055, 0x205e},
	{0x2190, 0x23ff}, {0x2500, 0x2775}, {0x2794, 0x2bff}, {0x2e00, 0x2e7f}, {0x3001, 0x3003},
	{0x3008, 0x3020}, {0x3030, 0x3030},
}

// `operatorCharacter`, what it has more than `operatorHead`: the marks
// that combine. (The upstream leaves out U+E0100 to U+E01EF.)
@(private = "file")
OPERATOR_MORE := [?][2]rune{{0x0300, 0x036f}, {0x1dc0, 0x1dff}, {0x20d0, 0x20ff}, {0xfe00, 0xfe0f}, {0xfe20, 0xfe2f}}

// `identifierHead`, the characters that are not ASCII: the first
// character of an identifier. The ASCII ones are `[a-zA-Z_]`. (The
// upstream leaves out the characters past U+FFFF.)
@(private = "file")
IDENTIFIER_HEAD := [?][2]rune {
	{0x00a8, 0x00a8}, {0x00aa, 0x00aa}, {0x00ad, 0x00ad}, {0x00af, 0x00af}, {0x00b2, 0x00b5},
	{0x00b7, 0x00ba}, {0x00bc, 0x00be}, {0x00c0, 0x00d6}, {0x00d8, 0x00f6}, {0x00f8, 0x02ff},
	{0x0370, 0x167f}, {0x1681, 0x180d}, {0x180f, 0x1dbf}, {0x1e00, 0x1fff}, {0x200b, 0x200d},
	{0x202a, 0x202e}, {0x203f, 0x2040}, {0x2054, 0x2054}, {0x2060, 0x20cf}, {0x2100, 0x218f},
	{0x2460, 0x24ff}, {0x2776, 0x2793}, {0x2c00, 0x2dff}, {0x2e80, 0x2fff}, {0x3004, 0x3007},
	{0x3021, 0x302f}, {0x3031, 0xd7ff}, {0xf900, 0xfd3d}, {0xfd40, 0xfdcf}, {0xfdf0, 0xfe1f},
	{0xfe30, 0xfe44}, {0xfe47, 0xfefe}, {0xff00, 0xfffd},
}

// `identifierCharacter`, what it has more than `identifierHead` and the
// digits: the marks that combine.
@(private = "file")
IDENTIFIER_MORE := [?][2]rune{{0x0300, 0x036f}, {0x1dc0, 0x1dff}, {0x20d0, 0x20ff}, {0xfe20, 0xfe2f}}

// `operatorHead`: the length of the first character of an operator at a
// place; 0 for none.
swift_operator_head :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		switch b {
		case '/', '=', '-', '+', '!', '*', '%', '<', '>', '&', '|', '^', '~', '?':
			return 1
		}
		return 0
	}
	r, n := rune_at(text, at)
	return in_table(r, OPERATOR_HEAD[:]) ? n : 0
}

// `operatorCharacter`
swift_operator_character :: proc "contextless" (text: string, at: int) -> int {
	if n := swift_operator_head(text, at); n > 0 {
		return n
	}
	if at >= len(text) || text[at] < 0x80 {
		return 0
	}
	r, n := rune_at(text, at)
	return in_table(r, OPERATOR_MORE[:]) ? n : 0
}

// `operator`: `operatorHead operatorCharacter*`
swift_operator :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	n := swift_operator_head(text, at)
	if n == 0 {
		return at, false
	}
	end = at + n
	for {
		n = swift_operator_character(text, end)
		if n == 0 {
			return end, true
		}
		end += n
	}
}

// `identifierHead`: the length of the first character of an identifier
// at a place; 0 for none.
swift_identifier_head :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		return is_letter(b) || b == '_' ? 1 : 0
	}
	r, n := rune_at(text, at)
	return in_table(r, IDENTIFIER_HEAD[:]) ? n : 0
}

// `identifierCharacter`
swift_identifier_character :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		return is_word(b) ? 1 : 0
	}
	r, n := rune_at(text, at)
	return in_table(r, IDENTIFIER_HEAD[:]) || in_table(r, IDENTIFIER_MORE[:]) ? n : 0
}

// `identifierCharacter*` from a place: where the characters end.
swift_identifier_characters :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for {
		n := swift_identifier_character(text, end)
		if n == 0 {
			return end
		}
		end += n
	}
}

// `identifier`: `identifierHead identifierCharacter*`
swift_identifier :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	n := swift_identifier_head(text, at)
	if n == 0 {
		return at, false
	}
	return swift_identifier_characters(text, at + n), true
}

// `typeIdentifier`: `[A-Z] identifierCharacter*`
swift_type_identifier :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] < 'A' || text[at] > 'Z' {
		return at, false
	}
	return swift_identifier_characters(text, at + 1), true
}

// The first bytes of an identifier, and of an operator.
SWIFT_IDENTIFIER_FIRST :: "a-zA-Z_\\u"
SWIFT_OPERATOR_FIRST :: "/=\\-+!*%<>&|^~?\\u"
