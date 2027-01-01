//
//  NativePaperEPUB.swift
//  md-preview
//
//  A book (EPUB) of a native page, written from the blocks of the core:
//  no web page. Formulas are SVG pictures of their outlines, diagrams
//  PNG pictures, as the core draws them (markdown-core/AGENTS.md,
//  Decisions, "A book (EPUB) of a native page").
//

import AppKit
import MDCore
import Synchronization
import UniformTypeIdentifiers

@MainActor
enum NativePaperEPUB {
    /// Writes a book of the document of `source` to `url`. `fallbackTitle`
    /// names the book when its front matter and its headings do not.
    static func write(_ source: NativeRendererView.PaperSource, assetBase: URL?, fallbackTitle: String,
                      to url: URL) async throws {
        // The front matter names the book (`EPUBExport.metadata`); its
        // panel is no part of the text.
        guard let session = NativePaperSession(markdown: source.markdown, images: source.images, frontClosed: true) else {
            throw failure
        }
        defer { session.close() }
        // A light look: books have their own page, and the diagrams take
        // the colors of the look.
        try await session.prepare(printInfo: NSPrintInfo(), look: .serif)
        let writer = try session.withCore { ctx in
            var writer = BookWriter(ctx: ctx, assetBase: assetBase, figure: session.figurePicture(of:))
            writer.write()
            return writer
        }
        // The pictures load and become files a few at a time: web pictures
        // take long, and a decoded photograph is large.
        var files: [String: BookWriter.File] = [:]
        var loads: [(address: String, load: Task<BookWriter.File?, Never>)] = []
        for address in writer.imageAddresses {
            if loads.count == simultaneous {
                let done = loads.removeFirst()
                files[done.address] = await valueUnlessCancelled(done.load)
                try Task.checkCancellation()
            }
            loads.append((address, Task {
                guard let picture = await session.bookPicture(of: address),
                      let data = await encoded(picture.image, as: picture.type) else { return nil }
                return (data, picture.type, picture.width)
            }))
        }
        for done in loads { files[done.address] = await valueUnlessCancelled(done.load) }
        try Task.checkCancellation()
        // A diagram whose file cannot be made keeps its source, as one that
        // cannot be drawn does.
        let figureFiles = await encoded(writer.figures)
        try Task.checkCancellation()
        let book = writer.package(files: files, figureFiles: figureFiles, metadata: EPUBExport.metadata(from: source.markdown),
                                  fallbackTitle: fallbackTitle)
        guard !book.sections.isEmpty else { throw failure }
        try await finish(book, to: url, failure: failure)
    }

    /// The value of a task, or nil as soon as the export is cancelled: a
    /// web picture that is slow to end does not hold a cancelled export.
    /// The load itself goes on in the store of pictures, which the page
    /// shares.
    private static func valueUnlessCancelled<Value: Sendable>(_ task: Task<Value?, Never>) async -> Value? {
        let first = FirstValue<Value>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                first.wait(continuation)
                Task { first.give(await task.value) }
            }
        } onCancel: {
            task.cancel()
            first.give(nil)
        }
    }

    /// How many pictures load and become files at the same time.
    nonisolated private static let simultaneous = 4

    /// An image as the bytes of a file, not on the main thread.
    @concurrent nonisolated private static func encoded(_ image: CGImage, as type: UTType) async -> Data? {
        NativePaperSession.encode(image, as: type)
    }

    /// The PNG files of the diagrams by their paths, a few at a time, not
    /// on the main thread. None for one that cannot be made.
    @concurrent nonisolated private static func encoded(_ figures: [BookWriter.Figure]) async -> [String: Data] {
        await withTaskGroup(of: (String, Data?).self) { group in
            var next = figures.makeIterator()
            func start() {
                guard let figure = next.next() else { return }
                group.addTask { (figure.path, NativePaperSession.encode(figure.image, as: .png)) }
            }
            for _ in 0..<simultaneous { start() }
            var files: [String: Data] = [:]
            while let (path, data) = await group.next() {
                files[path] = data
                start()
            }
            return files
        }
    }

    /// The archive and the write: they take time, so not on the main
    /// thread, and in the task of the export, so a cancel stops them.
    @concurrent nonisolated private static func finish(_ book: EPUBPackage, to url: URL, failure: any Error) async throws {
        guard let data = try? book.archiveData() else { throw failure }
        try Task.checkCancellation()
        try data.write(to: url, options: .atomic)
    }

    private static var failure: any Error {
        DocumentExportSession.exportError("The document could not be prepared for export.")
    }
}

