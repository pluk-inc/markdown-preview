//
//  NativePaperSession.swift
//  md-preview
//
//  A document laid out for paper by the native core, with no window: the
//  pages of a print, drawn as real text and vector shapes.
//

import AppKit
import MDCore
import UniformTypeIdentifiers

/// One document laid out for paper by a core context with no surface
/// (`mdcore_create(NULL)`). It lays out all of the document at the width
/// and height of the printable area of a paper, cuts it into pages
/// (`mdcore_paper_pages`), and draws a page into a context of
/// CoreGraphics: the core draws the text and the shapes, the session the
/// paper, the pictures of images, and the system's check boxes of tasks,
/// which the core does not draw.
///
/// Calls are serialized and the last settings win, as for
/// `DocumentExportSession.preparePaper`; a closed session throws
/// `CancellationError`.
@MainActor
final class NativePaperSession {
    /// A paper, and what its pages look like.
    struct Paper: Equatable {
        /// The size of the paper, in points.
        var size: NSSize
        var look: NativeRendererStyle.PaperLook
        /// The scale of the pages: the layout is at the printable width
        /// divided by it, and drawn that much larger.
        var scale: CGFloat
        /// The margins of the text, in points of the paper.
        var top, side, bottom: CGFloat
        /// The edges of the paper that the printer (or the PDF of the
        /// panel) leaves out, at the top left: AppKit keeps them also for
        /// a print with no margins.
        var edge: CGPoint

        init(info: NSPrintInfo, look: NativeRendererStyle.PaperLook) {
            size = info.paperSize
            self.look = look
            let area = info.imageablePageBounds
            let edges = (left: max(0, area.minX), top: max(0, size.height - area.maxY),
                         right: max(0, size.width - area.maxX), bottom: max(0, area.minY))
            edge = CGPoint(x: edges.left, y: edges.top)
            switch look {
            case .serif:
                scale = 1
                (top, side, bottom) = Self.paperMargins
                page = NSSize(width: size.width - 2 * side, height: size.height - top - bottom)
            // An image has its own paper (`init(imageWidth:dark:zoom:)`).
            case .window, .image:
                // The page of the window, with its padding, as wide as the
                // paper (the web path fits the page to the paper), and its
                // padding, or the edge where it is wider.
                scale = size.width / MarkdownHTML.preferredPageWidth
                // The room above the first block of the native page (the
                // core's `TOP_PAD` of its padding).
                top = max(MarkdownHTML.pagePaddingHorizontal * Self.topRoom * scale, edges.top)
                side = max(MarkdownHTML.pagePaddingHorizontal * scale, edges.left, edges.right)
                bottom = max(MarkdownHTML.pagePaddingBottom * scale, edges.bottom)
                page = NSSize(width: size.width - edges.left - edges.right, height: size.height - edges.top - edges.bottom)
            }
        }

        /// The window's page at its width `width`, on one long page of an
        /// image: the margins are the window's padding (the core leaves
        /// it out on paper), and the text is laid out in slices of
        /// `sliceHeight` that the image puts one below the other.
        init(imageWidth width: CGFloat, dark: Bool, zoom: CGFloat) {
            look = .image(dark: dark, zoom: zoom)
            scale = 1
            edge = .zero
            pixelsPerPoint = Self.imageScale
            let pad = NativeRendererStyle.readerPadding * zoom
            // As the core's view has them: `page_top`, `page_end`.
            (top, side, bottom) = (pad * Self.topRoom, pad, pad)
            size = NSSize(width: width, height: Self.sliceHeight + top + bottom)
            page = size
        }

        /// The height of a slice of the layout of an image.
        static let sliceHeight: CGFloat = 100_000
        /// The pixels of an image for each point.
        static let imageScale: CGFloat = 2
        /// The room above the first block, in paddings of the page: the
        /// core's `TOP_PAD`.
        static let topRoom: CGFloat = 0.6

