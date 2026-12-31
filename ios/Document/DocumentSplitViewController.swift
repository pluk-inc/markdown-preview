import UIKit

final class DocumentSplitViewController: UISplitViewController {
    private var resizes = 0

    var isResizing: Bool { resizes > 0 }

    override func willTransition(to traits: UITraitCollection, with coordinator: any UIViewControllerTransitionCoordinator) {
        follow(coordinator)
        super.willTransition(to: traits, with: coordinator)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        follow(coordinator)
        super.viewWillTransition(to: size, with: coordinator)
    }

    private func follow(_ coordinator: any UIViewControllerTransitionCoordinator) {
        resizes += 1
        coordinator.animate(alongsideTransition: nil) { _ in self.resizes -= 1 }
    }
}
