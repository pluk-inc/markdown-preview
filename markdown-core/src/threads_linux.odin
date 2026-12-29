package mdcore

import "base"
import "base:runtime"

@(export)
mdcore_thread_end :: proc "c" () {
	context = base.core_context()
	runtime.run_thread_local_cleaners()
}
