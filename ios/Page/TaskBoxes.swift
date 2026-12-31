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
    private lazy var pool = ViewPool<Box> { [weak self] in
        let box = Box(type: .custom)
        box.setBackgroundImage(TaskBoxes.image(checked: false), for: .normal)
        box.setBackgroundImage(TaskBoxes.image(checked: true), for: .selected)
        box.accessibilityLabel = String(localized: "Checkbox")
        box.addAction(UIAction { [weak box] _ in
            if let box { self?.toggled?(box.tag, !box.isSelected) }
        }, for: .touchUpInside)
        return box
    }

    nonisolated static func image(checked: Bool) -> UIImage { UIImage(systemName: checked ? "checkmark.circle.fill" : "circle")! }

    init(core: UnsafeMutableRawPointer) {
        self.core = core
    }

    func update(in page: UIScrollView, x: CGFloat, range: ClosedRange<CGFloat>) {
        let tasks = coreList(of: mdcore_task(), into: &buffer) { mdcore_tasks(core, range.lowerBound, range.upperBound, $0, $1) }
        pool.show(tasks.map(\.line), in: page) { index, box in
            let task = tasks[index]
            box.isSelected = task.checked
            box.tintColor = task.checked ? .tintColor : .tertiaryLabel
            box.frame = CGRect(x: x + task.x, y: task.y, width: task.size, height: task.size)
        }
    }
}
