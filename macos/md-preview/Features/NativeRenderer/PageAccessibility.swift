//
//  PageAccessibility.swift
//  md-preview
//
//  What an accessibility client (VoiceOver) reads on the native page: in
//  Read mode a tree of elements made from the core's description of the
//  document (`mdcore_blocks` and the calls after it in `mdcore.h`), in
//  Edit Mode a text area of the source (`SourceAccessibility`).
//

import AppKit
import MDCore

/// The elements of the native page. Nothing is made before a client asks
/// the page for its children; then the tree stays until the document
/// changes, and is made again when a client asks next. A block's element
/// stays the same object through a change that keeps its kind and its
/// place in the source (a task that is checked), so the client's cursor
/// stays on it.
@MainActor
final class PageAccessibility: NSObject, NSAccessibilityCustomRotorItemSearchDelegate {
    fileprivate unowned let view: NativeRendererView
    /// The view of the page: the parent of the top elements, and the space
    /// of the core's rectangles (its bounds start at the top of the page).
    fileprivate unowned let page: NSView

    init(view: NativeRendererView, page: NSView) {
        self.view = view
        self.page = page
    }

    private var ctx: UnsafeMutableRawPointer? { view.ctx }

    private var documentRevision = -1
    private var top: [PageElement] = []
    /// The element that reads each block, by its number (nil for a block
    /// with none: a rule, a block in a closed alert).
    private var byBlock: [PageElement?] = []
    /// The elements that each rotor goes through, in the order of the page.
    private var rotorItems: [NSAccessibilityCustomRotor.RotorType: [PageElement]] = [:]
    private var frameRevision = -1
    private var frames: [mdcore_frame] = []
    private var changePosted = false
    /// The revision of the document that the last notice was for: a
    /// query that makes the tree again does not take a notice from a
    /// change that came before it.
    private var noticeRevision = -1

    /// The top elements, made again when the document changed.
    var children: [PageElement] {
        update()
        return top
    }

