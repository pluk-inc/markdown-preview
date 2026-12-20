import AppKit
import QuartzCore

/// A window that grows from a rectangle of the screen and goes back to
/// one, as the system's Quick Look panel does with the item that it shows.
/// The window server scales all of the window, with its shadow and its
/// glass, and the frame of the window never changes. AppKit has no call
/// for that: this uses `CGSSetWindowTransform`, a call of the system that
/// is not in its headers. It is looked up by name, so on a system with no
/// such call `isAvailable` is false, and the window opens and closes with
/// no move.
@MainActor
final class WindowZoomTransition: NSObject {
    enum Direction {
        case open, close
    }

    /// False also with Reduce Motion (System Settings > Accessibility).
    static var isAvailable: Bool {
        calls != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private(set) var isRunning = false

    private weak var window: NSWindow?
    private var link: CADisplayLink?
    private var direction = Direction.open
    private var source = NSRect.zero
    private var startTime: CFTimeInterval?
    /// Where the window is on the way from `source` (0) to its frame (1).
    private var part: CGFloat = 1
    /// Where a close starts: at the frame, or where it stopped an opening.
    private var closeStart: (part: CGFloat, alpha: CGFloat) = (1, 1)
    private var completion: (() -> Void)?
    /// How many moves started: a late end of an old one does nothing.
    private var runs = 0

    /// The times and the curves are the panel's, from a recording of it:
    /// it opens fast and slows to its place, and it closes with a slow
    /// start and a slow end.
    private enum Timing {
        static let open: CFTimeInterval = 0.2
        static let close: CFTimeInterval = 0.17
        /// How long after its time a move with no steps ends.
        static let grace: CFTimeInterval = 0.25
        /// The part of the time in which the window gets its full strength.
        static let fadeIn = 0.3
        /// The part of the time after which the window starts to go.
        static let fadeOutStart = 0.5
        /// The window is never smaller than this part of its size.
        static let leastScale: CGFloat = 0.02
    }

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetTransform = @convention(c) (Int32, UInt32, CGAffineTransform) -> Int32

    private static let calls: (connection: MainConnection, setTransform: SetTransform)? = {
        let all = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(all, "CGSMainConnectionID"),
              let setTransform = dlsym(all, "CGSSetWindowTransform") else { return nil }
        return (unsafeBitCast(connection, to: MainConnection.self), unsafeBitCast(setTransform, to: SetTransform.self))
    }()

    init(window: NSWindow) {
        self.window = window
    }

    /// Puts the window where an opening starts: small on `source`, and
    /// not seen. For a window that is not on the screen yet.
    func prepareToOpen(from source: NSRect) {
        guard let window else { return }
        self.source = source
        window.alphaValue = 0
        show(window, at: 0)
    }

    /// Moves the window from `source` to its frame (`open`), or from its
    /// frame to `source` (`close`). `completion` runs at the end, and not
    /// after `cancel`.
    func run(_ direction: Direction, source: NSRect, completion: (() -> Void)? = nil) {
        guard let window, Self.calls != nil else {
            completion?()
            return
        }
        // A close that stops an opening goes back from where the window
        // is, the way it came: to the `source` of the opening.
        let stopsOpening = direction == .close && isRunning && self.direction == .open
        closeStart = stopsOpening ? (part, window.alphaValue) : (1, 1)
        stop()
        self.direction = direction
        if !stopsOpening { self.source = source }
        self.completion = completion
        startTime = nil
        isRunning = true
        let link = window.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        // The display link of a window that no screen shows (it is on
        // another Space) gives no steps: the move ends all the same.
        runs += 1
        let run = runs
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + Timing.grace) { [weak self] in
            guard let self, self.isRunning, self.runs == run else { return }
            self.finish()
        }
    }

    /// Stops a move. The window is at its frame, at its full strength.
    func cancel() {
        stop()
        completion = nil
        reset()
    }

    /// The window at its frame, at its full strength.
    func reset() {
        guard let window else { return }
        window.alphaValue = 1
        show(window, at: 1)
    }

    private var duration: CFTimeInterval { direction == .open ? Timing.open : Timing.close }

    private func stop() {
        link?.invalidate()
        link = nil
        isRunning = false
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let window else { return stop() }
        let start = startTime ?? link.timestamp
        startTime = start
        let time = min(1, max(0, (link.targetTimestamp - start) / duration))
        switch direction {
        case .open:
            window.alphaValue = min(1, time / Timing.fadeIn)
            // Fast, then slow to the end.
            show(window, at: 1 - pow(1 - time, 4))
        case .close:
            window.alphaValue = closeStart.alpha * min(1, (1 - time) / (1 - Timing.fadeOutStart))
            // Slow, fast, slow.
            show(window, at: closeStart.part * (1 - time * time * (3 - 2 * time)))
        }
        if time >= 1 { finish() }
    }

    /// The end of a move: an opened window is at its frame.
    private func finish() {
        stop()
        if direction == .open { reset() }
        let completion = completion
        self.completion = nil
        completion?()
    }

    /// The window at a part of the way from `source` (0) to its frame
    /// (1). On `source` it has its own shape, as large as fits in it, in
    /// the middle of it.
    private func show(_ window: NSWindow, at part: CGFloat) {
        self.part = part
        guard let calls = Self.calls, window.windowNumber > 0,
              let screenTop = NSScreen.screens.first?.frame.maxY else { return }
        let frame = window.frame
        guard frame.width > 0, frame.height > 0 else { return }
        // At its frame the window has the transform that the system gives
        // each window, with no rounding from the way there.
        guard part < 1 else {
            _ = calls.setTransform(calls.connection(), UInt32(window.windowNumber),
                                   CGAffineTransform(translationX: -frame.minX, y: frame.maxY - screenTop))
            return
        }
        let small = max(Timing.leastScale, min(1, source.width / frame.width, source.height / frame.height))
        let scale = small + (1 - small) * part
        let middle = NSPoint(x: source.midX + (frame.midX - source.midX) * part,
                             y: source.midY + (frame.midY - source.midY) * part)
        // The window server counts from the top left of the main screen,
        // and takes the transform from a point of the screen to a point
        // of the window.
        let left = middle.x - frame.width * scale / 2
        let top = screenTop - (middle.y + frame.height * scale / 2)
        _ = calls.setTransform(calls.connection(), UInt32(window.windowNumber),
                               CGAffineTransform(a: 1 / scale, b: 0, c: 0, d: 1 / scale, tx: -left / scale, ty: -top / scale))
    }
}
