import HotwireNative
import UIKit

/// The app's root UI once inside the main app (post-login) - two real tabs
/// (Memos, Settings), each with its own Navigator/session, plus a round
/// "+" button floating above the tab bar's center that always creates a
/// new memo on whichever tab is currently active (it's an action, not a
/// third persistent tab - mirrors the Android shell's BottomAppBar+FAB in
/// MainActivity/activity_main.xml).
///
/// Also owns hiding/showing its own tab bar + the "+" button on the Devise
/// auth screens (see `updateChromeVisibility`), since those routes render
/// inside whichever tab's navigator happened to trigger the
/// sign-in-required redirect - there's no separate "logged out" root.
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

    private lazy var newMemoButton: UIButton = {
        // Deliberately *not* UIButton.Configuration here - configuration-
        // based images are known to sometimes not paint on first layout for
        // custom UIButton subclasses until a later state/config update
        // fires, which reads as "the + is missing" on a button that's
        // otherwise visible (its gradient background is drawn directly in
        // GradientButton.layoutSubviews, unrelated to Configuration). Plain
        // setImage(_:for:) always renders immediately.
        let button = GradientButton(frame: .zero)
        let image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .bold))?
            .withTintColor(.black, renderingMode: .alwaysOriginal)
        button.setImage(image, for: .normal)
        button.imageView?.contentMode = .center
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

        view.addSubview(newMemoButton)
        NSLayoutConstraint.activate([
            newMemoButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            newMemoButton.centerYAnchor.constraint(equalTo: tabBar.topAnchor, constant: 2),
            newMemoButton.widthAnchor.constraint(equalToConstant: 56),
            newMemoButton.heightAnchor.constraint(equalToConstant: 56)
        ])
    }

    @objc private func newMemoTapped() {
        let url = AppConfig.railsBaseURL.appendingPathComponent("memos/new")
        activeNavigator.route(url)
    }

    /// Called by AryaWebViewController on every page as it renders/appears.
    func updateChromeVisibility(for url: URL) {
        let hidden = ImmersivePaths.matches(url)
        tabBar.isHidden = hidden
        newMemoButton.isHidden = hidden

        if !hidden {
            refreshTabsStuckOnAuthScreen()
        }
    }

    /// Both tabs start their navigators immediately at launch (see `load`
    /// above), so while signed out both land independently on
    /// /users/sign_in. `Navigator.start()` only ever performs that initial
    /// visit once (see HotwireNative's Navigator.swift) and reselecting a
    /// tab doesn't refetch it - so after signing in on whichever tab is
    /// visible, the *other* tab is still stuck showing its stale,
    /// pre-login sign-in page. Once any tab renders past an auth screen
    /// (i.e. this is called with `hidden == false`), force any other tab
    /// still parked on an auth screen to reload now that the session
    /// cookie is set.
    private func refreshTabsStuckOnAuthScreen() {
        for tab in [Self.memosTab, Self.settingsTab] {
            guard let candidate = navigator(for: tab), candidate !== activeNavigator else { continue }
            if let currentURL = candidate.session.topmostVisitable?.currentVisitableURL,
               ImmersivePaths.matches(currentURL) {
                candidate.reload()
            }
        }
    }
}
