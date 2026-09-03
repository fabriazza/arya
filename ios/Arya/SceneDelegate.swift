import HotwireNative
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    // See AryaTabBarController - two tabs (Memos, Settings), each with its
    // own Navigator, plus a "+" button for creating a new memo. Handles
    // hiding its own chrome on the Devise auth screens itself (there's no
    // separate "logged out" root controller).
    private lazy var tabBarController = AryaTabBarController()

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabBarController
        window.makeKeyAndVisible()
        self.window = window
    }
}
