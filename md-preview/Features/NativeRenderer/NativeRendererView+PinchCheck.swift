//
//  NativeRendererView+PinchCheck.swift
//  md-preview
//
//  A check of the pinch on the native page for a Debug build, with no
//  trackpad (`-MarkdownPreview.pinchCheck YES`).
//

#if DEBUG
import AppKit
import MDCore

extension NativeRendererView {
    /// A check of the pinch for a test build, with no trackpad: the launch
    /// argument `-MarkdownPreview.pinchCheck YES` scrolls into the document,
    /// sends two pinches (out, then in) through `pinch` at a point off the
    /// diagrams, one event each 1/120 s of the clock and a pause of 3 s
    /// after each pinch (with three scrolls after the first), then a
    /// pinch whose end goes to another view, and writes the zoom, the saved
    /// zoom, the empties of the glyph cache, and the time in the event
    /// handler to standard error. In a document with a diagram, then two
    /// gestures that cross its edge (`runPinchCheckOwners`): each keeps
    /// the owner of its begin.
    func runPinchCheckIfAsked() {
        guard UserDefaults.standard.bool(forKey: "MarkdownPreview.pinchCheck") else { return }
        let say = Self.pinchCheckSay
        say("responsive scrolling: \(Self.pageKeepsResponsiveScrolling)")
        let steps: [(NSEvent.Phase, CGFloat)] =
            [(.began, 0)] + Array(repeating: (.changed, 0.02), count: 30) + [(.ended, 0)]
            + [(.began, 0)] + Array(repeating: (.changed, -0.03), count: 30) + [(.ended, 0)]
            // No end: it went to a view above the page.
            + [(.began, 0)] + Array(repeating: (.changed, 0.01), count: 10)
        var index = 0
        var times: [Double] = []
        var zooms = 0
        var began: UInt64 = 0
        var clock = DispatchTime.now()
        func step() {
            guard index < steps.count else {
                let sorted = times.sorted()
                say("events \(sorted.count): handler median \(String(format: "%.2f", sorted[sorted.count / 2])) ms max \(String(format: "%.2f", sorted.last ?? 0)) ms")
                // What the next pinch (`PageArea.magnify`, phase began)
                // does with a pinch whose end it did not get.
                say("lost end: pinching \(isPinchingPage) zoom \(String(format: "%.3f", textZoom))")
                endPinch()
                let saved = UserDefaults.standard.object(forKey: TextSizeSetting.defaultsKey) as? NSNumber
                say("next began: pinching \(isPinchingPage) zoom \(String(format: "%.3f", textZoom)) saved \(saved.map { "\($0)" } ?? "none") glyph cache empties \(glyphCacheEmpties)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.runPinchCheckOwners() }
                return
            }
            let (phase, magnification) = steps[index]
            index += 1
            let before = textZoom
            let start = DispatchTime.now().uptimeNanoseconds
            // In the margin, where no diagram is.
            pinch(phase: phase, magnification: magnification, at: NSPoint(x: 1, y: pinchCheckOffset + 10))
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            if magnification != 0 { times.append(ms) }
            if textZoom != before { zooms += 1 }
            if phase == .began { began = DispatchTime.now().uptimeNanoseconds; zooms = 0 }
            if phase == .ended, index == 32 {
                // Scrolls past the part that the core shows, at the new
                // size: a full glyph atlas is emptied once, not at each.
                for (n, delay) in [1.0, 1.5, 2.0].enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        self.pinchCheckScroll(toY: self.pinchCheckOffset + 6000)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            say("scroll \(n + 1) offset \(self.pinchCheckOffset) empties \(self.glyphCacheEmpties)")
                        }
                    }
                }
            }
            if phase == .ended {
                say("pinch of 30 events in \(Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6) ms, \(zooms) zooms in the event handler")
            }
            if phase != .changed || index % 10 == 0 {
                let saved = UserDefaults.standard.object(forKey: TextSizeSetting.defaultsKey) as? NSNumber
                say("step \(index) phase \(phase.rawValue) zoom \(String(format: "%.3f", textZoom)) saved \(saved.map { "\($0)" } ?? "none") handler \(String(format: "%.2f", ms)) ms offset \(pinchCheckOffset) empties \(glyphCacheEmpties)")
            }
            // The events of a trackpad come at their times, also while a
            // frame holds the main thread; a pause of 3 s after each pinch
            // is for a picture of the page.
            if phase == .ended { clock = .now() + 3 } else { clock = clock + 1.0 / 120 }
            DispatchQueue.main.asyncAfter(deadline: clock) { step() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            // Not at the top: the reader's line must stay in its place.
            self.pinchCheckScroll(toY: 1500)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            say("start zoom \(self.textZoom) offset \(self.pinchCheckOffset) empties \(self.glyphCacheEmpties)")
            clock = .now()
            step()
        }
    }

    nonisolated private static func pinchCheckSay(_ text: String) {
        FileHandle.standardError.write(Data("[pinch-check] \(text)\n".utf8))
    }

    /// Two gestures that cross the edge of the first diagram: one that
    /// begins on it and moves off (the diagram zooms, the page does not),
    /// and one that begins off it and moves on (the page zooms, the
    /// diagram does not).
    private func runPinchCheckOwners() {
        let say = Self.pinchCheckSay
        guard let first = pinchCheckFirstFigure() else { return say("owners: no diagram in the document") }
        pinchCheckScroll(toY: max(0, first.y - 200))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let figure = self.pinchCheckFigure(first.block) else { return say("owners: the diagram went") }
            let on = NSPoint(x: figure.x + figure.width / 2, y: figure.y + figure.height / 2)
            let off = NSPoint(x: on.x, y: figure.y - 20)
            say("owners: block \(figure.block) on a diagram: middle \(self.pinchCheckIsOnFigure(on)) above \(self.pinchCheckIsOnFigure(off))")
            self.pinchCheckGesture("on the diagram, then off", block: figure.block, from: on, to: off)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.pinchCheckGesture("off the diagram, then on", block: figure.block, from: off, to: on)
            }
        }
    }

    /// One gesture of 10 steps: 5 at `start`, 5 at `end`.
    private func pinchCheckGesture(_ name: String, block: Int, from start: NSPoint, to end: NSPoint) {
        let say = Self.pinchCheckSay
        let zoom = textZoom
        let saved = UserDefaults.standard.object(forKey: TextSizeSetting.defaultsKey) as? NSNumber
        let percent = pinchCheckFigure(block)?.percent ?? -1
        pinch(phase: .began, magnification: 0, at: start)
        for _ in 0..<5 { pinch(phase: .changed, magnification: 0.04, at: start) }
        let ownerAtEdge = pinchOwner
        for _ in 0..<5 { pinch(phase: .changed, magnification: 0.04, at: end) }
        let ownerAfter = pinchOwner
        pinch(phase: .ended, magnification: 0, at: end)
        let savedAfter = UserDefaults.standard.object(forKey: TextSizeSetting.defaultsKey) as? NSNumber
        func text(_ owner: PinchOwner?) -> String { owner.map { "\($0)" } ?? "none" }
        func text(_ number: NSNumber?) -> String { number.map { "\($0)" } ?? "none" }
        say("owners: \(name): owner \(text(ownerAtEdge)) then \(text(ownerAfter)), at the end \(text(pinchOwner)); "
            + "page zoom \(String(format: "%.3f", zoom)) to \(String(format: "%.3f", textZoom)), saved \(text(saved)) to \(text(savedAfter)); "
            + "diagram \(percent)% to \(pinchCheckFigure(block)?.percent ?? -1)%")
    }
}
#endif
