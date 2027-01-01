//
//  NativeImageAnimator.swift
//  md-preview
//
//  The pictures of a document of the native page that move: an animated
//  GIF, PNG, or WebP.
//

import Foundation
import QuartzCore
import MDCore

/// The core knows nothing of an animation: the host gives it the next
/// picture of each one at its time (`mdcore_set_image_frame`). An
/// animation starts with the first pixels of its picture and stays until
/// the file changes, its last reference goes away or another document shows.
///
/// One timer, for the next picture that is due. An animation moves only
/// while its picture is in the view (`mdcore_image_shown`) and while the
/// view says that pictures can move (`canMove`): with no animation in
/// the view, no timer runs, and `play` starts it again. The view calls
/// `play` for each thing that can bring an animation into the view or
/// let it move again: a draw, the window, the system's setting.
@MainActor
final class NativeImageAnimator {
    /// The core of the view.
    var ctx: UnsafeMutableRawPointer?
    /// Pictures can move now.
    var canMove: () -> Bool = { false }
    /// A picture has other pixels: the view draws a frame.
    var didShow: () -> Void = {}

    private enum State {
        /// For its time, or for a place in the view.
        case waiting
        /// Its next picture is read now.
        case loading
        /// It played as many times as its file says (its last picture
        /// stays), or its file is gone.
        case ended
    }

    private struct Animation {
        let id = UUID()
        /// The picture that shows.
        var frame = 0
        /// How many times the animation came to its end.
        var played = 0
        /// When the next picture shows (`CACurrentMediaTime`).
        var due: CFTimeInterval
        var state = State.waiting
        /// The pixels that show: a next picture with the same pixels (a
        /// part of an animation where nothing moves) is not given to
        /// the core, and the page draws no frame for it.
        var shown: Data?
    }

    private var store: NativeImageStore?
    /// By the address of the image.
    private var animations: [String: Animation] = [:]
    private var timer: Timer?
    /// The time that the timer runs for.
    private var timerDue: CFTimeInterval = 0

    /// Another document shows: its pictures come from another store.
    func reset(store: NativeImageStore) {
        self.store = store
        animations = [:]
        timer?.invalidate()
        timer = nil
    }

    func stop(_ address: String) {
        guard animations.removeValue(forKey: address) != nil, animations.isEmpty, let store else { return }
        reset(store: store)
    }

    /// The picture that the animation of an address is at; 0 for a
    /// picture that does not move.
    func frame(of address: String) -> Int {
        animations[address]?.frame ?? 0
    }

    /// The first picture of an animation shows: the next one comes after
    /// `delay` seconds. Nothing for an animation that plays.
    func start(_ address: String, after delay: Double) {
        guard animations[address] == nil else { return }
        animations[address] = Animation(due: CACurrentMediaTime() + delay)
        play()
    }

    /// Starts the timer for the next picture that is due, if it does not
    /// run for that time or an earlier one: the next picture of a fast
    /// animation does not wait for the time of a slow one.
    func play() {
        guard !animations.isEmpty, canMove(),
              let due = animations.values.lazy.filter({ $0.state == .waiting }).map(\.due).min() else { return }
        if timer != nil {
            guard due < timerDue else { return }
            timer?.invalidate()
        }
        timerDue = due
        let timer = Timer(timeInterval: max(due - CACurrentMediaTime(), 0), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showDueFrames() }
        }
        // Also while a scroll or a menu holds the run loop.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// How long an animation that is not in the view waits for the next
    /// look at where it is.
    private static let hiddenWait: CFTimeInterval = 0.2

    private func showDueFrames() {
        timer = nil
        guard canMove(), let store else { return }
        let now = CACurrentMediaTime()
        var inView = false
        for (address, animation) in animations where animation.state == .waiting {
            var width = 0, height = 0
            guard mdcore_image_shown(ctx, address, address.utf8.count, &width, &height) else {
                // No work for a picture that the reader does not see. A
                // draw (a scroll) starts the timer again.
                animations[address]?.due = now + Self.hiddenWait
                continue
            }
            inView = true
            guard animation.due <= now else { continue }
            animations[address]?.state = .loading
            Task { [weak self] in
                let pixels = await store.pixels(of: address, width: width, height: height, frame: animation.frame + 1)
                guard let self, self.animations[address]?.id == animation.id else { return }
                self.show(pixels, of: address, after: animation)
            }
        }
        if inView { play() }
    }

    /// The next picture of an animation was read. `nil`: the picture is
    /// gone (no memory, a file that was removed), and what shows stays.
    private func show(_ pixels: NativeImageStore.Pixels?, of address: String, after animation: Animation) {
        var next = animation
        // The store gives the first picture after the last.
        if let part = pixels?.animation, part.frame == 0 { next.played += 1 }
        guard let pixels, let part = pixels.animation, part.plays == 0 || next.played < part.plays else {
            next.state = .ended
            animations[address] = next
            return
        }
        next.frame = part.frame
        // From the time that the picture was due, so the animation has
        // its speed; from now after a wait (out of the view).
        next.due = max(animation.due + part.delay, CACurrentMediaTime())
        guard pixels.bytes != next.shown else {
            animations[address] = next
            play()
            return
        }
        next.shown = pixels.bytes
        animations[address] = next
        pixels.give(to: ctx, for: address, asFrame: true)
        // The view draws a frame and calls `play` for the next picture.
        didShow()
    }
}

extension NativeImageStore.Pixels {
    /// Gives the pixels to the core for the picture of an address.
    /// `asFrame`: as the next picture of an animation, which takes the
    /// place of the one before at each size.
    @MainActor
    func give(to ctx: UnsafeMutableRawPointer?, for address: String, asFrame: Bool = false) {
        bytes.withUnsafeBytes {
            if asFrame {
                mdcore_set_image_frame(ctx, address, address.utf8.count, $0.baseAddress, width, height, bytesPerRow)
            } else {
                mdcore_set_image_pixels(ctx, address, address.utf8.count, $0.baseAddress, width, height, bytesPerRow)
            }
        }
    }
}

extension NativeImageStore {
    /// Gives the core the sizes of pictures (`nil`: no picture). From any
    /// thread: the core lays out the blocks of the pictures again.
    nonisolated static func give(_ sizes: [(address: String, size: Size?)],
                                 to ctx: UnsafeMutableRawPointer?) {
        // The addresses as C strings that live for the call.
        let names = sizes.map { strdup($0.address) }
        defer { names.forEach { free($0) } }
        let answers = zip(sizes, names).map { entry, name in
            mdcore_image_size(address: name, length: entry.address.utf8.count,
                              width: entry.size?.width ?? 0, height: entry.size?.height ?? 0,
                              pixels_wide: entry.size?.pixelsWide ?? 0)
        }
        mdcore_set_image_sizes(ctx, answers, answers.count)
    }
}
