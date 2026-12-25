// The renderer draws quads on the GPU. This file says what a backend must
// have; `metal_darwin.odin` is the backend for Apple systems, and
// `gl_linux.odin` the one for Linux. What needs no GPU is shared: the
// pictures (`pictures.odin`), a frame and its bands (`frame.odin`), and
// paper (`paper.odin`, which says what a backend of paper has).
//
// A backend defines the type `Renderer` and these procedures:
//
//   init(r, surface)          surface: what the host gives to draw into
//                             (a CAMetalLayer for Metal, an
//                             mdcore_surface on Linux); nil for none
//                             (paper): then it makes no GPU object and
//                             has no size, `resize` and `set_selection`
//                             do nothing, and the caller makes no frame
//                             (no `set_display`, `set_overlay`, or
//                             `sync_atlases`)
//   has_surface(r) -> bool    it has one
//   resize(r, width, height, scale)        points, and the backing scale
//   buffer_make(quads)        a buffer of quads (the type `Buffer`), nil
//                             with no memory
//   texture_make(kind, w, h)  a texture (the type `Texture`), nil with no
//                             memory
//   texture_write(texture, y, rows, row_size, stride, pixels) -> bool
//   object_retain(object), object_release(object)
//   picture_make(pixels, w, h, stride)     the pixels of a picture
//                                          (premultiplied BGRA) on the GPU
//   picture_drop(picture)                  frees them
//   has_size(r) -> bool                    the surface has a size
//   drawable_wait(r) -> Drawable           waits for a free image of the
//                                          surface to draw a frame into
//                                          (nil: none), and keeps it
//   drawable_drop(drawable)                gives back one that no frame took
//   release_drawables(r)                   lets the surface give all its
//                                          images back to the system
//   frame_draw(frame, with_window, d)      draws it into `d` (one of
//                                          drawable_wait, which it takes)
//                                          and sends it to the display
//
// The type `Drawable` is the backend's image of the surface.
//
// `frame.odin` has destroy, sync_atlases (uploads the glyph pixels that
// changed), set_display (replaces the display list), set_selection
// (the selection highlight), set_overlay (what is drawn over the page for a
// short time, the bounce of a match of Find), and frame_begin (all that
// one frame draws, with its own references; its scroll is from the origin
// of the display list, in pixels).
//
// A frame draws the rectangles, then the selection, then the pictures,
// then the glyphs, then the overlay. The
// two steps are apart so that the caller can let other threads use the
// view's state while the frame waits for the display.
package renderer
