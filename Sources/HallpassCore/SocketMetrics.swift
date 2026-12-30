import Foundation
import Synchronization

/// Socket-filter counters shared between the filter and DNS extension
/// processes through the app group. `ExtensionStatus` merges these when the
/// DNS proxy answers over XPC.
public enum SocketMetrics: Sendable {
    private static let flowsKey = "socketFlows"
    private static let blockedKey = "socketBlocked"
    private static let wouldKey = "socketWouldBlock"

    public struct Snapshot: Sendable, Equatable {
        public var flows = 0
        public var blocked = 0
        public var wouldBlock = 0
    }

    private static func suite() -> UserDefaults? { AppGroupSuite.defaults() }

    public static func read() -> Snapshot {
        guard let d = suite() else { return Snapshot() }
        return Snapshot(
            flows: d.integer(forKey: flowsKey),
            blocked: d.integer(forKey: blockedKey),
            wouldBlock: d.integer(forKey: wouldKey))
    }

    public static func record(verdict: SocketFilter.Verdict) {
        guard let d = suite() else { return }
        d.set(d.integer(forKey: flowsKey) + 1, forKey: flowsKey)
        switch verdict {
        case .allow: break
        case .drop:
            d.set(d.integer(forKey: blockedKey) + 1, forKey: blockedKey)
        case .wouldDrop:
            d.set(d.integer(forKey: wouldKey) + 1, forKey: wouldKey)
        }
    }

    public static func merge(into counters: ExtensionStatus.CounterValues) -> ExtensionStatus.CounterValues {
        var out = counters
        let snap = read()
        if snap.flows > 0 { out.socketFlows = snap.flows }
        if snap.blocked > 0 { out.socketBlocked = snap.blocked }
        if snap.wouldBlock > 0 { out.socketWouldBlock = snap.wouldBlock }
        return out
    }

    /// For tests.
    public static func reset() {
        guard let d = suite() else { return }
        d.removeObject(forKey: flowsKey)
        d.removeObject(forKey: blockedKey)
        d.removeObject(forKey: wouldKey)
    }

}