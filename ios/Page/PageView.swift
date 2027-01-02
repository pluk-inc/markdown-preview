import MDCore
import UIKit

struct PageHeading: Equatable {
    let level: Int
    let title: String
}

final class PageView: UIScrollView {
    let core: UnsafeMutableRawPointer
    private let loop: RenderLoop
    private let canvas = PageCanvas()
    private let tasks: TaskBoxes
    private let blockScrollers: BlockScrollers
    private(set) lazy var pictures = PagePictures(core: core) { [weak self] in
        guard let self else { return false }
        return !isInBackground && window != nil && !UIAccessibility.isReduceMotionEnabled
    }
    private var controlsArea: (range: ClosedRange<CGFloat>, layout: Int, source: Int, x: CGFloat)?

    private struct Geometry: Equatable {
        var size: CGSize
        var left, right: CGFloat
        var scale: CGFloat
    }

    private static let headingRoom: CGFloat = 8
    private static let caretRoom: CGFloat = 16
    private static let undoGap = 0.8
    private static let headingReach: CGFloat = 40

    private var geometry: Geometry?
    private var barInsets = UIEdgeInsets.zero
    private var pageTop: CGFloat = 0
    private(set) var hasDocument = false
    private var frameOffset: CGFloat?
    private var styleIsStale = true
    private var isInBackground = false
    private var layoutRevision = 0
    private var jump: ((inout Double) -> Bool)?

