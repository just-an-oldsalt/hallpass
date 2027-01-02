import AppKit
import HallpassCore
import SwiftUI
import UserNotifications

/// The app window: the extension's health, the list in use, and the policy.
/// Read-only on a Mac that MDM manages: MDM alone sets the policy and turns
/// the proxy on and off. On any other Mac, the user picks the list here
/// (`ConfigurationAccess`).
struct StatusView: View {
    let activator: ExtensionActivator
    let proxy: ProxyConfigurator
    let filter: FilterConfigurator
    let monitor: StatusMonitor
    @State private var editing = false
    @State private var problem: String?

    private var access: ConfigurationAccess {
        #if DEBUG
        // Debug builds: `-SampleAccess firstRun|on|off` shows that mode, for
        // screenshots and UI work, with `-SampleStatus YES` for the last two.
        switch UserDefaults.standard.string(forKey: "SampleAccess") {
        case "firstRun": return .firstRun
        case "on": return .user(enabled: true)
        case "off": return .user(enabled: false)
        default: break
        }
        #endif
        // Until the extension answered once, its policy is unknown, and a
        // managed Mac could look like a first run.
        return ConfigurationAccess.decide(manager: monitor.answered ? proxy.manager : .unknown, running: monitor.status?.policy)
    }

    var body: some View {
        VStack(spacing: 0) {
            Header(status: monitor.status, problem: monitor.problem, note: note)
            Divider()
            Form {
                if access == .firstRun || access == .user(enabled: false) {
                    SetupSection(firstRun: access == .firstRun, busy: proxy.saving, problem: problem,
                                 turnOn: { turnOn() },
                                 turnOnLocalMonitor: { turnOnLocalMonitor() },
                                 edit: { editing = true })
                }
                if let s = monitor.status {
                    ProtectionSection(status: s)
                    NotificationsSection(monitor: monitor)
                    if !monitor.recentAlerts.isEmpty {
                        RecentBlocksSection(alerts: monitor.recentAlerts)
                    }
                    ListSection(status: s)
                    PolicySection(
                        policy: s.policy, editable: access.canEdit, busy: proxy.saving, problem: problem,
                        edit: { editing = true }, turnOff: { turnOff() })
                }
                SystemSection(activator: activator, proxy: proxy, filter: filter, status: monitor.status)
                #if HALLPASS_DEV_CONTROLS
                DevSection(activator: activator, proxy: proxy)
                #endif
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Divider()
            Footer(monitor: monitor)
        }
        .frame(width: 620, height: 760)
        .background(.background)
        .sheet(isPresented: $editing) {
            SourceEditor(initial: proxy.settings ?? UserSettings(), proxy: proxy) { editing = false }
        }
    }

    private var note: String? {
        if activator.needsApproval {
            return "macOS is waiting for you to allow Hallpass in System Settings > General > Login Items & Extensions > Network Extensions."
        }
        return switch access {
        case .firstRun: "Choose a threat list below to turn on protection."
        case .user(enabled: false): "Protection is off. Turn it on below."
        case .user(enabled: true) where monitor.status == nil:
            "Protection is on, but the system extension does not answer. Allow Hallpass in System Settings > General > Login Items & Extensions."
        default: nil
        }
    }

    private func turnOn() {
        Task { problem = await proxy.save(proxy.settings ?? UserSettings(), enabled: true) }
    }

    private func turnOnLocalMonitor() {
        let path = UserSettings.localMonitorTest.listPath
        guard FileManager.default.isReadableFile(atPath: path) else {
            problem = "The list file is missing or not readable. From the Hallpass repository run: make install-test-list"
            return
        }
        Task { problem = await proxy.save(.localMonitorTest, enabled: true) }
    }

    private func turnOff() {
        Task { problem = await proxy.setUserEnabled(false) }
    }
}

// MARK: - Header

private struct Header: View {
    let status: ExtensionStatus?
    let problem: String?
    /// Replaces the problem text while the user has not turned Hallpass on.
    let note: String?

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hallpass").font(.title.weight(.semibold))
                    Text("DNS and network protection")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                HealthBadge(state: state)
            }
            Banner(state: state, detail: detail)
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var state: DisplayState {
        guard let status else { return .offline }
        let health = status.health()
        // A list problem outranks monitor mode: both mean "not blocking",
        // and the list problem is the one to fix.
        if status.policy.monitorOnly == true, health == .ok { return .monitoring }
        return DisplayState(health)
    }

