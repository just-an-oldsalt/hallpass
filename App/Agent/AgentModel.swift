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
    var notifyBlocks: Bool {
        get { BlockAlertNotifier.notifyBlocks }
        set { UserDefaults.standard.set(newValue, forKey: BlockAlertNotifier.notifyBlocksKey) }
    }
    var notifyMonitor: Bool {
        get { BlockAlertNotifier.notifyMonitor }
        set { UserDefaults.standard.set(newValue, forKey: BlockAlertNotifier.notifyMonitorKey) }
    }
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
        UserDefaults.standard.set(notifyBlocks, forKey: BlockAlertNotifier.notifyBlocksKey)
        UserDefaults.standard.set(notifyMonitor, forKey: BlockAlertNotifier.notifyMonitorKey)
    }

    private func refreshLoginItemState() {
        loginItemEnabled = SMAppService.loginItem(identifier: Identity.current.agentAppID).status == .enabled
    }

    private func requestNotificationAccess() async {
        await BlockAlertNotifier.requestAccessIfNeeded()
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsEnabled = settings.authorizationStatus == .authorized
    }

    private func pollLoop() async {
        while !Task.isCancelled {
            await tick()
            try? await Task.sleep(for: .seconds(1.5))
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
        guard notificationsEnabled else { return }
        await BlockAlertNotifier.deliver(alert)
    }
}