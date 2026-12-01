// Port of src/text/entities.ts.
package diagram_shared

import "base:runtime"
import "core:strconv"
import "core:strings"

@(private = "file")
NAMED :: 
	"amp:38,lt:60,gt:62,quot:34,apos:39,nbsp:160,shy:173,iexcl:161,cent:162,pound:163,curren:164,yen:165,sect:167," +
	"copy:169,laquo:171,not:172,reg:174,deg:176,plusmn:177,sup2:178,sup3:179,micro:181,para:182,middot:183," +
	"sup1:185,raquo:187,frac14:188,frac12:189,frac34:190,iquest:191,times:215,divide:247,ndash:8211,mdash:8212," +
	"lsquo:8216,rsquo:8217,sbquo:8218,ldquo:8220,rdquo:8221,bdquo:8222,dagger:8224,Dagger:8225,bull:8226," +
	"hellip:8230,permil:8240,prime:8242,Prime:8243,lsaquo:8249,rsaquo:8250,euro:8364,trade:8482,larr:8592," +
	"uarr:8593,rarr:8594,darr:8595,harr:8596,lArr:8656,uArr:8657,rArr:8658,dArr:8659,hArr:8660,forall:8704," +
	"part:8706,exist:8707,empty:8709,nabla:8711,isin:8712,notin:8713,ni:8715,prod:8719,sum:8721,minus:8722," +
	"radic:8730,infin:8734,and:8743,or:8744,cap:8745,cup:8746,int:8747,there4:8756,sim:8764,cong:8773," +
	"asymp:8776,ne:8800,equiv:8801,le:8804,ge:8805,sub:8834,sup:8835,sube:8838,supe:8839,oplus:8853,otimes:8855," +
	"perp:8869,sdot:8901,loz:9674,spades:9824,clubs:9827,hearts:9829,diams:9830,check:10003,cross:10007," +
	"AMP:38,LT:60,GT:62,QUOT:34,lsqb:91,rsqb:93,lcub:123,rcub:125,verbar:124,VerticalLine:124,midast:42," +
	"DiacriticalGrave:96,Hat:94,UnderBar:95," +
	"equals:61,colon:58,semi:59,num:35,percnt:37,lpar:40,rpar:41,lbrack:91,rbrack:93,lbrace:123,rbrace:125," +
	"vert:124,sol:47,bsol:92,quest:63,excl:33,ast:42,plus:43,comma:44,period:46,dollar:36,commat:64,grave:96," +
	"hat:94,lowbar:95,tilde:126,Alpha:913,Beta:914,Gamma:915,Delta:916,Epsilon:917,Zeta:918,Eta:919,Theta:920," +
	"Iota:921,Kappa:922,Lambda:923,Mu:924,Nu:925,Xi:926,Omicron:927,Pi:928,Rho:929,Sigma:931,Tau:932," +
	"Upsilon:933,Phi:934,Chi:935,Psi:936,Omega:937,alpha:945,beta:946,gamma:947,delta:948,epsilon:949,zeta:950," +
	"eta:951,theta:952,iota:953,kappa:954,lambda:955,mu:956,nu:957,xi:958,omicron:959,pi:960,rho:961,sigmaf:962," +
	"sigma:963,tau:964,upsilon:965,phi:966,chi:967,psi:968,omega:969"

// The upstream builds the map on first use; the port builds it before main.
@(private = "file")
named: map[string]rune

@(init, private = "file")
init_named :: proc "contextless" () {
	context = runtime.default_context()
	pairs := NAMED
	for pair in strings.split_iterator(&pairs, ",") {
		at := strings.index_byte(pair, ':')
		n, _ := strconv.parse_int(pair[at + 1:])
		named[pair[:at]] = rune(n)
	}
}

@(private = "file")
lookup :: proc(name: string) -> (rune, bool) {
	r, ok := named[name]
	return r, ok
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
