import AppKit

/// A window with the look of the system's Quick Look panel, for one block
/// of a document alone (a table, a diagram). It has no title bar of the
/// system: the frame (`PreviewPanelFrame`) is all of its look. It still
/// takes the keys and closes with File > Close, as the panel does, and
/// Escape closes it (in full screen, Escape leaves full screen first).
final class PreviewPanelWindow: NSWindow {
    private var panelFrame: PreviewPanelFrame?
    private let escapeMonitor = EscapeKeyMonitor()

    /// The text of what the window shows, for its Share and Copy.
    var text: String {
        get { panelFrame?.text ?? "" }
        set { panelFrame?.text = newValue }
    }

    override var title: String {
        didSet { panelFrame?.title = title }
    }

    /// Where the item that the window shows is on the screen now, or `nil`
    /// when none of it shows, and the window of its page. The window grows
    /// from there when it opens and goes back to it when it closes, as the
    /// system's panel does (`WindowZoomTransition`), and a picture of the
    /// item in its page turns into the content on the way. With no place,
    /// it opens as a new window of the system does, and closes with no move.
    func setSource(frame: (() -> NSRect?)?, in page: NSWindow?) {
        sourceFrame = frame
        sourceWindow = page
    }

    private var sourceFrame: (() -> NSRect?)?
    private weak var sourceWindow: NSWindow?

    private lazy var zoom = WindowZoomTransition(
        window: self,
        contentFrame: { [weak self] in self?.panelFrame?.contentFrameInWindow },
        picture: { [weak self] frame in
            guard let page = self?.sourceWindow, page.isVisible else { return nil }
            return page.serverPicture(of: frame)
        })
    /// The window is on the screen and not seen: it grows from its item
    /// at `reveal`.
    private var isWaiting = false
    private var isClosing = false
    /// How many waits for content started: the end of an old one does nothing.
    private var waits = 0
    /// A window that waits for its content shows after this time at the
    /// latest, with what it has.
    private static let longestWait: TimeInterval = 0.5

    /// The size of the window whose card has `size`.
    static func size(forCard size: NSSize) -> NSSize {
        PreviewPanelFrame.windowSize(forCard: size)
    }

    /// `content` fills the card of the frame. A drag in it must be its
    /// own (`mouseDownCanMoveWindow` is `false`): the window moves by a
    /// drag on its background.
    convenience init(contentRect: NSRect, content: NSView) {
        self.init(contentRect: contentRect,
                  styleMask: [.borderless, .closable, .resizable, .miniaturizable],
                  backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // A window that is not opaque gets a press only where its own
        // pixels show, and the glass is drawn by the system: with no
        // explicit `false`, a press on the strip goes to the window
        // behind it.
        ignoresMouseEvents = false
        // The strip and the edges move the window, as a title bar
        // does; the content takes its own drags.
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenPrimary]
        let (root, frame) = PreviewPanelFrame.make(content: content)
        contentView = root
        panelFrame = frame
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                     NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(fullScreenChanged(_:)), name: name, object: self)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // The content takes the keys, so Escape is caught before it, while
    // this window is the key window.
    override func becomeKey() {
        super.becomeKey()
        escapeMonitor.start { [weak self] in
            // Caps Lock is a lock state, not a modifier the reader holds.
            let modifiers = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
            // The key window, and not the window of the event: a key that
            // comes to the process with no window goes to the key window too.
            guard let self, self.isKeyWindow, modifiers.isEmpty else { return false }
            // In full screen Escape leaves it, as in the panel of the
            // system: the window stays, and the next Escape closes it.
            if self.styleMask.contains(.fullScreen) { self.toggleFullScreen(nil) } else { self.close() }
            return true
        }
    }

    override func resignKey() {
        super.resignKey()
        escapeMonitor.stop()
    }

    // The frame changes at the start of the move to full screen, so that
    // its background does not change with a jump at the end of it.
    @objc private func fullScreenChanged(_ notification: Notification) {
        panelFrame?.isFullScreen = notification.name == NSWindow.willEnterFullScreenNotification
            || styleMask.contains(.fullScreen)
    }

    override func performClose(_ sender: Any?) {
        if delegate?.windowShouldClose?(self) ?? true { close() }
    }

