import AppKit
import Foundation
import HallpassCore
import Observation
import ServiceManagement
import UserNotifications

@Observable
@MainActor
final class AgentModel {
    private(set) var healthTitle = "Connecting…"
    private(set) var healthDetail = ""
    private(set) var recentAlerts: [UserAlert] = []
    private(set) var notificationsEnabled = false
    var notifyBlocks = UserDefaults.standard.object(forKey: Keys.notifyBlocks) as? Bool ?? true
    var notifyMonitor = UserDefaults.standard.object(forKey: Keys.notifyMonitor) as? Bool ?? false
    var loginItemEnabled = false

    private var alertSequence: UInt64 = 0
    private var pollTask: Task<Void, Never>?

    var menuSymbol: String {
        switch healthTitle {
        case "Protected": return "checkmark.shield"
        case "Monitoring only": return "eye"
        case "Not running": return "bolt.horizontal.circle"
        default: return "shield"
        }
    }

    func start() {
        refreshLoginItemState()
        Task { await requestNotificationAccess() }
        pollTask?.cancel()
        pollTask = Task { await pollLoop() }
    }

    func stop() {
        pollTask?.cancel()
    }

    func openMainApp() {
        let mainID = Bundle.main.bundleIdentifier?
            .replacingOccurrences(of: ".agent", with: "") ?? "com.oldsalt.hallpass"
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: mainID) {
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, _ in }
        }
    }

    func setLoginItem(_ on: Bool) {
        let service = SMAppService.loginItem(identifier: Identity.current.agentAppID)
        do {
            if on { try service.register() } else { try service.unregister() }
            loginItemEnabled = service.status == .enabled
        } catch {
            healthDetail = "Login item: \(error.localizedDescription)"
        }
    }

    func savePreferences() {
        UserDefaults.standard.set(notifyBlocks, forKey: Keys.notifyBlocks)
        UserDefaults.standard.set(notifyMonitor, forKey: Keys.notifyMonitor)
    }

    private func refreshLoginItemState() {
        loginItemEnabled = SMAppService.loginItem(identifier: Identity.current.agentAppID).status == .enabled
    }

    private func requestNotificationAccess() async {
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound])
        notificationsEnabled = granted == true
    }

    private func pollLoop() async {
        while !Task.isCancelled {
            await tick()
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func tick() async {
        switch await ControlClient.fetch(refresh: false) {
        case .success(let status?):
            apply(status)
        case .success(nil):
            healthTitle = "Not running"
            healthDetail = "The system extension is up but DNS protection is off."
        case .failure:
            healthTitle = "Not running"
            healthDetail = "Cannot reach the Hallpass extension."
        }

        switch await ControlClient.fetchAlerts(since: alertSequence) {
        case .success(let batch):
            alertSequence = batch.latestSequence
            if !batch.alerts.isEmpty {
                recentAlerts = (batch.alerts + recentAlerts).prefix(20).map { $0 }
                for alert in batch.alerts { await deliver(alert) }
            }
        case .failure:
            break
        }
    }

    private func apply(_ status: ExtensionStatus) {
        let health = status.health()
        if status.policy.monitorOnly == true, health == .ok {
            healthTitle = "Monitoring only"
        } else {
            healthTitle = switch health {
            case .ok: "Protected"
            case .degraded: "Update problem"
            case .stale: "List out of date"
            case .noList: "Not blocking"
            }
        }
        let blocked = status.counters.blockedQueries + status.counters.blockedAnswers + (status.counters.socketBlocked ?? 0)
        healthDetail = "\(blocked.formatted()) blocks · \(status.counters.queries.formatted()) DNS lookups"
    }

    private func deliver(_ alert: UserAlert) async {
        let urgent = alert.kind == .dnsBlocked || alert.kind == .socketBlocked || alert.kind == .denied
        let monitor = alert.kind == .dnsWouldBlock || alert.kind == .socketWouldBlock || alert.kind == .deniedWould
        guard notificationsEnabled else { return }
        if urgent, !notifyBlocks { return }
        if monitor, !notifyMonitor { return }

        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.subtitle
        content.sound = urgent ? .default : nil
        let request = UNNotificationRequest(identifier: "hallpass-\(alert.sequence)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private enum Keys {
        static let notifyBlocks = "hallpass.agent.notifyBlocks"
        static let notifyMonitor = "hallpass.agent.notifyMonitor"
    }
}