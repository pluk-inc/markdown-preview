//
//  BlockGlassHUD.swift
//  md-preview
//
//  The controls of a diagram or a code block as native pills: a zoom pill
//  and an actions pill over the preview, on the block under the pointer.
//  The pill of a table of the native page is made here too (`tablePill`).
//  Liquid Glass on macOS 26; before it, a material of the system with a
//  hairline edge (the native page only: the web view makes no such view
//  there).
//  The page reports that block (`diagramHUD` messages from the Mermaid
//  wiring, `codeHUD` from the code block script) and runs each action as its
//  HTML buttons do (`mdpDiagramHUDAction`, `mdpCodeHUDAction`), so the
//  logic stays in the page. Quick Look, the web page on macOS 15 and the
//  share viewer keep the HTML pills.
//

import AppKit

final class BlockGlassHUD: NSView {

    enum Kind { case diagram, code }

    /// The block the page reported, in this view's superview coordinates.
    struct Block {
        var kind: Kind
        /// The page's number for the block, unique within its kind.
        var id: Int
        var frame: NSRect
        /// Diagrams: the zoom level shown, and whether Open in Window works.
        var level = "100%"
        var hasPopup = false
        /// Code blocks: whether the lines wrap.
        var wrapped = false
        /// Code blocks of the native page: the name of the language as
        /// the pill shows it, before its buttons; a press on it changes
        /// the language. nil: the pill has no name.
        var language: String?
    }

    /// Runs an action in the page on the block shown, named by its kind and
    /// id: for a diagram `out`, `reset`, `in`, `copy` or `popup`; for a code
    /// block `wrap`, `copy` or `language`.
    var perform: ((Block, String) -> Void)?
    /// A popover of the owner on the name of the language, while it
    /// shows: the pill stays on its block then, also with the pointer on
    /// the popover and not on the block.
    private weak var popover: NSPopover?
    var isPinned: Bool { popover?.isShown == true }

    /// Shows a popover of the owner below the name of the language.
    func present(_ popover: NSPopover) {
        self.popover = popover
        // The button is not flipped: its lower edge is `minY`.
        popover.show(relativeTo: languageButton.bounds, of: languageButton, preferredEdge: .minY)
    }
    /// The web view under the pill, which scrolls when the wheel turns over it.
    weak var scrollTarget: NSView?
    /// The view that a pinch over the pill goes to; nil: the next
    /// responder.
    weak var magnifyTarget: NSView?
    /// The page scrolled under the pill: report this block's place again.
    var didScroll: ((Block) -> Void)?
    private var settleReport: DispatchWorkItem?

    /// The gap from the block's top and right edges to the pill, in CSS
    /// pixels: the same on both sides, and where the page's own pills sit
    /// (`MarkdownHTML.controlPillCSS`).
    private static let inset: CGFloat = 6.5

    private let zoomOut = HUDButton(act: "out", style: .fixed(24))
    private let levelButton = HUDButton(act: "reset", style: .fixed(44))
    private let zoomIn = HUDButton(act: "in", style: .fixed(24))
    private let wrapButton = HUDButton(act: "wrap", style: .fixed(24))
    private let copyButton = HUDButton(act: "copy", style: .fixed(24))
    private let popupButton = HUDButton(act: "popup", style: .fixed(24))
    private let languageButton = HUDButton(act: "language", style: .menu)
    /// Zoom and the other actions are two pills side by side; a code
    /// block shows only the second, with the name of its language first
    /// in it when it has one.
    private let zoomPill: NSView
    private let actionsPill: NSView
    private var current: Block?
    private var laidOut: (Kind, String, Bool, Bool, String?)?
    private var pillSize: NSSize = .zero

