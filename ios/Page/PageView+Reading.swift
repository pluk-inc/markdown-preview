import MDCore
import UIKit

extension PageView {
    @objc func pageTapped(_ tap: UITapGestureRecognizer) {
        if mdcore_has_selection(core) {
            changeSelection {
                mdcore_select_none(core)
                caretDidMove()
            }
            return
        }
        let point = tap.location(in: self), x = point.x - pageX, y = point.y
        if mdcore_fold_toggle(core, x, y, !UIAccessibility.isReduceMotionEnabled) {
            pageDidChange()
            return
        }
        var number = 0, isDefinition = false
        if mdcore_note_at(core, x, y, &number, &isDefinition) {
            followNote(number, isDefinition: isDefinition, at: point)
        } else if let link = coreText({ mdcore_link_at(core, x, y, $0) }) {
            linkTapped?(link)
        } else {
            pictures.open(at: CGPoint(x: x, y: y)) { [weak self] in self?.pictureTapped?($0, $1) }
        }
    }

    private func followNote(_ number: Int, isDefinition: Bool, at point: CGPoint) {
        if isDefinition, let back = noteReturns.removeValue(forKey: number) {
            scroll(toOffset: back)
            return
        }
        let start = contentOffset.y
        let isOnPage = scroll(toPlace: { [core] in mdcore_note_top(core, number, isDefinition ? 1 : 0, &$0) })
        if isOnPage {
            if !isDefinition { noteReturns[number] = start }
        } else if let text = coreText({ mdcore_note_text(core, number, $0) }) {
            noteTapped?(text, CGRect(origin: point, size: .zero).insetBy(dx: -8, dy: -8))
        }
    }

    func scroll(toFragment fragment: String) {
        let name = Array(fragment.utf8)
        let isAnchor = scroll(toPlace: { [core] in mdcore_anchor_top(core, name, name.count, &$0) })
        if isAnchor { return }
        switch MarkdownLinkTarget.place(forFragment: fragment, titles: headings.map(\.title)) {
        case .heading(let index): scroll(toHeading: index)
        case .top: scroll(toOffset: offsetRange.lowerBound)
        case nil: break
        }
    }

    func setTask(onLine line: Int, checked: Bool) {
        guard !isLocked else { return }
        inputDelegate?.textWillChange(self)
        let changed = mdcore_set_task_checked(core, line, checked)
        inputDelegate?.textDidChange(self)
        guard changed else { return }
        pageDidChange()
        caretDidChange?()
        sourceDidChange?()
    }

    private func coreText(_ read: (UnsafeMutablePointer<Int>) -> UnsafePointer<CChar>?) -> String? {
        var length = 0
        return read(&length).map { String(decoding: UnsafeRawBufferPointer(start: $0, count: length), as: UTF8.self) }
    }
}
