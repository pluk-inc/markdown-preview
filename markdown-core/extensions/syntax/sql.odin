// The grammar of SQL: a port of `src/languages/sql.js` of the upstream.
// The grammar has no case.
package syntax

@(private = "file")
LITERALS := [?]string {
	"true", "false", "unknown",
}

@(private = "file")
MULTI_WORD_TYPES := [?]string {
	"double precision", "large object", "with timezone", "without timezone",
}

@(private = "file")
TYPES := [?]string {
	"bigint", "binary", "blob", "boolean", "char", "character", "clob", "date", "dec", "decfloat",
	"decimal", "float", "int", "integer", "interval", "nchar", "nclob", "national", "numeric", "real",
	"row", "smallint", "time", "timestamp", "varchar", "varying", "varbinary",
}

@(private = "file")
NON_RESERVED_WORDS := [?]string {
	"add", "asc", "collation", "desc", "final", "first", "last", "view",
}

@(private = "file")
RESERVED_WORDS := [?]string {
	"abs", "acos", "all", "allocate", "alter", "and", "any", "are", "array", "array_agg",
	"array_max_cardinality", "as", "asensitive", "asin", "asymmetric", "at", "atan", "atomic",
	"authorization", "avg", "begin", "begin_frame", "begin_partition", "between", "bigint", "binary",
	"blob", "boolean", "both", "by", "call", "called", "cardinality", "cascaded", "case", "cast",
	"ceil", "ceiling", "char", "char_length", "character", "character_length", "check", "classifier",
	"clob", "close", "coalesce", "collate", "collect", "column", "commit", "condition", "connect",
	"constraint", "contains", "convert", "copy", "corr", "corresponding", "cos", "cosh", "count",
	"covar_pop", "covar_samp", "create", "cross", "cube", "cume_dist", "current", "current_catalog",
	"current_date", "current_default_transform_group", "current_path", "current_role", "current_row",
	"current_schema", "current_time", "current_timestamp", "current_path", "current_role",
	"current_transform_group_for_type", "current_user", "cursor", "cycle", "date", "day",
	"deallocate", "dec", "decimal", "decfloat", "declare", "default", "define", "delete",
	"dense_rank", "deref", "describe", "deterministic", "disconnect", "distinct", "double", "drop",
	"dynamic", "each", "element", "else", "empty", "end", "end_frame", "end_partition", "end-exec",
	"equals", "escape", "every", "except", "exec", "execute", "exists", "exp", "external", "extract",
	"false", "fetch", "filter", "first_value", "float", "floor", "for", "foreign", "frame_row",
	"free", "from", "full", "function", "fusion", "get", "global", "grant", "group", "grouping",
	"groups", "having", "hold", "hour", "identity", "in", "indicator", "initial", "inner", "inout",
	"insensitive", "insert", "int", "integer", "intersect", "intersection", "interval", "into", "is",
	"join", "json_array", "json_arrayagg", "json_exists", "json_object", "json_objectagg",
	"json_query", "json_table", "json_table_primitive", "json_value", "lag", "language", "large",
	"last_value", "lateral", "lead", "leading", "left", "like", "like_regex", "listagg", "ln",
	"local", "localtime", "localtimestamp", "log", "log10", "lower", "match", "match_number",
	"match_recognize", "matches", "max", "member", "merge", "method", "min", "minute", "mod",
	"modifies", "module", "month", "multiset", "national", "natural", "nchar", "nclob", "new", "no",
	"none", "normalize", "not", "nth_value", "ntile", "null", "nullif", "numeric", "octet_length",
	"occurrences_regex", "of", "offset", "old", "omit", "on", "one", "only", "open", "or", "order",
	"out", "outer", "over", "overlaps", "overlay", "parameter", "partition", "pattern", "per",
	"percent", "percent_rank", "percentile_cont", "percentile_disc", "period", "portion", "position",
	"position_regex", "power", "precedes", "precision", "prepare", "primary", "procedure", "ptf",
	"range", "rank", "reads", "real", "recursive", "ref", "references", "referencing", "regr_avgx",
	"regr_avgy", "regr_count", "regr_intercept", "regr_r2", "regr_slope", "regr_sxx", "regr_sxy",
	"regr_syy", "release", "result", "return", "returns", "revoke", "right", "rollback", "rollup",
	"row", "row_number", "rows", "running", "savepoint", "scope", "scroll", "search", "second",
	"seek", "select", "sensitive", "session_user", "set", "show", "similar", "sin", "sinh", "skip",
	"smallint", "some", "specific", "specifictype", "sql", "sqlexception", "sqlstate", "sqlwarning",
	"sqrt", "start", "static", "stddev_pop", "stddev_samp", "submultiset", "subset", "substring",
	"substring_regex", "succeeds", "sum", "symmetric", "system", "system_time", "system_user",
	"table", "tablesample", "tan", "tanh", "then", "time", "timestamp", "timezone_hour",
	"timezone_minute", "to", "trailing", "translate", "translate_regex", "translation", "treat",
	"trigger", "trim", "trim_array", "true", "truncate", "uescape", "union", "unique", "unknown",
	"unnest", "update", "upper", "user", "using", "value", "values", "value_of", "var_pop",
	"var_samp", "varbinary", "varchar", "varying", "versioning", "when", "whenever", "where",
	"width_bucket", "window", "with", "within", "without", "year",
}

