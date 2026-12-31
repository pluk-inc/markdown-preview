import UIKit

final class DocumentSplitViewController: UISplitViewController {
    var widthDidChange: (() -> Void)?
    private(set) var isNarrow = false
    private var resizes = 0

    var isResizing: Bool { resizes > 0 }

    init(sidebar: UIViewController, page: UIViewController) {
        super.init(style: .doubleColumn)
        traitOverrides.horizontalSizeClass = .regular
        preferredDisplayMode = .secondaryOnly
        displayModeButtonVisibility = .always
        setViewController(sidebar, for: .primary)
        setViewController(page, for: .secondary)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func follow(_ window: UIWindow) {
        updateWidth(in: window)
        window.registerForTraitChanges([UITraitHorizontalSizeClass.self]) { [weak self] (window: UIWindow, _) in
            self?.updateWidth(in: window)
        }
    }

    private func updateWidth(in window: UIWindow) {
        isNarrow = UIDevice.current.userInterfaceIdiom == .phone || window.traitCollection.horizontalSizeClass == .compact
        preferredSplitBehavior = isNarrow ? .overlay : .tile
        preferredPrimaryColumnWidth = isNarrow ? 300 : 260
        presentsWithGesture = isNarrow
        viewController(for: .secondary)?.traitOverrides.horizontalSizeClass = isNarrow ? .compact : .regular
        widthDidChange?()
    }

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
