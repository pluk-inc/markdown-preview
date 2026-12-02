// Port of src/text/entities.ts.
package diagram_shared

import "core:slice"
import "core:strings"

// The named entities, sorted by name (in bytes) for a binary search: a constant, so nothing is
// built when the app starts. The upstream builds a map on first use.
@(private = "file")
Named :: struct {
	name: string,
	code: rune,
}

@(private = "file")
NAMED := [?]Named {
	{"AMP", 38}, {"Alpha", 913}, {"Beta", 914}, {"Chi", 935}, {"Dagger", 8225}, {"Delta", 916},
	{"DiacriticalGrave", 96}, {"Epsilon", 917}, {"Eta", 919}, {"GT", 62}, {"Gamma", 915}, {"Hat", 94},
	{"Iota", 921}, {"Kappa", 922}, {"LT", 60}, {"Lambda", 923}, {"Mu", 924}, {"Nu", 925},
	{"Omega", 937}, {"Omicron", 927}, {"Phi", 934}, {"Pi", 928}, {"Prime", 8243}, {"Psi", 936},
	{"QUOT", 34}, {"Rho", 929}, {"Sigma", 931}, {"Tau", 932}, {"Theta", 920}, {"UnderBar", 95},
	{"Upsilon", 933}, {"VerticalLine", 124}, {"Xi", 926}, {"Zeta", 918}, {"alpha", 945}, {"amp", 38},
	{"and", 8743}, {"apos", 39}, {"ast", 42}, {"asymp", 8776}, {"bdquo", 8222}, {"beta", 946},
	{"bsol", 92}, {"bull", 8226}, {"cap", 8745}, {"cent", 162}, {"check", 10003}, {"chi", 967},
	{"clubs", 9827}, {"colon", 58}, {"comma", 44}, {"commat", 64}, {"cong", 8773}, {"copy", 169},
	{"cross", 10007}, {"cup", 8746}, {"curren", 164}, {"dArr", 8659}, {"dagger", 8224},
	{"darr", 8595}, {"deg", 176}, {"delta", 948}, {"diams", 9830}, {"divide", 247}, {"dollar", 36},
	{"empty", 8709}, {"epsilon", 949}, {"equals", 61}, {"equiv", 8801}, {"eta", 951}, {"euro", 8364},
	{"excl", 33}, {"exist", 8707}, {"forall", 8704}, {"frac12", 189}, {"frac14", 188},
	{"frac34", 190}, {"gamma", 947}, {"ge", 8805}, {"grave", 96}, {"gt", 62}, {"hArr", 8660},
	{"harr", 8596}, {"hat", 94}, {"hearts", 9829}, {"hellip", 8230}, {"iexcl", 161}, {"infin", 8734},
	{"int", 8747}, {"iota", 953}, {"iquest", 191}, {"isin", 8712}, {"kappa", 954}, {"lArr", 8656},
	{"lambda", 955}, {"laquo", 171}, {"larr", 8592}, {"lbrace", 123}, {"lbrack", 91}, {"lcub", 123},
	{"ldquo", 8220}, {"le", 8804}, {"lowbar", 95}, {"loz", 9674}, {"lpar", 40}, {"lsaquo", 8249},
	{"lsqb", 91}, {"lsquo", 8216}, {"lt", 60}, {"mdash", 8212}, {"micro", 181}, {"midast", 42},
	{"middot", 183}, {"minus", 8722}, {"mu", 956}, {"nabla", 8711}, {"nbsp", 160}, {"ndash", 8211},
	{"ne", 8800}, {"ni", 8715}, {"not", 172}, {"notin", 8713}, {"nu", 957}, {"num", 35},
	{"omega", 969}, {"omicron", 959}, {"oplus", 8853}, {"or", 8744}, {"otimes", 8855}, {"para", 182},
	{"part", 8706}, {"percnt", 37}, {"period", 46}, {"permil", 8240}, {"perp", 8869}, {"phi", 966},
	{"pi", 960}, {"plus", 43}, {"plusmn", 177}, {"pound", 163}, {"prime", 8242}, {"prod", 8719},
	{"psi", 968}, {"quest", 63}, {"quot", 34}, {"rArr", 8658}, {"radic", 8730}, {"raquo", 187},
	{"rarr", 8594}, {"rbrace", 125}, {"rbrack", 93}, {"rcub", 125}, {"rdquo", 8221}, {"reg", 174},
	{"rho", 961}, {"rpar", 41}, {"rsaquo", 8250}, {"rsqb", 93}, {"rsquo", 8217}, {"sbquo", 8218},
	{"sdot", 8901}, {"sect", 167}, {"semi", 59}, {"shy", 173}, {"sigma", 963}, {"sigmaf", 962},
	{"sim", 8764}, {"sol", 47}, {"spades", 9824}, {"sub", 8834}, {"sube", 8838}, {"sum", 8721},
	{"sup", 8835}, {"sup1", 185}, {"sup2", 178}, {"sup3", 179}, {"supe", 8839}, {"tau", 964},
	{"there4", 8756}, {"theta", 952}, {"tilde", 126}, {"times", 215}, {"trade", 8482}, {"uArr", 8657},
	{"uarr", 8593}, {"upsilon", 965}, {"verbar", 124}, {"vert", 124}, {"xi", 958}, {"yen", 165},
	{"zeta", 950},
}

