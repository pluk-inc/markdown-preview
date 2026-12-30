import MDCore
import UIKit

final class TaskBoxes {
    private final class Box: UIButton {
        static let reach: CGFloat = 10

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.insetBy(dx: -Self.reach, dy: -Self.reach).contains(point)
        }
    }

    var toggled: ((Int, Bool) -> Void)?

    private let core: UnsafeMutableRawPointer
    private var buffer = [mdcore_task](repeating: mdcore_task(), count: 32)
    private var shown: [Int: Box] = [:]
    private var spare: [Box] = []

    private static let empty = UIImage(systemName: "circle")
    private static let checked = UIImage(systemName: "checkmark.circle.fill")

    init(core: UnsafeMutableRawPointer) {
        self.core = core
    }

    func update(in page: UIScrollView, x: CGFloat, range: ClosedRange<CGFloat>) {
        var count = mdcore_tasks(core, range.lowerBound, range.upperBound, &buffer, buffer.count)
        if count > buffer.count {
            buffer = [mdcore_task](repeating: mdcore_task(), count: count)
            count = min(mdcore_tasks(core, range.lowerBound, range.upperBound, &buffer, count), count)
        }
        let tasks = buffer[..<count]
        let lines = Set(tasks.map(\.line))
        for (line, box) in shown where !lines.contains(line) {
            box.isHidden = true
            spare.append(box)
            shown[line] = nil
        }
        for task in tasks {
            let box = shown[task.line] ?? spare.popLast() ?? makeBox(in: page)
            shown[task.line] = box
            box.tag = task.line
            box.isHidden = false
            box.isSelected = task.checked
            box.tintColor = task.checked ? .tintColor : .tertiaryLabel
            box.frame = CGRect(x: x + task.x, y: task.y, width: task.size, height: task.size)
        }
    }

    private func makeBox(in page: UIScrollView) -> Box {
        let box = Box(type: .custom)
        box.setBackgroundImage(Self.empty, for: .normal)
        box.setBackgroundImage(Self.checked, for: .selected)
        box.accessibilityLabel = String(localized: "Checkbox")
        box.addAction(UIAction { [weak self, weak box] _ in
            if let box { self?.toggled?(box.tag, !box.isSelected) }
        }, for: .touchUpInside)
        page.addSubview(box)
        return box
    }
}
