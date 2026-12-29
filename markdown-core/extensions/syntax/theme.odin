// The colors of the scopes: which role a scope of a grammar has. The web
// page gives each span of the highlighter one or more classes and colors
// them with a style sheet (`MarkdownHTML.highlightThemeCSS` in
// `macos/md-preview/Rendering/MarkdownHTML+Highlight.swift`). `RULES` is that
// style sheet as a table, and `style_under` reads it as a browser reads
// the sheet. The oracle writes the rules that it read from the style
// sheet, and the text of the sheet, to `oracle/expected/rules.json`
// (`oracle/make.mjs`). A test compares that text with the Swift source,
// and the table with the rules: a change of the style sheet fails there
// until the oracle made the file again and the table has the change.
package syntax

import "../../src/extension"

// A class of a span. A scope of a grammar is one or more of these: the
// first part of its name ("title" is `Title`), and each part after a dot
// with one more "_" at its end
// ("title.class.inherited" is `Title`, `Class_`, `Inherited__`).
Class :: enum u8 {
	Comment,
	Quote,
	Keyword,
	Literal,
	Variable,
	Language_,
	Template_Tag,
	Name,
	Selector_Tag,
	Section,
	Bullet,
	String,
	Regexp,
	Meta,
	Number,
	Char,
	Symbol,
	Formula,
	Doctag,
	Type,
	Built_In,
	Title,
	Class_,
	Inherited__,
	Function_,
	Template_Variable,
	Property,
	Selector_Class,
	Selector_Id,
	Selector_Attr,
	Selector_Pseudo,
	Attr,
	Attribute,
	Link,
	Subst,
	Operator,
	Punctuation,
	Params,
	Emphasis,
	Strong,
	Addition,
	Deletion,
	// Classes that the style sheet has no rule for.
	Function,
	Tag,
	Constant_,
	Code,
	Prompt_,
	Invoke__,
	Escape_,
	Class,
}

// The classes of one span: a scope of a grammar. With no class it is "no
// scope".
Scope :: bit_set[Class;u64]

// The names of the classes in the style sheet of the web page, without
// the prefix that the highlighter gives the first class of a span.
CLASS_NAMES := [Class]string {
	.Comment           = "comment",
	.Quote             = "quote",
	.Keyword           = "keyword",
	.Literal           = "literal",
	.Variable          = "variable",
	.Language_         = "language_",
	.Template_Tag      = "template-tag",
	.Name              = "name",
	.Selector_Tag      = "selector-tag",
	.Section           = "section",
	.Bullet            = "bullet",
	.String            = "string",
	.Regexp            = "regexp",
	.Meta              = "meta",
	.Number            = "number",
	.Char              = "char",
	.Symbol            = "symbol",
	.Formula           = "formula",
	.Doctag            = "doctag",
	.Type              = "type",
	.Built_In          = "built_in",
	.Title             = "title",
	.Class_            = "class_",
	.Inherited__       = "inherited__",
	.Function_         = "function_",
	.Template_Variable = "template-variable",
	.Property          = "property",
	.Selector_Class    = "selector-class",
	.Selector_Id       = "selector-id",
	.Selector_Attr     = "selector-attr",
	.Selector_Pseudo   = "selector-pseudo",
	.Attr              = "attr",
	.Attribute         = "attribute",
	.Link              = "link",
	.Subst             = "subst",
	.Operator          = "operator",
	.Punctuation       = "punctuation",
	.Params            = "params",
	.Emphasis          = "emphasis",
	.Strong            = "strong",
	.Addition          = "addition",
	.Deletion          = "deletion",
	.Function          = "function",
	.Tag               = "tag",
	.Constant_         = "constant_",
	.Code              = "code",
	.Prompt_           = "prompt_",
	.Invoke__          = "invoke__",
	.Escape_           = "escape_",
	.Class             = "class",
}

// The classes that a rule asks for around a span (`Rule.above`). Each
// rule asks for one class at most, so whether it fits is known from the
// classes of all the spans around a span (`Level.inside`), and the style
// of a span is known from these classes, its own, and the style of its
// parent: the emitter keeps styles by them (`Emitter.styles`). A test
// says that the table is so.
ABOVE_CLASSES :: Scope{.Meta}

// A rule of the style sheet: a span with all the classes of `own`, and,
// when `above` has classes, inside a span with all of those, has the
// role (when `colored`) and the flags.
Rule :: struct {
	above:   Scope,
	own:     Scope,
	colored: bool,
	role:    extension.Role,
	flags:   extension.Run_Flags,
}

