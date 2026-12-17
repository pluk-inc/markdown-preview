import AppKit

/// One table of a native page alone in a window, at all of the window's
/// width (Expand Table): the native renderer, in Read mode, with the
/// theme and the fonts of the document. The document and its edit state
/// stay as they are. The window has the look of the system's Quick Look
/// panel (`TableWindowFrame`): the reader makes it full screen, minimizes
/// it, or resizes it, and Escape closes it. It opens at the text size of
/// the view it came from; a zoom in it does not change the saved text size.
@MainActor
final class NativeTableWindow: NSObject, NSWindowDelegate, NSMenuItemValidation {
    static let shared = NativeTableWindow()
    private var tableWindow: NSWindow?
    private var frameView: TableWindowFrame?
    private var renderer: NativeRendererView? { frameView?.renderer }
    private let escapeMonitor = EscapeKeyMonitor()
    /// The text size that the window opened with: Actual Size goes back to it.
    private var openedZoom: CGFloat = 1

    /// `documentURL` and `openMarkdownFile` are of the page that the table
    /// came from: a link of the table goes where it goes there.
    func present(markdown: String, title: String?, assetBaseURL: URL?, textZoom: CGFloat,
                 documentURL: URL?, openMarkdownFile: ((URL, Bool) -> Bool)?,
                 loadsWebImages: Bool, relativeTo parent: NSWindow?) {
        guard !markdown.isEmpty else { return }
        let window: NSWindow
        let frameView: TableWindowFrame
        if let existing = tableWindow, let existingFrame = self.frameView {
            (window, frameView) = (existing, existingFrame)
        } else {
            let frame = (parent?.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1100, height: 800)
            // A window with no title bar of the system, as the Quick Look
            // panel: the frame (`TableWindowFrame`) is all of its look.
            window = TablePanelWindow(contentRect: frame.insetBy(dx: 32, dy: 32),
                                      styleMask: [.borderless, .closable, .resizable, .miniaturizable],
                                      backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            // A window that is not opaque gets a press only where its own
            // pixels show, and the glass is drawn by the system: with no
            // explicit `false`, a press on the strip goes to the window
            // behind it.
            window.ignoresMouseEvents = false
            // The strip and the edges move the window, as a title bar
            // does; the page takes its own drags (it selects).
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.fullScreenPrimary]
            window.setFrameAutosaveName("NativeTableWindow")
            window.delegate = self
            let renderer = NativeRendererView(frame: .zero)
            renderer.fillsWidth = true
            renderer.expandsTables = false
            // A pinch changes the text size of this window only, in the
            // limits of the zoom of a document.
            renderer.pinchZoomed = { [weak renderer] zoom, _ in renderer?.textZoom = MarkdownWebView.clampedZoom(zoom) }
            let content: NSView
            (content, frameView) = TableWindowFrame.make(renderer: renderer)
            window.contentView = content
            self.frameView = frameView
            tableWindow = window
        }
        let renderer = frameView.renderer
        window.title = title.flatMap { $0.isEmpty ? nil : $0 }
            ?? NSLocalizedString("Table", comment: "Expanded table window title")
        frameView.title = window.title
        frameView.markdown = markdown
        openedZoom = textZoom
        // A link resolves against the document that the table came from,
        // also after that window shows another one.
        // Expand Table in this window keeps the same document for links.
        renderer.documentURL = documentURL
        renderer.markdownFileOpened = openMarkdownFile
        renderer.linkActivated = { [weak self] href, inNewTab in
            self?.openLink(href, inNewTab: inNewTab, assetBase: assetBaseURL, document: documentURL, openMarkdownFile: openMarkdownFile)
        }
        renderer.assetBaseURL = assetBaseURL
        // The page's rule: a received share loads no pictures of the web.
        renderer.loadsWebImages = loadsWebImages
        // The theme and the reading settings of now (a new text size lays
        // out with them): a window that stays open does not follow a
        // change of them, as the table window of the web page.
        if renderer.textZoom != textZoom { renderer.textZoom = textZoom } else { renderer.applyStyle() }
        renderer.open(markdown, keepsScroll: false)
        // The page takes the keys, so Escape is caught before it.
        escapeMonitor.start { [weak self] in
            // Caps Lock is a lock state, not a modifier the reader holds.
            let modifiers = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
            // The key window, and not the window of the event: a key that
            // comes to the process with no window goes to the key window too.
            guard let tableWindow = self?.tableWindow, tableWindow.isKeyWindow, modifiers.isEmpty else { return false }
            tableWindow.close()
            return true
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(renderer)
        NSApp.activate()
    }

    /// A link of the table, as the page opens it: an address with the
    /// checks of an address, a Markdown file (and a place in it) as the
    /// page opens one, another file with its app. A place of the document
    /// is a place of its file: the page goes there, or opens it again.
    private func openLink(_ href: String, inNewTab: Bool, assetBase: URL?, document: URL?,
                          openMarkdownFile: ((URL, Bool) -> Bool)?) {
        // With the page of the table gone, the file opens as a document.
        func open(_ file: URL) {
            if openMarkdownFile?(file, inNewTab) != true {
                DocumentWindowController.openDocument(file) { error in
                    if let error { NSApp.presentError(error) }
                }
            }
        }
        switch MarkdownLinkTarget.resolve(href: href, assetBase: assetBase) {
        case .external(let address): ExternalLinkOpener.open(address, window: tableWindow)
        case .markdownFile(let file): open(file)
        case .file(let file): NSWorkspace.shared.open(file)
        case .fragment(let fragment):
            guard let document, var place = URLComponents(url: document, resolvingAgainstBaseURL: false) else { return }
            place.fragment = fragment
            if let file = place.url { open(file) }
        case nil: break
        }
    }

    // The window delegate is in the responder chain, so View > Zoom reaches
    // the table window here instead of being disabled.
    @IBAction func zoomInDocument(_ sender: Any?) { zoom(increasing: true) }
    @IBAction func zoomOutDocument(_ sender: Any?) { zoom(increasing: false) }
    @IBAction func resetDocumentZoom(_ sender: Any?) { renderer?.textZoom = openedZoom }

    private func zoom(increasing: Bool) {
        guard let renderer else { return }
        renderer.textZoom = MarkdownWebView.nextZoomStep(from: renderer.textZoom, increasing: increasing)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(resetDocumentZoom(_:)) {
            return abs((renderer?.textZoom ?? openedZoom) - openedZoom) > 0.001
        }
        return true
    }

    func windowDidEnterFullScreen(_ notification: Notification) { frameView?.isFullScreen = true }
    func windowDidExitFullScreen(_ notification: Notification) { frameView?.isFullScreen = false }

    func windowWillClose(_ notification: Notification) {
        escapeMonitor.stop()
        tableWindow = nil
        frameView = nil
    }
}

/// A window with no title bar that still takes the keys and closes with
/// File > Close, as the Quick Look panel does.
private final class TablePanelWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performClose(_ sender: Any?) {
        if delegate?.windowShouldClose?(self) ?? true { close() }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(performClose(_:)) { return true }
        return super.validateMenuItem(menuItem)
    }
}

