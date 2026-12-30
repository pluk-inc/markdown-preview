import MDCore
import UIKit

final class TaskBoxes {
    private let core: UnsafeMutableRawPointer
    private var buffer = [mdcore_task](repeating: mdcore_task(), count: 32)
    private var shown: [Int: UIImageView] = [:]
    private var spare: [UIImageView] = []
    private var covered: (range: ClosedRange<CGFloat>, revision: Int, x: CGFloat)?

    private static let empty = UIImage(systemName: "circle")
    private static let checked = UIImage(systemName: "checkmark.circle.fill")

    init(core: UnsafeMutableRawPointer) {
        self.core = core
    }

    func update(in page: UIScrollView, x: CGFloat, revision: Int) {
        let height = page.bounds.height, y = page.contentOffset.y
        if let covered, covered.revision == revision, covered.x == x,
           covered.range.contains(y - height / 4), covered.range.contains(y + height * 1.25) { return }
        let range = (y - height)...(y + height * 2)
        covered = (range, revision, x)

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
            let box = shown[task.line] ?? spare.popLast() ?? {
                let box = UIImageView()
                box.contentMode = .scaleAspectFit
                page.addSubview(box)
                return box
            }()
            shown[task.line] = box
            box.isHidden = false
            box.image = task.checked ? Self.checked : Self.empty
            box.tintColor = task.checked ? .tintColor : .tertiaryLabel
            box.frame = CGRect(x: x + task.x, y: task.y, width: task.size, height: task.size)
        }
    }
}