/// The first of the values given, to the one that waits for it, once.
private nonisolated final class FirstValue<Value: Sendable>: Sendable {
    private let state = Mutex<(waiting: CheckedContinuation<Value?, Never>?, given: Value??)>((nil, nil))

    func wait(_ continuation: CheckedContinuation<Value?, Never>) {
        let given = state.withLock { state -> Value?? in
            if state.given == nil { state.waiting = continuation }
            return state.given
        }
        if let given { continuation.resume(returning: given) }
    }

    func give(_ value: Value?) {
        let waiting = state.withLock { state -> CheckedContinuation<Value?, Never>? in
            guard state.given == nil else { return nil }
            state.given = .some(value)
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: value)
    }
}

/// The XHTML of a book from the blocks of a core context, in one pass.
/// The pictures of images load after it, so a section is text with an
/// image here and there.
@MainActor
private struct BookWriter {
    /// The file of an image: its bytes, their type, and the width of the
    /// picture on the page, in points.
    typealias File = (data: Data, type: UTType, width: CGFloat)
    /// The picture of a diagram that becomes a PNG file after the pass.
    typealias Figure = (path: String, image: CGImage)

    enum Piece {
        case text(String)
        /// An image, with the size that its tag asks for (`mdcore_inline`).
        case image(address: String, alt: String, width: Double, height: Double, widthPart: Double)
        /// A diagram: its file, the width of its picture, and the XHTML of
        /// its source for when the file cannot be made.
        case figure(path: String, width: Int, source: String)
    }

    /// A container of blocks (`mdcore_block_info.nest`).
    enum Container: UInt64 {
        case quote = 1, item = 2, alert = 3, details = 4, htmlQuote = 5
    }

    let ctx: UnsafeMutableRawPointer
    /// The folder of the document, for a link to a file in it (`PaperLink`).
    let assetBase: URL?
    /// Draws the figure (diagram) of a block.
    let figure: (Int) -> (image: CGImage, width: CGFloat)?
    let infos: [mdcore_block_info]
    /// The titles of the headings, as in the outline of the window, and
    /// the place of each heading in them by its block.
    let titles: [String]
    let headingBlocks: [Int]
    let headingOf: [Int: Int]
    /// The section of each block, and of the text of each footnote by its
    /// number. A heading at the top of the page of the first level that
    /// has more than one starts a section, as in the web path
    /// (EPUBExport).
    let sectionOf: [Int]
    let noteSections: [Int: Int]

    private(set) var sections: [[Piece]] = [[]]
    /// The title of each section: its first heading.
    private(set) var sectionTitles: [String] = [""]
    /// The addresses of the images, in order, once each.
    private(set) var imageAddresses: [String] = []
    private var resources: [EPUBPackage.Resource] = []
    /// The pictures of the diagrams, which become files after the pass.
    private(set) var figures: [Figure] = []
    /// The text of the section being written since its last image.
    private var text = ""
    /// The file of each formula by its source: the same formula, the same
    /// file.
    private var formulas: [String: String] = [:]

    /// The containers that are open, from the outer one in, and the lists
    /// that are open, by their level.
    private var open: [Container] = []
    private var lists: [(level: Int, tag: String, close: String)] = []