        /// How many pixels a picture has for each point of its place:
        /// enough for a printer (288 an inch), or for the image.
        var pixelsPerPoint: CGFloat = 4

        /// The margins of white paper, as the web path's paper has them.
        static let paperMargins = (top: MarkdownHTML.printPageMarginTopPoints,
                                   side: MarkdownHTML.printPageMarginSidePoints,
                                   bottom: MarkdownHTML.printPageMarginBottomPoints)

        /// The margins of the print operation for a look: the margins of
        /// white paper, or none for a page that draws its own
        /// (`PaperLook.fillsPaper`).
        static func printMargins(for look: NativeRendererStyle.PaperLook) -> (top: CGFloat, side: CGFloat, bottom: CGFloat) {
            look.fillsPaper ? (0, 0, 0) : paperMargins
        }

        /// The part of a page that has the text, in points of the paper.
        var printable: NSSize {
            NSSize(width: size.width - 2 * side, height: size.height - top - bottom)
        }

        /// A page as the print operation has it: the paper but its edges,
        /// or the part between the print's margins.
        var page: NSSize

        /// The top left of the text in a page of the operation.
        var textOrigin: CGPoint { look.fillsPaper ? CGPoint(x: side - edge.x, y: top - edge.y) : .zero }
    }

    /// What the session draws on a page over the core's drawing, in
    /// points of the layout from the top left of the page.
    nonisolated private struct Page: Sendable {
        /// Where the page starts and how high it is, in the layout.
        var top = 0.0, height = 0.0
        var images: [(address: String, rect: CGRect, radius: CGFloat)] = []
        var tasks: [(rect: CGRect, checked: Bool)] = []
    }

    /// A link of a page: its target as the document has it, and its
    /// rectangle in points of the layout from the top left of the page.
    typealias Link = (target: String, rect: CGRect)

    /// A heading, for the outline of a PDF: its level, its text, its
    /// page (from 0), and its top in the layout from the top of the page.
    struct Heading {
        var level: Int
        var title: String
        var page: Int
        var y: CGFloat
    }

    /// How long a print waits for the sizes of pictures of the web. Then
    /// it lays out with no picture for the ones that did not come.
    private static let webPictureWait: Duration = .seconds(5)

    nonisolated(unsafe) private let ctx: UnsafeMutableRawPointer
    private let images: NativeImageStore
    /// The text, until the first layout gives it to the core.
    private var markdown: String?
    private var showsReleaseNotes = false
    /// The settings of the last call, and its work.
    private var preparation: (paper: Paper, work: Task<Void, Error>)?
    /// The pages of the last layout.
    private var pages: [Page] = []
    /// The pixels of each picture, and their width: a later layout that
    /// wants no more pixels reads none.
    /// They stay while the panel is open: it draws a page again for each
    /// look at it, and `NSView.draw` cannot wait for a decode.
    private var pictures: [String: (image: CGImage, width: Int, height: Int)] = [:]
    /// The size of the file of each picture, as the store gave it.
    private var natural: [String: NativeImageStore.Size] = [:]
    /// How many pictures decode at one time.
    private static let decodesAtOnce = 4
    /// The system's check box, drawn on paper as on screen.
    private lazy var checkBox: (button: NSButton, box: NSRect) = {
        let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        button.sizeToFit()
        return (button, button.cell?.imageRect(forBounds: button.bounds) ?? button.bounds)
    }()
    private(set) var isClosed = false

    /// The paper of the last layout.
    private(set) var laidOut: Paper?
    /// How many pages the last layout has.
    var pageCount: Int { pages.count }

    /// - Parameters:
    ///   - markdown: the text of the document, as the reader has it now.
    ///   - images: the store of the pictures of the document's page.
    ///   - frontClosed: the page shows its front matter closed.
    init?(markdown: String, images: NativeImageStore, frontClosed: Bool) {
        guard let ctx = mdcore_create(nil) else { return nil }
        self.ctx = ctx
        self.images = images
        self.markdown = markdown
        NativeRendererView.giveFigureMessages(to: ctx)
        NativeRendererView.giveAlertTitles(to: ctx)
        // Front matter as the window shows it (the plan's D2).
        mdcore_set_front_closed(ctx, frontClosed)
    }

