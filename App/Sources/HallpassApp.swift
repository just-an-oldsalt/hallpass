import NetworkExtension
import HallpassCore
import SwiftUI
import UserNotifications

struct HallpassApp: App {
    @State private var activator = ExtensionActivator()
    @State private var proxy = ProxyConfigurator()
    @State private var filter = FilterConfigurator()
    @State private var monitor = StatusMonitor()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            StatusView(activator: activator, proxy: proxy, filter: filter, monitor: monitor)
                .task {
                    proxy.filter = filter
                    activator.activate()
                    #if HALLPASS_DEV_CONTROLS
                    proxy.applyTestPolicy()
                    #endif
                    proxy.refresh()
                    filter.refresh()
                }
                .onChange(of: scenePhase) { _, phase in
                    monitor.pollsWhileActive = phase == .active
                    if phase == .active {
                        proxy.refresh()
                        filter.refresh()
                    }
                }
                .task { await monitor.poll() }
                // The configuration can change while the window is open: in
                // System Settings, from an MDM profile, or by another copy
                // of the app. A stale view would lock or unlock the window
                // wrongly.
                .task {
                    for await _ in NotificationCenter.default.notifications(named: .NEDNSProxyConfigurationDidChange) {
                        proxy.refresh()
                    }
                }
        }
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
    }
}

/// The extension's status, polled over XPC while the window is open.
@Observable
@MainActor
final class StatusMonitor {
    private(set) var status: ExtensionStatus?
    private(set) var problem: String? = "Connecting to the extension"
    private(set) var refreshing = false
    private(set) var updatedAt: Date?
    /// True after the first answer or failure. Before it, the window cannot
    /// tell a managed Mac from an unmanaged one.
    private(set) var answered = false
    /// Status polling runs only while the window scene is active.
    var pollsWhileActive = true
    /// Post macOS banners for new blocks while the Hallpass window is open.
    var deliverNotifications = true
    private(set) var recentAlerts: [UserAlert] = []
    private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined
    private var alertSequence: UInt64 = 0

    func poll() async {
        #if DEBUG
        // Debug builds: `-SampleStatus YES` shows made-up data, for
        // screenshots and UI work without a running extension.
        if UserDefaults.standard.bool(forKey: "SampleStatus") {
            status = Self.sample
            answered = true
            problem = nil
            updatedAt = Date()
            return
        }
        #endif
        await BlockAlertNotifier.requestAccessIfNeeded()
        notificationStatus = await BlockAlertNotifier.authorizationStatus()
        while !Task.isCancelled {
            if !refreshing {
                if pollsWhileActive { apply(await ControlClient.fetch(refresh: false)) }
                await pullAlerts()
                notificationStatus = await BlockAlertNotifier.authorizationStatus()
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func requestNotificationAccess() async {
        await BlockAlertNotifier.requestAccessIfNeeded()
        notificationStatus = await BlockAlertNotifier.authorizationStatus()
    }

    private func pullAlerts() async {
        switch await ControlClient.fetchAlerts(since: alertSequence) {
        case .success(let batch):
            alertSequence = batch.latestSequence
            guard !batch.alerts.isEmpty else { return }
            recentAlerts = (batch.alerts + recentAlerts).prefix(20).map { $0 }
            if deliverNotifications {
                for alert in batch.alerts { await BlockAlertNotifier.deliver(alert) }
            }
        case .failure:
            break
        }
    }

    func refreshNow() async {
        refreshing = true
        apply(await ControlClient.fetch(refresh: true))
        refreshing = false
    }

    private func apply(_ outcome: ControlClient.Outcome) {
        answered = true
        switch outcome {
        case .success(let s?):
            status = s
            problem = nil
            updatedAt = Date()
        case .success(nil):
            status = nil
            problem = ControlChannel.proxyNotStarted
        case .failure(let error):
            status = nil
            problem = "The extension does not answer: \(error.localizedDescription)"
        }
    }

    #if DEBUG
    static var sample: ExtensionStatus? {
        let now = Date()
        func t(_ offset: TimeInterval) -> String { (now + offset).ISO8601Format() }
        let json = """
        {"version": "0.1.4 (19)", "startedAt": "\(t(-86_000))", "consecutiveFailures": 0,
         "lastSuccessAt": "\(t(-1_260))", "nextRefreshAt": "\(t(2_340))",
         "lastAttempt": {"at": "\(t(-1_260))", "source": "https://cookbook.oldsalt.zone/list.txt", "result": "unchanged"},
         "counters": {"queries": 48213, "blockedQueries": 312, "blockedAnswers": 9, "learnedBlocks": 4,
                      "socketFlows": 1204, "socketBlocked": 18, "socketWouldBlock": 0},
         "list": {"source": "https://cookbook.oldsalt.zone/list.txt", "loadedAt": "\(t(-86_000))",
                  "domainRules": 234910, "v4Ranges": 1451, "v6Ranges": 241, "invalidLines": 0,
                  "memoryBytes": 2252800, "sha256Prefix": "9f2c41d07ab3e815"},
         "policy": {"listURL": "https://cookbook.oldsalt.zone/list.txt", "listPath": "/Library/Application Support/Hallpass/blocklist.txt",
                    "sha256Check": true, "auth": "bearer", "refreshSeconds": 3600, "maxChangePercent": 0,
                    "allowListCount": 3, "neverBlockHostCount": 2}}
        """
        return try? ExtensionStatus.decoder.decode(ExtensionStatus.self, from: Data(json.utf8))
    }
    #endif
}