    init(ctx: UnsafeMutableRawPointer, assetBase: URL?, figure: @escaping (Int) -> (image: CGImage, width: CGFloat)?) {
        self.ctx = ctx
        self.assetBase = assetBase
        self.figure = figure
        let infos = coreArray(mdcore_block_info(), count: mdcore_block_count(ctx)) { mdcore_blocks(ctx, 0, $0, $1) }
        self.infos = infos
        let outline = NativeRendererView.outlineHeadings(of: ctx)
        let headings = infos.indices.filter { infos[$0].kind == Int32(MDCORE_KIND_HEADING.rawValue) }
        headingBlocks = headings
        titles = headings.indices.map { $0 < outline.count ? outline[$0].title : "" }
        headingOf = Dictionary(uniqueKeysWithValues: headings.enumerated().map { ($1, $0) })
        let top = headings.filter { infos[$0].depth == 0 }.map { Int(infos[$0].level) }
        let splitLevel = (1...6).first { level in top.filter { $0 == level }.count > 1 } ?? 0
        var section = 0, started = false
        var sectionOf: [Int] = []
        var noteSections: [Int: Int] = [:]
        for info in infos {
            // Anything before the first heading opens the first section.
            if info.kind == Int32(MDCORE_KIND_HEADING.rawValue), info.depth == 0, Int(info.level) <= splitLevel {
                if started { section += 1 }
                started = true
            }
            sectionOf.append(section)
            if info.marker == Int32(MDCORE_MARKER_NOTE.rawValue) { noteSections[Int(info.number)] = section }
        }
        self.sectionOf = sectionOf
        self.noteSections = noteSections
    }

    static func file(_ section: Int) -> String {
        "section-" + String(format: "%03d", section + 1) + ".xhtml"
    }

    // MARK: - Blocks

    mutating func write() {
        for (index, info) in infos.enumerated() {
            closeLists(from: open.count, keeping: info)
            if sectionOf[index] >= sections.count {
                flush()
                sections.append([])
                sectionTitles.append("")
            }
            openContainers(of: info)
            writeBlock(index, info)
            closeContainers(of: info)
        }
        closeLists(from: 0, keeping: nil)
        flush()
    }

    private mutating func emit(_ part: String) {
        text += part
    }

    /// Ends the text of the section being written so far: before an image,
    /// and at the end of the section.
    private mutating func flush() {
        if !text.isEmpty { sections[sections.count - 1].append(.text(text)) }
        text = ""
    }

    private static func container(_ info: mdcore_block_info, _ level: Int) -> Container {
        level < 21 ? Container(rawValue: (info.nest >> UInt64(3 * level)) & 7) ?? .quote : .quote
    }

    private static func bit(_ bits: UInt32, _ level: Int) -> Bool {
        level < 32 && bits & (1 << UInt32(level)) != 0
    }

    /// Ends the lists from a level in, but a list that `info` goes on
    /// with: a list stays open after its item ends, for its next item.
    private mutating func closeLists(from level: Int, keeping info: mdcore_block_info?) {
        while let list = lists.last, list.level >= level {
            if let info, list.level < info.depth, Self.container(info, list.level) == .item,
               !Self.bit(info.lists, list.level), list.tag == (Self.bit(info.ordered, list.level) ? "ol" : "ul") {
                break
            }
            emit(list.close)
            lists.removeLast()
        }
    }