    private var detail: String {
        guard let status else { return note ?? problem ?? "Connecting to the extension." }
        let list = status.list.map { "\($0.domainRules.formatted()) domains and \(($0.v4Ranges + $0.v6Ranges).formatted()) address ranges" }
        switch status.health() {
        case .ok where status.policy.monitorOnly == true:
            let would = (status.counters.wouldBlock ?? 0) + (status.counters.socketWouldBlock ?? 0)
            return "Monitor mode: nothing is blocked. \(would.formatted()) lookups and connections would have been blocked since the extension started."
        case .ok where status.policy.permitListCount != nil:
            return "Permit-only mode: only names on the permit list resolve. Blocking \(list ?? "the threat list"). The list is current."
        case .ok:
            return "Blocking \(list ?? "the threat list"). The list is current."
        case .degraded where status.permitFeed.map { $0.list == nil || $0.consecutiveFailures > 0 } == true:
            if status.permitFeed?.list == nil {
                return "The permit list has not loaded yet\(status.policy.permitFailOpen == true ? ", so nothing is denied until it does" : ", so only the always-allowed names resolve until it does")."
            }
            return "Enforcing the current permit list. The last \(status.permitFeed?.consecutiveFailures ?? 0) permit list checks failed: \(status.permitFeed?.lastAttempt?.detail ?? "unknown error")."
        case .degraded:
            return "Blocking with the current list. The last \(status.consecutiveFailures) update checks failed: \(status.lastAttempt?.detail ?? "unknown error")."
        case .stale:
            return "Blocking with an old list. No update check succeeded for three refresh intervals."
        case .noList where status.policy.permitListCount != nil:
            return "No threat list is loaded. Only names on the permit list resolve."
        case .noList:
            return "No threat list is loaded. DNS works, but nothing is blocked."
        }
    }
}

/// The four health states plus "the extension does not answer".
private enum DisplayState {
    case protected, monitoring, degraded, stale, unprotected, offline

    init(_ health: ExtensionStatus.Health) {
        switch health {
        case .ok: self = .protected
        case .degraded: self = .degraded
        case .stale: self = .stale
        case .noList: self = .unprotected
        }
    }

    var title: String {
        switch self {
        case .protected: "Protected"
        case .monitoring: "Monitoring only"
        case .degraded: "Update problem"
        case .stale: "List out of date"
        case .unprotected: "Not blocking"
        case .offline: "Not running"
        }
    }

    var symbol: String {
        switch self {
        case .protected: "checkmark.shield.fill"
        case .monitoring: "eye.fill"
        case .degraded: "exclamationmark.shield.fill"
        case .stale: "clock.badge.exclamationmark.fill"
        case .unprotected: "xmark.shield.fill"
        case .offline: "bolt.horizontal.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .protected: .green
        case .monitoring, .degraded, .stale: .orange
        case .unprotected: .red
        case .offline: .secondary
        }
    }
}

private struct HealthBadge: View {
    let state: DisplayState

    var body: some View {
        Label(state.title, systemImage: state.symbol)
            .font(.callout.weight(.semibold))
            .foregroundStyle(state.tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(state.tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(state.tint.opacity(0.35)))
    }
}

private struct Banner: View {
    let state: DisplayState
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: state.symbol)
                .font(.title2)
                .foregroundStyle(state.tint)
                .frame(width: 28)
            Text(detail)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(state.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(state.tint.opacity(0.25)))
    }
}

// MARK: - Notifications

private struct NotificationsSection: View {
    let monitor: StatusMonitor
    @State private var notifyBlocks = BlockAlertNotifier.notifyBlocks
    @State private var notifyMonitor = BlockAlertNotifier.notifyMonitor

    var body: some View {
        Section {
            Toggle("Notify on blocks", isOn: $notifyBlocks)
                .onChange(of: notifyBlocks) { _, on in BlockAlertNotifier.setNotifyBlocks(on) }
            Toggle("Notify in monitor mode", isOn: $notifyMonitor)
                .onChange(of: notifyMonitor) { _, on in BlockAlertNotifier.setNotifyMonitor(on) }
            if monitor.notificationStatus == .denied {
                Text("macOS is not allowing alerts for Hallpass.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Notification Settings…") { BlockAlertNotifier.openNotificationSettings() }
            } else if monitor.notificationStatus == .notDetermined {
                Button("Allow notifications…") { Task { await monitor.requestNotificationAccess() } }
            }
            if AgentLauncher.agentAppURL() != nil {
                Button("Open menu bar agent") { _ = AgentLauncher.launchIfNeeded() }
            }
        } header: {
            Text("Alerts")
        } footer: {
            Text("Banners use these toggles in Hallpass and in Hallpass Agent. Keep the agent running for alerts while you work in Terminal or other apps.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            notifyBlocks = BlockAlertNotifier.notifyBlocks
            notifyMonitor = BlockAlertNotifier.notifyMonitor
        }
    }
}

// MARK: - Recent blocks

private struct RecentBlocksSection: View {
    let alerts: [UserAlert]

