import MDCore
import UIKit

enum DocumentPDF {
    private static let margin: CGFloat = 54
    private static let scale: CGFloat = 0.68
    private static let pixelsPerPoint: CGFloat = 3

    private static var paper: CGSize {
        Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }

    static func data(of markdown: Data, name: String, folder: URL) async throws -> Data {
        guard let core = mdcore_create(nil) else { throw CocoaError(.fileWriteUnknown) }
        let box = CGRect(origin: .zero, size: paper)
        let text = CGSize(width: (box.width - 2 * margin) / scale, height: (box.height - 2 * margin) / scale)
        let context = PaperPages.Core(ctx: core)
        let images = NativeImageStore(assetBase: folder, loadsWebImages: true)
        defer {
            Task.detached {
                await images.close()
                mdcore_destroy(context.ctx)
            }
        }
        await PaperPages.offMain {
            markdown.withUnsafeBytes { mdcore_set_markdown(context.ctx, $0.bindMemory(to: CChar.self).baseAddress, $0.count) }
        }
        PageStyle.paper(height: text.height).apply(to: core)
        mdcore_resize(core, text.width, text.height, pixelsPerPoint)
        let pages = PaperPages(ctx: core, images: images)
        pages.take(try await pages.layOut())

        let data = NSMutableData()
        let details = PaperMarks.Details(markdown: String(decoding: markdown, as: UTF8.self), name: name)
        guard let pdf = PaperMarks.context(details, into: data) else { throw CocoaError(.fileWriteUnknown) }
        let links = Dictionary(uniqueKeysWithValues: pages.pages.indices.map { ($0, pages.links(ofPage: $0)) })
        var marks = PaperMarks(headings: pages.headings(outline: PageView.headings(of: core).map { ($0.level, $0.title) }),
                               links: links, assetBase: folder, origin: CGPoint(x: margin, y: margin), scale: scale)
        for page in pages.pages.indices {
            try await pages.loadPictures(of: [pages.pages[page]], scale: scale * pixelsPerPoint, compressesPhotos: true)
            PaperMarks.begin(box, in: pdf)
            pdf.saveGState()
            pdf.translateBy(x: margin, y: box.height - margin)
            pdf.scaleBy(x: scale, y: -scale)
            pages.draw(page: page, in: pdf)
            draw(pages.pages[page].tasks, in: pdf)
            pdf.restoreGState()
            marks.mark(page: page, number: page + 1, box: box, in: pdf)
            pdf.endPDFPage()
            pages.dropPictures()
            await Task.yield()
        }
        marks.finish(pdf)
        return data as Data
    }

    private static func draw(_ tasks: [(rect: CGRect, checked: Bool)], in pdf: CGContext) {
        UIGraphicsPushContext(pdf)
        defer { UIGraphicsPopContext() }
        for task in tasks { box(checked: task.checked, size: task.rect.size).draw(in: task.rect) }
    }

    private static func box(checked: Bool, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat(for: UITraitCollection(displayScale: 6))
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                TaskBoxes.image(checked: checked).withTintColor(checked ? .systemBlue : .tertiaryLabel).draw(in: CGRect(origin: .zero, size: size))
            }
        }
    }
}