    private mutating func openContainers(of info: mdcore_block_info) {
        // The marker and the number of a block are of its deepest list
        // item, which can hold a quote or an alert around the block.
        let itemLevel = (0..<Int(info.depth)).last { Self.container(info, $0) == .item }
        for level in open.count..<Int(info.depth) {
            let kind = Self.container(info, level)
            let innermost = level == itemLevel
            switch kind {
            case .item:
                let note = innermost && info.marker == Int32(MDCORE_MARKER_NOTE.rawValue)
                if lists.last?.level != level {
                    let tag = Self.bit(info.ordered, level) ? "ol" : "ul"
                    if note {
                        emit("<section class=\"footnotes\"><ol>")
                        lists.append((level, tag, "</ol></section>"))
                    } else {
                        // Also of a task: its number is kept with its box.
                        let numbered = innermost && tag == "ol" && info.number != 1
                        emit(numbered ? "<ol start=\"\(info.number)\">" : "<\(tag)>")
                        lists.append((level, tag, "</\(tag)>"))
                    }
                }
                if note {
                    emit("<li id=\"fn-\(info.number)\" value=\"\(info.number)\">")
                } else {
                    emit(innermost && Self.isTask(info) ? "<li class=\"task-list-item\">" : "<li>")
                }
            case .alert:
                emit("<div class=\"markdown-alert\">")
            case .details:
                // A book has no part that folds: all of it shows.
                emit("<div class=\"details\">")
            case .quote, .htmlQuote:
                emit("<blockquote>")
            }
            open.append(kind)
        }
    }

    private mutating func closeContainers(of info: mdcore_block_info) {
        for _ in 0..<min(Int(info.closes), open.count) {
            let kind = open.removeLast()
            // The lists in the container end with it.
            closeLists(from: open.count + 1, keeping: nil)
            switch kind {
            case .item: emit("</li>")
            case .alert, .details: emit("</div>")
            case .quote, .htmlQuote: emit("</blockquote>")
            }
        }
    }

    private static func isTask(_ info: mdcore_block_info) -> Bool {
        info.marker == Int32(MDCORE_MARKER_TASK_OPEN.rawValue) || info.marker == Int32(MDCORE_MARKER_TASK_DONE.rawValue)
    }

    private mutating func writeBlock(_ index: Int, _ info: mdcore_block_info) {
        // The box of a task, also of one whose text is a formula alone.
        let task = info.marker == Int32(MDCORE_MARKER_TASK_OPEN.rawValue) ? "\u{2610} "
            : info.marker == Int32(MDCORE_MARKER_TASK_DONE.rawValue) ? "\u{2611} " : ""
        // A block that has no line of text of its own for the box (code,
        // a table, a diagram, a rule) has it on a line above it.
        let ownLine: Set<Int32> = [Int32(MDCORE_KIND_CODE.rawValue), Int32(MDCORE_KIND_RULE.rawValue),
                                   Int32(MDCORE_KIND_TABLE.rawValue), Int32(MDCORE_KIND_FIGURE.rawValue)]
        if !task.isEmpty, ownLine.contains(info.kind) { emit("<p>\(task)</p>") }
        switch info.kind {
        case Int32(MDCORE_KIND_HEADING.rawValue):
            let heading = headingOf[index] ?? 0
            if sectionTitles[sections.count - 1].isEmpty { sectionTitles[sections.count - 1] = titles[heading] }
            emit("<h\(info.level) id=\"h-\(heading)\">\(task)")
            writeText(index, 0)
            emit("</h\(info.level)>")
        case Int32(MDCORE_KIND_CODE.rawValue):
            emit("<pre><code>\(EPUBPackage.escape(plainText(index)))</code></pre>")
        case Int32(MDCORE_KIND_RULE.rawValue):
            emit("<hr/>")
        case Int32(MDCORE_KIND_TABLE.rawValue):
            writeTable(index, info)
        case Int32(MDCORE_KIND_FIGURE.rawValue):
            // The source of the diagram shows when the core cannot draw it.
            if let picture = figure(index) {
                let path = "images/figure-\(resources.count + figures.count + 1).png"
                figures.append((path, picture.image))
                flush()
                sections[sections.count - 1].append(.figure(path: path, width: Int(picture.width.rounded()),
                                                             source: "<pre><code>\(EPUBPackage.escape(plainText(index)))</code></pre>"))
            } else {
                emit("<pre><code>\(EPUBPackage.escape(plainText(index)))</code></pre>")
            }
        case Int32(MDCORE_KIND_FORMULA.rawValue):
            emit("<div class=\"math-display\">\(task)")
            writeText(index, 0)
            emit("</div>")
        default:
            if info.marker == Int32(MDCORE_MARKER_ALERT.rawValue) {
                // The title of an alert: its own text, or the name of its kind.
                emit("<p class=\"markdown-alert-title\">")
                if plainText(index).isEmpty {
                    let name = withUnsafeBytes(of: info.name) { Data($0.prefix(info.name_len)) }
                    emit(EPUBPackage.escape(String(decoding: name, as: UTF8.self)))
                } else {
                    writeText(index, 0)
                }
                emit("</p>")
                return
            }
            emit("<p>\(task)")
            writeText(index, 0)
            emit("</p>")
        }
    }

