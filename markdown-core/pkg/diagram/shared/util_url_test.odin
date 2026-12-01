// Expected values come from the upstream TypeScript (src/util/url.ts), run with Node on the
// same inputs. Generated; to add a case, run the upstream function on it and copy the result.
package diagram_shared

import "core:testing"

@(private = "file")
URL_CASES := [?]struct {
	url: string,
	sanitized: string,
	safe: string,
	link: string,
	image: string,
	internal: bool,
	internal_about: bool,
} {
	{"https://example.com", "https://example.com/", "https://example.com/", "https://example.com/", "https://example.com/", true, false},
	{"http://EXAMPLE.com/Path?q=1#frag", "http://example.com/Path?q=1#frag", "http://example.com/Path?q=1#frag", "http://example.com/Path?q=1#frag", "http://example.com/Path?q=1#frag", true, false},
	{"click.html", "click.html", "click.html", "click.html", "click.html", true, true},
	{"./relative/path", "./relative/path", "./relative/path", "./relative/path", "./relative/path", true, true},
	{"/absolute/path", "/absolute/path", "/absolute/path", "/absolute/path", "/absolute/path", true, true},
	{"mailto:someone@example.com", "mailto:someone@example.com", "mailto:someone@example.com", "mailto:someone@example.com", "-", true, false},
	{"obsidian://open?vault=Notes&file=Idea", "obsidian://open?vault=Notes&file=Idea", "obsidian://open?vault=Notes&file=Idea", "-", "-", false, false},
	{"javascript:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"JaVaScRiPt:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"  javascript:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"java\nscript:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"jav&#x09;ascript:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"&#106;avascript:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"data:text/html,<script>alert(1)</script>", "about:blank", "about:blank", "-", "-", false, false},
	{"vbscript:msgbox(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"javascript&colon;alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"%6A%61%76%61%73%63%72%69%70%74:alert(1)", "about:blank", "about:blank", "-", "-", false, false},
	{"https://example.com/a b", "https://example.com/a%20b", "https://example.com/a%20b", "https://example.com/a%20b", "https://example.com/a%20b", true, false},
	{"http://", "about:blank", "about:blank", "-", "-", false, false},
	{"ftp://example.com/file", "ftp://example.com/file", "ftp://example.com/file", "-", "-", false, false},
	{"www.example.com", "www.example.com", "www.example.com", "www.example.com", "www.example.com", true, true},
	{"C:\\Users\\file.txt", "C:/Users/file.txt", "C:/Users/file.txt", "-", "-", false, false},
	{"\\\\server\\share", "\\\\server\\share", "\\\\server\\share", "-", "-", false, false},
	{"note name with spaces", "note name with spaces", "note name with spaces", "note name with spaces", "note name with spaces", true, true},
	{"#heading", "#heading", "#heading", "#heading", "#heading", true, true},
	{"?query=1", "?query=1", "?query=1", "?query=1", "?query=1", true, true},
	{"", "about:blank", "about:blank", "-", "-", false, false},
	{"about:blank", "about:blank", "about:blank", "-", "-", false, false},
	{"tel:+123456", "tel:+123456", "tel:+123456", "tel:+123456", "-", true, false},
	{"https://example.com/%E0%A4%A", "https://example.com/%E0%A4%A", "https://example.com/%E0%A4%A", "https://example.com/%E0%A4%A", "https://example.com/%E0%A4%A", true, false},
	{"obsidian://open?vault=V&file=A%26B%23C", "obsidian://open?vault=V&file=A%26B%23C", "obsidian://open?vault=V&file=A%26B%23C", "-", "-", false, false},
	{"https://example.com/?q=a%26b", "https://example.com/?q=a%26b", "https://example.com/?q=a%26b", "https://example.com/?q=a%26b", "https://example.com/?q=a%26b", true, false},
	{"mailto:a@example.com?subject=a%20b", "mailto:a@example.com?subject=a%20b", "mailto:a@example.com?subject=a%20b", "mailto:a@example.com?subject=a%20b", "-", true, false},
	{"Note%20name", "Note%20name", "Note%20name", "Note%20name", "Note%20name", true, true},
	{"./a%23b.html", "./a%23b.html", "./a%23b.html", "./a%23b.html", "./a%23b.html", true, true},
	{"fi%6ce:///etc/passwd", "fi%6ce:///etc/passwd", "fi%6ce:///etc/passwd", "-", "-", false, false},
	{"%2F%2Fevil.example/share", "%2F%2Fevil.example/share", "%2F%2Fevil.example/share", "-", "-", false, false},
	{"obs%69dian://open", "obs%69dian://open", "obs%69dian://open", "-", "-", false, false},
	{"http:example.com", "http://example.com/", "http://example.com/", "http://example.com/", "http://example.com/", true, false},
	{"https:\\\\example.com\\a\\..\\b", "https://example.com/b", "https://example.com/b", "https://example.com/b", "https://example.com/b", true, false},
	{"http://user:pa ss@Host.COM:80/x/./y/../z?a b#c d", "http://user:pa ss@Host.COM:80/x/./y/../z?a b#c d", "http://user:pa ss@Host.COM:80/x/./y/../z?a b#c d", "http://user:pa ss@Host.COM:80/x/./y/../z?a b#c d", "http://user:pa ss@Host.COM:80/x/./y/../z?a b#c d", true, false},
	{"https://h:443/", "https://h:443/", "https://h:443/", "https://h:443/", "https://h:443/", true, false},
	{"https://h:8443/", "https://h:8443/", "https://h:8443/", "https://h:8443/", "https://h:8443/", true, false},
	{"http://0x7f.1/", "http://127.0.0.1/", "http://127.0.0.1/", "http://127.0.0.1/", "http://127.0.0.1/", true, false},
	{"http://[::1:0:0:1]/", "http://[::1:0:0:1]/", "http://[::1:0:0:1]/", "http://[::1:0:0:1]/", "http://[::1:0:0:1]/", true, false},
	{"http://[2001:db8:0:0:1:0:0:1]/", "http://[2001:db8:0:0:1:0:0:1]/", "http://[2001:db8:0:0:1:0:0:1]/", "http://[2001:db8:0:0:1:0:0:1]/", "http://[2001:db8:0:0:1:0:0:1]/", true, false},
	{"http://[::ffff:192.168.0.1]/", "http://[::ffff:192.168.0.1]/", "http://[::ffff:192.168.0.1]/", "http://[::ffff:192.168.0.1]/", "http://[::ffff:192.168.0.1]/", true, false},
	// A known difference (js_url.odin): JavaScript gives "http://xn--bcher-kva.de/".
	{"http://b\u00fccher.de/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://\uff45\uff58\uff41\uff4d\uff50\uff4c\uff45.com/", "http://example.com/", "http://example.com/", "http://example.com/", "http://example.com/", true, false},
	{"http://x/\u00e9?\u00e9#\u00e9", "http://x/%C3%A9?%C3%A9#%C3%A9", "http://x/%C3%A9?%C3%A9#%C3%A9", "http://x/%C3%A9?%C3%A9#%C3%A9", "http://x/%C3%A9?%C3%A9#%C3%A9", true, false},
	{"http://x/a^b{c}`d|e", "http://x/a%5Eb%7Bc%7D%60d|e", "http://x/a%5Eb%7Bc%7D%60d|e", "http://x/a%5Eb%7Bc%7D%60d|e", "http://x/a%5Eb%7Bc%7D%60d|e", true, false},
	{"http://x/?a b\"<>`{}|^'", "http://x/?a%20b%22%3C%3E`{}|^%27", "http://x/?a%20b%22%3C%3E`{}|^%27", "http://x/?a%20b%22%3C%3E`{}|^%27", "http://x/?a%20b%22%3C%3E`{}|^%27", true, false},
	{"http://a@b@x/", "http://a%40b@x/", "http://a%40b@x/", "http://a%40b@x/", "http://a%40b@x/", true, false},
	{"http://09/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://x%41.com/", "http://xa.com/", "http://xa.com/", "http://xa.com/", "http://xa.com/", true, false},
	// A known difference: JavaScript gives "http://xn--zca.de/".
	{"http://\u00df.de/", "about:blank", "about:blank", "-", "-", false, false},
	// An `xn--` label that JavaScript refuses: empty, not Punycode, or Punycode of ASCII only.
	{"http://xn--/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://xn--a.com/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://XN--zz.com/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://a.xn--abc-/", "about:blank", "about:blank", "-", "-", false, false},
	// A known difference: JavaScript gives "http://xn--9ca.com/".
	{"http://xn--9ca.com/", "about:blank", "about:blank", "-", "-", false, false},
	// A known difference: JavaScript maps "e" and U+0301 to "é" (NFC), and gives "http://xn--9ca.com/".
	{"http://e\u0301.com/", "about:blank", "about:blank", "-", "-", false, false},
	// Mapped to ASCII exactly: ignored characters, ligatures, full stops, full-width forms.
	{"http://ex\u00adam\u200bple\ufe0f.com/", "http://example.com/", "http://example.com/", "http://example.com/", "http://example.com/", true, false},
	{"http://\ufb01x\u3002\uff23om/", "http://fix.com/", "http://fix.com/", "http://fix.com/", "http://fix.com/", true, false},
	{"http://a\uff0fb/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://x\u00adn--zz.com/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://1.2.3/", "http://1.2.0.3/", "http://1.2.0.3/", "http://1.2.0.3/", "http://1.2.0.3/", true, false},
	{"http://256.1/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://1.2.3.4.5/", "about:blank", "about:blank", "-", "-", false, false},
	{"http:/\\/x", "http://x/", "http://x/", "http://x/", "http://x/", true, false},
	{"http://x/%2e%2E/y", "http://x/y", "http://x/y", "http://x/y", "http://x/y", true, false},
	{"http://x/./", "http://x/", "http://x/", "http://x/", "http://x/", true, false},
	{"http://x/a/..", "http://x/", "http://x/", "http://x/", "http://x/", true, false},
	// A known difference: JavaScript gives "https://xn--wgv71a.jp/%E3%83%91%E3%82%B9".
	{"https://\u65e5\u672c.jp/\u30d1\u30b9", "about:blank", "about:blank", "-", "-", false, false},
	{"&#x26;#106;avascript:x", "#106;avascript:x", "about:blank", "#106;avascript:x", "#106;avascript:x", true, true},
	{"&#104;ttp://x", "http://x/", "http://x/", "http://x/", "http://x/", true, false},
	{"jav&#0000097;script:x", "about:blank", "about:blank", "-", "-", false, false},
	{"\u2028http:x", "http://x/", "http://x/", "http://x/", "http://x/", true, false},
	{"abc\u2028http:x", "about:blank", "about:blank", "-", "-", false, false},
	{"&newline;javascript:x", "about:blank", "about:blank", "-", "-", false, false},
	{"jav\\tascript:x", "about:blank", "about:blank", "-", "-", false, false},
	{"jav%5c%74ascript:x", "about:blank", "about:blank", "-", "-", false, false},
	{"java\u200bscript:x", "about:blank", "about:blank", "-", "-", false, false},
	{"&#65;&#66", "AB", "AB", "AB", "AB", true, true},
	{"http://x/\U0001f600", "http://x/%F0%9F%98%80", "http://x/%F0%9F%98%80", "http://x/%F0%9F%98%80", "http://x/%F0%9F%98%80", true, false},
	{"HTTPS:example.com", "https://example.com/", "https://example.com/", "https://example.com/", "https://example.com/", true, false},
	{"http\u0130:x", "http\u0130:x", "http\u0130:x", "http\u0130:x", "http\u0130:x", true, true},
	{"https://example.com:/x", "https://example.com:/x", "https://example.com:/x", "https://example.com:/x", "https://example.com:/x", true, false},
	{"http://[::1", "http://[::1", "http://[::1", "http://[::1", "http://[::1", true, false},
	{"http://x:99999/", "http://x:99999/", "http://x:99999/", "http://x:99999/", "http://x:99999/", true, false},
	{"http://x:12a/", "http://x:12a/", "http://x:12a/", "http://x:12a/", "http://x:12a/", true, false},
	{"%", "%", "%", "%", "%", true, true},
	{"%E0%A4%A", "%E0%A4%A", "%E0%A4%A", "%E0%A4%A", "%E0%A4%A", true, true},
	{"%C0%80", "%C0%80", "%C0%80", "%C0%80", "%C0%80", true, true},
	{"a%ED%A0%80b", "a%ED%A0%80b", "a%ED%A0%80b", "a%ED%A0%80b", "a%ED%A0%80b", true, true},
	{"%F0%9F%98%80:x", "%F0%9F%98%80:x", "%F0%9F%98%80:x", "%F0%9F%98%80:x", "%F0%9F%98%80:x", true, true},
	{"x&colon;y:z", "x&colon;y:z", "x:y:z", "x&colon;y:z", "x&colon;y:z", true, true},
	{"x&COLON;javascript", "x&COLON;javascript", "x&COLON;javascript", "x&COLON;javascript", "x&COLON;javascript", true, true},
	{"data&colon;text", "about:blank", "about:blank", "-", "-", false, false},
	{"&#55357;&#56832;:x", "\U0001f600:x", "\U0001f600:x", "\U0001f600:x", "\U0001f600:x", true, true},
	{"&#55357;x", "x", "x", "x", "x", true, true},
	{"a&#xD83D;b", "ab", "ab", "ab", "ab", true, true},
	{"&#65536;x", "x", "\U00010000x", "x", "x", true, true},
	{"&#0x41;b", "Ab", "Ab", "Ab", "Ab", true, true},
	{"&#1e2;c", "dc", "dc", "dc", "dc", true, true},
	{"&#Infinity;", "about:blank", "about:blank", "-", "-", false, false},
	{"&#_1;x", "x", "x", "x", "x", true, true},
	{"&#65601;y", "Ay", "\U00010041y", "Ay", "Ay", true, true},
	{"%E6%97%A5%E6%9C%AC", "%E6%97%A5%E6%9C%AC", "%E6%97%A5%E6%9C%AC", "%E6%97%A5%E6%9C%AC", "%E6%97%A5%E6%9C%AC", true, true},
	{"https://ex%20ample.com/", "about:blank", "about:blank", "-", "-", false, false},
	{"http://@x/", "http://x/", "http://x/", "http://x/", "http://x/", true, false},
	{"http://:@x/", "http://:@x/", "http://:@x/", "http://:@x/", "http://:@x/", true, false},
	{"http://u@/", "about:blank", "about:blank", "-", "-", false, false},
}

@(test)
test_url :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in URL_CASES {
		got := sanitize_url(c.url)
		testing.expectf(t, got == c.sanitized, "sanitize %q: got %q, want %q", c.url, got, c.sanitized)
		testing.expectf(t, safe_url(c.url) == c.safe, "safe %q: got %q, want %q", c.url, safe_url(c.url), c.safe)
		link, ok := link_url(got, {})
		testing.expectf(t, (ok ? link : "-") == c.link, "link %q: got %q, want %q", got, link, c.link)
		image, image_ok := image_url(got, {})
		testing.expectf(t, (image_ok ? image : "-") == c.image, "image %q", got)
		testing.expectf(t, internal_link(c.url, {}) == c.internal, "internal %q", c.url)
		testing.expectf(t, internal_link(c.url, {link_schemes = []string{"about"}}) == c.internal_about, "internal about %q", c.url)
	}
	links := make([dynamic]Link_Info)
	testing.expect_value(t, linked("<b/>", "https://x/", "n1", &links, {}, ` target="_blank"`), "<a href=\"https://x/\" target=\"_blank\" rel=\"noopener\"><b/></a>")
	testing.expect_value(t, linked("<b/>", "file:///x", "n2", &links, {}), "<b/>")
	testing.expect_value(t, linked("<b/>", "tel:1", "n3", &links, {link_rel = "", links = true}), "<a href=\"tel:1\"><b/></a>")
	testing.expect_value(t, linked("<b/>", "https://x/\"q", "n4", &links, {links = false}), "<b/>")
	testing.expect_value(t, len(links), 2)
	testing.expect_value(t, rel_attr({link_rel = "a\"b"}), " rel=\"a&quot;b\"")
	free_all(context.temp_allocator)
}