@(private = "file")
lookup :: proc(name: string) -> (rune, bool) {
	i, found := slice.binary_search_by(NAMED[:], name, proc(e: Named, name: string) -> slice.Ordering {
		return e.name < name ? .Less : e.name > name ? .Greater : .Equal
	})
	return found ? NAMED[i].code : 0, found
}

// `n` is the value of the digits, or -1 when it is past U+10FFFF.
@(private = "file")
code_point :: proc "contextless" (n: int) -> (rune, bool) {
	if n > 0 && n <= 0x10ffff && (n < 0xd800 || n > 0xdfff) {
		return rune(n), true
	}
	return 0, false
}

ENTITY_OPEN :: "ﬂ°"
ENTITY_CLOSE :: "¶ß"

// Mermaid's placeholders run from `ﬂ°` to `¶ß`, with a second `°` marking a numeric code. Like Mermaid, turn them
// back into entities, so that each code is decoded once.
@(private = "file")
restore_placeholders :: proc(text: string) -> string {
	// Byte lengths: `ﬂ` is three, `°`, `¶` and `ß` are two each.
	b := strings.builder_make()
	last := 0
	from := strings.index(text, ENTITY_OPEN)
	for from != -1 {
		stop := index_from(text, "¶", from + 5)
		if stop == -1 {
			break
		}
		if strings.has_prefix(text[stop + 2:], "ß") {
			numeric := strings.has_prefix(text[from + 5:], "°")
			strings.write_string(&b, text[last:from])
			strings.write_string(&b, numeric ? "&#" : "&")
			strings.write_string(&b, text[from + (numeric ? 7 : 5):stop])
			strings.write_byte(&b, ';')
			last = stop + 4
		}
		from = index_from(text, ENTITY_OPEN, stop + 2)
	}
	if last == 0 {
		return text
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// `text.indexOf(needle, from)` in bytes.
index_from :: proc(text: string, needle: string, from: int) -> int {
	if from > len(text) {
		return -1
	}
	i := strings.index(text[from:], needle)
	return i == -1 ? -1 : from + i
}

// /ﬂ°°?(\w+)¶ß/g, replaced by `#$1;`.
written_codes :: proc(text: string) -> string {
	if !strings.contains(text, ENTITY_CLOSE) {
		return text
	}
	b := strings.builder_make()
	last := 0
	from := strings.index(text, ENTITY_OPEN)
	for from != -1 {
		i := from + 5
		if strings.has_prefix(text[i:], "°") && i + 2 < len(text) && is_word(rune(text[i + 2])) {
			i += 2
		}
		start := i
		for i < len(text) && is_word(rune(text[i])) {
			i += 1
		}
		if i > start && strings.has_prefix(text[i:], ENTITY_CLOSE) {
			strings.write_string(&b, text[last:from])
			strings.write_byte(&b, '#')
			strings.write_string(&b, text[start:i])
			strings.write_byte(&b, ';')
			last = i + 4
			from = index_from(text, ENTITY_OPEN, last)
		} else {
			from = index_from(text, ENTITY_OPEN, from + 3)
		}
	}
	if last == 0 {
		return text
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// Turns Mermaid's `#35;` / `#quot;` codes (as hidden by encodeEntities) and HTML entities into characters.
decode_entities :: proc(text: string) -> string {
	text := text
	if strings.contains(text, ENTITY_CLOSE) {
		text = restore_placeholders(text)
	}
	if strings.index_byte(text, '&') == -1 {
		return text
	}
	// /&(?:#(\d+)|#[xX]([0-9a-fA-F]+)|(\w+));/g
	b := strings.builder_make()
	last := 0
	i := 0
	for i < len(text) {
		if text[i] != '&' {
			i += 1
			continue
		}
		end, r, ok := match_entity(text, i)
		if end == -1 {
			i += 1
			continue
		}
		strings.write_string(&b, text[last:i])
		if ok {
			strings.write_rune(&b, r)
		} else {
			strings.write_string(&b, text[i:end])
		}
		last = end
		i = end
	}
	if last == 0 {
		return text
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// The entity at `text[at] == '&'`: where it ends (-1 for none), and its character, or false
// to keep it as written.
@(private = "file")
match_entity :: proc(text: string, at: int) -> (end: int, r: rune, ok: bool) {
	i := at + 1
	if i < len(text) && text[i] == '#' {
		// #(\d+);
		j := i + 1
		n := 0
		for j < len(text) && is_digit(rune(text[j])) {
			n = n > 0x10ffff ? n : n * 10 + int(text[j] - '0')
			j += 1
		}
		if j > i + 1 && j < len(text) && text[j] == ';' {
			r, ok = code_point(n > 0x10ffff ? -1 : n)
			return j + 1, r, ok
		}
		// #[xX]([0-9a-fA-F]+);
		if i + 1 < len(text) && (text[i + 1] == 'x' || text[i + 1] == 'X') {
			j = i + 2
			n = 0
			for j < len(text) && is_hex(rune(text[j])) {
				c := text[j]
				d := int(c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10)
				n = n > 0x10ffff ? n : n * 16 + d
				j += 1
			}
			if j > i + 2 && j < len(text) && text[j] == ';' {
				r, ok = code_point(n > 0x10ffff ? -1 : n)
				return j + 1, r, ok
			}
		}
		return -1, 0, false
	}
	// (\w+);
	j := i
	for j < len(text) && is_word(rune(text[j])) {
		j += 1
	}
	if j > i && j < len(text) && text[j] == ';' {
		r, ok = lookup(text[i:j])
		return j + 1, r, ok
	}
	return -1, 0, false
}
