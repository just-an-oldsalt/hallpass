import AppKit
import Foundation
import Observation
import HallpassCore

/// Asks macOS to install or update the DNS proxy system extension.
///
/// Under MDM the System Extensions payload pre-approves the team and bundle ID,
/// so this completes with no prompt. The DNS Proxy payload then turns the
/// proxy on. Without MDM, the user approves it in System Settings.
@Observable
@MainActor
final class ExtensionActivator {
    nonisolated static var extensionID: String { SystemExtensionInstaller.extensionID }

    private(set) var state = "Not requested"
    private(set) var needsApproval = false
    private let installer = SystemExtensionInstaller()

    func activate() {
        needsApproval = false
        installer.activate(onStatus: { [weak self] text in
            Task { @MainActor in
                self?.state = text
                if text.contains("Waiting for approval") {
                    self?.needsApproval = true
                }
            }
        }, completion: { [weak self] outcome in
            Task { @MainActor in
                switch outcome {
                case .activated:
                    self?.needsApproval = false
                    self?.state = "Activated"
                case .activatesAfterReboot:
                    self?.needsApproval = false
                    self?.state = "Activated after reboot"
                case .waitingForApproval:
                    self?.needsApproval = true
                    self?.state = "Waiting for approval in System Settings"
                case .failed(let message):
                    self?.state = "Failed: \(message)"
                }
            }
        })
    }

    static func openExtensionsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
