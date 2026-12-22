// The renderer draws quads on the GPU. This file says what a backend must
// have; `metal_darwin.odin` is the backend for Apple systems.
//
// A backend defines the type `Renderer` and these procedures:
//
//   init(r, surface)          surface: what the host gives to draw into
//                             (a CAMetalLayer for Metal); nil for none
//                             (paper): then it makes no GPU object and
//                             has no size, `resize` and `set_selection`
//                             do nothing, and the caller makes no frame
//                             (no `set_display`, `set_overlay`, or
//                             `sync_atlases`)
//   has_surface(r) -> bool    it has one
//   destroy(r)
//   resize(r, width, height, scale)        points, and the backing scale
//   set_display(r, rects, glyphs, pictures)  replaces the display list
//   picture_make(pixels, w, h, stride)     a copy of the pixels of a picture
//                                          (premultiplied BGRA) for the GPU
//   picture_drop(picture)                  frees them; a frame that began
//                                          before still draws them
//   set_selection(r, quads)                replaces the selection highlight
//   set_overlay(r, quads)                  replaces what is drawn over the
//                                          page for a short time (the bounce
//                                          of a match of Find)
//   sync_atlases(r, cache)                 uploads the glyph pixels that changed
//   frame_begin(r, scroll_px) -> Frame     all that one frame draws, with its
//                                          own references; scroll from the
//                                          origin of the display list, in
//                                          pixels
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
// `picture_make` and `picture_drop` come from any thread, with no renderer
// and no lock. A backend whose GPU calls belong to one thread keeps the
// work for its next frame.
//
// `pictures.odin` keeps the pictures. For it a backend has the type
// `Picture_Pixels` (nil for none) and `using store: Picture_Store` in its
// `Renderer`. Its `set_display` calls `picture_quads` each time, also with
// no picture (the call counts the display lists), and clears `draws` when
// it has no quads to draw them with. Its `frame_begin` looks up the pixels
// of each draw by number, because they can change with no new display
// list. Its `destroy` calls `pictures_destroy`.
//
// A frame draws the rectangles, then the selection, then the pictures,
// then the glyphs, then the overlay. The
// two steps are apart so that the caller can let other threads use the
// view's state while the frame waits for the display.
package renderer