    /// Lays out the document for a paper and a look, and cuts it into
    /// pages. A later call while one runs waits for it, then lays out with
    /// its own settings; a call that a later one replaced before its turn
    /// lays out nothing.
    func prepare(printInfo: NSPrintInfo, look: NativeRendererStyle.PaperLook) async throws {
        try await prepare(Paper(info: printInfo, look: look))
    }

    /// Lays the document out for a paper, as `prepare(printInfo:look:)`.
    func prepare(_ paper: Paper) async throws {
        guard !isClosed else { throw CancellationError() }
        let printable = paper.printable
        guard printable.width.isFinite, printable.height.isFinite, printable.width > 0, printable.height > 0 else {
            throw DocumentExportSession.exportError("The selected paper has no printable area.")
        }
        if let preparation, preparation.paper == paper {
            return try await preparation.work.value
        }
        let previous = preparation?.work
        let work = Task {
            // Finish an in-flight layout before applying the next settings.
            _ = try? await previous?.value
            try Task.checkCancellation()
            guard self.preparation?.paper == paper else { return }
            try await self.layOut(paper)
        }
        preparation = (paper, work)
        do {
            try await work.value
        } catch {
            if preparation?.paper == paper { preparation = nil }
            throw error
        }
    }

    private func layOut(_ paper: Paper) async throws {
        laysOut = true
        defer { laysOut = false }
        let core = Core(ctx: ctx)
        if let text = markdown {
            let isReleaseNotes = MarkdownHTML.isReleaseNotes(text)
            showsReleaseNotes = isReleaseNotes
            // A parse of all of the document: off the main thread.
            markdown = nil
            await Self.offMain {
                var text = text
                mdcore_set_release_notes(core.ctx, isReleaseNotes)
                NativeRendererView.give(&text, to: core.ctx)
            }
        }
        let style = resize(for: paper)
        try await settleImages()
        let laid = await Self.offMain { (0..<mdcore_paper_pages(core.ctx)).map { Self.page($0, of: core.ctx) } }
        try await loadPictures(of: laid, scale: paper.scale * paper.pixelsPerPoint)
        guard !isClosed else { throw CancellationError() }
        take(laid, of: paper, style: style)
    }

    /// Lays the document out again for another paper, on the main thread
    /// and with the pictures that it has: the preview of a print panel
    /// asks for the pages when its paper changes, and cannot wait. Only
    /// after a layout of `prepare`, which gave the core the text and the
    /// sizes of the pictures, and while none runs. A print gets its
    /// pictures at their size from the `prepare` before it.
    func layOutNow(printInfo: NSPrintInfo, look: NativeRendererStyle.PaperLook) {
        let paper = Paper(info: printInfo, look: look)
        guard !isClosed, !laysOut, laidOut != nil, paper != laidOut,
              paper.printable.width > 0, paper.printable.height > 0 else { return }
        // The next `prepare` lays out again: the core no longer has the
        // paper of the last one.
        preparation = nil
        let style = resize(for: paper)
        guard mdcore_paper_lay_out(ctx) else { return }
        take((0..<mdcore_paper_pages(ctx)).map { Self.page($0, of: ctx) }, of: paper, style: style)
    }

    /// Gives the core the style and the size of the text of a paper.
    private func resize(for paper: Paper) -> NativeRendererStyle {
        let height = paper.printable.height / paper.scale
        let style = NativeRendererStyle.paper(height: height, look: paper.look, releaseNotes: showsReleaseNotes)
        style.apply(to: ctx)
        // Lines and shapes on quarters of a point: a print has more
        // pixels than a screen.
        mdcore_resize(ctx, paper.printable.width / paper.scale, height, 4)
        return style
    }

