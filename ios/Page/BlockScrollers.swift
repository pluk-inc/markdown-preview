import MDCore
import UIKit

final class BlockScrollers: NSObject, UIScrollViewDelegate {
    private final class Scroller: UIScrollView {
        var id = 0
    }

    var didScroll: (() -> Void)?

    private let core: UnsafeMutableRawPointer
    private var buffer = [mdcore_scrolling_code](repeating: mdcore_scrolling_code(), count: 16)
    private var shown: [Int: Scroller] = [:]
    private var spare: [Scroller] = []

    init(core: UnsafeMutableRawPointer) {
        self.core = core
    }

    func update(in page: UIScrollView, x: CGFloat, range: ClosedRange<CGFloat>) {
        var count = mdcore_scrolling_codes(core, range.lowerBound, range.upperBound, &buffer, buffer.count)
        if count > buffer.count {
            buffer = [mdcore_scrolling_code](repeating: mdcore_scrolling_code(), count: count)
            count = min(mdcore_scrolling_codes(core, range.lowerBound, range.upperBound, &buffer, count), count)
        }
        let blocks = buffer[..<count]
        let ids = Set(blocks.map(\.id))
        for (id, scroller) in shown where !ids.contains(id) {
            scroller.isHidden = true
            spare.append(scroller)
            shown[id] = nil
        }
        for block in blocks {
            let scroller = shown[block.id] ?? spare.popLast() ?? makeScroller(in: page)
            shown[block.id] = scroller
            scroller.delegate = nil
            scroller.id = block.id
            scroller.isHidden = false
            scroller.frame = CGRect(x: x + block.x, y: block.y, width: block.width, height: block.height)
            scroller.contentSize = CGSize(width: block.width + block.most_x, height: 0)
            if !scroller.isTracking, !scroller.isDecelerating { scroller.contentOffset.x = block.scroll_x }
            scroller.delegate = self
        }
    }

    private func makeScroller(in page: UIScrollView) -> Scroller {
        let scroller = Scroller()
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.scrollsToTop = false
        page.addSubview(scroller)
        return scroller
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let scroller = scrollView as? Scroller, mdcore_code_scroll_to(core, scroller.id, scroller.contentOffset.x) else { return }
        didScroll?()
    }
}
