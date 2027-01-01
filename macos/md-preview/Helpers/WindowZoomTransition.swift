import AppKit

@MainActor
final class WindowZoomTransition {
    private enum Direction {
        case open, close
    }

    /// False also with Reduce Motion (System Settings > Accessibility).
    static var isAvailable: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && Library.shared != nil
    }

    var isActive: Bool { effect != nil }

    private weak var window: NSWindow?
    private let contentFrame: () -> NSRect?
    private let picture: (NSRect) -> NSImage?
    private var effect: NSObject?
    private weak var pictureWindow: NSWindow?
    private var completion: (() -> Void)?

    private enum Timing {
        static let open: TimeInterval = 0.5
        static let close: TimeInterval = 0.2
        static let fade: TimeInterval = 0.03
    }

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

    func prepareToOpen(from source: NSRect) {
        stop()
        prepare(.open, source: source)
    }

    func open() {
        window?.alphaValue = 1
        run(.open)
    }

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
        let done: @convention(block) () -> Void = { [weak self, weak effect] in
            MainActor.assumeIsolated {
                guard let self, let effect, self.effect === effect else { return }
                self.finish()
            }
        }
        effect.perform(Library.setCompletionBlock, with: unsafeBitCast(done, to: AnyObject.self))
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

    private struct Library {
        static let shared = Library()
        static let setCompletionBlock = NSSelectorFromString("setCompletionBlock:")
        static let prepare = NSSelectorFromString("prepare")
        static let invoke = NSSelectorFromString("invoke")
        static let abort = NSSelectorFromString("abort")

        private typealias MakeEffect = @convention(c) (AnyClass, Selector, NSWindow, NSRect, NSImage?, NSRect, NSRect, Double, Bool) -> AnyObject?
        private typealias SetInverted = @convention(c) (AnyObject, Selector, Bool) -> Void

        let effect: (NSWindow, NSRect, NSImage?, NSRect, TimeInterval) -> NSObject?
        let setInverted: (NSObject, Bool) -> Void

        static func removeFades(from effect: NSObject, of window: NSWindow) -> NSWindow? {
            let get = NSSelectorFromString("subEffects"), set = NSSelectorFromString("setSubEffects:"), windowOf = NSSelectorFromString("window")
            guard let fade: AnyClass = NSClassFromString("QLFadeWindowEffect"),
                  let scale: AnyClass = NSClassFromString("QLScaleWindowEffect"),
                  effect.responds(to: get), effect.responds(to: set),
                  let parts = effect.perform(get)?.takeUnretainedValue() as? [NSObject] else { return nil }
            let rest = parts.filter { !$0.isKind(of: fade) }
            guard rest.count == 1, let picture = rest.first, picture.isKind(of: scale), picture.responds(to: windowOf),
                  let pictureWindow = picture.perform(windowOf)?.takeUnretainedValue() as? NSWindow,
                  pictureWindow !== window else { return nil }
            effect.perform(set, with: rest)
            return pictureWindow
        }

        private init?() {
            dlopen("/System/Library/Frameworks/Quartz.framework/Frameworks/QuickLookUI.framework/QuickLookUI", RTLD_LAZY)
            let make = NSSelectorFromString("scaleEffectWithWindow:itemFrame:image:itemContentFrame:windowContentFrame:duration:transitionOnTop:")
            let inverted = NSSelectorFromString("setInverted:")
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
                makeEffect(library, make, window, item, image, NSRect(origin: .zero, size: item.size), content, duration, true) as? NSObject
            }
            self.setInverted = { effect, value in setInverted(effect, inverted, value) }
        }
    }
}

extension NSWindow {
    func serverPicture(of frame: NSRect) -> NSImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard windowNumber > 0, let screenTop = NSScreen.screens.first?.frame.maxY,
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let area = CGRect(x: frame.minX, y: screenTop - frame.maxY, width: frame.width, height: frame.height)
        guard let image = capture(area, 1 << 3, UInt32(windowNumber), 1 | 1 << 3)?.takeRetainedValue(),
              image.width > 1, image.height > 1 else { return nil }
        return NSImage(cgImage: image, size: frame.size)
    }
}