    private mutating func writeTable(_ index: Int, _ info: mdcore_block_info) {
        let columns = Int(info.columns)
        guard columns > 0 else { return }
        let aligns = coreArray(Int32(0), count: columns) { mdcore_table_aligns(ctx, index, $0, $1) }
        // As many columns as the web path (EPUBExport) sets smaller text for.
        emit(columns >= 6 ? "<table class=\"md-many-columns\">" : "<table>")
        for row in 0..<Int(info.rows) {
            let tag = row == 0 ? "th" : "td"
            emit(row == 0 ? "<thead><tr>" : (row == 1 ? "<tbody><tr>" : "<tr>"))
            for column in 0..<columns {
                let align = column < aligns.count ? aligns[column] : 0
                let style = align == 1 ? " style=\"text-align: center\"" : (align == 2 ? " style=\"text-align: right\"" : "")
                emit("<\(tag)\(style)>")
                writeText(index, row * columns + column)
                emit("</\(tag)>")
            }
            emit(row == 0 ? "</tr></thead>" : "</tr>")
        }
        emit(info.rows > 1 ? "</tbody></table>" : "</table>")
    }

    // MARK: - Text

    /// An item of a text: a link, a picture, a formula, a note.
    private struct Item {
        var kind: Int32
        var from, to, number: Int
        var target, label: String
        var width, height, widthPart: Double
    }

    /// The tags of the styles of a run, in the order they nest in.
    /// A key (`<kbd>`) has the bit of code too: it is no `<code>`.
    private static let styleTags: [(bit: Int32, name: String)] = [
        (Int32(MDCORE_RUN_BOLD.rawValue), "strong"), (Int32(MDCORE_RUN_ITALIC.rawValue), "em"),
        (Int32(MDCORE_RUN_STRUCK.rawValue), "del"), (Int32(MDCORE_RUN_UNDERLINE.rawValue), "u"),
        (Int32(MDCORE_RUN_HIGHLIGHT.rawValue), "mark"), (Int32(MDCORE_RUN_SMALL.rawValue), "small"),
        (Int32(MDCORE_RUN_SUB.rawValue), "sub"), (Int32(MDCORE_RUN_SUPER.rawValue), "sup"),
        (Int32(MDCORE_RUN_KEY.rawValue), "kbd"), (Int32(MDCORE_RUN_CODE.rawValue), "code"),
    ]

    private func plainText(_ block: Int) -> String {
        var length = 0
        return utf8String(mdcore_block_text(ctx, block, 0, &length), length)
    }