    /// Keeps the pages of a layout for a paper.
    private func take(_ laid: [Page], of paper: Paper, style: NativeRendererStyle) {
        pages = laid
        laidOut = paper
        pageColor = paper.look.fillsPaper ? style.pageColor : .white
    }

    /// True while `layOut` runs: the core is in use off the main thread.
    private var laysOut = false

    /// The color of the paper of the last layout.
    private var pageColor: CGColor = .white

    /// The headings of the last layout, with their pages, for the outline
    /// of a PDF.
    func headings() -> [Heading] {
        guard !isClosed, !pages.isEmpty else { return [] }
        let outline = NativeRendererView.outlineHeadings(of: ctx)
        var tops = [Double](repeating: 0, count: outline.count)
        let count = tops.withUnsafeMutableBufferPointer { mdcore_heading_tops(ctx, $0.baseAddress, $0.count) }
        guard count == outline.count else { return [] }
        // The page where each starts, from the last one's: the headings
        // are in order. The space at a cut is of no page, and a heading
        // there starts the next page.
        var page = 0
        return zip(outline, tops).map { heading, y in
            while page < pages.count - 1, pages[page].top + pages[page].height <= y { page += 1 }
            return Heading(level: heading.level, title: heading.title, page: page, y: max(0, y - pages[page].top))
        }
    }

