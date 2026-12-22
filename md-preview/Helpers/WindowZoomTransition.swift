import AppKit

/// A window that grows from a rectangle of the screen and goes back to
/// one, as the system's Quick Look panel does with the item that it shows:
/// with the scale effect and the times of the panel, and a fade of our own
/// (`fade`).
///
/// The panel gets its effect from `QLWindowEffectsLibrary` of the
/// QuickLookUI framework, a class that is not in its headers, and so does
/// this type. The effect warps all of the window in the window server
/// from the item to its frame, so that the content of the window is
/// exactly on the item at the start, and a picture of the item goes the
/// same way and turns into that content.
///
/// The classes are looked up by name, so on a system with no such effect
/// the window opens and closes with no move.
@MainActor
final class WindowZoomTransition {
    private enum Direction {
        case open, close
    }

    /// False also with Reduce Motion (System Settings > Accessibility).
    static var isAvailable: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && Library.shared != nil
    }

    /// The window moves, or is ready to open.
    var isActive: Bool { effect != nil }

    private weak var window: NSWindow?
    /// The frame of the content of the window, in the window: this part
    /// of it is on the item at the start.
    private let contentFrame: () -> NSRect?
    /// A picture of a rectangle of the screen, as the page of the item
    /// shows it.
    private let picture: (NSRect) -> NSImage?
    private var effect: NSObject?
    /// The window of the effect that shows the picture of the item.
    private weak var pictureWindow: NSWindow?
    private var completion: (() -> Void)?

    private enum Timing {
        /// The times of the panel (`QLPanelAnimationDuration`): fast, then
        /// slow to its place, and the same the other way round.
        static let open: TimeInterval = 0.5
        static let close: TimeInterval = 0.2
        /// Our own: how long the picture of the item takes to turn into
        /// the window at the start of an opening, and back at the end of
        /// a close.
        static let fade: TimeInterval = 0.03
    }

    /// A debug build that starts with `-MarkdownPreview.panelZoomSlowdown 10`
    /// moves ten times slower, for a check of each frame.
    private static var slowdown: TimeInterval {
        #if DEBUG
        let value = UserDefaults.standard.double(forKey: "MarkdownPreview.panelZoomSlowdown")
        return value > 0 ? value : 1
        #else
        return 1
        #endif
    }

    init(window: NSWindow, contentFrame: @escaping () -> NSRect?, picture: @escaping (NSRect) -> NSImage?) {
        self.window = window
        self.contentFrame = contentFrame
        self.picture = picture
    }

    /// Puts the window where an opening starts, on `source`, and not
    /// seen: `open` shows it.
    func prepareToOpen(from source: NSRect) {
        stop()
        prepare(.open, source: source)
    }

    /// Moves the window from the source of `prepareToOpen` to its frame.
    func open() {
        window?.alphaValue = 1
        run(.open)
    }

    /// Moves the window from its frame to `source`. `completion` runs at
    /// the end, and not after `cancel`; it takes the window off the screen,
    /// which gets its full strength back after that.
    func close(to source: NSRect, completion: @escaping () -> Void) {
        stop()
        prepare(.close, source: source)
        self.completion = completion
        if effect == nil { finish() } else { run(.close) }
    }

    /// Stops a move. The window is at its frame, at its full strength.
    func cancel() {
        stop()
        window?.alphaValue = 1
    }

    private func run(_ direction: Direction) {
        guard let effect else { return }
        effect.perform(Library.invoke)
        fade(direction, of: effect)
    }

    /// The effect itself fades the window in below the picture of the item
    /// over a long part of the way. The picture of a flat block does not
    /// cover the window, so the page would show through the window around
    /// it: here the window is solid on all of the way, and only the picture
    /// in front of it fades.
    private func fade(_ direction: Direction, of effect: NSObject) {
        let time = Timing.fade * Self.slowdown
        let wait = direction == .open ? 0 : Timing.close * Self.slowdown - time
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self, weak effect] in
            guard let self, let effect, self.effect === effect else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = time
                self.pictureWindow?.animator().alphaValue = direction == .open ? 0 : 1
            }
        }
    }

    /// The part of the content of the window that is on the item at the
    /// start: as large as fits, with the shape of the item, so that the
    /// picture of the item and the window get the same scale.
    private static func fit(_ item: NSSize, in content: NSRect) -> NSRect {
        let scale = min(content.width / item.width, content.height / item.height)
        let size = NSSize(width: item.width * scale, height: item.height * scale)
        return NSRect(x: content.midX - size.width / 2, y: content.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func prepare(_ direction: Direction, source: NSRect) {
        guard let window, let library = Library.shared, let content = contentFrame(),
              source.width > 0, source.height > 0 else { return }
        let duration = (direction == .open ? Timing.open : Timing.close) * Self.slowdown
        guard let effect = library.effect(window, source, picture(source), Self.fit(source.size, in: content), duration),
              let pictureWindow = Library.removeFades(from: effect, of: window) else { return }
        // The end of an effect that was stopped does nothing.
        let done: @convention(block) () -> Void = { [weak self, weak effect] in
            MainActor.assumeIsolated {
                guard let self, let effect, self.effect === effect else { return }
                self.finish()
            }
        }
        effect.perform(Library.setCompletionBlock, with: unsafeBitCast(done, to: AnyObject.self))
        // Before an opening runs, the picture is on the item, and the
        // window below it is not seen.
        window.alphaValue = direction == .open ? 0 : 1
        pictureWindow.alphaValue = direction == .open ? 1 : 0
        if direction == .close { library.setInverted(effect, true) }
        effect.perform(Library.prepare)
        self.pictureWindow = pictureWindow
        self.effect = effect
    }

    private func stop() {
        completion = nil
        guard let effect else { return }
        self.effect = nil
        effect.perform(Library.abort)
    }

    private func finish() {
        effect = nil
        let completion = completion
        self.completion = nil
        completion?()
        window?.alphaValue = 1
    }

    /// The calls of the QuickLookUI framework for the effect.
    private struct Library {
        static let shared = Library()
        static let setCompletionBlock = Selector(("setCompletionBlock:"))
        static let prepare = Selector(("prepare"))
        static let invoke = Selector(("invoke"))
        static let abort = Selector(("abort"))

        private typealias MakeEffect = @convention(c) (AnyClass, Selector, NSWindow, NSRect, NSImage?, NSRect, NSRect, Double, Bool) -> AnyObject?
        private typealias SetInverted = @convention(c) (AnyObject, Selector, Bool) -> Void

        /// The effect of a window, for the frame of its item on the
        /// screen, a picture of the item, the frame of the content in the
        /// window, and a time.
        let effect: (NSWindow, NSRect, NSImage?, NSRect, TimeInterval) -> NSObject?
        let setInverted: (NSObject, Bool) -> Void

        /// Takes the parts of an effect away that fade a window, and gives
        /// the window that shows the picture of the item. `nil` when the
        /// effect has other parts than the ones known here: it is not used.
        static func removeFades(from effect: NSObject, of window: NSWindow) -> NSWindow? {
            let get = Selector(("subEffects")), set = Selector(("setSubEffects:")), windowOf = Selector(("window"))
            guard let fade: AnyClass = NSClassFromString("QLFadeWindowEffect"),
                  effect.responds(to: get), effect.responds(to: set),
                  let parts = effect.perform(get)?.takeUnretainedValue() as? [NSObject] else { return nil }
            let rest = parts.filter { !$0.isKind(of: fade) }
            effect.perform(set, with: rest)
            return rest.lazy
                .filter { $0.responds(to: windowOf) }
                .compactMap { $0.perform(windowOf)?.takeUnretainedValue() as? NSWindow }
                .first { $0 !== window }
        }

        private init?() {
            dlopen("/System/Library/Frameworks/Quartz.framework/Frameworks/QuickLookUI.framework/QuickLookUI", RTLD_LAZY)
            let make = Selector(("scaleEffectWithWindow:itemFrame:image:itemContentFrame:windowContentFrame:duration:transitionOnTop:"))
            let inverted = Selector(("setInverted:"))
            guard let library: AnyClass = NSClassFromString("QLWindowEffectsLibrary"),
                  let effectClass: AnyClass = NSClassFromString("QLAnimationWindowEffect"),
                  let makeMethod = class_getClassMethod(library, make),
                  let invertedMethod = class_getInstanceMethod(effectClass, inverted),
                  [Self.setCompletionBlock, Self.prepare, Self.invoke, Self.abort].allSatisfy({ effectClass.instancesRespond(to: $0) }) else {
                return nil
            }
            let makeEffect = unsafeBitCast(method_getImplementation(makeMethod), to: MakeEffect.self)
            let setInverted = unsafeBitCast(method_getImplementation(invertedMethod), to: SetInverted.self)
            effect = { window, item, image, content, duration in
                // The frame of the content of the item is in the item, and
                // the one of the content of the window in the window.
                makeEffect(library, make, window, item, image, NSRect(origin: .zero, size: item.size), content, duration, true) as? NSObject
            }
            self.setInverted = { effect, value in setInverted(effect, inverted, value) }
        }
    }
}

extension NSWindow {
    /// A picture of a part of the window (`frame`, on the screen), as the
    /// window server has it: also the parts that other windows cover.
    /// `nil` where the system does not give one.
    func serverPicture(of frame: NSRect) -> NSImage? {
        // The call is not in the SDK for Swift (ScreenCaptureKit takes its
        // place there, and asks the reader for the screen); a picture of a
        // window of this app needs no permission.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard windowNumber > 0, let screenTop = NSScreen.screens.first?.frame.maxY,
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        // The window server counts from the top of the main screen.
        let area = CGRect(x: frame.minX, y: screenTop - frame.maxY, width: frame.width, height: frame.height)
        // Only this window (`optionIncludingWindow`), with no shadow
        // (`boundsIgnoreFraming`), at the pixels of its screen
        // (`bestResolution`).
        guard let image = capture(area, 1 << 3, UInt32(windowNumber), 1 | 1 << 3)?.takeRetainedValue(),
              image.width > 1, image.height > 1 else { return nil }
        return NSImage(cgImage: image, size: frame.size)
    }
}
