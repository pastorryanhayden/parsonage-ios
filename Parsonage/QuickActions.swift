import SwiftUI
import UIKit

/// Where the Home Screen sends you: the long-press "New Journal Entry" quick
/// action on the app icon, the journal widget (parsonage://journal/new) and
/// the Today widget (parsonage://today). A request made before sign-in waits
/// until a family is showing.
@Observable @MainActor
final class AppRouter {
    static let shared = AppRouter()

    static let newEntryURL = URL(string: "parsonage://journal/new")!
    static let newEntryShortcut = "com.haydenindustries.parsonage.new-journal-entry"

    var wantsNewJournalEntry = false
    var wantsToday = false

    @discardableResult
    func open(_ url: URL) -> Bool {
        guard url.scheme == "parsonage" else { return false }
        switch url.host() {
        case "journal":
            if url.path() == "/new" { wantsNewJournalEntry = true }
            return true
        case "today":
            wantsToday = true
            return true
        default:
            return false
        }
    }

    @discardableResult
    func perform(_ shortcut: UIApplicationShortcutItem) -> Bool {
        guard shortcut.type == Self.newEntryShortcut else { return false }
        wantsNewJournalEntry = true
        return true
    }
}

/// SwiftUI has no hook for Home Screen quick actions, so a small app and
/// scene delegate pass them to the router: at launch, and while running.
final class ParsonageAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let shortcut = options.shortcutItem {
            AppRouter.shared.perform(shortcut)
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = ParsonageSceneDelegate.self
        return configuration
    }
}

final class ParsonageSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(AppRouter.shared.perform(shortcutItem))
    }
}
