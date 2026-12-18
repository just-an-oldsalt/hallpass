import AppKit
import Foundation
import HallpassCore
import ServiceManagement

/// Installs and launches the menu bar agent beside the main app.
enum AgentLauncher {
    static var agentBundleID: String { Identity.current.agentAppID }

    static func agentAppURL() -> URL? {
        let sibling = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("Hallpass Agent.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: sibling.path) { return sibling }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: agentBundleID)
    }

    @discardableResult
    static func launchIfNeeded() -> Bool {
        guard let url = agentAppURL() else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
        return true
    }

    static func registerLoginItem(_ on: Bool) throws {
        let service = SMAppService.loginItem(identifier: agentBundleID)
        if on { try service.register() } else { try service.unregister() }
    }
}