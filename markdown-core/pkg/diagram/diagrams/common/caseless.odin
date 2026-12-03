// Port of src/diagrams/common/caseless.ts.
package diagram_common

// Whether `word`, written in lower case, is at `at`. Only ASCII letters match in either case,
// as with the `i` flag on a regular expression without the `u` flag.
word_at :: proc "contextless" (src: string, at: int, word: string) -> bool {
	for k in 0 ..< len(word) {
		if at + k >= len(src) {
			return false
		}
		c := src[at + k]
		w := word[k]
		if c != w && !(w >= 97 && w <= 122 && c == w - 32) {
			return false
		}
	}
	return true
}
