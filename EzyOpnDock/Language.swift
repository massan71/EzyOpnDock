import AppKit
import Foundation

/// A text of the app in the chosen language. The keys are the Italian texts.
func tr(_ text: LocalizedStringResource) -> String { String(localized: text) }

/// Fixed texts written by EzyOpn, which answers in Italian: translated when they are in the
/// "Server" table, otherwise left as they are.
func fromServer(_ text: String) -> String { text.isEmpty ? "" : Bundle.main.localizedString(forKey: text, value: text, table: "Server") }

/// The language chosen for this app only, as System Settings → Language & Region → Apps does.
/// macOS reads it at launch, so a change needs a restart of the app.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "", italian = "it", english = "en"
    var id: String { rawValue }

    private static let key = "AppleLanguages"
    /// Language the app is running in
    static var running: String { Bundle.main.preferredLocalizations.first ?? "en" }

    static var chosen: AppLanguage {
        get {
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }?[key] as? [String]
            return own?.first.flatMap { AppLanguage(rawValue: String($0.prefix(2))) } ?? .system
        }
        set {
            if newValue == .system { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set([newValue.rawValue], forKey: key) }
        }
    }

    @MainActor
    static func relaunch() {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, error in
            if error == nil { Task { @MainActor in NSApp.terminate(nil) } }
        }
    }
}
