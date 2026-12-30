import MDCore
import UIKit

final class SourcePosition: UITextPosition {
    nonisolated let offset: Int
    nonisolated let isUpstream: Bool

    init(_ offset: Int, isUpstream: Bool = false) {
        self.offset = offset
        self.isUpstream = isUpstream
    }

    nonisolated override func isEqual(_ object: Any?) -> Bool { (object as? SourcePosition)?.offset == offset }
    nonisolated override var hash: Int { offset }
}

final class SourceRange: UITextRange {
    nonisolated let from: Int
    nonisolated let to: Int
    nonisolated let endsUpstream: Bool

    init(_ from: Int, _ to: Int, endsUpstream: Bool = false) {
        self.from = min(from, to)
        self.to = max(from, to)
        self.endsUpstream = endsUpstream
    }

    override var start: UITextPosition { SourcePosition(from, isUpstream: isEmpty && endsUpstream) }
    override var end: UITextPosition { SourcePosition(to, isUpstream: endsUpstream) }
    override var isEmpty: Bool { from == to }

    nonisolated override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? SourceRange else { return false }
        return other.from == from && other.to == to
    }

    nonisolated override var hash: Int { from ^ to << 1 }
}

private final class SelectionRect: UITextSelectionRect {
    private let frame: CGRect
    private let isStart: Bool
    private let isEnd: Bool

    init(frame: CGRect, isStart: Bool, isEnd: Bool) {
        self.frame = frame
        self.isStart = isStart
        self.isEnd = isEnd
    }

    override var rect: CGRect { frame }
    override var writingDirection: NSWritingDirection { .natural }
    override var containsStart: Bool { isStart }
    override var containsEnd: Bool { isEnd }
    override var isVertical: Bool { false }
}

struct SourceCopy {
    let revision: Int
    let bytes: UnsafeBufferPointer<UInt8>
    var countedTo = 0
    var units = 0
}

struct LineGoal {
    let offset: Int
    let x: Double
    var step: (from: Int, move: mdcore_move)?
    var isInCore = false
}

struct MarkedText {
    let start: Int
    let length: Int
    let lead: Int
    var selection: NSRange
}

final class PageTokenizer: UITextInputStringTokenizer {
    private weak var page: PageView?

    init(page: PageView) {
        self.page = page
        super.init(textInput: page)
    }

    private static func isForward(_ direction: UITextDirection) -> Bool {
        direction == .storage(.forward) || direction == .layout(.right) || direction == .layout(.down)
    }

    override func rangeEnclosingPosition(_ position: UITextPosition, with granularity: UITextGranularity,
                                         inDirection direction: UITextDirection) -> UITextRange? {
        guard granularity == .line else {
            return super.rangeEnclosingPosition(position, with: granularity, inDirection: direction)
        }
        return page?.lineRange(at: position)
    }

    override func isPosition(_ position: UITextPosition, atBoundary granularity: UITextGranularity,
                             inDirection direction: UITextDirection) -> Bool {
        guard granularity == .line else {
            return super.isPosition(position, atBoundary: granularity, inDirection: direction)
        }
        guard let line = page?.lineRange(at: position) else { return false }
        if position.isEqual(Self.isForward(direction) ? line.end : line.start) { return true }
        return position.isEqual(line.start) && page?.isAfterLineBreak(position) == false
    }

    override func position(from position: UITextPosition, toBoundary granularity: UITextGranularity,
                           inDirection direction: UITextDirection) -> UITextPosition? {
        guard granularity == .line else {
            return super.position(from: position, toBoundary: granularity, inDirection: direction)
        }
        guard let line = page?.lineRange(at: position) else { return nil }
        return Self.isForward(direction) ? line.end : line.start
    }

    override func isPosition(_ position: UITextPosition, withinTextUnit granularity: UITextGranularity,
                             inDirection direction: UITextDirection) -> Bool {
        guard granularity == .line else {
            return super.isPosition(position, withinTextUnit: granularity, inDirection: direction)
        }
        return page?.lineRange(at: position) != nil
    }
}

final class CoreUndoManager: UndoManager {
    weak var page: PageView?

    override var canUndo: Bool { page.map { mdcore_can_undo($0.core) } ?? false }
    override var canRedo: Bool { page.map { mdcore_can_redo($0.core) } ?? false }
    override func undo() { page?.undo() }
    override func redo() { page?.redo() }
}

extension PageView: UITextInput {
    private static let mostSelectionRects = 64