    override init(frame frameRect: NSRect) {
        zoomPill = Self.pill(of: [zoomOut, levelButton, zoomIn])
        actionsPill = Self.pill(of: [languageButton, wrapButton, copyButton, popupButton])
        super.init(frame: frameRect)
        isHidden = true

        zoomOut.setSymbol("minus", label: NSLocalizedString("Zoom Out", comment: "Mermaid diagram control"))
        zoomIn.setSymbol("plus", label: NSLocalizedString("Zoom In", comment: "Mermaid diagram control"))
        copyButton.showCopy(Self.codeIcons)
        popupButton.setSymbol("arrow.down.left.and.arrow.up.right",
                              label: NSLocalizedString("Open in Window", comment: "Mermaid diagram control"))
        for button in [zoomOut, levelButton, zoomIn, wrapButton, copyButton, popupButton, languageButton] {
            button.onPress = { [weak self] act in
                guard let self, let block = self.current else { return }
                self.perform?(block, act)
                if act == "copy" { self.copyButton.showCopy(Self.codeIcons, copied: true) }
            }
        }

        let pills = NSStackView(views: [zoomPill, actionsPill])
        pills.orientation = .horizontal
        pills.alignment = .centerY
        pills.spacing = 6
        pills.translatesAutoresizingMaskIntoConstraints = false

        var container: NSView = pills
        if #available(macOS 26.0, *), Self.usesGlass {
            // The container renders the two glass views together, so they
            // read as one surface without merging at this gap.
            let glass = NSGlassEffectContainerView()
            glass.spacing = 0
            glass.contentView = pills
            glass.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                pills.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
                pills.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
                pills.topAnchor.constraint(equalTo: glass.topAnchor),
                pills.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
            ])
            container = glass
        }
        addSubview(container)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: leadingAnchor),
            container.trailingAnchor.constraint(equalTo: trailingAnchor),
            container.topAnchor.constraint(equalTo: topAnchor),
            container.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // .inVisibleRect follows the pill's size, so the area is added once.
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .cursorUpdate,
                                                 .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows the pill on `block`. `visibleTop` is the superview's y below
    /// which the page is not under the window's toolbar; the pill hides
    /// rather than draw over it.
    func show(_ block: Block, scale: CGFloat, visibleTop: CGFloat) {
        guard let superview else { return }
        // A check mark belongs to the block it copied.
        if current?.kind != block.kind || current?.id != block.id { copyButton.showCopy(Self.codeIcons) }
        current = block
        // While the page scrolls only the frame changes: lay out again only
        // for new contents.
        let content = (block.kind, block.level, block.hasPopup, block.wrapped, block.language)
        if laidOut.map({ $0 != content }) ?? true {
            let isDiagram = block.kind == .diagram
            zoomPill.isHidden = !isDiagram
            languageButton.isHidden = isDiagram || block.language == nil
            if let language = block.language, !isDiagram {
                languageButton.setText(language, label: NSLocalizedString("Code block language",
                                                                          comment: "Accessibility label of the control that shows and changes the language of a code block"))
            }
            wrapButton.isHidden = isDiagram
            popupButton.isHidden = !(isDiagram && block.hasPopup)
            if isDiagram {
                levelButton.setText(block.level, label: NSLocalizedString("Reset zoom", comment: "Mermaid diagram control"))
            } else {
                wrapButton.setImage(Self.codeIcons[block.wrapped ? "unwrap" : "wrap"],
                                    label: block.wrapped
                                        ? NSLocalizedString("Unwrap code", comment: "Code block wrap button")
                                        : NSLocalizedString("Wrap code", comment: "Code block wrap button"))
            }
            layoutSubtreeIfNeeded()
            pillSize = fittingSize
            laidOut = content
        }
        let size = pillSize
        let inset = Self.inset * scale
        // Measured down from the superview's top. A block whose top went
        // under the toolbar keeps its pill just below it, while it fits.
        let height = superview.bounds.height
        let blockTop = superview.isFlipped ? block.frame.minY : height - block.frame.maxY
        let blockBottom = superview.isFlipped ? block.frame.maxY : height - block.frame.minY
        let top = max(blockTop, visibleTop) + inset
        let x = block.frame.maxX - inset - size.width
        let y = superview.isFlipped ? top : height - top - size.height
        frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        // A block too small for the pill still gets it, over its edges,
        // while its top shows; one scrolled under the toolbar keeps it only
        // while the pill fits above its bottom.
        let fits = blockTop >= visibleTop || top + size.height + inset <= blockBottom
        // The block moves under a still pointer while the page scrolls.
        let pointer = window.map { superview.convert($0.mouseLocationOutsideOfEventStream, from: nil) }
        let pointerOn = pointer.map { block.frame.contains($0) || frame.contains($0) } ?? true
        isHidden = !(fits && (pointerOn || isPinned))
        if isHidden, !isPinned { current = nil }
    }

    /// The block whose pill shows, if one does.
    var shownBlock: Block? { isHidden ? nil : current }

    /// The page left a block of `kind`. It reports that too when the pointer
    /// moves onto this view, so the pill stays while the pointer is on it;
    /// a report for the other kind leaves the pill alone.
    func leave(_ kind: Kind) {
        guard current?.kind == kind, !isPinned else { return }
        guard let window else { return hide() }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if isHidden || !bounds.contains(point) { hide() }
    }

    func hide() {
        // A popover on a pill that is not there points at nothing.
        popover?.close()
        isHidden = true
        current = nil
    }

    override func magnify(with event: NSEvent) {
        if let magnifyTarget { magnifyTarget.magnify(with: event) } else { super.magnify(with: event) }
    }

    /// The page goes on scrolling under the pill, which follows its block.
    override func scrollWheel(with event: NSEvent) {
        if let scrollTarget { scrollTarget.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
        // The page reports the block under the pointer, and the pointer is
        // on the glass: ask for the glass's block now and once the scroll,
        // applied off the main thread, has settled.
        guard let current else { return }
        didScroll?(current)
        settleReport?.cancel()
        let settle = DispatchWorkItem { [weak self] in
            guard let self, let current = self.current else { return }
            self.didScroll?(current)
        }
        settleReport = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: settle)
    }

    /// The pill of a table of the native page (`TableHandles`): Copy and
    /// Expand Table, on the surface and with the buttons of the pills of a
    /// block, a little smaller than those: it is above its table, in the
    /// room between two blocks. `copy` says if the table is on the
    /// pasteboard now: only then the check mark shows. `resetCopy` takes
    /// the check mark away, for a pill that goes to another table.
    static func tablePill(copy: @escaping () -> Bool,
                          expand: @escaping () -> Void) -> (view: NSView, resetCopy: () -> Void) {
        let side: CGFloat = 22
        let copyButton = HUDButton(act: "copy", style: .fixed(side), height: side)
        let expandButton = HUDButton(act: "expand", style: .fixed(side), height: side)
        let icons = ["copy", "check"].reduce(into: [String: NSImage]()) { icons, name in
            guard let icon = codeIcons[name]?.copy() as? NSImage else { return }
            icon.size = NSSize(width: 14.5, height: 14.5)
            icons[name] = icon
        }
        copyButton.showCopy(icons)
        expandButton.setSymbol("arrow.down.left.and.arrow.up.right", pointSize: 11,
                               label: NSLocalizedString("Expand Table", comment: "Open a table in full screen"))
        copyButton.onPress = { [weak copyButton] _ in
            if copy() { copyButton?.showCopy(icons, copied: true) }
        }
        expandButton.onPress = { _ in expand() }
        return (pill(of: [copyButton, expandButton], side: side, inset: 3),
                { [weak copyButton] in copyButton?.showCopy(icons) })
    }

    /// One pill with its buttons: glass on macOS 26, and before it a
    /// material of the system with the edge of the page's own pills.
    /// `side` is the height of its buttons, and `inset` the room around
    /// them.
    private static func pill(of buttons: [NSView], side: CGFloat = 24, inset: CGFloat = 4) -> NSView {
        let height = side + 2 * inset
        let stack = NSStackView(views: buttons)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 2
        // The surface sizes its content to fill it, so the margin that
        // keeps the hover fill clear of the rounded ends lives here.
        stack.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let surface = Self.surface(cornerRadius: height / 2)
        if #available(macOS 26.0, *), let glass = surface as? NSGlassEffectView {
            glass.contentView = stack
        } else {
            surface.addSubview(stack)
        }
        surface.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            stack.topAnchor.constraint(equalTo: surface.topAnchor),
            stack.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
            surface.heightAnchor.constraint(equalToConstant: height),
        ])
        return surface
    }

    /// The surface of a control that floats over the page: glass on
    /// macOS 26, and before it a material of the system with the edge of
    /// the page's own pills. Also for the controls on the edges of a
    /// table (`TableHandles`).
    static func surface(cornerRadius: CGFloat) -> NSView {
        if #available(macOS 26.0, *), usesGlass {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            return glass
        }
        return PillMaterialView(cornerRadius: cornerRadius)
    }

    #if DEBUG
    /// Debug builds launched with `-MarkdownPreview.htmlBlockControls YES`
    /// show the pills macOS 15 gets, to check them on a newer system.
    private static let usesGlass = !UserDefaults.standard.bool(forKey: "MarkdownPreview.htmlBlockControls")
    #else
    private static let usesGlass = true
    #endif

    /// The page's own line icons (`MarkdownHTML.codeIconShapes`) as
    /// template images, tinted like the symbols beside them.
    private static let codeIcons: [String: NSImage] = MarkdownHTML.codeIconShapes.compactMapValues { shapes in
        let image = NSImage(data: Data((MarkdownHTML.lineIconSVGOpen(stroke: "black") + shapes + "</svg>").utf8))
        image?.isTemplate = true
        return image
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard let superview, let current, !isPinned else { return }
        let point = superview.convert(event.locationInWindow, from: nil)
        if !current.frame.contains(point) { hide() }
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    /// The gap between the pills shows the diagram, so a click or drag
    /// there goes to the page.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit.isDescendant(of: zoomPill) || hit.isDescendant(of: actionsPill) ? hit : nil
    }
}

