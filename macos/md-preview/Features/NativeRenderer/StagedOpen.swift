import Foundation

/// A large document opens in two steps: its first part shows at once, and a
/// thread of its own parses all of it after that. So the first page of a
/// document of 50 MB is there as fast as the one of a small document: the
/// main thread does not wait for the parse before the first page shows.
/// It waits for the rest of it at the first thing that needs all of the
/// document (a key, a click, a save).
nonisolated enum StagedOpen {
    /// A document of this many bytes or more opens in two steps. The
    /// parse of 4 MB holds the main thread for 16 to 45 ms; below that a
    /// document opens in one step, which shows the page as it is. The
    /// first part alone can read differently for a moment: a link whose
    /// definition is at the end of the document is plain text until all
    /// of it is parsed.
    static let minimumSize = 4 * 1024 * 1024
    /// The size of the first part: many screens of text, parsed in about
    /// a millisecond.
    static let firstPartSize = 256 * 1024
    /// How far after that size the end of a paragraph is looked for.
    static let searchSize = 64 * 1024

    /// Where the first part of a document ends, or nil for a document that
    /// opens in one step. At the start of a line, so in no character, and
    /// after an empty line when one is near: then no paragraph is cut. The
    /// sizes are parameters for the tests; the app calls it with none.
    static func firstPartEnd(_ utf8: UnsafeBufferPointer<UInt8>,
                             minimumSize: Int = minimumSize,
                             firstPartSize: Int = firstPartSize,
                             searchSize: Int = searchSize) -> Int? {
        // The second condition is for a caller with other sizes.
        guard utf8.count >= minimumSize, utf8.count > firstPartSize, firstPartSize > 0 else { return nil }
        let newline = UInt8(ascii: "\n"), carriageReturn = UInt8(ascii: "\r")
        let limit = min(firstPartSize + searchSize, utf8.count)
        var lineStart: Int?
        var at = firstPartSize
        while at < limit {
            if utf8[at] == newline {
                // After an empty line, with line ends of one byte or of
                // two: the next block starts here.
                let empty = utf8[at - 1] == newline
                    || (at >= 2 && utf8[at - 1] == carriageReturn && utf8[at - 2] == newline)
                if empty, at + 1 < utf8.count { return at + 1 }
                if lineStart == nil { lineStart = at + 1 }
            }
            at += 1
        }
        guard let lineStart, lineStart < utf8.count else { return nil }
        return lineStart
    }
}
