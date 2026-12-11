import Foundation

/// The app's name and version as the General pane writes them, such as `Marfa Browser 0.1`.
enum AppVersion {
    static func line(info: [String: Any]? = Bundle.main.infoDictionary) -> String {
        let name =
            (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String) ?? Words.appName.string
        guard let version = info?["CFBundleShortVersionString"] as? String, !version.isEmpty else { return name }
        return "\(name) \(version)"
    }
}
