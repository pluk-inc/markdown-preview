import AppKit
import MDCore

/// The controls of a table of the native page. In each mode, a pill
/// above the top right corner of the table has Copy (the table as
/// Markdown) and Expand Table (the table alone in a window), and shows
/// while the pointer is on the table. The
/// controls on the edges open the menu of a column (on the top edge, over
/// the column) and of a row (on the left edge, beside the row), in Edit
/// Mode only: Read mode has no edits of a table. A control of an edge
/// shows only while the pointer is near its edge. A press on an edge
/// selects the column or the row in the page and opens its menu. While a
/// menu is open, a second pair of controls
/// follows the pointer, so a press on another column or row opens that
/// menu at once.
@MainActor
final class TableHandles {

    /// The cell under the pointer, with its rectangles in the host's
    /// coordinates. The row is only there near the left edge of the
    /// table (`cell.row` is below 0 else).
    struct Target {
        var cell: mdcore_table_cell
        var columnFrame: NSRect   // the column, all rows that are laid out
        var rowFrame: NSRect?     // the row, all columns
        var tableFrame: NSRect
        /// The pointer, in the host's coordinates.
        var pointer: NSPoint
    }

    /// What is under the pointer; `busy` when the core cannot say now.
    enum Pointer {
        case busy, none, cell(Target)
    }

    /// How near the top edge of a table the pointer is for the control of
    /// a column, and how near the left edge for the control of a row.
    private static let nearTop: CGFloat = 8, nearLeft: CGFloat = 10
    /// How far a point on a control can be from the edge that the control
    /// is on: the host looks that far into the table for the cell of a
    /// pointer that is on a control and out of the table.
    static let reach = HandleControl.thickness / 2 + HandleControl.slack + 1
    /// How far from the left edge of a table the host needs the row of
    /// the pointer: where the control of a row shows or has the pointer.
    static let rowBand = 2 * reach
    /// How far above a table a pointer shows its pill: a pointer that
    /// comes down to the table gets the pill before it is on the table.
    /// It is more than the pill and the room under it, so the pill is
    /// there before the pointer reaches its top.
    static let approach: CGFloat = 48
    /// The step of the looks in that room (`hoverTarget`): `approach` is
    /// a whole number of them.
    static let approachStep: CGFloat = 12

    private weak var host: NativeRendererView?
    private let columnControl = HandleControl(vertical: false)
    private let rowControl = HandleControl(vertical: true)
    /// The second pair, for the cell under the pointer while a menu is
    /// open: the pair of the open menu stays where it is.
    private let hoverColumnControl = HandleControl(vertical: false)
    private let hoverRowControl = HandleControl(vertical: true)
    private let pillControl = PillControl()
    private let controls: [TableControl]
    private var hoverTarget: Target?
    private var target: Target?

    init(host: NativeRendererView, above sibling: NSView) {
        self.host = host
        controls = [columnControl, rowControl, hoverColumnControl, hoverRowControl, pillControl]
        var below = sibling
        for control in controls {
            control.isHidden = true
            control.scrollTarget = sibling
            host.addSubview(control, positioned: .above, relativeTo: below)
            below = control
        }
        columnControl.onPress = { [weak self] in self?.openMenu(column: true) }
        rowControl.onPress = { [weak self] in self?.openMenu(column: false) }
        pillControl.onCopy = { [weak self] in
            guard let self, let cell = self.pill?.cell else { return false }
            return self.host?.copyTable(cell.id) == true
        }
        pillControl.onExpand = { [weak self] in
            guard let self, let cell = self.pill?.cell else { return }
            // The table opens in a window, and the pill of the page goes.
            self.placePill(nil)
            self.host?.expandTable(at: cell)
        }
        columnControl.setAccessibilityLabel(NSLocalizedString("Column", comment: "Table context menu submenu"))
        rowControl.setAccessibilityLabel(NSLocalizedString("Row", comment: "Table context menu submenu"))
    }