    /// After each new layout (`updatePageArea`, also after each key): a
    /// client that asked before hears that the document changed, once in
    /// a turn of the run loop. The tree is made again when it asks.
    func noteChanges() {
        let revision = mdcore_document_revision(ctx)
        guard documentRevision >= 0, !changePosted, NSWorkspace.shared.isVoiceOverEnabled,
              revision != noticeRevision else { return }
        noticeRevision = revision
        changePosted = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            changePosted = false
            NSAccessibility.post(element: page, notification: .layoutChanged)
        }
    }

    fileprivate func update() {
        let revision = mdcore_document_revision(ctx)
        guard revision != documentRevision else { return }
        // The first tree: the client knows the document as it is now.
        if documentRevision < 0 { noticeRevision = revision }
        documentRevision = revision
        rebuild()
    }

    // MARK: The tree

    private typealias Key = ElementKey

    /// The elements of the tree before, while it is made again.
    private var reusable: [Key: PageElement] = [:]

    private func element(
        _ key: Key, _ role: NSAccessibility.Role, block: Int, as kind: PageElement.Type = PageElement.self
    ) -> PageElement {
        let kept = reusable.removeValue(forKey: key)
        // One of another kind (a task that is a paragraph now) is not in
        // the tree any more: a press on it does nothing.
        if let kept, type(of: kept) != kind { kept.retired = true }
        let made = if let kept, type(of: kept) == kind { kept } else { kind.init() }
        made.reset(tree: self, role: role, block: block)
        made.key = key
        return made
    }

    private func rebuild() {
        let infos = coreArray(mdcore_block_info(), count: mdcore_block_count(ctx)) { mdcore_blocks(ctx, 0, $0, $1) }
        // The cells of a row are made again when a client asks: the old
        // ones are in the tree no more.
        func retire(_ elements: [PageElement]) {
            for element in elements {
                element.retired = true
                retire(element.kids)
            }
        }
        func collect(_ elements: [PageElement]) {
            for element in elements {
                if let key = element.key { reusable[key] = element }
                if element is RowElement { retire(element.kids) } else { collect(element.kids) }
            }
        }
        collect(top)
        // The elements that the document has no more.
        defer {
            for element in reusable.values { element.retired = true }
            reusable = [:]
        }

        var roots: [PageElement] = []
        // The containers that the block before is in, from the outer one.
        var open: [PageElement] = []
        func add(_ child: PageElement) {
            if let parent = open.last {
                parent.append(child)
            } else {
                child.parentElement = nil
                roots.append(child)
            }
        }

        byBlock = Array(repeating: nil, count: infos.count)
        rotorItems = [:]
        // The block before on the page, also one with no element (a rule).
        var last: mdcore_block_info?
        for (index, info) in infos.enumerated() {
            // A block in a closed alert is not on the page, and has no
            // element, as for a reader who sees it.
            if info.hidden { continue }
            defer { last = info }
            let depth = Int(info.depth), keeps = max(depth - Int(info.opens), 0)
            if open.count > keeps { open.removeLast(open.count - keeps) }
            let start = Int(info.source_start)
            for level in open.count..<depth {
                let made: PageElement
                switch Self.nestKind(info.nest, level) {
                case 2:
                    // An item goes into the list right before it at its
                    // level, when one of the same kind is there and the
                    // block before is in an item at this level (no rule
                    // between them).
                    let ordered = level < Self.nestMost && (info.ordered >> UInt32(level)) & 1 == 1
                    let before = open.isEmpty ? roots.last : open.last?.kids.last
                    let inItem = last.map { Int($0.depth) > level && Self.nestKind($0.nest, level) == 2 } ?? false
                    let list: PageElement
                    let starts = level < Self.nestMost && (info.lists >> UInt32(level)) & 1 == 1
                    if !starts, inItem, let before, before.role == .list, before.ordered == ordered {
                        list = before
                    } else {
                        list = element(Key(kind: .list, start: start, extra: level), .list, block: index)
                        list.ordered = ordered
                        add(list)
                    }
                    made = element(Key(kind: .item, start: start, extra: level), .group, block: index)
                    list.append(made)
                case 3, 4:
                    // An alert, or a "<details>" of raw HTML: named by its
                    // title, which is its first block and has no element of
                    // its own.
                    let folds = info.fold != Int32(MDCORE_FOLD_NONE.rawValue)
                    made = element(Key(kind: .alert, start: start, extra: level), .group, block: index,
                                   as: folds ? FoldElement.self : PageElement.self)
                    // Its own title has the words of its pictures and
                    // formulas; the kind's title is the name.
                    made.label = info.text_len > 0 ? spokenText(of: index, cell: 0).string : name(of: info)
                    // The links of its title are its first children, also
                    // when it is closed.
                    made.hasItems = info.text_len > 0 && info.has_items
                    (made as? FoldElement)?.expanded = info.fold == Int32(MDCORE_FOLD_OPEN.rawValue)
                    add(made)
                default:
                    made = element(Key(kind: .quote, start: start, extra: level), .group, block: index)
                    made.roleDescription = NSLocalizedString(
                        "quote", comment: "VoiceOver: the kind of a quote on the native page, as it says the kind of a heading or a list"
                    )
                    add(made)
                }
                open.append(made)
            }
            if info.marker == Int32(MDCORE_MARKER_ALERT.rawValue) {
                byBlock[index] = open.last
            } else if let made = blockElement(index, info) {
                // A task whose text is a heading or a table: its check box
                // comes before the heading or the table.
                // The links of the text are the heading's or the table's.
                if Self.isTask(info), made.role != .checkBox {
                    let task = taskElement(Key(kind: .block, start: start, extra: -1), index, info)
                    task.hasItems = false
                    add(task)
                }
                add(made)
                byBlock[index] = made.role == .group && made.kids.first?.key?.kind == .lines ? made.kids[0] : made
            }
        }
        top = roots
    }

    /// The levels of containers that `mdcore_block_info.nest` has
    /// (`NEST_MOST` of the core): a deeper one reads as a quote.
    private static let nestMost = 21

    /// The kind of the container of a block at a level, as
    /// `mdcore_block_info.nest` has it (3 bits a level): 1 quote, 2 list
    /// item, 3 alert, 4 `<details>`, 5 `<blockquote>`.
    private static func nestKind(_ nest: UInt64, _ level: Int) -> UInt64 {
        level < nestMost ? (nest >> UInt64(3 * level)) & 7 : 1
    }

    /// The element of one block, or nil for one that says nothing.
    private func blockElement(_ index: Int, _ info: mdcore_block_info) -> PageElement? {
        let key = Key(kind: .block, start: Int(info.source_start), extra: Int(info.kind))
        switch UInt32(info.kind) {
        case MDCORE_KIND_RULE.rawValue:
            return nil
        case MDCORE_KIND_HEADING.rawValue:
            let heading = element(key, PageElement.headingRole, block: index)
            heading.level = Int(info.level)
            // Now: the rotor of headings searches the titles.
            heading.label = spokenText(of: index, cell: 0).string
            heading.hasItems = info.has_items
            return heading
        case MDCORE_KIND_CODE.rawValue:
            // A group named by its language, with the code in it, as
            // text that a client reads by line.
            let code = element(key, .group, block: index)
            code.roleDescription = NSLocalizedString("Code", comment: "VoiceOver: the kind of a code block on the native page")
            code.label = name(of: info)
            let lines = element(Key(kind: .lines, start: Int(info.source_start)), .staticText, block: index)
            lines.reads = true
            lines.hasItems = info.has_items
            code.append(lines)
            return code
        case MDCORE_KIND_TABLE.rawValue:
            // Its rows; their cells are made when a client asks.
            let table = element(key, .table, block: index, as: TableElement.self)
            table.columns = Int(info.columns)
            for row in 0..<Int(info.rows) {
                let line = element(Key(kind: .row, start: Int(info.source_start), extra: row), .row, block: index, as: RowElement.self)
                line.row = row
                line.columns = table.columns
                (line as? RowElement)?.cellsHaveItems = info.has_items
                table.append(line)
            }
            return table
        case MDCORE_KIND_FIGURE.rawValue:
            // Named by its language ("mermaid").
            let figure = element(key, .image, block: index)
            figure.roleDescription = NSLocalizedString(
                "diagram", comment: "VoiceOver: the kind of a diagram on the native page, said after its type, as it says the kind of a heading"
            )
            figure.label = name(of: info)
            return figure
        case MDCORE_KIND_FORMULA.rawValue where !Self.isTask(info):
            // Its label is its LaTeX: the words of its text.
            let formula = element(key, .image, block: index)
            formula.roleDescription = NSLocalizedString(
                "math", comment: "VoiceOver: the kind of a formula on the native page, said after its LaTeX source, as it says the kind of a heading"
            )
            formula.labelIsText = true
            return formula
        default:
            // A task of one formula is a task too: its label has the
            // formula's words.
            guard Self.isTask(info) else {
                let paragraph = element(key, .staticText, block: index)
                paragraph.reads = true
                paragraph.hasItems = info.has_items
                return paragraph
            }
            return taskElement(key, index, info)
        }
    }

    /// The check box of a task, named by its text.
    private func taskElement(_ key: Key, _ index: Int, _ info: mdcore_block_info) -> PageElement {
        let task = element(key, .checkBox, block: index, as: TaskElement.self)
        task.checked = info.marker == Int32(MDCORE_MARKER_TASK_DONE.rawValue)
        task.labelIsText = true
        task.hasItems = info.has_items
        (task as? TaskElement)?.line = Int(info.line)
        return task
    }

    /// The language of code, or the title of an alert, as the page shows it.
    private static func isTask(_ info: mdcore_block_info) -> Bool {
        info.marker == Int32(MDCORE_MARKER_TASK_OPEN.rawValue) || info.marker == Int32(MDCORE_MARKER_TASK_DONE.rawValue)
    }

    private func name(of info: mdcore_block_info) -> String {
        withUnsafeBytes(of: info.name) { bytes in
            String(decoding: bytes.prefix(max(0, min(Int(info.name_len), bytes.count))), as: UTF8.self)
        }
    }

    /// The text of a block or of a cell as a client hears it.
    fileprivate func spokenText(of block: Int, cell: Int) -> SpokenText {
        // The rest of a large document can come in on another thread
        // between the two calls: the text and its items are of one
        // revision, or read again.
        var bytes: [UInt8] = []
        var items: [mdcore_inline] = []
        for _ in 0..<4 {
            let revision = mdcore_document_revision(ctx)
            var length = 0
            guard let pointer = mdcore_block_text(ctx, block, cell, &length) else { return SpokenText(bytes: [], swaps: []) }
            bytes = Array(UnsafeRawBufferPointer(start: pointer, count: length))
            items = coreArray(mdcore_inline(), count: 16) { mdcore_block_inlines(ctx, block, cell, $0, $1) }
            if mdcore_document_revision(ctx) == revision { break }
        }
        var swaps: [(from: Int, to: Int, words: String)] = []
        for item in items where item.kind == Int32(MDCORE_INLINE_IMAGE.rawValue) || item.kind == Int32(MDCORE_INLINE_FORMULA.rawValue) {
            let image = item.kind == Int32(MDCORE_INLINE_IMAGE.rawValue)
            swaps.append((item.from, item.to, image ? imageWords(item) : utf8String(item.target, item.target_len)))
        }
        return SpokenText(bytes: bytes, swaps: swaps.sorted { $0.from < $1.from })
    }

    /// The words of an image: its alternative text, or the name of its
    /// file for one with none.
    private func imageWords(_ item: mdcore_inline) -> String {
        let alt = utf8String(item.label, item.label_len)
        guard alt.isEmpty else { return alt }
        let address = utf8String(item.target, item.target_len) as NSString
        return (address.lastPathComponent as NSString).deletingPathExtension
    }

    /// The links, references to footnotes, and images in the text of an
    /// element, in their order: its children.
    fileprivate func inlineElements(of block: Int, cell: Int) -> [PageElement] {
        let items = coreArray(mdcore_inline(), count: 16) { mdcore_block_inlines(ctx, block, cell, $0, $1) }
        var made: [InlineElement] = []
        // The links by their number: the core gives one item for each
        // part of a link with another style.
        var links: [Int: LinkElement] = [:]
        for item in items {
            switch UInt32(item.kind) {
            case MDCORE_INLINE_LINK.rawValue:
                if let link = links[item.number] {
                    link.to = item.to
                    continue
                }
                let link = LinkElement()
                link.reset(tree: self, role: .link, block: block)
                link.target = utf8String(item.target, item.target_len)
                links[item.number] = link
                made.append(link)
            case MDCORE_INLINE_NOTE.rawValue:
                let note = LinkElement()
                note.reset(tree: self, role: .link, block: block)
                note.note = item.number
                note.label = String(
                    format: NSLocalizedString("Footnote %d", comment: "Footnote accessibility label"), item.number
                )
                made.append(note)
            case MDCORE_INLINE_IMAGE.rawValue:
                let image = InlineElement()
                image.reset(tree: self, role: .image, block: block)
                image.label = imageWords(item)
                made.append(image)
            default:
                // A formula is its words in the text.
                continue
            }
            made[made.count - 1].cell = cell
            made[made.count - 1].from = item.from
            made[made.count - 1].to = item.to
        }
        for element in made { element.madeAt = documentRevision }
        return made
    }

    /// The document is the one of a revision: an element of a link from
    /// before a change has another place and number now.
    fileprivate func isCurrent(_ revision: Int) -> Bool {
        update()
        return revision == documentRevision
    }

    /// The cells of a row of a table, each with its text.
    fileprivate func cells(block: Int, start: Int, row index: Int, columns: Int, hasItems: Bool) -> [PageElement] {
        (0..<columns).map { column in
            let number = index * columns + column
            let cell = element(Key(kind: .cell, start: start, extra: number), .cell, block: block, as: CellElement.self)
            cell.row = index
            (cell as? CellElement)?.column = column
            cell.cell = number
            let text = element(Key(kind: .cellText, start: start, extra: number), .staticText, block: block)
            text.cell = number
            text.reads = true
            text.hasItems = hasItems
            cell.append(text)
            return cell
        }
    }

    /// The text of a footnote, for the help of a reference to it.
    fileprivate func noteText(_ number: Int) -> String? {
        var length = 0
        let text = utf8String(mdcore_note_text(ctx, number, &length), length)
        return text.isEmpty ? nil : text
    }

    // MARK: Places

    fileprivate var layoutRevision: Int { mdcore_layout_revision(ctx) }

    /// The frame of a block in the space of the page.
    fileprivate func pageFrame(of block: Int) -> NSRect {
        let revision = layoutRevision
        if revision != frameRevision || frames.count != byBlock.count {
            frameRevision = revision
            frames = [mdcore_frame](repeating: mdcore_frame(), count: byBlock.count)
            let count = frames.count
            // A block past what it wrote keeps an empty frame.
            _ = frames.withUnsafeMutableBufferPointer { mdcore_block_frames(ctx, 0, $0.baseAddress, count) }
        }
        return frames.indices.contains(block) ? frames[block].rect : .zero
    }

    /// The frame of a cell in the space of the page.
    fileprivate func pageFrame(of block: Int, cell: Int) -> NSRect {
        var frame = mdcore_frame()
        return mdcore_block_frame(ctx, block, cell, &frame) ? frame.rect : pageFrame(of: block)
    }

    /// A rectangle of the page on the screen.
    fileprivate func screenRect(_ rect: NSRect) -> NSRect { page.screenRect(rect) }

    /// The frame on the screen of a range of the text of a block: nil for
    /// a block with no layout.
    fileprivate func screenFrame(of block: Int, cell: Int, from: Int, to: Int) -> NSRect? {
        let rects = pageRects(of: block, cell: cell, from: from, to: to)
        guard let first = rects.first else { return nil }
        return screenRect(rects.dropFirst().reduce(first) { $0.union($1) })
    }

    /// A point of the screen on the page.
    fileprivate func pagePoint(fromScreen point: NSPoint) -> NSPoint? { page.pagePoint(fromScreen: point) }

    /// The link or the image in the text of an element at a point of the
    /// page, by its rectangles: the core's place is the caret nearest to
    /// the point, also below a line. A note first, as a click finds it:
    /// the link around a note has its rectangle too.
    private func inline(of element: PageElement, at point: NSPoint) -> PageElement? {
        let hit = element.inlineKids.compactMap { $0 as? InlineElement }.filter { kid in
            pageRects(of: kid.block, cell: kid.coreCell, from: kid.from, to: kid.to).contains { $0.contains(point) }
        }
        return hit.first { ($0 as? LinkElement)?.note ?? 0 > 0 } ?? hit.first
    }

    /// The rectangles of the lines of a range of the text of a block, in
    /// the space of the page: none for a block with no layout.
    fileprivate func pageRects(of block: Int, cell: Int, from: Int, to: Int) -> [NSRect] {
        coreArray(mdcore_rect(), count: 16) { mdcore_block_range_rects(ctx, block, cell, from, to, $0, $1) }.map(\.rect)
    }

    /// The first byte of each line of the text of a block: none with no
    /// layout.
    fileprivate func lineStarts(of block: Int, cell: Int) -> [Int] {
        coreArray(0, count: 16) { mdcore_block_line_starts(ctx, block, cell, $0, $1) }
    }

    /// The block, cell, and byte of the text at a point of the page.
    fileprivate func place(at point: NSPoint) -> (block: Int, cell: Int, byte: Int)? {
        var block = 0, cell = 0, byte = 0
        guard mdcore_place_at(ctx, point.x, point.y, &block, &cell, &byte) else { return nil }
        return (block, cell, byte)
    }

    /// The element under a point of the screen.
    func element(atScreen point: NSPoint) -> PageElement? {
        update()
        guard let inPage = pagePoint(fromScreen: point), let place = place(at: inPage),
              byBlock.indices.contains(place.block), let element = byBlock[place.block] else { return nil }
        // A link or an image in the text.
        if element.hasItems, let inline = inline(of: element, at: inPage) { return inline }
        // A table: the text of the cell, or a link in it.
        guard let table = element as? TableElement, table.columns > 0,
              let row = table.kids[safe: place.cell / table.columns] as? RowElement,
              let text = row.cells[safe: place.cell % table.columns]?.kids.first else { return element }
        return inline(of: text, at: inPage) ?? text
    }

    // MARK: Rotors

    lazy var rotors: [NSAccessibilityCustomRotor] = [.heading, .link, .image, .list, .table].map {
        NSAccessibilityCustomRotor(rotorType: $0, itemSearchDelegate: self)
    }

    /// The elements of a rotor, in the order of the page; links and
    /// images in the text come after the element of their text.
    private func items(of type: NSAccessibilityCustomRotor.RotorType) -> [PageElement] {
        if let items = rotorItems[type] { return items }
        var found: [PageElement] = []
        func walk(_ elements: [PageElement]) {
            for element in elements {
                switch type {
                case .heading where element.role == PageElement.headingRole,
                     .list where element.role == .list,
                     .table where element.role == .table,
                     .image where element.role == .image:
                    found.append(element)
                default:
                    break
                }
                if element.hasItems, type == .link || type == .image {
                    found += element.inlineKids.filter { $0.role == (type == .link ? .link : .image) }
                }
                // The cells of a row are made for the rotors of items in
                // a text when they have some.
                if let row = element as? RowElement, row.cellsHaveItems, type == .link || type == .image {
                    walk(row.cells)
                } else {
                    walk(element.kids)
                }
            }
        }
        walk(top)
        rotorItems[type] = found
        return found
    }

    func rotor(
        _ rotor: NSAccessibilityCustomRotor, resultFor search: NSAccessibilityCustomRotor.SearchParameters
    ) -> NSAccessibilityCustomRotor.ItemResult? {
        update()
        let filter = search.filterString.trimmingCharacters(in: .whitespaces)
        let items = items(of: rotor.type)
        let candidates = filter.isEmpty ? items : items.filter {
            ($0.accessibilityLabel() ?? "").localizedCaseInsensitiveContains(filter)
        }
        let item = search.currentItem?.targetElement as? PageElement
        // An item of the rotor by its index: two lists can start at the
        // same place (a list in the first line of an item).
        if let item, let index = candidates.firstIndex(where: { $0 === item }) {
            let next = search.searchDirection == .previous ? index - 1 : index + 1
            guard candidates.indices.contains(next) else { return nil }
            return result(for: candidates[next])
        }
        let current = item?.position
        let found: PageElement?
        switch (search.searchDirection, current) {
        case (.previous, let at?): found = candidates.last { $0.position < at }
        case (.previous, nil): found = candidates.last
        case (_, let at?): found = candidates.first { $0.position > at }
        case (_, nil): found = candidates.first
        }
        return found.map(result(for:))
    }

    private func result(for element: PageElement) -> NSAccessibilityCustomRotor.ItemResult {
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: element)
        result.customLabel = element.accessibilityLabel()
        return result
    }

    /// The element of the block at a height of the page.
    fileprivate func element(atPageY y: CGFloat) -> PageElement? {
        update()
        for (block, element) in byBlock.enumerated() where element != nil {
            let frame = pageFrame(of: block)
            if frame.minY <= y, y < frame.maxY { return element }
        }
        return nil
    }
}

