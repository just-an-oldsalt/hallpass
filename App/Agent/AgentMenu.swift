import SwiftUI

struct AgentMenu: View {
    @Bindable var model: AgentModel

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear { model.start() }
            .onDisappear { model.stop() }
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Hallpass").font(.headline)
                Text(model.healthTitle).font(.subheadline.weight(.semibold))
                Text(model.healthDetail).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        if !model.recentAlerts.isEmpty {
            Section("Recent") {
                ForEach(model.recentAlerts.prefix(6)) { alert in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(alert.title).font(.caption.weight(.semibold))
                        Text(alert.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        if let rule = alert.ruleName, !rule.isEmpty {
                            Text("Rule: \(rule)\(alert.ruleSource.map { " · \($0)" } ?? "")")
                                .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                        }
                    }
                }
            }
        }
        Section {
            Toggle("Notify on blocks", isOn: $model.notifyBlocks)
                .onChange(of: model.notifyBlocks) { _, _ in model.savePreferences() }
            Toggle("Notify in monitor mode", isOn: $model.notifyMonitor)
                .onChange(of: model.notifyMonitor) { _, _ in model.savePreferences() }
            Toggle("Open at login", isOn: Binding(
                get: { model.loginItemEnabled },
                set: { model.setLoginItem($0) }))
        }
        Button("Open Hallpass…") { model.openMainApp() }
        Divider()
        Button("Quit Agent") { NSApplication.shared.terminate(nil) }
    }
}