    func withSource<T>(_ body: (UnsafeBufferPointer<UInt8>) -> T) -> T {
        let revision = mdcore_source_revision(core)
        if sourceCopy?.revision != revision {
            var length = 0
            let bytes = UnsafeRawPointer(mdcore_source(core, &length))?.assumingMemoryBound(to: UInt8.self)
            sourceCopy = SourceCopy(revision: revision, bytes: UnsafeBufferPointer(start: bytes, count: bytes == nil ? 0 : length))
        }
        return body(sourceCopy!.bytes)
    }

    private var sourceLength: Int { withSource(\.count) }

    private static func units(_ byte: UInt8) -> Int { byte & 0xc0 == 0x80 ? 0 : byte >= 0xf0 ? 2 : 1 }

    private func offset(_ start: Int, movedBy units: Int) -> Int? {
        withSource { source in
            var at = start, left = abs(units)
            while left > 0 {
                if units > 0 {
                    guard at < source.count else { return nil }
                    left -= Self.units(source[at])
                    at += 1
                    while at < source.count, source[at] & 0xc0 == 0x80 { at += 1 }
                } else {
                    guard at > 0 else { return nil }
                    at -= 1
                    while at > 0, source[at] & 0xc0 == 0x80 { at -= 1 }
                    left -= Self.units(source[at])
                }
            }
            return at
        }
    }

    private func character(from offset: Int, isForward: Bool) -> Int? {
        withSource { source in
            var reach = 32
            while true {
                let from = isForward ? offset : max(0, offset - reach), to = isForward ? min(source.count, offset + reach) : offset
                guard from < to, to <= source.count else { return nil }
                var start = from
                if !isForward { while start < to, start > 0, source[start] & 0xc0 == 0x80 { start += 1 } }
                let text = String(decoding: source[start..<to], as: UTF8.self)
                let length = isForward ? text.prefix(1).utf8.count : text.suffix(1).utf8.count
                if length < (to - start) - 4 || (isForward ? to == source.count : from == 0) { return isForward ? offset + length : offset - length }
                reach *= 4
            }
        }
    }

    func text(in range: UITextRange) -> String? {
        guard let range = range as? SourceRange else { return nil }
        return withSource { source in
            let from = min(range.from, source.count), to = min(range.to, source.count)
            return String(decoding: source[from..<to], as: UTF8.self)
        }
    }

    private func units(before offset: Int) -> Int {
        guard offset > 0 else { return 0 }
        return withSource { source in
            let end = min(offset, source.count)
            var at = sourceCopy!.countedTo, count = sourceCopy!.units
            while at < end { count += Self.units(source[at]); at += 1 }
            while at > end { at -= 1; count -= Self.units(source[at]) }
            sourceCopy!.countedTo = at
            sourceCopy!.units = count
            return count
        }
    }

    var beginningOfDocument: UITextPosition { SourcePosition(0) }
    var endOfDocument: UITextPosition { SourcePosition(sourceLength) }

    func textRange(from: UITextPosition, to: UITextPosition) -> UITextRange? {
        guard let from = from as? SourcePosition, let to = to as? SourcePosition else { return nil }
        return SourceRange(from.offset, to.offset, endsUpstream: (from.offset > to.offset ? from : to).isUpstream)
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let position = position as? SourcePosition else { return nil }
        return offset == 0 ? position : self.offset(position.offset, movedBy: offset).map { SourcePosition($0) }
    }

