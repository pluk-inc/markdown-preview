//
//  NativePaperPDF.swift
//  md-preview
//
//  What a PDF of a native page has besides its pages: links that open,
//  an outline of its headings, and its title and author.
//

import AppKit

@MainActor
enum NativePaperPDF {
    /// What a PDF gets besides its pages, read from the session on the
    /// main actor, for a rewrite off it.
    private struct Additions: Sendable {
        /// The page of the session of the first page of the file; nil
        /// for pages that are not a run of the session's pages (a
        /// selection in the panel): the file then gets the details only.
        let first: Int?
        let marks: PaperMarks
        let details: PaperMarks.Details
    }

    /// Adds the links, the outline, and the details to the PDF that a
    /// print operation saved from the pages of `session`, with `info` as
    /// the operation had it. The PDF stays as it is when it cannot be read
    /// or written: it has all of its pages without them.
    ///
    /// CoreGraphics writes the file again, page by page, off the main
    /// thread: PDFKit writes the page of a target as a name that no page
    /// has, and no outline (macOS 27). A link drawn into the print's own
    /// context would not do either: the details need a file written
    /// again, and a page drawn again loses its links.
    static func finish(_ url: URL, session: NativePaperSession, info: NSPrintInfo,
                       details: PaperMarks.Details, assetBase: URL?) async {
        guard let paper = session.laidOut else { return }
        let count = CGPDFDocument(url as CFURL)?.numberOfPages ?? 0
        let first = firstPage(ofFileWith: count, session: session, info: info)
        var links: [Int: [PaperPages.Link]] = [:]
        if let first {
            for page in first..<(first + count) { links[page] = session.links(ofPage: page) }
        }
        let marks = PaperMarks(headings: first == nil ? [] : session.headings(), links: links, assetBase: assetBase,
                               origin: CGPoint(x: paper.side, y: paper.top), scale: paper.scale)
        let additions = Additions(first: first, marks: marks, details: details)
        await Task.detached(priority: .userInitiated) {
            guard let saved = try? Data(contentsOf: url),
                  let data = rewrite(url, with: additions) else { return }
            // Not atomic: the sandbox lets the app write the file that the
            // reader chose, not a file beside it. A write that fails puts
            // back the PDF that the print saved, so no part of a file stays.
            do {
                try data.write(to: url)
            } catch {
                try? saved.write(to: url)
            }
        }.value
    }

    /// The page of the session that is the first page of a file of
    /// `count` pages: all of the pages, or a range from one of them (the
    /// panel's From and To).
    private static func firstPage(ofFileWith count: Int, session: NativePaperSession, info: NSPrintInfo) -> Int? {
        guard count > 0 else { return nil }
        if count == session.pageCount { return 0 }
        guard info.dictionary()[NSPrintInfo.AttributeKey.allPages] as? Bool == false,
              let from = info.dictionary()[NSPrintInfo.AttributeKey.firstPage] as? Int,
              from >= 1, from - 1 + count <= session.pageCount else { return nil }
        return from - 1
    }

    nonisolated private static func rewrite(_ url: URL, with additions: Additions) -> Data? {
        guard let source = CGPDFDocument(url as CFURL), source.numberOfPages > 0 else { return nil }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = PaperMarks.context(additions.details, into: consumer) else { return nil }
        var marks = additions.marks
        for number in 1...source.numberOfPages {
            guard let page = source.page(at: number) else { return nil }
            let box = page.getBoxRect(.mediaBox)
            PaperMarks.begin(box, in: pdf)
            pdf.drawPDFPage(page)
            if let first = additions.first { marks.mark(page: first + number - 1, number: number, box: box, in: pdf) }
            pdf.endPDFPage()
        }
        marks.finish(pdf)
        return data as Data
    }
}
