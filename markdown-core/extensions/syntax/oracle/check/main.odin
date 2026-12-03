// A program for the oracle of the syntax colors, which `fuzz.mjs` runs:
//
//   check equal <file of expected runs> ...   the runs of each case of a
//       file as `make.mjs` writes it, and the first cases that differ
//   check speed <language> <file> ...         MB/s on 8 MB of the files
//
//   odin build markdown-core/extensions/syntax/oracle/check -o:speed -out:<program>
package check

import syntax "../.."
import "../../../../src/extension"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

Expected :: struct {
	language: string,
	cases:    []struct {
		name:   string,
		source: string,
		runs:   [][4]int,
	},
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: check equal <file> ... | check speed <language> <file> ...")
		os.exit(2)
	}
	switch os.args[1] {
	case "equal":
		bad := 0
		for path in os.args[2:] {
			bad += equal(path)
		}
		os.exit(bad > 0 ? 1 : 0)
	case "speed":
		if len(os.args) < 4 {
			fmt.eprintln("usage: check speed <language> <file> ...")
			os.exit(2)
		}
		speed(os.args[2], os.args[3:])
	}
}

// Compares each case of a file; gives the number of cases that differ.
equal :: proc(path: string) -> (bad: int) {
	data, read := os.read_entire_file(path, context.allocator)
	if read != nil {
		fmt.eprintfln("%s does not read", path)
		return 1
	}
	expected: Expected
	if err := json.unmarshal(data, &expected); err != nil {
		fmt.eprintfln("%s: %v", path, err)
		return 1
	}
	made := make([dynamic]extension.Run)
	for c in expected.cases {
		clear(&made)
		syntax.COLORS.runs(expected.language, c.source, &made)
		free_all(context.temp_allocator)
		for i in 0 ..< max(len(c.runs), len(made)) {
			want: [4]int = {-1, -1, -1, -1}
			got: [4]int = {-1, -1, -1, -1}
			if i < len(c.runs) {
				want = c.runs[i]
			}
			if i < len(made) {
				got = {int(made[i].start), int(made[i].end), int(made[i].role), int(transmute(u8)made[i].flags)}
			}
			if want == got {
				continue
			}
			bad += 1
			if bad <= 3 {
				at := want[0] >= 0 && (got[0] < 0 || want[0] <= got[0]) ? want[0] : got[0]
				fmt.printfln("%s %s: run %d at byte %d: expected %v, made %v, near %q", expected.language, c.name, i, at, want, got, c.source[max(at - 30, 0):min(at + 40, len(c.source))])
				if len(c.source) < 400 {
					fmt.printfln("  the text: %q", c.source)
				}
			}
			break
		}
	}
	fmt.printfln("%s: %d of %d equal", expected.language, len(expected.cases) - bad, len(expected.cases))
	return bad
}

speed :: proc(language: string, paths: []string) {
	b := strings.builder_make()
	for path in paths {
		data, read := os.read_entire_file(path, context.allocator)
		if read != nil {
			fmt.eprintfln("%s does not read", path)
			os.exit(1)
		}
		strings.write_string(&b, string(data))
		strings.write_byte(&b, '\n')
	}
	one := strings.to_string(b)
	source := strings.repeat(one, max(1, (8 << 20) / len(one)))
	made := make([dynamic]extension.Run)
	syntax.COLORS.runs(language, one, &made)
	best := max(f64)
	for _ in 0 ..< 5 {
		clear(&made)
		start := time.tick_now()
		syntax.COLORS.runs(language, source, &made)
		best = min(best, time.duration_seconds(time.tick_since(start)))
		free_all(context.temp_allocator)
	}
	fmt.printfln("%s: %.1f MB, %d runs, %.1f ms, %.0f MB/s", language, f64(len(source)) / (1 << 20), len(made), best * 1000, f64(len(source)) / (1 << 20) / best)
}