/// The items that a call of the core writes into a buffer and counts,
/// with a second call when there are more than the buffer had room for.
func coreArray<T>(_ empty: T, count: Int, _ call: (UnsafeMutablePointer<T>, Int) -> Int) -> [T] {
    var items = [T](repeating: empty, count: max(count, 1))
    var found = items.withUnsafeMutableBufferPointer { call($0.baseAddress!, $0.count) }
    if found > items.count {
        items = [T](repeating: empty, count: found)
        found = min(items.withUnsafeMutableBufferPointer { call($0.baseAddress!, $0.count) }, found)
    }
    return Array(items.prefix(max(found, 0)))
}

/// What an element reads, which stays through an edit elsewhere: its
/// kind, the start of its block in the source, and its level or row.
private nonisolated struct ElementKey: Hashable {
    enum Kind: UInt8 { case block, lines, row, cell, cellText, list, item, quote, alert }
    var kind: Kind
    var start: Int
    var extra = 0
}

/// UTF-8 bytes of the core, not ended by a zero byte.
nonisolated func utf8String(_ pointer: UnsafePointer<CChar>?, _ length: Int) -> String {
    guard let pointer, length > 0 else { return "" }
    return String(decoding: UnsafeRawBufferPointer(start: pointer, count: length), as: UTF8.self)
}

