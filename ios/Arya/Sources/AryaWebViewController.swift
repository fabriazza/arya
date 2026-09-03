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
    }

    override func visitableDidRender() {
        super.visitableDidRender()
        updateNativeChromeAfterRender()
    }

    private func updateNativeChromeAfterRender() {
        (tabBarController as? AryaTabBarController)?.updateChromeVisibility(for: currentVisitableURL)

        // Web content provides its own bottom clearance. Native contentInset
        // created artificial scroll range on empty pages, while UIScrollView
        // bounce looked like horizontal document overflow even when DOM width
        // matched viewport exactly.
        guard let scrollView = visitableView.webView?.scrollView else { return }
        scrollView.bounces = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.isDirectionalLockEnabled = true

        var contentInset = scrollView.contentInset
        contentInset.left = 0
        contentInset.right = 0
        contentInset.bottom = 0
        scrollView.contentInset = contentInset

        var indicatorInsets = scrollView.verticalScrollIndicatorInsets
        indicatorInsets.bottom = 0
        scrollView.verticalScrollIndicatorInsets = indicatorInsets

        // Empty pages should not own a pan gesture at all. Re-enable it only
        // when document is genuinely taller than visible WebView.
        DispatchQueue.main.async {
            var contentSize = scrollView.contentSize
            contentSize.width = scrollView.bounds.width
            scrollView.contentSize = contentSize
            scrollView.isScrollEnabled = contentSize.height > scrollView.bounds.height + 1
        }
    }
}