    /// Writes the text of a block or a cell: its styles as tags, a link
    /// around its text, and pictures for its images and formulas.
    private mutating func writeText(_ block: Int, _ cell: Int) {
        var length = 0
        guard let pointer = mdcore_block_text(ctx, block, cell, &length), length > 0 else { return }
        // A copy: the formulas of the text call the core again.
        let bytes = Array(UnsafeRawBufferPointer(start: pointer, count: length))
        let runs = coreArray(mdcore_run(), count: 8) { mdcore_block_runs(ctx, block, cell, $0, $1) }
        let items = coreArray(mdcore_inline(), count: 4) { mdcore_block_inlines(ctx, block, cell, $0, $1) }.map {
            Item(kind: $0.kind, from: $0.from, to: $0.to, number: $0.number,
                 target: utf8String($0.target, $0.target_len), label: utf8String($0.label, $0.label_len),
                 width: $0.width, height: $0.height, widthPart: $0.width_part)
        }
        let link = Int32(MDCORE_INLINE_LINK.rawValue)
        // The tags that are open, from the outer one in; a link by its item.
        var tags: [(name: String, link: Int)] = []
        for run in runs where run.to > run.from {
            var wanted: [(name: String, link: Int)] = []
            if run.style & Int32(MDCORE_RUN_LINK.rawValue) != 0,
               let item = items.firstIndex(where: { $0.kind == link && $0.from <= run.from && run.from < $0.to }) {
                wanted.append(("a", item))
            }
            let isKey = run.style & Int32(MDCORE_RUN_KEY.rawValue) != 0
            for tag in Self.styleTags where run.style & tag.bit != 0 && !(isKey && tag.name == "code") {
                wanted.append((tag.name, -1))
            }
            var keep = 0
            while keep < tags.count, keep < wanted.count, tags[keep] == wanted[keep] { keep += 1 }
            for tag in tags[keep...].reversed() { emit("</\(tag.name)>") }
            for tag in wanted[keep...] {
                emit(tag.name == "a" ? "<a\(href(items[tag.link].target))>" : "<\(tag.name)>")
            }
            tags = wanted
            if run.style & Int32(MDCORE_RUN_OBJECT.rawValue) != 0,
               let item = items.first(where: { $0.from == run.from && $0.kind != link }) {
                writeObject(item, block: block, cell: cell)
            } else if run.style & Int32(MDCORE_RUN_NOTE.rawValue) != 0,
                      let note = items.first(where: { $0.from == run.from && $0.kind == Int32(MDCORE_INLINE_NOTE.rawValue) }) {
                let href = noteSections[note.number].map { " href=\"\(here($0))#fn-\(note.number)\"" } ?? ""
                emit("<sup><a\(href)>\(note.number)</a></sup>")
            } else {
                var text = EPUBPackage.escape(String(decoding: bytes[run.from..<min(run.to, bytes.count)], as: UTF8.self))
                // Code keeps each of its spaces: a reader joins spaces that
                // follow each other.
                if run.style & Int32(MDCORE_RUN_CODE.rawValue) != 0 {
                    text = text.replacingOccurrences(of: "  ", with: " \u{A0}")
                }
                emit(text.replacingOccurrences(of: "\n", with: "<br/>"))
            }
        }
        for tag in tags.reversed() { emit("</\(tag.name)>") }
    }

    /// The file of a section in a link: none for the section being written.
    private func here(_ section: Int) -> String {
        section == sections.count - 1 ? "" : Self.file(section)
    }

    /// The attribute of a link (`PaperLink`): an address, or a place of
    /// the book.
    private func href(_ target: String) -> String {
        switch PaperLink.resolve(target, titles: titles, assetBase: assetBase) {
        case .address(let address):
            return " href=\"\(EPUBPackage.escape(address.absoluteString))\""
        case .heading(let heading):
            guard heading < headingBlocks.count else { return "" }
            return " href=\"\(here(sectionOf[headingBlocks[heading]]))#h-\(heading)\""
        case .top:
            return " href=\"\(Self.file(0))\""
        case nil:
            return ""
        }
    }

    /// The picture of an image (it loads after the pass), or of a formula,
    /// an SVG of the core.
    private mutating func writeObject(_ item: Item, block: Int, cell: Int) {
        if item.kind == Int32(MDCORE_INLINE_IMAGE.rawValue) {
            if !imageAddresses.contains(item.target) { imageAddresses.append(item.target) }
            flush()
            sections[sections.count - 1].append(.image(address: item.target, alt: item.label, width: item.width,
                                                       height: item.height, widthPart: item.widthPart))
            return
        }
        guard item.kind == Int32(MDCORE_INLINE_FORMULA.rawValue) else { return }
        var width = 0.0, height = 0.0, depth = 0.0, length = 0
        guard let svg = mdcore_formula_svg(ctx, block, cell, item.from, &width, &height, &depth, &length), length > 0 else {
            // A formula with an error shows its source, as on the page.
            emit("<code>\(EPUBPackage.escape(item.label))</code>")
            return
        }
        let path: String
        if let known = formulas[item.label] {
            path = known
        } else {
            path = "images/math-\(resources.count + figures.count + 1).svg"
            resources.append(.init(path: path, mediaType: "image/svg+xml", data: Data(bytes: svg, count: length)))
            formulas[item.label] = path
        }
        emit("<img class=\"math\" src=\"\(path)\" alt=\"\(EPUBPackage.escape(item.label))\" style=\"height: \(Self.em(height + depth)); vertical-align: -\(Self.em(depth))\"/>")
    }