    /// Shows the window and gives it the keys. A window that was not on
    /// the screen grows from its item (`setSource`): at once, or with
    /// `waitsForContent` at `reveal`, so that it grows with its content
    /// in it.
    func present(waitsForContent: Bool = false) {
        // A window that was on its way out stays.
        if isClosing {
            isClosing = false
            zoom.cancel()
        }
        let source = WindowZoomTransition.isAvailable ? sourceFrame?() : nil
        guard !isVisible, !isMiniaturized, let source else {
            if !isVisible { animationBehavior = .default }
            // A window that still waits for its content has another item
            // now: it grows from that one, or shows with no move when
            // that one has no place.
            if isWaiting {
                isWaiting = source != nil
                if let source {
                    zoom.prepareToOpen(from: source)
                    startWait()
                } else {
                    zoom.cancel()
                }
            }
            makeKeyAndOrderFront(nil)
            return
        }
        // Not the system's own move of a new window together with this one.
        animationBehavior = .none
        zoom.prepareToOpen(from: source)
        makeKeyAndOrderFront(nil)
        guard waitsForContent else { return zoom.open() }
        isWaiting = true
        startWait()
    }

    /// The window shows `longestWait` from now when its content is not
    /// ready by then. The wait of an item before this one ends nothing.
    private func startWait() {
        waits += 1
        let wait = waits
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestWait) { [weak self] in
            guard let self, self.waits == wait else { return }
            self.reveal()
        }
    }

    /// The content of a window that waited for it is ready.
    func reveal() {
        guard isWaiting else { return }
        isWaiting = false
        zoom.open()
    }

    override func close() {
        guard !isClosing else { return }
        let waited = isWaiting
        isWaiting = false
        guard !waited, isVisible, !styleMask.contains(.fullScreen), WindowZoomTransition.isAvailable,
              let source = sourceFrame?() else {
            // The window goes first: it never shows at its full size here.
            let moved = waited || zoom.isActive
            closeAndReleaseFrameName()
            if moved { zoom.cancel() }
            return
        }
        isClosing = true
        zoom.close(to: source) { [weak self] in self?.finishClose() }
    }

    private func finishClose() {
        isClosing = false
        closeAndReleaseFrameName()
    }

    private func closeAndReleaseFrameName() {
        super.close()
        setFrameAutosaveName("")
    }

    // The system moves the window itself to full screen and to the Dock:
    // not together with a move of this window, and not for one that is on
    // its way out.
    override func toggleFullScreen(_ sender: Any?) {
        if endMoveForSystem() { super.toggleFullScreen(sender) }
    }

    override func miniaturize(_ sender: Any?) {
        if endMoveForSystem() { super.miniaturize(sender) }
    }

    /// False for a window that closes. A window that waits or grows is at
    /// its frame after this.
    private func endMoveForSystem() -> Bool {
        guard !isClosing else { return false }
        if isWaiting || zoom.isActive {
            isWaiting = false
            zoom.cancel()
        }
        return true
    }

    /// The system did not move the window to full screen (the delegate's
    /// `windowDidFailToEnterFullScreen`): the frame has its look of before.
    func fullScreenFailed() {
        panelFrame?.isFullScreen = styleMask.contains(.fullScreen)
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(performClose(_:)) { return true }
        return super.validateMenuItem(menuItem)
    }
}

/// The look of the system's Quick Look panel around a view, made of
/// the parts that the panel itself uses (read from its views on macOS 26):
/// a glass background with corners of 20 pt and no material behind it, so
/// that what is behind the window shows through; a strip at the top with a
/// round Close and Full Screen button (12 pt, drawn "plus darker" on the
/// glass), the title in bold, and push buttons for Share and Copy; the
/// view in a card 5 pt in from the edges.
@MainActor
private final class PreviewPanelFrame: NSView {
    /// The text of what the card shows, for Share and Copy.
    var text = ""
    var title: String {
        get { titleField.stringValue }
        set { titleField.stringValue = newValue }
    }

    /// The Full Screen button says what a press on it does now. In full
    /// screen there is only black behind the window, which makes the glass
    /// dark under the dark text of the strip: a material is behind it there.
    var isFullScreen = false {
        didSet {
            fullScreenButton?.setAccessibilityLabel(Self.fullScreenLabel(isFullScreen))
            fullScreenMaterial?.isHidden = !isFullScreen
        }
    }

    private let titleField = PassThroughLabel(labelWithString: "")
    private weak var fullScreenButton: NSButton?
    private weak var fullScreenMaterial: NSView?
    private var frameBeforeFill: NSRect?
    private let card = NSView()
    var contentFrameInWindow: NSRect? {
        guard window != nil else { return nil }
        layoutSubtreeIfNeeded()
        return card.convert(card.bounds, to: nil)
    }
    private var circleButtons: [(button: NSButton, image: NSImage)] = []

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

    /// The size of the window whose card has `size`.
    static func windowSize(forCard size: NSSize) -> NSSize {
        NSSize(width: size.width + 2 * Metrics.cardInset,
               height: size.height + Metrics.stripHeight + Metrics.cardInset)
    }