    /// How far from the pointer the host looks for the cell: a pointer on
    /// a control can be a little out of the table, and the look goes
    /// into the table from the edge of the control. While a menu is
    /// open, the controls are the ones of the second pair.
    func probe(at pointer: NSPoint) -> NSSize {
        // The pill is above its table, and a pointer there is on no
        // table: the look goes into the table whose pill shows.
        if open == nil, let table = pill?.table, pillControl.holds(pointer, above: table) {
            let x = min(max(pointer.x, table.minX + 1), table.maxX - 1)
            return NSSize(width: x - pointer.x, height: max(pointer.y, table.minY + 1) - pointer.y)
        }
        let pair = open == nil ? (columnControl, rowControl) : (hoverColumnControl, hoverRowControl)
        if pair.0.reaches(pointer) { return NSSize(width: 0, height: Self.reach) }
        if pair.1.reaches(pointer) { return NSSize(width: Self.reach, height: 0) }
        return .zero
    }

    /// True for a pointer that is in the row and the column of before,
    /// near the left edge of the table: the controls are for the same
    /// cell, and the host does not ask the core, for which the row of a
    /// table of many rows is a walk of its rows.
    func follows(_ pointer: NSPoint) -> Bool {
        guard open == nil, !waits, current, let t = target, let row = t.rowFrame, row.contains(pointer),
              t.columnFrame.minX <= pointer.x, pointer.x < t.columnFrame.maxX,
              pointer.x - t.tableFrame.minX <= Self.rowBand else { return false }
        target?.pointer = pointer
        show(target)
        return true
    }

    /// The table whose pill shows, with its frame in the host's
    /// coordinates: a pointer in the room above it, on its way to the
    /// pill, keeps the pill (`probe`). nil while no pill shows.
    private var pill: (cell: mdcore_table_cell, table: NSRect)?

    /// Puts the pill on a table (`table` is its frame in the host's
    /// coordinates), or takes it away: in a host that opens no table in
    /// a window, and where it does not fit.
    private func placePill(_ cell: mdcore_table_cell?, on table: NSRect = .zero) {
        // A check mark belongs to the table it copied.
        if cell?.id != pill?.cell.id { pillControl.resetCopy() }
        pill = nil
        guard let cell, let host, host.canExpandTables else { return pillControl.isHidden = true }
        pillControl.place(on: table, header: cell.header, visible: host.tableControlsArea)
        if !pillControl.isHidden { pill = (cell, table) }
    }

    /// The page scrolled under the controls. The ones on the edges go,
    /// and come back with the next look at the pointer. The pill goes
    /// with its table (a conversion, no call of the core), and stays below
    /// the pinned header on a table that goes past the top: the look at the
    /// pointer can be late while a frame has the core, and the pill would
    /// go and come back during a scroll.
    func scrolled() {
        guard open == nil, !waits else { return }
        target = nil
        // The pill stays as it is while it shows: a pill that goes and
        // comes back loses the fill of the button under the pointer.
        for control in controls where control !== pillControl { control.isHidden = true }
        // Not in a window that is not in front: no look at the pointer
        // follows there, which takes the pill away again.
        guard let cell = pill?.cell, let host, host.window?.isKeyWindow == true else { return placePill(nil) }
        placePill(cell, on: host.tableFrame(of: cell))
    }

    /// False after a new layout, until the core gave the places again.
    private var current = false

    func layoutChanged() {
        current = false
        // While a menu is open: the second pair is for a cell that can be
        // at another place now. It goes, and a press on its place does
        // nothing until the next look of the timer places it again.
        guard open != nil else { return }
        lastPointer = nil
        clearHover()
    }

    /// Shows the controls for a cell, or none.
    func show(_ new: Target?) {
        guard open == nil, !waits else { return }
        target = new
        current = true
        guard let new else { return hide() }
        place(columnControl, rowControl, for: new)
        placePill(new.cell, on: new.tableFrame)
        // The pointer on the pill is not for the edges under it, and one
        // above the table, on its way to the pill, is only for an edge
        // control that it is on.
        let onPill = pillControl.reaches(new.pointer), above = new.pointer.y < new.tableFrame.minY
        for control in [columnControl, rowControl] where onPill || (above && !control.reaches(new.pointer)) {
            control.isHidden = true
        }
    }

    /// True for a pointer on a control (or a little out of it): the page
    /// under it shows nothing for the pointer.
    func covers(_ pointer: NSPoint) -> Bool {
        controls.contains { $0.reaches(pointer) }
    }

    /// The page moved under the controls: they go, and come back at the
    /// right place with the next look at the pointer. Not while a menu
    /// is open, which a scroll does not happen in.
    func hide() {
        guard open == nil, !waits else { return }
        target = nil
        pill = nil
        controls.forEach { $0.isHidden = true }
    }

