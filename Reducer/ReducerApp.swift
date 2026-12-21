import Observation
import SwiftUI
import UIKit
import UserNotifications

enum LogKind: String, Identifiable {
    case temperature, medicine

    var id: Self { self }
    var title: String { self == .temperature ? "Log temperature" : "Log medicine" }
    var icon: String { self == .temperature ? "thermometer.medium" : "pills" }
}

@MainActor @Observable
final class AppRoutes {
    static let shared = AppRoutes()

    enum Destination: Equatable {
        case log(LogKind)
        case child(UUID)
    }

    struct Request: Equatable {
        let id = UUID()
        let destination: Destination
    }

    var request: Request?

    func shortcut(_ item: UIApplicationShortcutItem) -> Bool {
        guard let kind = LogKind(rawValue: item.type) else { return false }
        request = Request(destination: .log(kind))
        return true
    }

    func openChild(_ id: UUID) {
        request = Request(destination: .child(id))
    }
}

@MainActor
final class ReducerAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = ReducerSceneDelegate.self
        return configuration
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let value = response.notification.request.content.userInfo["childID"] as? String,
              let id = UUID(uuidString: value) else { return }
        await AppRoutes.shared.openChild(id)
    }
}

@MainActor
final class ReducerSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem {
            _ = AppRoutes.shared.shortcut(item)
        }
    }

    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool {
        AppRoutes.shared.shortcut(item)
    }
}

@main
struct ReducerApp: App {
    @UIApplicationDelegateAdaptor(ReducerAppDelegate.self) private var appDelegate
    @State private var store = FeverStore()
    @State private var timers = SystemTimers()

    var body: some Scene {
        WindowGroup {
            DashboardView(store: store, timers: timers)
                .preferredColorScheme(.dark)
        }
    }
}