@(private = "file")
RESERVED_FUNCTIONS := [?]string {
	"abs", "acos", "array_agg", "asin", "atan", "avg", "cast", "ceil", "ceiling", "coalesce", "corr",
	"cos", "cosh", "count", "covar_pop", "covar_samp", "cume_dist", "dense_rank", "deref", "element",
	"exp", "extract", "first_value", "floor", "json_array", "json_arrayagg", "json_exists",
	"json_object", "json_objectagg", "json_query", "json_table", "json_table_primitive", "json_value",
	"lag", "last_value", "lead", "listagg", "ln", "log", "log10", "lower", "max", "min", "mod",
	"nth_value", "ntile", "nullif", "percent_rank", "percentile_cont", "percentile_disc", "position",
	"position_regex", "power", "rank", "regr_avgx", "regr_avgy", "regr_count", "regr_intercept",
	"regr_r2", "regr_slope", "regr_sxx", "regr_sxy", "regr_syy", "row_number", "sin", "sinh", "sqrt",
	"stddev_pop", "stddev_samp", "substring", "substring_regex", "sum", "tan", "tanh", "translate",
	"translate_regex", "treat", "trim", "trim_array", "unnest", "upper", "value_of", "var_pop",
	"var_samp", "width_bucket",
}

@(private = "file")
POSSIBLE_WITHOUT_PARENS := [?]string {
	"current_catalog", "current_date", "current_default_transform_group", "current_path",
	"current_role", "current_schema", "current_transform_group_for_type", "current_user",
	"session_user", "system_time", "system_user", "current_time", "localtime", "current_timestamp",
	"localtimestamp",
}

@(private = "file")
COMBOS := [?]string {
	"create table", "insert into", "primary key", "foreign key", "not null", "alter table",
	"add constraint", "grouping sets", "on overflow", "character set", "respect nulls",
	"ignore nulls", "nulls first", "nulls last", "depth first", "breadth first",
}

// `@[a-z0-9][a-z0-9_]*`
@(private = "file")
variable_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '@' || !(is_letter(text[at + 1]) || is_digit(text[at + 1])) {
		return at, false
	}
	end = word_end(text, at + 2)
	return end, true
}

// `[-+*/=%^~]|&&?|\|\|?|!=?|<(?:=>?|<|>)?|>[>=]?`
@(private = "file")
operator_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	next: u8
	if at + 1 < len(text) {
		next = text[at + 1]
	}
	switch text[at] {
	case '-', '+', '*', '/', '=', '%', '^', '~':
		return at + 1, true
	case '&':
		return at + (next == '&' ? 2 : 1), true
	case '|':
		return at + (next == '|' ? 2 : 1), true
	case '!':
		return at + (next == '=' ? 2 : 1), true
	case '<':
		if next == '=' {
			return at + (at + 2 < len(text) && text[at + 2] == '>' ? 3 : 2), true
		}
		return at + (next == '<' || next == '>' ? 2 : 1), true
	case '>':
		return at + (next == '>' || next == '=' ? 2 : 1), true
	}
	return at, false
}

