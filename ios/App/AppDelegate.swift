import UIKit

extension Notification.Name {
    /// 由 YadaFlow 启动地址触发，交给主界面自动启动 CarPlay。
    static let carwithinAutoStart = Notification.Name("CarWithinAutoStart")
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Receiver", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let navigation = UINavigationController(rootViewController: ReceiverViewController())
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.titleTextAttributes = [.foregroundColor: UIColor.label]
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        navigation.navigationBar.tintColor = .systemBlue
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        self.window = window
        handle(connectionOptions.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        handle(URLContexts)
    }

    /// 个人自动化通过 yadaflow://start 启动投屏。此前设置的 yadeadash 地址仍可用。
    private func handle(_ contexts: Set<UIOpenURLContext>) {
        let shouldStart = contexts.contains { context in
            guard let scheme = context.url.scheme?.lowercased() else { return false }
            return (scheme == "yadaflow" || scheme == "yadeadash") && context.url.host?.lowercased() == "start"
        }
        guard shouldStart else { return }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .carwithinAutoStart, object: nil)
        }
    }
}
