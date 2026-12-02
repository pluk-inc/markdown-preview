// Times the renders of the oracle's inputs: each one through `render_into`, as the app calls
// it. No upstream file.
//
//   odin run markdown-core/pkg/diagram/bench -o:speed -- [passes]
//
// Prints the first pass (each input rendered once, for the first time), then the mean and the
// median of one render over the later passes, and the inputs that take longest.
package diagram_bench

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:time"
import diagram ".."
import shared "../shared"

main :: proc() {
	passes := 50
	if len(os.args) > 1 {
		passes = strconv.parse_int(os.args[1]) or_else passes
	}
	// The first pass is timed apart from the later ones, so there must be one later pass.
	if passes < 2 {
		fmt.eprintln("passes must be 2 or more")
		os.exit(2)
	}
	diagram.register_all()
	for type in shared.Diagram_Type {
		if !diagram.registered(type) {
			continue
		}
		name := shared.DIAGRAM_TYPE_NAMES[type]
		path := fmt.tprintf("%s/../oracle/expected/%s.json", #directory, name)
		data, err := os.read_entire_file(path, context.allocator)
		if err != nil {
			fmt.eprintfln("no file %s", path)
			continue
		}
		doc, _ := json.parse(data)
		cases := doc.(json.Object)["cases"].(json.Array)
		sources := make([]string, len(cases))
		for c, i in cases {
			sources[i] = c.(json.Object)["source"].(json.String)
		}

		// times[i][p]: input i, pass p, in milliseconds.
		times := make([][]f64, len(sources))
		for &t in times {
			t = make([]f64, passes)
		}
		first_total: f64
		errors, bytes := 0, 0
		for p in 0 ..< passes {
			for source, i in sources {
				start := time.tick_now()
				svg, failed := diagram.render_into(source, {}, context.allocator)
				ms := time.duration_milliseconds(time.tick_since(start))
				times[i][p] = ms
				if p == 0 {
					first_total += ms
					bytes += len(svg)
					errors += failed != nil ? 1 : 0
				}
				delete(svg)
				diagram.error_free(failed, context.allocator)
			}
		}

		// The later passes: every render of every input.
		warm := make([dynamic]f64)
		medians := make([]f64, len(sources))
		for t, i in times {
			later := t[min(1, passes - 1):]
			append(&warm, ..later)
			sorted := slice.clone(later)
			slice.sort(sorted)
			medians[i] = sorted[len(sorted) / 2]
		}
		slice.sort(warm[:])
		mean: f64
		for ms in warm {
			mean += ms
		}
		mean /= f64(len(warm))
		Worst :: struct {
			index:  int,
			median: f64,
		}
		worst := make([]Worst, len(sources))
		for m, i in medians {
			worst[i] = {i, m}
		}
		slice.sort_by(worst, proc(a, b: Worst) -> bool {return a.median > b.median})

		fmt.printfln("%s: %d inputs (%d errors, %d bytes of SVG), %d passes", name, len(sources), errors, bytes, passes)
		fmt.printfln("  first pass: %.3f ms per diagram (%.1f ms in all)", first_total / f64(len(sources)), first_total)
		fmt.printfln("  later passes: mean %.3f ms, median %.3f ms per diagram", mean, warm[len(warm) / 2])
		for w in worst[:min(5, len(worst))] {
			fmt.printfln("  slow: case %d, median %.3f ms, %d bytes of source", w.index, w.median, len(sources[w.index]))
		}
	}
}
