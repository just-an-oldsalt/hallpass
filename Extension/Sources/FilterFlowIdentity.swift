import Darwin
import Foundation
import Security
@preconcurrency import NetworkExtension

/// Resolves code signing identity for filter flows (macOS audit tokens, not DNS proxy metadata).
enum FilterFlowIdentity {
    static func signingIdentifier(flow: NEFilterFlow) -> String? {
        let data = flow.sourceProcessAuditToken ?? flow.sourceAppAuditToken
        guard let data, data.count == MemoryLayout<audit_token_t>.size else { return nil }
        var token = audit_token_t()
        let copied: Bool = data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            memcpy(&token, base, MemoryLayout<audit_token_t>.size)
            return true
        }
        guard copied, let task = SecTaskCreateWithAuditToken(nil, token) else { return nil }
        guard let signing = SecTaskCopySigningIdentifier(task, nil) as String?, !signing.isEmpty else { return nil }
        return signing
    }
}