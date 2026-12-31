import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let controller = DocumentViewController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let page = UINavigationController(rootViewController: controller)
        window.rootViewController = UIDevice.current.userInterfaceIdiom == .pad ? split(page) : page
        window.makeKeyAndVisible()
        self.window = window
        if let name = UserDefaults.standard.string(forKey: "document") {
            controller.open(.documentsDirectory.appending(path: name))
        }
        self.scene(scene, openURLContexts: options.urlContexts)
    }

    private func split(_ page: UINavigationController) -> UISplitViewController {
        let split = DocumentSplitViewController(style: .doubleColumn)
        split.preferredSplitBehavior = .tile
        split.preferredDisplayMode = .secondaryOnly
        split.preferredPrimaryColumnWidth = 260
        split.presentsWithGesture = false
        split.displayModeButtonVisibility = .always
        split.delegate = controller
        split.setViewController(controller.sidebar, for: .primary)
        split.setViewController(page, for: .secondary)
        return split
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url, url.isFileURL { controller.open(url) }
    }
}
