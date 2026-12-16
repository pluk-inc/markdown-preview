//
//  NativePaperPrint.swift
//  md-preview
//
//  Print… for a document that the native renderer shows: the pages of a
//  `NativePaperSession` in the print panel of the web path.
//

import AppKit

/// The view that a print operation reads: one page of paper's printable
/// area for each page of the session, down the view. AppKit puts each
/// page between the margins of the paper (`NativePaperPrint.printInfo`).
final class NativePaperView: NSView {
    private let session: NativePaperSession

    init(session: NativePaperSession) {
        self.session = session
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// The size of a page, as the session last laid it out.
    private var pageSize: NSSize { session.laidOut?.printable ?? .zero }
    /// A print has a page at least.
    private var pageCount: Int { max(session.pageCount, 1) }

    /// Takes the size of the session's last layout.
    func update() {
        setFrameSize(NSSize(width: pageSize.width, height: pageSize.height * CGFloat(pageCount)))
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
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
    /// it. True when it printed.
    static func run(for renderer: NativeRendererView, from window: NSWindow) async -> Bool {
        let source = renderer.paperSource()
        guard let session = NativePaperSession(markdown: source.markdown, images: source.images) else { return false }
        defer { session.close() }
        do {
            let info = printInfo()
            try await session.prepare(printInfo: info, pointSize: PrintSizeOptions.pointSize)
            // The window showed another document while the pages got
            // ready: the store of the pictures closed, and the pages lack
            // them. That print is no longer what the reader asked for.
            if await source.images.isClosed { return false }
            let view = NativePaperView(session: session)
            view.update()
            let operation = NSPrintOperation(view: view, printInfo: info)
            // The save panel appends the file extension to this title.
            operation.jobTitle = (window.title as NSString).deletingPathExtension
            operation.showsProgressPanel = true
            PaperPrintSetup.attachPanel(to: operation, from: window) { [weak view] info, size in
                try await session.prepare(printInfo: info, pointSize: size)
                view?.update()
            }
            return await ExportPrintCompletion().run(operation, from: window)
        } catch is CancellationError {
            return false
        } catch {
            window.presentError(error)
            return false
        }
    }

    /// The print settings of the app, with the margins of the paper
    /// (the web path's) and no scale of AppKit: the Scale of the pane
    /// lays the text out again (`NativePaperSession.Paper.scale`).
    private static func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.scalingFactor = 1
        info.topMargin = NativePaperSession.Paper.top
        info.bottomMargin = NativePaperSession.Paper.bottom
        info.leftMargin = NativePaperSession.Paper.side
        info.rightMargin = NativePaperSession.Paper.side
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        return info
    }
}
