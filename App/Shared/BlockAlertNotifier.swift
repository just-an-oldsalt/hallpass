import AppKit
import Foundation
import HallpassCore
import Synchronization
import UserNotifications

/// macOS notifications for local block alerts (Agent and main app).
enum BlockAlertNotifier {
    static let notifyBlocksKey = "hallpass.agent.notifyBlocks"
    static let notifyMonitorKey = "hallpass.agent.notifyMonitor"
    private static let coalesceSeconds: TimeInterval = 5
    private static let lastBanner = Mutex<(key: String, at: Date)?>(nil)

    static var notifyBlocks: Bool {
        UserDefaults.standard.object(forKey: notifyBlocksKey) as? Bool ?? true
    }

    static var notifyMonitor: Bool {
        UserDefaults.standard.object(forKey: notifyMonitorKey) as? Bool ?? false
    }

    static func setNotifyBlocks(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: notifyBlocksKey)
    }

    static func setNotifyMonitor(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: notifyMonitorKey)
    }

    static func requestAccessIfNeeded() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    static func shouldDeliver(_ alert: UserAlert) -> Bool {
        let urgent = alert.kind == .dnsBlocked || alert.kind == .socketBlocked || alert.kind == .denied
        let monitor = alert.kind == .dnsWouldBlock || alert.kind == .socketWouldBlock || alert.kind == .deniedWould
        if urgent { return notifyBlocks }
        if monitor { return notifyMonitor }
        return false
    }

    static func deliver(_ alert: UserAlert) async {
        guard shouldDeliver(alert) else { return }
        let fingerprint = "\(alert.kind.rawValue)|\(alert.subtitle)|\(alert.ruleName ?? "")"
        let now = Date()
        let skip = lastBanner.withLock { state -> Bool in
            if let state, state.key == fingerprint, now.timeIntervalSince(state.at) < coalesceSeconds { return true }
            return false
        }
        if skip { return }
        lastBanner.withLock { $0 = (fingerprint, now) }

        let urgent = alert.kind == .dnsBlocked || alert.kind == .socketBlocked || alert.kind == .denied
        let content = UNMutableNotificationContent()
        content.title = alert.title
        var body = alert.subtitle
        if let rule = alert.ruleName, !rule.isEmpty {
            body += " (\(rule))"
        }
        content.body = body
        content.sound = urgent ? .default : nil
        let request = UNNotificationRequest(identifier: "hallpass-\(alert.sequence)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}