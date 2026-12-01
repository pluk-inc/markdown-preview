//
//  NativeSVGMasks.swift
//  md-preview
//
//  An SVG drawing with masks that the system draws very slowly.
//

import Foundation

/// The system draws an SVG mask as a bitmap of all of the region that the
/// mask says it has. A drawing that a tool exported can give each mask a
/// region of 20000 by 20000 units around a picture of 1272 by 1283, to
/// say "all of it": the system then needs 16 seconds for a picture of
/// any size, where the same drawing with the regions near the picture
/// needs a tenth of a second and has the same pixels.
///
/// So the region of a mask that is much larger than the picture is made
/// the picture and one picture more on each side. The limit: a thing
/// with such a mask that a transform puts more than one picture away from
/// where it is drawn is cut off; a drawing does not do that for a thing
/// that shows.
nonisolated enum NativeSVGMasks {
    /// How many pictures the region of a mask has on each side of the
    /// picture after the change.
    private static let margin = 1.0
    /// A region is changed only when it has more than this many times
    /// the area of the picture: the usual masks are as they were.
    private static let largeArea = 16.0

    /// The bytes of an SVG drawing with the regions of its very large
    /// masks limited. The same bytes for a drawing with no such mask,
    /// with no view box, and for what is no text.
    static func limited(_ data: Data) -> Data {
        guard data.range(of: Data("<mask".utf8)) != nil, var text = String(data: data, encoding: .utf8),
              let box = viewBox(of: text) else { return data }
        var changed = false
        var search = text.startIndex
        while let open = text.range(of: "<mask", range: search..<text.endIndex),
              let close = text.range(of: ">", range: open.upperBound..<text.endIndex) {
            search = close.upperBound
            // "<mask " or "<mask>", not "<masked".
            guard let next = text[open.upperBound...].first, next.isWhitespace || next == ">" || next == "/" else { continue }
            let tag = String(text[open.lowerBound..<close.upperBound])
            // Only a region in the units of the drawing: the other form
            // is a part of the thing that has the mask.
            // With the four numbers of its region written: one that is
            // not there cannot get another value here.
            guard attribute("maskUnits", of: tag) == "userSpaceOnUse",
                  let width = number(attribute("width", of: tag)), let height = number(attribute("height", of: tag)),
                  let x = number(attribute("x", of: tag)), let y = number(attribute("y", of: tag)),
                  width * height > largeArea * box.width * box.height else { continue }
            // The part of its region that is near the picture.
            let left = max(x, box.x - margin * box.width), top = max(y, box.y - margin * box.height)
            let right = min(x + width, box.x + (1 + margin) * box.width)
            let bottom = min(y + height, box.y + (1 + margin) * box.height)
            guard right > left, bottom > top else { continue }
            var fresh = tag
            for (name, value) in [("x", left), ("y", top), ("width", right - left), ("height", bottom - top)] {
                fresh = setting(name, to: value, in: fresh)
            }
            text.replaceSubrange(open.lowerBound..<close.upperBound, with: fresh)
            search = text.index(open.lowerBound, offsetBy: fresh.count)
            changed = true
        }
        return changed ? Data(text.utf8) : data
    }

    private static func viewBox(of text: String) -> (x: Double, y: Double, width: Double, height: Double)? {
        guard let open = text.range(of: "<svg"), let close = text.range(of: ">", range: open.upperBound..<text.endIndex),
              let value = attribute("viewBox", of: String(text[open.lowerBound..<close.upperBound])) else { return nil }
        let parts = value.split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline || $0 == "\t" }).compactMap { Double($0) }
        guard parts.count == 4, parts[2] > 0, parts[3] > 0 else { return nil }
        return (parts[0], parts[1], parts[2], parts[3])
    }

    /// The range of the value of an attribute in a start tag, between
    /// its quotes.
    private static func valueRange(_ name: String, in tag: String) -> Range<String.Index>? {
        var search = tag.startIndex
        while let found = tag.range(of: name + "=", range: search..<tag.endIndex) {
            search = found.upperBound
            // All of the name: "x=" is not the end of "max=".
            guard found.lowerBound > tag.startIndex, tag[tag.index(before: found.lowerBound)].isWhitespace,
                  found.upperBound < tag.endIndex else { continue }
            let quote = tag[found.upperBound]
            guard quote == "\"" || quote == "'" else { continue }
            let start = tag.index(after: found.upperBound)
            guard let end = tag[start...].firstIndex(of: quote) else { return nil }
            return start..<end
        }
        return nil
    }

    private static func attribute(_ name: String, of tag: String) -> String? {
        valueRange(name, in: tag).map { String(tag[$0]) }
    }

    /// A length with no unit, or in "px".
    private static func number(_ value: String?) -> Double? {
        guard var text = value?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasSuffix("px") { text.removeLast(2) }
        return Double(text)
    }

    private static func setting(_ name: String, to value: Double, in tag: String) -> String {
        guard let range = valueRange(name, in: tag) else { return tag }
        var tag = tag
        tag.replaceSubrange(range, with: String(format: "%g", value))
        return tag
    }
}
