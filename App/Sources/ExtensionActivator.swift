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
    private let installer = SystemExtensionInstaller()

    func activate() {
        installer.activate(onStatus: { [weak self] text in
            Task { @MainActor in self?.state = text }
        }, completion: { [weak self] outcome in
            Task { @MainActor in
                switch outcome {
                case .activated: self?.state = "Activated"
                case .activatesAfterReboot: self?.state = "Activated after reboot"
                case .waitingForApproval: self?.state = "Waiting for approval in System Settings"
                case .failed(let message): self?.state = "Failed: \(message)"
                }
            }
        })
    }
}