import Foundation
import Markdown

nonisolated extension MarkdownAssetResolution {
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

    private static func imageDestinationRange(in markdown: String,
                                              imageRange: NSRange) -> NSRange? {
        guard let range = Range(imageRange, in: markdown) else { return nil }
        var index = range.lowerBound
        guard index < range.upperBound, markdown[index] == "!" else { return nil }
        index = markdown.index(after: index)
        guard index < range.upperBound, markdown[index] == "[" else { return nil }
        index = markdown.index(after: index)

        var labelDepth = 1
        while index < range.upperBound, labelDepth > 0 {
            switch markdown[index] {
            case "\\":
                index = markdown.index(after: index)
                if index < range.upperBound {
                    index = markdown.index(after: index)
                }
            case "[":
                labelDepth += 1
                index = markdown.index(after: index)
            case "]":
                labelDepth -= 1
                index = markdown.index(after: index)
            default:
                index = markdown.index(after: index)
            }
        }
        guard labelDepth == 0,
              index < range.upperBound,
              markdown[index] == "(" else { return nil }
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
