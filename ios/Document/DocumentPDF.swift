import MDCore
import UIKit

enum DocumentPDF {
    nonisolated private static let margin: CGFloat = 54
    nonisolated private static let scale: CGFloat = 0.68
    private static let pixelsPerPoint: CGFloat = 3

    private static var paper: CGSize {
        Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }

    private static let pagesAtOnce = 4
    private static let keptPictureBytes = 64 << 20

    private static let layoutBytesPerByte = 40
    private static let shapedBytesPerByte = 130

    private static func hasRoom(for markdown: Data) -> Bool {
        let free = os_proc_available_memory()
        return free == 0 || markdown.count * layoutBytesPerByte + longestParagraph(of: markdown) * shapedBytesPerByte < free
    }

    private static func longestParagraph(of markdown: Data) -> Int {
        markdown.withUnsafeBytes { bytes in
            var longest = 0, start = 0, lineStart = 0
            while lineStart < bytes.count {
                let line = bytes[lineStart...]
                let end = line.firstIndex(of: UInt8(ascii: "\n")) ?? bytes.count
                if bytes[lineStart..<end].allSatisfy({ $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\t") || $0 == UInt8(ascii: "\r") }) { start = end }
                longest = max(longest, end - start)
                lineStart = end + 1
            }
            return longest
        }
    }

    static func write(_ markdown: Data, name: String, folder: URL, to file: URL) async throws {
        let images = NativeImageStore(assetBase: folder, loadsWebImages: true)
        try await withTaskCancellationHandler {
            try await write(markdown, name: name, folder: folder, images: images, to: file)
        } onCancel: {
            Task.detached { await images.close() }
        }
    }

    private static func write(_ markdown: Data, name: String, folder: URL, images: NativeImageStore, to file: URL) async throws {
        guard hasRoom(for: markdown) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: String(localized: "This document is too large for a PDF.")])
        }
        guard let core = mdcore_create(nil) else { throw CocoaError(.fileWriteUnknown) }
        CoreWords.give(to: core)
        let context = PaperPages.Core(ctx: core)
        defer {
            Task.detached {
                await images.close()
                mdcore_destroy(context.ctx)
            }
        }
        let box = CGRect(origin: .zero, size: paper)
        let text = CGSize(width: (box.width - 2 * margin) / scale, height: (box.height - 2 * margin) / scale)
        let details = await PaperPages.offMain {
            markdown.withUnsafeBytes { mdcore_set_markdown(context.ctx, $0.bindMemory(to: CChar.self).baseAddress, $0.count) }
            return PaperMarks.Details(markdown: String(decoding: markdown, as: UTF8.self), name: name)
        }
        PageStyle.paper(height: text.height).apply(to: core)
        mdcore_resize(core, text.width, text.height, pixelsPerPoint)
        let pages = PaperPages(ctx: core, images: images)
        pages.take(try await pages.layOut())
        let all = pages.pages
        let headings = pages.headings(outline: PageView.headings(of: core).map { ($0.level, $0.title) })
        let writer = await PaperPages.offMain {
            let marks = PaperMarks(headings: headings, links: Dictionary(uniqueKeysWithValues: all.indices.map { ($0, []) }), assetBase: folder,
                                   origin: CGPoint(x: margin, y: margin), scale: scale)
            return Writer(file: file, box: box, details: details, marks: marks, core: context)
        }
        guard let writer else { throw CocoaError(.fileWriteUnknown) }
        var lastUse: [String: Int] = [:]
        for (index, page) in all.enumerated() { for image in page.images { lastUse[image.address] = index } }
        for start in stride(from: 0, to: all.count, by: pagesAtOnce) {
            let part = start..<min(start + pagesAtOnce, all.count)
            try await pages.loadPictures(of: Array(all[part]), scale: scale * pixelsPerPoint, compressesPhotos: true)
            try Task.checkCancellation()
            let pictures = pages.pictures
            await PaperPages.offMain {
                for page in part { writer.add(page: page, all[page], pictures: pictures) }
            }
            pages.dropPictures(keep: Set(lastUse.lazy.filter { $0.value >= part.upperBound }.map(\.key)), limit: keptPictureBytes)
        }
        let isWhole = await PaperPages.offMain {
            writer.finish()
            return CGPDFDocument(file as CFURL)?.numberOfPages == all.count
        }
        guard isWhole else { throw CocoaError(.fileWriteUnknown) }
    }

    nonisolated private final class Writer: @unchecked Sendable {
        private let pdf: CGContext
        private let box: CGRect
        private var marks: PaperMarks
        private let core: PaperPages.Core
        private var boxes: [Bool: UIImage] = [:]

        init?(file: URL, box: CGRect, details: PaperMarks.Details, marks: PaperMarks, core: PaperPages.Core) {
            guard let consumer = CGDataConsumer(url: file as CFURL), let pdf = PaperMarks.context(details, into: consumer) else { return nil }
            self.pdf = pdf
            self.box = box
            self.marks = marks
            self.core = core
        }

        func add(page: Int, _ content: PaperPages.Page, pictures: [String: PaperPages.Picture]) {
            PaperMarks.begin(box, in: pdf)
            pdf.saveGState()
            pdf.translateBy(x: marks.origin.x, y: box.height - marks.origin.y)
            pdf.scaleBy(x: marks.scale, y: -marks.scale)
            PaperPages.draw(page: page, content, pictures: pictures, of: core.ctx, in: pdf)
            UIGraphicsPushContext(pdf)
            for task in content.tasks { image(checked: task.checked, size: task.rect.size).draw(in: task.rect) }
            UIGraphicsPopContext()
            pdf.restoreGState()
            marks.links[page] = PaperPages.links(ofPage: page, of: core.ctx)
            marks.mark(page: page, number: page + 1, box: box, in: pdf)
            pdf.endPDFPage()
        }

        func finish() { marks.finish(pdf) }

        private func image(checked: Bool, size: CGSize) -> UIImage {
            if let known = boxes[checked] { return known }
            let format = UIGraphicsImageRendererFormat(for: UITraitCollection(displayScale: 6))
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                    TaskBoxes.image(checked: checked).withTintColor(checked ? .systemBlue : .tertiaryLabel).draw(in: CGRect(origin: .zero, size: size))
                }
            }
            boxes[checked] = image
            return image
        }
    }
}
