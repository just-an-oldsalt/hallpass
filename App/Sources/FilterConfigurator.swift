import Foundation
@preconcurrency import NetworkExtension
import Observation
import HallpassCore

/// Installs the socket content filter that pairs with the DNS proxy.
@Observable
@MainActor
final class FilterConfigurator {
    private(set) var state = "Unknown"

    func refresh() {
        let manager = NEFilterManager.shared()
        manager.loadFromPreferences { [self] error in
            Task { @MainActor in
                if let error {
                    state = "Error: \(error.localizedDescription)"
                    return
                }
                let on = manager.isEnabled
                let has = manager.providerConfiguration != nil
                state = has ? (on ? "Filter enabled" : "Filter configured, disabled") : "Filter not configured"
            }
        }
    }

    /// Turns the filter on with the same policy dictionary as the DNS proxy.
    func apply(configuration: [String: Any], enabled: Bool) async -> String? {
        let manager = NEFilterManager.shared()
        if let error = await load(manager) { return error }
        let wasEnabled = manager.isEnabled
        let config = NEFilterProviderConfiguration()
        config.filterSockets = true
        config.filterPackets = false
        config.filterBrowsers = false
        config.organization = "Hallpass"
        config.vendorConfiguration = configuration
        manager.providerConfiguration = config
        manager.localizedDescription = "Hallpass"
        // The data provider reads policy only at startFilter, like the DNS
        // proxy at startProxy. Restart when policy changes while enabled.
        if wasEnabled, enabled {
            manager.isEnabled = false
            if let error = await save(manager) { refresh(); return error }
            try? await Task.sleep(for: .seconds(2))
        }
        manager.isEnabled = enabled
        let err = await save(manager)
        refresh()
        return err
    }

    func setEnabled(_ enabled: Bool) async -> String? {
        let manager = NEFilterManager.shared()
        if let error = await load(manager) { return error }
        guard manager.providerConfiguration != nil else { return "No filter configuration" }
        manager.isEnabled = enabled
        let err = await save(manager)
        refresh()
        return err
    }

    /// Enables the filter with the same policy dictionary as the DNS proxy.
    func ensureEnabled(policy: [String: Any]) async -> String? {
        await apply(configuration: policy, enabled: true)
    }

    /// When MDM already installed the filter payload, only turn it on; do not
    /// replace `vendorConfiguration` (save may be refused).
    func alignWithProxy(policy: [String: Any]) async -> String? {
        let manager = NEFilterManager.shared()
        if let error = await load(manager) { return error }
        if manager.providerConfiguration != nil {
            guard !manager.isEnabled else { return nil }
            manager.isEnabled = true
            let err = await save(manager)
            refresh()
            return err
        }
        return await apply(configuration: policy, enabled: true)
    }

    func disable() async -> String? {
        await setEnabled(false)
    }

    private func load(_ manager: NEFilterManager) async -> String? {
        await withCheckedContinuation { continuation in
            manager.loadFromPreferences { error in continuation.resume(returning: error?.localizedDescription) }
        }
    }

    private func save(_ manager: NEFilterManager) async -> String? {
        await withCheckedContinuation { continuation in
            manager.saveToPreferences { error in continuation.resume(returning: error?.localizedDescription) }
        }
    }
}