    init(content: NSView) {
        super.init(frame: .zero)

        card.wantsLayer = true
        card.layer?.cornerRadius = Metrics.cornerRadius - Metrics.cardInset
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        content.frame = card.bounds
        content.autoresizingMask = [.width, .height]
        card.addSubview(content)

        let close = circleButton("close", symbol: "xmark.circle.fill", label: NSLocalizedString("Close", comment: "Window of one table or diagram: Close button"),
                                 action: #selector(closeWindow(_:)))
        let fullScreen = circleButton("fullscreen", symbol: "arrow.up.left.and.arrow.down.right.circle.fill",
                                      label: Self.fullScreenLabel(false),
                                      action: #selector(toggleFullScreenOfWindow(_:)))
        fullScreenButton = fullScreen
        titleField.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        titleField.textColor = .labelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let shareLabel = NSLocalizedString("Share", comment: "Window of one table or diagram: Share button")
        let share = StripButton(image: NSImage(named: NSImage.shareTemplateName) ?? NSImage(), target: self, action: #selector(share(_:)))
        share.bezelStyle = .push
        share.showsBorderOnlyWhileMouseInside = true
        share.setAccessibilityLabel(shareLabel)
        share.toolTip = shareLabel

        let copy = StripButton(title: NSLocalizedString("Copy", comment: "Window of one table or diagram: copies its Markdown or its diagram text"),
                            target: self, action: #selector(copyText(_:)))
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
    /// the glass. The material view of the panel draws no material (its
    /// `QLPreviewBackgroundView` has no layers of one), and so does this
    /// one: the glass alone is the background. Before macOS 26, the
    /// material view itself is the background, with the same corners.
    static func make(content: NSView) -> (root: NSView, frame: PreviewPanelFrame) {
        let frame = PreviewPanelFrame(content: content)
        let root: NSVisualEffectView
        var views: [NSView] = [frame]
        if #available(macOS 26.0, *) {
            root = ClearEffectView()
            // The panel's material: 0 is the one that follows the
            // appearance (`appearanceBased`, deprecated by name only).
            let material = NSVisualEffectView.Material(rawValue: 0) ?? .windowBackground
            root.material = material
            let fullScreenMaterial = NSVisualEffectView()
            fullScreenMaterial.material = material
            fullScreenMaterial.blendingMode = .behindWindow
            fullScreenMaterial.isHidden = true
            frame.fullScreenMaterial = fullScreenMaterial
            let glass = NSGlassEffectView()
            glass.cornerRadius = Metrics.cornerRadius
            views.insert(contentsOf: [fullScreenMaterial, glass], at: 0)
        } else {
            root = NSVisualEffectView()
            root.material = .hudWindow
        }
        root.blendingMode = .behindWindow
        root.state = .followsWindowActiveState
        // The material view fills the window, which is square: the mask
        // gives it the corners of the glass, and the window's shadow
        // follows them.
        root.maskImage = roundedMask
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
        let button = CircleButton(image: image, target: self, action: action)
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
        circleButtons.append((button, image))
        return button
    }

    private static func fullScreenLabel(_ isFullScreen: Bool) -> String {
        isFullScreen
            ? NSLocalizedString("Exit Full Screen", comment: "Window of one table or diagram: Full Screen button in full screen")
            : NSLocalizedString("Enter Full Screen", comment: "Window of one table or diagram: Full Screen button")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for (button, image) in circleButtons {
            button.layer?.compositingFilter = dark ? "plusL" : "plusD"
            // The image is black, and "plus lighter" adds nothing with black.
            button.image = dark ? Self.white(image) : image
        }
    }

    private static func white(_ image: NSImage) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            NSColor.white.set()
            rect.fill(using: .sourceIn)
            return true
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

    // The round buttons are for the window that they are in. An action
    // with no target goes to the key window, and a press with no click
    // (an accessibility client) does not make this window the key window.
    @objc private func closeWindow(_ sender: Any?) { window?.performClose(sender) }
    @objc private func toggleFullScreenOfWindow(_ sender: Any?) { window?.toggleFullScreen(sender) }

    @objc private func share(_ sender: NSButton) {
        guard !text.isEmpty else { return }
        NSSharingServicePicker(items: [text]).show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }

    @objc private func copyText(_ sender: Any?) {
        guard !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// A material view that draws no material: it gives the window its
/// corners (`maskImage`) and its views the vibrant style, and no more.
private final class ClearEffectView: NSVisualEffectView {
    // The material view makes the layers of its material here.
    override func updateLayer() {}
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
            ? PreviewPanelFrame.Metrics.circlePressedStrength
            : PreviewPanelFrame.Metrics.circleStrength
    }
}

/// The title of the strip: a press on it moves the window, as on the
/// title of a title bar, so the label takes no presses itself.
private final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
