# The render loop and the host view — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has frames, threads, drawables, the glyph atlas, and what the Swift host owns.

## Rules for the code

- The Swift host owns the view, the scroll position, and the events. The
  scroll bar is AppKit's: an `NSScrollView` that paints the page color,
  with the Metal layer in its document view, over the part that shows
  (`NativeRendererView.placeCanvas`). The system makes the edge under
  the toolbar and the tab bar from the content and the background of a
  scroll view only: a layer behind the scroll view showed through the
  tab bar, and a scroll view with no background has a plain header with
  no blur of the page when the tab bar shows.
- The host draws one frame for each refresh of the display, never one for
  each event. An event calls `setNeedsDraw()`, which asks the render loop
  (`NativeRenderLoop`) for a frame at the scroll offset; a newer request
  replaces one that is not drawn yet.
- The render loop's clock is a `CVDisplayLink`, and frames are drawn on
  its thread. Do not change it for a display link from AppKit
  (`NSView.displayLink`, and the ones of a window or a screen), for two
  reasons, each measured on a 120 Hz display (see Numbers). On macOS
  27.0.1 those fired 64 times a second whatever rate they were asked
  for, and `CVDisplayLink` 130. On macOS 27.2.1 they fire 120 times, but
  at the start of a refresh, before the app handles the scroll event of
  that refresh, where `CVDisplayLink` calls about 5 ms into it: a step
  of a scroll comes to the screen one refresh later with them (15 ms
  against 6.7; `BENCHMARKS.md`, "The clock of the render loop").
  `CAMetalDisplayLink` has the full rate, but most of its frames did not
  reach the screen for a window that is not in front, and its callbacks
  stopped with a transparent layer. `CVDisplayLink` is deprecated since
  macOS 15; a `@diagnose` on the class of the loop stops the
  warnings of the build.
- `isFlipped` of the page and of the views around it is `nonisolated`:
  the performance HUD of Metal (`MTL_HUD_ENABLED=1`) reads the safe area
  of the view on a queue of Metal, and AppKit asks each view up the
  tree. A getter of the main actor ends the app there (#981).
- Frames run off the main thread, and the layout that they need runs
  in them. A draw can wait for a
  drawable and can make glyph bitmaps, and on the main thread that held
  scroll events: a scroll took up to twice its time (see Numbers). Only a
  frame that must be there with the window's (the first frame, a new
  size, a new style) is drawn on the main thread itself, and goes to the
  screen with that thread's Core Animation transaction
  (`mdcore_draw_with_window`). A frame that is presented at once shows one
  step before the window's new size and before the views that AppKit
  moves; keep this frame in the transaction.
- The render loop draws nothing while such a frame waits for the end
  of the turn (`NativeRenderLoop.windowFramePending`, cleared by a run
  loop observer after the one of Core Animation), and that frame waits
  for a frame of the loop in progress (`frameLock`). A frame of the loop
  is presented at once: drawn after the main thread's frame, it would
  show first and then be covered by the older one. With two drawables
  the layer kept that order by itself; with three it does not.
- That observer is added in the turn of the frame, which can be in the
  callout of the run loop's observers (the commit of Core Animation ran
  there on older systems; on macOS 27.2 it runs from a source of the
  update cycle, stack of 2026-12-02). The run loop calls only the
  observers that it had when the callout started, and then sleeps: so
  `resumeAfterTransaction` wakes the main run loop after it adds the
  observer. No SDK has a public commit handler of a
  transaction (iOS 27.3 neither), so the iOS app does the same. A refresh
  in that wait returns early only when a frame is wanted (the observer
  starts the link for it); with nothing wanted it counts as idle, so the
  link stops.
