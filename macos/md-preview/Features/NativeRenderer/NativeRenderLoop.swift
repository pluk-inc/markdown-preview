//
//  NativeRenderLoop.swift
//  md-preview
//
//  Draws the frames of one native renderer view, one for each refresh of
//  its display, off the main thread.
//
//  The clock is a `CVDisplayLink`. It is deprecated since macOS 15 in favor
//  of the display links that AppKit gives a view, a window, or a screen.
//  Those are not the clock, for two reasons, each measured on a 120 Hz
//  display. On macOS 27.0.1 they fired only 60 times a second, whatever
//  rate they were asked for (64 against 130 a second). On macOS 27.2.1 they
//  fire 120 times, but at the start of a refresh, before the scroll event
//  of that refresh is handled: a step of a scroll comes to the screen one
//  refresh later (15 ms against 6.7; `BENCHMARKS.md`, "The clock of the
//  render loop"). `CAMetalDisplayLink` has the full rate too, but most of
//  its frames did not reach the screen for a window that is not in front,
//  and with a transparent layer its callbacks stopped.
//
//  The main thread only says what it wants: a frame at a scroll offset, or a
//  scroll to an offset over a short time. The link's thread draws the newest
//  request, so a busy main thread does not hold a frame. The link runs only
//  while something is wanted. All requests come from the main thread.
//

import AppKit
import CoreVideo
import MDCore