// `\b(?:` the functions `)\s*\(`: a call of a function of the language.
// When the text after a name does not fit, the next name is tried, as
// the expression does.
@(private = "file")
function_call :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !word_boundary(text, at) {
		return at, false
	}
	index := m.pattern.index
	b := lower(text[at])
	for word in index.words[index.range[b][0]:index.range[b][1]] {
		name := fold_end(text, at, word, .ASCII)
		if name < 0 {
			continue
		}
		end = skip_spaces(text, name)
		if end < len(text) && text[end] == '(' {
			return end + 1, true
		}
	}
	return at, false
}

// `kws_to_regex`: `\b(?:` the words `)\b`, where the space of each word
// is `\s+`. Each word of the pattern is two words with one space
// between.
@(private = "file")
two_words :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	for word in m.pattern.words {
		space := 0
		for word[space] != ' ' {
			space += 1
		}
		first := fold_end(text, at, word[:space], .ASCII)
		if first < 0 {
			continue
		}
		second := skip_spaces(text, first)
		if second == first {
			continue
		}
		end = fold_end(text, second, word[space + 1:], .ASCII)
		if end >= 0 && word_boundary(text, end) {
			return end, true
		}
	}
	return at, false
}

// `[{}]|<\/`
@(private = "file")
illegal_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && (text[at] == '{' || text[at] == '}') {
		return at + 1, true
	}
	if has_at(text, at, "</") {
		return at + 2, true
	}
	return at, false
}

// `\b[\w\.]+`: what a keyword can be.
@(private = "file")
keyword_pattern :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	end = at
	for end < len(text) && (is_word(text[end]) || text[end] == '.') {
		end += 1
	}
	return end, end > at
}

sql :: proc(shared: ^Common) -> ^Mode {
	COMMENT_MODE := COMMENT(lit("--"), LINE_END)
	STRING := mode({scope = {.String}, variants = variants({begin = lit("'"), end = lit("'"), contains = list(mode({begin = lit("''")}))})})
	QUOTED_IDENTIFIER := mode({begin = lit(`"`), end = lit(`"`), contains = list(mode({begin = lit(`""`)}))})

	FUNCTIONS := RESERVED_FUNCTIONS[:]

	// The reserved and the other words that are not the name of a
	// function.
	all_words := make([dynamic]string)
	for list in ([2][]string{RESERVED_WORDS[:], NON_RESERVED_WORDS[:]}) {
		word: for keyword in list {
			for function in RESERVED_FUNCTIONS {
				if function == keyword {
					continue word
				}
			}
			append(&all_words, keyword)
		}
	}
	KEYWORDS := all_words[:]

	VARIABLE := mode({scope = {.Variable}, begin = {match = variable_match, first = set("@")}})
	OPERATOR := mode({scope = {.Operator}, begin = {match = operator_match, first = set("\\-+*/=%^~&|!<>")}})
	FUNCTION_CALL := mode(
		{
			begin = {match = function_call, before = .Word, first = first_of_words(FUNCTIONS), index = word_index(FUNCTIONS, true)},
			keywords = keywords({scope = {.Built_In}, words = FUNCTIONS}),
		},
	)
	MULTI_WORD_KEYWORDS := mode({scope = {.Keyword}, begin = {match = two_words, before = .Word, first = first_of_words(COMBOS[:]), words = COMBOS[:]}})

	return mode(
		{
			case_insensitive = true,
			// does not include {} or HTML tags `</`
			illegal = {match = illegal_match, first = set("{}<")},
			keywords = keywords(
				{scope = {.Keyword}, words = KEYWORDS},
				{scope = {.Literal}, words = LITERALS[:]},
				{scope = {.Type}, words = TYPES[:]},
				{scope = {.Built_In}, words = POSSIBLE_WITHOUT_PARENS[:]},
				pattern = {match = keyword_pattern, first = set("\\w.")},
			),
			contains = list(
				mode({scope = {.Type}, begin = {match = two_words, before = .Word, first = first_of_words(MULTI_WORD_TYPES[:]), words = MULTI_WORD_TYPES[:]}}),
				MULTI_WORD_KEYWORDS,
				FUNCTION_CALL,
				VARIABLE,
				STRING,
				QUOTED_IDENTIFIER,
				shared.C_NUMBER_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				COMMENT_MODE,
				OPERATOR,
			),
		},
	)
}
