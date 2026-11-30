//
//  MarkdownAssetResolution.swift
//  md-preview
//

import Foundation
import ImageIO
import Markdown
import UniformTypeIdentifiers

/// Path logic for the `md-asset` custom scheme, shared by the scheme
/// handler (asset serving) and the web view's navigation delegate (link
/// clicks). WebKit-free so it can be unit-tested in the SPM helper package.
///
/// The rendered page's `<base>` mirrors the document folder's absolute
/// filesystem path, so WebKit resolves relative references — including
/// `../` links into parent folders — before they ever reach the app. An
/// `md-asset` URL's path therefore *is* the absolute path of the file it
/// names. Reads outside the document folder are covered by the app's
/// read-only absolute-path sandbox exception, which is why the handler
/// serves only what `servableFile(for:)` allows.
nonisolated enum MarkdownAssetResolution {

    static let scheme = "md-asset"

    /// Base href used when the document has no file location (unsaved
    /// documents, the vendor warmup page): relative references cannot
    /// resolve to files, while vendor scripts — absolute
    /// `md-asset:///__vendor/…` URLs — still load.
    static let rootBaseHref = "\(scheme):///"

    /// `<base href>` value for a document folder: an `md-asset` URL whose
    /// percent-encoded path mirrors the folder's absolute path, with a
    /// trailing slash so relative references resolve inside the folder and
    /// `../` has room to climb before hitting the URL root.
    static func baseHref(forFolder folder: URL) -> String {
        var components = URLComponents()
        components.scheme = scheme
        components.host = ""
        var path = folder.standardizedFileURL.path
        if !path.hasSuffix("/") { path.append("/") }
        components.path = path
        return components.string ?? rootBaseHref
    }

    /// Maps an `md-asset://…` URL to the file it names. Returns `nil` for
    /// other schemes, for URLs with a host (well-formed `md-asset` URLs have
    /// none — this keeps protocol-relative references like `//host/pic.png`
    /// from aliasing local files), and for paths that don't name a
    /// filesystem location (empty, or the bare root).
    static func fileURL(for assetURL: URL) -> URL? {
        guard assetURL.scheme == scheme else { return nil }
        if let host = assetURL.host, !host.isEmpty { return nil }
        let path = assetURL.path
        guard path.count > 1, path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path).standardizedFileURL
    }

    // MARK: - What the page may load

    /// The file a page request for `assetURL` may read, and its type, or
    /// `nil` to refuse it. The page only loads media through this scheme —
    /// images, video, audio and PDFs; link clicks are opened by the app, not
    /// fetched — so every other file is refused, and a script that got past
    /// the sanitizer cannot read SSH keys, `.env` files or other documents.
    ///
    /// Symbolic links are followed first, so `pic.png -> ~/.ssh/id_ed25519`
    /// is judged by its target. A file without a media extension passes only
    /// when its header decodes as an image, which is read before the file is.
    static func servableFile(for assetURL: URL) -> (url: URL, type: UTType)? {
        guard let file = fileURL(for: assetURL)?.resolvingSymlinksInPath(),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        else { return nil }
        if let type = UTType(filenameExtension: file.pathExtension),
           [.image, .audiovisualContent, .pdf].contains(where: type.conforms(to:)) {
            return (file, type)
        }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String)
        else { return nil }
        return (file, type)
    }

    // MARK: - Image storage helpers

    /// Directory for images pasted into a Markdown file.
    static func picturesDirectory(forMarkdownFile fileURL: URL) -> URL {
        let stem = fileURL.deletingPathExtension().lastPathComponent
        return fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(stem)-pictures", isDirectory: true)
    }

    /// Returns the next integer name without reusing a number already present
    /// in the pictures directory, regardless of its image extension.
    static func nextIntegerFileName(
        in directory: URL,
        extension fileExtension: String
    ) -> String {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let numbers = contents.compactMap { fileName -> Int? in
            let stem = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
            guard !stem.isEmpty, stem.allSatisfy(\.isNumber) else { return nil }
            return Int(stem)
        }
        return "\((numbers.max() ?? 0) + 1).\(fileExtension)"
    }

    static func savePastedImage(_ data: Data, forMarkdownFile fileURL: URL) throws -> URL {
        let imageURL = try newPictureURL(forMarkdownFile: fileURL, extension: "png")
        try atomicWrite(data, to: imageURL)
        return imageURL
    }

    /// Where the next picture of a Markdown file goes: in its pictures
    /// folder, which is made when it is not there, with the next number
    /// as its name.
    private static func newPictureURL(forMarkdownFile fileURL: URL, extension fileExtension: String) throws -> URL {
        let directory = picturesDirectory(forMarkdownFile: fileURL)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory.appendingPathComponent(nextIntegerFileName(in: directory, extension: fileExtension))
    }

    /// Returns a URL-safe relative Markdown destination.
    static func markdownPath(for imageURL: URL, from markdownFile: URL) -> String? {
        guard let path = relativePath(from: markdownFile, to: imageURL), !path.isEmpty else {
            return nil
        }
        return encodedMarkdownPath(path)
    }

    fileprivate static func encodedMarkdownPath(_ path: String) -> String {
        // Parentheses are valid URL path characters but can terminate an
        // unbracketed Markdown destination when a filename contains only one
        // side of the pair.
        let allowedCharacters = CharacterSet.urlPathAllowed
            .subtracting(CharacterSet(charactersIn: "()"))
        return path
            .split(separator: "/", omittingEmptySubsequences: false)
            .map {
                String($0).addingPercentEncoding(withAllowedCharacters: allowedCharacters)
                    ?? String($0)
            }
            .joined(separator: "/")
    }

    /// Rewrites inline image destinations while leaving alt text and titles
    /// untouched. This is intentionally scoped to image syntax, not arbitrary
    /// prose or code containing the same path.
    static func replacingImagePath(in markdown: String,
                                   from oldPath: String,
                                   to newPath: String) -> String? {
        var collector = MarkdownImageRangeCollector(source: markdown, matching: oldPath)
        collector.visit(Document(parsing: markdown))
        guard !collector.ranges.isEmpty else { return nil }

        let nsMarkdown = markdown as NSString
        let destinationRanges = collector.ranges.compactMap {
            imageDestinationRange(in: markdown, imageRange: $0)
        }.sorted { $0.location < $1.location }
        guard !destinationRanges.isEmpty else { return nil }

        var result = ""
        result.reserveCapacity(markdown.count)
        var cursor = 0
        for pathRange in destinationRanges {
            result += nsMarkdown.substring(with: NSRange(
                location: cursor,
                length: pathRange.location - cursor
            ))
            result += newPath
            cursor = pathRange.location + pathRange.length
        }
        result += nsMarkdown.substring(from: cursor)
        return result
    }

    // MARK: - One image of a document

    /// The source of an image (`![text](address)`, all of it) with another
    /// alternative text. The text goes in as text: a character of it
    /// that Markdown reads as a mark (a bracket, a star, a backtick, the
    /// bar of a table cell) has a backslash before it. `nil` for a source
    /// that is no image.
    static func replacingImageDescription(inImage image: String, with description: String) -> String? {
        guard let label = imageLabelRange(inImage: image) else { return nil }
        var escaped = ""
        for character in description {
            switch character {
            case "[", "]", "\\", "`", "*", "_", "<", "&", "|", "~":
                escaped += "\\" + String(character)
            // A line break would end the image, or its paragraph.
            case "\n", "\r": escaped += " "
            default: escaped.append(character)
            }
        }
        // An image that finds its address by its text (`![cat]` or
        // `![cat][]` with a definition `[cat]: …`) keeps that name for
        // the definition: the new text is only what a reader sees.
        let rest = image[image.index(after: label.upperBound)...]
        if rest.isEmpty || rest == "[]" {
            return "![" + escaped + "][" + image[label] + "]"
        }
        return image.replacingCharacters(in: label, with: escaped)
    }

    /// The source of an image with another address, which is a relative
    /// path as `markdownPath(for:from:)` gives it. `nil` for a source
    /// with no address of its own (`![text][name]`).
    static func replacingImageDestination(inImage image: String, with path: String) -> String? {
        let all = NSRange(image.startIndex..<image.endIndex, in: image)
        guard let destination = imageDestinationRange(in: image, imageRange: all),
              let range = Range(destination, in: image) else { return nil }
        return image.replacingCharacters(in: range, with: path)
    }

    /// The alternative text in the source of an image: between its "!["
    /// and the "]" that closes it.
    private static func imageLabelRange(inImage image: String) -> Range<String.Index>? {
        guard image.hasPrefix("![") else { return nil }
        let start = image.index(image.startIndex, offsetBy: 2)
        return imageLabelEnd(in: image, from: start, upTo: image.endIndex).map { start..<$0 }
    }

    /// The "]" that closes the alternative text of an image whose text
    /// starts at `start`, before `end`. A bracket in the text has its
    /// own closing one, a bracket after a backslash is a character, and
    /// a bracket in code or in an HTML tag is no bracket of the image:
    /// code goes from a run of backticks to the next run of as many, and
    /// backticks with no such end are text.
    private static func imageLabelEnd(in markdown: String, from start: String.Index, upTo end: String.Index) -> String.Index? {
        var index = start
        var depth = 1
        while index < end {
            switch markdown[index] {
            case "\\":
                index = markdown.index(after: index)
                if index < end { index = markdown.index(after: index) }
                continue
            case "<":
                // An HTML tag: a backtick or a bracket in it (in the value
                // of an attribute) is no Markdown. A "<" that starts no
                // complete tag is a character.
                if let tagEnd = htmlTagEnd(in: markdown, from: index, upTo: end) {
                    index = tagEnd
                    continue
                }
            case "`":
                var ticks = index
                while ticks < end, markdown[ticks] == "`" { ticks = markdown.index(after: ticks) }
                let run = markdown[index..<ticks]
                var search = ticks
                var closed: String.Index?
                while let found = markdown.range(of: run, range: search..<end) {
                    let before = markdown[markdown.index(before: found.lowerBound)] == "`"
                    let after = found.upperBound < end && markdown[found.upperBound] == "`"
                    if !before && !after {
                        closed = found.upperBound
                        break
                    }
                    search = found.upperBound
                }
                index = closed ?? ticks
                continue
            case "[": depth += 1
            case "]":
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
            index = markdown.index(after: index)
        }
        return nil
    }

    /// The end of the HTML tag that starts with the "<" at `start`: an open
    /// tag (a name, attributes with values that can have quotes, an
    /// optional "/") or a closing tag, as Markdown reads them in a line
    /// of text. `nil` for a "<" that starts no complete tag before `end`.
    private static func htmlTagEnd(in markdown: String, from start: String.Index, upTo end: String.Index) -> String.Index? {
        var index = markdown.index(after: start)
        func at(_ test: (Character) -> Bool) -> Bool { index < end && test(markdown[index]) }
        func skip(_ test: (Character) -> Bool) -> Bool {
            let from = index
            while at(test) { index = markdown.index(after: index) }
            return index > from
        }
        let isSpace: (Character) -> Bool = { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }
        let isNameStart: (Character) -> Bool = { $0.isASCII && $0.isLetter }
        let isName: (Character) -> Bool = { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        let closing = at { $0 == "/" }
        if closing { index = markdown.index(after: index) }
        guard at(isNameStart) else { return nil }
        _ = skip(isName)
        if closing {
            _ = skip(isSpace)
            return at { $0 == ">" } ? markdown.index(after: index) : nil
        }
        while true {
            let spaced = skip(isSpace)
            if at({ $0 == "/" }) {
                index = markdown.index(after: index)
                return at { $0 == ">" } ? markdown.index(after: index) : nil
            }
            if at({ $0 == ">" }) { return markdown.index(after: index) }
            // An attribute: after a space, a name, and a value if it has one.
            guard spaced, at({ $0.isASCII && ($0.isLetter || $0 == "_" || $0 == ":") }) else { return nil }
            _ = skip { $0.isASCII && ($0.isLetter || $0.isNumber || "_.:-".contains($0)) }
            let afterName = index
            _ = skip(isSpace)
            guard at({ $0 == "=" }) else {
                index = afterName
                continue
            }
            index = markdown.index(after: index)
            _ = skip(isSpace)
            if at({ $0 == "\"" || $0 == "'" }) {
                let quote = markdown[index]
                index = markdown.index(after: index)
                _ = skip { $0 != quote }
                guard at({ $0 == quote }) else { return nil }
                index = markdown.index(after: index)
            } else {
                guard skip({ !isSpace($0) && !"\"'=<>`".contains($0) }) else { return nil }
            }
        }
    }

    /// Copies an image file to the pictures folder of a Markdown file, with
    /// the next number as its name, as a pasted image gets. A file that
    /// is in that folder already is used as it is.
    static func saveImageFile(copyOf source: URL, forMarkdownFile fileURL: URL) throws -> URL {
        let directory = picturesDirectory(forMarkdownFile: fileURL)
        if source.standardizedFileURL.deletingLastPathComponent() == directory.standardizedFileURL {
            return source
        }
        let imageURL = try newPictureURL(forMarkdownFile: fileURL,
                                         extension: source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased())
        try FileManager.default.copyItem(at: source, to: imageURL)
        return imageURL
    }

    private static func imageDestinationRange(in markdown: String,
                                              imageRange: NSRange) -> NSRange? {
        guard let range = Range(imageRange, in: markdown) else { return nil }
        var index = range.lowerBound
        guard index < range.upperBound, markdown[index] == "!" else { return nil }
        index = markdown.index(after: index)
        guard index < range.upperBound, markdown[index] == "[" else { return nil }
        index = markdown.index(after: index)

        // The end of the alternative text, with the same rules as for a
        // change of that text.
        guard let labelEnd = imageLabelEnd(in: markdown, from: index, upTo: range.upperBound) else { return nil }
        index = markdown.index(after: labelEnd)
        guard index < range.upperBound, markdown[index] == "(" else { return nil }
        index = markdown.index(after: index)
        while index < range.upperBound, markdown[index].isWhitespace {
            index = markdown.index(after: index)
        }
        guard index < range.upperBound else { return nil }

        if markdown[index] == "<" {
            let destinationStart = markdown.index(after: index)
            index = destinationStart
            while index < range.upperBound {
                if markdown[index] == "\\" {
                    index = markdown.index(after: index)
                    if index < range.upperBound {
                        index = markdown.index(after: index)
                    }
                } else if markdown[index] == ">" {
                    return NSRange(destinationStart..<index, in: markdown)
                } else if markdown[index].isNewline {
                    return nil
                } else {
                    index = markdown.index(after: index)
                }
            }
            return nil
        }

        let destinationStart = index
        var parenthesisDepth = 0
        while index < range.upperBound {
            switch markdown[index] {
            case "\\":
                index = markdown.index(after: index)
                if index < range.upperBound {
                    index = markdown.index(after: index)
                }
            case "(":
                parenthesisDepth += 1
                index = markdown.index(after: index)
            case ")":
                guard parenthesisDepth > 0 else {
                    return NSRange(destinationStart..<index, in: markdown)
                }
                parenthesisDepth -= 1
                index = markdown.index(after: index)
            default:
                guard !markdown[index].isWhitespace else {
                    return NSRange(destinationStart..<index, in: markdown)
                }
                index = markdown.index(after: index)
            }
        }
        return nil
    }

    /// Computes the relative path from one file URL to another.
    static func relativePath(from source: URL, to destination: URL) -> String? {
        guard source.isFileURL, destination.isFileURL else { return nil }
        let sourceComponents = source.standardizedFileURL.pathComponents
        let destinationComponents = destination.standardizedFileURL.pathComponents
        let commonLength = zip(sourceComponents, destinationComponents)
            .prefix { $0.0 == $0.1 }
            .count
        let levelsUp = sourceComponents.count - commonLength - 1
        guard levelsUp >= 0 else { return nil }
        return (Array(repeating: "..", count: levelsUp)
            + Array(destinationComponents.dropFirst(commonLength)))
            .joined(separator: "/")
    }

    @discardableResult
    static func atomicWrite(_ data: Data, to fileURL: URL) throws -> URL {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

nonisolated private struct MarkdownImageRangeCollector: MarkupWalker {
    let source: String
    let matchingSource: String
    private let lineStartOffsets: [Int]
    private(set) var ranges: [NSRange] = []

    init(source: String, matching matchingSource: String) {
        self.source = source
        self.matchingSource = matchingSource
        var offsets = [0]
        for (offset, byte) in source.utf8.enumerated() where byte == 0x0A {
            offsets.append(offset + 1)
        }
        lineStartOffsets = offsets
    }

    mutating func visitImage(_ image: Image) {
        guard let imageSource = image.source,
              MarkdownAssetResolution.encodedMarkdownPath(imageSource) == matchingSource,
              let sourceRange = image.range,
              let lower = index(for: sourceRange.lowerBound),
              let upper = index(for: sourceRange.upperBound),
              lower <= upper else { return }
        ranges.append(NSRange(lower..<upper, in: source))
    }

    private func index(for location: SourceLocation) -> String.Index? {
        guard location.line > 0,
              location.line <= lineStartOffsets.count,
              location.column > 0 else { return nil }
        let offset = lineStartOffsets[location.line - 1] + location.column - 1
        guard let utf8Index = source.utf8.index(
            source.utf8.startIndex,
            offsetBy: offset,
            limitedBy: source.utf8.endIndex
        ) else { return nil }
        return String.Index(utf8Index, within: source)
    }
}

/// Where a click on a link of a document goes. The web page and the
/// native page ask this, so a link goes to the same place in the two.
nonisolated enum MarkdownLinkTarget: Equatable {
    /// A place of this document: the id of an element, or the text of a
    /// heading as GitHub writes it in an address.
    case fragment(String)
    /// Another Markdown document, with the place in it if the link has one.
    case markdownFile(URL)
    /// Another file: the system opens it.
    case file(URL)
    /// An address that is no file of the document's folder.
    case external(URL)

    /// The address of a link as the page resolves it: against the folder
    /// of the document, which is the `<base>` of the web page. `nil` for
    /// text that is no address.
    static func url(forHref href: String, assetBase: URL?) -> URL? {
        let base = assetBase.map { MarkdownAssetResolution.baseHref(forFolder: $0) }
            ?? MarkdownAssetResolution.rootBaseHref
        guard let baseURL = URL(string: base) else { return nil }
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
    }

    /// Where a resolved address goes. `nil` for one that does nothing: a
    /// file address of a document with no folder, and the app's own
    /// vendor files, which are no files of the reader.
    static func resolve(_ url: URL, assetBase: URL?) -> MarkdownLinkTarget? {
        if let fragment = sameDocumentFragment(of: url, assetBase: assetBase) {
            return .fragment(fragment)
        }
        guard url.scheme == MarkdownAssetResolution.scheme else { return .external(url) }
        guard assetBase != nil,
              // `/__vendor/` is a reserved namespace served from the app
              // bundle by the scheme handler — never a filesystem path, so
              // clicks on authored vendor links stay inert.
              !url.path.hasPrefix(vendorPathPrefix),
              let file = MarkdownAssetResolution.fileURL(for: url) else { return nil }
        // fileURL(for:) works on the path alone and drops `#section`.
        return isMarkdownDocument(file) ? .markdownFile(reattachingFragment(of: url, to: file)) : .file(file)
    }

    /// The place that a link goes to, as text for the reader: the address
    /// of the web as it is, a file as its path (with "~" for the home
    /// folder of the reader, `home`), and a place of the document as its
    /// fragment.
    func displayText(home: String) -> String {
        switch self {
        case .fragment(let fragment): return "#" + fragment
        case .external(let address): return address.absoluteString
        case .markdownFile(let file), .file(let file):
            var path = file.path
            let folder = home.hasSuffix("/") ? String(home.dropLast()) : home
            if !folder.isEmpty, path == folder || path.hasPrefix(folder + "/") {
                path = "~" + path.dropFirst(folder.count)
            }
            guard let fragment = file.fragment?.removingPercentEncoding, !fragment.isEmpty else { return path }
            return path + "#" + fragment
        }
    }

    /// The same value as `MarkdownAssetScheme.vendorPathPrefix`, which the
    /// helper test target does not have.
    private static let vendorPathPrefix = "/__vendor/"

    static func isMarkdownDocument(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkdn", "mkd", "mdx"].contains(url.pathExtension.lowercased())
    }

    static func reattachingFragment(of source: URL, to target: URL) -> URL {
        // As it is in the address: `fragment` of the components would
        // encode an encoded fragment a second time ("caf%C3%A9").
        guard let fragment = URLComponents(url: source, resolvingAgainstBaseURL: true)?.percentEncodedFragment,
              !fragment.isEmpty,
              var components = URLComponents(url: target, resolvingAgainstBaseURL: false)
        else { return target }
        components.percentEncodedFragment = fragment
        return components.url ?? target
    }

    /// The fragment of an address that names a place of the document
    /// itself, or `nil` for an address of something else. An address
    /// that is only "#" has the empty fragment, which is the top of the
    /// page (`isTopFragment`), not the folder of the document.
    static func sameDocumentFragment(of url: URL, assetBase: URL?) -> String? {
        guard let fragment = url.fragment?.removingPercentEncoding,
              url.query == nil else { return nil }

        if url.scheme == nil {
            return fragment
        }
        if url.scheme == "about", url.absoluteString.hasPrefix("about:blank#") {
            return fragment
        }
        if url.scheme == MarkdownAssetResolution.scheme,
           (url.host == nil || url.host == "") {
            // A fragment-only href resolves against the page <base>, which
            // names the document folder — so a URL whose path is the folder
            // itself (or the bare root when there is no folder) points back
            // at this document.
            if url.path.isEmpty || url.path == "/" {
                return fragment
            }
            if let folder = assetBase,
               droppingTrailingSlash(url.path) == droppingTrailingSlash(folder.standardizedFileURL.path) {
                return fragment
            }
        }
        return nil
    }

    private static func droppingTrailingSlash(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// The heading that a fragment names, counted from 0 in the order of
    /// `titles`: the first one whose text, written as GitHub writes a
    /// heading in an address, is the fragment. The same rule as the web
    /// page's (`MarkdownHTML.fragmentTargetScript`), with its numbers for
    /// headings that have the same text (`Foo`, `Foo`, `Foo-1` are `foo`,
    /// `foo-1`, `foo-1-1`). `nil` for a fragment of no heading.
    static func headingIndex(forFragment fragment: String, titles: [String]) -> Int? {
        let wanted = foldingFinalSigma(fragment.lowercased())
        var seen: [String: Int] = [:]
        for (index, title) in titles.enumerated() {
            let base = slug(title)
            var slug = base
            if seen[slug] != nil {
                var count = seen[base] ?? 0
                repeat {
                    count += 1
                    slug = "\(base)-\(count)"
                } while seen[slug] != nil
                seen[base] = count
            }
            seen[slug] = 0
            if slug == wanted { return index }
        }
        return nil
    }

    /// True for the fragment that is the top of the page, as in a browser.
    static func isTopFragment(_ fragment: String) -> Bool {
        fragment.isEmpty || fragment.lowercased() == "top"
    }

    /// The text of a heading as an address has it: small letters, with no
    /// character that is no letter, digit, space, "_" or "-", and a "-"
    /// for each space. The same text as `slugify` of the web page's
    /// script gives (`MarkdownHTML.fragmentTargetScript`): a change of one
    /// is a change of the other.
    static func slug(_ title: String) -> String {
        var text = Array(foldingFinalSigma(title.lowercased()).unicodeScalars)
        // The spaces at the two ends go first, as `trim` takes them.
        while let last = text.last, isScriptSpace(last) { text.removeLast() }
        let start = text.firstIndex { !isScriptSpace($0) } ?? text.endIndex
        var scalars = String.UnicodeScalarView()
        for scalar in text[start...] {
            if isScriptSpace(scalar) {
                scalars.append("-")
                continue
            }
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber:
                scalars.append(scalar)
            default:
                if scalar == "_" || scalar == "-" { scalars.append(scalar) }
            }
        }
        return String(scalars)
    }

    /// A space for the script of the web page (`\\s`, and what `trim`
    /// takes away): not the same set as the system's, which has U+0085
    /// and has no U+FEFF.
    private static func isScriptSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    /// The small sigma at the end of a word is the same letter as the one
    /// inside a word: the script and the system do not agree on which of
    /// the two a large sigma becomes.
    private static func foldingFinalSigma(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{03C2}", with: "\u{03C3}")
    }
}
