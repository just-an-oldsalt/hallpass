import Foundation
import HallpassCore
import SystemExtensions

/// Submits `OSSystemExtensionRequest` activation and in-place replacement.
///
/// macOS upgrades user-space system extensions in place when the delegate
/// returns `.replace` from `actionForReplacingExtension`, inheriting prior
/// user approval on unmanaged Macs and respecting `NonRemovableSystemExtensions`
/// on MDM-managed Macs. Do not follow `.replace` with `deactivationRequest`:
/// deactivating revokes inherited user approval (leaving the extension stuck in
/// `activated waiting for user`), prompts for admin authorization (failing
/// headless `--activate` with error 13), and adds another build waiting to
/// uninstall on reboot.
final class SystemExtensionInstaller: NSObject, OSSystemExtensionRequestDelegate, @unchecked Sendable {
    enum Outcome: Sendable {
        case activated
        case activatesAfterReboot
        case waitingForApproval
        case failed(String)
    }

    /// When true, `requestNeedsUserApproval` completes with `.waitingForApproval`
    /// (for `--activate` exit code 3). The GUI keeps waiting for the user.
    var finishWhenNeedsApproval = false

    private let queue: DispatchQueue
    private var active = false
    private var onStatus: (@Sendable (String) -> Void)?
    private var completion: (@Sendable (Outcome) -> Void)?

    init(queue: DispatchQueue = .main) {
        self.queue = queue
    }

    nonisolated static var extensionID: String { Identity.current.extensionID }

    func activate(onStatus: @escaping @Sendable (String) -> Void,
                  completion: @escaping @Sendable (Outcome) -> Void) {
        queue.async {
            guard !self.active else {
                completion(.failed("activation already in progress"))
                return
            }
            self.active = true
            self.onStatus = onStatus
            self.completion = completion
            onStatus("Requesting activation")
            let request = OSSystemExtensionRequest.activationRequest(
                forExtensionWithIdentifier: Self.extensionID, queue: self.queue)
            request.delegate = self
            OSSystemExtensionManager.shared.submitRequest(request)
        }
    }

    private func finish(_ outcome: Outcome) {
        active = false
        onStatus = nil
        completion?(outcome)
        completion = nil
    }

    // MARK: - OSSystemExtensionRequestDelegate

    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension ext: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        let installed = Int(existing.bundleVersion) ?? 0
        let offered = Int(ext.bundleVersion) ?? 0
        return offered >= installed ? .replace : .cancel
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        queue.async {
            self.onStatus?("Waiting for approval in System Settings")
            if self.finishWhenNeedsApproval {
                self.finish(.waitingForApproval)
            }
        }
    }

    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        didFinishWithResult result: OSSystemExtensionRequest.Result
    ) {
        queue.async {
            self.finish(result == .completed ? .activated : .activatesAfterReboot)
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        queue.async {
            self.finish(.failed(error.localizedDescription))
        }
    }
}
