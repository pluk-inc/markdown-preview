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
    /// The details of a PDF: its title and authors.
    struct Details: Sendable {
        var title: String
        var authors: [String]

        /// The title and the authors of the front matter, else the name
        /// of the document.
        init(markdown: String, name: String) {
            let metadata = EPUBExport.metadata(from: markdown)
            title = metadata.title ?? name
            authors = metadata.authors
        }
    }

    /// What a PDF gets besides its pages, read from the session on the
    /// main actor, for a rewrite off it.
    private struct Additions: Sendable {
        let paper: NativePaperSession.Paper
        /// The page of the session of the first page of the file; nil
        /// for pages that are not a run of the session's pages (a
        /// selection in the panel): the file then gets the details only.
        let first: Int?
        let headings: [NativePaperSession.Heading]
        /// The links of the pages of the file, by page of the session.
        let links: [Int: [NativePaperSession.Link]]
        let details: Details
        let assetBase: URL?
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
                       details: Details, assetBase: URL?) async {
        guard let paper = session.laidOut else { return }
        let count = CGPDFDocument(url as CFURL)?.numberOfPages ?? 0
        let first = firstPage(ofFileWith: count, session: session, info: info)
        var links: [Int: [NativePaperSession.Link]] = [:]
        if let first {
            for page in first..<(first + count) { links[page] = session.links(ofPage: page) }
        }
        let additions = Additions(paper: paper, first: first, headings: first == nil ? [] : session.headings(),
                                  links: links, details: details, assetBase: assetBase)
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
        let details = additions.details
        var auxiliary: [CFString: Any] = [
            kCGPDFContextTitle: details.title,
            kCGPDFContextCreator: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Markdown Preview",
        ]
        if !details.authors.isEmpty { auxiliary[kCGPDFContextAuthor] = details.authors.joined(separator: ", ") }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: nil, auxiliary as CFDictionary) else { return nil }

        let mapping = Mapping(paper: additions.paper)
        let headings = additions.headings
        let titles = headings.map(\.title)
        // The headings of each page of the session.
        let headingsOfPage = Dictionary(grouping: headings.indices, by: { headings[$0].page })
        // The headings whose pages the file has: a link goes only to them.
        let placed = Set(headings.indices.filter { additions.links[headings[$0].page] != nil })
        var outline: [(level: Int, entry: [String: Any])] = []
        for number in 1...source.numberOfPages {
            guard let page = source.page(at: number) else { return nil }
            var box = page.getBoxRect(.mediaBox)
            let pageInfo = [kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary
            pdf.beginPDFPage(pageInfo)
            pdf.drawPDFPage(page)
            if let first = additions.first {
                let index = first + number - 1
                // The places that links and the outline go to.
                if index == 0 { pdf.addDestination(topName as CFString, at: mapping.point(x: 0, y: 0, in: box)) }
                for n in headingsOfPage[index] ?? [] {
                    let point = mapping.point(x: 0, y: headings[n].y, in: box)
                    pdf.addDestination(name(of: n) as CFString, at: point)
                    outline.append((headings[n].level, [
                        kCGPDFOutlineTitle as String: headings[n].title,
                        kCGPDFOutlineDestination as String: number as NSNumber,
                        kCGPDFOutlineDestinationRect as String: CGRect(origin: point, size: .zero).dictionaryRepresentation,
                    ]))
                }
                for link in additions.links[index] ?? [] {
                    addLink(to: link.target, in: pdf, rect: mapping.rect(link.rect, in: box), titles: titles,
                            placed: placed, hasTop: first == 0, assetBase: additions.assetBase)
                }
            }
            pdf.endPDFPage()
        }
        if let tree = nested(outline) { CGPDFContextSetOutline(pdf, tree as CFDictionary) }
        pdf.closePDF()
        return data as Data
    }

    /// The name of the place of a heading, and of the top of the document.
    nonisolated private static func name(of heading: Int) -> String { "heading-\(heading)" }
    nonisolated private static let topName = "top"

    /// A link on a link of the text: an address of the web (or mail)
    /// opens; a heading of the document, or its top, is a place of the
    /// PDF. A link to a file has none: the file is not in the PDF.
    nonisolated private static func addLink(to target: String, in pdf: CGContext, rect: CGRect, titles: [String],
                                            placed: Set<Int>, hasTop: Bool, assetBase: URL?) {
        switch MarkdownLinkTarget.resolve(href: target, assetBase: assetBase) {
        case .external(let address):
            // Only an address that the app opens with no question (the
            // web, mail): a PDF cannot ask, and it must not carry a
            // `file:` or `javascript:` link that the app blocks.
            guard ExternalLinkPolicy.decision(for: address, defaults: nil) == .open else { return }
            pdf.setURL(address as CFURL, for: rect)
        case .fragment(let fragment):
            switch MarkdownLinkTarget.place(forFragment: fragment, titles: titles) {
            case .heading(let heading) where placed.contains(heading):
                pdf.setDestination(name(of: heading) as CFString, for: rect)
            case .top where hasTop:
                pdf.setDestination(topName as CFString, for: rect)
            default:
                break
            }
        case .markdownFile, .file, nil:
            break
        }
    }

    /// The outline of the PDF (`CGPDFContextSetOutline`): the items in
    /// their levels, each in the last item above it of a higher level.
    nonisolated private static func nested(_ items: [(level: Int, entry: [String: Any])]) -> [String: Any]? {
        /// An item and its children, while they are made.
        final class Item {
            let level: Int
            let entry: [String: Any]
            var children: [Item] = []
            init(level: Int, entry: [String: Any]) { self.level = level; self.entry = entry }
            var dictionary: [String: Any] {
                var out = entry
                if !children.isEmpty { out[kCGPDFOutlineChildren as String] = children.map(\.dictionary) }
                return out
            }
        }
        let root = Item(level: 0, entry: [:])
        var open: [Item] = []
        for (level, entry) in items {
            let item = Item(level: level, entry: entry)
            while let last = open.last, last.level >= level { open.removeLast() }
            (open.last ?? root).children.append(item)
            open.append(item)
        }
        return root.children.isEmpty ? nil : root.dictionary
    }

    /// From a place of the layout on a page of the session to its place
    /// on a page of the PDF.
    nonisolated private struct Mapping {
        let paper: NativePaperSession.Paper

        /// A rectangle of the layout, in the space of a PDF page whose
        /// paper is `box` (y up from the bottom of the paper).
        func rect(_ rect: CGRect, in box: CGRect) -> CGRect {
            CGRect(x: box.minX + paper.side + rect.minX * paper.scale,
                   y: box.maxY - paper.top - rect.maxY * paper.scale,
                   width: rect.width * paper.scale, height: rect.height * paper.scale)
        }

        /// A place of the layout, in the space of a PDF page: the text
        /// starts at the margins of the paper.
        func point(x: CGFloat, y: CGFloat, in box: CGRect) -> CGPoint {
            CGPoint(x: box.minX + paper.side + x * paper.scale, y: box.maxY - paper.top - y * paper.scale)
        }
    }
}
