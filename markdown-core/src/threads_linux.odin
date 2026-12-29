package mdcore

import "base:runtime"

@(export)
mdcore_thread_end :: proc "c" () {
	context = runtime.default_context()
	runtime.run_thread_local_cleaners()
}
