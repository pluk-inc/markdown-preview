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
        let split = DocumentSplitViewController(sidebar: controller.sidebar, page: UINavigationController(rootViewController: controller))
        split.delegate = controller
        split.widthDidChange = { [controller] in controller.widthDidChange() }
        window.rootViewController = split
        window.makeKeyAndVisible()
        split.follow(window)
        self.window = window
        if let name = UserDefaults.standard.string(forKey: "document") {
            controller.open(.documentsDirectory.appending(path: name))
        }
        self.scene(scene, openURLContexts: options.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url, url.isFileURL { controller.open(url) }
    }
}
