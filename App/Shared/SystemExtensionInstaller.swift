import Foundation
import HallpassCore
import SystemExtensions

/// Submits `OSSystemExtensionRequest` activation, replacement, and optional
/// post-replace remediation (deactivate then activate again).
///
/// macOS usually upgrades user-space system extensions without a reboot when
/// `CFBundleVersion` increases and the delegate returns `.replace`. Under load,
/// the automatic swap can leave the old build in **waiting to uninstall on reboot**
/// and break control XPC until a restart. After a successful **replace**, a short
/// deactivate → activate cycle clears that state without SIP or `uninstall`.
///
/// Pattern from production NE apps (e.g. Coder Desktop); same API SafeRoom uses.
final class SystemExtensionInstaller: NSObject, OSSystemExtensionRequestDelegate, @unchecked Sendable {
    enum Outcome: Sendable {
        case activated
        case activatesAfterReboot
        case waitingForApproval
        case failed(String)
    }

    /// After `.replace`, run deactivate → activate when the first activation
    /// reports `.completed`. Skipped when false (tests only).
    var remediateAfterReplace = true
    /// When true, `requestNeedsUserApproval` completes with `.waitingForApproval`
    /// (for `--activate` exit code 3). The GUI keeps waiting for the user.
    var finishWhenNeedsApproval = false

    private enum Step {
        case idle
        case activating
        case deactivatingAfterReplace
        case reactivating
    }

    private let queue: DispatchQueue
    private var step = Step.idle
    private var requestedReplace = false
    private var onStatus: (@Sendable (String) -> Void)?
    private var completion: (@Sendable (Outcome) -> Void)?

    init(queue: DispatchQueue = .main) {
        self.queue = queue
    }

    nonisolated static var extensionID: String { Identity.current.extensionID }

    func activate(onStatus: @escaping @Sendable (String) -> Void,
                  completion: @escaping @Sendable (Outcome) -> Void) {
        queue.async {
            guard self.step == .idle else {
                completion(.failed("activation already in progress"))
                return
            }
            self.onStatus = onStatus
            self.completion = completion
            self.requestedReplace = false
            self.beginActivation()
        }
    }

    private func beginActivation() {
        step = .activating
        onStatus?("Requesting activation")
        submit(OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: Self.extensionID, queue: queue))
    }

    private func beginDeactivationAfterReplace() {
        step = .deactivatingAfterReplace
        onStatus?("Refreshing system extension after upgrade")
        submit(OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: Self.extensionID, queue: queue))
    }

    private func beginReactivation() {
        step = .reactivating
        onStatus?("Requesting activation")
        submit(OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: Self.extensionID, queue: queue))
    }

    private func submit(_ request: OSSystemExtensionRequest) {
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    private func finish(_ outcome: Outcome) {
        step = .idle
        onStatus = nil
        completion?(outcome)
        completion = nil
    }

    private func activationOutcome(_ result: OSSystemExtensionRequest.Result) -> Outcome {
        result == .completed ? .activated : .activatesAfterReboot
    }

    // MARK: - OSSystemExtensionRequestDelegate

    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension ext: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        let installed = Int(existing.bundleVersion) ?? 0
        let offered = Int(ext.bundleVersion) ?? 0
        guard offered >= installed else { return .cancel }
        queue.async { self.requestedReplace = true }
        return .replace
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
            switch self.step {
            case .activating:
                if self.requestedReplace, self.remediateAfterReplace, result == .completed {
                    self.beginDeactivationAfterReplace()
                } else {
                    self.finish(self.activationOutcome(result))
                }
            case .deactivatingAfterReplace:
                guard result == .completed else {
                    self.finish(self.activationOutcome(result))
                    return
                }
                self.beginReactivation()
            case .reactivating:
                self.finish(self.activationOutcome(result))
            case .idle:
                break
            }
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        queue.async {
            self.finish(.failed(error.localizedDescription))
        }
    }
}