/// The surface of a pill before macOS 26: a material of the system
/// that blurs the page under it, a light tint over it that makes the
/// capsule brighter than a white page and than the gray of a code card,
/// and a hairline edge. The material is a view below the buttons, not
/// their parent: in a material the system draws text and icons blended
/// with it, gray where the glass pill has them in the color of text.
private final class PillMaterialView: NSView {
    private let tint = NSView()

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .withinWindow
        // The pills show on hover in a window that can be inactive.
        material.state = .active
        tint.wantsLayer = true
        for view in [material, tint] {
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        // A raised surface is lighter than what it is on, in both
        // appearances: near white on a light page, a step up from the
        // page on a dark one.
        tint.layer?.backgroundColor = NSColor.white.withAlphaComponent(isDark ? 0.1 : 0.7).cgColor
        layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.2)
                                     : NSColor.black.withAlphaComponent(0.18)).cgColor
    }
}

/// One HUD button: an icon or a short label over a fill that is a circle
/// (a capsule when wider) under the pointer and darker while pressed, as
/// the page's own HUD and code block buttons do. A plain view, not an
/// NSButton: on macOS 27 a borderless NSButton on glass gets a system hover
/// shaped by its content, so the buttons' fills would all differ.
private final class HUDButton: NSView {
    let act: String
    var onPress: ((String) -> Void)?