    func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        switch direction {
        case .left, .right:
            guard var at = (position as? SourcePosition)?.offset else { return nil }
            for _ in 0..<offset {
                guard let next = character(from: at, isForward: direction == .right) else { return nil }
                at = next
            }
            return offset == 0 ? position : SourcePosition(at)
        case .up, .down:
            guard let position = position as? SourcePosition else { return nil }
            var at = position.offset, isUpstream = position.isUpstream
            let goal = lineGoal?.offset == at ? lineGoal : nil
            var x = goal?.x ?? (lineGoal?.step?.from == at ? lineGoal!.x : -1)
            let move = direction == .up ? MDCORE_MOVE_UP : MDCORE_MOVE_DOWN
            for _ in 0..<offset {
                let next = mdcore_source_move(core, at, move, &x, &isUpstream)
                guard next >= 0 else { return direction == .up ? beginningOfDocument : endOfDocument }
                at = next
            }
            let isStep = offset == 1 && goal?.isInCore != false
            lineGoal = LineGoal(offset: at, x: x, step: isStep ? (position.offset, move) : nil)
            return SourcePosition(at, isUpstream: isUpstream)
        @unknown default: return nil
        }
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        guard let a = (position as? SourcePosition)?.offset, let b = (other as? SourcePosition)?.offset else { return .orderedSame }
        return a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame
    }

    func offset(from: UITextPosition, to: UITextPosition) -> Int {
        guard let from = (from as? SourcePosition)?.offset, let to = (to as? SourcePosition)?.offset else { return 0 }
        return units(before: to) - units(before: from)
    }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        direction == .left || direction == .up ? range.start : range.end
    }

    func characterRange(byExtending position: UITextPosition, in direction: UITextLayoutDirection) -> UITextRange? {
        guard let end = self.position(from: position, in: direction, offset: 1) else { return nil }
        return textRange(from: position, to: end)
    }

    func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection { .natural }

    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}

    private func sourceRects(_ from: Int, _ to: Int) -> [CGRect] {
        var rects = [mdcore_rect](repeating: mdcore_rect(), count: 32)
        var count = mdcore_source_rects(core, from, to, &rects, rects.count)
        if count > rects.count {
            rects = [mdcore_rect](repeating: mdcore_rect(), count: count)
            count = min(mdcore_source_rects(core, from, to, &rects, count), count)
        }
        return rects[..<max(count, 0)].map { CGRect(x: $0.x + pageX, y: $0.y, width: $0.width, height: $0.height) }
    }

    func firstRect(for range: UITextRange) -> CGRect {
        guard let range = range as? SourceRange else { return .zero }
        return sourceRects(range.from, range.to).first ?? caretRect(for: range.start)
    }

    func caretRect(for position: UITextPosition) -> CGRect {
        guard let position = position as? SourcePosition else { return .zero }
        let offset = position.offset
        if position.isUpstream, let before = self.offset(offset, movedBy: -1), let line = sourceRects(before, offset).last {
            return CGRect(x: line.maxX - 1, y: line.minY, width: 2, height: line.height)
        }
        var x = 0.0, y = 0.0, height = 0.0
        if offset == mdcore_caret_offset(core), mdcore_caret_rect(core, &x, &y, &height) {
            return CGRect(x: x + pageX - 1, y: y, width: 2, height: height)
        }
        guard let rect = sourceRects(offset, offset).first else { return .zero }
        return CGRect(x: rect.minX - 1, y: rect.minY, width: 2, height: rect.height)
    }

    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
        guard let range = range as? SourceRange, !range.isEmpty else { return [] }
        var rects = sourceRects(range.from, range.to).filter { $0.width > 0 }
        if rects.count > Self.mostSelectionRects {
            let between = Self.mostSelectionRects / 2..<rects.count - Self.mostSelectionRects / 2
            rects.replaceSubrange(between, with: [rects[between].reduce(CGRect.null) { $0.union($1) }])
        }
        return rects.enumerated().map { index, rect in
            SelectionRect(frame: rect, isStart: index == 0, isEnd: index == rects.count - 1)
        }
    }

    fileprivate func lineRange(at position: UITextPosition) -> SourceRange? {
        guard let position = position as? SourcePosition else { return nil }
        var startSide = position.isUpstream, endSide = position.isUpstream
        let start = mdcore_source_move(core, position.offset, MDCORE_MOVE_LINE_START, nil, &startSide)
        let end = mdcore_source_move(core, position.offset, MDCORE_MOVE_LINE_END, nil, &endSide)
        return start >= 0 && end >= start ? SourceRange(start, end, endsUpstream: endSide) : nil
    }

    fileprivate func isAfterLineBreak(_ position: UITextPosition) -> Bool {
        guard let offset = (position as? SourcePosition)?.offset, offset > 0 else { return true }
        return withSource { offset <= $0.count && $0[offset - 1] == 0x0a }
    }

    func closestPosition(to point: CGPoint) -> UITextPosition? {
        var isUpstream = false
        let offset = mdcore_source_at(core, point.x - pageX, point.y, &isUpstream)
        return offset >= 0 ? SourcePosition(offset, isUpstream: isUpstream) : nil
    }

    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
        guard let range = range as? SourceRange, let position = closestPosition(to: point) as? SourcePosition else { return nil }
        let offset = min(max(position.offset, range.from), range.to)
        return offset == position.offset ? position : SourcePosition(offset)
    }

    func characterRange(at point: CGPoint) -> UITextRange? {
        guard let start = closestPosition(to: point), let end = position(from: start, in: .right, offset: 1) else { return nil }
        return textRange(from: start, to: end)
    }

    var selectedTextRange: UITextRange? {
        get {
            if let characterToDelete { return characterToDelete }
            if let marked = markedText,
               let start = offset(marked.start, movedBy: marked.selection.location),
               let end = offset(start, movedBy: marked.selection.length) {
                return SourceRange(start, end)
            }
            var from = 0, to = 0
            return mdcore_selection_range(core, &from, &to) ? SourceRange(from, to) : nil
        }
        set {
            guard let range = newValue as? SourceRange else { return }
            if let marked = markedText, range.from >= marked.start, range.to <= marked.start + marked.length {
                let before = units(before: marked.start), location = units(before: range.from)
                markedText?.selection = NSRange(location: location - before, length: units(before: range.to) - location)
                caretDidMove()
                return
            }
            markedText = nil
            characterToDelete = nil
            if isCharacterBeforeCaret(range) {
                characterToDelete = range
                DispatchQueue.main.async { [weak self] in
                    guard let self, let range = characterToDelete else { return }
                    characterToDelete = nil
                    setSelection(range)
                }
            } else {
                setSelection(range)
            }
        }
    }

    private func isCharacterBeforeCaret(_ range: SourceRange) -> Bool {
        !range.isEmpty && !mdcore_has_selection(core) && range.to == mdcore_caret_offset(core) && text(in: range)?.count == 1
    }

    private func setSelection(_ range: SourceRange) {
        changeSelection {
            if range.isEmpty, let goal = lineGoal, goal.offset == range.from, let step = goal.step,
               step.from == mdcore_caret_offset(core), !mdcore_has_selection(core), mdcore_caret_move(core, step.move, false) {
                lineGoal = LineGoal(offset: mdcore_caret_offset(core), x: goal.x, isInCore: true)
                return
            }
            if lineGoal?.offset != range.from, lineGoal?.offset != range.to { lineGoal = nil }
            let from = range.isEmpty && !range.endsUpstream ? shownOffset(range.from) : range.from
            mdcore_select_range(core, from, range.isEmpty ? from : range.to, range.endsUpstream)
        }
        caretDidMove()
    }

    private func shownOffset(_ offset: Int) -> Int {
        guard let rect = sourceRects(offset, offset).first else { return offset }
        let shown = mdcore_source_at(core, rect.minX - pageX, rect.midY, nil)
        return shown >= 0 ? shown : offset
    }

    var hasText: Bool { sourceLength > 0 }

    func insertText(_ text: String) {
        edit {
            if markedText == nil, text == "\n" {
                mdcore_insert_break(core)
            } else if markedText == nil, text == "\t" {
                mdcore_indent(core, false)
            } else {
                if markedText != nil, text.contains(where: \.isNewline) { put("", composing: false) }
                put(text, composing: false)
            }
        }
    }

    func deleteBackward() {
        editUnmarked { mdcore_delete(core, MDCORE_MOVE_LEFT) }
    }

    func replace(_ range: UITextRange, withText text: String) {
        guard let range = range as? SourceRange else { return }
        editUnmarked {
            withBytes(text) { mdcore_replace_text(core, range.from, range.to, $0, $1) }
        }
    }

    var markedTextRange: UITextRange? {
        markedText.map { SourceRange($0.start, $0.start + $0.length) }
    }

    func setMarkedText(_ text: String?, selectedRange: NSRange) {
        let text = (text ?? "").replacing(/[\r\n]/.matchingSemantics(.unicodeScalar), with: " ")
        edit {
            let placed = put(text, composing: true)
            markedText = placed.flatMap { text.isEmpty ? nil : MarkedText(start: $0.start, length: text.utf8.count, lead: $0.lead, selection: selectedRange) }
        }
    }

    func unmarkText() {
        guard markedText != nil, let range = selectedTextRange as? SourceRange else { return }
        markedText = nil
        if !range.isEmpty || range.from != mdcore_caret_offset(core) {
            mdcore_select_range(core, range.from, range.to, false)
        }
        caretDidMove()
    }

    @discardableResult
    private func put(_ text: String, composing: Bool) -> (start: Int, lead: Int)? {
        let marked = markedText
        markedText = nil
        var start = marked?.start ?? mdcore_caret_offset(core)
        let end = start + (marked?.length ?? 0)
        guard start >= 0 else { return nil }
        if text.isEmpty { start -= marked?.lead ?? 0 }
        let applied = withBytes(text) { bytes, count in
            if marked != nil {
                mdcore_replace_text(core, start, end, bytes, count)
                return true
            }
            guard count > 0 else { return !composing || !mdcore_has_selection(core) || mdcore_delete(core, MDCORE_MOVE_LEFT) }
            return composing ? mdcore_insert_marked(core, bytes, count) : mdcore_insert(core, bytes, count)
        }
        guard applied else { return nil }
        let placed = mdcore_caret_offset(core) - text.utf8.count
        return (placed, marked?.lead ?? max(placed - start, 0))
    }

    @discardableResult
    private func withBytes<T>(_ text: String, _ body: (UnsafePointer<CChar>?, Int) -> T) -> T {
        var text = text
        return text.withUTF8 { utf8 in
            utf8.withMemoryRebound(to: CChar.self) { body($0.baseAddress, $0.count) }
        }
    }

    private func edit(_ change: () -> Void) {
        guard isEditing, !isLocked else { return }
        characterToDelete = nil
        lineGoal = nil
        let revision = mdcore_source_revision(core)
        inputDelegate?.textWillChange(self)
        change()
        inputDelegate?.textDidChange(self)
        if mdcore_source_revision(core) != revision { sourceDidChange?() }
        caretDidMove()
    }

    private func editUnmarked(_ change: () -> Void) {
        edit {
            unmarkText()
            change()
        }
    }

    private func editSelection(_ change: () -> Void) {
        changeSelection { editUnmarked(change) }
    }

    var formatting: mdcore_formatting {
        var state = mdcore_formatting()
        _ = mdcore_format_state(core, &state)
        return state
    }

    @discardableResult
    func format(_ change: (UnsafeMutableRawPointer) -> Bool) -> Bool {
        var changed = false
        editSelection { changed = change(core) }
        return changed
    }

    func insertTable() {
        format { core in
            withBytes(String(localized: "Column \(1)")) { first, firstCount in
                withBytes(String(localized: "Column \(2)")) { mdcore_insert_table(core, first, firstCount, $0, $1) }
            }
        }
    }

    var linkSelection: (text: String, range: SourceRange)? {
        var from = 0, to = 0, length = 0
        let bytes = mdcore_link_selection(core, true, &from, &to, &length)
        guard from >= 0 else { return nil }
        let text = String(decoding: UnsafeRawBufferPointer(start: bytes, count: bytes == nil ? 0 : length), as: UTF8.self)
        return (text, SourceRange(from, to))
    }

    func insertLink(text: String, target: String, in range: SourceRange) -> Bool {
        format { core in
            withBytes(text) { text, textCount in
                withBytes(target) { mdcore_format_link(core, text, textCount, $0, $1, range.from, range.to) }
            }
        }
    }

    func undo() { format { mdcore_undo($0) } }
    func redo() { format { mdcore_redo($0) } }

    override var undoManager: UndoManager? { isEditing ? coreUndoManager : super.undoManager }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(cut(_:)), #selector(paste(_:)), #selector(select(_:)): guard isEditing else { return false }
        default: break
        }
        switch action {
        case #selector(copy(_:)), #selector(cut(_:)): return mdcore_has_selection(core)
        case #selector(paste(_:)): return UIPasteboard.general.hasStrings
        case #selector(select(_:)): return hasText && !mdcore_has_selection(core)
        case #selector(selectAll(_:)): return hasText && (selectedTextRange as? SourceRange)?.isEqual(SourceRange(0, sourceLength)) != true
        default: return super.canPerformAction(action, withSender: sender)
        }
    }

    override func copy(_ sender: Any?) {
        var length = 0
        guard let bytes = isEditing ? mdcore_selection_source(core, &length) : mdcore_selection_reader_copy(core, &length), length > 0 else { return }
        UIPasteboard.general.string = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    override func cut(_ sender: Any?) {
        editSelection {
            var length = 0
            guard mdcore_delete(core, MDCORE_MOVE_LEFT), let bytes = mdcore_deleted_text(core, &length), length > 0 else { return }
            UIPasteboard.general.string = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
        }
    }

    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        editSelection {
            withBytes(text) { mdcore_paste(core, $0, $1) }
        }
    }

    override func select(_ sender: Any?) {
        guard let caret = selectedTextRange?.start,
              let word = tokenizer.rangeEnclosingPosition(caret, with: .word, inDirection: .storage(.backward))
                ?? tokenizer.rangeEnclosingPosition(caret, with: .word, inDirection: .storage(.forward)) else { return }
        changeSelection { selectedTextRange = word }
    }

    override func selectAll(_ sender: Any?) {
        changeSelection {
            unmarkText()
            mdcore_select_all(core)
            caretDidMove()
        }
    }

    func changeSelection(_ change: () -> Void) {
        inputDelegate?.selectionWillChange(self)
        change()
        inputDelegate?.selectionDidChange(self)
    }
}