    weak var inputDelegate: any UITextInputDelegate?
    lazy var tokenizer: any UITextInputTokenizer = PageTokenizer(page: self)
    var markedTextStyle: [NSAttributedString.Key: Any]?
    var markedText: MarkedText?
    var sourceCopy: SourceCopy?
    var lineGoal: LineGoal?
    var characterToDelete: SourceRange?
    var editingBar: UIView?
    var caretDidChange: (() -> Void)?
    var pageDidUpdate: (() -> Void)?
    private var headingsCopy: (revision: Int, headings: [PageHeading])?
    var sourceDidChange: (() -> Void)?
    var linkTapped: ((String) -> Void)?
    var pictureTapped: ((_ file: URL, _ isCopy: Bool) -> Void)?
    var editLink: (() -> Void)?
    var willFind: ((@escaping () -> Void) -> Void)?
    var noteTapped: ((String, CGRect) -> Void)?
    var noteReturns: [Int: CGFloat] = [:]
    private(set) lazy var coreUndoManager = {
        let manager = CoreUndoManager()
        manager.page = self
        return manager
    }()
    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    private let noKeyboard = UIView()
    private let textInteraction = UITextInteraction(for: .editable)
    private let readInteraction = UITextInteraction(for: .nonEditable)
    private(set) lazy var finder = UIFindInteraction(sessionDelegate: self)
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(pageTapped))
    private var keyboardHeight: CGFloat = 0

    private(set) var isEditing = false
    var isLocked = false
    var pageColor: UIColor?
    var findsWordStart = false

    init() {
        let layer = canvas.metalLayer
        guard let core = mdcore_create(Unmanaged.passUnretained(layer).toOpaque()) else {
            fatalError("mdcore_create gave no renderer")
        }
        self.core = core
        mdcore_set_undo_gap(core, Self.undoGap)
        CoreWords.give(to: core)
        loop = RenderLoop(core: core)
        tasks = TaskBoxes(core: core)
        blockScrollers = BlockScrollers(core: core)
        super.init(frame: .zero)
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        delegate = self
        addSubview(canvas)
        loop.didDraw = { [weak self] animates in
            if animates { self?.controlsArea = nil }
            self?.updatePageArea()
        }
        loop.didFinishFrame = { [weak self] in self?.pictures.play() }
        pictures.hasAnimation = { [weak self] in self?.loop.tellEachFrame($0) }
        loop.didWantImages = { [weak self] in self?.pictures.load() }
        pictures.didChangePixels = { [weak self] in self?.requestFrame() }
        pictures.didChangeSizes = { [weak self] in self?.pageDidChange() }
        tasks.toggled = { [weak self] in self?.setTask(onLine: $0, checked: $1) }
        blockScrollers.didScroll = { [weak self] in
            self?.requestFrame()
            self?.updateSelectionDisplay()
        }
        textInteraction.textInput = self
        readInteraction.textInput = self
        addInteraction(readInteraction)
        finder.optionsMenuProvider = { [weak self] _ in self?.findOptions() }
        addInteraction(finder)
        addGestureRecognizer(tap)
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
        center.addObserver(self, selector: #selector(reduceMotionDidChange),
                           name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(willEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    isolated deinit {
        loop.close()
        mdcore_destroy(core)
    }

    func open(_ markdown: Data, folder: URL?) {
        setMarkdown(markdown)
        pictures.open(folder: folder)
        hasDocument = true
        mdcore_forget_history(core)
        mdcore_select_none(core)
        noteReturns = [:]
        geometry = nil
        setNeedsLayout()
        becomeFirstResponder()
    }

    func close() {
        finder.dismissFindNavigator()
        open(Data(), folder: nil)
        _ = resignFirstResponder()
        hasDocument = false
        sourceCopy = nil
        headingsCopy = nil
        updatePageArea()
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
            if !isEditing { caretDidChange?() }
        }
    }

    private func setMarkdown(_ markdown: Data) {
        jump = nil
        markdown.withUnsafeBytes { bytes in
            mdcore_set_markdown(core, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
        }
    }

    var source: String { withSource { String(decoding: $0, as: UTF8.self) } }

    var sourceData: Data { withSource { Data(buffer: $0) } }

    var headings: [PageHeading] {
        guard hasDocument else { return [] }
        let revision = mdcore_document_revision(core)
        if let copy = headingsCopy, copy.revision == revision { return copy.headings }
        let headings = Self.headings(of: core)
        headingsCopy = (revision, headings)
        return headings
    }

    static func headings(of core: UnsafeMutableRawPointer) -> [PageHeading] {
        var count = 0
        var titles: UnsafePointer<UInt8>?
        guard let headings = mdcore_outline(core, &count, &titles), let titles else { return [] }
        return UnsafeBufferPointer(start: headings, count: count).map { heading in
            let title = UnsafeBufferPointer(start: titles + heading.title_start, count: heading.title_end - heading.title_start)
            return PageHeading(level: heading.level, title: String(decoding: title, as: UTF8.self))
        }
    }

    enum HeadingInView {
        case busy, none, heading(Int)
    }

    var headingInView: HeadingInView {
        let heading = mdcore_heading_at(core, contentOffset.y + safeAreaInsets.top + Self.headingReach)
        return heading >= 0 ? .heading(heading) : heading == -1 ? .none : .busy
    }

    func scroll(toHeading index: Int) {
        guard hasDocument else { return }
        scroll(toPlace: { [core] in mdcore_heading_top(core, index, &$0) })
    }

    @discardableResult
    func scroll(toPlace place: @escaping (inout Double) -> Bool) -> Bool {
        jump = nil
        var top = 0.0
        guard place(&top) else { return false }
        updatePageArea()
        let y = clamped(top - safeAreaInsets.top - mdcore_header_over(core, top) - Self.headingRoom)
        guard abs(y - contentOffset.y) > 0.5 else {
            setContentOffset(CGPoint(x: 0, y: y), animated: false)
            return true
        }
        scroll(toOffset: y)
        jump = place
        return true
    }

    func scroll(toOffset y: CGFloat) {
        jump = nil
        setContentOffset(CGPoint(x: 0, y: clamped(y)), animated: true)
    }

    var pageX: CGFloat { canvas.frame.minX }

    override var canBecomeFirstResponder: Bool { hasDocument }
    private var showsKeyboard: Bool { isEditing && panelHeight == 0 }
    override var inputView: UIView? { showsKeyboard ? nil : noKeyboard }
    override var inputAccessoryView: UIView? { showsKeyboard ? editingBar : nil }

    var panelHeight: CGFloat = 0 {
        didSet {
            guard panelHeight != oldValue else { return }
            if isEditing { reloadInputViews() }
            updatePageArea()
            if isEditing { keepCaretInView() }
        }
    }

    func beginEditing() {
        guard hasDocument, !isEditing else { return }
        isEditing = true
        layoutIfNeeded()
        mdcore_caret_show(core, false)
        placeCaretInView()
        tap.isEnabled = false
        removeInteraction(readInteraction)
        addInteraction(textInteraction)
        reloadInputViews()
        becomeFirstResponder()
        for display in selectionDisplays { display.isActivated = true }
        changeSelection { caretDidMove() }
    }

    private var shownText: ClosedRange<Double> {
        let top = contentOffset.y + safeAreaInsets.top
        return top...max(top, contentOffset.y + bounds.height - bottomInset)
    }

    var isCaretInView: Bool {
        var x = 0.0, y = 0.0, height = 0.0
        return mdcore_caret_rect(core, &x, &y, &height) && shownText.overlaps(y...(y + height))
    }

    func placeCaretInView() {
        let top = shownText.lowerBound
        mdcore_caret_set_in(core, top + mdcore_header_over(core, top), shownText.upperBound)
    }

    func endEditing() {
        guard isEditing else { return }
        markedText = nil
        _ = resignFirstResponder()
        removeInteraction(textInteraction)
        mdcore_caret_clear(core)
        mdcore_select_none(core)
        isEditing = false
        addInteraction(readInteraction)
        tap.isEnabled = true
        becomeFirstResponder()
        pageDidChange()
    }

    func pageDidChange() {
        updatePageArea()
        requestFrame()
        if finder.isFindNavigatorVisible { finder.updateResultCount() }
        pageDidUpdate?()
    }

    func caretDidMove() {
        pageDidChange()
        updateSelectionDisplay()
        if !isTracking { keepCaretInView() }
        if isEditing { caretDidChange?() }
    }

    private func updateSelectionDisplay() {
        for display in selectionDisplays { display.setNeedsSelectionUpdate() }
    }

    private var selectionDisplays: [UITextSelectionDisplayInteraction] {
        interactions.compactMap { $0 as? UITextSelectionDisplayInteraction }
    }

    private func keepCaretInView() {
        jump = nil
        var x = 0.0, y = 0.0, height = 0.0
        if markedText != nil, let selection = selectedTextRange {
            let caret = caretRect(for: selection.end)
            (y, height) = (caret.minY, caret.height)
            guard height > 0 else { return }
        } else if !mdcore_caret_rect(core, &x, &y, &height) {
            return
        }
        let shown = shownRange
        let header = mdcore_header_over(core, y)
        var target = contentOffset.y
        if y - header < shown.lowerBound { target -= min(shown.lowerBound + header - y, shown.upperBound - y - height) } else if y + height > shown.upperBound { target += y + height - shown.upperBound }
        target = clamped(target)
        if abs(target - contentOffset.y) > 0.5 { contentOffset.y = target }
    }

    private var shownRange: ClosedRange<CGFloat> {
        let top = contentOffset.y + safeAreaInsets.top + Self.caretRoom
        return top...max(top, contentOffset.y + bounds.height - bottomInset - Self.caretRoom)
    }

    private func shows(top: CGFloat, height: CGFloat) -> Bool {
        top - mdcore_header_over(core, top) >= shownRange.lowerBound && top + height <= shownRange.upperBound
    }

    func reveal(top: CGFloat, height: CGFloat) {
        jump = nil
        guard !shows(top: top, height: height) else { return }
        let room = bounds.height - safeAreaInsets.top - bottomInset
        let above = max(mdcore_header_over(core, top), min(room / 3, room - height - Self.caretRoom))
        setContentOffset(CGPoint(x: 0, y: clamped(top - safeAreaInsets.top - above)), animated: false)
    }

    private var coreBottomInset: CGFloat = 0

    private var bottomInset: CGFloat { max(safeAreaInsets.bottom, keyboardHeight, panelHeight > 0 ? panelHeight + safeAreaInsets.bottom : 0) }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let window, let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let inWindow = window.convert(frame, from: window.screen.coordinateSpace)
        let bottom = superview.map { $0.convert(self.frame, to: window).maxY } ?? window.bounds.maxY
        let match = (finder.activeFindSession as? PageFindSession)?.match.flatMap { shows(top: $0.top, height: $0.height) ? $0 : nil }
        keyboardHeight = inWindow.maxY < bottom ? 0 : max(0, bottom - inWindow.minY)
        updatePageArea()
        if let match { reveal(top: match.top, height: match.height) }
        if isEditing, isFirstResponder { keepCaretInView() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard hasDocument, !isInBackground, window != nil, bounds.width > 0, bounds.height > 0 else { return }
        let insets = safeAreaInsets
        let next = Geometry(size: bounds.size, left: insets.left, right: insets.right, scale: traitCollection.displayScale)
        if styleIsStale || next != geometry {
            relayout(next)
        } else {
            if insets != barInsets { barsDidChange() }
            placeCanvas()
            mdcore_note_scroll(core, contentOffset.y)
            if frameOffset != contentOffset.y { requestFrame() }
        }
        updateControls()
        pageDidUpdate?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        pictures.play()
    }

    @objc private func reduceMotionDidChange() { pictures.play() }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func requestFrame() {
        frameOffset = contentOffset.y
        loop.requestFrame(at: contentOffset.y)
    }

    private func barsDidChange() {
        let isScrolling = isTracking || isDecelerating || isScrollAnimating
        let wasAtTop = contentOffset.y <= pageTop - barInsets.top
        barInsets = safeAreaInsets
        setBarInsets()
        let y = wasAtTop ? offsetRange.lowerBound : clamped(contentOffset.y)
        if !isScrolling, contentOffset.y != y { contentOffset.y = y }
    }

    private func relayout(_ next: Geometry) {
        let previous = geometry, top = safeAreaInsets.top
        let previousTop = previous == nil ? top : barInsets.top
        geometry = next
        barInsets = safeAreaInsets
        if styleIsStale || previous?.size != next.size {
            (finder.activeFindSession as? PageFindSession)?.match = nil
        }
        if styleIsStale {
            styleIsStale = false
            let style = PageStyle(traits: traitCollection)
            style.apply(to: core)
            backgroundColor = pageColor ?? style.pageColor
        }
        if previous == nil { contentOffset.y = -top }
        placeCanvas()
        let offset = contentOffset.y
        mdcore_note_scroll(core, offset)
        let moved = offset - (top - previousTop)
        let y = loop.drawWithTransaction {
            mdcore_set_top_inset(core, previousTop)
            mdcore_set_top_inset(core, top)
            mdcore_note_scroll(core, moved)
            mdcore_resize(core, canvas.bounds.width, canvas.bounds.height, next.scale)
            updatePageArea()
            return previous == nil ? offsetRange.lowerBound : clamped(moved)
        }
        updatePageArea()
        if contentOffset.y != y { contentOffset.y = y }
        placeCanvas()
        requestFrame()
        pictures.play()
    }

    var offsetRange: ClosedRange<CGFloat> {
        let top = -contentInset.top
        return top...max(top, contentSize.height + contentInset.bottom - bounds.height)
    }

    func clamped(_ y: CGFloat) -> CGFloat {
        min(max(y, offsetRange.lowerBound), offsetRange.upperBound)
    }

    private func placeCanvas() {
        let insets = safeAreaInsets
        canvas.frame = CGRect(x: insets.left, y: contentOffset.y,
                              width: bounds.width - insets.left - insets.right, height: bounds.height)
    }

    private func setBarInsets() {
        let insets = UIEdgeInsets(top: safeAreaInsets.top - pageTop, left: 0, bottom: bottomInset, right: 0)
        guard contentInset != insets else { return }
        contentInset = insets
        verticalScrollIndicatorInsets.bottom = bottomInset - safeAreaInsets.bottom
    }

    private func updatePageArea() {
        if coreBottomInset != bottomInset {
            coreBottomInset = bottomInset
            mdcore_set_bottom_inset(core, bottomInset)
            requestFrame()
        }
        var top = 0.0, height = 0.0
        layoutRevision = mdcore_page_area(core, &top, &height)
        pageTop = top
        setBarInsets()
        let size = CGSize(width: 0, height: top + height)
        if contentSize != size { contentSize = size }
        updateControls()
    }

    private func updateControls() {
        let height = bounds.height, y = contentOffset.y, x = canvas.frame.minX
        let source = mdcore_source_revision(core)
        if let area = controlsArea, area.layout == layoutRevision, area.source == source, area.x == x,
           area.range.contains(y - height / 4), area.range.contains(y + height * 1.25) { return }
        let range = (y - height)...(y + height * 2)
        controlsArea = (range, layoutRevision, source, x)
        tasks.update(in: self, x: x, range: range)
        blockScrollers.update(in: self, x: x, range: range)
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

extension PageView: UIScrollViewDelegate {
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        if let jump { scroll(toPlace: jump) }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { jump = nil }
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
