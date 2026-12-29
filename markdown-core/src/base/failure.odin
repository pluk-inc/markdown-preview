package base

import "base:runtime"
import "core:strings"

Failure_Handler :: #type proc "c" (message: cstring)

failure_handler: Failure_Handler

core_context :: proc "contextless" () -> runtime.Context {
	c := runtime.default_context()
	c.assertion_failure_proc = fail
	return c
}

@(private)
fail :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
	if failure_handler != nil {
		room: [512]u8
		failure_handler(failure_message(room[:], prefix, message, loc))
	}
	runtime.default_assertion_contextless_failure_proc(prefix, message, loc)
}

@(private)
failure_message :: proc(room: []u8, prefix, message: string, loc: runtime.Source_Code_Location) -> cstring {
	BUILD_FOLDER :: "/mdcore-build/"
	file := loc.file_path
	if at := strings.index(file, BUILD_FOLDER); at >= 0 {
		file = file[at + len(BUILD_FOLDER):]
	} else {
		file = file[strings.last_index_byte(file, '/') + 1:]
	}
	b := strings.builder_from_bytes(room[:len(room) - 1])
	strings.write_string(&b, file)
	strings.write_byte(&b, ':')
	strings.write_int(&b, int(loc.line))
	strings.write_string(&b, ": ")
	strings.write_string(&b, prefix)
	if message != "" {
		strings.write_string(&b, ": ")
		strings.write_string(&b, message)
	}
	room[len(b.buf)] = 0
	return cstring(raw_data(room))
}
