import MDCore
import UIKit

nonisolated final class RenderLoop: @unchecked Sendable {
    var didDraw: (@MainActor (_ animates: Bool) -> Void)?
    var didWantImages: (@MainActor () -> Void)?
    var didFinishFrame: (@MainActor () -> Void)?

    private let core: UnsafeMutableRawPointer
    private let queue = DispatchQueue(label: "md-preview.page", qos: .userInteractive)
    private let figures = DispatchQueue(label: "md-preview.figures", qos: .userInitiated)
    private let frameLock = NSLock()
    private let state = NSLock()
    private var scrollY = 0.0
    private var wantsFrame = false
    private var isQueued = false
    private var isPaused = false
    private var isClosed = false
    private var transactionsPending = 0
    private var figuresQueued = false
    private var lastRevision = -1
    private var tellsEachFrame = false

    init(core: UnsafeMutableRawPointer) {
        self.core = core
    }

    func tellEachFrame(_ tells: Bool) { state.withLock { tellsEachFrame = tells } }

    func requestFrame(at y: Double) {
        state.withLock {
            scrollY = y
            wantsFrame = true
        }
        schedule()
    }

    @MainActor
    func drawWithTransaction(layout: () -> Double) -> Double {
        frameLock.lock()
        state.withLock { wantsFrame = false }
        let y = layout()
        state.withLock {
            scrollY = y
            transactionsPending += 1
        }
        autoreleasepool { mdcore_draw_with_window(core, y) }
        frameLock.unlock()
        resumeAfterTransaction()
        afterFrame()
        return y
    }

    private func resumeAfterTransaction() {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, false, 2_000_001) { [weak self] _, _ in
            guard let self else { return }
            state.withLock { transactionsPending -= 1 }
            schedule()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    func betweenFrames<T>(_ body: () -> T) -> T { frameLock.withLock(body) }

    func pause() {
        state.withLock { isPaused = true }
        queue.sync {}
        mdcore_release_drawables(core)
    }

    func resume() {
        state.withLock { isPaused = false }
        schedule()
    }

    func close() {
        state.withLock { isClosed = true }
        mdcore_stop_figures(core)
        figures.sync {}
        queue.sync {}
    }

    private func schedule() {
        let start = state.withLock {
            guard canDraw, !isQueued else { return false }
            isQueued = true
            return true
        }
        if start { queue.async { [self] in drawWanted() } }
    }

    private var canDraw: Bool { wantsFrame && !isPaused && !isClosed && transactionsPending == 0 }

    private func drawWanted() {
        frameLock.lock()
        let hasDrawable = autoreleasepool { mdcore_wait_for_drawable(core) }
        let y: Double? = state.withLock {
            isQueued = false
            guard hasDrawable, canDraw else { return nil }
            wantsFrame = false
            return scrollY
        }
        if let y { autoreleasepool { mdcore_draw(core, y) } }
        frameLock.unlock()
        if y != nil { afterFrame() }
        schedule()
    }

    private func afterFrame() {
        let animates = mdcore_animates(core)
        let revision = mdcore_layout_revision(core)
        let tellsHost = state.withLock {
            defer { lastRevision = revision }
            if animates { wantsFrame = true }
            return animates || revision != lastRevision
        }
        if tellsHost { DispatchQueue.main.async { [weak self] in self?.didDraw?(animates) } }
        if state.withLock({ tellsEachFrame }) { DispatchQueue.main.async { [weak self] in self?.didFinishFrame?() } }
        if mdcore_wants_images(core) { DispatchQueue.main.async { [weak self] in self?.didWantImages?() } }
        if mdcore_wants_figures(core) { drawFigures() }
    }

    private func drawFigures() {
        let start = state.withLock {
            guard !figuresQueued, !isClosed else { return false }
            figuresQueued = true
            return true
        }
        guard start else { return }
        figures.async { [self] in
            state.withLock { figuresQueued = false }
            if mdcore_draw_figures(core) { requestLastFrame() }
            let retry = mdcore_figures_retry_in(core)
            guard retry >= 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + retry) { [weak self] in self?.requestLastFrame() }
        }
    }

    private func requestLastFrame() {
        state.withLock { wantsFrame = true }
        schedule()
    }
}
