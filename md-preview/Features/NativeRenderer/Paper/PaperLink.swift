//
//  PaperLink.swift
//  md-preview
//
//  Where a link of the text goes in an exported document (a PDF, a book).
//

import Foundation

nonisolated enum PaperLink: Equatable {
    /// An address that the app opens with no question (the web, mail).
    case address(URL)
    /// A heading of the document, by its place in the outline.
    case heading(Int)
    /// The top of the document.
    case top

    /// The place of a link, or nil for none: an exported document cannot
    /// ask before it opens an address, and it must not carry a `file:` or
    /// `javascript:` link that the app blocks. A link to a file has none:
    /// the file is not in the document.
    static func resolve(_ target: String, titles: [String], assetBase: URL?) -> PaperLink? {
        switch MarkdownLinkTarget.resolve(href: target, assetBase: assetBase) {
        case .external(let address):
            return ExternalLinkPolicy.decision(for: address, defaults: nil) == .open ? .address(address) : nil
        case .fragment(let fragment):
            switch MarkdownLinkTarget.place(forFragment: fragment, titles: titles) {
            case .heading(let heading): return .heading(heading)
            case .top: return .top
            default: return nil
            }
        case .markdownFile, .file, nil:
            return nil
        }
    }
}
