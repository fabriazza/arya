import HotwireNative
import UIKit

// Thin Hotwire Native shell - see PLAN.md Phase 4 "Two new native shell
// projects". All product logic (Memo model, views, controllers, background
// jobs) lives in the Rails app; this project only exists to host a
// `WKWebView` via Hotwire Native's `Navigator` and register the Phase 4
// bridge components (native STT/LLM/OCR/document-extraction), each of
// which only acts for `privacy_mode: local` memos - see
// app/javascript/controllers/bridge/*.js on the Rails side for the
// matching web halves and the wire protocol each component speaks.
@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        Hotwire.registerBridgeComponents([
            RecorderComponent.self,
            LocalCategorizerComponent.self,
            ImagePickerComponent.self,
            DocumentPickerComponent.self,
            LocalLinkFetcherComponent.self,
            SyncComponent.self,
            PrivacyTransitionComponent.self,
            SemanticSearchComponent.self
        ])

        // See AryaWebViewController/ImmersivePaths - hides the native
        // title bar on the Devise auth screens for a splash->login flow
        // that reads as one continuous immersive screen.
        Hotwire.config.defaultViewController = { url in
            AryaWebViewController(url: url)
        }

        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}