private nonisolated extension mdcore_frame {
    var rect: NSRect { NSRect(x: x, y: y, width: width, height: height) }
}

private nonisolated extension mdcore_rect {
    var rect: NSRect { NSRect(x: x, y: y, width: width, height: height) }
}

/// The text of a block as a client hears it: the core's text, with the
/// words of an image (its alternative text) and of a formula (its LaTeX)
/// where the core has one character for it. It maps the offsets of the
/// client (UTF-16 of this string) to the core's (UTF-8 of its text).
nonisolated struct SpokenText {
    let string: String
    /// UTF-16 units of the string, and bytes of the core's text.
    let length: Int
    let bytes: Int

    /// A piece of the string: a run of the core's text, or the words of
    /// one item in place of its bytes.
    private struct Piece {
        var byte: Int, bytes: Int, unit: Int, units: Int, swapped: Bool, text: String
    }

    private let pieces: [Piece]

    init(bytes: [UInt8], swaps: [(from: Int, to: Int, words: String)]) {
        var string = ""
        var pieces: [Piece] = []
        var byte = 0, unit = 0
        func append(_ text: String, from: Int, to: Int, swapped: Bool) {
            let units = text.utf16.count
            guard to > from || units > 0 else { return }
            string += text
            pieces.append(Piece(byte: from, bytes: to - from, unit: unit, units: units, swapped: swapped, text: text))
            unit += units
        }
        for swap in swaps where swap.from >= byte && swap.to <= bytes.count && swap.from < swap.to {
            append(String(decoding: bytes[byte..<swap.from], as: UTF8.self), from: byte, to: swap.from, swapped: false)
            append(swap.words, from: swap.from, to: swap.to, swapped: true)
            byte = swap.to
        }
        append(String(decoding: bytes[byte...], as: UTF8.self), from: byte, to: bytes.count, swapped: false)
        self.string = string
        self.length = unit
        self.bytes = bytes.count
        self.pieces = pieces
    }

    /// The core's byte of a UTF-16 offset of the string. An offset in the
    /// words of an item is the item's first byte, or its end for the end
    /// of a range (`end`), so a range in the words has all of the item.
    func byte(ofUnit unit: Int, end: Bool = false) -> Int {
        guard let piece = pieces.last(where: { $0.unit <= unit }) else { return 0 }
        let into = min(unit - piece.unit, piece.units)
        // The end of an item's words is the end of the item, for a start
        // too (a caret after a picture at the end of a text).
        if piece.swapped { return into == 0 ? piece.byte : end || into >= piece.units ? piece.byte + piece.bytes : piece.byte }
        let index = String.Index(utf16Offset: into, in: piece.text)
        return piece.byte + piece.text[..<index].utf8.count
    }

    /// The UTF-16 offset of a byte of the core's text.
    func unit(ofByte byte: Int) -> Int {
        guard let piece = pieces.last(where: { $0.byte <= byte }) else { return 0 }
        let into = min(byte - piece.byte, piece.bytes)
        if piece.swapped { return into == 0 ? piece.unit : piece.unit + piece.units }
        let index = piece.text.utf8.index(piece.text.utf8.startIndex, offsetBy: into)
        return piece.unit + piece.text[..<index].utf16.count
    }
}

