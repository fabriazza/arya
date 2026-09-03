import Foundation

/// URL paths that get the immersive (no native title bar) treatment - the
/// Devise auth screens, which use the branded centered-card layout (see
/// `app/views/layouts/devise.html.erb` and `app/views/devise/*` on the Rails
/// side). Kept as simple regexes here (mirrors
/// android/app/src/main/assets/json/path_configuration.json's rule) rather
/// than routing through Hotwire's `PathConfiguration`, since
/// `Hotwire.config.defaultViewController` already gives us a direct
/// `URL -> VisitableViewController` hook - see AppDelegate.swift.
enum ImmersivePaths {
    private static let patterns = [
        "^/users/sign_in$",
        "^/users/sign_up$",
        "^/users/password(/|$)",
        "^/users/confirmation(/|$)",
        "^/users/unlock(/|$)",
    ]

    static func matches(_ url: URL) -> Bool {
        let path = url.path
        return patterns.contains { pattern in
            (try? NSRegularExpression(pattern: pattern))?
                .firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
        }
    }
}