    /// Puts a pair of controls on the edges of the table of a cell, and
    /// shows each one only for a pointer near its edge or on it.
    private func place(_ columnControl: HandleControl, _ rowControl: HandleControl, for t: Target) {
        // Nothing over the toolbar, and nothing out of the view.
        guard host?.isEditable == true, let visible = host?.tableControlsArea else {
            columnControl.isHidden = true
            rowControl.isHidden = true
            return
        }
        func show(_ control: HandleControl, at center: NSPoint, near: Bool) {
            control.center(on: center)
            control.isHidden = !(near || control.reaches(t.pointer)) || !visible.contains(control.frame)
        }
        // Over the part of the column that shows: a table that scrolls
        // sideways can have a part of a column out of the view.
        let shownColumn = t.columnFrame.intersection(visible)
        show(columnControl, at: NSPoint(x: shownColumn.midX, y: t.tableFrame.minY),
             near: !shownColumn.isEmpty && abs(t.pointer.y - t.tableFrame.minY) <= Self.nearTop)
        guard let row = t.rowFrame else { return rowControl.isHidden = true }
        show(rowControl, at: NSPoint(x: t.tableFrame.minX, y: row.midY),
             near: abs(t.pointer.x - t.tableFrame.minX) <= Self.nearLeft)
    }

    // MARK: - The menu

    /// The cell of the open menu, and if the menu is the one of its column.
    private var open: (target: Target, column: Bool)?
    private weak var shownMenu: NSMenu?
    /// The control of the second pair that a press was on while the menu
    /// was open: true for the one of a column.
    private var pressedOn: Bool?

    private func openMenu(column: Bool) {
        guard let host, host.isEditable, let t = target else { return }
        // The press that closed the menu: the system gives it to no
        // view. One on another control opens that control's menu at
        // once, with no second press.
        if let next = track(host.tableMenu(t.cell, column: column), of: t, column: column, in: host) {
            DispatchQueue.main.async { [weak self] in self?.reopen(next.target, column: next.column) }
        }
    }

    /// A press on a control of the second pair closed a menu, and its
    /// control waits for its own menu: the controls stay as they are.
    private var waits = false

    /// Opens the menu of a control that a press was on while another
    /// menu was open: when the button is up. A menu that opens with the
    /// button down closes again with the release of the button.
    private func reopen(_ next: Target, column: Bool) {
        guard open == nil, !waits else { return }
        show(next)
        let control = column ? columnControl : rowControl
        control.isHidden = false
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return openMenu(column: column) }
        waits = true
        control.pressed = true
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.openWhenReleased(column: column) }
        }
        releaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private var releaseTimer: Timer?

    private func openWhenReleased(column: Bool) {
        guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
        releaseTimer?.invalidate()
        releaseTimer = nil
        waits = false
        openMenu(column: column)
    }

    /// Shows a menu below its control, as a pull-down, until it closes.
    /// Returns the control that the press that closed it was on, if that
    /// is one of the second pair.
    private func track(_ menu: NSMenu, of t: Target, column: Bool, in host: NativeRendererView) -> (target: Target, column: Bool)? {
        let control = column ? columnControl : rowControl
        open = (t, column)
        // After `open`: the selection is a change of the page, and the
        // controls stay through a change while a menu is open.
        host.selectTable(t.cell, column: column)
        // The other control of this cell goes: the second pair shows what
        // is under the pointer while the menu is open.
        (column ? rowControl : columnControl).isHidden = true
        // The menu has the events while it is open: a timer of the modes
        // that the menu runs in looks at the pointer.
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followPointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        shownMenu = menu
        control.pressed = true
        menu.popUp(positioning: nil, at: NSPoint(x: control.frame.minX, y: control.frame.maxY + 4), in: host)
        control.pressed = false
        timer.invalidate()
        lastPointer = nil

        // The timer saw the press (`pressedOn`), or the press was between
        // two looks of the timer: then the pointer is on the control now.
        let point = host.pointerNow()
        let closedByPress = pressedOn != nil || NSApp.currentEvent?.type == .leftMouseDown
            || NSApp.currentEvent?.type == .leftMouseUp || NSEvent.pressedMouseButtons & 1 != 0
        var next: (target: Target, column: Bool)?
        if closedByPress, let hovered = hoverTarget, let onColumn = pressedOn
            ?? (hoverColumnControl.reaches(point) ? true : hoverRowControl.reaches(point) ? false : nil) {
            next = (hovered, onColumn)
        }
        pressedOn = nil
        hoverColumnControl.pressed = false
        hoverRowControl.pressed = false
        clearHover()
        open = nil
        host.updatePointerShape()
        return next
    }

    private func clearHover() {
        hoverTarget = nil
        hoverColumnControl.isHidden = true
        hoverRowControl.isHidden = true
    }

    /// The place of the pointer and the state of its button at the last
    /// look of the timer: a pointer that did not move asks nothing.
    private var lastPointer: (NSPoint, Int)?

    /// While a menu is open: the second pair follows the pointer.
    private func followPointer() {
        let now = (NSEvent.mouseLocation, NSEvent.pressedMouseButtons)
        if let last = lastPointer, last == now { return }
        guard let open, let host else { return }
        let pointer = host.pointerNow()
        let look = host.tableTarget(at: pointer, probe: probe(at: pointer))
        // The core works on a frame: the pair stays, and the next look
        // asks again.
        if case .busy = look { return }
        lastPointer = now
        guard case .cell(let t) = look else { return clearHover() }
        // A press on a control of the second pair, seen here: the menu
        // takes the press and closes, and gives it to no view. The pair
        // stays as it is, and the menu closes now.
        if now.1 & 1 != 0, hoverTarget != nil {
            if pressedOn != nil { return }
            for (control, isColumn) in [(hoverColumnControl, true), (hoverRowControl, false)] where control.reaches(t.pointer) {
                pressedOn = isColumn
                control.pressed = true
                shownMenu?.cancelTrackingWithoutAnimation()
                return
            }
        }
        hoverTarget = t
        place(hoverColumnControl, hoverRowControl, for: t)
        // Not a second one on the control of the open menu.
        let sameTable = t.cell.id == open.target.cell.id
        if sameTable, open.column, t.cell.column == open.target.cell.column { hoverColumnControl.isHidden = true }
        if sameTable, !open.column, t.cell.row == open.target.cell.row { hoverRowControl.isHidden = true }
    }
}

