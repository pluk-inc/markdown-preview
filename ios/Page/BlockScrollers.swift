import MDCore
import UIKit

final class BlockScrollers: NSObject, UIScrollViewDelegate {
    var didScroll: (() -> Void)?

    private let core: UnsafeMutableRawPointer
    private var buffer = [mdcore_scrolling_code](repeating: mdcore_scrolling_code(), count: 16)
    private let pool = ViewPool<UIScrollView> {
        let scroller = UIScrollView()
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.scrollsToTop = false
        return scroller
    }

    init(core: UnsafeMutableRawPointer) {
        self.core = core
    }

    func update(in page: UIScrollView, x: CGFloat, range: ClosedRange<CGFloat>) {
        let blocks = coreList(of: mdcore_scrolling_code(), into: &buffer) {
            mdcore_scrolling_codes(core, range.lowerBound, range.upperBound, $0, $1)
        }
        pool.show(blocks.map(\.id), in: page) { index, scroller in
            let block = blocks[index]
            scroller.delegate = nil
            scroller.frame = CGRect(x: x + block.x, y: block.y, width: block.width, height: block.height)
            scroller.contentSize = CGSize(width: block.width + block.most_x, height: 0)
            if !scroller.isTracking, !scroller.isDecelerating { scroller.contentOffset.x = block.scroll_x }
            scroller.delegate = self
        }
    }

    func scrollViewDidScroll(_ scroller: UIScrollView) {
        if mdcore_code_scroll_to(core, scroller.tag, scroller.contentOffset.x) { didScroll?() }
    }
}
