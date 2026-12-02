//
//  NativeRendererView+PinchCheck.swift
//  md-preview
//
//  A check of the pinch on the native page for a Debug build, with no
//  trackpad (`-MarkdownPreview.pinchCheck YES`).
//

#if DEBUG
import AppKit

extension NativeRendererView {
    /// A check of the pinch for a test build, with no trackpad: the launch
    /// argument `-MarkdownPreview.pinchCheck YES` scrolls into the document,
    /// sends two pinches (out, then in) through `pinchPage`, one event each
    /// 1/120 s of the clock and a pause of 3 s after each pinch (with three
    /// scrolls after the first), then a
    /// pinch whose end goes to another view, and writes the zoom, the saved
    /// zoom, the empties of the glyph cache, and the time in the event
    /// handler to standard error.
    func runPinchCheckIfAsked() {
        guard UserDefaults.standard.bool(forKey: "MarkdownPreview.pinchCheck") else { return }
        func say(_ text: String) { FileHandle.standardError.write(Data("[pinch-check] \(text)\n".utf8)) }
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
                return
            }
            let (phase, magnification) = steps[index]
            index += 1
            let before = textZoom
            let start = DispatchTime.now().uptimeNanoseconds
            pinchPage(phase: phase, magnification: magnification)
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
}
#endif
