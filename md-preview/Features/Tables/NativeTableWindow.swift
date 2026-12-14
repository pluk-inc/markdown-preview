import AppKit

/// One table of a native page alone in a window, at all of the window's
/// width (Expand Table): the native renderer, in Read mode, with the
/// theme and the fonts of the document. The document and its edit state
/// stay as they are. It opens as an ordinary window: the reader makes it
/// full screen, minimizes it, or resizes it, and Escape closes it. It
/// opens at the text size of the view it came from; a zoom in it does not
/// change the saved text size.
@MainActor
final class NativeTableWindow: NSObject, NSWindowDelegate, NSMenuItemValidation {
    static let shared = NativeTableWindow()
    private var tableWindow: NSWindow?
    private var renderer: NativeRendererView? { tableWindow?.contentView as? NativeRendererView }
    private let escapeMonitor = EscapeKeyMonitor()
    /// The text size that the window opened with: Actual Size goes back to it.
    private var openedZoom: CGFloat = 1

    /// `documentURL` and `openMarkdownFile` are of the page that the table
    /// came from: a link of the table goes where it goes there.
    func present(markdown: String, title: String?, assetBaseURL: URL?, textZoom: CGFloat,
                 documentURL: URL?, openMarkdownFile: ((URL, Bool) -> Bool)?, relativeTo parent: NSWindow?) {
        guard !markdown.isEmpty else { return }
        let window: NSWindow
        let renderer: NativeRendererView
        if let existing = tableWindow, let existingRenderer = self.renderer {
            (window, renderer) = (existing, existingRenderer)
        } else {
            let frame = (parent?.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1100, height: 800)
            window = NSWindow(contentRect: frame.insetBy(dx: 32, dy: 32),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.fullScreenPrimary]
            window.setFrameAutosaveName("NativeTableWindow")
            window.delegate = self
            renderer = NativeRendererView(frame: window.contentLayoutRect)
            renderer.fillsWidth = true
            renderer.expandsTables = false
            // A pinch changes the text size of this window only, in the
            // limits of the zoom of a document.
            renderer.pinchZoomed = { [weak renderer] zoom, _ in renderer?.textZoom = MarkdownWebView.clampedZoom(zoom) }
            window.contentView = renderer
            tableWindow = window
        }
        window.title = title.flatMap { $0.isEmpty ? nil : $0 }
            ?? NSLocalizedString("Table", comment: "Expanded table window title")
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
        guard let url = MarkdownLinkTarget.url(forHref: href, assetBase: assetBase) else { return }
        switch MarkdownLinkTarget.resolve(url, assetBase: assetBase) {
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

    func windowWillClose(_ notification: Notification) {
        escapeMonitor.stop()
        tableWindow = nil
    }
}
