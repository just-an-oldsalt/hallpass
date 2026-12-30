import Foundation
import HallpassCore
import UserNotifications

/// macOS notifications for local block alerts (Agent and main app).
enum BlockAlertNotifier {
    static let notifyBlocksKey = "hallpass.agent.notifyBlocks"
    static let notifyMonitorKey = "hallpass.agent.notifyMonitor"

    static var notifyBlocks: Bool {
        UserDefaults.standard.object(forKey: notifyBlocksKey) as? Bool ?? true
    }

    static var notifyMonitor: Bool {
        UserDefaults.standard.object(forKey: notifyMonitorKey) as? Bool ?? false
    }

    static func requestAccessIfNeeded() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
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
        let urgent = alert.kind == .dnsBlocked || alert.kind == .socketBlocked || alert.kind == .denied
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.subtitle
        content.sound = urgent ? .default : nil
        let request = UNNotificationRequest(identifier: "hallpass-\(alert.sequence)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}