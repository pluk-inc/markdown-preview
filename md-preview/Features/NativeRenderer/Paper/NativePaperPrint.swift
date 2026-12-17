//
//  NativePaperPrint.swift
//  md-preview
//
//  Print… for a document that the native renderer shows: the pages of a
//  `NativePaperSession` in the print panel of the web path.
//

import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The view that a print operation reads: one page of the operation for
/// each page of the session, down the view (`NativePaperSession.Paper.page`).
/// AppKit puts each page between the margins of the print
/// (`NativePaperPrint.setUp`).
final class NativePaperView: NSView {
    private let session: NativePaperSession
    /// Runs before AppKit asks for the pages: a print whose panel has no
    /// pane lays the pages out again for the panel's paper here.
    var beforePagination: (() -> Void)?

    init(session: NativePaperSession) {
        self.session = session
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// The size of a page, as the session last laid it out.
    private var pageSize: NSSize { session.laidOut?.page ?? .zero }
    /// A print has a page at least.
    private var pageCount: Int { max(session.pageCount, 1) }

    /// Takes the size of the session's last layout.
    func update() {
        setFrameSize(NSSize(width: pageSize.width, height: pageSize.height * CGFloat(pageCount)))
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        if let beforePagination {
            beforePagination()
            update()
        }
        range.pointee = NSRange(location: 1, length: pageCount)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(page - 1) * pageSize.height, width: pageSize.width, height: pageSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext, pageSize.height > 0 else { return }
        let page = NSPrintOperation.current?.currentPage ?? Int(dirtyRect.midY / pageSize.height) + 1
        session.draw(page: page - 1, in: cg, at: rectForPage(page).origin)
    }
}

@MainActor
enum NativePaperPrint {
    /// Shows the print panel for the text of a native page, and prints
    /// it: the page as the window shows it, scaled to the paper (the
    /// "PDF Document" of Export): the page of the web path's width, so
    /// its lines break where those of a window with room for that page
    /// do, at any zoom. Not the width of a narrower window, or of the
    /// Wide content width: on paper that text would be very large or
    /// very small (the maintainer's choice). The panel has no Font Size
    /// and Scale for it. Always in the
    /// light appearance: a dark page costs a printer much ink (Export
    /// keeps the window's). True when it printed.
    static func run(for renderer: NativeRendererView, assetBase: URL?, from window: NSWindow) async -> Bool {
        let look = NativeRendererStyle.PaperLook.window(dark: false)
        return await present(renderer.paperSource(), assetBase: assetBase, look: look, from: window) { operation, session, view in
            // The preview asks for the pages when the paper changes, and
            // cannot wait for a layout.
            view.beforePagination = { [weak operation] in
                guard let info = operation?.printInfo else { return }
                session.layOutNow(printInfo: info, look: look)
            }
            PaperPrintSetup.attachPanel(to: operation) { [weak view] info in
                setUp(info, for: look)
                try await session.prepare(printInfo: info, look: look)
                view?.update()
            }
        }
    }


    /// Shows the panel of Export… with the formats of a native page, and
    /// saves the file that the reader picks: a PDF, a PNG of the page as
    /// the window shows it, or HTML. `opensOnPDF`: Export as PDF…, which
    /// opens on "PDF Document" whatever was exported last.
    static func export(_ renderer: NativeRendererView, sourceURL: URL?, assetBase: URL?, opensOnPDF: Bool,
                       from window: NSWindow) async {
        let source = renderer.paperSource()
        let dark = renderer.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let image = NativePaperSession.Paper(imageWidth: renderer.pageWidth, dark: dark, zoom: renderer.textZoom)
        // The save of a PNG ends with the panel: a reader who cancels it
        // while the pictures load gets no file.
        var savesPNG: Task<Void, Never>?
        var savesBook: Task<Void, Never>?
        defer {
            savesPNG?.cancel()
            savesBook?.cancel()
        }
        let files = FileExportSource(
            markdown: source.markdown, sourceURL: sourceURL, assetBaseURL: assetBase,
            writePNG: { url, completion in
                savesPNG = Task { @MainActor in
                    do {
                        try await writePNG(of: source, on: image, to: url)
                        completion(nil)
                    } catch {
                        completion(error)
                    }
                }
            },
            writeEPUB: { url, completion in
                // Only a file name has an extension to drop.
                let name = sourceURL?.deletingPathExtension().lastPathComponent ?? window.title
                let title = name.isEmpty ? NSLocalizedString("Untitled", comment: "Window title when no document is open") : name
                savesBook = Task { @MainActor in
                    do {
                        try await NativePaperEPUB.write(source, assetBase: assetBase, fallbackTitle: title, to: url)
                        completion(nil)
                    } catch {
                        completion(error)
                    }
                }
            })
        let panel = ExportPrintPanel(fileExportSource: files, initialFormat: opensOnPDF ? .pdf : nil,
                                     formats: ExportPanelSetup.nativeFormats)
        func look(_ style: DocumentExportSession.PDFStyle) -> NativeRendererStyle.PaperLook {
            style == .a4Serif ? .serif : .window(dark: dark)
        }
        let style = panel.selectedFormat.pdfStyle
        _ = await present(source, assetBase: assetBase, look: look(style), from: window) { operation, session, view in
            ExportPanelSetup.attach(panel, to: operation, from: window, style: style) { [weak view] style, info in
                let look = look(style)
                setUp(info, for: look)
                try await session.prepare(printInfo: info, look: look)
                view?.update()
            }
        }
    }