    /// Lays out all of the document, and answers the core's asks for the
    /// sizes of pictures until it has all of them. A picture of the web
    /// that does not come in time gets no picture.
    private func settleImages() async throws {
        let core = Core(ctx: ctx)
        var asked: Set<String> = []
        var answers: [(address: String, size: NativeImageStore.Size?)] = []
        while true {
            try Task.checkCancellation()
            let given = answers
            if await Self.offMain({
                if !given.isEmpty { NativeRendererView.give(given, to: core.ctx) }
                return mdcore_paper_lay_out(core.ctx)
            }) { return }
            var addresses: [String] = []
            var length = 0, pixelWidth = 0, pixelHeight = 0
            while let bytes = mdcore_image_wanted(ctx, &length, &pixelWidth, &pixelHeight) {
                // Paper draws no frame, so the core asks for no pixels; the
                // session reads them itself.
                guard pixelWidth == 0 || pixelHeight == 0 else { continue }
                addresses.append(String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self))
            }
            guard !addresses.isEmpty else { return }
            // The core asks for the size of an address once: an answer,
            // also "no picture", ends its wait.
            guard asked.isDisjoint(with: addresses) else {
                assertionFailure("The core asked again for the size of a picture that it has")
                return
            }
            asked.formUnion(addresses)
            answers = await Self.sizes(of: addresses, in: images)
            for answer in answers { natural[answer.address] = answer.size }
        }
    }

    /// The sizes of the pictures of addresses, as the store gives them
    /// within the wait for the web. An address with no answer by then has
    /// no picture.
    private static func sizes(of addresses: [String], in store: NativeImageStore)
        async -> [(address: String, size: NativeImageStore.Size?)] {
        let answers = SizeAnswers()
        await withCheckedContinuation { finished in
            answers.finished = finished
            let load = Task {
                await store.sizes(of: addresses) { answers.add($0) }
                answers.finish()
            }
            Task {
                try? await Task.sleep(for: webPictureWait)
                load.cancel()
                answers.finish()
            }
        }
        return addresses.map { ($0, answers.sizes[$0] ?? nil) }
    }

    /// Reads the pixels of the pictures of the pages, each at the largest
    /// size that a page has it, all at once. Before the panel shows:
    /// `NSView.draw` cannot wait.
    private func loadPictures(of pages: [Page], scale: CGFloat) async throws {
        // The largest width and the largest height that a page has each
        // picture at: a tag of HTML can give it another shape.
        var wanted: [String: (width: Int, height: Int)] = [:]
        for image in pages.flatMap(\.images) {
            let known = wanted[image.address] ?? (0, 0)
            wanted[image.address] = (max(known.width, Int((image.rect.width * scale).rounded(.up))),
                                     max(known.height, Int((image.rect.height * scale).rounded(.up))))
        }
        var missing: [(address: String, width: Int, height: Int)] = []
        for (address, size) in wanted {
            // No more pixels than its file has: a drawing (no pixels of
            // its own) has as many as are asked for.
            // The decoder limits the longest edge: compare those.
            var cap = 1.0
            if let file = natural[address], file.pixelsWide > 0, file.width > 0 {
                let fileLongest = Double(file.pixelsWide) * max(1, file.height / file.width)
                cap = min(1, fileLongest / Double(max(size.width, size.height, 1)))
            }
            let width = Int((Double(size.width) * cap).rounded(.up)), height = Int((Double(size.height) * cap).rounded(.up))
            guard width > 0, height > 0 else { continue }
            if let have = pictures[address], have.width >= width, have.height >= height { continue }
            missing.append((address, width, height))
        }
        try Task.checkCancellation()
        let store = images
        await withTaskGroup(of: (String, Int, Int, NativeImageStore.Pixels?).self) { group in
            var next = missing.makeIterator()
            func start() {
                guard let item = next.next() else { return }
                group.addTask { (item.address, item.width, item.height, await store.pixels(of: item.address, width: item.width, height: item.height)) }
            }
            for _ in 0..<Self.decodesAtOnce { start() }
            for await (address, width, height, pixels) in group {
                if let image = pixels?.cgImage { pictures[address] = (image, width, height) }
                start()
            }
        }
    }

    /// Draws a page (from 0) into a context whose y goes down, with the
    /// top left of the operation's page (`Paper.page`) at `origin`: the
    /// paper, the core's drawing, then the pictures and the check boxes.
    func draw(page: Int, in cg: CGContext, at origin: CGPoint) {
        guard !isClosed, let paper = laidOut, pages.indices.contains(page) else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: origin.x, y: origin.y)
        // White paper whatever the theme of the window, or the window's
        // page on all of the paper.
        cg.setFillColor(pageColor)
        cg.fill(CGRect(origin: .zero, size: paper.page))
        cg.translateBy(x: paper.textOrigin.x, y: paper.textOrigin.y)
        cg.scaleBy(x: paper.scale, y: paper.scale)
        drawContent(page: page, in: cg, appearance: paper.look.appearance)
    }

    /// The core's drawing of a page, then its pictures and check boxes, in
    /// points of the layout from the top left of the page.
    private func drawContent(page: Int, in cg: CGContext, appearance: NSAppearance) {
        mdcore_paper_draw(ctx, page, Unmanaged.passUnretained(cg).toOpaque())
        for item in pages[page].images {
            guard let image = pictures[item.address]?.image else { continue }
            cg.saveGState()
            cg.addPath(CGPath(roundedRect: item.rect, cornerWidth: item.radius, cornerHeight: item.radius, transform: nil))
            cg.clip()
            // An image stands up in a context whose y goes down.
            cg.translateBy(x: item.rect.minX, y: item.rect.maxY)
            cg.scaleBy(x: 1, y: -1)
            cg.interpolationQuality = .high
            cg.draw(image, in: CGRect(origin: .zero, size: item.rect.size))
            cg.restoreGState()
        }
        drawCheckBoxes(pages[page].tasks, in: cg, appearance: appearance)
    }

    /// The picture of the last layout of an image
    /// (`Paper(imageWidth:dark:zoom:)`): the page color, and all of its
    /// slices one below the other, each at its place in the layout, at
    /// `Paper.imageScale` pixels a point.
    func image() throws -> CGImage {
        guard !isClosed, let paper = laidOut, let last = pages.last else { throw CancellationError() }
        let scale = Paper.imageScale
        let size = CGSize(width: paper.size.width, height: paper.top + last.top + last.height + paper.bottom)
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Self.imageError }
        // The y of the layout goes down.
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: scale, y: -scale)
        cg.setFillColor(pageColor)
        cg.fill(CGRect(origin: .zero, size: size))
        for (index, slice) in pages.enumerated() {
            cg.saveGState()
            cg.translateBy(x: paper.side, y: paper.top + slice.top)
            drawContent(page: index, in: cg, appearance: paper.look.appearance)
            cg.restoreGState()
        }
        guard let image = cg.makeImage() else { throw Self.imageError }
        return image
    }

    static var imageError: NSError {
        DocumentExportSession.exportError("The document could not be rendered as an image.")
    }

    /// The system's check box on each task, scaled so its box has the
    /// place that the core gives, as on screen.
    private func drawCheckBoxes(_ tasks: [(rect: CGRect, checked: Bool)], in cg: CGContext, appearance: NSAppearance) {
        guard !tasks.isEmpty else { return }
        let (button, box) = checkBox
        button.appearance = appearance
        let saved = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        defer { NSGraphicsContext.current = saved }
        appearance.performAsCurrentDrawingAppearance {
            for task in tasks where box.width > 0 {
                let zoom = task.rect.width / box.width
                cg.saveGState()
                cg.translateBy(x: task.rect.minX - box.minX * zoom, y: task.rect.minY - box.minY * zoom)
                cg.scaleBy(x: zoom, y: zoom)
                button.state = task.checked ? .on : .off
                button.cell?.draw(withFrame: button.bounds, in: button)
                cg.restoreGState()
            }
        }
    }

    // MARK: - A book

    /// Runs `body` with the core context of the last layout, for a book
    /// that reads the blocks of the document (`NativePaperEPUB`).
    func withCore<T>(_ body: (UnsafeMutableRawPointer) throws -> T) throws -> T {
        guard !isClosed, laidOut != nil, !laysOut else { throw CancellationError() }
        return try body(ctx)
    }

    /// The figure (diagram) of a block as a picture for a book, at twice
    /// its size on the page, on white; and that size in points. Nil for a
    /// block with no figure that the core drew.
    func figurePicture(of block: Int) -> (image: CGImage, width: CGFloat)? {
        var width = 0.0, height = 0.0
        guard !isClosed, mdcore_figure_picture(ctx, block, nil, &width, &height), width > 0, height > 0 else { return nil }
        let scale = Self.bookPixels
        let pixelsWide = Int((width * scale).rounded(.up)), pixelsHigh = Int((height * scale).rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        cg.setFillColor(.white)
        cg.fill(CGRect(x: 0, y: 0, width: pixelsWide, height: pixelsHigh))
        // The core draws with y going down.
        cg.translateBy(x: 0, y: CGFloat(pixelsHigh))
        cg.scaleBy(x: scale, y: -scale)
        guard mdcore_figure_picture(ctx, block, Unmanaged.passUnretained(cg).toOpaque(), &width, &height),
              let image = cg.makeImage() else { return nil }
        return (image, width)
    }

    /// The picture of an address for a book: as many pixels as its file
    /// has (twice its size for a drawing), but no more than a book needs;
    /// JPEG for a photograph, PNG for each other one. Its width is its
    /// width on the page, in points. Nil for a picture that the layout did
    /// not get.
    func bookPicture(of address: String) async -> (image: CGImage, type: UTType, width: CGFloat)? {
        guard !isClosed, let size = natural[address], size.width > 0, size.height > 0 else { return nil }
        let wide = size.pixelsWide > 0 ? Double(size.pixelsWide) : size.width * Self.bookPixels
        let high = wide * size.height / size.width
        let fit = min(1, Self.bookLongestPixels / max(wide, high))
        let width = max(1, Int((wide * fit).rounded())), height = max(1, Int((high * fit).rounded()))
        guard let image = await images.pixels(of: address, width: width, height: height)?.cgImage else { return nil }
        // As the web path decides (EPUBExport): by the name of the file.
        let isPhoto = address.range(of: #"\.jpe?g($|[?#])"#, options: [.regularExpression, .caseInsensitive]) != nil
        return (image, isPhoto ? .jpeg : .png, size.width)
    }

    /// Pixels of a picture of a book for each point.
    private static let bookPixels: CGFloat = 2
    /// The longest edge of a picture of a book, in pixels.
    private static let bookLongestPixels = 4096.0

    /// An image as the bytes of a file of a type, with the DPI of its
    /// pixels when it has one. Takes time: not on the main thread.
    nonisolated static func encode(_ image: CGImage, as type: UTType, dpi: CGFloat? = nil) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        var options: [CFString: Any] = [:]
        if let dpi { options[kCGImagePropertyDPIWidth] = dpi; options[kCGImagePropertyDPIHeight] = dpi }
        if type == .jpeg { options[kCGImageDestinationLossyCompressionQuality] = 0.85 }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Ends the session: its work stops and its core context goes.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        let core = Core(ctx: ctx)
        let work = preparation?.work
        work?.cancel()
        preparation = nil
        pages = []
        pictures = [:]
        natural = [:]
        // After the work that uses the context has ended.
        Task.detached {
            _ = try? await work?.value
            mdcore_destroy(core.ctx)
        }
    }

    // MARK: - Helpers

    /// The core context, for work off the main thread: the core
    /// serializes the calls of one context (`hold`).
    nonisolated private struct Core: @unchecked Sendable {
        let ctx: UnsafeMutableRawPointer
    }

    /// The answers of the store, as they come, and the end of the wait.
    private final class SizeAnswers {
        var sizes: [String: NativeImageStore.Size?] = [:]
        var finished: CheckedContinuation<Void, Never>?
        func add(_ batch: [(address: String, size: NativeImageStore.Size?)]) {
            for entry in batch { sizes[entry.address] = entry.size }
        }
        func finish() {
            finished?.resume()
            finished = nil
        }
    }

    /// Runs work of the core off the main thread: a layout of all of a
    /// large document takes seconds.
    nonisolated private static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated) { work() }.value
    }

    /// The links of a page of the last layout, for a PDF that is saved:
    /// read when it is, not at each layout.
    func links(ofPage page: Int) -> [Link] {
        guard !isClosed, pages.indices.contains(page) else { return [] }
        return Self.readAll(mdcore_paper_link(), { mdcore_paper_links(ctx, page, $0, $1) }).map { link in
            (String(decoding: UnsafeRawBufferPointer(start: link.target, count: link.length), as: UTF8.self),
             CGRect(x: link.x, y: link.y, width: link.w, height: link.h))
        }
    }

    /// The place, the pictures, and the tasks of a page of the last
    /// layout.
    nonisolated private static func page(_ page: Int, of ctx: UnsafeMutableRawPointer) -> Page {
        var top = 0.0, height = 0.0
        mdcore_paper_page(ctx, page, &top, &height)
        var out = Page(top: top, height: height)
        for image in readAll(mdcore_paper_image(), { mdcore_paper_images(ctx, page, $0, $1) }) {
            let address = String(decoding: UnsafeRawBufferPointer(start: image.address, count: image.length), as: UTF8.self)
            out.images.append((address, CGRect(x: image.x, y: image.y, width: image.w, height: image.h), image.radius))
        }
        for task in readAll(mdcore_task(), { mdcore_tasks(ctx, top, top + height, $0, $1) }) {
            out.tasks.append((CGRect(x: task.x, y: task.y - top, width: task.size, height: task.size), task.checked))
        }
        return out
    }

    /// A list of the core, read into a buffer that grows once when the
    /// core has more items than it holds.
    nonisolated private static func readAll<T>(_ empty: T, _ read: (UnsafeMutablePointer<T>, Int) -> Int) -> [T] {
        var out = [T](repeating: empty, count: 64)
        var count = out.withUnsafeMutableBufferPointer { read($0.baseAddress!, $0.count) }
        if count > out.count {
            out = [T](repeating: empty, count: count)
            count = out.withUnsafeMutableBufferPointer { read($0.baseAddress!, $0.count) }
        }
        return Array(out.prefix(min(count, out.count)))
    }
}