/// A small control on an edge of a table or above it, on the surface of
/// the page's pills (glass on macOS 26, a material before it), or with a
/// pill of its own.
private class TableControl: NSView {
    /// How far out of a control a point still is on it.
    static let slack: CGFloat = 4

    init(size: NSSize, surface cornerRadius: CGFloat?) {
        super.init(frame: NSRect(origin: .zero, size: size))
        guard let cornerRadius else { return }
        let surface = BlockGlassHUD.surface(cornerRadius: cornerRadius)
        // The glass shows the system's response to a press, as a glass
        // button does.
        if #available(macOS 27.0, *), let glass = surface as? NSGlassEffectView { glass.effectIsInteractive = true }
        fill(with: surface)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A view over all of the control.
    func fill(with view: NSView) {
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
    }

    /// Puts the middle of the control on a point of the view above it.
    func center(on point: NSPoint) {
        setFrameOrigin(NSPoint(x: (point.x - frame.width / 2).rounded(), y: (point.y - frame.height / 2).rounded()))
    }

    /// True for a point of the view above that is on the control, or a
    /// little out of it. False for a control that does not show.
    func reaches(_ point: NSPoint) -> Bool {
        !isHidden && frame.insetBy(dx: -Self.slack, dy: -Self.slack).contains(point)
    }

    /// Not a hidden one: the view above asks each of its views, and a
    /// hidden control of the second pair is over the one that shows.
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }

