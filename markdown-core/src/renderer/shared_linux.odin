package renderer

import gl "../../pkg/gles"
import "../base"
import "base:runtime"
import "core:sync"
import "core:sys/posix"

Shared_Image :: struct {
	width, height:         i32,
	fourcc:                u32,
	planes:                i32,
	modifier:              u64,
	fds, strides, offsets: [4]i32,
	release:               proc "c" (image: ^Shared_Image),
}

@(private)
Shared :: struct {
	using image:   Shared_Image,
	name, frame:   u32,
	egl_image:     rawptr,
}

@(private)
SHARED_FREE_MOST :: 3

@(private)
shared: struct {
	looked:     bool,
	off:        bool,
	query:      gl.Export_Query,
	export:     gl.Export,
	lock:       sync.Mutex,
	free, dead: [dynamic]^Shared,
	hidden:     bool,
}

@(private)
shared_take :: proc(w, h: i32) -> ^Shared {
	if !shared.looked {
		shared.looked = true
		shared.free.allocator = runtime.default_allocator()
		shared.dead.allocator = runtime.default_allocator()
		shared.query = cast(gl.Export_Query)gl.eglGetProcAddress("eglExportDMABUFImageQueryMESA")
		shared.export = cast(gl.Export)gl.eglGetProcAddress("eglExportDMABUFImageMESA")
		if !gl.egl_has(gpu.display, "EGL_MESA_image_dma_buf_export") || shared.query == nil || shared.export == nil {
			sync.atomic_store(&shared.off, true)
		}
	}
	if sync.atomic_load(&shared.off) {
		return nil
	}
	{
		sync.guard(&shared.lock)
		shared.hidden = false
		for image, i in shared.free {
			if image.width == w && image.height == h {
				ordered_remove(&shared.free, i)
				return image
			}
		}
		append(&shared.dead, ..shared.free[:])
		clear(&shared.free)
	}
	shared_bury()
	image := shared_make(w, h)
	if image == nil {
		sync.atomic_store(&shared.off, true)
	}
	return image
}

@(private)
shared_make :: proc(w, h: i32) -> ^Shared {
	s := new(Shared, runtime.default_allocator())
	if s == nil {
		return nil
	}
	s.width, s.height = w, h
	s.fds = -1
	s.release = shared_release
	gl.glGenTextures(1, &s.name)
	gl.glActiveTexture(gl.TEXTURE0)
	gl.glBindTexture(gl.TEXTURE_2D, s.name)
	gl.glTexStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, w, h)
	gl.glGenFramebuffers(1, &s.frame)
	gl.glBindFramebuffer(gl.FRAMEBUFFER, s.frame)
	gl.glFramebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, s.name, 0)
	whole := gl.glCheckFramebufferStatus(gl.FRAMEBUFFER) == gl.FRAMEBUFFER_COMPLETE
	if whole && !gpu_fault() {
		s.egl_image = gl.eglCreateImage(gpu.display, gpu.ctx, gl.EGL_GL_TEXTURE_2D, uintptr(s.name), nil)
	}
	fourcc: i32
	modifiers: [4]u64
	if s.egl_image == nil ||
	   shared.query(gpu.display, s.egl_image, &fourcc, &s.planes, nil) == 0 ||
	   s.planes < 1 || s.planes > 4 ||
	   shared.query(gpu.display, s.egl_image, nil, nil, &modifiers[0]) == 0 ||
	   shared.export(gpu.display, s.egl_image, &s.fds[0], &s.strides[0], &s.offsets[0]) == 0 ||
	   s.fds[0] < 0 {
		shared_free(s)
		gpu_fault()
		return nil
	}
	s.fourcc, s.modifier = u32(fourcc), modifiers[0]
	for i in 1 ..< s.planes {
		if s.fds[i] < 0 {
			s.fds[i] = i32(posix.fcntl(posix.FD(s.fds[i - 1]), .DUPFD_CLOEXEC, i32(0)))
			if s.fds[i] < 0 {
				shared_free(s)
				return nil
			}
		}
	}
	return s
}

@(private)
shared_free :: proc(s: ^Shared) {
	for fd in s.fds {
		if fd >= 0 {
			posix.close(posix.FD(fd))
		}
	}
	if s.egl_image != nil {
		gl.eglDestroyImage(gpu.display, s.egl_image)
	}
	gl.glDeleteFramebuffers(1, &s.frame)
	gl.glDeleteTextures(1, &s.name)
	free(s, runtime.default_allocator())
}

@(private)
shared_release :: proc "c" (image: ^Shared_Image) {
	context = base.core_context()
	hidden: bool
	{
		sync.guard(&shared.lock)
		append(&shared.free, cast(^Shared)image)
		if sync.atomic_load(&shared.off) {
			append(&shared.dead, ..shared.free[:])
			clear(&shared.free)
		} else if len(shared.free) > SHARED_FREE_MOST {
			append(&shared.dead, shared.free[0])
			ordered_remove(&shared.free, 0)
		}
		hidden = shared.hidden
	}
	if hidden {
		shared_empty()
	}
}

@(private)
shared_bury :: proc() {
	sync.guard(&shared.lock)
	for image in shared.dead {
		shared_free(image)
	}
	clear(&shared.dead)
}

@(private)
shared_empty :: proc() {
	sync.guard(&gpu.lock)
	{
		sync.guard(&shared.lock)
		shared.hidden = true
		append(&shared.dead, ..shared.free[:])
		clear(&shared.free)
		if len(shared.dead) == 0 {
			return
		}
	}
	if before, entered := gpu_enter(); entered {
		shared_bury()
		gpu_leave(before)
	}
}
