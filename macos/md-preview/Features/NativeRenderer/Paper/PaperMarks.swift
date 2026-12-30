//
//  PaperMarks.swift
//  md-preview
//
//  What a PDF has besides its pages: links that open, an outline of the
//  headings, and its title and authors.
//

import CoreGraphics
import Foundation

nonisolated struct PaperMarks: Sendable {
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

    let headings: [PaperPages.Heading]
    /// The links of the pages of the file, by page of the layout.
    let links: [Int: [PaperPages.Link]]
    let assetBase: URL?
    /// Where the text starts on a page of the PDF, and its scale.
    let origin: CGPoint
    let scale: CGFloat
    private let titles: [String]
    private let headingsOfPage: [Int: [Int]]
    /// The headings of the pages that were marked, each with the number of
    /// its page and its place there.
    private var placed: [(heading: PaperPages.Heading, number: Int, point: CGPoint)] = []

    init(headings: [PaperPages.Heading], links: [Int: [PaperPages.Link]], assetBase: URL?, origin: CGPoint, scale: CGFloat) {
        self.headings = headings
        self.links = links
        self.assetBase = assetBase
        self.origin = origin
        self.scale = scale
        titles = headings.map(\.title)
        headingsOfPage = Dictionary(grouping: headings.indices, by: { headings[$0].page })
    }

    static func context(_ details: Details, into data: NSMutableData) -> CGContext? {
        var auxiliary: [CFString: Any] = [
            kCGPDFContextTitle: details.title,
            kCGPDFContextCreator: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Markdown Preview",
        ]
        if !details.authors.isEmpty { auxiliary[kCGPDFContextAuthor] = details.authors.joined(separator: ", ") }
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        return CGContext(consumer: consumer, mediaBox: nil, auxiliary as CFDictionary)
    }

    static func begin(_ box: CGRect, in pdf: CGContext) {
        var box = box
        pdf.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
    }

    /// Adds the links of a page of the layout (`page`), and the places
    /// that links and the outline go to, to the open page of the PDF
    /// (`number`, from 1), whose paper is `box`.
    mutating func mark(page: Int, number: Int, box: CGRect, in pdf: CGContext) {
        if page == 0 { pdf.addDestination(Self.topName as CFString, at: point(y: 0, in: box)) }
        for heading in headingsOfPage[page] ?? [] {
            let point = point(y: headings[heading].y, in: box)
            pdf.addDestination(Self.name(of: heading) as CFString, at: point)
            placed.append((headings[heading], number, point))
        }
        for link in links[page] ?? [] { add(link, box: box, in: pdf) }
    }

    func finish(_ pdf: CGContext) {
        let outline: [(level: Int, entry: [String: Any])] = placed.map { heading, number, point in
            (heading.level, [
                kCGPDFOutlineTitle as String: heading.title,
                kCGPDFOutlineDestination as String: number as NSNumber,
                kCGPDFOutlineDestinationRect as String: CGRect(origin: point, size: .zero).dictionaryRepresentation,
            ])
        }
        if let tree = Self.nested(outline) { CGPDFContextSetOutline(pdf, tree as CFDictionary) }
        pdf.closePDF()
    }

    /// A link on a link of the text (`PaperLink`): an address opens; a
    /// heading of the document, or its top, is a place of the PDF, when
    /// the file has that page.
    private func add(_ link: PaperPages.Link, box: CGRect, in pdf: CGContext) {
        let rect = CGRect(x: box.minX + origin.x + link.rect.minX * scale, y: box.maxY - origin.y - link.rect.maxY * scale,
                          width: link.rect.width * scale, height: link.rect.height * scale)
        switch PaperLink.resolve(link.target, titles: titles, assetBase: assetBase) {
        case .address(let address):
            pdf.setURL(address as CFURL, for: rect)
        case .heading(let heading) where links[headings[heading].page] != nil:
            pdf.setDestination(Self.name(of: heading) as CFString, for: rect)
        case .top where links[0] != nil:
            pdf.setDestination(Self.topName as CFString, for: rect)
        default:
            break
        }
    }

    /// A place at the left of the text, in the space of a PDF page (y up
    /// from the bottom of the paper).
    private func point(y: CGFloat, in box: CGRect) -> CGPoint {
        CGPoint(x: box.minX + origin.x, y: box.maxY - origin.y - y * scale)
    }

    /// The name of the place of a heading, and of the top of the document.
    private static func name(of heading: Int) -> String { "heading-\(heading)" }
    private static let topName = "top"

    /// The outline of the PDF (`CGPDFContextSetOutline`): the items in
    /// their levels, each in the last item above it of a higher level.
    private static func nested(_ items: [(level: Int, entry: [String: Any])]) -> [String: Any]? {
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
}