    private let imageView = NSImageView()
    private let textField = NSTextField(labelWithString: "")
    /// Of a `menu` button: the mark after the text that a press opens a
    /// list.
    private let chevron = NSImageView()
    private var isHovered = false { didSet { updateFill() } }
    private var isPressed = false { didSet { updateFill() } }

    /// A button of a width with its icon or text in the middle, or one
    /// as wide as its text with the mark of a list after it.
    enum Style {
        case fixed(CGFloat)
        case menu
    }

    init(act: String, style: Style, height: CGFloat = 24) {
        self.act = act
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        textField.alignment = .center
        addSubview(imageView)
        addSubview(textField)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        switch style {
        case .fixed(let width):
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: width),
                textField.centerXAnchor.constraint(equalTo: centerXAnchor),
                textField.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        case .menu:
            textField.font = .systemFont(ofSize: 12)
            textField.lineBreakMode = .byTruncatingTail
            chevron.translatesAutoresizingMaskIntoConstraints = false
            chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
            chevron.contentTintColor = .secondaryLabelColor
            addSubview(chevron)
            NSLayoutConstraint.activate([
                // A name is letters with a capital and few descenders: the
                // middle of its line is a point below what the eye takes
                // as its middle, and the frame of the mark after it has
                // more room at its right than at its left.
                textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
                textField.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -1),
                textField.widthAnchor.constraint(lessThanOrEqualToConstant: 160),
                chevron.leadingAnchor.constraint(equalTo: textField.trailingAnchor, constant: 4),
                chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
                chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            ])
        }
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
        setAccessibilityElement(true)
        if case .menu = style { setAccessibilityRole(.popUpButton) } else { setAccessibilityRole(.button) }
        imageView.contentTintColor = .labelColor
        textField.textColor = .labelColor
        updateFill()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSymbol(_ name: String, pointSize: CGFloat = 12, label: String) {
        setImage(NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)), label: label)
    }

    func setImage(_ image: NSImage?, label: String) {
        imageView.image = image
        textField.isHidden = true
        setLabel(label)
    }

    private var copiedReset: DispatchWorkItem?

    /// For a Copy button: its icon from `icons` (`copy` and `check`), or
    /// after a Copy the check mark for a moment, as the page's copy
    /// button shows.
    func showCopy(_ icons: [String: NSImage], copied: Bool = false) {
        copiedReset?.cancel()
        guard copied else {
            return setImage(icons["copy"], label: NSLocalizedString("Copy", comment: "Mermaid diagram copy button"))
        }
        setImage(icons["check"], label: NSLocalizedString("Copied", comment: "Mermaid diagram copy confirmation"))
        let reset = DispatchWorkItem { [weak self] in self?.showCopy(icons) }
        copiedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: reset)
    }

    func setText(_ text: String, label: String) {
        textField.stringValue = text
        imageView.image = nil
        textField.isHidden = false
        setLabel(label)
        // What a button of numbers or of a name shows, for VoiceOver.
        setAccessibilityValue(text)
    }

    private func setLabel(_ label: String) {
        toolTip = label
        setAccessibilityLabel(label)
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?(act)
        return true
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) { isPressed = true }

    override func mouseDragged(with event: NSEvent) {
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        if inside { onPress?(act) }
    }

    override func viewDidHide() {
        super.viewDidHide()
        isHovered = false
        isPressed = false
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateFill()
    }

    private func updateFill() {
        let alpha: CGFloat = isPressed ? 0.16 : isHovered ? 0.1 : 0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(alpha).cgColor
        }
    }
}