    /// The page under the control: it scrolls with the wheel or the
    /// trackpad on the control too, as under the pills of a block.
    weak var scrollTarget: NSView?
    override func scrollWheel(with event: NSEvent) {
        if let scrollTarget { scrollTarget.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}

/// The pill of a table: Copy and Expand Table, on the surface and with
/// the buttons of the pills of a code block (`BlockGlassHUD.tablePill`).
/// It is above the table, out of it, with its right edge at the right
/// edge of the table, or of the view for a table that goes past it (a
/// table narrower than the pill, at the left edge of the view: with its
/// left edge at that edge). On a
/// table that goes past the top of the view, it stays at the top of the
/// view, over the table, while it fits above the bottom of the table.
private final class PillControl: TableControl {
    /// The room between the pill and the table below it, and between the
    /// pill and the edges of the view: clear of the control of a column,
    /// which is on the top edge of the table.
    private static let gap: CGFloat = 8

    /// True for a table that is on the pasteboard now.
    var onCopy: (() -> Bool)?
    var onExpand: (() -> Void)?
    /// Takes the check mark of Copy away.
    private(set) var resetCopy: () -> Void = {}
    private var pill: NSView?

    init() {
        super.init(size: .zero, surface: nil)
        let (pill, resetCopy) = BlockGlassHUD.tablePill(copy: { [weak self] in self?.onCopy?() == true },
                                                       expand: { [weak self] in self?.onExpand?() })
        self.resetCopy = resetCopy
        setFrameSize(pill.fittingSize)
        addSubview(pill)
        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: leadingAnchor),
            pill.trailingAnchor.constraint(equalTo: trailingAnchor),
            pill.topAnchor.constraint(equalTo: topAnchor),
            pill.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        self.pill = pill
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts the pill above a table (`table`, in the view above), or below
    /// its header where `visible` has no room above it. It shows only
    /// in `visible`, and only while all of it is above the bottom of the
    /// table.
    func place(on table: NSRect, header: CGFloat, visible: NSRect) {
        let gap = Self.gap
        let right = min(table.maxX, visible.maxX - gap)
        let above = table.minY - gap - frame.height
        let top = above >= visible.minY + gap ? above : max(table.minY, visible.minY) + header + gap
        // The pill of a narrow table at the left edge of the view goes
        // past the right edge of the table, not out of the view.
        let left = max(right - frame.width, visible.minX)
        setFrameOrigin(NSPoint(x: left.rounded(), y: top.rounded()))
        isHidden = top + frame.height + gap > table.maxY || !visible.contains(frame)
    }

    /// True for a pointer that keeps the pill of a table and can be out
    /// of the table: one on the pill (the pill of a narrow table goes
    /// past an edge of it), or in the room between the top of the pill
    /// and the top of the table, which the pointer goes through from the
    /// table to the pill.
    func holds(_ point: NSPoint, above table: NSRect) -> Bool {
        if reaches(point) { return true }
        return !isHidden && point.y < table.minY && point.y >= frame.minY - Self.slack
            && point.x >= min(table.minX, frame.minX) - Self.slack && point.x <= max(table.maxX, frame.maxX) + Self.slack
    }

    /// A button takes the press itself; the rim of the pill takes it
    /// from the page.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let control = super.hitTest(point) else { return nil }
        return pill?.hitTest(convert(point, from: superview)) ?? control
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
}

/// A small control with three dots on an edge of a table. A press opens
/// the menu at once (mouse down, as a pull-down). It has the accent color
/// only while its menu is open: the pointer on it changes nothing.
private final class HandleControl: TableControl {
    static let thickness: CGFloat = 14, length: CGFloat = 26

    var onPress: (() -> Void)?
    /// The menu of the control is open.
    var pressed: Bool {
        get { dots.pressed }
        set { dots.pressed = newValue }
    }
    private let dots: Dots

    init(vertical: Bool) {
        dots = Dots(vertical: vertical)
        let size = vertical ? NSSize(width: Self.thickness, height: Self.length) : NSSize(width: Self.length, height: Self.thickness)
        super.init(size: size, surface: Self.thickness / 2)
        fill(with: dots)
        setAccessibilityElement(true)
        setAccessibilityRole(.menuButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func mouseDown(with event: NSEvent) { onPress?() }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }

    /// The dots, and under them the accent color while the menu is open.
    private final class Dots: NSView {
        private let vertical: Bool
        var pressed = false { didSet { needsDisplay = true } }

        init(vertical: Bool) {
            self.vertical = vertical
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func draw(_ dirtyRect: NSRect) {
            if pressed {
                NSColor.controlAccentColor.setFill()
                NSBezierPath(roundedRect: bounds, xRadius: HandleControl.thickness / 2, yRadius: HandleControl.thickness / 2).fill()
            }
            (pressed ? NSColor.white : NSColor.secondaryLabelColor).setFill()
            let diameter: CGFloat = 3, step: CGFloat = 5.5
            for i in -1...1 {
                let x = bounds.midX + (vertical ? 0 : CGFloat(i) * step)
                let y = bounds.midY + (vertical ? CGFloat(i) * step : 0)
                NSBezierPath(ovalIn: NSRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter)).fill()
            }
        }
    }
}