/// One element of the page: a block, a row of a table, or a container
/// (a list, an item, a quote, an alert). Only the main thread makes and
/// reads it (AppKit asks it there), so it can be the result of a call on
/// the main actor.
nonisolated class PageElement: NSAccessibilityElement, NSAccessibilityElementProtocol, @unchecked Sendable {
    static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")

    private weak var tree: PageAccessibility?
    fileprivate weak var parentElement: PageElement?
    fileprivate var kids: [PageElement] = []
    fileprivate var role: NSAccessibility.Role = .group
    fileprivate var roleDescription: String?
    fileprivate var label: String?
    /// Its label is the text of its block (a task, a formula).
    fileprivate var labelIsText = false
    /// The first block that it has.
    fileprivate(set) var block = 0
    fileprivate var level = 0
    fileprivate var ordered = false
    /// The tree has it no more: the document changed.
    fileprivate var retired = false
    fileprivate var checked = false
    /// A row of a table: its number. A table and a row: its columns.
    fileprivate var row: Int?
    fileprivate var columns = 0
    /// A cell of a table and its text: the number of the cell (`row *
    /// columns + column`), which addresses its text in the core.
    fileprivate var cell: Int?
    /// The cell that addresses its text: 0 for a block with one text.
    fileprivate var coreCell: Int { cell ?? 0 }
    /// Its value is the text of its block, read by word and by line.
    fileprivate var reads = false
    private var spoken: SpokenText?
    /// The starts of its lines, and the revision of the layout that broke
    /// them.
    private var lineStarts: (starts: [Int], revision: Int)?
    private var inlines: [PageElement]?
    /// Its text has links, images, formulas, or notes.
    fileprivate var hasItems = false

    required override init() { super.init() }

    /// What it reads, for the next tree.
    fileprivate var key: ElementKey?

    fileprivate func reset(tree: PageAccessibility, role: NSAccessibility.Role, block: Int) {
        self.tree = tree
        self.role = role
        self.block = block
        parentElement = nil
        retired = false
        kids = []
        roleDescription = nil
        label = nil
        labelIsText = false
        level = 0
        ordered = false
        checked = false
        row = nil
        columns = 0
        cell = nil
        reads = false
        spoken = nil
        lineStarts = nil
        inlines = nil
        hasItems = false
    }

    /// The links and images in its text, made when a client asks.
    fileprivate var inlineKids: [PageElement] {
        // Of the text now: a change elsewhere can give it other links.
        guard refreshed() else { return [] }
        if let inlines { return inlines }
        guard hasItems else { return [] }
        let (block, cell) = (block, coreCell)
        let made = withTree([PageElement]()) { $0.inlineElements(of: block, cell: cell) }
        for kid in made { kid.parentElement = self }
        inlines = made
        return made
    }

    /// Its place in the order of the page, for the rotors.
    fileprivate var position: Position { Position(block: block, cell: cell ?? -1) }

    fileprivate func append(_ child: PageElement) {
        child.parentElement = self
        kids.append(child)
    }

    /// AppKit asks an element all of its questions on the main thread,
    /// where the tree is. An element that the tree has no more (the
    /// document changed) says nothing, and its block number is not used.
    fileprivate func withTree<T: Sendable>(_ fallback: T, _ body: @MainActor (PageAccessibility) -> T) -> T {
        guard let tree, !retired else { return fallback }
        return MainActor.assumeIsolated { body(tree) }
    }

    /// Makes the tree of the document now, before an answer reads the
    /// element's block or what it keeps: false for an element that a
    /// client kept from before a change, which the tree has no more.
    fileprivate func refreshed() -> Bool {
        guard let tree else { return false }
        MainActor.assumeIsolated { tree.update() }
        return !retired
    }

    fileprivate var text: SpokenText {
        guard refreshed() else { return SpokenText(bytes: [], swaps: []) }
        if let spoken { return spoken }
        let (block, cell) = (block, coreCell)
        let made = withTree(SpokenText(bytes: [], swaps: [])) { $0.spokenText(of: block, cell: cell) }
        spoken = made
        return made
    }

    override func accessibilityIdentifier() -> String { "\(role.rawValue)/\(block)/\(row ?? 0)" }
    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { role }
    override func accessibilityRoleDescription() -> String? {
        roleDescription ?? NSAccessibility.Role.description(for: role)
    }
    override func accessibilityLabel() -> String? { labelIsText ? text.string : label }
    override func accessibilityParent() -> Any? { parentElement ?? withTree(nil) { $0.page } }
    /// The links and images of its own text (an alert's title), then
    /// the elements in it.
    override func accessibilityChildren() -> [Any]? { inlineKids + kids }

    override func accessibilityValue() -> Any? {
        if role == PageElement.headingRole { return NSNumber(value: level) }
        if role == .checkBox { return NSNumber(value: checked ? 1 : 0) }
        return reads ? text.string : nil
    }

    override func accessibilityFrame() -> NSRect {
        guard refreshed() else { return .zero }
        let (block, cell, row, columns, last) = (block, cell, row, columns, lastBlock)
        return withTree(.zero) { tree in
            let frame: NSRect
            if let cell {
                frame = tree.pageFrame(of: block, cell: cell)
            } else if let row {
                let first = tree.pageFrame(of: block, cell: row * columns)
                frame = first.union(tree.pageFrame(of: block, cell: row * columns + max(columns - 1, 0)))
            } else if let last, last != block {
                frame = tree.pageFrame(of: block).union(tree.pageFrame(of: last))
            } else {
                frame = tree.pageFrame(of: block)
            }
            return tree.screenRect(frame)
        }
    }

    /// The last block of a container.
    private var lastBlock: Int? {
        var element = self
        while let child = element.kids.last { element = child }
        return element === self ? nil : element.block
    }

    // The client asks to see an element that its cursor came to (the
    // name of this action is in AppKit from macOS 26 on only).
    @diagnose(DeprecatedDeclaration, as: ignored, reason: "The protocol has no method for AXScrollToVisible")
    override func accessibilityPerformAction(_ action: NSAccessibility.Action) {
        if action.rawValue == "AXScrollToVisible" {
            guard refreshed() else { return }
            let (block, cell) = (block, cell ?? row.map { $0 * columns } ?? -1)
            withTree(()) { $0.view.showBlockForAccessibility(block, cell: cell) }
            return
        }
        super.accessibilityPerformAction(action)
    }

    // MARK: Text

    override func accessibilityNumberOfCharacters() -> Int { reads ? text.length : 0 }

    override func accessibilityVisibleCharacterRange() -> NSRange {
        NSRange(location: 0, length: reads ? text.length : 0)
    }

    override func accessibilitySelectedTextRange() -> NSRange { NSRange(location: 0, length: 0) }
    override func accessibilitySelectedText() -> String? { reads ? "" : nil }

    override func accessibilityString(for range: NSRange) -> String? {
        guard reads else { return nil }
        let string = text.string as NSString
        return string.substring(with: NSIntersectionRange(range, NSRange(location: 0, length: string.length)))
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        accessibilityString(for: range).map { NSAttributedString(string: $0) }
    }

    override func accessibilityRange(for index: Int) -> NSRange {
        guard reads, index >= 0, index < text.length else { return NSRange(location: 0, length: 0) }
        return (text.string as NSString).rangeOfComposedCharacterSequence(at: index)
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        guard reads, refreshed() else { return accessibilityFrame() }
        let block = block
        let from = text.byte(ofUnit: range.location)
        // An empty range is a caret: one place, also in an image's words.
        let to = range.length == 0 ? from : text.byte(ofUnit: range.location + range.length, end: true)
        let cell = coreCell
        return withTree(nil) { $0.screenFrame(of: block, cell: cell, from: from, to: to) } ?? accessibilityFrame()
    }

    override func accessibilityRange(for point: NSPoint) -> NSRange {
        guard reads, refreshed() else { return NSRange(location: 0, length: 0) }
        let (block, cell) = (block, coreCell)
        let byte = withTree(-1) { tree -> Int in
            guard let inPage = tree.pagePoint(fromScreen: point), let place = tree.place(at: inPage),
                  place.block == block, place.cell == cell else { return -1 }
            return place.byte
        }
        return byte < 0 ? NSRange(location: 0, length: 0) : accessibilityRange(for: text.unit(ofByte: byte))
    }

    /// The UTF-16 offset of the start of each line of the text, as the
    /// page breaks it; one line for a block with no layout.
    private var lines: [Int] {
        guard reads, refreshed() else { return [0] }
        let (block, cell, keptRevision) = (block, coreCell, lineStarts?.revision)
        let (bytes, revision) = withTree(([Int]?.none, -1)) { tree -> ([Int]?, Int) in
            // All of its lines are laid out, not only the part in view.
            tree.view.layOutForAccessibility(block)
            let revision = tree.layoutRevision
            if keptRevision == revision { return (nil, revision) }
            let starts = tree.lineStarts(of: block, cell: cell)
            return starts.isEmpty ? (nil, -1) : (starts, revision)
        }
        if let kept = lineStarts, kept.revision == revision { return kept.starts }
        guard let bytes else { return [0] }
        var starts: [Int] = []
        for byte in bytes {
            let unit = text.unit(ofByte: byte)
            if unit > starts.last ?? -1 { starts.append(unit) }
        }
        lineStarts = (starts, revision)
        return starts
    }

    override func accessibilityLine(for index: Int) -> Int {
        reads ? max(lines.lastIndex { $0 <= index } ?? 0, 0) : 0
    }

    override func accessibilityRange(forLine line: Int) -> NSRange {
        guard reads else { return NSRange(location: 0, length: 0) }
        let starts = lines
        guard starts.indices.contains(line) else { return NSRange(location: NSNotFound, length: 0) }
        let end = line + 1 < starts.count ? starts[line + 1] : text.length
        return NSRange(location: starts[line], length: end - starts[line])
    }

    override func accessibilityInsertionPointLineNumber() -> Int { 0 }
}

