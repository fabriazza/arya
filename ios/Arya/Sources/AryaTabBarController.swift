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
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .bold))
        config.baseForegroundColor = .black

        let button = GradientButton(configuration: config)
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
    }
}
