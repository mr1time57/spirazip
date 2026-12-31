import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted when another app opens a document with SpiraZip ("Open in SpiraZip").
    static let spiraZipOpenURL = Notification.Name("SpiraZipOpenURL")
}

/// Receives document-open events from Files, Safari, Telegram, Mail and friends.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        NotificationCenter.default.post(name: .spiraZipOpenURL, object: url)
        return true
    }
}

@main
struct SpiraZipApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "fa_IR"))
                .tint(Theme.accent)
        }
    }
}
