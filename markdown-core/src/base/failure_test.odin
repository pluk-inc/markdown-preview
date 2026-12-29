package base

import "base:runtime"
import "core:strings"
import "core:testing"

@(test)
test_failure_message :: proc(t: ^testing.T) {
	room: [512]u8
	loc := runtime.Source_Code_Location{"/Users/someone/out/mdcore-build/src/layout/layout.odin", 12, 3, "lay_out"}
	testing.expect_value(
		t,
		failure_message(room[:], "Invalid slice indices", "4:2 is out of range 0..<3", loc),
		"src/layout/layout.odin:12: Invalid slice indices: 4:2 is out of range 0..<3",
	)
	loc.file_path = "/opt/odin/base/runtime/core.odin"
	testing.expect_value(t, failure_message(room[:], "panic", "", loc), "core.odin:12: panic")
	long := strings.repeat("x", 600, context.temp_allocator)
	testing.expect_value(t, len(failure_message(room[:], "panic", long, loc)), 511)
}