@diagnose(DeprecatedDeclaration, as: ignored, reason: "The AppKit display links show a scroll one refresh later")
nonisolated final class NativeRenderLoop: @unchecked Sendable {
    /// A frame of a scroll that this loop animates: which scroll (the
    /// number from `animateScroll`), where it is now, and if this frame
    /// reached its end.
    struct ScrollStep: Sendable {
        let scroll: Int
        let y: Double
        let isLast: Bool
    }

    /// Called on the main thread after a frame that was a step of a scroll
    /// or that made the page taller.
    nonisolated(unsafe) var didDraw: (@MainActor (ScrollStep?) -> Void)?

    /// Called on the main thread after a frame that showed an image whose
    /// picture the core does not have (`mdcore_image_wanted`).
    nonisolated(unsafe) var didWantImages: (@MainActor () -> Void)?

    /// Refreshes with nothing to draw before the link stops. A stop and a
    /// start cost more than a few empty calls, and a scroll asks for frames
    /// in a row.
    private static let idleTicksBeforeStop = 30

    nonisolated(unsafe) private let ctx: UnsafeMutableRawPointer?
    nonisolated(unsafe) private var link: CVDisplayLink?
    /// The frames when there is no display link, and the wait for them
    /// at the end.
    private let queue = DispatchQueue(label: "md-preview.native-renderer", qos: .userInteractive)

    private let lock = NSLock()
    // Under the lock.
    nonisolated(unsafe) private var scrollY = 0.0
    nonisolated(unsafe) private var wantsFrame = false
    nonisolated(unsafe) private var isRunning = false
    nonisolated(unsafe) private var idleTicks = 0
    nonisolated(unsafe) private var animation: (scroll: Int, motion: KeyScrollMotion, toFixedPlace: Bool)?
    nonisolated(unsafe) private var scrollCount = 0
    /// The offset of the newest frame of a scroll, drawn or in progress.
    /// Nil when no frame of the scroll was started.
    nonisolated(unsafe) private var lastStepY: Double?
    /// True from the point a frame of the link took its offset until it is
    /// drawn.
    nonisolated(unsafe) private var tickInFlight = false
    /// When the last frame was drawn.
    nonisolated(unsafe) private var lastFrameTime: CFTimeInterval = 0
    /// A frame that does not wait for the refresh is in the queue: no
    /// second one goes there before it took its frame.
    nonisolated(unsafe) private var earlyQueued = false
    /// The time of one refresh of the display that the view is on.
    nonisolated(unsafe) private var refreshPeriod: CFTimeInterval = 1.0 / 60
    /// Held for all of a frame, from before it takes its offset: a frame of
    /// the link, a frame that did not wait for it, and a frame of the main
    /// thread (`frameNow`) do not draw at the same time, and the one that
    /// takes the newer offset draws last.
    private let frameLock = NSLock()
    /// A frame of the main thread waits for the end of the main thread's
    /// turn, where its transaction goes to the screen. A frame of this loop
    /// is presented at once, so it would show before that older frame and
    /// then be covered by it: none is drawn until the turn ended. Under the
    /// lock.
    nonisolated(unsafe) private var windowFramePending = false
    nonisolated(unsafe) private var lastRevision = -1

    /// `ctx` is the core's renderer; it must live until `stop()` returned.
    init(ctx: UnsafeMutableRawPointer?) {
        self.ctx = ctx
        var link: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        self.link = link
        if let link {
            CVDisplayLinkSetOutputHandler(link) { [weak self] _, _, _, _, _ in
                self?.tick()
                return kCVReturnSuccess
            }
        }
    }

    /// The display that the view is on now. The link follows its refresh.
    func setDisplay(_ display: CGDirectDisplayID) {
        guard let link else { return }
        CVDisplayLinkSetCurrentCGDisplay(link, display)
        let period = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(link)
        guard period.flags & Int32(CVTimeFlags.isIndefinite.rawValue) == 0, period.timeValue > 0, period.timeScale > 0 else { return }
        lock.lock()
        refreshPeriod = Double(period.timeValue) / Double(period.timeScale)
        lock.unlock()
    }

    /// Ends the frames and waits for the one in progress and for the work
    /// in the queue. Nothing of this loop touches the core after it
    /// returned. Not from the link's own thread.
    func stop() {
        lock.lock()
        isRunning = false
        wantsFrame = false
        animation = nil
        lock.unlock()
        // Returns when no callback runs any more.
        if let link { CVDisplayLinkStop(link) }
        queue.sync {}
    }

    /// Gives the layer's drawables back (`mdcore_release_drawables`). On
    /// the loop's queue: it waits for a frame in progress, which can wait
    /// up to a second for a drawable, and the main thread must not.
    func releaseDrawables() {
        nonisolated(unsafe) let ctx = ctx
        queue.async { autoreleasepool { mdcore_release_drawables(ctx) } }
    }

    /// Asks for a frame at this scroll offset at the next refresh. A newer
    /// request replaces one that is not drawn yet.
    ///
    /// `soon`: the frame does not wait for the refresh, for a key, which
    /// the reader then sees up to one refresh sooner. It is drawn on the
    /// queue of the loop, not on the main thread, which a wait for a
    /// drawable would stop. The layer has a few drawables, and each is
    /// free again after the refresh that showed it, so there is no more
    /// than one such frame for each refresh: when a frame was drawn less
    /// than one refresh before, or one is in progress, or a scroll has its
    /// steps from the clock, the frame waits for the refresh.
    func requestFrame(at y: Double, soon: Bool = false) {
        lock.lock()
        scrollY = y
        wantsFrame = true
        let early = soon && !earlyQueued && canDrawEarly
        if early { earlyQueued = true }
        lock.unlock()
        // The frame that does not wait needs no clock.
        if early { queue.async { [self] in tick(early: true) } } else { start() }
    }

    /// A frame is asked for, or a scroll has steps to draw. Under the lock.
    private var isFrameWanted: Bool { wantsFrame || animation != nil }

    /// A frame can be drawn with no wait for the refresh: no frame was
    /// drawn in the last refresh, none is in progress or waits for the
    /// main thread's transaction, and no scroll has its steps from the
    /// clock. Under the lock.
    private var canDrawEarly: Bool {
        animation == nil && !tickInFlight && !windowFramePending
            && CACurrentMediaTime() - lastFrameTime >= refreshPeriod
    }

    /// Runs `before`, then draws a frame at this offset, or at the one that
    /// `before` returns (the layout that it made can have the reader's
    /// place at another offset). Returns the offset of the frame. On the main
    /// thread. For a frame that must be there with the window's: the first
    /// one, and one for a new size. It goes to the screen with the main
    /// thread's transaction, so it shows with the window's new size and
    /// with the views that the caller moves after it, not one step before
    /// them. This waits for a frame of the loop that is in progress, and
    /// the loop draws no frame until the transaction ended.
    @discardableResult
    func frameNow(at offset: Double, before: (() -> Double?)? = nil) -> Double {
        dispatchPrecondition(condition: .onQueue(.main))
        frameLock.lock()
        // No frame of the link between the new layout and the offset that
        // it gives: it would show that layout at the old offset. The frame
        // below replaces each request that waits.
        lock.lock()
        wantsFrame = false
        lock.unlock()
        let y = before?() ?? offset
        lock.lock()
        scrollY = y
        lock.unlock()
        autoreleasepool { mdcore_draw_with_window(ctx, y) }
        lock.lock()
        lastFrameTime = CACurrentMediaTime()
        let firstOfTurn = !windowFramePending
        windowFramePending = true
        lock.unlock()
        frameLock.unlock()
        if firstOfTurn { resumeAfterTransaction() }
        if mdcore_wants_images(ctx) {
            MainActor.assumeIsolated { didWantImages?() }
        }
        // This frame can be the first one of the bounce of a match of
        // Find, or of the slide of an alert: the next ones come from the
        // clock.
        if mdcore_animates(ctx) { requestFrame(at: y) }
        return y
    }

    /// Scrolls over a short time, as the system's views do for the
    /// keyboard. Each frame of it is reported through `didDraw`, with the
    /// number that this returns: a frame of a scroll that another one
    /// replaced can come after it.
    ///
    /// `toFixedPlace`: the scroll goes to a place of the document (its
    /// top, its end), not a distance. A part that a frame lays out on the
    /// way then leaves that place where it is (`mdcore_draw_toward`).
    func animateScroll(
        from offset: Double, continuing: Bool, toFixedPlace: Bool,
        motion: (Double, Double?, CFTimeInterval) -> KeyScrollMotion
    ) -> (scroll: Int, motion: KeyScrollMotion) {
        lock.lock()
        let now = CACurrentMediaTime()
        let state = animation?.motion.state(at: now)
        let next = motion(state?.position ?? (continuing ? lastStepY : nil) ?? offset, state?.velocity, now)
        if animation == nil {
            scrollCount += 1
            lastStepY = nil
        }
        let scroll = scrollCount
        animation = (scroll, next, toFixedPlace)
        lock.unlock()
        start()
        return (scroll, next)
    }

    /// Ends the scroll. Returns the offset of its newest frame: the page
    /// on the screen is there, and the caller's offset, which follows the
    /// frames through `didDraw`, can be one frame behind it. Nil when the
    /// scroll had no frame yet.
    func cancelScrollAnimation() -> Double? {
        lock.lock()
        defer { lock.unlock() }
        animation = nil
        defer { lastStepY = nil }
        // A frame that was asked for in the scroll has the caller's offset
        // (`requestFrame`). If it is still wanted, it is drawn at the
        // newest frame, where the caller goes now.
        if let lastStepY { scrollY = lastStepY }
        return lastStepY
    }

    /// Lets the loop draw again at the end of the main thread's turn, after
    /// Core Animation sent the transaction with the frame of `frameNow`
    /// (its observer has the order 2,000,000; this one comes after it).
    /// macOS has no commit handler of a transaction (`addCommitHandler`
    /// is in the iOS SDK only).
    private func resumeAfterTransaction() {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, false, 2_000_001) { [weak self] _, _ in
            guard let self else { return }
            lock.lock()
            windowFramePending = false
            let wanted = isFrameWanted
            lock.unlock()
            if wanted { start() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        // This can run in the callout of Core Animation's own observer (a
        // layout in its commit: a new size, a new style). The run loop then
        // calls the observers that it had before it, and would sleep with
        // this one not called until something woke it.
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    private func start() {
        lock.lock()
        let wasRunning = isRunning
        isRunning = true
        idleTicks = 0
        lock.unlock()
        guard let link else {
            // No display link (it could not be made): draw what is wanted
            // one time, without a clock.
            queue.async { [self] in tick() }
            return
        }
        if !wasRunning { CVDisplayLinkStart(link) }
    }

    /// One refresh of the display, on the link's thread; or a frame that
    /// does not wait for one (`early`), on the queue. The two can come at
    /// the same time: one of them takes the frame that is wanted, and the
    /// other one waits for it to be drawn first (`frameLock`).
    private func tick(early: Bool = false) {
        frameLock.lock()
        defer { frameLock.unlock() }
        lock.lock()
        if early {
            earlyQueued = false
            // A frame of the link was drawn, or a scroll started, while
            // this one was in the queue: what is wanted now waits for
            // the refresh, as a request that comes now does.
            if wantsFrame, !canDrawEarly {
                lock.unlock()
                DispatchQueue.main.async { [weak self] in self?.start() }
                return
            }
        }
        let wanted = isFrameWanted
        // A frame of the main thread waits for its transaction, whose end
        // starts the link again for what is wanted.
        if wanted, windowFramePending {
            lock.unlock()
            return
        }
        // Nothing is wanted: the link stops after a few such refreshes.
        guard wanted, isRunning || early else {
            if early {
                lock.unlock()
                return
            }
            idleTicks += 1
            let stops = isRunning && idleTicks == Self.idleTicksBeforeStop
            lock.unlock()
            // A stop waits for this callback, so it cannot be made in it.
            // It is made on the main thread, where the requests come from:
            // none can come between its check and the stop.
            if stops { DispatchQueue.main.async { [weak self] in self?.stopIfIdle() } }
            return
        }
        lock.unlock()
        // A free drawable first, then the offset, so a frame after a stall
        // of the compositor shows where the page is now. None in the
        // layer's timeout: skip this refresh, the frame stays wanted (and
        // the clock is started when no refresh follows).
        // In a pool of its own: the drawable is autoreleased, and the
        // thread's outer pool can drain late.
        guard autoreleasepool(invoking: { mdcore_wait_for_drawable(ctx) }) else {
            if early || link == nil { DispatchQueue.main.async { [weak self] in self?.start() } }
            return
        }
        lock.lock()
        var step: ScrollStep?
        var target: Double?
        if let animation {
            // Without a clock there are no steps: the scroll goes to its end.
            let now = CACurrentMediaTime()
            let isLast = link == nil || animation.motion.isOver(at: now)
            scrollY = isLast ? animation.motion.end : animation.motion.state(at: now).position
            lastStepY = scrollY
            step = ScrollStep(scroll: animation.scroll, y: scrollY, isLast: isLast)
            if animation.toFixedPlace { target = animation.motion.end }
            wantsFrame = true
            if isLast { self.animation = nil }
        }
        // A `stop` while this waited: no frame is wanted. The drawable
        // stays with the core for the next frame.
        guard wantsFrame, isRunning || early else {
            lock.unlock()
            return
        }
        wantsFrame = false
        idleTicks = 0
        let y = scrollY
        tickInFlight = true
        lock.unlock()

        autoreleasepool {
            if let target { mdcore_draw_toward(ctx, y, target) } else { mdcore_draw(ctx, y) }
        }
        // A draw can lay out a part of the page. Read here, where a wait
        // for the core holds nothing.
        let revision = mdcore_layout_revision(ctx)
        // And it can show an image for the first time.
        if mdcore_wants_images(ctx) {
            DispatchQueue.main.async { [weak self] in
                self?.didWantImages?()
            }
        }
        // The bounce of a match of Find, or the slide of an alert, goes on
        // in the next frame.
        let bounces = mdcore_animates(ctx)
        // With no display link no clock asks for that frame.
        if bounces, link == nil {
            queue.asyncAfter(deadline: .now() + 1.0 / 60) { [self] in tick() }
        }
        lock.lock()
        if bounces { wantsFrame = true }
        tickInFlight = false
        lastFrameTime = CACurrentMediaTime()
        let layoutChanged = revision != lastRevision
        lastRevision = revision
        lock.unlock()
        // The main thread has work after a frame only for a step of a
        // scroll, a layout that changed, or a frame of the slide of an
        // alert, which moves the page under the views of the host: no
        // hop for the other frames.
        guard step != nil || layoutChanged || bounces else { return }
        DispatchQueue.main.async { [weak self] in
            self?.didDraw?(step)
        }
    }

    /// On the main thread.
    private func stopIfIdle() {
        lock.lock()
        let idle = isRunning && !isFrameWanted
        if idle { isRunning = false } else { idleTicks = 0 }
        lock.unlock()
        if idle, let link { CVDisplayLinkStop(link) }
    }
}