    var body: some View {
        Section {
            ForEach(alerts.prefix(8)) { alert in
                VStack(alignment: .leading, spacing: 4) {
                    Text(alert.title).font(.subheadline.weight(.semibold))
                    Text(alert.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    if let rule = alert.ruleName, !rule.isEmpty {
                        Text("Rule: \(rule)\(alert.ruleSource.map { " · \($0)" } ?? "")")
                            .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    Text(alert.time.formatted(date: .omitted, time: .standard))
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Recent blocks")
        } footer: {
            Text("Live feed from the extension.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Protection

private struct ProtectionSection: View {
    let status: ExtensionStatus

    var body: some View {
        Section {
            let c = status.counters
            let monitor = status.policy.monitorOnly == true
            HStack(alignment: .top, spacing: 12) {
                ProtectionCard(
                    title: "DNS",
                    symbol: "globe",
                    tint: .blue,
                    headline: monitor
                        ? (c.wouldBlock ?? 0).formatted(.number.notation(.compactName))
                        : (c.blockedQueries + c.blockedAnswers).formatted(.number.notation(.compactName)),
                    headlineLabel: monitor ? "Would block" : "Blocked lookups",
                    lines: [
                        ("Checked", c.queries.formatted(.number.notation(.compactName))),
                        ("Domains in list", (status.list?.domainRules ?? 0).formatted(.number.notation(.compactName))),
                    ])
                ProtectionCard(
                    title: "Network",
                    symbol: "point.3.connected.trianglepath.dotted",
                    tint: .teal,
                    headline: monitor
                        ? (c.socketWouldBlock ?? 0).formatted(.number.notation(.compactName))
                        : (c.socketBlocked ?? 0).formatted(.number.notation(.compactName)),
                    headlineLabel: monitor ? "Would block" : "Blocked connections",
                    lines: [
                        ("Flows seen", (c.socketFlows ?? 0).formatted(.number.notation(.compactName))),
                        ("IPv4 ranges", (status.list?.v4Ranges ?? 0).formatted(.number.notation(.compactName))),
                    ])
            }
            .padding(.vertical, 4)
            if status.policy.permitListCount != nil {
                LabeledContent("Permit-only") {
                    Text(monitor ? "Not permitted (monitor)" : "Denied by permit list")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Activity since the extension started")
        } footer: {
            Text("DNS blocks domain lookups on port 53. Network blocks outbound TCP and UDP to listed IPv4 addresses. Domain lines do not affect sockets yet.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProtectionCard: View {
    let title: String
    let symbol: String
    let tint: Color
    let headline: String
    let headlineLabel: String
    let lines: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            Text(headline)
                .font(.title.weight(.bold).monospacedDigit())
            Text(headlineLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            ForEach(lines, id: \.0) { label, value in
                HStack {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(value).font(.caption.monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.22)))
    }
}

// MARK: - Sections

private struct ListSection: View {
    let status: ExtensionStatus

    var body: some View {
        Section("Threat list") {
            if let list = status.list {
                Row("Source", list.source, mono: true)
                Row("Loaded", list.loadedAt.formatted(date: .abbreviated, time: .shortened))
                Row("Fingerprint", "SHA-256 \(list.sha256Prefix)…", mono: true)
                Row("Memory", ByteCountFormatter.string(fromByteCount: Int64(list.memoryBytes), countStyle: .memory))
                if list.invalidLines > 0 { Row("Skipped lines", list.invalidLines.formatted()) }
            }
            if let at = status.lastSuccessAt {
                Row("Last check", at.formatted(.relative(presentation: .named)))
            }
            if let next = status.nextRefreshAt {
                Row("Next check", next.formatted(date: .omitted, time: .shortened))
            }
            if let a = status.lastAttempt, a.result == .rejected || a.result == .failed {
                LabeledContent("Last problem") {
                    Text("\(a.result.rawValue.capitalized): \(a.detail ?? "no detail")")
                        .foregroundStyle(.orange).textSelection(.enabled)
                }
            }
        }
    }
}

private struct PolicySection: View {
    let policy: ExtensionStatus.PolicySummary
    let editable: Bool
    let busy: Bool
    let problem: String?
    let edit: () -> Void
    let turnOff: () -> Void
    @State private var confirmingOff = false

    var body: some View {
        Section {
            Row("List location", policy.listURL ?? policy.listPath, mono: true)
            Row("Authentication", authText)
            Row("Integrity check", policy.sha256Check ? "SHA-256 file" : "TLS only")
            Row("Refresh interval", Duration.seconds(policy.refreshSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
            Row("Allow list", "\(policy.allowListCount) entries")
            if let permit = policy.permitListCount { Row("Permit only", "\(permit) entries") }
            Row("Never-block hosts", "\(policy.neverBlockHostCount) entries")
            if let eventURL = policy.eventURL { Row("Block events", eventURL, mono: true) }
            if editable {
                HStack {
                    Button("Change list…", action: edit)
                    Spacer()
                    Button("Turn off protection", role: .destructive) { confirmingOff = true }
                }
                .disabled(busy)
                .confirmationDialog("Turn off protection?", isPresented: $confirmingOff) {
                    Button("Turn Off", role: .destructive, action: turnOff)
                } message: {
                    Text("Hallpass stops blocking until you turn it on again.")
                }
                if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
            }
        } header: {
            Text("Policy")
        } footer: {
            if editable {
                Label("Set on this Mac. No device management controls Hallpass here.", systemImage: "person.crop.circle")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Label("Set by your organization through device management.", systemImage: "building.2")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var authText: String {
        if policy.auth == "none" { return "None" }
        if policy.auth == "bearer" { return "Bearer token" }
        return "Client certificate"
    }
}

private struct SystemSection: View {
    let activator: ExtensionActivator
    let proxy: ProxyConfigurator
    let filter: FilterConfigurator
    let status: ExtensionStatus?
    @State private var agentNote: String?

    var body: some View {
        Section {
            Row("System extension", activator.state)
            if activator.needsApproval {
                Button("Open Login Items & Extensions…") { ExtensionActivator.openExtensionsSettings() }
            }
            Row("DNS proxy", status != nil ? "Running" : "Not answering")
            Row("Socket filter", filter.state)
            if let status {
                Row("Running since", status.startedAt.formatted(date: .abbreviated, time: .shortened))
                Row("Version", status.version)
            }
            if AgentLauncher.agentAppURL() != nil {
                Button("Open menu bar agent") {
                    if !AgentLauncher.launchIfNeeded() {
                        agentNote = "Could not start Hallpass Agent."
                    } else {
                        agentNote = nil
                    }
                }
                if let agentNote {
                    Text(agentNote).font(.caption).foregroundStyle(.red)
                }
            }
        } header: {
            Text("System")
        } footer: {
            Text("Hallpass Agent runs in the menu bar for local alerts when something is blocked. Install Hallpass Agent.app next to Hallpass.app in /Applications.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#if HALLPASS_DEV_CONTROLS
private struct DevSection: View {
    let activator: ExtensionActivator
    let proxy: ProxyConfigurator

    var body: some View {
        Section {
            Row("Local configuration", proxy.state)
            HStack {
                Button("Activate extension") { activator.activate() }
                Button("Enable DNS proxy") { proxy.setEnabled(true) }
                Button("Disable") { proxy.setEnabled(false) }
                Button("Remove") { proxy.removeConfiguration() }
                    .help("Deletes the app's DNS proxy configuration, as on a new Mac.")
            }
        } header: {
            Label("Development build", systemImage: "hammer")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let xcodeDebugNote {
                    Text(xcodeDebugNote)
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("Not in fleet builds. Under MDM, the profile turns the proxy on, and the app turns the socket filter on with it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Xcode **Debug** is Apple Development–signed. The running extension only accepts
    /// Developer ID clients (the app in `/Applications` after `make release && make install`).
    private var xcodeDebugNote: String? {
        #if DEBUG
        guard Bundle.main.bundleURL.path.contains("DerivedData") else { return nil }
        return """
        This window is from an Xcode Debug build, not /Applications/Hallpass.app. \
        Activation and status XPC will fail while the notarized dev build is installed. \
        Quit this copy and open Hallpass from /Applications (or stop the /Applications copy before Run from Xcode).
        """
        #else
        return nil
        #endif
    }
}
#endif

private struct Row: View {
    let label: String
    let value: String
    let mono: Bool

    init(_ label: String, _ value: String, mono: Bool = false) {
        self.label = label
        self.value = value
        self.mono = mono
    }

    var body: some View {
        LabeledContent(label) {
            Text(value)
                .font(mono ? .callout.monospaced() : .callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(value)
        }
    }
}

// MARK: - Footer

private struct Footer: View {
    let monitor: StatusMonitor
    @State private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            if let at = monitor.updatedAt {
                Text("Updated \(at.formatted(date: .omitted, time: .standard))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                copyDiagnostics()
            } label: {
                Label(copied ? "Copied" : "Copy diagnostics", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .disabled(monitor.status == nil)
            .help("Copies the status as JSON, for a support ticket. Holds no tokens.")
            Button {
                Task { await monitor.refreshNow() }
            } label: {
                if monitor.refreshing {
                    ProgressView().controlSize(.small).padding(.horizontal, 30)
                } else {
                    Label("Check for updates", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(monitor.refreshing || monitor.status == nil)
            .help("Checks the list server now. At most once every 5 minutes.")
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func copyDiagnostics() {
        guard let status = monitor.status,
              let data = try? ExtensionStatus.encoder.encode(status),
              let json = String(data: data, encoding: .utf8)
        else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(json, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}