/// A task: a check box that the reader can check, where the document
/// can change.
nonisolated final class TaskElement: PageElement, @unchecked Sendable {
    /// The source line of its "[ ]", from 1.
    fileprivate var line = 0

    override func isAccessibilityEnabled() -> Bool { withTree(false) { $0.view.tasksChange } }

    override func accessibilityPerformPress() -> Bool {
        // The tree of the document now: an element that a client kept
        // from before an edit is in it no more, and the line of one that
        // is comes from the document now.
        guard refreshed() else { return false }
        let (line, checked) = (line, checked)
        guard withTree(false, { $0.view.setTask(line: line, checked: !checked) }) else { return false }
        // The state that the document has: a read-only document shows
        // its text again, with no change.
        _ = refreshed()
        guard self.checked != checked else { return false }
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }
}

/// An alert that opens and closes.
nonisolated final class FoldElement: PageElement, @unchecked Sendable {
    fileprivate var expanded = false

    override func isAccessibilityExpanded() -> Bool { expanded }

    // Opens or closes it, as a click on its title does. Its block is the
    // title block.
    override func accessibilityPerformPress() -> Bool {
        // The tree of the document now: an alert that a client kept from
        // before an edit is in it no more, and the block of one that is
        // comes from the document now.
        guard refreshed() else { return false }
        let block = block
        // The tree is made again now: this element gets its state from
        // the core, and the alert's blocks are there or not.
        return withTree(false) { tree in
            guard tree.view.toggleFoldForAccessibility(block) else { return false }
            tree.update()
            return true
        }
    }
}

/// A table: its rows are its children, and its columns are made when a
/// client asks. The first row is its header.
nonisolated final class TableElement: PageElement, @unchecked Sendable {
    private var columnElements: [ColumnElement]?

    override func accessibilityLabel() -> String? {
        NSLocalizedString("Table", comment: "Table context menu submenu")
    }

    override func accessibilityRows() -> [Any]? { refreshed() ? kids : [] }
    override func accessibilityRowCount() -> Int { refreshed() ? kids.count : 0 }
    override func accessibilityColumnCount() -> Int { refreshed() ? columns : 0 }

    override func accessibilityColumns() -> [Any]? {
        guard refreshed() else { return [] }
        // The same table with columns more or less after an edit.
        if let columnElements, columnElements.count == columns { return columnElements }
        let made: [ColumnElement] = (0..<columns).map { index in
            let column = ColumnElement()
            column.table = self
            column.column = index
            return column
        }
        columnElements = made
        return made
    }

    override func accessibilityColumnHeaderUIElements() -> [Any]? {
        refreshed() ? (kids.first as? RowElement)?.cells : nil
    }

    override func accessibilityCell(forColumn column: Int, row: Int) -> Any? {
        refreshed() ? (kids[safe: row] as? RowElement)?.cells[safe: column] : nil
    }
}

/// A row of a table. Its cells are made when a client asks.
nonisolated final class RowElement: PageElement, @unchecked Sendable {
    /// The texts of its cells have links, images, formulas, or notes.
    fileprivate var cellsHaveItems = false

    fileprivate var cells: [PageElement] {
        guard refreshed() else { return [] }
        if kids.isEmpty, columns > 0, let row {
            let (block, start, columns, hasItems) = (block, key?.start ?? 0, columns, cellsHaveItems)
            let made = withTree([PageElement]()) {
                $0.cells(block: block, start: start, row: row, columns: columns, hasItems: hasItems)
            }
            for cell in made { append(cell) }
        }
        return kids
    }

    override func accessibilityChildren() -> [Any]? { cells }
    override func accessibilityIndex() -> Int { refreshed() ? row ?? 0 : 0 }
}

/// A cell of a table.
nonisolated final class CellElement: PageElement, @unchecked Sendable {
    fileprivate var column = 0

    override func accessibilityRowIndexRange() -> NSRange {
        NSRange(location: refreshed() ? row ?? 0 : 0, length: 1)
    }
    override func accessibilityColumnIndexRange() -> NSRange {
        NSRange(location: refreshed() ? column : 0, length: 1)
    }
}

/// A column of a table, which has the cells of each row.
nonisolated final class ColumnElement: NSAccessibilityElement, @unchecked Sendable {
    fileprivate weak var table: TableElement?
    fileprivate var column = 0

    override func accessibilityRole() -> NSAccessibility.Role? { .column }
    override func accessibilityParent() -> Any? { table }
    override func accessibilityIndex() -> Int { column }
    override func accessibilityChildren() -> [Any]? {
        guard let table, table.refreshed(), column < table.columns else { return [] }
        let index = column
        return table.kids.compactMap { ($0 as? RowElement)?.cells[safe: index] }
    }

    // Its first and its last cell, with no cell made.
    override func accessibilityFrame() -> NSRect {
        // A column that the table has no more (a column was removed).
        guard let table, table.refreshed(), column < table.columns else { return .zero }
        let (block, first, last) = (table.block, column, (table.kids.count - 1) * table.columns + column)
        return table.withTree(.zero) { tree in
            tree.screenRect(tree.pageFrame(of: block, cell: first).union(tree.pageFrame(of: block, cell: last)))
        }
    }
}

private nonisolated extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Where an element is on the page: its first block, and for a link or an
/// image in a text, its first byte there.
nonisolated struct Position: Comparable {
    var block: Int
    /// The cell of a table, -1 for a block or a table.
    var cell = -1
    var byte = -1

    static func < (a: Position, b: Position) -> Bool { (a.block, a.cell, a.byte) < (b.block, b.cell, b.byte) }
}

