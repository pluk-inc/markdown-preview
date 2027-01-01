import UIKit

final class ViewPool<View: UIView> {
    private var shown: [Int: View] = [:]
    private var spare: [View] = []
    private let make: () -> View

    init(make: @escaping () -> View) {
        self.make = make
    }

    func show(_ ids: [Int], in parent: UIView, _ place: (Int, View) -> Void) {
        let wanted = Set(ids)
        for (id, view) in shown where !wanted.contains(id) {
            view.isHidden = true
            spare.append(view)
            shown[id] = nil
        }
        for (index, id) in ids.enumerated() {
            let view = shown[id] ?? spare.popLast() ?? make()
            if view.superview == nil { parent.addSubview(view) }
            shown[id] = view
            view.tag = id
            view.isHidden = false
            place(index, view)
        }
    }
}

func coreList<Item>(of item: Item, into buffer: inout [Item], _ read: (UnsafeMutablePointer<Item>, Int) -> Int) -> ArraySlice<Item> {
    var count = buffer.withUnsafeMutableBufferPointer { read($0.baseAddress!, $0.count) }
    if count > buffer.count {
        buffer = [Item](repeating: item, count: count)
        count = buffer.withUnsafeMutableBufferPointer { min(read($0.baseAddress!, $0.count), $0.count) }
    }
    return buffer[..<max(count, 0)]
}
