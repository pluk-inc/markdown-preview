import MDCore
import UIKit

struct PageHeading {
    let level: Int
    let title: String
}

final class PageView: UIScrollView {
    let core: UnsafeMutableRawPointer
    private let loop: RenderLoop
    private let canvas = PageCanvas()
    private let tasks: TaskBoxes

    private struct Geometry: Equatable {
        var size: CGSize
        var insets: UIEdgeInsets
        var scale: CGFloat
    }

    private static let headingRoom: CGFloat = 8
    private static let caretRoom: CGFloat = 16
    private static let undoGap = 0.8
    private static let headingReach: CGFloat = 40

    private var geometry: Geometry?
    private var hasDocument = false
    private var frameOffset: CGFloat?
    private var styleIsStale = true
    private var isInBackground = false
    private var layoutRevision = 0

    weak var inputDelegate: UITextInputDelegate?
    lazy var tokenizer: UITextInputTokenizer = PageTokenizer(page: self)
    var markedTextStyle: [NSAttributedString.Key: Any]?
    var markedText: MarkedText?
    var sourceCopy: SourceCopy?
    var lineGoal: LineGoal?
    var characterToDelete: SourceRange?
    var editingBar: UIView?
    var caretDidChange: (() -> Void)?
    var sourceDidChange: (() -> Void)?
    private(set) lazy var coreUndoManager = {
        let manager = CoreUndoManager()
        manager.page = self
        return manager
    }()
    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    private let textInteraction = UITextInteraction(for: .editable)
    private var keyboardHeight: CGFloat = 0

    private(set) var isEditing = false
    var isLocked = false

    init() {
        let layer = canvas.metalLayer
        guard let core = mdcore_create(Unmanaged.passUnretained(layer).toOpaque()) else {
            fatalError("mdcore_create gave no renderer")
        }
        self.core = core
        mdcore_set_undo_gap(core, Self.undoGap)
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
        center.addObserver(self, selector: #selector(keyboardWillChange),
                           name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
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
        setMarkdown(markdown)
        hasDocument = true
        mdcore_forget_history(core)
        geometry = nil
        setNeedsLayout()
    }

    func replaceSource(_ markdown: Data) {
        let isSame = withSource { source in markdown.withUnsafeBytes { $0.elementsEqual(UnsafeRawBufferPointer(source)) } }
        guard !isSame else { return }
        changeSelection {
            inputDelegate?.textWillChange(self)
            markedText = nil
            setMarkdown(markdown)
            inputDelegate?.textDidChange(self)
            caretDidMove()
        }
    }

    private func setMarkdown(_ markdown: Data) {
        markdown.withUnsafeBytes { bytes in
            mdcore_set_markdown(core, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
        }
    }

    var source: String { withSource { String(decoding: $0, as: UTF8.self) } }

    var sourceData: Data { withSource { Data(buffer: $0) } }

    var hasHeadings: Bool {
        var count = 0
        var titles: UnsafePointer<UInt8>?
        return hasDocument && mdcore_outline(core, &count, &titles) != nil && count > 0
    }

    var headings: [PageHeading] {
        var count = 0
        var titles: UnsafePointer<UInt8>?
        guard hasDocument, let headings = mdcore_outline(core, &count, &titles), let titles else { return [] }
        return UnsafeBufferPointer(start: headings, count: count).map { heading in
            let title = UnsafeBufferPointer(start: titles + heading.title_start, count: heading.title_end - heading.title_start)
            return PageHeading(level: heading.level, title: String(decoding: title, as: UTF8.self))
        }
    }

    var currentHeading: Int? {
        let line = contentOffset.y + safeAreaInsets.top + Self.headingReach
        let heading = loop.betweenFrames { mdcore_heading_at(core, line) }
        return heading >= 0 ? heading : nil
    }

    func scroll(toHeading index: Int) {
        var top = 0.0
        guard hasDocument, mdcore_heading_top(core, index, &top) else { return }
        updatePageArea()
        let y = top - safeAreaInsets.top - Self.headingRoom
        setContentOffset(CGPoint(x: 0, y: clamped(y)), animated: true)
    }

    var pageX: CGFloat { canvas.frame.minX }

    override var canBecomeFirstResponder: Bool { isEditing }
    override var inputAccessoryView: UIView? { isEditing ? editingBar : nil }

    func beginEditing() {
        guard hasDocument, !isEditing else { return }
        isEditing = true
        layoutIfNeeded()
        mdcore_caret_show(core, false)
        let top = contentOffset.y + safeAreaInsets.top
        mdcore_caret_set_in(core, top, max(top, contentOffset.y + bounds.height - safeAreaInsets.bottom))
        textInteraction.textInput = self
        addInteraction(textInteraction)
        becomeFirstResponder()
        changeSelection { caretDidMove() }
    }

    func endEditing() {
        guard isEditing else { return }
        markedText = nil
        resignFirstResponder()
        removeInteraction(textInteraction)
        mdcore_caret_clear(core)
        isEditing = false
    }

    func caretDidMove() {
        updatePageArea()
        loop.requestFrame(at: contentOffset.y)
        for case let display as UITextSelectionDisplayInteraction in interactions { display.setNeedsSelectionUpdate() }
        if !isTracking { keepCaretInView() }
        caretDidChange?()
    }

    private func keepCaretInView() {
        var x = 0.0, y = 0.0, height = 0.0
        if markedText != nil, let selection = selectedTextRange {
            let caret = caretRect(for: selection.end)
            (y, height) = (caret.minY, caret.height)
            guard height > 0 else { return }
        } else if !mdcore_caret_rect(core, &x, &y, &height) {
            return
        }
        let top = contentOffset.y + safeAreaInsets.top + Self.caretRoom
        let bottom = contentOffset.y + bounds.height - bottomInset - Self.caretRoom
        var target = contentOffset.y
        if y < top { target -= top - y } else if y + height > bottom { target += y + height - bottom }
        target = clamped(target)
        if abs(target - contentOffset.y) > 0.5 { contentOffset.y = target }
    }

    private var bottomInset: CGFloat { max(safeAreaInsets.bottom, keyboardHeight) }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let window, let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let inWindow = window.convert(frame, from: window.screen.coordinateSpace)
        let bottom = superview.map { $0.convert(self.frame, to: window).maxY } ?? window.bounds.maxY
        keyboardHeight = inWindow.maxY < bottom ? 0 : max(0, bottom - inWindow.minY)
        updatePageArea()
        if isEditing { keepCaretInView() }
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
        let insets = UIEdgeInsets(top: safeAreaInsets.top - top, left: 0, bottom: bottomInset, right: 0)
        if contentInset != insets {
            contentInset = insets
            verticalScrollIndicatorInsets.bottom = bottomInset - safeAreaInsets.bottom
        }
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