/// An image in a text, and the base of a link.
nonisolated class InlineElement: PageElement, @unchecked Sendable {
    /// Its bytes of the text of its block.
    fileprivate var from = 0
    fileprivate var to = 0
    /// The document revision it was made from: its bytes and its note
    /// number are of that document.
    fileprivate var madeAt = -1

    /// Its document is the one now; an old element does nothing.
    fileprivate var isCurrent: Bool {
        let made = madeAt
        return withTree(false) { $0.isCurrent(made) }
    }

    /// `isCurrent` for an action that uses its number or its bytes: all
    /// of a document that loads in two steps is there first, as for a
    /// click, so no load changes them between the check and the action.
    fileprivate var isCurrentAndLoaded: Bool {
        let made = madeAt
        return withTree(false) { tree in
            tree.view.finishLoadingForAccessibility()
            return tree.isCurrent(made)
        }
    }

    override fileprivate var position: Position { Position(block: block, cell: coreCell, byte: from) }

    // A link is named by its text.
    override func accessibilityLabel() -> String? {
        if let label { return label }
        guard let parent = parentElement else { return nil }
        // Of the text of a heading or a task too, which is no text that
        // reads.
        let text = parent.text
        let (first, end) = (text.unit(ofByte: from), min(text.unit(ofByte: to), text.length))
        label = (text.string as NSString).substring(with: NSRange(location: first, length: max(end - first, 0)))
        return label
    }

    override func accessibilityChildren() -> [Any]? { [] }

    // Its own text, which can be lower than the window in a long block.
    override func accessibilityPerformAction(_ action: NSAccessibility.Action) {
        guard action.rawValue == "AXScrollToVisible" else { return super.accessibilityPerformAction(action) }
        guard isCurrentAndLoaded else { return }
        let (block, cell, from, to) = (block, coreCell, from, to)
        withTree(()) { $0.view.showRangeForAccessibility(block, cell: cell, from: from, to: to) }
    }

    override func accessibilityFrame() -> NSRect {
        guard isCurrent else { return .zero }
        let (block, cell, from, to) = (block, coreCell, from, to)
        return withTree(nil) { $0.screenFrame(of: block, cell: cell, from: from, to: to) }
            ?? parentElement?.accessibilityFrame() ?? .zero
    }

    override func accessibilityNumberOfCharacters() -> Int { 0 }
}

