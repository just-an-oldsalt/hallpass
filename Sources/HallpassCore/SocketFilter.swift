import Synchronization

/// Outbound TCP/UDP verdicts against listed IPv4 ranges.
///
/// Domain rules do not apply: a line that names a host blocks DNS only.
/// IPv6 is not enforced. An empty list, an unreadable endpoint, or anything
/// that is not outbound TCP or UDP is allowed (fail-open), matching the DNS
/// proxy. `MonitorOnly` counts and reports a match without dropping it.
public final class SocketFilter: Sendable {
    public let store: BlocklistStore
    public let counters = FilterCounters()
    private let monitorOnly = Atomic<Bool>(false)

    public init(store: BlocklistStore) {
        self.store = store
    }

    /// Sets monitor mode at each filter start. A match then comes back as
    /// `.wouldDrop` and the flow is allowed.
    public func configure(monitorOnly: Bool) {
        self.monitorOnly.store(monitorOnly, ordering: .relaxed)
    }

    public var isMonitorOnly: Bool { monitorOnly.load(ordering: .relaxed) }

    public enum Transport: Sendable, Equatable {
        case tcp, udp, other
    }

    public enum Direction: Sendable, Equatable {
        case outbound, inbound
    }

    public enum Verdict: Sendable, Equatable {
        case allow
        case drop(IPAddress)
        /// Monitor mode: the flow is allowed, and would have been dropped.
        case wouldDrop(IPAddress)
    }

    /// `address` is nil for a hostname, an IPv6 endpoint, or a flow whose
    /// remote end could not be read. Those pass.
    public func decide(address: IPAddress?, transport: Transport, direction: Direction) -> Verdict {
        guard direction == .outbound, transport == .tcp || transport == .udp else { return .allow }
        counters.socketFlows.add(1, ordering: .relaxed)
        // Phase 1 enforces IPv4 ranges only. A listed name, or a listed
        // IPv6 prefix, does not block the socket.
        guard let address, case .v4 = address, store.current.isBlocked(address) else {
            SocketMetrics.record(verdict: .allow)
            return .allow
        }
        let verdict: Verdict
        if isMonitorOnly {
            counters.socketWouldBlock.add(1, ordering: .relaxed)
            verdict = .wouldDrop(address)
        } else {
            counters.socketBlocked.add(1, ordering: .relaxed)
            verdict = .drop(address)
        }
        SocketMetrics.record(verdict: verdict)
        return verdict
    }
}