// The rules, in the order of the style sheet. The rule of the block
// itself (the plain color of all the text) is not here: no span has its
// class.
RULES := [?]Rule {
	// Keywords.
	{own = {.Keyword}, colored = true, role = .Keyword},
	{own = {.Literal}, colored = true, role = .Keyword},
	{own = {.Variable, .Language_}, colored = true, role = .Keyword},
	{own = {.Template_Tag}, colored = true, role = .Keyword},
	{own = {.Name}, colored = true, role = .Keyword},
	{own = {.Selector_Tag}, colored = true, role = .Keyword},
	{own = {.Section}, colored = true, role = .Keyword},
	{own = {.Bullet}, colored = true, role = .Keyword},
	// Strings; a string in a preprocessor line keeps the color of a string.
	{own = {.String}, colored = true, role = .String},
	{own = {.Regexp}, colored = true, role = .String},
	{above = {.Meta}, own = {.String}, colored = true, role = .String},
	// Numbers.
	{own = {.Number}, colored = true, role = .Number},
	{own = {.Char}, colored = true, role = .Number},
	{own = {.Symbol}, colored = true, role = .Number},
	// Comments.
	{own = {.Comment}, colored = true, role = .Comment},
	{own = {.Quote}, colored = true, role = .Comment},
	{own = {.Formula}, colored = true, role = .Comment},
	{own = {.Doctag}, colored = true, role = .Doc_Keyword},
	{own = {.Type}, colored = true, role = .Type},
	{own = {.Built_In}, colored = true, role = .Builtin},
	// The name of a class where it is declared, and of the class that it
	// inherits from.
	{own = {.Title, .Class_}, colored = true, role = .Declaration},
	{own = {.Title, .Class_, .Inherited__}, colored = true, role = .Declaration},
	// Each other name that is declared is in the color of a function.
	{own = {.Title}, colored = true, role = .Function},
	{own = {.Title, .Function_}, colored = true, role = .Function},
	{own = {.Variable}, colored = true, role = .Variable},
	{own = {.Template_Variable}, colored = true, role = .Variable},
	{own = {.Property}, colored = true, role = .Variable},
	{own = {.Selector_Class}, colored = true, role = .Variable},
	{own = {.Selector_Id}, colored = true, role = .Variable},
	{own = {.Selector_Attr}, colored = true, role = .Variable},
	{own = {.Selector_Pseudo}, colored = true, role = .Variable},
	// A preprocessor line, and a keyword in it.
	{own = {.Meta}, colored = true, role = .Preprocessor},
	{above = {.Meta}, own = {.Keyword}, colored = true, role = .Preprocessor},
	{own = {.Attr}, colored = true, role = .Attribute},
	{own = {.Attribute}, colored = true, role = .Attribute},
	{own = {.Link}, colored = true, role = .Url},
	// Plain again inside a color: code in a string, operators,
	// punctuation, parameters.
	{own = {.Subst}, colored = true, role = .Plain},
	{own = {.Operator}, colored = true, role = .Plain},
	{own = {.Punctuation}, colored = true, role = .Plain},
	{own = {.Params}, colored = true, role = .Plain},
	{own = {.Emphasis}, flags = {.Italic}},
	{own = {.Strong}, flags = {.Bold}},
	// The lines of a diff: a color, and a tint of it behind the line.
	{own = {.Addition}, colored = true, role = .Variable, flags = {.Added}},
	{own = {.Deletion}, colored = true, role = .String, flags = {.Deleted}},
}

// The role and the flags of text: of a run, and of a span for the spans
// in it.
Style :: struct {
	role:  extension.Role,
	flags: extension.Run_Flags,
}

// The style of a span with the classes `own`, inside the spans `above`
// (from the outside in), the innermost of which has the style `parent`.
// As a browser reads the style sheet: the color and the flags of the
// parent go down to the span; each rule that fits adds its flags; of
// the rules that fit and give a color, the one with the most classes in
// its selector wins, and of two with the same number the later one.
style_under :: proc(above: []Level, parent: Style, own: Scope) -> Style {
	style := parent
	best := -1
	best_weight := 0
	for &rule, i in RULES {
		if !(rule.own <= own) {
			continue
		}
		if rule.above != {} {
			// All the classes of `rule.above` on one span. With one class,
			// the classes of all the spans say it with no walk.
			inside := len(above) > 0 && rule.above <= above[len(above) - 1].inside
			if inside && card(rule.above) > 1 {
				inside = false
				for &level in above {
					if rule.above <= level.classes {
						inside = true
						break
					}
				}
			}
			if !inside {
				continue
			}
		}
		style.flags += rule.flags
		weight := card(rule.own) + card(rule.above)
		if rule.colored && weight >= best_weight {
			best, best_weight = i, weight
		}
	}
	if best >= 0 {
		style.role = RULES[best].role
	}
	return style
}