/// A link, or a reference to a footnote: a press follows it, as a click
/// does in Read mode.
nonisolated final class LinkElement: InlineElement, @unchecked Sendable {
    /// Its target as the document has it.
    fileprivate var target = ""
    /// A reference to a footnote: the number of the note; 0 for a link.
    fileprivate var note = 0

    override func accessibilityURL() -> URL? {
        guard note == 0, let url = URL(string: target), url.scheme != nil else { return nil }
        return url
    }

    // The text of the note, which a reader who sees the page reads in
    // its bubble.
    override func accessibilityHelp() -> String? {
        let note = note
        return note == 0 || !isCurrentAndLoaded ? nil : withTree(nil) { $0.noteText(note) }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isCurrentAndLoaded else { return false }
        let (target, note) = (target, note)
        return withTree(false) { tree in
            guard note > 0 else { return tree.view.followLinkForAccessibility(target) }
            guard let top = tree.view.showNoteForAccessibility(note) else {
                // An inline note has no text of its own to go to: the
                // client says its text, as a click shows it.
                guard let text = tree.noteText(note) else { return false }
                NSAccessibility.post(element: tree.page, notification: .announcementRequested, userInfo: [
                    .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
                return true
            }
            // The client's cursor goes to the note, as the page did.
            if let found = tree.element(atPageY: top + 1) {
                NSAccessibility.post(element: tree.page, notification: .layoutChanged, userInfo: [.uiElements: [found]])
            }
            return true
        }
    }
}

// MARK: - Edit Mode

/// What an accessibility client reads in Edit Mode: the page is a text
/// area of the Markdown source, marks and all, as in a text editor. Its
/// offsets are the source's, which stay while the marks at the caret show
/// and hide (`mdcore_selection_range` and the calls after it). The core
/// counts UTF-8 bytes, the client UTF-16 units. A line is a line of the
/// source: a paragraph that wraps on the page is one line.
@MainActor
final class SourceAccessibility: NSObject, NSAccessibilityCustomRotorItemSearchDelegate {
    private unowned let view: NativeRendererView
    /// The view of the page: the text area, and the space of the core's
    /// rectangles.
    private unowned let page: NSView
    /// The tree of Read mode, for the words of a heading.
    private unowned let tree: PageAccessibility

    init(view: NativeRendererView, page: NSView, tree: PageAccessibility) {
        self.view = view
        self.page = page
        self.tree = tree
    }

    private var ctx: UnsafeMutableRawPointer? { view.ctx }

    // MARK: The text

    private var revision = -1
    private var text = ""
    /// The first unit of each line, made when a client first asks for a
    /// line of this text.
    private var starts: [Int]?

    /// Makes the text again when the source changed: each answer to a
    /// client starts here. A client that asks gets the notices of changes
    /// from here on (`noteChanges`).
    private func refresh() {
        asked = true
        view.finishLoadingForAccessibility()
        // The state that the first notice compares with: the one that
        // the client read.
        if posted == nil, !noticeWaits { posted = noticeState() }
        let now = mdcore_source_revision(ctx)
        guard now != revision else { return }
        revision = now
        var length = 0
        text = utf8String(mdcore_source(ctx, &length), length)
        starts = nil
    }

    var source: String {
        refresh()
        return text
    }

    var length: Int {
        refresh()
        return text.utf16.count
    }

    private func unit(ofByte byte: Int) -> Int {
        let index = text.utf8.index(text.startIndex, offsetBy: min(max(byte, 0), text.utf8.count))
        return text.utf16.distance(from: text.startIndex, to: index)
    }

    private func byte(ofUnit unit: Int) -> Int {
        let index = text.utf16.index(text.startIndex, offsetBy: min(max(unit, 0), text.utf16.count))
        return text.utf8.distance(from: text.startIndex, to: index)
    }

    private func units(_ from: Int, _ to: Int) -> NSRange {
        let start = unit(ofByte: from)
        return NSRange(location: start, length: unit(ofByte: to) - start)
    }

    private func substring(_ range: NSRange) -> String? {
        Range(range, in: text).map { String(text[$0]) }
    }

    func string(for range: NSRange) -> String? {
        refresh()
        return substring(range)
    }

    /// The character at a unit: two units for one past the first 65,536,
    /// more for a letter with marks or an emoji of parts.
    func range(for index: Int) -> NSRange {
        refresh()
        return character(at: index)
    }

    private func character(at index: Int) -> NSRange {
        guard index >= 0, index < text.utf16.count else { return NSRange(location: NSNotFound, length: 0) }
        return NSRange(text.rangeOfComposedCharacterSequence(at: String.Index(utf16Offset: index, in: text)), in: text)
    }

    // MARK: Lines

    private var lineStarts: [Int] {
        if let starts { return starts }
        // A line ends with LF, CR LF, or a CR alone, as the parser reads.
        var made = [0]
        var afterReturn = false
        for (unit, code) in text.utf16.enumerated() {
            if afterReturn, code != 0x0A { made.append(unit) }
            afterReturn = code == 0x0D
            if code == 0x0A { made.append(unit + 1) }
        }
        if afterReturn { made.append(text.utf16.count) }
        starts = made
        return made
    }

    func line(for index: Int) -> Int {
        refresh()
        return line(ofUnit: index)
    }

    private func line(ofUnit index: Int) -> Int {
        let starts = lineStarts
        var low = 0, high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= index { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func range(forLine line: Int) -> NSRange {
        refresh()
        return lineRange(line)
    }

    private func lineRange(_ line: Int) -> NSRange {
        let starts = lineStarts
        guard starts.indices.contains(line) else { return NSRange(location: NSNotFound, length: 0) }
        let end = line + 1 < starts.count ? starts[line + 1] : text.utf16.count
        return NSRange(location: starts[line], length: end - starts[line])
    }

    // MARK: The selection

    /// The selection; with no caret, an empty range at the start.
    var selectedRange: NSRange {
        refresh()
        var from = 0, to = 0
        guard mdcore_selection_range(ctx, &from, &to) else { return NSRange(location: 0, length: 0) }
        return units(from, to)
    }

    func select(_ range: NSRange) {
        refresh()
        view.selectSource(from: byte(ofUnit: range.location), to: byte(ofUnit: range.location + range.length))
    }

    var insertionLine: Int {
        refresh()
        let caret = mdcore_caret_offset(ctx)
        return caret < 0 ? 0 : line(ofUnit: unit(ofByte: caret))
    }

    // MARK: The page

    /// The frame on the screen of a range: the union of its lines.
    func frame(for range: NSRange) -> NSRect {
        refresh()
        let from = byte(ofUnit: range.location), to = byte(ofUnit: range.location + range.length)
        let rects = coreArray(mdcore_rect(), count: 64) { mdcore_source_rects(ctx, from, to, $0, $1) }.map(\.rect)
        guard let first = rects.first else { return .zero }
        return page.screenRect(rects.dropFirst().reduce(first) { $0.union($1) })
    }

    /// The character at a point of the screen.
    func range(at point: NSPoint) -> NSRange {
        refresh()
        guard let inPage = page.pagePoint(fromScreen: point) else { return NSRange(location: NSNotFound, length: 0) }
        let byte = mdcore_source_at(ctx, inPage.x, mdcore_shown_y(ctx, inPage.y), nil)
        guard byte >= 0 else { return NSRange(location: NSNotFound, length: 0) }
        let found = character(at: unit(ofByte: byte))
        return found.location == NSNotFound ? NSRange(location: text.utf16.count, length: 0) : found
    }

    /// The source from the first text that shows to the last.
    var visibleRange: NSRange {
        refresh()
        let shown = page.visibleRect
        let from = mdcore_source_at(ctx, shown.minX, shown.minY, nil)
        let to = mdcore_source_at(ctx, shown.maxX, shown.maxY, nil)
        guard from >= 0, to >= from else { return NSRange(location: 0, length: 0) }
        return units(from, to)
    }

    // MARK: Notices

    private var asked = false
    private var posted: (revision: Int, from: Int, to: Int)?
    private var noticeWaits = false

    /// After an edit or a move of the caret: a client that asked hears
    /// that the text changed, and where the selection is, once in a turn
    /// of the run loop. Only the core's counts: the text is made again
    /// when the client asks for it.
    func noteChanges() {
        guard asked, !noticeWaits else { return }
        noticeWaits = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            noticeWaits = false
            guard view.isEditable else { return }
            let now = noticeState()
            if let posted, posted.revision != now.revision {
                NSAccessibility.post(element: page, notification: .valueChanged)
            }
            if posted.map({ $0 != now }) ?? true {
                NSAccessibility.post(element: page, notification: .selectedTextChanged)
            }
            posted = now
        }
    }

    /// The core's counts that a notice compares: no copy of the text.
    private func noticeState() -> (revision: Int, from: Int, to: Int) {
        var from = 0, to = 0
        _ = mdcore_selection_range(ctx, &from, &to)
        return (mdcore_source_revision(ctx), from, to)
    }

    // MARK: Rotors

    /// Headings and tables by their ranges of the source. A link or an
    /// image of the text has no range of the source here yet.
    lazy var rotors: [NSAccessibilityCustomRotor] = [.heading, .table].map {
        NSAccessibilityCustomRotor(rotorType: $0, itemSearchDelegate: self)
    }

    /// The blocks of each rotor with their ranges, in the order of the
    /// source, until the blocks change: also with no change of the source
    /// (raw HTML at the caret is one block with the HTML after it).
    private var rotorItems: [NSAccessibilityCustomRotor.RotorType: [(range: NSRange, block: Int)]] = [:]
    private var rotorRevision = -1

    private func items(of type: NSAccessibilityCustomRotor.RotorType) -> [(range: NSRange, block: Int)] {
        let revision = mdcore_document_revision(ctx)
        if revision != rotorRevision {
            rotorRevision = revision
            rotorItems = [:]
        }
        if let items = rotorItems[type] { return items }
        let kind = Int(type == .heading ? MDCORE_KIND_HEADING.rawValue : MDCORE_KIND_TABLE.rawValue)
        let infos = coreArray(mdcore_block_info(), count: mdcore_block_count(ctx)) { mdcore_blocks(ctx, 0, $0, $1) }
        let items = infos.enumerated().compactMap { block, info in
            // From its first line: the range of the first block also has
            // front matter and empty lines before it.
            Int(info.kind) == kind ? (range: units(info.line_start, info.source_end), block: block) : nil
        }
        rotorItems[type] = items
        return items
    }

    /// A heading by its words, as Read mode says it; a table by the line
    /// of its header.
    private func label(_ type: NSAccessibilityCustomRotor.RotorType, _ item: (range: NSRange, block: Int)) -> String {
        if type == .heading { return tree.spokenText(of: item.block, cell: 0).string }
        return substring(lineRange(line(ofUnit: item.range.location)))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    func rotor(
        _ rotor: NSAccessibilityCustomRotor, resultFor search: NSAccessibilityCustomRotor.SearchParameters
    ) -> NSAccessibilityCustomRotor.ItemResult? {
        refresh()
        let filter = search.filterString.trimmingCharacters(in: .whitespaces)
        var items = items(of: rotor.type)
        if !filter.isEmpty {
            items = items.filter { label(rotor.type, $0).localizedCaseInsensitiveContains(filter) }
        }
        // From the item of before, or from the caret.
        let at = search.currentItem?.targetRange.location ?? selectedRange.location
        let found = search.searchDirection == .previous
            ? items.last { $0.range.location < at }
            : items.first { $0.range.location > at || (search.currentItem == nil && $0.range.location == at) }
        guard let found else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: page)
        result.targetRange = found.range
        result.customLabel = label(rotor.type, found)
        return result
    }
}

private extension NSView {
    /// A rectangle of the view on the screen.
    func screenRect(_ rect: NSRect) -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(rect, to: nil))
    }

    /// A point of the screen in the view.
    func pagePoint(fromScreen point: NSPoint) -> NSPoint? {
        guard let window else { return nil }
        return convert(window.convertPoint(fromScreen: point), from: nil)
    }
}
