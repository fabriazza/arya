import HotwireNative
import UIKit

/// Single view controller class used for every page (see AppDelegate's
/// `Hotwire.config.defaultViewController` assignment).
///
/// Always hides Hotwire Native's own per-tab navigation bar - navigation is
/// entirely through AryaTabBarController's bottom tab bar + "+" button
/// instead, for a fully native-feeling shell rather than
/// web-content-under-a-browser-chrome-bar (mirrors the Android shell's
/// AryaWebFragment).
///
/// Also tells the ancestor AryaTabBarController (if any - there isn't one
/// before the tab bar root is installed, see SceneDelegate) to hide its own
/// chrome on the Devise auth screens, via `visitableDidRender()` rather
/// than only `viewWillAppear`, because Devise's sign-in-required redirect
/// happens in-place within the same view controller instance, not as a
/// new visit proposal/new view controller.
final class AryaWebViewController: HotwireWebViewController {
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        updateTabBarChrome()
    }

    override func visitableDidRender() {
        super.visitableDidRender()
        updateTabBarChrome()
    }

    private func updateTabBarChrome() {
        (tabBarController as? AryaTabBarController)?.updateChromeVisibility(for: currentVisitableURL)
    }
}