- One such frame for each turn of the main thread, at most. The frame
  holds its drawable until the transaction ends, and the layer has
  three, one of them on the screen: a third frame in the same turn
  waits the full second of the drawable timeout. A theme changed the
  colors, the font, the layout settings, and the appearance one at a time, and each switch of a theme took a
  second. So `applyStyle` only marks the style: the first `relayout` of
  the turn (a new size, or else the view's layout pass) gives it to the
  core and draws the frame. Not earlier: a new style empties the core's
  page, and a callback on the main thread before the frame would read
  that empty page and move the scroll offset.
- The layer has three drawables (2026-12-02). With two, each frame of
  a scroll waited until the compositor gave the frame before it back,
  up to one refresh. The
  loop draws one frame for each refresh, so the third drawable adds no
  frame of delay while the compositor keeps up; when it does not, a
  frame can wait behind two others. It costs one image of the view's
  size more (about 15 MB for a window of 1,100 by 820 points at 2x),
  in each view that scrolled: a layer keeps the images that it made.
- A view whose window does not show (a tab that is not in front, a
  covered or minimized window) gives its drawables back
  (`mdcore_release_drawables`, from the occlusion notification). A layer
  has no call for that; a new `drawableSize` lets the old images go, so
  the call sets another size and the old one again at once. With 8
  scrolled tabs this took the surfaces from 311–339 MB to 141–170 MB,
  below main with two drawables (226–240 MB). The next frame makes them
  again.
- `mdcore_release_drawables` also waits until the last frame is scheduled (an
  empty command buffer after it): iOS refuses the frame of an app that is in
  the background by then.
- A frame of the loop takes a drawable first and the scroll offset
  after it (`mdcore_wait_for_drawable`). The compositor of the system
  sometimes shows no new frame for 50 to 70 ms (see `TIMELINE.md`,
  2026-12-02); a frame that took its offset before that wait showed a
  place of the page that old.
- When no drawable comes in the layer's timeout (one second),
  `mdcore_wait_for_drawable` returns false and the loop draws no frame
  in that refresh; the frame stays wanted for the next one. A draw would
  wait one second more, with the frame lock and the draw lock held, and
  the main thread's frame, a new size and the end of a view wait for
  those. The draw takes a drawable itself when none is kept
  (`drawable_wait`), so `frame_draw` has no wait of its own.
- A keyboard scroll is animated by the render loop, one step for each
  frame, and the scroll view follows on the main thread
  (`frameDidDraw`). The scroll view is not the clock for it.
- The motion of a keyboard scroll is `KeyScrollMotion`. A new key press goes
  on from the speed of the scroll in progress. A key that is held down moves
  the page at one speed (a step for each repeat interval of the system), and
  each repeat makes that hold longer by two intervals: the page also comes to
  rest when the key up goes to another window. The end of a hold is an
  estimate ahead of the page, so a press that turns back starts from the page
  and not from that end. Do not start a new ease out
  for each repeat: the speed then goes up and down with the repeats
  (`BENCHMARKS.md`, "Speed of a held scroll key"). `animateScroll` calls its
  `motion` closure with the loop's lock held, so the closure must not call the
  loop. Its `continuing` is for a scroll whose last frame the main thread did
  not take yet: the next one then starts at that frame.
- The main thread reads the page height from the core itself, after the
  queue's work. Do not send a height from the queue to the main thread: it
  can come after a newer one and make the page shorter for a moment, and
  then the End key stops at the wrong place.
- A block for the render loop must not keep the view alive. The view's
  `deinit` stops the loop and waits for it.
- The core lets one call at a time work on a view's state, from any
  thread (`hold` in `mdcore.odin`), and `mdcore_draw` gives the state free
  before it waits for the display (`renderer.frame_begin` under the lock,
  `frame_draw` after it). A new export calls `hold`. The one exception is
  `mdcore_pointer_shape`, which the main thread calls for each move of the
  pointer: it tries the lock and says "busy" when it does not get it. Code after the block
  that holds the state in `mdcore_draw` must use only the frame.
- The working memory of a call is the view's own (`ctx.temp`), not the
  thread's: a queue's threads come and go, and each would leave its own
  behind. An export sets `context.temp_allocator` from it.
- `renderer/pictures.odin` keeps the pictures of a renderer for each
  backend: which ones have pixels, and which go when they are too many.
  A backend gives the type `Picture_Pixels` (nil for none), has
  `using store: Picture_Store` in its `Renderer`, and follows these rules.
  `picture_make` and `picture_drop` come from any thread, with no
  renderer and no lock, so a backend whose GPU calls belong to one thread
  keeps the work for its next frame. The pixels that `picture_make` gets
  are valid only during the call: such a backend copies them first. A frame that began before a
  `picture_drop` still draws the pixels. `set_display` calls
  `picture_quads` each time, also with no picture, because the call
  counts the display lists (the age that `pictures_trim` reads), and
  clears `draws` when it has no quads to draw them with. `frame_begin`
  looks up the pixels of each draw by number: they can change with no new
  display list.

## Numbers of the first versions

The first version of the core, measured on screen on 2026-11-21 with a
Release build and a new document (another method, so do not compare it
with `BENCHMARKS.md`):

| | Web view | Native |
| --- | --- | --- |
| Text on screen, 7 KB file | 573–611 ms | 400–456 ms |
| Text on screen, 152 KB file | 771–836 ms | 427–470 ms |
| Memory, small file, all processes | 139 MB | 89 MB |

Scroll, 2026-11-23, Debug build, 60 Hz display, 600 scroll steps sent
8 ms apart (4.8 s of input) over a document of 18,000 points:

| | Draw in the event | Draw from the display link |
| --- | --- | --- |
| Time to finish the scroll | 10.0 s | 5.7–6.3 s |
| Main thread held by draws | 4.1 s | 0.2–1.5 s |
| Median draw | 6.8 ms | 0.3–3.8 ms |

Render queue, 2026-11-23, Release build on the built-in display, the
same 600 scroll steps (4.8 s of input) over the 1.1 MB document, ten runs
each in two sittings:

| | Frames on the main thread | Frames on the render queue |
| --- | --- | --- |
| Time to finish the scroll | 5.7–10.0 s | 5.5–5.6 s |
| Main thread in the display link callback, total | 0.8–4.5 s | 10–14 ms |
| Longest such call | 7–41 ms | 0.1–0.2 ms |
| Longest gap between two frames | 18–51 ms | 18–30 ms |
| CPU time of the process | 2.5–3.5 s | 2.4–2.9 s |
| Memory after the scroll | 200–212 MB | 202–210 MB |

Launch time and memory at rest (`bench/app.py`) did not change.

Frame rate, 2026-11-23, on the built-in 120 Hz display. Callbacks a
second of each clock, in a small test program: `NSView.displayLink` 64
(also with a request for 120, and also from a window or a screen),
`CVDisplayLink` 130, `CAMetalDisplayLink` 123 to 128. In the app, a
keyboard scroll of 14 pages: with `NSView.displayLink` all 172 frame gaps
were 16.7 ms; with `CVDisplayLink` 314 of 322 are 8.3 ms. A screen
recording of the maintainer's trackpad scroll before the change showed 55
updates a second, one in five late by a refresh.

Frame rate again, 2026-12-18, the same Mac with macOS 27.2.1 (it had
27.0.1 on 2026-11-23): `NSView.displayLink` calls 120 times a second,
also with no frame drawn. It is still not the clock: in a test build
of the app, a step of a scroll came to the screen in 15.0 ms with it
and in 6.7 ms with `CVDisplayLink` (medians; `BENCHMARKS.md`, "The
clock of the render loop").

GPU memory, 2026-11-23: while frames are drawn, the app's footprint has
about 89 MB of GPU driver memory that is not ours (the device reports 14
to 36 MB for our buffers and textures). Five seconds after the last frame
it is gone: 117 MB before a scroll, 215 MB right after it, 123 MB at rest.
So "memory after the scroll" above is the moment of work, not what the
app keeps.

Launch of a long document, 2026-11-23, Release, from the launch
signposts: the step before the window shows took 39 ms for a 9 KB
document and 232 ms for the 1.1 MB one, because the sidebar outline and
the inspector numbers were made there on the main thread. They are now
made off the main thread for a document above 64 KB: that step takes 4 ms,
and launch to first frame went from 889–899 ms to 645–653 ms, the same as
a short document.

The slow frames that stay (10 to 50 ms, a few in the first screens of a
document) are glyphs drawn for the first time and the first growth of the
glyph atlas. Later passes over the same text have none.

## Open work

Known limits, found in review and left on purpose:

- The glyph atlas and a pinch. Each step of a pinch is a new text size
  (about 30 in one pinch), so the glyphs and the fonts of old sizes
  pile up. A new style with another size or other fonts, or a new
  scale, marks the cache (`text.cache_new_sizes`), and the next display
  empties it when an atlas is half full or the cache has more than 64
  fonts (`text.cache_prepare`): a pinch then never finds a full atlas
  (a test: 30 sizes of Chinese text), and the CTFonts of old sizes go
  (`font_id` looks through them one by one). An atlas keeps the height
  that it grew to when it is emptied. A display whose glyphs are more
  than an atlas of 1024 × 16384 px holds (Chinese text, or many emoji
  in headings, at 300 to 400 % on Retina) still finds it full
  (`Atlas.full`): `text.cache_retry_full` empties it and the quads are
  made again, one time for each set of sizes and one time more for a
  display of a part of the page that the one that emptied it did not
  show (a scroll of about 6 screens). Other displays of that part (an
  edit, a short scroll) keep the missing glyphs missing (`w == 0`)
  and do not empty it again: before 2026-12-02 each display did, 30 to
  65 ms each. Measured on the hidden display (emoji headings, 400 % to
  300 %): one full display, 2 empties; three scrolls of 6000 pt, one
  empty each; `mdcore_glyph_cache_empties` gives the count. Not done:
  more atlas pages, or emptying only the sizes that no display uses,
  which would remove the frame that empties (30 to 65 ms) and the
  missing glyphs of a display larger than the atlas.
- The first growth of the glyph atlas costs one frame of 40 to 50 ms,
  because the whole texture is made again. A larger first size or atlas
  pages would remove it.
