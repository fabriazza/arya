import HotwireNative
import UIKit

/// The app's root UI once inside the main app (post-login) - two real tabs
/// (Memos, Settings), each with its own Navigator/session, plus a round
/// "+" button floating above the tab bar's center that always creates a
/// new memo on whichever tab is currently active (it's an action, not a
/// third persistent tab - mirrors Android shell's centered gradient action
/// button in MainActivity/activity_main.xml).
///
/// Also owns hiding/showing its own tab bar + the "+" button on Devise
/// auth screens (see `updateChromeVisibility`). Settings loads lazily so it
/// cannot race Memos during authentication or retain a pre-login page.
final class AryaTabBarController: HotwireTabBarController {
    static let memosTab = HotwireTab(
        id: "memos",
        title: "Memos",
        image: UIImage(systemName: "waveform"),
        url: AppConfig.railsBaseURL
    )

    static let settingsTab = HotwireTab(
        id: "settings",
        title: "Settings",
        image: UIImage(systemName: "gearshape"),
        url: AppConfig.railsBaseURL.appendingPathComponent("settings")
    )

    private lazy var tabSelectionDelegate = AryaTabSelectionDelegate(owner: self)
    private var refreshedTabsForCurrentAuthentication = false

    private lazy var newMemoButton: UIButton = {
        // GradientButton draws both background and plus glyph itself, avoiding
        // intermittent UIButton/SF Symbol first-render failures.
        let button = GradientButton(frame: .zero)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.25
        button.layer.shadowRadius = 8
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.addTarget(self, action: #selector(newMemoTapped), for: .touchUpInside)
        return button
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        load([Self.memosTab, Self.settingsTab])
        delegate = tabSelectionDelegate

        // Keep app chrome out of initial unauthenticated transition. It becomes
        // visible only after a non-auth page has actually rendered.
        tabBar.isHidden = true
        newMemoButton.isHidden = true
        view.addSubview(newMemoButton)
        NSLayoutConstraint.activate([
            newMemoButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            newMemoButton.centerYAnchor.constraint(equalTo: tabBar.topAnchor, constant: 2),
            newMemoButton.widthAnchor.constraint(equalToConstant: 56),
            newMemoButton.heightAnchor.constraint(equalToConstant: 56)
        ])
    }

    @objc private func newMemoTapped() {
        // New Memo belongs to Memos context. Always move to that navigator
        // first so returning through Memos cannot switch to another session.
        if #available(iOS 18.0, *),
           let memosUITab = tabs.first(where: { $0.identifier == Self.memosTab.id }) {
            selectedTab = memosUITab
        } else {
            selectedIndex = 0
        }

        guard let memosNavigator = navigator(for: Self.memosTab) else { return }
        memosNavigator.start()
        memosNavigator.route(AppConfig.railsBaseURL.appendingPathComponent("memos/new"))
    }

    fileprivate func routeSelectedTabToRoot(isSettings: Bool) {
        activeNavigator.start()
        let url = isSettings
            ? AppConfig.railsBaseURL.appendingPathComponent("settings")
            : AppConfig.railsBaseURL
        activeNavigator.route(url)
    }

    /// Called by AryaWebViewController on every page as it renders/appears.
    func updateChromeVisibility(for url: URL) {
        let hidden = ImmersivePaths.matches(url)
        tabBar.isHidden = hidden
        newMemoButton.isHidden = hidden

        if hidden {
            refreshedTabsForCurrentAuthentication = false
        } else if !refreshedTabsForCurrentAuthentication {
            refreshedTabsForCurrentAuthentication = true
            refreshInitializedInactiveTabsAfterLogin()
        }
    }

    /// Refresh every already-started inactive tab once after authentication.
    /// Checking its current URL was insufficient because Hotwire can retain the
    /// protected proposal URL while displaying Devise's redirected login HTML.
    private func refreshInitializedInactiveTabsAfterLogin() {
        for tab in [Self.memosTab, Self.settingsTab] {
            guard let candidate = navigator(for: tab), candidate !== activeNavigator else { continue }
            if candidate.session.webView.url != nil {
                candidate.reload()
            }
        }
    }
}

private final class AryaTabSelectionDelegate: NSObject, UITabBarControllerDelegate {
    private weak var owner: AryaTabBarController?

    init(owner: AryaTabBarController) {
        self.owner = owner
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        owner?.routeSelectedTabToRoot(isSettings: viewController.tabBarItem.title == "Settings")
    }

    @available(iOS 18.0, *)
    func tabBarController(
        _ tabBarController: UITabBarController,
        didSelectTab selectedTab: UITab,
        previousTab: UITab?
    ) {
        owner?.routeSelectedTabToRoot(isSettings: selectedTab.identifier == AryaTabBarController.settingsTab.id)
    }
}
