import AppKit
import AEOTCore
import UserNotifications

/// macOS notifications when a long command finishes in a tab the user isn't watching.
/// Clicking one shows that tab.
@MainActor
final class CommandNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CommandNotifier()
    /// Preferences → Session → "Notify when a long command finishes" (on by default).
    static let enabledKey = "notifyLongCommands"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var authorizationAsked = false

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    func commandFinished(in session: TerminalSession, command: String?, exitCode: Int32?, duration: TimeInterval) {
        guard Self.isEnabled else { return }
        let store = TabStore.allStores.first { $0.sessions[session.id] != nil }
        let watching = NSApp.isActive && store?.window?.isKeyWindow == true && store?.selectedSession === session
        guard CommandNotice.shouldNotify(duration: duration, userIsWatchingTab: watching) else { return }
        // Commands can hold secrets (tokens in arguments): hide the tab's env values.
        let secrets = Redactor.secretValues(session.environment.variables + (session.inheritedEnvironment?.variables ?? []))
        let text = CommandNotice.text(command: command.map { Redactor.redact($0, secrets: secrets) }, exitCode: exitCode,
                                      duration: duration, tab: session.title)
        #if DEBUG
        if DebugDriver.isRunning { print("[driver] notify \(text.title) | \(text.body)"); return }
        #endif
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.userInfo = ["session": session.id.uuidString]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()
        if authorizationAsked {
            center.add(request)
        } else {
            authorizationAsked = true
            center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                if granted { center.add(request) }
            }
        }
    }

    // Shown even while AEOT is in front (the user may be in another tab or window).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = (response.notification.request.content.userInfo["session"] as? String).flatMap(UUID.init(uuidString:))
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let id, let store = TabStore.allStores.first(where: { $0.sessions[id] != nil }) {
                    store.select(id)
                    store.window?.makeKeyAndOrderFront(nil)
                }
                NSApp.activate(ignoringOtherApps: true)
            }
            completionHandler()
        }
    }
}
