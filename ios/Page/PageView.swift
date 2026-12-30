import MDCore
import UIKit

final class PageView: UIScrollView {
    private let core: UnsafeMutableRawPointer
    private let loop: RenderLoop
    private let canvas = PageCanvas()
    private let tasks: TaskBoxes

    private struct Geometry: Equatable {
        var size: CGSize
        var insets: UIEdgeInsets
        var scale: CGFloat
    }

    private var geometry: Geometry?
    private var hasDocument = false
    private var frameOffset: CGFloat?
    private var styleIsStale = true
    private var isInBackground = false
    private var layoutRevision = 0

    init() {
        let layer = canvas.metalLayer
        guard let core = mdcore_create(Unmanaged.passUnretained(layer).toOpaque()) else {
            fatalError("mdcore_create gave no renderer")
        }
        self.core = core
        loop = RenderLoop(core: core)
        tasks = TaskBoxes(core: core)
        super.init(frame: .zero)
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        addSubview(canvas)
        loop.didDraw = { [weak self] in self?.updatePageArea() }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self,
            UITraitLegibilityWeight.self, UITraitAccessibilityContrast.self, UITraitDisplayScale.self,
        ]) { (view: PageView, _: UITraitCollection) in
            view.styleIsStale = true
            view.setNeedsLayout()
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didEnterBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(willEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    isolated deinit {
        loop.close()
        mdcore_destroy(core)
    }

    func open(_ markdown: Data) {
        markdown.withUnsafeBytes { bytes in
            mdcore_set_markdown(core, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
        }
        hasDocument = true
        mdcore_forget_history(core)
        geometry = nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard hasDocument, !isInBackground, window != nil, bounds.width > 0, bounds.height > 0 else { return }
        let next = Geometry(size: bounds.size, insets: safeAreaInsets, scale: traitCollection.displayScale)
        if next != geometry || styleIsStale {
            relayout(next)
        } else {
            placeCanvas()
            mdcore_note_scroll(core, contentOffset.y)
            if frameOffset != contentOffset.y { requestFrame() }
        }
        tasks.update(in: self, x: canvas.frame.minX, revision: layoutRevision)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func requestFrame() {
        frameOffset = contentOffset.y
        loop.requestFrame(at: contentOffset.y)
    }

    private func relayout(_ next: Geometry) {
        let previous = geometry
        geometry = next
        if styleIsStale {
            styleIsStale = false
            let style = PageStyle(traits: traitCollection)
            style.apply(to: core)
            backgroundColor = style.pageColor
        }
        placeCanvas()
        let offset = contentOffset.y
        mdcore_note_scroll(core, offset)
        let moved = offset - (next.insets.top - (previous ?? next).insets.top)
        let y = loop.drawWithTransaction {
            mdcore_set_top_inset(core, next.insets.top)
            mdcore_note_scroll(core, moved)
            mdcore_resize(core, canvas.bounds.width, canvas.bounds.height, next.scale)
            updatePageArea()
            return previous == nil ? offsetRange.lowerBound : clamped(moved)
        }
        frameOffset = y
        updatePageArea()
        if contentOffset.y != y { contentOffset.y = y }
        placeCanvas()
    }

    private var offsetRange: ClosedRange<CGFloat> {
        let top = -contentInset.top
        return top...max(top, contentSize.height + contentInset.bottom - bounds.height)
    }

    private func clamped(_ y: CGFloat) -> CGFloat {
        min(max(y, offsetRange.lowerBound), offsetRange.upperBound)
    }

    private func placeCanvas() {
        let insets = safeAreaInsets
        canvas.frame = CGRect(x: insets.left, y: contentOffset.y,
                              width: bounds.width - insets.left - insets.right, height: bounds.height)
    }

    private func updatePageArea() {
        var top = 0.0, height = 0.0
        layoutRevision = mdcore_page_area(core, &top, &height)
        let insets = UIEdgeInsets(top: safeAreaInsets.top - top, left: 0, bottom: safeAreaInsets.bottom, right: 0)
        if contentInset != insets { contentInset = insets }
        let size = CGSize(width: 0, height: top + height)
        if contentSize != size { contentSize = size }
        tasks.update(in: self, x: canvas.frame.minX, revision: layoutRevision)
    }

    @objc private func didEnterBackground() {
        isInBackground = true
        loop.pause()
    }

    @objc private func willEnterForeground() {
        isInBackground = false
        frameOffset = nil
        loop.resume()
        setNeedsLayout()
    }
}

private final class PageCanvas: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        metalLayer.maximumDrawableCount = 3
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
