import AppKit

/// One table of a native page alone in a window, at all of the window's
/// width (Expand Table): the native renderer, in Read mode, with the
/// theme and the fonts of the document. The document and its edit state
/// stay as they are. The window has the look of the system's Quick Look
/// panel (`PreviewPanelWindow`): the reader makes it full screen, minimizes
/// it, or resizes it, and Escape closes it (in full screen, Escape leaves
/// full screen first). It grows from the table in the page when it opens
/// and goes back to it when it closes. It opens at the text size of the
/// view it came from; a zoom in it does not change the saved text size.
@MainActor
final class NativeTableWindow: NSObject, NSWindowDelegate, NSMenuItemValidation {
    static let shared = NativeTableWindow()
    private var tableWindow: PreviewPanelWindow?
    private var renderer: NativeRendererView?
    /// The text size that the window opened with: Actual Size goes back to it.
    private var openedZoom: CGFloat = 1

    /// `documentURL` and `openMarkdownFile` are of the page that the table
    /// came from: a link of the table goes where it goes there. `sourceFrame`
    /// gives where the table is on the screen (`PreviewPanelWindow.setSource`).
    func present(markdown: String, title: String?, assetBaseURL: URL?, textZoom: CGFloat,
                 documentURL: URL?, openMarkdownFile: ((URL, Bool) -> Bool)?, relativeTo parent: NSWindow?,
                 sourceFrame: (() -> NSRect?)? = nil) {
        guard !markdown.isEmpty else { return }
        let window: PreviewPanelWindow
        let renderer: NativeRendererView
        if let existing = tableWindow, let existingRenderer = self.renderer {
            (window, renderer) = (existing, existingRenderer)
        } else {
            let frame = (parent?.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1100, height: 800)
            renderer = NativeRendererView(frame: .zero)
            renderer.fillsWidth = true
            renderer.expandsTables = false
            // A pinch changes the text size of this window only, in the
            // limits of the zoom of a document.
            renderer.pinchZoomed = { [weak renderer] zoom, _ in renderer?.textZoom = MarkdownWebView.clampedZoom(zoom) }
            window = PreviewPanelWindow(contentRect: frame.insetBy(dx: 32, dy: 32), content: renderer)
            window.setFrameAutosaveName("NativeTableWindow")
            window.delegate = self
            self.renderer = renderer
            tableWindow = window
        }
        window.title = title.flatMap { $0.isEmpty ? nil : $0 }
            ?? NSLocalizedString("Table", comment: "Expanded table window title")
        window.text = markdown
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
        window.setSource(frame: sourceFrame, in: parent)
        window.present()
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
        case .file(let file): ExternalLinkOpener.openLocalFile(file, window: tableWindow)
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

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        tableWindow?.fullScreenFailed()
    }

    func windowWillClose(_ notification: Notification) {
        tableWindow = nil
        renderer = nil
    }
}