    private static func em(_ value: Double) -> String {
        String(format: "%.3fem", value)
    }

    // MARK: - The book

    /// The book, with the files of its images and of its diagrams.
    func package(files: [String: File], figureFiles: [String: Data], metadata: EPUBExport.Metadata,
                 fallbackTitle: String) -> EPUBPackage {
        var resources = self.resources
        for figure in figures {
            if let data = figureFiles[figure.path] { resources.append(.init(path: figure.path, mediaType: "image/png", data: data)) }
        }
        var paths: [String: String] = [:]
        for address in imageAddresses {
            guard let file = files[address], let mediaType = file.type.preferredMIMEType else { continue }
            let path = "images/image-\(resources.count + figures.count + 1).\(file.type.preferredFilenameExtension ?? "png")"
            resources.append(.init(path: path, mediaType: mediaType, data: file.data))
            paths[address] = path
        }
        let built = sections.enumerated().map { index, pieces in
            let xhtml = pieces.map { piece in
                switch piece {
                case .text(let text):
                    return text
                case .image(let address, let alt, let width, let height, let widthPart):
                    let alt = EPUBPackage.escape(alt)
                    guard let path = paths[address], let file = files[address] else { return alt }
                    // The size that its tag asks for, or the picture's own.
                    // The height is a style: the book's style sheet gives
                    // images an automatic height, which a property of the
                    // tag does not change.
                    var size = ""
                    if widthPart > 0 {
                        size = " style=\"width: \(String(format: "%.4g", widthPart * 100))%"
                            + (height > 0 ? "; height: \(Int(height.rounded()))px" : "") + "\""
                    } else if width > 0 || height > 0 {
                        size = (width > 0 ? " width=\"\(Int(width.rounded()))\"" : "")
                            + (height > 0 ? " style=\"height: \(Int(height.rounded()))px\"" : "")
                    } else {
                        size = " width=\"\(Int(file.width.rounded()))\""
                    }
                    return "<img src=\"\(path)\" alt=\"\(alt)\"\(size)/>"
                case .figure(let path, let width, let source):
                    guard figureFiles[path] != nil else { return source }
                    return "<figure><img src=\"\(path)\" alt=\"\" width=\"\(width)\"/></figure>"
                }
            }.joined()
            // Formulas are pictures: no section has MathML.
            return EPUBPackage.Section(fileName: Self.file(index), title: sectionTitles[index],
                                       xhtml: "<article class=\"markdown-body\">\(xhtml)</article>")
        }
        let navigation = headingBlocks.enumerated().compactMap { heading, block -> EPUBPackage.Heading? in
            guard !titles[heading].isEmpty else { return nil }
            return .init(level: Int(infos[block].level), title: titles[heading], href: Self.file(sectionOf[block]) + "#h-\(heading)")
        }
        let first = headingBlocks.firstIndex { infos[$0].level == 1 } ?? (titles.isEmpty ? nil : 0)
        let firstTitle = first.map { titles[$0] } ?? ""
        return EPUBPackage(title: metadata.title ?? (firstTitle.isEmpty ? fallbackTitle : firstTitle),
                           authors: metadata.authors, language: metadata.language,
                           sections: built, headings: navigation, resources: resources)
    }
}