/// The look of the system's Quick Look panel around the table, made of
/// the parts that the panel itself uses (read from its views on macOS 26):
/// a glass background with corners of 20 pt; a strip at the top with a
/// round Close and Full Screen button (12 pt, drawn "plus darker" on the
/// glass), the title in bold, and push buttons for Share and Copy; the
/// page in a card 5 pt in from the edges.
@MainActor
private final class TableWindowFrame: NSView {
    let renderer: NativeRendererView
    /// The Markdown of the table, for Share and Copy.
    var markdown = ""
    var title: String {
        get { titleField.stringValue }
        set { titleField.stringValue = newValue }
    }

    /// The Full Screen button says what a press on it does now.
    var isFullScreen = false {
        didSet { fullScreenButton?.setAccessibilityLabel(Self.fullScreenLabel(isFullScreen)) }
    }

    private let titleField = PassThroughLabel(labelWithString: "")
    private weak var fullScreenButton: NSButton?
    private var frameBeforeFill: NSRect?
    private let card = NSView()
    private var circleButtons: [NSButton] = []

    fileprivate enum Metrics {
        static let cornerRadius: CGFloat = 20
        static let stripHeight: CGFloat = 38
        static let cardInset: CGFloat = 5
        static let circleSize: CGFloat = 12
        /// The system symbol where the panel's image is missing, a little
        /// larger than the circle so that its disc fills it.
        static let fallbackSymbolSize: CGFloat = 15.6
        static let circleStrength: CGFloat = 0.52
        static let circlePressedStrength: CGFloat = 0.70
        static let closeCenterX: CGFloat = 18
        static let fullScreenCenterX: CGFloat = 38
        static let stripCenterY = stripHeight / 2
        static let titleLeading: CGFloat = 50
        static let controlHeight: CGFloat = 24
        static let shareWidth: CGFloat = 32
        static let controlGap: CGFloat = 8
        static let trailingInset: CGFloat = 8
    }

