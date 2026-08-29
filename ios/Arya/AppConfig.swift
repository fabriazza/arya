import Foundation

/// Reads the Rails dev server base URL from Info.plist (`AryaServerURL`,
/// set in `project.yml`) - see PLAN.md "Base URL" / README "Mobile shells"
/// for how to point this at localhost (Simulator), a LAN IP (real device
/// over USB), or a deployed host later.
enum AppConfig {
    static var railsBaseURL: URL {
        guard
            let urlString = Bundle.main.object(forInfoDictionaryKey: "AryaServerURL") as? String,
            let url = URL(string: urlString)
        else {
            fatalError("AryaServerURL is missing/invalid in Info.plist")
        }
        return url
    }
}
