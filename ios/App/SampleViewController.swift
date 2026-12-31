import UIKit

final class SampleViewController: UIViewController {
    private let pageView = PageView()

    override func loadView() { view = pageView }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.style = .browser
        navigationItem.trailingItemGroups = [
            UIBarButtonItem(title: String(localized: "Samples"), image: UIImage(systemName: "doc.text"), menu: samplesMenu())
                .creatingFixedGroup(),
        ]
        let name = UserDefaults.standard.string(forKey: "sample") ?? "full"
        if let url = samples.first(where: { $0.deletingPathExtension().lastPathComponent == name }) ?? samples.first { show(url) }
    }

    private var samples: [URL] {
        (Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "samples") ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func samplesMenu() -> UIMenu {
        UIMenu(children: samples.map { url in
            UIAction(title: url.lastPathComponent) { [weak self] _ in self?.show(url) }
        })
    }

    private func show(_ url: URL) {
        guard let markdown = try? Data(contentsOf: url) else { return }
        title = url.deletingPathExtension().lastPathComponent
        pageView.open(markdown)
    }
}