    init(renderer: NativeRendererView) {
        self.renderer = renderer
        super.init(frame: .zero)

        card.wantsLayer = true
        card.layer?.cornerRadius = Metrics.cornerRadius - Metrics.cardInset
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        renderer.frame = card.bounds
        renderer.autoresizingMask = [.width, .height]
        card.addSubview(renderer)

        let close = circleButton("close", symbol: "xmark.circle.fill", label: NSLocalizedString("Close", comment: "Expanded table window: Close button"),
                                 action: #selector(NSWindow.performClose(_:)))
        let fullScreen = circleButton("fullscreen", symbol: "arrow.up.left.and.arrow.down.right.circle.fill",
                                      label: Self.fullScreenLabel(false),
                                      action: #selector(NSWindow.toggleFullScreen(_:)))
        fullScreenButton = fullScreen
        titleField.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        titleField.textColor = .labelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let shareLabel = NSLocalizedString("Share", comment: "Expanded table window: Share button")
        let share = StripButton(image: NSImage(named: NSImage.shareTemplateName) ?? NSImage(), target: self, action: #selector(share(_:)))
        share.bezelStyle = .push
        share.showsBorderOnlyWhileMouseInside = true
        share.setAccessibilityLabel(shareLabel)
        share.toolTip = shareLabel

        let copy = StripButton(title: NSLocalizedString("Copy", comment: "Expanded table window: copies the table's Markdown"),
                            target: self, action: #selector(copyMarkdown(_:)))
        copy.bezelStyle = .push
        // The panel's push buttons are capsules on macOS 26.
        if #available(macOS 26.0, *) { copy.borderShape = .capsule; share.borderShape = .capsule }

        for view: NSView in [card, close, fullScreen, titleField, share, copy] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor, constant: Metrics.stripHeight),
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.cardInset),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.cardInset),
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Metrics.cardInset),
            close.centerXAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.closeCenterX),
            close.centerYAnchor.constraint(equalTo: topAnchor, constant: Metrics.stripCenterY),
            fullScreen.centerXAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.fullScreenCenterX),
            fullScreen.centerYAnchor.constraint(equalTo: topAnchor, constant: Metrics.stripCenterY),
            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.titleLeading),
            titleField.centerYAnchor.constraint(equalTo: topAnchor, constant: Metrics.stripCenterY),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: share.leadingAnchor, constant: -Metrics.controlGap),
            copy.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.trailingInset),
            copy.centerYAnchor.constraint(equalTo: topAnchor, constant: Metrics.stripCenterY),
            copy.heightAnchor.constraint(equalToConstant: Metrics.controlHeight),
            share.trailingAnchor.constraint(equalTo: copy.leadingAnchor, constant: -Metrics.controlGap),
            share.centerYAnchor.constraint(equalTo: topAnchor, constant: Metrics.stripCenterY),
            share.widthAnchor.constraint(equalToConstant: Metrics.shareWidth),
            share.heightAnchor.constraint(equalToConstant: Metrics.controlHeight),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The frame and the view to put in the window, as the views of the
    /// panel: a material view (which draws the images and the text of the
    /// strip in the vibrant style), with the glass in it, and the frame over
    /// the glass. Before macOS 26, the material view itself is the
    /// background, with the same corners.
    static func make(renderer: NativeRendererView) -> (content: NSView, frame: TableWindowFrame) {
        let frame = TableWindowFrame(renderer: renderer)
        let root = NSVisualEffectView()
        root.blendingMode = .behindWindow
        root.state = .followsWindowActiveState
        // The material view fills the window, which is square: the mask
        // gives it the corners of the glass, and the window's shadow
        // follows them.
        root.maskImage = roundedMask
        var views: [NSView] = [frame]
        if #available(macOS 26.0, *) {
            // The panel's material: 0 is the one that follows the
            // appearance (`appearanceBased`, deprecated by name only).
            root.material = NSVisualEffectView.Material(rawValue: 0) ?? .windowBackground
            let glass = NSGlassEffectView()
            glass.cornerRadius = Metrics.cornerRadius
            views.insert(glass, at: 0)
        } else {
            root.material = .hudWindow
        }
        for view in views {
            view.frame = root.bounds
            view.autoresizingMask = [.width, .height]
            root.addSubview(view)
        }
        return (root, frame)
    }

    /// The round buttons of the panel, with the panel's own images (private
    /// resources of the system's Quick Look framework, which an update can
    /// change); a system symbol where it has none.
    private func circleButton(_ imageName: String, symbol: String, label: String, action: Selector) -> NSButton {
        let image = Self.quickLookImages?.image(forResource: imageName)
            ?? NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(.init(pointSize: Metrics.fallbackSymbolSize, weight: .bold))
            ?? NSImage()
        let button = CircleButton(image: image, target: nil, action: action)
        button.isBordered = false
        button.imageScaling = .scaleProportionallyUpOrDown
        // The panel puts the image on the glass "plus darker" (light on a
        // dark appearance), at the strength measured on its screen.
        button.wantsLayer = true
        button.alphaValue = Metrics.circleStrength
        button.setAccessibilityLabel(label)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Metrics.circleSize),
            button.heightAnchor.constraint(equalToConstant: Metrics.circleSize),
        ])
        circleButtons.append(button)
        return button
    }

    private static func fullScreenLabel(_ isFullScreen: Bool) -> String {
        isFullScreen
            ? NSLocalizedString("Exit Full Screen", comment: "Expanded table window: Full Screen button in full screen")
            : NSLocalizedString("Enter Full Screen", comment: "Expanded table window: Full Screen button")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for button in circleButtons {
            button.layer?.compositingFilter = dark ? "plusL" : "plusD"
        }
    }

    /// A mask of any size with the panel's corners: the middle stretches.
    private static let roundedMask: NSImage = {
        let radius = Metrics.cornerRadius
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }()

    private static let quickLookImages = Bundle(path: "/System/Library/Frameworks/QuickLookUI.framework")

    /// The strip moves the window also with the first press in a window
    /// that is not the key window, as a title bar does.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let window { doubleClickTitleBar(window) }
    }

    /// What a double click on a title bar does, in System Settings
    /// (Desktop & Dock): fill the screen, minimize, nothing, or zoom.
    private func doubleClickTitleBar(_ window: NSWindow) {
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Fill":
            // The space between the menu bar and the Dock; a second double
            // click gives the window its size of before back, as the system does.
            guard let screen = window.screen else { return }
            if window.frame == screen.visibleFrame, let before = frameBeforeFill {
                window.setFrame(before, display: true, animate: true)
                frameBeforeFill = nil
            } else {
                frameBeforeFill = window.frame
                window.setFrame(screen.visibleFrame, display: true, animate: true)
            }
        case "Minimize": window.miniaturize(nil)
        case "None": break
        default: window.zoom(nil)
        }
    }

    @objc private func share(_ sender: NSButton) {
        NSSharingServicePicker(items: [markdown]).show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }

    @objc private func copyMarkdown(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
    }
}

/// A button of the strip: a press on it is for the button, not a start of
/// a move of the window (which the window takes on a push button).
private class StripButton: NSButton {
    override var mouseDownCanMoveWindow: Bool { false }
}

private final class CircleButton: StripButton {
    override class var cellClass: AnyClass? {
        get { CircleButtonCell.self }
        set {}
    }
}

/// A circle button gets darker while it is held down, as the panel's do;
/// the cell draws no highlight of its own.
private final class CircleButtonCell: NSButtonCell {
    override var highlightsBy: NSCell.StyleMask {
        get { [] }
        set {}
    }

    // Tracking calls this when the button is pressed, and when the pointer
    // leaves and comes back while the button is held.
    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        controlView.alphaValue = flag
            ? TableWindowFrame.Metrics.circlePressedStrength
            : TableWindowFrame.Metrics.circleStrength
    }
}

/// The title of the strip: a press on it moves the window, as on the
/// title of a title bar, so the label takes no presses itself.
private final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