    /// Lays the text out as one long page of the window's width, and
    /// saves it as a PNG of 144 pixels an inch (two a point), as the web
    /// path's PNG: it opens at the size of the window's page. The file is
    /// encoded and written off the main thread.
    private static func writePNG(of source: NativeRendererView.PaperSource, on paper: NativePaperSession.Paper,
                                 to url: URL) async throws {
        guard let session = NativePaperSession(markdown: source.markdown, images: source.images, frontClosed: source.frontClosed) else {
            throw NativePaperSession.imageError
        }
        defer { session.close() }
        try await session.prepare(paper)
        // The window showed another document while the page got ready:
        // its pictures are gone, as in `present`.
        if await source.images.isClosed { throw CancellationError() }
        // Each step that takes time looks for a cancel first, and the file
        // is written only at the end: a cancelled save leaves the file
        // that was there.
        try Task.checkCancellation()
        let image = try session.image()
        let dpi = 72 * NativePaperSession.Paper.imageScale
        guard let png = await Task.detached(operation: { NativePaperSession.encode(image, as: .png, dpi: dpi) }).value else {
            throw NativePaperSession.imageError
        }
        try Task.checkCancellation()
        try await Task.detached { try png.write(to: url, options: .atomic) }.value
    }

    /// Lays the text of the page out for paper with a look, and runs a
    /// print operation of its pages with the panel that `attach` gives
    /// it. A PDF that the panel saved gets links, an outline, and its
    /// details. True when it printed or saved.
    private static func present(
        _ source: NativeRendererView.PaperSource, assetBase: URL?, look: NativeRendererStyle.PaperLook,
        from window: NSWindow, attach: (NSPrintOperation, NativePaperSession, NativePaperView) -> Void
    ) async -> Bool {
        guard let session = NativePaperSession(markdown: source.markdown, images: source.images, frontClosed: source.frontClosed) else { return false }
        defer { session.close() }
        do {
            let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
            info.scalingFactor = 1
            info.isHorizontallyCentered = false
            info.isVerticallyCentered = false
            setUp(info, for: look)
            try await session.prepare(printInfo: info, look: look)
            // The window showed another document while the pages got
            // ready: the store of the pictures closed, and the pages lack
            // them. That print is no longer what the reader asked for.
            if await source.images.isClosed { return false }
            let view = NativePaperView(session: session)
            view.update()
            let operation = NSPrintOperation(view: view, printInfo: info)
            // The save panel appends the file extension to this title.
            let name = (window.title as NSString).deletingPathExtension
            operation.jobTitle = name
            operation.showsProgressPanel = true
            attach(operation, session, view)
            guard await ExportPrintCompletion().run(operation, from: window) else { return false }
            let done = operation.printInfo
            if done.jobDisposition == .save,
               let url = done.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] as? URL {
                await NativePaperPDF.finish(url, session: session, info: done,
                                      details: .init(markdown: source.markdown, name: name), assetBase: assetBase)
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            window.presentError(error)
            return false
        }
    }

    /// The print settings for a look: the margins of its paper (the
    /// web path's, or none for a page that draws its own), no scale of
    /// AppKit (the Scale of the pane lays the text out again:
    /// `NativePaperSession.Paper.scale`), and the A4 paper of the serif
    /// PDF.
    private static func setUp(_ info: NSPrintInfo, for look: NativeRendererStyle.PaperLook) {
        if look == .serif { DocumentExportSession.useA4Serif(info) }
        // A preset of the panel can bring back a scale of AppKit.
        info.scalingFactor = 1
        let margins = NativePaperSession.Paper.printMargins(for: look)
        info.topMargin = margins.top
        info.bottomMargin = margins.bottom
        info.leftMargin = margins.side
        info.rightMargin = margins.side
    }
}
